/*
 * mod-forever-journal, Tofu Worldview fork: the PvP tab's figures, server side (JournalTofuPvpFigures.cpp).
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_PVP_FIGURES_H
#define MOD_JOURNAL_TOFU_PVP_FIGURES_H

#include "Define.h"
#include <string>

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
        BATTLEGROUND_BLOWS = 100,   // + battleground type: honorable killing blows there
        ARENA_BLOWS        = 200,   // + team size: killing blows on enemy players in arenas
        ARENA_KILLS        = 300,   // + team size: honorable kills in arenas
        BATTLEGROUND_DEATHS = 400,  // + battleground type: deaths to enemy players there
    };

    // A player killed another, itself or through a pet (byPet): the killing blow, arena honorable kills, and the victim's death to the opposite faction and to a pet. Map threads.
    void RecordKill(Player* killer, Player* victim, bool byPet);

    // PVPG:<req>: the PvP statistics the tab shows, the Journal's own counts, and the honor gained from duels, for the asking character and for each faction of its account.
    void Handle(Player* player, std::string const& req);

    // The recording scripts, from AddJournalTofuPvp().
    void AddScripts();
    void AddWintergraspScripts();   // JournalTofuPvpWintergrasp.cpp
}

#endif
