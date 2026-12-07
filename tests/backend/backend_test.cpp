// MoneroWalletUiBackend's slots, driven end to end against a fake monero_wallet_backend
// (fakes/logos_sdk.h). The view is a replica: what it shows of the backend's state arrives late,
// so a second press reaches a slot before its button hides, and the slot has to hold.
#include <QtTest>

#include "logos_sdk.h"
#include "monero_wallet_ui_backend.h"

namespace {
QJsonObject parse(const QString &s) { return QJsonDocument::fromJson(s.toUtf8()).object(); }
const QString kOpen = QStringLiteral("{\"ok\":true,\"state\":\"ready\",\"wallet\":\"w\",\"network\":\"stagenet\"}");
// What a sync call does while it waits for its reply: runs the event loop, where timers, events and
// the view's calls start other work.
void spin(int ms) {
    QEventLoop loop;
    QTimer::singleShot(ms, &loop, &QEventLoop::quit);
    loop.exec();
}
}

class BackendTest : public QObject {
    Q_OBJECT

    LogosModules *m = nullptr;
    MoneroWalletUiBackend *b = nullptr;

    FakeWalletBackend &wallet() { return m->monero_wallet_backend; }
    void start() {
        b->_logosCoreSetLogosModulesPtr_(m);
        b->_logosCoreSetContext_({}, {}, {});
    }
    // A send prepared as s1 and previewed.
    void previewed() {
        wallet().answer("prepare_send", "{\"ok\":true,\"requestId\":\"s1\"}");
        wallet().answer("send_status", "{\"ok\":true,\"requestId\":\"s1\",\"state\":\"previewed\"}");
        b->prepareSend("{\"address\":\"5A\",\"amountXmr\":\"0.1\"}");
        QTRY_COMPARE_WITH_TIMEOUT(parse(b->sendStatusJson()).value("state").toString(), QStringLiteral("previewed"), 5000);
    }

private slots:
    void init() {
        m = new LogosModules;
        b = new MoneroWalletUiBackend;
        wallet().answer("wallet_status", kOpen);
    }
    void cleanup() {
        delete b;
        delete m;
    }

    // A second Review while the first prepares is refused by monero_wallet_backend ("a send is
    // already in flight"); that refusal used to sit under the send that was going fine.
    void prepareTwiceKeepsTheFirst() {
        start();
        int n = 0;
        wallet().answers["prepare_send"] = [&n](const QVariantList &) {
            return ++n == 1 ? QStringLiteral("{\"ok\":true,\"requestId\":\"s1\"}")
                            : QStringLiteral("{\"ok\":false,\"error\":\"a send is already in flight (s1: preparing)\"}");
        };
        b->prepareSend("{\"address\":\"5A\",\"amountXmr\":\"0.1\"}");
        b->prepareSend("{\"address\":\"5A\",\"amountXmr\":\"0.1\"}");
        QCOMPARE(wallet().count("prepare_send"), 1);
        QCOMPARE(b->sendRequestId(), QStringLiteral("s1"));
        QCOMPARE(b->sendError(), QString());
    }

    // The same, with the second press dispatched while the first's call is still out.
    void prepareReenteredKeepsTheFirst() {
        start();
        int n = 0;
        wallet().answers["prepare_send"] = [this, &n](const QVariantList &) {
            if (++n > 1) return QStringLiteral("{\"ok\":false,\"error\":\"a send is already in flight (s1: preparing)\"}");
            b->prepareSend("{\"address\":\"5A\",\"amountXmr\":\"0.1\"}");
            return QStringLiteral("{\"ok\":true,\"requestId\":\"s1\"}");
        };
        b->prepareSend("{\"address\":\"5A\",\"amountXmr\":\"0.1\"}");
        QCOMPARE(wallet().count("prepare_send"), 1);
        QCOMPARE(b->sendRequestId(), QStringLiteral("s1"));
        QCOMPARE(b->sendError(), QString());
    }

