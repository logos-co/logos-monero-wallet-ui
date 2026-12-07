#pragma once

#include <cstdint>
#include <string>
#include <utility>
#include <vector>

// The monero.wallet.unlock requests intents_module delivered to the backend, and who answers them.
// One waits on screen for the person; once the open sent for it runs, it waits on that job, with
// any later request for the same wallet. A mistyped password puts them back on screen together,
// for the person to try again. Plain C++, so tests/unlock_book_test.cpp drives it alone.
class UnlockBook {
public:
    struct Answer {
        std::string dispatch;
        bool ok = false;
        std::string error;  // cancelled, failed or bad_request; empty when ok
        std::string why;    // for the log
    };
    using Answers = std::vector<Answer>;

    // intents_module gives up on a delivery it handed over after this long (backstopMs).
    static constexpr std::int64_t kBrokerDeadlineMs = 10 * 60 * 1000;

    // A request for `wallet`. `openWallet`: the wallet open now, "" when none. `job`, `jobWallet`:
    // the open in flight and its wallet, "" when none runs. `now` in ms, for the deadline.
    Answers take(const std::string &dispatch, const std::string &wallet, const std::string &openWallet,
                 const std::string &job, const std::string &jobWallet, std::int64_t now);
    // The person sent an open for `wallet`: `job` is its id, "" when it was refused at once.
    Answers openSent(const std::string &wallet, const std::string &job, const std::string &refusal);
    // A job settled: `done`, and the wallet open after it. `retry`: it failed in a way the person
    // can try again on the same sheet (a wrong password), so its requests go back on screen instead.
    Answers jobSettled(const std::string &job, bool done, const std::string &openedWallet, const std::string &state,
                       bool retry = false);
    // A wallet opened, by whatever open: the request on screen is answered, ok if it asked for it.
    Answers walletOpened(const std::string &wallet);
    // The person closed the sheet showing `dispatch`. A request it no longer shows stays.
    Answers dismiss(const std::string &dispatch);
    // Drops the requests on screen once intents_module has given up on them: unanswered, since the
    // broker no longer waits. The dispatches dropped, none when they haven't expired.
    std::vector<std::string> expire(std::int64_t now, std::int64_t deadlineMs = kBrokerDeadlineMs);
    // The backend is unloading. Those on screen are answered cancelled: no open was sent for them.
    // Those on an open fail: nobody will hear how it went.
    Answers close();

    // The request on screen: its dispatch and wallet, "" when none waits.
    const std::string &shownDispatch() const { return m_shown.dispatch; }
    const std::string &shownWallet() const { return m_shown.wallet; }
    // When those on screen expire, in ms: the newest one's deadline. 0 when none waits.
    std::int64_t shownDeadline(std::int64_t deadlineMs = kBrokerDeadlineMs) const;
    // The open job requests wait on, "" when none.
    const std::string &job() const { return m_job; }

private:
    struct Request {
        std::string dispatch;
        std::string wallet;
        std::int64_t since = 0;
        bool shown = false;  // on a job: the one the person sent the open from
    };
    Answers dropShown(const std::string &error, const std::string &why);
    Answers dropJob(const std::string &job);

    Request m_shown;
    // Back on screen with m_shown after a mistyped password: the same wallet, answered with it.
    std::vector<Request> m_riders;
    std::string m_job;
    std::vector<Request> m_onJob;
};
