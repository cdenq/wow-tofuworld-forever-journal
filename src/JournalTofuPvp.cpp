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
 *   PVPK:<req> -> PVPKR:<req>:<rows>:<team A|H>, PVPKD rows, PVPKE: the Rank section (V6)
 *       K,<ranks on 0/1>,<account rank>,<account kills>,<account honor>,<own kills>,<own honor>,<honor cap>,<today kills>,<today honor>,<yesterday kills>,<yesterday honor>,<held rank>,<auto-sync 0/1>,<unlocks 0/1>
 *       R,<rank>,<kills needed>,<title id>,<title>                                                          a rank, 1 to 14, for the character's team
 *       U,<rank>,<text>                                                                                    what a rank unlocks at Buffian (TofuBuffVendorRanks.h)
 *       I,<item>,<rank>                                                                                    an item Buffian sells and the rank it needs
 *       P,<guid>,<level>,<class>,<kills>,<honor>,<own rank>,<viewer 0/1>,<name>                            a character of the account
 *
 *   PVPS:<req>:<grant 0/1>:<auto 0/1/-> -> PVPSR:<req>:<granted>:<held rank>:<auto 0/1>, PVPSE: Sync (grant the account rank's titles) and the Auto-sync setting
 *
 * Statistics are counter achievements whose one criterion plays or wins on the battleground's map; the addon reads their values with GetStatistic, as the stock window does. 0 when none is found.
 * The Hunter List: the random bots of mod-autonomous-altbots' two ganker guilds (the playerbots fork's GankSettings), and the character's kills of and deaths to each, counted from install in mod_forever_journal_tofu_pvp_kills. A kill counts when one side is a real player and the other a map ganker or assassin, killer and victim themselves; a pet's or totem's kill counts for its owner. No group credit.
 * The Gurubashi Arena chest: game event 16 starts every 180 minutes; Short John Mithril's SmartAI walks his path and summons the Arena Treasure Chest (gameobject 179697) at waypoint 19. The chests in the world are counted as they are added and removed.
 * The capture state of the world PvP zones other than Wintergrasp lives inside each zone's script (OPvPCapturePoint, protected) with no public accessor, so only whether the zone runs is sent; the addon shows the zone's own world state lines while the player is in it.
 *
 * The Rank section (V6): the account rank is the sum of lifetime honorable kills over the account's characters (Journal::Account's roster; online characters from memory, the rest from `characters`), against mod-individual-progression's thresholds (GetVanillaPvpKillRequirement, read live). Honor is honor held: the core keeps no total of honor earned. Sync grants the character every rank title of its team up to the account rank and credits the rank achievements (ACHIEVEMENT_CRITERIA_TYPE_OWN_RANK); it never removes a title. Auto-sync (character setting mod-forever-journal-pvp, index 0) syncs at login and after each honorable kill.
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
#include <mutex>
#include <unordered_map>
#include <string>
#include <vector>

#include "JournalAccount.h"

#if __has_include("IndividualProgression.h")
#include "IndividualProgression.h"
#define TOFU_PVP_HAS_RANKS 1
#endif

#if __has_include("TofuBuffVendorRanks.h")
#include "TofuBuffVendorRanks.h"
#define TOFU_PVP_HAS_BUFFIAN 1
#endif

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

    // ---- the Rank section (V6) ----

    std::string const SYNC_SETTING = "mod-forever-journal-pvp";

    bool AutoSync(Player* player)
    {
        return player->GetPlayerSetting(SYNC_SETTING, 0).value != 0;
    }

#ifdef TOFU_PVP_HAS_RANKS
    bool RanksOn()
    {
        return sIndividualProgression->enabled;
    }

    // Kills needed for rank 1 to 14, live from mod-individual-progression.
    uint32 RankNeed(uint8 rank)
    {
        return sIndividualProgression->GetVanillaPvpKillRequirement(rank - 1);
    }

    uint32 RankTitle(uint8 rank, TeamId team)
    {
        return TitleData[rank - 1].TitleId[team == TEAM_HORDE ? 1 : 0];
    }

    uint8 RankFor(uint32 kills)
    {
        uint8 rank = 0;
        for (uint8 r = 1; r <= IPP_PVP_RANK_COUNT; ++r)
            if (RankNeed(r) && kills >= RankNeed(r))
                rank = r;
        return rank;
    }

    // The highest rank title of its team the character knows.
    uint8 HeldRank(Player* player)
    {
        TeamId team = player->GetTeamId(true);
        for (uint8 r = IPP_PVP_RANK_COUNT; r >= 1; --r)
            if (CharTitlesEntry const* t = sCharTitlesStore.LookupEntry(RankTitle(r, team)))
                if (player->HasTitle(t))
                    return r;
        return 0;
    }

    // Grants every rank title of the character's team up to rank and credits the rank achievements; never removes one.
    uint32 GrantRanks(Player* player, uint8 rank)
    {
        TeamId team = player->GetTeamId(true);
        uint32 granted = 0;
        for (uint8 r = 1; r <= rank && r <= IPP_PVP_RANK_COUNT; ++r)
            if (CharTitlesEntry const* t = sCharTitlesStore.LookupEntry(RankTitle(r, team)))
                if (!player->HasTitle(t))
                {
                    player->SetTitle(t);
                    ++granted;
                }
        if (rank)
            player->UpdateAchievementCriteria(ACHIEVEMENT_CRITERIA_TYPE_OWN_RANK);
        return granted;
    }
