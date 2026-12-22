/*
 * mod-forever-journal, Tofu Worldview fork: the PvP tab's Arena sub-tab: queueing without an arena battlemaster, results by arena, best ranks, and the nearest Arena Organizer.
 * Wire and rules: the header of JournalTofuPvpArena.cpp. JournalTofuPvp.cpp's PVP handler dispatches PVPF, PVPQ, and PVPT here.
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_PVP_ARENA_H
#define MOD_JOURNAL_TOFU_PVP_ARENA_H

#include <string>
#include <string_view>
#include <vector>

class Player;

namespace Journal::PvpArena
{
    // PVPQ:<req>:<size>:<mode>: joins the arena queue.
    void HandleQueue(Player* player, std::string const& req, std::vector<std::string_view> const& args);

    // PVPT:<req>: the account's arena record: its characters' teams with their members and banners, peak ratings, best ranks, and rated results per arena and team size.
    void HandleRecord(Player* player, std::string const& req);

    // PVPF:<req>: flags the nearest Arena Organizer on the character's map.
    void HandleOrganizer(Player* player, std::string const& req);

    // The recording scripts, from AddJournalTofuPvp().
    void AddScripts();
}

#endif
