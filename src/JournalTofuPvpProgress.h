/*
 * mod-forever-journal, Tofu Worldview fork: the PvP top tab's completion, achievement boxes, Syncs, faction mark totals, and Bounties (PvP silo, build 1, 2026-12-20).
 * Wire and rules: the header of JournalTofuPvpProgress.cpp. JournalTofuPvp.cpp's PVP handler dispatches PVPA, PVPB, PVPC, PVPM, and PVPY here.
 *
 * Horde and Alliance never mix: every count, total, and Sync reads only the account's characters of one team (Journal::Account's roster, shelved characters included).
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_PVP_PROGRESS_H
#define MOD_JOURNAL_TOFU_PVP_PROGRESS_H

#include "Define.h"
#include "SharedDefines.h"
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

class Player;

namespace Journal::Account
{
    struct Character;
    struct Snapshot;
}

namespace Journal::PvpProgress
{
    struct Totals
    {
        uint32 kills = 0;
        uint32 honor = 0;
        uint32 todayKills = 0;
        uint32 todayHonor = 0;
        uint32 yesterdayKills = 0;
        uint32 yesterdayHonor = 0;
    };

    // Lifetime honorable kills and honor held of each character, and its today's and yesterday's kills and honor: online ones from memory (the database lags until the next save), the rest from `characters`, with the day rollover of Player::UpdateHonorFields applied from `logout_time`.
    std::unordered_map<uint32, Totals> LoadTotals(std::vector<Journal::Account::Character> const& characters);

    // The team a request names in its first field (A or H), else the player's own.
    TeamId RequestedTeam(Player* player, std::vector<std::string_view> const& args);

    // PVPA:<req>:<team>: every achievement box and whether the team's characters have each achievement.
    void HandleBoxes(Player* player, std::string const& req, std::vector<std::string_view> const& args);

    // PVPC:<req>: done and total of each PvP sub-tab, for both teams.
    void HandleCompletion(Player* player, std::string const& req);

    // PVPY:<req>:<tab>: Sync of a sub-tab's achievements from the player's own team, up to the player's progression stage.
    void HandleSync(Player* player, std::string const& req, std::vector<std::string_view> const& args);

    // Auto-sync, one switch per sub-tab and character, on by default (Chris, 2026-12-21): player setting AUTO_SYNC_SETTING, index AutoSyncIndex(tab) holds 1 when the character turned it off.
    // tab: 0 rank, 1 bg, 2 arena, 3 world, 4 bounty, 5 combat, 6 bosses (the order of TAB_KEYS in JournalTofuPvpProgress.cpp). Index 0 of the setting is an old opt-in that is no longer read; never reuse it.
    inline std::string const AUTO_SYNC_SETTING = "mod-forever-journal-pvp";
    constexpr uint32 AutoSyncIndex(uint8 tab) { return uint32(tab) + 1; }
    bool AutoSyncOn(Player* player, uint8 tab);
    // Whether an achievement may come by itself: false for one on a PvP sub-tab whose Auto-sync the character turned off. Every other automatic Sync asks this (Journal::Sync).
    bool MayAutoSync(Player* player, uint32 achievement);

    // The achievements about honorable kills that Honor Rank shows beside the ranks (box HONOR), and their Sync, which goes with the ranks' (JournalTofuPvp.cpp). Pulled: how many were given, and how many wait for a later progression stage.
    struct Pulled { uint32 granted = 0; uint32 heldBack = 0; };
    std::vector<uint32> HonorAchievements();
    Pulled SyncHonor(Player* viewer, Journal::Account::Snapshot const& snap);

    // PVPU:<req>[:<tab>:<0/1>]: sets one sub-tab's Auto-sync, then answers every sub-tab's.
    void HandleAutoSync(Player* player, std::string const& req, std::vector<std::string_view> const& args);

    // At login: the Sync of each sub-tab's achievements whose Auto-sync is on, in one account read. The ranks' own runs in JournalTofuPvp.cpp.
    void AutoSyncAtLogin(Player* player);

    // PVPM:<req>:<team>: the player's count and the team's account total of each mark and token in items.
    void HandleMarks(Player* player, std::string const& req, std::vector<std::string_view> const& args, std::vector<uint32> const& items);

    // A bounty target's tier: M map ganker, A assassin, E elite, 0 for everyone else. Any thread.
    char BountyTier(Player* player);

    // The tier the members of a guild have as bounty targets, 0 for every other guild; for characters that are offline.
    char BountyTierOfGuild(uint32 guildId);

    // Every living member of the bounty guilds. Runs a query: world thread only, and not often.
    struct BountyMember { uint32 guid = 0; uint8 race = 0; char tier = 0; uint32 squad = 0; };   // squad: the unit of an elite in a duo or trio (TofuElites), 0 for every other target
    std::vector<BountyMember> BountyMembers();

    // Whether a kill of this player, or a death to it, counts on Bounties: a random bot of the two ganker guilds (while gankers are on) or of the elite guild. Autonomous alts with the gank role are left out. Any thread.
    bool IsBountyTarget(Player* player);

    // PVPB:<req>:<team>: Bounties: the team's enemy map gankers, assassins, and elites, with the team's kills.
    void HandleBounty(Player* player, std::string const& req, std::vector<std::string_view> const& args);

    // The objective tracking scripts (world PvP captures, Silithyst turn-ins), from AddJournalTofuPvp().
    void AddScripts();
}

#endif
