/*
 * mod-forever-journal, Tofu Worldview fork: the PvP tab's figures, server side (JournalTofuPvpFigures.cpp).
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_PVP_FIGURES_H
#define MOD_JOURNAL_TOFU_PVP_FIGURES_H

#include <string>

class Player;

namespace Journal::PvpFigures
{
    // PVPG:<req>: the PvP statistics the tab shows and the honor gained from duels, for the asking character and for each faction of its account.
    void Handle(Player* player, std::string const& req);

    // The duel recording script, from AddJournalTofuPvp().
    void AddScripts();
}

#endif
