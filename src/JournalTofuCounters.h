/*
 * mod-forever-journal, Tofu Worldview fork: the achievement counters of a whole account, for Statistics and for the achievements' progress bars (claude/cj/achievements.md).
 *
 * A counter is a criterion's progress (character_achievement_progress). Over several characters it adds up for Statistics, except records and levels, where the best one counts (IsBest); byCharacter keeps each character's own, for an achievement's progress, which only one character's counter can complete. Things that are a set (mounts, pets, recipes, quests) are not counted here but as unique things: JournalTofuProgress.cpp.
 *
 * The viewer's counters come from memory, every other character's from the database, so an online altbot lags until its next save.
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_COUNTERS_H
#define MOD_JOURNAL_TOFU_COUNTERS_H

#include "Define.h"
#include <array>
#include <functional>
#include <unordered_map>

class Player;
struct AchievementCriteriaEntry;

namespace Journal::Counters
{
    // Whose counters: the viewer's, the account's characters of one faction, or every character's.
    enum Side : uint8
    {
        SIDE_OWN,
        SIDE_ALLIANCE,
        SIDE_HORDE,
        SIDE_ALL,
        SIDES
    };

    struct Counter
    {
        uint64 sum = 0;
        uint32 best = 0;

        void Add(uint32 value);
    };

    struct Table
    {
        std::unordered_map<uint32, std::array<Counter, 2>> byCriterion; // then by TeamId
        std::unordered_map<uint32, uint32> own;                         // the viewer's, by criterion
        std::unordered_map<uint32, std::unordered_map<uint32, uint32>> byCharacter; // by criterion, then character guid (the viewer's included)

        uint64 Value(AchievementCriteriaEntry const* c, Side side) const;
    };

    // Reads the account's counters and calls back once on the viewer's session; never when the viewer logged out or changed character.
    void Load(Player* viewer, std::function<void(Player* viewer, Table const& table)> callback);
}

#endif
