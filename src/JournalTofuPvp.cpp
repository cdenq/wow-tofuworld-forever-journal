/*
 * mod-forever-journal, Tofu Worldview fork: the PvP tab, server side (batch dec18-journal, wave 3, from T8's spec). Addon side: addon/Journal/TofuPvp.lua.
 *
 * The client already has the character's titles, achievements, statistics, and Feats of Strength. What only the server knows, or knows reliably, is sent here:
 *
 *   PVP:<req>  -> PVPR:<req>:<rows>:<team A|H>, PVPD rows, PVPE
 *       S,<honor>,<honor cap>,<arena points>,<arena cap>,<lifetime honorable kills>,<today>,<yesterday>,<arena season>
 *       W,<loaded 0/1>,<defender A|H|N>,<war 0/1>,<seconds to the next change>,<locked 0/1>,<era>          Wintergrasp (BattlefieldMgr)
 *       T,<slot>,<size>,<rating>,<week games>,<week wins>,<season games>,<season wins>,<rank>,<name>      an arena team of the character
 *       M,<slot>,<class>,<personal rating>,<season games>,<season wins>,<name>                            a member of that team
 *       B,<type>,<map>,<min level>,<max level>,<played statistic>,<won statistic>,<locked 0/1>,<era>,<name>  a battleground
 *       A,<locked 0/1>,<era>                                                                               the arena brackets
 *       Z,<key>,<zone>,<loaded 0/1>,<locked 0/1>,<era>,<name>                                              a world PvP zone (OutdoorPvPMgr)
 *       C,<item>,<count>,<group>,<name>                                                                    a PvP currency the character holds or can earn
 *
 * Statistics are counter achievements whose one criterion plays or wins on the battleground's map; the addon reads their values with GetStatistic, as the stock window does. 0 when none is found.
 * The capture state of the world PvP zones other than Wintergrasp lives inside each zone's script (OPvPCapturePoint, protected) with no public accessor, so only whether the zone runs is sent; the addon shows the zone's own world state lines while the player is in it.
 *
 * Released under the MIT License.
 */

#include "Journal.h"
#include "JournalSources.h"
#include "JournalTofu.h"
#include "AchievementMgr.h"
#include "AreaDefines.h"
#include "ArenaSeasonMgr.h"
#include "ArenaTeam.h"
#include "ArenaTeamMgr.h"
#include "Battlefield.h"
#include "BattlefieldMgr.h"
#include "BattlegroundMgr.h"
#include "DBCStores.h"
#include "Log.h"
#include "ObjectMgr.h"
#include "OutdoorPvPMgr.h"
#include "Player.h"
#include "World.h"
#include <algorithm>
#include <string>
#include <vector>

namespace
{
    using namespace Journal;

    struct Battleground
    {
        BattlegroundTypeId type;
        uint32 map;
    };

    // In the order the stock window lists them.
    Battleground const BATTLEGROUNDS[] =
    {
        { BATTLEGROUND_WS, 489 },
        { BATTLEGROUND_AB, 529 },
        { BATTLEGROUND_AV, 30 },
        { BATTLEGROUND_EY, 566 },
        { BATTLEGROUND_SA, 607 },
        { BATTLEGROUND_IC, 628 },
    };

    // Nagrand Arena: the arena brackets open with it.
    constexpr uint32 ARENA_MAP = 559;

    struct Zone
    {
        char const* key;
        uint32 map;
        uint32 zone;
    };

    // The OutdoorPvP scripts of the core (src/server/scripts/OutdoorPvP), by the zone each registers.
    Zone const ZONES[] =
    {
        { "HP", 530, AREA_HELLFIRE_PENINSULA },
        { "ZM", 530, AREA_ZANGARMARSH },
        { "TF", 530, AREA_TEROKKAR_FOREST },
        { "NA", 530, AREA_NAGRAND },
        { "EP", 0, AREA_EASTERN_PLAGUELANDS },
        { "SI", 1, AREA_SILITHUS },
        { "GH", 571, AREA_GRIZZLY_HILLS },
    };

