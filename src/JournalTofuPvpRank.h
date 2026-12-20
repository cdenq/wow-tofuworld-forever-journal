/*
 * mod-forever-journal, Tofu Worldview fork: the vanilla PvP ranks 1 to 14 (PvP silo, item V7).
 *
 * The Journal owns the ranks: their kill thresholds (Journal.PvpRank.KillRequirement.Rank1 to 14),
 * their titles (CharTitles 1 to 14 Alliance, 15 to 28 Horde), and the award. Every character that
 * is not a random or addclass bot earns ranks from its own lifetime honorable kills, at login, at a
 * map change, and after each honorable kill, whatever its progression stage or challenge. Reaching
 * rank N grants the character's team's titles 1 to N, credits the rank achievements, rewards the
 * hidden rank quests 66101 to 66100 + N (they gate mod-individual-progression's officer vendors and
 * doors), and sets the lifetime highest rank. Nothing here ever removes a title or a quest.
 * Moving ranks between characters of an account is the Rank section's Sync (JournalTofuPvp.cpp).
 *
 * mod-individual-progression's own rank system must be off (IndividualProgression.Tofu.VanillaPvpRanks.Enable = 0),
 * or its map-change cleanup takes back titles above the character's own kills by its thresholds.
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_PVP_RANK_H
#define MOD_JOURNAL_TOFU_PVP_RANK_H

#include "Define.h"
#include "SharedDefines.h"

class Player;

namespace Journal::PvpRank
{
    constexpr uint8 RANKS = 14;
    // Rank N's hidden quest is QUEST_BASE + N (66101 to 66114, mod-individual-progression's).
    constexpr uint32 QUEST_BASE = 66100;

    // Journal.PvpRank.Enable: the award at login, map change, and kill. The thresholds below are read either way.
    bool Enabled();

    // Lifetime honorable kills rank 1 to 14 needs (Journal.PvpRank.KillRequirement.Rank<N>); 0 for any other rank.
    uint32 Need(uint8 rank);

    // The rank a number of lifetime honorable kills reaches (0 for none).
    uint8 For(uint32 kills);

    // CharTitles id of rank 1 to 14 for a team (Alliance 1 to 14, Horde 15 to 28); 0 for any other rank or team.
    uint32 Title(uint8 rank, TeamId team);

    // The highest rank title of its own team the character knows (0 for none).
    uint8 Held(Player* player);

    // Grants the character its team's rank titles 1 to rank, credits the rank achievements, rewards the hidden rank
    // quests, and raises the lifetime highest rank. Never removes anything. Returns the number of titles added.
    uint32 Grant(Player* player, uint8 rank);

    // Brings the hidden rank quests and the lifetime highest rank up to the rank titles the character holds (from its
    // own kills or a Sync). The lifetime highest rank is not saved by the core, so this runs at every login.
    void Refresh(Player* player);

    // True for a character that never earns ranks: random and addclass bots.
    bool Excluded(Player* player);
}

// Registers the award's scripts; the loader calls it after AddJournalTofuPvp().
void AddJournalTofuPvpRank();

#endif
