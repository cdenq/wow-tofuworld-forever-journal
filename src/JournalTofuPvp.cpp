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
 *       G,<valid 0/1>,<run on 0/1>,<seconds to the next run>,<chests up>,<locked 0/1>,<era>               the Gurubashi Arena chest (game event 16)
 *       V,<event>,<on 0/1>,<seconds to its end, or to its next start>,<name>                              a Call to Arms battleground weekend
 *
 *   PVPH:<req> -> PVPHR:<req>:<rows>:<gankers on 0/1>, PVPHD rows, PVPHE: the Hunter List (V2)
 *       N,<tier M|A>,<guild name>                                                                          a ganker guild (map gankers, assassins)
 *       H,<tier M|A>,<guid>,<level>,<class>,<race>,<online 0/1>,<hunting 0/1>,<kills>,<deaths>,<first kill>,<zone>,<name>  a ganker
 *
 * Statistics are counter achievements whose one criterion plays or wins on the battleground's map; the addon reads their values with GetStatistic, as the stock window does. 0 when none is found.
 * The Hunter List: the random bots of mod-autonomous-altbots' two ganker guilds (the playerbots fork's GankSettings), and the character's kills of and deaths to each, counted from install in mod_forever_journal_tofu_pvp_kills. A kill counts when one side is a real player and the other a map ganker or assassin, killer and victim themselves; a pet's or totem's kill counts for its owner. No group credit.
 * The Gurubashi Arena chest: game event 16 starts every 180 minutes; Short John Mithril's SmartAI walks his path and summons the Arena Treasure Chest (gameobject 179697) at waypoint 19. The chests in the world are counted as they are added and removed.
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
#include "DatabaseEnv.h"
#include "GameEventMgr.h"
#include "GameTime.h"
#include "Guild.h"
#include "GuildMgr.h"
#include "ObjectAccessor.h"
#include "ScriptMgr.h"
#include "BattlefieldMgr.h"
#include "BattlegroundMgr.h"
#include "DBCStores.h"
#include "Log.h"
#include "ObjectMgr.h"
#include "OutdoorPvPMgr.h"
#include "Player.h"
#include "World.h"
#include <algorithm>
#include <atomic>
#include <unordered_map>
#include <string>
#include <vector>

