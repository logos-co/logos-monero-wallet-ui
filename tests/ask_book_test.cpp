// The asks the backend sends through intents_module (src/ask_book.h), without Qt or Basecamp.
// Built and run by `nix build .#checks.<system>.ask-book`.
#include "ask_book.h"

#include <cstdio>
#include <string>
#include <vector>

static int failures = 0;
#define EXPECT(cond)                                                              \
    do {                                                                          \
        if (!(cond)) {                                                            \
            std::fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); \
            ++failures;                                                           \
        }                                                                         \
    } while (0)

using W = std::vector<AskBook::Withdraw>;

// An ask goes asking, waiting once intents_module took it, then ends once with its result.
static void an_ask_ends_once() {
    AskBook b(2);
    W w;
    const int n = b.ask(0, "h1", w);
    EXPECT(n == 1 && b.at(0).state == "asking" && b.at(0).key == "h1" && w.empty());
    EXPECT(b.requested(0, n, true, true, "d1", "r1", "", w) && b.at(0).state == "waiting");
    EXPECT(b.kindOf("d1") == 0 && b.waiting());
    EXPECT(b.settled(0, n, false, "cancelled") && b.at(0).state == "cancelled" && b.at(0).error == "cancelled");
    EXPECT(!b.settled(0, n, true, ""));  // a second answer changes nothing
    EXPECT(b.at(0).state == "cancelled" && b.kindOf("d1") == -1 && !b.waiting());
}

// intents_module refused it, or didn't answer: then it may hold the ask, and nobody can say.
static void refused_or_unanswered() {
    AskBook b(1);
    W w;
    int n = b.ask(0, "", w);
    EXPECT(b.requested(0, n, true, false, "", "", "not_declared", w) && b.at(0).state == "refused" && b.at(0).error == "not_declared");
    n = b.ask(0, "", w);
    EXPECT(b.requested(0, n, true, false, "", "", "", w) && b.at(0).state == "refused" && b.at(0).error == "failed");
    n = b.ask(0, "", w);
    EXPECT(b.requested(0, n, false, false, "", "", "", w) && b.at(0).state == "unknown" && b.at(0).error.empty());
    EXPECT(!b.settled(0, n, true, ""));  // ended: a result can't be matched to it
    n = b.ask(0, "", w);
    EXPECT(b.unsent(0, n) && b.at(0).state == "error" && b.at(0).error == "unavailable");
    EXPECT(w.empty());
}

// A newer ask withdraws the older one intents_module holds; the older's answer, early or late,
// changes nothing.
static void a_newer_ask_withdraws_the_older() {
    AskBook b(1);
    W w;
    const int first = b.ask(0, "", w);
    EXPECT(b.requested(0, first, true, true, "d1", "r1", "", w));
    const int second = b.ask(0, "", w);
    EXPECT(w.size() == 1 && w[0].handle == "d1" && w[0].receipt == "r1");
    EXPECT(!b.settled(0, first, true, ""));
    EXPECT(b.at(0).n == second && b.at(0).state == "asking");
    // Taken only after the newer ask: withdrawn as it arrives.
    w.clear();
    const int third = b.ask(0, "", w);
    EXPECT(w.empty());  // the second wasn't taken yet
    EXPECT(!b.requested(0, second, true, true, "d2", "r2", "", w) && w.size() == 1 && w[0].handle == "d2");
    EXPECT(b.at(0).n == third && b.at(0).state == "asking");
}

// The kinds are apart: one's answer never ends another.
static void kinds_are_apart() {
    AskBook b(2);
    W w;
    const int a = b.ask(0, "", w), c = b.ask(1, "", w);
    EXPECT(b.requested(0, a, true, true, "d1", "r1", "", w) && b.requested(1, c, true, true, "d2", "r2", "", w));
    EXPECT(b.kindOf("d2") == 1);
    EXPECT(b.settled(1, c, true, "") && b.at(1).state == "ok" && b.at(0).state == "waiting");
}

// intents_module started over: what it held ends as failed, and its answers are no use; an ask
// still waiting for its request call is answered by that call.
static void a_restart_fails_what_intents_module_held() {
    AskBook b(3);
    W w;
    const int a = b.ask(0, "", w), c = b.ask(1, "", w);
    b.ask(2, "", w);
    EXPECT(b.requested(0, a, true, true, "d1", "r1", "", w) && b.requested(1, c, true, true, "d2", "r2", "", w));
    EXPECT(b.settled(1, c, true, ""));
    const std::vector<int> ended = b.restarted();
    EXPECT(ended.size() == 1 && ended[0] == 0);
    EXPECT(b.at(0).state == "error" && b.at(0).error == "failed" && b.at(0).handle.empty());
    EXPECT(b.at(1).state == "ok" && b.at(2).state == "asking");
    EXPECT(!b.settled(0, a, true, ""));
    EXPECT(!b.waiting());
}

// intents_module no longer knows it.
static void a_forgotten_ask_fails() {
    AskBook b(1);
    W w;
    const int n = b.ask(0, "", w);
    EXPECT(b.requested(0, n, true, true, "d1", "r1", "", w));
    EXPECT(b.forgotten(0, n) && b.at(0).state == "error" && b.at(0).error == "failed");
}

// Unloading withdraws what intents_module holds; an answer arriving after is withdrawn too, and
// nothing more is asked.
static void closing_withdraws_everything() {
    AskBook b(2);
    W w;
    const int a = b.ask(0, "", w), c = b.ask(1, "", w);
    EXPECT(b.requested(0, a, true, true, "d1", "r1", "", w));
    const W out = b.close();
    EXPECT(out.size() == 1 && out[0].handle == "d1" && b.closed());
    EXPECT(!b.requested(1, c, true, true, "d2", "r2", "", w) && w.size() == 1 && w[0].handle == "d2");
    w.clear();
    b.ask(0, "", w);
    EXPECT(b.at(0).state == "error" && b.at(0).error == "unavailable" && w.empty());
}

int main() {
    an_ask_ends_once();
    refused_or_unanswered();
    a_newer_ask_withdraws_the_older();
    kinds_are_apart();
    a_restart_fails_what_intents_module_held();
    a_forgotten_ask_fails();
    closing_withdraws_everything();
    if (failures) {
        std::fprintf(stderr, "%d failed\n", failures);
        return 1;
    }
    std::printf("ask book: all passed\n");
    return 0;
}
