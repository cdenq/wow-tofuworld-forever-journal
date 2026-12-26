/*
 * mod-forever-journal, Tofu Worldview fork: the counting rules of achievement progress that need no server (JournalTofuProgress.cpp uses them, tools/progress_rules_test.cpp checks them).
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_PROGRESS_RULES_H
#define MOD_JOURNAL_TOFU_PROGRESS_RULES_H

#include <algorithm>
#include <array>
#include <cstdint>

namespace Journal::Progress::Rules
{
    // By Counters::Side: the viewer, the account's Alliance characters, its Horde characters, every character.
    enum : std::uint8_t { OWN, ALLIANCE, HORDE, ALL, SIDES };
    using Values = std::array<std::uint64_t, SIDES>;

    // Achievement.dbc's faction: 0 Horde, 1 Alliance, -1 both.
    inline bool CanEarn(std::int32_t faction, bool horde)
    {
        return faction != 0 && faction != 1 ? true : (faction == 0) == horde;
    }

    // An achievement of one faction counts only that faction's characters: the other's quests and mounts bring nobody closer to it.
    inline void KeepFaction(Values& values, std::int32_t faction, bool viewerHorde)
    {
        if (faction != 0 && faction != 1)
            return;
        values[faction == 0 ? ALLIANCE : HORDE] = 0;
        values[ALL] = values[faction == 0 ? HORDE : ALLIANCE];
        if (!CanEarn(faction, viewerHorde))
            values[OWN] = 0;
    }

    inline std::uint32_t KeepFaction(std::uint32_t mask, std::int32_t faction, bool viewerHorde)
    {
        Values values = {};
        for (std::uint8_t side = 0; side < SIDES; ++side)
            values[side] = mask >> side & 1;
        KeepFaction(values, faction, viewerHorde);
        std::uint32_t out = 0;
        for (std::uint8_t side = 0; side < SIDES; ++side)
            out |= std::uint32_t(values[side]) << side;
        return out;
    }

    // The core deletes an achievement's progress once it is earned (AchievementMgr::CompletedAchievement), so a side that has earned it (a mask by side) has the whole number.
    inline void MarkEarned(Values& values, std::uint32_t earned, std::uint64_t need)
    {
        for (std::uint8_t side = 0; side < SIDES; ++side)
            if (earned >> side & 1)
                values[side] = std::max(values[side], need);
    }

    // How many of the lists have every one of their things done (Goals::EveryTargets: a bounty target alone, or a squad's members).
    template <typename Lists, typename IsDone>
    std::uint32_t ListsDone(Lists const& lists, IsDone isDone)
    {
        return std::uint32_t(std::count_if(lists.begin(), lists.end(), [&](auto const& list) { return !list.empty() && std::all_of(list.begin(), list.end(), isDone); }));
    }

    // Whether earning an achievement means every criterion is done; not when some of them are enough (10 of 74 tabards).
    inline bool EarnedNeedsAll(std::uint32_t count, std::uint32_t criteria)
    {
        return !count || count >= criteria;
    }

    // How much a criterion asks for (AchievementMgr::IsCompletedCriteria): the data's number, but 75 a rank for a profession's rank, and the core's fixed 9000 for achievement points.
    inline std::uint32_t Need(bool skillRank, bool points, std::uint32_t number)
    {
        return points ? 9000 : skillRank ? number * 75 : std::max<std::uint32_t>(1, number);
    }
}

#endif