#if __has_include("TofuAutonomousAlt.h") && __has_include("RandomPlayerbotMgr.h")
#include "RandomPlayerbotMgr.h"
#include "TofuAutonomousAlt.h"
#define TOFU_PVP_HAS_GANKERS 1
#endif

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

    constexpr uint16 GURUBASHI_EVENT = 16;          // Gurubashi Arena Booty Run
    constexpr uint32 GURUBASHI_CHEST = 179697;      // Arena Treasure Chest
    constexpr uint32 STRANGLETHORN_ZONE = 33;

    // Call to Arms weekends: Alterac Valley, Warsong Gulch, Arathi Basin, Eye of the Storm, Strand of the Ancients, Isle of Conquest.
    uint16 const CALL_TO_ARMS[] = { 18, 19, 20, 21, 53, 54 };

    std::atomic<int32> sChestsUp{0};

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

    // Seconds until the event next starts (or ends, when `toEnd` and it is on), from its schedule; -1 when it has none.
    int64 EventDelay(uint16 id, bool toEnd)
    {
        GameEventMgr::GameEventDataMap const& events = sGameEventMgr->GetEventMap();
        if (id >= events.size())
            return -1;
        GameEventData const& e = events[id];
        if (!e.isValid() || !e.Occurence || !e.Length)
            return -1;
        time_t now = GameTime::GetGameTime().count();
        if (now > e.End)
            return -1;
        if (e.Start > now)
            return int64(e.Start - now);
        int64 period = int64(e.Occurence) * MINUTE;
        int64 into = int64(now - e.Start) % period;
        if (toEnd && into < int64(e.Length) * MINUTE)
            return int64(e.Length) * MINUTE - into;
        return period - into;
    }

    bool EventValid(uint16 id)
    {
        GameEventMgr::GameEventDataMap const& events = sGameEventMgr->GetEventMap();
        return id < events.size() && events[id].isValid();
    }

    std::string EventName(uint16 id)
    {
        GameEventMgr::GameEventDataMap const& events = sGameEventMgr->GetEventMap();
        return id < events.size() ? events[id].Description : std::string();
    }

    // A real player: not a random or addclass bot (altbots count).
    bool RealPlayer(Player* player)
    {
        if (!player)
            return false;
#ifdef TOFU_PVP_HAS_GANKERS
        if (sRandomPlayerbotMgr.IsRandomBot(player) || sRandomPlayerbotMgr.IsAddclassBot(player))
            return false;
#endif
        return true;
    }

    // A map ganker or an assassin (random bots of the two ganker guilds); autonomous alts with the gank role are left out.
    bool RandomGanker(Player* player)
    {
#ifdef TOFU_PVP_HAS_GANKERS
        if (!player)
            return false;
        TofuAutonomousAlt::GankTier tier = TofuAutonomousAlt::GetGankTier(player);
        return tier == TofuAutonomousAlt::GankTier::MAP || tier == TofuAutonomousAlt::GankTier::ASSASSIN;
#else
        (void)player;
        return false;
#endif
    }

    // Map threads: one row per character and ganker.
    void RecordPvpKill(Player* killer, Player* victim)
    {
        if (!killer || !victim || killer == victim)
            return;
        uint32 now = uint32(GameTime::GetGameTime().count());
        if (RealPlayer(killer) && RandomGanker(victim))
            CharacterDatabase.Execute("INSERT INTO `mod_forever_journal_tofu_pvp_kills` (`guid`, `ganker`, `kills`, `deaths`, `first_kill`, `last_time`) VALUES ({}, {}, 1, 0, {}, {}) "
                "ON DUPLICATE KEY UPDATE `kills` = `kills` + 1, `first_kill` = IF(`first_kill` = 0, VALUES(`first_kill`), `first_kill`), `last_time` = VALUES(`last_time`)",
                killer->GetGUID().GetCounter(), victim->GetGUID().GetCounter(), now, now);
        else if (RealPlayer(victim) && RandomGanker(killer))
            CharacterDatabase.Execute("INSERT INTO `mod_forever_journal_tofu_pvp_kills` (`guid`, `ganker`, `kills`, `deaths`, `first_kill`, `last_time`) VALUES ({}, {}, 0, 1, 0, {}) "
                "ON DUPLICATE KEY UPDATE `deaths` = `deaths` + 1, `last_time` = VALUES(`last_time`)",
                victim->GetGUID().GetCounter(), killer->GetGUID().GetCounter(), now);
    }

    void HandleHunters(Player* player, std::string const& req)
    {
        std::string const header = "PVPHD:" + req;
        std::vector<std::string> rows;
        bool on = false;
#ifdef TOFU_PVP_HAS_GANKERS
        TofuAutonomousAlt::GankSettings settings = TofuAutonomousAlt::GetGankSettings();
        on = settings.enable;
        struct GuildRef { char tier; uint32 id; };
        GuildRef const guilds[] = { { 'M', settings.mapGankerGuildId }, { 'A', settings.assassinGuildId } };
        std::string ids;
        for (GuildRef const& g : guilds)
        {
            if (!g.id)
                continue;
            if (Guild* guild = sGuildMgr->GetGuildById(g.id))
                rows.push_back(std::string("N,") + g.tier + "," + Escape(guild->GetName(), 30));
            ids += (ids.empty() ? "" : ",") + std::to_string(g.id);
        }

        struct Record { uint32 kills = 0; uint32 deaths = 0; uint32 first = 0; };
        std::unordered_map<uint32, Record> records;
        if (QueryResult result = CharacterDatabase.Query("SELECT `ganker`, `kills`, `deaths`, `first_kill` FROM `mod_forever_journal_tofu_pvp_kills` WHERE `guid` = {}", player->GetGUID().GetCounter()))
            do
            {
                Field* f = result->Fetch();
                records[f[0].Get<uint32>()] = { f[1].Get<uint32>(), f[2].Get<uint32>(), f[3].Get<uint32>() };
            } while (result->NextRow());

        if (!ids.empty())
            if (QueryResult result = CharacterDatabase.Query("SELECT c.`guid`, c.`name`, c.`level`, c.`class`, c.`race`, gm.`guildid` FROM `guild_member` gm JOIN `characters` c ON c.`guid` = gm.`guid` WHERE gm.`guildid` IN ({})", ids))
                do
                {
                    Field* f = result->Fetch();
                    uint32 guid = f[0].Get<uint32>();
                    char tier = f[5].Get<uint32>() == settings.assassinGuildId ? 'A' : 'M';
                    Player* bot = ObjectAccessor::FindPlayerByLowGUID(guid);
                    bool online = bot && bot->IsInWorld();
                    bool hunting = online && TofuAutonomousAlt::IsHunting(bot);
                    uint32 level = online ? bot->GetLevel() : f[2].Get<uint8>();
                    Record const& r = records[guid];
                    rows.push_back(std::string("H,") + tier + "," + std::to_string(guid) + "," + std::to_string(level) + "," + std::to_string(f[3].Get<uint8>()) + "," + std::to_string(f[4].Get<uint8>())
                        + "," + (online ? "1" : "0") + "," + (hunting ? "1" : "0") + "," + std::to_string(r.kills) + "," + std::to_string(r.deaths) + "," + std::to_string(r.first)
                        + "," + Escape(hunting ? Index::AreaName(bot->GetZoneId()) : std::string("-"), 30) + "," + Escape(f[1].Get<std::string>(), 16));
                } while (result->NextRow());
#endif
        Send(player, "PVPHR:" + req + ":" + std::to_string(rows.size()) + ":" + (on ? "1" : "0"));
        SendRows(player, header, rows);
        Send(player, "PVPHE:" + req);
    }

    void HandlePvp(Player* player, std::string_view command, std::string const& req, std::vector<std::string_view> const& /*args*/)
    {
        if (command == "PVPH")
        {
            HandleHunters(player, req);
            return;
        }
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

        {
            bool valid = EventValid(GURUBASHI_EVENT);
            int64 next = valid ? EventDelay(GURUBASHI_EVENT, false) : -1;
            rows.push_back(std::string("G,") + (valid && next >= 0 ? "1" : "0") + "," + (sGameEventMgr->IsActiveEvent(GURUBASHI_EVENT) ? "1" : "0") + "," + std::to_string(std::max<int64>(next, 0))
                + "," + std::to_string(std::max<int32>(sChestsUp.load(), 0)) + "," + LockFields(player, Era::Zone(0, STRANGLETHORN_ZONE)));
        }

        for (uint16 id : CALL_TO_ARMS)
        {
            if (!EventValid(id))
                continue;
            bool active = sGameEventMgr->IsActiveEvent(id);
            int64 delay = EventDelay(id, active);
            if (delay < 0)
                continue;
            rows.push_back("V," + std::to_string(id) + "," + (active ? "1" : "0") + "," + std::to_string(delay) + "," + Escape(EventName(id), 50));
        }

        Send(player, "PVPR:" + req + ":" + std::to_string(rows.size()) + ":" + TeamLetter(player->GetTeamId()));
        SendRows(player, header, rows);
        Send(player, "PVPE:" + req);
    }
}

