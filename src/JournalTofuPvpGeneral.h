/*
 * mod-forever-journal, Tofu Worldview fork: the PvP tab's General sub-tab, server side (JournalTofuPvpGeneral.cpp).
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_PVP_GENERAL_H
#define MOD_JOURNAL_TOFU_PVP_GENERAL_H

#include <string>

class Player;

namespace Journal::PvpGeneral
{
    // PVPG:<req>: every PvP statistic and the honor gained from duels, for the asking character and for each faction of its account.
    void HandleStatistics(Player* player, std::string const& req);

    // The duel recording script, from AddJournalTofuPvp().
    void AddScripts();
}

#endif