    // A send handed over while the person's own is being prepared waits: adopted, it would be
    // replaced on screen as the prepare answers.
    void aHandedOverSendWaitsForAPrepareOut() {
        start();
        QString handedOver;
        wallet().answer("send_status", "{\"ok\":true,\"requestId\":\"s9\",\"state\":\"previewed\"}");
        wallet().answers["prepare_send"] = [this, &handedOver](const QVariantList &) {
            handedOver = b->reviewSend("s9", "probe_backend");
            return QStringLiteral("{\"ok\":true,\"requestId\":\"s1\"}");
        };
        b->prepareSend("{\"address\":\"5A\",\"amountXmr\":\"0.1\"}");
        QCOMPARE(handedOver, QStringLiteral("busy"));
        QCOMPARE(b->sendRequestId(), QStringLiteral("s1"));
    }

    // A second Send is refused ("send is committing, not previewed"); that refusal used to stay
    // on screen through "Sent".
    void confirmTwiceSendsOnce() {
        start();
        previewed();
        int n = 0;
        wallet().answers["confirm_send"] = [&n](const QVariantList &) {
            return ++n == 1 ? QStringLiteral("{\"ok\":true,\"jobId\":\"b1\"}")
                            : QStringLiteral("{\"ok\":false,\"error\":\"send is committing, not previewed\"}");
        };
        b->confirmSend();
        b->confirmSend();
        QCOMPARE(wallet().count("confirm_send"), 1);
        wallet().answer("send_status", "{\"ok\":true,\"requestId\":\"s1\",\"state\":\"sent\",\"txids\":\"t1\"}");
        QTRY_COMPARE_WITH_TIMEOUT(parse(b->sendStatusJson()).value("state").toString(), QStringLiteral("sent"), 5000);
        QCOMPARE(b->sendError(), QString());
    }

    // A send the person confirmed is sent once, and a new one can be confirmed after it.
    void confirmAgainForTheNextSend() {
        start();
        previewed();
        wallet().answer("confirm_send", "{\"ok\":true,\"jobId\":\"b1\"}");
        b->confirmSend();
        wallet().answer("send_status", "{\"ok\":true,\"requestId\":\"s1\",\"state\":\"sent\",\"txids\":\"t1\"}");
        QTRY_COMPARE_WITH_TIMEOUT(parse(b->sendStatusJson()).value("state").toString(), QStringLiteral("sent"), 5000);
        b->dismissSend();
        previewed();
        b->confirmSend();
        QCOMPARE(wallet().count("confirm_send"), 2);
    }

    // A second Close wallet started a second job, which fails once the first has closed it; it
    // replaced the first as the one followed, so a close that worked read as failed.
    void closeTwiceClosesOnce() {
        start();
        int n = 0;
        wallet().answers["close_wallet"] = [&n](const QVariantList &) {
            return QStringLiteral("{\"ok\":true,\"jobId\":\"b%1\"}").arg(++n);
        };
        wallet().answers["job_status"] = [](const QVariantList &a) {
            return a.value(0).toString() == QLatin1String("b1")
                ? QStringLiteral("{\"ok\":true,\"jobId\":\"b1\",\"state\":\"done\"}")
                : QStringLiteral("{\"ok\":true,\"jobId\":\"b2\",\"state\":\"failed\",\"error\":\"no wallet is open\"}");
        };
        b->closeWallet();
        b->closeWallet();
        QCOMPARE(wallet().count("close_wallet"), 1);
        QTRY_VERIFY_WITH_TIMEOUT(!b->busy(), 5000);
        QCOMPARE(parse(b->lastJobJson()).value("state").toString(), QStringLiteral("done"));
        QCOMPARE(b->lastError(), QString());
    }

