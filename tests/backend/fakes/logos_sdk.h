#pragma once

// Stands in for the logos_sdk.h the builder generates: the typed client the backend calls,
// answered by the test instead of monero_wallet_backend, so tests/backend/backend_test.cpp
// drives the backend's slots with no Basecamp and no wallet.

#include <cstdint>
#include <functional>
#include <string>

#include <QHash>
#include <QList>
#include <QString>
#include <QVariant>

struct Timeout {
    Timeout() = default;
    explicit Timeout(int ms) : ms(ms) {}
    int ms = 20000;
};

// monero_wallet_backend. Every call is recorded; `answers` answers a method, else {"ok":true}.
// A sync call that gets no reply returns "", as the generated client does.
class FakeWalletBackend {
public:
    struct Call {
        QString method;
        QVariantList args;
    };
    QList<Call> calls;
    QHash<QString, std::function<QString(const QVariantList &)>> answers;

    int count(const QString &method) const {
        int n = 0;
        for (const Call &c : calls) n += c.method == method;
        return n;
    }
    void answer(const QString &method, const QString &reply) {
        answers[method] = [reply](const QVariantList &) { return reply; };
    }

    QString wallet_status() { return call("wallet_status"); }
    QString node_health() { return call("node_health"); }
    QString node_config() { return call("node_config"); }
    QString set_node_config(const QString &c) { return call("set_node_config", {c}); }
    QString tor_use() { return call("tor_use"); }
    QString set_tor_use(const QString &m) { return call("set_tor_use", {m}); }
    QString set_local_sends(const QString &v) { return call("set_local_sends", {v}); }
    QString local_node() { return call("local_node"); }
    QString list_networks() { return call("list_networks"); }
    QString list_wallets() { return call("list_wallets"); }
    QString set_active_network(const QString &n) { return call("set_active_network", {n}); }
    QString balances(qint64 account) { return call("balances", {account}); }
    QString receive_info(qint64 account) { return call("receive_info", {account}); }
    QString history() { return call("history"); }
    QString job_status(const QString &id) { return call("job_status", {id}); }
    QString open_wallet(const QString &name, const QString &password) { return call("open_wallet", {name, password}); }
    QString create_wallet(const QString &name, const QString &password, const QString &label) {
        return call("create_wallet", {name, password, label});
    }
    QString restore_from_seed(const QString &p) { return call("restore_from_seed", {p}); }
    QString restore_from_keys(const QString &p) { return call("restore_from_keys", {p}); }
    QString change_password(const QString &o, const QString &n) { return call("change_password", {o, n}); }
    QString reveal_seed(const QString &p) { return call("reveal_seed", {p}); }
    QString reveal_view_key(const QString &p) { return call("reveal_view_key", {p}); }
    QString forget_wallet(const QString &name) { return call("forget_wallet", {name}); }
    QString close_wallet() { return call("close_wallet"); }
    QString create_subaddress(qint64 account, const QString &label) { return call("create_subaddress", {account, label}); }
    QString set_subaddress_label(qint64 account, qint64 index, const QString &label) {
        return call("set_subaddress_label", {account, index, label});
    }
    QString prepare_send(const QString &s) { return call("prepare_send", {s}); }
    QString send_status(const QString &id) { return call("send_status", {id}); }
    QString confirm_send(const QString &id) { return call("confirm_send", {id}); }
    QString cancel_send(const QString &id) { return call("cancel_send", {id}); }
    bool address_valid(const QString &a) { return call("address_valid", {a}) != QLatin1String("false"); }
    QString format_xmr(const QString &a) { return call("format_xmr", {a}); }

    void onWallet_state_changed(std::function<void(QString)> cb) { walletStateChanged = std::move(cb); }
    void onSync_progress(std::function<void(QString)> cb) { syncProgress = std::move(cb); }
    void onBalance_changed(std::function<void(QString)> cb) { balanceChanged = std::move(cb); }
    void onSend_status_changed(std::function<void(QString, QString)> cb) { sendStatusChanged = std::move(cb); }
    std::function<void(QString)> walletStateChanged, syncProgress, balanceChanged;
    std::function<void(QString, QString)> sendStatusChanged;

private:
    QString call(const QString &method, const QVariantList &args = {}) {
        calls.push_back({method, args});
        const auto it = answers.constFind(method);
        return it != answers.constEnd() ? (*it)(args) : QStringLiteral("{\"ok\":true}");
    }
};

struct LogosModules {
    FakeWalletBackend monero_wallet_backend;
};