    struct Currency
    {
        uint32 item;
        char const* group;   // what the addon files it under: the battleground's type, WG, or the world PvP zone's key
        char const* expect;  // a word the item's name must hold; the item is left out (with a log line) when it doesn't
    };

    // Item ids from recall, checked against item_template at startup by name.
    Currency const CURRENCIES[] =
    {
        { 20558, "2", "Warsong" },
        { 20559, "3", "Arathi" },
        { 20560, "1", "Alterac" },
        { 29024, "7", "Eye of the Storm" },
        { 42425, "9", "Strand" },
        { 47395, "30", "Isle of Conquest" },
        { 43589, "WG", "Wintergrasp" },
        { 43228, "WG", "Stone Keeper" },
        { 24579, "HP", "Honor Hold" },
        { 24581, "HP", "Thrallmar" },
        { 26045, "NA", "Halaa Battle" },
        { 26044, "NA", "Halaa Research" },
        { 28558, "TF", "Spirit Shard" },
        { 37836, "GH", "Venture Coin" },
    };

    struct Stats
    {
        uint32 played = 0;
        uint32 won = 0;
    };

    bool sBuilt = false;
    std::vector<Stats> sStats;          // by BATTLEGROUNDS index
    std::vector<Currency> sCurrencies;  // the ones whose item checks out

    void Build()
    {
        if (sBuilt)
            return;
        sBuilt = true;

        sStats.assign(std::size(BATTLEGROUNDS), Stats());
        for (uint32 id = 0; id < sAchievementStore.GetNumRows(); ++id)
        {
            AchievementEntry const* ach = sAchievementStore.LookupEntry(id);
            if (!ach || !(ach->flags & ACHIEVEMENT_FLAG_COUNTER))
                continue;
            AchievementCriteriaEntryList const* criteria = sAchievementMgr->GetAchievementCriteriaByAchievement(id);
            if (!criteria || criteria->size() != 1)
                continue;
            AchievementCriteriaEntry const* c = criteria->front();
            for (std::size_t i = 0; i < std::size(BATTLEGROUNDS); ++i)
            {
                if (c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_BATTLEGROUND && c->complete_battleground.mapID == BATTLEGROUNDS[i].map && !sStats[i].played)
                    sStats[i].played = id;
                else if (c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_WIN_BG && c->win_bg.bgMapID == BATTLEGROUNDS[i].map && !sStats[i].won)
                    sStats[i].won = id;
            }
        }

        sCurrencies.clear();
        for (Currency const& c : CURRENCIES)
        {
            ItemTemplate const* proto = sObjectMgr->GetItemTemplate(c.item);
            if (!proto || proto->Name1.find(c.expect) == std::string::npos)
            {
                LOG_ERROR("module", "mod-forever-journal: PvP tab: item {} is not the expected \"{}\" item; left out of Currencies", c.item, c.expect);
                continue;
            }
            sCurrencies.push_back(c);
        }
    }

    char TeamLetter(TeamId team)
    {
        return team == TEAM_ALLIANCE ? 'A' : team == TEAM_HORDE ? 'H' : 'N';
    }

    std::string LockFields(Player* player, uint8 era)
    {
        return std::string(Era::Locked(player, era) ? "1" : "0") + "," + std::to_string(era);
    }