    // A job monero_wallet_backend no longer knows (it started over) never settles: following it
    // kept busy set, and every wallet action disabled, for good.
    void aJobTheBackendLostEnds() {
        start();
        wallet().answer("open_wallet", "{\"ok\":true,\"jobId\":\"b1\"}");
        wallet().answer("job_status", "{\"ok\":false,\"error\":\"unknown jobId\"}");
        b->openWallet("w", "pw");
        QVERIFY(b->busy());
        QTRY_VERIFY_WITH_TIMEOUT(!b->busy(), 5000);
        QCOMPARE(b->pendingJobId(), QString());
        const QJsonObject last = parse(b->lastJobJson());
        QCOMPARE(last.value("kind").toString(), QStringLiteral("open"));
        QCOMPARE(last.value("state").toString(), QStringLiteral("failed"));
        // And the next one starts.
        wallet().answer("open_wallet", "{\"ok\":true,\"jobId\":\"b2\"}");
        b->openWallet("w", "pw");
        QCOMPARE(b->pendingJobId(), QStringLiteral("b2"));
    }

    // A status read that got no reply is not an answer: the poll stopped on it, and the send
    // stayed on screen as it was.
    void theSendPollOutlivesANoReply() {
        start();
        wallet().answer("prepare_send", "{\"ok\":true,\"requestId\":\"s1\"}");
        int n = 0;
        wallet().answers["send_status"] = [&n](const QVariantList &) {
            return ++n == 1 ? QString() : QStringLiteral("{\"ok\":true,\"requestId\":\"s1\",\"state\":\"previewed\"}");
        };
        b->prepareSend("{\"address\":\"5A\",\"amountXmr\":\"0.1\"}");
        QTRY_COMPARE_WITH_TIMEOUT(parse(b->sendStatusJson()).value("state").toString(), QStringLiteral("previewed"), 5000);
        QCOMPARE(b->sendError(), QString());
    }

    // monero_wallet_backend started over and forgot a send still to be decided: it never went out,
    // so the form comes back. Kept on screen, it wedged the Send tab: the form stayed hidden.
    void aForgottenUndecidedSendBringsTheFormBack() {
        start();
        previewed();
        wallet().answer("send_status", "{\"ok\":false,\"error\":\"unknown requestId\"}");
        QTRY_COMPARE_WITH_TIMEOUT(b->sendRequestId(), QString(), 5000);
        QCOMPARE(b->sendStatusJson(), QStringLiteral("{}"));
        QCOMPARE(b->sendError(), QStringLiteral("unknown requestId"));
        // The next send prepares.
        wallet().answer("prepare_send", "{\"ok\":true,\"requestId\":\"s2\"}");
        wallet().answer("send_status", "{\"ok\":true,\"requestId\":\"s2\",\"state\":\"previewed\"}");
        b->prepareSend("{\"address\":\"5A\",\"amountXmr\":\"0.1\"}");
        QCOMPARE(b->sendRequestId(), QStringLiteral("s2"));
    }

    // One the person confirmed may have gone out: its outcome is unknown, as when the engine dies
    // mid-broadcast, until the person dismisses it.
    void aForgottenConfirmedSendIsUnknown() {
        start();
        previewed();
        wallet().answer("confirm_send", "");  // no reply: it may have broadcast
        b->confirmSend();
        wallet().answer("send_status", "{\"ok\":false,\"error\":\"unknown requestId\"}");
        QTRY_COMPARE_WITH_TIMEOUT(parse(b->sendStatusJson()).value("state").toString(), QStringLiteral("unknown"), 5000);
        QCOMPARE(parse(b->sendStatusJson()).value("error").toString(), QStringLiteral("unknown requestId"));
        QCOMPARE(b->sendRequestId(), QStringLiteral("s1"));
        QCOMPARE(b->sendError(), QString());
        b->dismissSend();
        QCOMPARE(b->sendRequestId(), QString());
    }

