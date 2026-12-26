// The counting rules of achievement progress (src/JournalTofuProgressRules.h). Run: g++ -std=c++20 -Wall -Wextra -Isrc tools/progress_rules_test.cpp -o /tmp/progress_rules_test && /tmp/progress_rules_test
#include "JournalTofuProgressRules.h"
#include <cstdio>
#include <set>
#include <vector>

using namespace Journal::Progress::Rules;

static int failed = 0;
#define CHECK(x) do { if (!(x)) { std::printf("FAILED line %d: %s\n", __LINE__, #x); ++failed; } } while (0)

int main()
{
    // One faction's achievement: a Horde character's 100 quests say nothing about an Alliance zone achievement.
    Values v = { 100, 30, 100, 100 };
    KeepFaction(v, 1, true);
    CHECK((v == Values{ 0, 30, 0, 30 }));
    v = { 30, 30, 100, 100 };
    KeepFaction(v, 0, false);
    CHECK((v == Values{ 0, 0, 100, 100 }));
    v = { 30, 30, 100, 100 };
    KeepFaction(v, -1, false);
    CHECK((v == Values{ 30, 30, 100, 100 }));
    CHECK(KeepFaction(12u, 1, false) == 0 && KeepFaction(12u, 0, false) == 12 && KeepFaction(15u, 1, false) == 11 && KeepFaction(13u, 0, true) == 13 && KeepFaction(12u, -1, false) == 12);
    CHECK(CanEarn(0, true) && !CanEarn(0, false) && CanEarn(1, false) && !CanEarn(1, true) && CanEarn(-1, true) && CanEarn(-1, false));

    // Earned: the core deleted the progress, so an earner has the whole number, whatever another character still has.
    v = { 0, 0, 37, 37 };
    MarkEarned(v, 1 | 2 | 8, 100);
    CHECK((v == Values{ 100, 100, 37, 100 }));
    CHECK(EarnedNeedsAll(0, 4) && EarnedNeedsAll(4, 4) && !EarnedNeedsAll(10, 74));

    // It's Over Nine Thousand! has no number in the data.
    CHECK(Need(false, true, 0) == 9000 && Need(true, false, 6) == 450 && Need(false, false, 0) == 1 && Need(false, false, 130) == 130);

    // Every bounty target: a squad counts only once each of its members was killed, and an empty one never.
    std::vector<std::vector<std::uint32_t>> const lists = { { 4 }, { 8 }, { 12, 16 }, { 20, 24, 28 }, {} };
    std::set<std::uint32_t> const killed = { 4, 12, 20, 24, 28 };
    CHECK(ListsDone(lists, [&](std::uint32_t id) { return killed.count(id) != 0; }) == 2);
    CHECK(ListsDone(lists, [](std::uint32_t) { return true; }) == 4 && ListsDone(lists, [](std::uint32_t) { return false; }) == 0);

    std::printf(failed ? "%d check(s) failed\n" : "progress rules test OK\n", failed);
    return failed ? 1 : 0;
}
