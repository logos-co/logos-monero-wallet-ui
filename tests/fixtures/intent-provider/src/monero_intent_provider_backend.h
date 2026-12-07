#pragma once

#include "logos_module_context.h"
#include "rep_monero_intent_provider_source.h"

#include <QHash>
#include <QList>
#include <QString>

// Takes every delivery of the two intents, records it, and answers it through
// intents_module as setAnswer() says.
class MoneroIntentProviderBackend : public MoneroIntentProviderSimpleSource, public LogosModuleContext {
    Q_OBJECT
public:
    explicit MoneroIntentProviderBackend(QObject* parent = nullptr)
        : MoneroIntentProviderSimpleSource(parent) {}

    void setAnswer(QString intent, QString error) override;
    void release(QString intent, QString error) override;

    // intents_module's delivery; the generated glue lets no one else call it.
    QString deliver(const QString& dispatch, const QString& intent,
                    const QString& paramsJson, const QString& requester);

private:
    struct Held {
        QString dispatch;
        QString intent;
        int index;
    };
    void answer(const QString& dispatch, int index, const QString& error);

    QHash<QString, QString> m_answers;
    QList<Held> m_held;
};
