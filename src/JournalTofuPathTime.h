/*
 * mod-forever-journal, Tofu Worldview fork: the time limit of Path of the <class> (JournalTofuPathTime.cpp).
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_PATH_TIME_H
#define MOD_JOURNAL_TOFU_PATH_TIME_H

#include "Define.h"

namespace Journal::PathTime
{
    // mod-retail-achievements' "Path of the Warrior" to "Path of the Warlock", one per class but druid. The internal repo's tools/tofu-achievements/ writes their texts, which name the hours.
    constexpr uint32 FIRST = 9320;
    constexpr uint32 LAST = 9328;
    constexpr uint8 LEVEL = 80;
    constexpr uint32 LIMIT_HOURS = 100;
    constexpr uint32 LIMIT_SECONDS = LIMIT_HOURS * 60 * 60;

    // Whether an achievement is one of them. Sync never copies these: each says how fast one character was.
    constexpr bool Is(uint32 achievement)
    {
        return achievement >= FIRST && achievement <= LAST;
    }

    // Whether a character is within the limit. At level 80 the time spent there is taken off, which leaves the time it took to get there, so a check at a later login gives the answer the level-up gave.
    constexpr bool InTime(uint8 level, uint32 totalSeconds, uint32 secondsAtLevel)
    {
        uint32 const atLevel = level < LEVEL ? 0 : secondsAtLevel < totalSeconds ? secondsAtLevel : totalSeconds;
        return totalSeconds - atLevel <= LIMIT_SECONDS;
    }

    static_assert(InTime(LEVEL, LIMIT_SECONDS, 0) && !InTime(LEVEL, LIMIT_SECONDS + 1, 0));
    static_assert(InTime(LEVEL, LIMIT_SECONDS * 3, LIMIT_SECONDS * 2) && !InTime(LEVEL - 1, LIMIT_SECONDS * 3, LIMIT_SECONDS * 2));

    // Registers the rule; AddJournalTofuSync calls it.
    void AddScripts();
}

#endif