    void HandlePvp(Player* player, std::string_view /*command*/, std::string const& req, std::vector<std::string_view> const& /*args*/)
    {
        Build();
        std::string const header = "PVPD:" + req;
        std::vector<std::string> rows;

        // Today's honorable kills in the low half, yesterday's in the high half (Player::UpdateHonorFields).
        uint32 kills = player->GetUInt32Value(PLAYER_FIELD_KILLS);
        uint16 today = PAIR32_LOPART(kills);
        uint16 yesterday = PAIR32_HIPART(kills);
        rows.push_back("S," + std::to_string(player->GetHonorPoints()) + "," + std::to_string(sWorld->getIntConfig(CONFIG_MAX_HONOR_POINTS))
            + "," + std::to_string(player->GetArenaPoints()) + "," + std::to_string(sWorld->getIntConfig(CONFIG_MAX_ARENA_POINTS))
            + "," + std::to_string(player->GetUInt32Value(PLAYER_FIELD_LIFETIME_HONORABLE_KILLS)) + "," + std::to_string(today) + "," + std::to_string(yesterday)
            + "," + std::to_string(sArenaSeasonMgr->GetCurrentSeason()));

        {
            Battlefield* wg = sBattlefieldMgr->GetBattlefieldByBattleId(BATTLEFIELD_BATTLEID_WG);
            bool loaded = wg && wg->IsEnabled();
            rows.push_back(std::string("W,") + (loaded ? "1" : "0") + "," + (loaded ? TeamLetter(wg->GetDefenderTeam()) : 'N') + "," + (loaded && wg->IsWarTime() ? "1" : "0")
                + "," + std::to_string(loaded ? wg->GetTimer() / IN_MILLISECONDS : 0) + "," + LockFields(player, Era::Zone(571, AREA_WINTERGRASP)));
        }

        for (uint8 slot = 0; slot < MAX_ARENA_SLOT; ++slot)
        {
            uint32 teamId = player->GetArenaTeamId(slot);
            ArenaTeam* team = teamId ? sArenaTeamMgr->GetArenaTeamById(teamId) : nullptr;
            if (!team)
                continue;
            ArenaTeamStats const& s = team->GetStats();
            rows.push_back("T," + std::to_string(slot) + "," + std::to_string(team->GetType()) + "," + std::to_string(s.Rating) + "," + std::to_string(s.WeekGames) + "," + std::to_string(s.WeekWins)
                + "," + std::to_string(s.SeasonGames) + "," + std::to_string(s.SeasonWins) + "," + std::to_string(s.Rank) + "," + Escape(team->GetName(), 30));
            for (ArenaTeamMember const& m : team->GetMembers())
                rows.push_back("M," + std::to_string(slot) + "," + std::to_string(m.Class) + "," + std::to_string(m.PersonalRating) + "," + std::to_string(m.SeasonGames)
                    + "," + std::to_string(m.SeasonWins) + "," + Escape(m.Name, 24));
        }

        for (std::size_t i = 0; i < std::size(BATTLEGROUNDS); ++i)
        {
            Battleground const& bg = BATTLEGROUNDS[i];
            BattlegroundTemplate const* t = sBattlegroundMgr->GetBattlegroundTemplateByTypeId(bg.type);
            uint32 minLevel = t ? t->MinLevel : 0;
            uint32 maxLevel = t ? t->MaxLevel : 0;
            std::string name = t && t->BattlemasterEntry ? DbcString(t->BattlemasterEntry->name) : Index::MapName(bg.map);
            rows.push_back("B," + std::to_string(bg.type) + "," + std::to_string(bg.map) + "," + std::to_string(minLevel) + "," + std::to_string(maxLevel)
                + "," + std::to_string(sStats[i].played) + "," + std::to_string(sStats[i].won) + "," + LockFields(player, Era::Map(bg.map)) + "," + Escape(name, 40));
        }

        rows.push_back("A," + LockFields(player, Era::Map(ARENA_MAP)));

        for (Zone const& z : ZONES)
            rows.push_back(std::string("Z,") + z.key + "," + std::to_string(z.zone) + "," + (sOutdoorPvPMgr->GetOutdoorPvPToZoneId(z.zone) ? "1" : "0")
                + "," + LockFields(player, Era::Zone(z.map, z.zone)) + "," + Escape(Index::AreaName(z.zone), 40));

        for (Currency const& c : sCurrencies)
        {
            ItemTemplate const* proto = sObjectMgr->GetItemTemplate(c.item);
            rows.push_back("C," + std::to_string(c.item) + "," + std::to_string(player->GetItemCount(c.item, true)) + "," + c.group + "," + Escape(proto ? proto->Name1 : "-", 40));
        }

        Send(player, "PVPR:" + req + ":" + std::to_string(rows.size()) + ":" + TeamLetter(player->GetTeamId()));
        SendRows(player, header, rows);
        Send(player, "PVPE:" + req);
    }
}

void AddJournalTofuPvp()
{
    // One short list, read live each time the tab opens.
    Journal::RegisterCommand("PVP", HandlePvp, 1.0f);
}
