#pragma once

#include <string>
#include <vector>

// The asks an app's backend sends through intents_module, one kind at a time: only the newest of
// a kind counts, and each ends once, as refused, unknown, ok, error or cancelled. Plain C++, so
// tests/ask_book_test.cpp drives it alone; the backend makes the calls and shows the states.
class AskBook {
public:
    struct Ask {
        int n = 0;                    // this kind's asks so far
        std::string state;            // "" (none yet), asking, waiting, refused, unknown, ok, error or cancelled
        std::string error;            // why it did not go through
        std::string key;              // what it asked about, such as a handle
        std::string handle, receipt;  // intents_module's, while it holds the ask
    };
    // An ask intents_module holds that nobody waits for any more: the backend cancels it there, so
    // its provider's late answer is dropped.
    struct Withdraw {
        std::string handle, receipt;
    };

    explicit AskBook(int kinds) : m_asks(kinds) {}

    const Ask &at(int kind) const { return m_asks[kind]; }

    // A new ask of `kind`, about `key`: its number. The older one of the kind, if intents_module
    // holds it, goes into `withdraw`. Once closed, the ask ends at once as an error, unavailable.
    int ask(int kind, const std::string &key, std::vector<Withdraw> &withdraw);

    // intents_module's reply to request() for ask `n`: the call got no reply (`callOk` false:
    // unknown, as intents_module may hold the ask, under a handle this side never learns), it
    // refused (`taken` false, with `error`), or it took the ask.
    // False, changing nothing, when `n` is no longer the kind's newest or the book is closed; a
    // taken one then goes into `withdraw`.
    bool requested(int kind, int n, bool callOk, bool taken, const std::string &handle,
                   const std::string &receipt, const std::string &error, std::vector<Withdraw> &withdraw);
    // Ask `n` was never sent (no intents_module to send it to): it ends as an error, unavailable.
    bool unsent(int kind, int n);

    // The result of ask `n`: settled ok, or with `error` (cancelled, or any other). False when it is
    // no longer the kind's newest, or no longer waiting: an ask ends once.
    bool settled(int kind, int n, bool ok, const std::string &error);

    // intents_module no longer knows ask `n` (unknown_handle): it ends as failed.
    bool forgotten(int kind, int n) { return settled(kind, n, false, "failed"); }

    // intents_module started over, or went away for good: every ask it held ends as failed. The
    // kinds that ended.
    std::vector<int> restarted();

    // The backend unloads: every ask intents_module holds is withdrawn, and nothing more is asked.
    std::vector<Withdraw> close();
    bool closed() const { return m_closed; }

    // The kind of the ask intents_module holds under `handle`; -1 for none.
    int kindOf(const std::string &handle) const;
    // Whether any ask waits for its result.
    bool waiting() const;

private:
    void end(Ask &a, const std::string &state, const std::string &error);

    std::vector<Ask> m_asks;
    bool m_closed = false;
};
