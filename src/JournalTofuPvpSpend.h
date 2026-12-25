/*
 * mod-forever-journal, Tofu Worldview fork: the PvP tab's "where to spend" lists: every vendor that takes honor or arena points (JournalTofuPvpSpend.cpp).
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_PVP_SPEND_H
#define MOD_JOURNAL_TOFU_PVP_SPEND_H

#include <string>
#include <string_view>
#include <vector>

class Player;

namespace Journal::PvpSpend
{
    // PVPV:<req>:<H honor | P arena points>[:<vendor>]: the vendors the character can buy from, or with a vendor a flag on the map where it stands.
    void Handle(Player* player, std::string const& req, std::vector<std::string_view> const& args);
}

#endif
