/*
 * mod-forever-journal, Tofu Worldview fork: the zone quest achievements, 61000 to 61409 (Chris, 2026-12-25; claude/cj/achievements.md, Zone quests). This is the one table of their IDs; the internal repo's tools/tofu-achievements/{achievements,criteria}/quests.tsv has the same ones, which tools/goals_test.cpp compares.
 *
 *   No Errand Undone: <zone>       61000 + 2 x place in ZONES + team   every quest Quests lists for the zone (By zone) and the faction, the ones nobody can do here and the ones that go away at a stage included
 *   Odd Jobs: <zone>               61200 + 2 x place + team            a fixed number of the zone's quests on one character; stock criteria (type 11) that the core counts by itself
 *   No Errand Undone: <continent>  61400 + 2 x continent + team        every one of the first kind on that continent; 61408 and 61409 over the four
 * team is TeamId: 0 Alliance, 1 Horde. A new zone goes at the end of ZONES, whatever its continent, so that no ID moves.
 *
 * The first and the last kind are counted over the account's characters of the faction together (JournalTofuGoalsQuests.cpp), because class, race, and either-or quests keep one character from ever having them all. What a zone asks for is read from the Journal's quest index at each server start, so it follows every change there.
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_GOALS_QUESTS_H
#define MOD_JOURNAL_TOFU_GOALS_QUESTS_H

#include "Define.h"
#include "SharedDefines.h"
#include <vector>

namespace Journal::ZoneQuests
{
    enum Continent : uint8 { EASTERN_KINGDOMS, KALIMDOR, OUTLAND, NORTHREND, CONTINENTS };

    // every, some: which factions have No Errand Undone and Odd Jobs there, 1 Alliance + 2 Horde.
    struct Zone { uint32 id; Continent continent; uint8 every; uint8 some; };

    // By name within each continent. The Isle of Quel'Danas and the Caverns of Time count as Outland, the Scarlet Enclave as Northrend (Chris, 2026-12-25).
    constexpr Zone ZONES[] =
    {
        { 36, EASTERN_KINGDOMS, 3, 1 }, // Alterac Mountains
        { 45, EASTERN_KINGDOMS, 3, 3 }, // Arathi Highlands
        { 3, EASTERN_KINGDOMS, 3, 3 }, // Badlands
        { 25, EASTERN_KINGDOMS, 3, 0 }, // Blackrock Mountain
        { 4, EASTERN_KINGDOMS, 3, 3 }, // Blasted Lands
        { 46, EASTERN_KINGDOMS, 3, 1 }, // Burning Steppes
        { 41, EASTERN_KINGDOMS, 3, 0 }, // Deadwind Pass
        { 1, EASTERN_KINGDOMS, 1, 1 }, // Dun Morogh
        { 10, EASTERN_KINGDOMS, 1, 1 }, // Duskwood
        { 139, EASTERN_KINGDOMS, 3, 3 }, // Eastern Plaguelands
        { 12, EASTERN_KINGDOMS, 1, 1 }, // Elwynn Forest
        { 3430, EASTERN_KINGDOMS, 2, 2 }, // Eversong Woods
        { 3433, EASTERN_KINGDOMS, 2, 2 }, // Ghostlands
        { 267, EASTERN_KINGDOMS, 3, 3 }, // Hillsbrad Foothills
        { 1537, EASTERN_KINGDOMS, 1, 0 }, // Ironforge
        { 38, EASTERN_KINGDOMS, 1, 1 }, // Loch Modan
        { 44, EASTERN_KINGDOMS, 1, 1 }, // Redridge Mountains
        { 51, EASTERN_KINGDOMS, 3, 3 }, // Searing Gorge
        { 3487, EASTERN_KINGDOMS, 2, 0 }, // Silvermoon City
        { 130, EASTERN_KINGDOMS, 2, 2 }, // Silverpine Forest
        { 1519, EASTERN_KINGDOMS, 1, 0 }, // Stormwind City
        { 33, EASTERN_KINGDOMS, 3, 3 }, // Stranglethorn Vale
        { 8, EASTERN_KINGDOMS, 3, 3 }, // Swamp of Sorrows
        { 47, EASTERN_KINGDOMS, 3, 3 }, // The Hinterlands
        { 85, EASTERN_KINGDOMS, 2, 2 }, // Tirisfal Glades
        { 1497, EASTERN_KINGDOMS, 2, 0 }, // Undercity
        { 28, EASTERN_KINGDOMS, 3, 3 }, // Western Plaguelands
        { 40, EASTERN_KINGDOMS, 1, 1 }, // Westfall
        { 11, EASTERN_KINGDOMS, 1, 1 }, // Wetlands
        { 331, KALIMDOR, 3, 3 }, // Ashenvale
        { 16, KALIMDOR, 3, 3 }, // Azshara
        { 3524, KALIMDOR, 1, 1 }, // Azuremyst Isle
        { 3525, KALIMDOR, 1, 1 }, // Bloodmyst Isle
        { 148, KALIMDOR, 1, 1 }, // Darkshore
        { 1657, KALIMDOR, 1, 0 }, // Darnassus
        { 405, KALIMDOR, 3, 3 }, // Desolace
        { 14, KALIMDOR, 2, 2 }, // Durotar
        { 15, KALIMDOR, 3, 3 }, // Dustwallow Marsh
        { 361, KALIMDOR, 3, 3 }, // Felwood
        { 357, KALIMDOR, 3, 3 }, // Feralas
        { 493, KALIMDOR, 3, 0 }, // Moonglade
        { 215, KALIMDOR, 2, 2 }, // Mulgore
        { 1637, KALIMDOR, 2, 0 }, // Orgrimmar
        { 1377, KALIMDOR, 3, 3 }, // Silithus
        { 406, KALIMDOR, 3, 3 }, // Stonetalon Mountains
        { 440, KALIMDOR, 3, 3 }, // Tanaris
        { 141, KALIMDOR, 1, 1 }, // Teldrassil
        { 17, KALIMDOR, 3, 3 }, // The Barrens
        { 3557, KALIMDOR, 1, 0 }, // The Exodar
        { 400, KALIMDOR, 3, 3 }, // Thousand Needles
        { 1638, KALIMDOR, 2, 0 }, // Thunder Bluff
        { 490, KALIMDOR, 3, 3 }, // Un'Goro Crater
        { 618, KALIMDOR, 3, 3 }, // Winterspring
        { 3522, OUTLAND, 3, 0 }, // Blade's Edge Mountains
        { 1941, OUTLAND, 3, 0 }, // Caverns of Time
        { 3483, OUTLAND, 3, 0 }, // Hellfire Peninsula
        { 4080, OUTLAND, 3, 0 }, // Isle of Quel'Danas
        { 3518, OUTLAND, 3, 0 }, // Nagrand
        { 3523, OUTLAND, 3, 0 }, // Netherstorm
        { 3520, OUTLAND, 3, 0 }, // Shadowmoon Valley
        { 3703, OUTLAND, 3, 0 }, // Shattrath City
        { 3519, OUTLAND, 3, 0 }, // Terokkar Forest
        { 3521, OUTLAND, 3, 0 }, // Zangarmarsh
        { 3537, NORTHREND, 3, 0 }, // Borean Tundra
        { 4395, NORTHREND, 3, 0 }, // Dalaran
        { 65, NORTHREND, 3, 0 }, // Dragonblight
        { 394, NORTHREND, 3, 0 }, // Grizzly Hills
        { 495, NORTHREND, 3, 0 }, // Howling Fjord
        { 210, NORTHREND, 3, 0 }, // Icecrown
        { 4298, NORTHREND, 3, 0 }, // Plaguelands: The Scarlet Enclave
        { 3711, NORTHREND, 3, 0 }, // Sholazar Basin
        { 67, NORTHREND, 3, 0 }, // The Storm Peaks
        { 4197, NORTHREND, 3, 0 }, // Wintergrasp
        { 66, NORTHREND, 3, 0 }, // Zul'Drak
    };
    constexpr uint32 ZONE_COUNT = sizeof(ZONES) / sizeof(ZONES[0]);

    constexpr uint32 FIRST_EVERY = 61000;
    constexpr uint32 FIRST_SOME = 61200;
    constexpr uint32 FIRST_META = 61400;
    constexpr uint32 LAST_META = FIRST_META + 2 * CONTINENTS + 1;
    constexpr uint32 FIRST_EVERY_CRITERION = 62000;
    static_assert(FIRST_EVERY + 2 * ZONE_COUNT <= FIRST_SOME && FIRST_SOME + 2 * ZONE_COUNT <= FIRST_META);

    constexpr bool Has(uint8 sides, uint32 team) { return (sides >> team) & 1; }

    // No Errand Undone of a zone.
    constexpr bool IsEvery(uint32 achievement)
    {
        return achievement >= FIRST_EVERY && achievement < FIRST_EVERY + 2 * ZONE_COUNT && Has(ZONES[(achievement - FIRST_EVERY) / 2].every, (achievement - FIRST_EVERY) % 2);
    }
    // Odd Jobs of a zone.
    constexpr bool IsSome(uint32 achievement)
    {
        return achievement >= FIRST_SOME && achievement < FIRST_SOME + 2 * ZONE_COUNT && Has(ZONES[(achievement - FIRST_SOME) / 2].some, (achievement - FIRST_SOME) % 2);
    }
    // No Errand Undone of a continent, or of all four.
    constexpr bool IsMeta(uint32 achievement) { return achievement >= FIRST_META && achievement <= LAST_META; }
    constexpr bool Is(uint32 achievement) { return IsEvery(achievement) || IsSome(achievement) || IsMeta(achievement); }
    // Counted over the account's characters of the faction together.
    constexpr bool IsShared(uint32 achievement) { return IsEvery(achievement) || IsMeta(achievement); }

    constexpr uint32 Every(uint32 place, uint32 team) { return place < ZONE_COUNT && Has(ZONES[place].every, team) ? FIRST_EVERY + 2 * place + team : 0; }
    // continent CONTINENTS: the one over all four.
    constexpr uint32 Meta(uint32 continent, uint32 team) { return FIRST_META + 2 * continent + team; }
    constexpr uint32 CriterionOfEvery(uint32 achievement) { return achievement - FIRST_EVERY + FIRST_EVERY_CRITERION; }
    constexpr Zone const& ZoneOf(uint32 every) { return ZONES[(every - FIRST_EVERY) / 2]; }

    // What a meta is made of.
    inline std::vector<uint32> PartsOf(uint32 meta)
    {
        std::vector<uint32> out;
        uint32 const continent = (meta - FIRST_META) / 2, team = (meta - FIRST_META) % 2;
        if (continent == CONTINENTS)
            for (uint32 c = 0; c < CONTINENTS; ++c)
                out.push_back(Meta(c, team));
        else
            for (uint32 place = 0; place < ZONE_COUNT; ++place)
                if (uint32 const id = ZONES[place].continent == continent ? Every(place, team) : 0)
                    out.push_back(id);
        return out;
    }

    // The quests an IsEvery achievement asks for; empty while the quest index is off (Journal.Quests.Enable) or not built yet. Set once at startup. Any thread.
    std::vector<uint32> const& QuestsOf(uint32 achievement);

    // The progression stage from which all of them can be done; before the quest index is built, the stage the zone opens at.
    uint8 EraOf(uint32 achievement);
}

// Registers the counter, the guard, and the grants; the loader calls it.
void AddJournalTofuGoalsQuests();

#endif
