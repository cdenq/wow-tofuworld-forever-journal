/*
 * mod-forever-journal, Tofu Worldview fork: the dungeon and raid achievements (claude/cj/achievements/dungeons.md).
 *
 * IDs: 61610 to 61999. Every boss (Clean Sweep) 61610 to 61659, every rare creature (Rare Sighting) 61670 to 61686, and a meta for each expansion 61690 to 61692; the rest is free. Their rows and names come from the internal repo (tools/tofu-achievements/achievements/dungeons.tsv), and the core completes them: one stock kill criterion a boss or rare creature, counted for good over any number of visits.
 *
 * An encounter without an ordinary kill of one creature has a criterion on a creature that does not exist (Goals::MadeUpAsset), which JournalTofuDungeons.cpp advances for everyone in the instance:
 *   from the credit the instance's own script gives: Majordomo Executus (surrenders), the Illidari Council, the Chess and Opera events of Karazhan, and the Ring of Law of Blackrock Depths
 *   from the death of any one of several creatures: the Edge of Madness of Zul'Gurub, where one of four bosses comes
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_DUNGEONS_H
#define MOD_JOURNAL_TOFU_DUNGEONS_H

#include "Define.h"

namespace Journal::Dungeons
{
    constexpr uint32 FIRST = 61610;
    constexpr uint32 LAST = 61999;

    constexpr bool Is(uint32 achievement) { return achievement >= FIRST && achievement <= LAST; }

    struct Encounter
    {
        uint32 creature = 0;   // the entry the core credits (instance_encounters.creditEntry), or the one that dies
        uint32 map = 0;
        uint32 criterion = 0;
    };

    // Credited by the instance's script.
    constexpr Encounter SCRIPTED[] =
    {
        { 10096, 230, 64114 }, // Ring of Law (High Justice Grimstone)
        { 12018, 409, 64207 }, // Majordomo Executus
        { 16812, 532, 64284 }, // Opera Event (Barnes), whichever play it was
        { 22520, 532, 64289 }, // Chess Event (the status bar)
        { 23426, 564, 64316 }, // The Illidari Council
    };

    // Any one of these.
    constexpr Encounter EITHER[] =
    {
        { 15082, 309, 64187 }, // Edge of Madness: Gri'lek, Hazza'rah, Renataki, and Wushoolay
        { 15083, 309, 64187 },
        { 15084, 309, 64187 },
        { 15085, 309, 64187 },
    };
}

void AddJournalTofuDungeons();

#endif
