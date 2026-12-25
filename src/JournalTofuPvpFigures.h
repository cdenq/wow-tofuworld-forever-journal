/*
 * mod-forever-journal, Tofu Worldview fork: the PvP tab's figures, server side (JournalTofuPvpFigures.cpp).
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_PVP_FIGURES_H
#define MOD_JOURNAL_TOFU_PVP_FIGURES_H

#include "Define.h"
#include <string>

class Creature;
class Player;

namespace Journal::PvpFigures
{
    // The counts the Journal keeps because the game has none: the ids of KIND_PVP_FIGURE rows in the shared record table and of PVPG's J rows. Never renumber or reuse one.
    enum Figure : uint32
    {
        FACTION_DEATHS     = 1,     // deaths to players of the opposite faction, arenas left out
        HONOR_EARNED       = 2,     // honor earned
        WORKSHOPS          = 3,     // Wintergrasp workshops captured
        TOWERS             = 4,     // Wintergrasp towers destroyed
        WORLD_BLOWS        = 5,     // honorable killing blows in the world, Wintergrasp included
        PET_DEATHS         = 6,     // deaths to a player's pet or totem anywhere, which the game's deaths to other players (1501) leaves out
        PLAYER_KILLS       = 7,     // enemy players killed without an honorable kill for it: too low a level, or in an arena
        NPC_KILLS          = 8,     // NPCs of the enemy faction killed
        NPC_DEATHS         = 9,     // deaths to NPCs of the enemy faction
        BATTLEGROUND_BLOWS = 100,   // + battleground type: honorable killing blows there
        ARENA_BLOWS        = 200,   // + team size: killing blows on enemy players in arenas
        ARENA_KILLS        = 300,   // + team size: honorable kills in arenas
        BATTLEGROUND_DEATHS = 400,  // + battleground type: deaths to enemy players there
        KILLS_ON_DAY = 100000,      // + the day (unix time / DAY, as the core's honor days): PLAYER_KILLS and NPC_KILLS of that day; only today's and yesterday's are kept, and never sent as J rows
    };

    // A player killed another, itself or through a pet (byPet): the killing blow, arena honorable kills, and the victim's death to the opposite faction and to a pet. Map threads.
    void RecordKill(Player* killer, Player* victim, bool byPet);

    // Whether the core gave the killer an honorable kill for this death. Only from the kill hooks of that death; never in an arena.
    bool GaveHonor(Player* killer, Player* victim);

    // A creature died with this player to credit, or killed the player: counts when it belongs to the enemy faction. Map threads.
    void RecordNpcKill(Player* player, Creature* killed);
    void RecordNpcDeath(Creature* killer, Player* killed);

    // A character's PvP kills: its honorable kills and the kills that gave none (PLAYER_KILLS and NPC_KILLS, as extra).
    uint32 PvpKills(Player* player, uint32 extra);

    // At startup: the kills by day before yesterday's.
    void ForgetOldDays();

    // PVPG:<req>: the PvP statistics the tab shows, the Journal's own counts, and the honor gained from duels, for the asking character and for each faction of its account.
    void Handle(Player* player, std::string const& req);

    // The recording scripts, from AddJournalTofuPvp().
    void AddScripts();
    void AddWintergraspScripts();   // JournalTofuPvpWintergrasp.cpp
}

#endif