    // Two opens that end alike (a mistyped password twice) each reach the view. With the same text,
    // the second set nothing a replica hears, and its sheet waited for good.
    void twoOpensThatFailAlikeEachSettle() {
        start();
        int n = 0;
        wallet().answers["open_wallet"] = [&n](const QVariantList &) { return QStringLiteral("{\"ok\":true,\"jobId\":\"b%1\"}").arg(++n); };
        wallet().answers["job_status"] = [](const QVariantList &a) {
            return QStringLiteral("{\"ok\":true,\"jobId\":\"%1\",\"state\":\"failed\",\"error\":\"invalid password\"}").arg(a.value(0).toString());
        };
        QSignalSpy settled(b, SIGNAL(lastJobJsonChanged(QString)));
        b->openWallet("w", "nope");
        QTRY_VERIFY_WITH_TIMEOUT(!b->busy(), 5000);
        b->openWallet("w", "nope again");
        QVERIFY(b->busy());
        QTRY_VERIFY_WITH_TIMEOUT(!b->busy(), 5000);
        QCOMPARE(settled.count(), 2);
        QCOMPARE(parse(b->lastJobJson()).value("state").toString(), QStringLiteral("failed"));
        QCOMPARE(parse(b->lastJobJson()).value("jobId").toString(), QStringLiteral("b2"));
    }

    // Job ids start over with monero_wallet_backend, so two settles of b1 that end alike are told apart
    // by their number. By the id alone, the second set the same text, and its sheet waited for good.
    void eachSettleHasItsOwnNumber() {
        start();
        wallet().answer("open_wallet", "{\"ok\":true,\"jobId\":\"b1\"}");
        wallet().answer("job_status", "{\"ok\":true,\"jobId\":\"b1\",\"state\":\"failed\",\"error\":\"invalid password\"}");
        QSignalSpy settled(b, SIGNAL(lastJobJsonChanged(QString)));
        b->openWallet("w", "nope");
        QTRY_VERIFY_WITH_TIMEOUT(!b->busy(), 5000);
        const QJsonValue first = parse(b->lastJobJson()).value("n");
        b->openWallet("w", "nope");
        QVERIFY(b->busy());
        QTRY_VERIFY_WITH_TIMEOUT(!b->busy(), 5000);
        QCOMPARE(settled.count(), 2);
        QVERIFY(first.isDouble());
        QVERIFY(parse(b->lastJobJson()).value("n") != first);
    }

    // ---- reads: a call spins the event loop until it answers, so the same read can start inside it ----

    // A job replaced while its read was out: the reply about the first settled the second, under the
    // second's kind, and the second was never followed again.
    void aJobReplacedDuringItsReadDoesNotSettleTheNext() {
        start();
        wallet().answer("open_wallet", "{\"ok\":true,\"jobId\":\"b1\"}");
        wallet().answer("create_wallet", "{\"ok\":true,\"jobId\":\"b2\"}");
        bool replaced = false;
        wallet().answers["job_status"] = [this, &replaced](const QVariantList &a) {
            if (a.value(0).toString() == QLatin1String("b1")) {
                if (!replaced) { replaced = true; b->createWallet("v", "pw", ""); }
                return QStringLiteral("{\"ok\":true,\"jobId\":\"b1\",\"state\":\"failed\",\"error\":\"invalid password\"}");
            }
            return QStringLiteral("{\"ok\":true,\"jobId\":\"b2\",\"state\":\"running\"}");
        };
        QSignalSpy settled(b, SIGNAL(lastJobJsonChanged(QString)));
        b->openWallet("w", "pw");
        QTRY_VERIFY_WITH_TIMEOUT(replaced, 5000);
        QTest::qWait(100);
        QCOMPARE(settled.count(), 0);
        QCOMPARE(b->pendingJobId(), QStringLiteral("b2"));
        QVERIFY(b->busy());
        wallet().answer("job_status", "{\"ok\":true,\"jobId\":\"b2\",\"state\":\"done\"}");
        QTRY_VERIFY_WITH_TIMEOUT(!b->busy(), 5000);
        QCOMPARE(parse(b->lastJobJson()).value("jobId").toString(), QStringLiteral("b2"));
        QCOMPARE(parse(b->lastJobJson()).value("kind").toString(), QStringLiteral("create"));
    }

