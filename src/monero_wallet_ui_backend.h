#pragma once

#include <QElapsedTimer>
#include <QJsonObject>
#include <QObject>
#include <QString>
#include <QTimer>

#include "rep_monero_wallet_ui_source.h"
#include "logos_module_context.h"
#include "unlock_book.h"

// The Monero wallet backend. Every backend-module call is made here over the generated typed
// client; the QML half renders and collects the password.
//
// Two clocks and one lifecycle: m_readPoll refreshes steady state as a backstop behind the
// backend's events, m_jobPoll follows a wallet lifecycle job (open/create/restore/close/change
// password) to settlement, and m_sendPoll follows a send. Secrets are SLOT arguments and SLOT
// return values — never published as properties, never logged.
class MoneroWalletUiBackend : public MoneroWalletUiSimpleSource,
                              public LogosModuleContext
{
public:
    void refresh() override;
    void refreshHistory() override;
    void clearAndRefresh() override;

    // Wallet management.
    void setActiveNetwork(QString network) override;
    void openWallet(QString name, QString password) override;
    void createWallet(QString name, QString password, QString label) override;
    void restoreFromSeed(QString name, QString password, QString seed, int restoreHeight, QString label) override;
    void restoreFromKeys(QString name, QString password, QString address, QString viewKey, QString spendKey,
                         int restoreHeight, QString label) override;
    void changePassword(QString oldPassword, QString newPassword) override;
    QString revealSeed(QString password) override;
    QString revealViewKey(QString password) override;
    void closeWallet() override;
    void forgetWallet(QString name) override;
    void saveNodeConfig(QString configJson) override;
    QString setTorUse(QString mode) override;
    QString setLocalSends(QString via) override;
    void refreshLocalNode() override;

    // Receiving.
    void createSubaddress(QString label) override;
    void selectSubaddress(int index) override;
    void setReceiveAmount(QString amountXmr) override;
    void setSubaddressLabel(int index, QString label) override;

    // Spending.
    void prepareSend(QString sendJson) override;
    void confirmSend() override;
    void cancelSend() override;
    void dismissSend() override;
    QString reviewSend(QString requestId, QString handedOverBy) override;
    bool addressValid(QString address) override;
    QString formatXmr(QString atomic) override;

    // Intents delivered through intents_module.
    void dismissUnlock(QString request) override;
    void takeSendFill() override;
    /// intents_module's delivery, through the generated glue, which takes it from intents_module
    /// only. The hand-offs are answered on arrival; monero.wallet.unlock once an open settles;
    /// monero.wallet.review_send once the send settles.
    QString deliver(const QString &dispatch, const QString &intent, const QString &paramsJson,
                    const QString &requester);

protected:
    void onContextReady() override;

private:
    void say(const QString &line);
    void unsay(const QString &context);
    bool ok(const QString &reply, const QString &context);
    void loadStatus();
    void loadRegistry();
    void loadNodeConfig();
    void loadTorUse();
    void publishReceiveSelection();
    void loadBalances();
    void loadReceive();
    void readHistory(bool quiet);
    void syncHistoryToHeight();
    void track(const QString &reply, const QString &kind);
    void pollJob();
    void pollSend();
    QString qrModulesJson(const QString &text) const;
    void takeUnlock(const QString &dispatch, const QString &wallet, const QString &requester);
    void answerUnlocks(const UnlockBook::Answers &answers);
    void takeSend(const QString &dispatch, const QJsonObject &params, const QString &requester);
    void takeReview(const QString &dispatch, const QJsonObject &params, const QString &requester);
    void answerReview();
    void respondIntent(const QString &dispatch, bool ok, const QString &dataJson, const QString &error);

    QTimer m_readPoll;
    QTimer m_jobPoll;
    QTimer m_sendPoll;
    // The scanned height the rows on screen describe; -1 is "none read".
    qint64 m_historyHeight = -1;
    QElapsedTimer m_historyReadAge;
    bool m_historyHasPending = false;
    QString m_pendingKind;
    // The wallet an open in flight is for.
    QString m_pendingName;
    QString m_lastQrFor;
    QString m_receiveAmount;
    // The monero.wallet.unlock deliveries: the one on screen (unlockWallet, unlockRequest), and those
    // waiting on an open. m_unlockExpiry drops the one on screen at intents_module's deadline.
    UnlockBook m_unlocks;
    QTimer m_unlockExpiry;
    // The monero.wallet.review_send delivery waiting for an answer, and the last live state of the
    // send under review.
    QString m_reviewDispatch;
    QString m_reviewLastState;
};