#else
    bool RanksOn() { return false; }
    uint32 RankNeed(uint8) { return 0; }
    uint8 RankFor(uint32) { return 0; }
    uint8 HeldRank(Player*) { return 0; }
    uint32 GrantRanks(Player*, uint8) { return 0; }
#endif

    struct Totals
    {
        uint32 kills = 0;
        uint32 honor = 0;
    };

    // Lifetime honorable kills and honor held of each character: online ones from memory (the database lags until the next save), the rest from `characters`.
    std::unordered_map<uint32, Totals> LoadTotals(std::vector<Journal::Account::Character> const& characters)
    {
        std::unordered_map<uint32, Totals> out;
        std::string offline;
        for (Journal::Account::Character const& c : characters)
        {
            Player* p = ObjectAccessor::FindPlayerByLowGUID(c.guid);
            if (p && p->IsInWorld())
                out[c.guid] = { p->GetUInt32Value(PLAYER_FIELD_LIFETIME_HONORABLE_KILLS), p->GetHonorPoints() };
            else
                offline += (offline.empty() ? "" : ",") + std::to_string(c.guid);
        }
        if (!offline.empty())
            if (QueryResult result = CharacterDatabase.Query("SELECT `guid`, `totalKills`, `totalHonorPoints` FROM `characters` WHERE `guid` IN ({})", offline))
                do
                {
                    Field* f = result->Fetch();
                    out[f[0].Get<uint32>()] = { f[1].Get<uint32>(), f[2].Get<uint32>() };
                } while (result->NextRow());
        return out;
    }

    Totals Sum(std::unordered_map<uint32, Totals> const& totals)
    {
        Totals sum;
        for (auto const& [guid, t] : totals)
        {
            sum.kills += t.kills;
            sum.honor += t.honor;
        }
        return sum;
    }

    // The title's name for the character, without the "%s" for the name.
    std::string TitleName(uint32 id, uint8 gender)
    {
        CharTitlesEntry const* t = sCharTitlesStore.LookupEntry(id);
        if (!t)
            return "-";
        std::string name = DbcString(gender == GENDER_FEMALE ? t->nameFemale : t->nameMale);
        if (name.empty())
            name = DbcString(t->nameMale);
        std::size_t mark = name.find("%s");
        if (mark != std::string::npos)
            name.erase(mark, 2);
        std::size_t first = name.find_first_not_of(" ,");
        std::size_t last = name.find_last_not_of(" ,");
        return first == std::string::npos ? std::string("-") : name.substr(first, last - first + 1);
    }

    // Each account's summed kills as last loaded, so an honorable kill can tell whether the account rank may have gone up without summing the account again. Map threads.
    std::mutex sAccountKillsLock;
    std::unordered_map<uint32, uint32> sAccountKills;

    void RememberAccountKills(Player* player, uint32 kills)
    {
        std::lock_guard<std::mutex> guard(sAccountKillsLock);
        sAccountKills[player->GetSession()->GetAccountId()] = kills;
    }

    // Grants the account rank's titles once the account's kills are summed (Auto-sync). After a kill (counted), the sum is only loaded again when the remembered sum plus that kill reaches a rank the character doesn't hold.
    void AutoSyncNow(Player* player, bool counted)
    {
        if (!RanksOn() || !AutoSync(player) || !player->GetSession())
            return;
        if (counted)
        {
            std::lock_guard<std::mutex> guard(sAccountKillsLock);
            auto known = sAccountKills.find(player->GetSession()->GetAccountId());
            if (known != sAccountKills.end())
            {
                ++known->second;
                if (RankFor(known->second) <= HeldRank(player))
                    return;
            }
        }
        Journal::Account::Load(player, {}, [](Player* viewer, Journal::Account::Snapshot const& snap)
        {
            if (!viewer)
                return;
            uint32 kills = Sum(LoadTotals(snap.characters)).kills;
            RememberAccountKills(viewer, kills);
            GrantRanks(viewer, RankFor(kills));
        });
    }

    void HandleSync(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        bool grant = !args.empty() && args[0] == "1";
        if (args.size() > 1 && (args[1] == "0" || args[1] == "1"))
            player->UpdatePlayerSetting(SYNC_SETTING, 0, args[1] == "1" ? 1 : 0);
        auto reply = [req](Player* p, uint32 granted)
        {
            Send(p, "PVPSR:" + req + ":" + std::to_string(granted) + ":" + std::to_string(HeldRank(p)) + ":" + (AutoSync(p) ? "1" : "0"));
            Send(p, "PVPSE:" + req);
        };
        if (!grant || !RanksOn())
        {
            reply(player, 0);
            return;
        }
        Journal::Account::Load(player, {}, [reply](Player* viewer, Journal::Account::Snapshot const& snap)
        {
            if (!viewer)
                return;
            uint32 kills = Sum(LoadTotals(snap.characters)).kills;
            RememberAccountKills(viewer, kills);
            reply(viewer, GrantRanks(viewer, RankFor(kills)));
        });
    }

    void HandleRank(Player* player, std::string const& req)
    {
        Journal::Account::Load(player, {}, [req](Player* viewer, Journal::Account::Snapshot const& snap)
        {
            if (!viewer)
                return;
            std::unordered_map<uint32, Totals> totals = LoadTotals(snap.characters);
            Totals sum = Sum(totals);
            RememberAccountKills(viewer, sum.kills);
            bool on = RanksOn();
            uint8 accountRank = on ? RankFor(sum.kills) : 0;
            Totals own = totals[viewer->GetGUID().GetCounter()];

            // Today's and yesterday's kills (the two halves of PLAYER_FIELD_KILLS) and honor; UpdateHonorFields rolls them over if the day changed since the last honor or save.
            viewer->UpdateHonorFields();
            uint32 kills = viewer->GetUInt32Value(PLAYER_FIELD_KILLS);
            bool unlocks = false;
#ifdef TOFU_PVP_HAS_BUFFIAN
            unlocks = true;
#endif
            std::vector<std::string> rows;
            rows.push_back(std::string("K,") + (on ? "1" : "0") + "," + std::to_string(accountRank) + "," + std::to_string(sum.kills) + "," + std::to_string(sum.honor)
                + "," + std::to_string(own.kills) + "," + std::to_string(own.honor) + "," + std::to_string(sWorld->getIntConfig(CONFIG_MAX_HONOR_POINTS))
                + "," + std::to_string(PAIR32_LOPART(kills)) + "," + std::to_string(viewer->GetUInt32Value(PLAYER_FIELD_TODAY_CONTRIBUTION))
                + "," + std::to_string(PAIR32_HIPART(kills)) + "," + std::to_string(viewer->GetUInt32Value(PLAYER_FIELD_YESTERDAY_CONTRIBUTION))
                + "," + std::to_string(on ? HeldRank(viewer) : 0) + "," + (AutoSync(viewer) ? "1" : "0") + "," + (unlocks ? "1" : "0"));
#ifdef TOFU_PVP_HAS_RANKS
            if (on)
                for (uint8 r = 1; r <= IPP_PVP_RANK_COUNT; ++r)
                {
                    uint32 title = RankTitle(r, viewer->GetTeamId(true));
                    rows.push_back("R," + std::to_string(r) + "," + std::to_string(RankNeed(r)) + "," + std::to_string(title) + "," + Escape(TitleName(title, viewer->getGender()), 30));
                }
#endif
#ifdef TOFU_PVP_HAS_BUFFIAN
            for (uint8 r = 1; r <= 14; ++r)
            {
                std::string text = TofuBuffVendor::RankUnlockText(r);
                if (!text.empty())
                    rows.push_back("U," + std::to_string(r) + "," + Escape(text, 120));
            }
            for (auto const& [item, rank] : TofuBuffVendor::ItemRanks())
                rows.push_back("I," + std::to_string(item) + "," + std::to_string(rank));
#endif
            for (Journal::Account::Character const& c : snap.characters)
            {
                Totals const& t = totals[c.guid];
                rows.push_back("P," + std::to_string(c.guid) + "," + std::to_string(c.level) + "," + std::to_string(c.cls) + "," + std::to_string(t.kills) + "," + std::to_string(t.honor)
                    + "," + std::to_string(on ? RankFor(t.kills) : 0) + "," + (c.guid == snap.viewer ? "1" : "0") + "," + Escape(c.name, 16));
            }
            Send(viewer, "PVPKR:" + req + ":" + std::to_string(rows.size()) + ":" + TeamLetter(viewer->GetTeamId()));
            SendRows(viewer, "PVPKD:" + req, rows);
            Send(viewer, "PVPKE:" + req);
        });
    }

    void HandlePvp(Player* player, std::string_view command, std::string const& req, std::vector<std::string_view> const& args)
    {
        if (command == "PVPH")
        {
            HandleHunters(player, req);
            return;
        }
        if (command == "PVPK")
        {
            HandleRank(player, req);
            return;
        }
        if (command == "PVPS")
        {
            HandleSync(player, req, args);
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
                PLAYERHOOK_ON_LOGIN,
                PLAYERHOOK_ON_VICTIM_REWARD_AFTER,
            }) { }

        // Auto-sync: the account rank's titles at login and after each honorable kill.
        void OnPlayerLogin(Player* player) override
        {
            if (Journal::GetConfig().enabled && player && !Journal::IsBot(player))
                AutoSyncNow(player, false);
        }

        void OnPlayerVictimRewardAfter(Player* player, Player* /*victim*/, uint32& /*killerTitle*/, int32& /*victimRank*/, float& /*honor*/) override
        {
            if (Journal::GetConfig().enabled && player && !Journal::IsBot(player))
                AutoSyncNow(player, true);
        }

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
