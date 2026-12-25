/*
 * mod-forever-journal, Tofu Worldview fork: the PvP tab's Cities, the city leaders each faction hunts (Chris, 2026-12-24).
 * This header is the one home of the list. Wire and rules: the header of JournalTofuPvpBosses.cpp. Who uses it: JournalTofuBounty.cpp records every kill of a boss and knows its spawn, JournalTofuPvpProgress.cpp counts the bosses for completion and gathers their achievements in the LEADERS box, and JournalTofuPvp.cpp dispatches PVPL.
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_PVP_BOSSES_H
#define MOD_JOURNAL_TOFU_PVP_BOSSES_H

#include "Define.h"
#include "SharedDefines.h"
#include <string>
#include <string_view>
#include <vector>

class Player;

namespace Journal::Account
{
    struct Done;
    struct Snapshot;
}

namespace Journal::PvpBosses
{
    struct Boss
    {
        uint32 entry;    // creature_template entry
        TeamId hunters;  // the faction that kills it
    };

    // In the order the page shows them. Entries, names, and spawns read in AzerothCore's base SQL.
    constexpr Boss ALL[] =
    {
        { 29611, TEAM_HORDE },     // King Varian Wrynn, Stormwind City
        { 2784, TEAM_HORDE },      // King Magni Bronzebeard, Ironforge
        { 7999, TEAM_HORDE },      // Tyrande Whisperwind, Darnassus
        { 17468, TEAM_HORDE },     // Prophet Velen, the Exodar
        { 7937, TEAM_HORDE },      // High Tinker Mekkatorque, Ironforge
        { 4949, TEAM_ALLIANCE },   // Thrall, Orgrimmar
        { 3057, TEAM_ALLIANCE },   // Cairne Bloodhoof, Thunder Bluff
        { 10181, TEAM_ALLIANCE },  // Lady Sylvanas Windrunner, Undercity
        { 16802, TEAM_ALLIANCE },  // Lor'themar Theron, Silvermoon City
        { 10540, TEAM_ALLIANCE },  // Vol'jin, Orgrimmar
    };

    // Where a boss spawns, from Bounty's startup scan (JournalTofuBounty.cpp); false when it has no reachable spawn. Never changes after startup.
    bool HomeOf(uint32 entry, uint32& map, uint32& zone);

    // Every boss's entry.
    std::vector<uint32> Entries();

    // The achievements earned by killing bosses and nothing else, in the order of ALL: whoever has one has killed the bosses it names. Found by their criteria, so a new achievement for a boss needs no change here. Built at the first call, on the world thread.
    std::vector<uint32> const& Achievements();

    // The first kill of a boss by a team's characters: the earliest of the recorded kills (KIND_KILL) and the achievements that prove one (KIND_ACHIEVEMENT); the snapshot must hold both for Entries() and Achievements(). False when none has killed it; the date is 0 when none is known.
    bool FirstKill(Account::Snapshot const& snap, uint32 entry, TeamId team, Account::Done& out);

    // PVPL:<req>:<team>: the bosses the team hunts, with its first kills, kill counts, melee damage, and combat spells.
    void Handle(Player* player, std::string const& req, std::vector<std::string_view> const& args);
}

#endif