    // A send's status event while its read is out starts no second read inside it.
    void aSendIsReadOnceAtATime() {
        start();
        wallet().answer("prepare_send", "{\"ok\":true,\"requestId\":\"s1\"}");
        int out = 0, most = 0, more = 2;
        wallet().answers["send_status"] = [this, &out, &most, &more](const QVariantList &) {
            most = qMax(most, ++out);
            if (more > 0) { --more; wallet().sendStatusChanged(QStringLiteral("s1"), QStringLiteral("previewed")); spin(200); }
            --out;
            return QStringLiteral("{\"ok\":true,\"requestId\":\"s1\",\"state\":\"previewed\"}");
        };
        b->prepareSend("{\"address\":\"5A\",\"amountXmr\":\"0.1\"}");
        QTest::qWait(2000);
        QCOMPARE(most, 1);
        QCOMPARE(parse(b->sendStatusJson()).value("state").toString(), QStringLiteral("previewed"));
    }

    // A send dismissed while its status read was out stays off: the late reply put it back on screen.
    void aSendDismissedDuringItsReadStaysOff() {
        start();
        previewed();
        bool dismissed = false;
        wallet().answers["send_status"] = [this, &dismissed](const QVariantList &) {
            if (!dismissed) { dismissed = true; b->dismissSend(); }
            return QStringLiteral("{\"ok\":true,\"requestId\":\"s1\",\"state\":\"previewed\"}");
        };
        QTRY_VERIFY_WITH_TIMEOUT(dismissed, 5000);
        QTest::qWait(100);
        QCOMPARE(b->sendRequestId(), QString());
        QCOMPARE(b->sendStatusJson(), QStringLiteral("{}"));
    }

    // Sync events while the status read one started is out start no second read: during a long sync
    // each event stacked another read inside the last.
    void syncEventsReadOnceAtATime() {
        start();
        int out = 0, most = 0, more = 2;
        wallet().answers["wallet_status"] = [this, &out, &most, &more](const QVariantList &) {
            most = qMax(most, ++out);
            if (more > 0) { --more; wallet().syncProgress(QStringLiteral("{}")); spin(200); }
            --out;
            return kOpen;
        };
        wallet().syncProgress(QStringLiteral("{}"));
        QTest::qWait(1000);
        QCOMPARE(most, 1);
    }

    // The person switches network while a status read is out: its reply, for the network before,
    // came back last and put that network back on screen.
    void aStatusReadFromBeforeASwitchIsDropped() {
        int n = 0;
        wallet().answers["wallet_status"] = [this, &n](const QVariantList &) {
            if (++n == 1) {
                b->setActiveNetwork("mainnet");
                return QStringLiteral("{\"ok\":true,\"state\":\"no_wallet\",\"activeNetwork\":\"stagenet\"}");
            }
            return QStringLiteral("{\"ok\":true,\"state\":\"no_wallet\",\"activeNetwork\":\"mainnet\"}");
        };
        start();
        QCOMPARE(wallet().count("set_active_network"), 1);
        QCOMPARE(parse(b->statusJson()).value("activeNetwork").toString(), QStringLiteral("mainnet"));
    }

    // The person saves the node while its read is out: the older read's reply came back last, and the
    // sheet showed the node from before the save. Dropped too when the save's own read gets no reply.
    void aNodeReadFromBeforeASaveIsDropped_data() {
        QTest::addColumn<QString>("after");
        QTest::newRow("read again") << QStringLiteral("{\"ok\":true,\"host\":\"new\"}");
        QTest::newRow("no reply") << QString();
    }
    void aNodeReadFromBeforeASaveIsDropped() {
        QFETCH(QString, after);
        int n = 0;
        wallet().answers["node_config"] = [this, &n, after](const QVariantList &) {
            if (++n == 1) {
                b->saveNodeConfig("{\"host\":\"new\"}");
                return QStringLiteral("{\"ok\":true,\"host\":\"old\"}");
            }
            return after;
        };
        start();
        QCOMPARE(wallet().count("set_node_config"), 1);
        QVERIFY(parse(b->nodeConfigJson()).value("host").toString() != QLatin1String("old"));
    }
};

QTEST_GUILESS_MAIN(BackendTest)
#include "backend_test.moc"