namespace
{
    class JournalTofuPvpPlayer : public PlayerScript
    {
    public:
        JournalTofuPvpPlayer() : PlayerScript("JournalTofuPvpPlayer",
            {
                PLAYERHOOK_ON_PVP_KILL,
                PLAYERHOOK_ON_PLAYER_KILLED_BY_CREATURE,
                PLAYERHOOK_ON_DELETE_FROM_DB,
            }) { }

        void OnPlayerPVPKill(Player* killer, Player* killed) override
        {
            if (Journal::GetConfig().enabled)
                RecordPvpKill(killer, killed);
        }

        // A pet's or totem's kill of a player counts for its owner.
        void OnPlayerKilledByCreature(Creature* killer, Player* killed) override
        {
            if (!killer || !Journal::GetConfig().enabled)
                return;
            Player* owner = killer->GetCharmerOrOwnerPlayerOrPlayerItself();
            if (owner && owner != killed)
                RecordPvpKill(owner, killed);
        }

        void OnPlayerDeleteFromDB(CharacterDatabaseTransaction trans, uint32 guid) override
        {
            trans->Append("DELETE FROM `mod_forever_journal_tofu_pvp_kills` WHERE `guid` = {} OR `ganker` = {}", guid, guid);
        }
    };

    class JournalTofuPvpGameObject : public AllGameObjectScript
    {
    public:
        JournalTofuPvpGameObject() : AllGameObjectScript("JournalTofuPvpGameObject") { }

        void OnGameObjectAddWorld(GameObject* go) override
        {
            if (go && go->GetEntry() == GURUBASHI_CHEST)
                ++sChestsUp;
        }

        void OnGameObjectRemoveWorld(GameObject* go) override
        {
            if (go && go->GetEntry() == GURUBASHI_CHEST)
                --sChestsUp;
        }
    };

    class JournalTofuPvpWorld : public WorldScript
    {
    public:
        JournalTofuPvpWorld() : WorldScript("JournalTofuPvpWorld", { WORLDHOOK_ON_STARTUP }) { }

        // Rows of characters deleted with plain SQL (random bot accounts), before their GUIDs are reused.
        void OnStartup() override
        {
            if (!Journal::GetConfig().enabled)
                return;
            CharacterDatabase.Execute("DELETE k FROM `mod_forever_journal_tofu_pvp_kills` k LEFT JOIN `characters` c ON c.`guid` = k.`guid` LEFT JOIN `characters` g ON g.`guid` = k.`ganker` WHERE c.`guid` IS NULL OR g.`guid` IS NULL");
        }
    };
}

void AddJournalTofuPvp()
{
    // PVP (the record) and PVPH (the Hunter List), read live each time the tab or section opens.
    Journal::RegisterCommand("PVP", HandlePvp, 2.0f);
    new JournalTofuPvpPlayer();
    new JournalTofuPvpGameObject();
    new JournalTofuPvpWorld();
}
