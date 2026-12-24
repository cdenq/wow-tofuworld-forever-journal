/*
 * mod-forever-journal, Tofu Worldview fork: progress toward achievements by character, faction, and account, and the lists of what counts toward one. Commands of the ACH prefix (JournalTofuAchievements.cpp dispatches them; wire in JournalTofuProgress.cpp).
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_PROGRESS_H
#define MOD_JOURNAL_TOFU_PROGRESS_H

#include "Define.h"
#include <string>

class Player;

namespace Journal::Progress
{
    void SendAll(Player* player, std::string const& req);                             // ACHP
    void SendCriteria(Player* player, std::string const& req, uint32 achievement);    // ACHC
    void SendEligible(Player* player, std::string const& req, uint32 achievement);    // ACHL
    void SendPairs(Player* player, std::string const& req);                           // ACHT
}

#endif
