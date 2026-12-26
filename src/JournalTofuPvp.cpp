/*
 * mod-forever-journal, Tofu Worldview fork: the PvP tab, server side (batch dec18-journal, wave 3, from T8's spec). Addon side: addon/Journal/TofuPvp.lua.
 *
 * The client already has the character's titles, achievements, statistics, and Feats of Strength. What only the server knows, or knows reliably, is sent here:
 *
 *   PVP:<req>  -> PVPR:<req>:<rows>:<team A|H>, PVPD rows, PVPE
 *       S,<honor>,<honor cap>,<arena points>,<arena cap>,<lifetime honorable kills>,<today>,<yesterday>,<arena season>,<Rate.Honor x 100>  (Player::RewardHonor multiplies every honor gain by Rate.Honor, battleground bonuses included)
 *       W,<loaded 0/1>,<defender A|H|N>,<war 0/1>,<seconds to the next change>,<locked 0/1>,<era>,<min level>,<can be joined from here 0/1>,<in the battle 0/1>,<in the queue 0/1>  Wintergrasp (BattlefieldMgr)
 *       T,<slot>,<size>,<rating>,<week games>,<week wins>,<season games>,<season wins>,<rank>,<name>      an arena team of the character
 *       M,<slot>,<class>,<personal rating>,<season games>,<season wins>,<week games>,<online 0/1>,<name>  a member of that team
 *       B,<type>,<map>,<min level>,<max level>,<played statistic>,<won statistic>,<locked 0/1>,<era>,<name>  a battleground
 *       A,<locked 0/1>,<era>                                                                               the arena brackets
 *       Z,<key>,<zone>,<loaded 0/1>,<locked 0/1>,<era>,<name>,<holder A|H|N>,<Horde's>,<Alliance's>,<of>      a world PvP zone (OutdoorPvPMgr) and who holds it (HolderOf)
 *       C,<item>,<count>,<group>,<name>                                                                    a PvP currency the character holds or can earn
 *       G,<valid 0/1>,<run on 0/1>,<seconds to the next run>,<chests up>,<locked 0/1>,<era>               the Gurubashi Arena chest (game event 16)
 *       V,<event>,<on 0/1>,<seconds to its end, or to its next start>,<name>,<seconds it lasts>            a Call to Arms battleground weekend
 *       Q,<type>,<max group size>                                                                          the largest party or raid that may join a battleground as a group (BattlemasterList.dbc maxGroupSize, which the core checks in Group::CanJoinBattlegroundQueue); the six and the Random Battleground (32)
 *
 *       R,<type>,<played>,<won>                                                                            from the played and won statistics' criteria in character_achievement_progress; an online character's figures are those of its last save
 *
 *   PVPK:<req>:<view E|A|H> -> PVPKR:<req>:<rows>:<view>, PVPKD rows, PVPKE: Honor Rank for the account or one team (the player's own when left out)
 *       K,<ranks on 1>,<team rank>,<team kills>,<team honor>,<own kills>,<own honor>,<honor cap>,<today kills>,<today honor>,<yesterday kills>,<yesterday honor>,<held rank>,<auto-sync 0/1>,<unlocks 0/1>
 *       R,<rank>,<kills needed>,<title id>,<title>,<rank achievement>,<other team's title>,<other team's rank achievement>,<reward item>,<its quality>,<its name>,<other team's reward item>,<its quality>,<its name>  a rank, 1 to 14, for the ranked team; the item the rank achievement mails, 0 for none
 *       U,<rank>,<text>                                                                                    what a rank unlocks at Buffian (TofuBuffVendorRanks.h)
 *       I,<item>,<rank>                                                                                    an item Buffian sells and the rank it needs
 *       P,<guid>,<level>,<class>,<kills>,<honor>,<own rank>,<viewer 0/1>,<name>,<team A|H>,<race>,<gender>  a character of the account in the view
 *
 *       The K row ends with both factions: <Horde rank>,<Horde kills>,<Alliance rank>,<Alliance kills>,<ranked team A|H> (the view's; on E the player's own)
 *   PVPS:<req>:<grant 0/1>:<auto 0/1/-> -> PVPSR:<req>:<granted>:<held rank>:<auto 0/1>, PVPSE: Sync (the own team's rank titles) and the Auto-sync setting
 *
 *   PVPA, PVPB, PVPC, PVPM, PVPU, PVPY: achievement boxes, Bounties, completion, marks, each sub-tab's Auto-sync, and the tab Syncs (JournalTofuPvpProgress.cpp).
 *   PVPL: Cities: the enemy city leaders, killed or not (JournalTofuPvpBosses.cpp).
 *   PVPW:<req>:<S|G> -> PVPWR:<req>:<result word>, PVPWE: joins the Wintergrasp battle, or its queue in the last 15 minutes before one, alone (S) or with the group (G). mod-tofubots-adjustments does it (TofuBattlefieldJoin.h, which lists the words), so that the player's own bots follow by its pull; "stage" and "bad" are this file's. Built without that module, the W row says that joining isn't possible.
 *   PVPG: the PvP statistics the pages show, the Journal's own counts, and the honor gained from duels, by character and faction (JournalTofuPvpFigures.cpp).
 *   PVPV: where to spend honor or arena points (JournalTofuPvpSpend.cpp).
 *   PVPF, PVPQ, PVPT: the nearest Arena Organizer, joining the arena queue, and results by arena with best ranks (JournalTofuPvpArena.cpp).
 *
 * Statistics are counter achievements whose one criterion plays or wins on the battleground's map; the addon reads their values with GetStatistic, as the stock window does. 0 when none is found.
 * Bounties' kills: mod_forever_journal_tofu_pvp_kills counts, from install, each character's kills of and deaths to the random bots of mod-autonomous-altbots' two ganker guilds and of the elite guild (PvpProgress::IsBountyTarget). A kill counts when one side is a real player and the other such a bot, killer and victim themselves; a pet's or totem's kill counts for its owner. No group credit. The bounty achievements count different targets by kind (JournalTofuGoals.cpp).
 * The Gurubashi Arena chest: game event 16 starts every 180 minutes; Short John Mithril's SmartAI walks his path and summons the Arena Treasure Chest (gameobject 179697) at waypoint 19. The chests in the world are counted as they are added and removed.
 * Who holds a world PvP zone: each zone's script keeps it to itself (OPvPCapturePoint, protected), but fills in the world states a player entering the zone is sent (OutdoorPvP::FillInitialWorldStates, public), and those are read here. Venture Bay sends none; its holder is which of its two defense game events runs (65 Alliance, 66 Horde), none until its first capture after a server start.
 *
 * Honor Rank (V6, faction split and Journal::PvpRank since build 1): a team's rank is the sum of lifetime honorable kills over the account's characters of that team (Journal::Account's roster; online characters from memory, the rest from `characters`), against Journal::PvpRank's thresholds. Honor is honor held: the core keeps no total of honor earned. Sync grants the character its own team's rank titles up to that team's rank (Journal::PvpRank::Grant: titles, rank achievements, hidden rank quests, lifetime rank); it never removes anything. Auto-sync (character setting mod-forever-journal-pvp, index 1 holds 1 when turned off; on by default) syncs at login and after each honorable kill (the team's sum is loaded again when it is over 60 s old, so kills by the account's other online characters count within a minute).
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
#include "WorldStateDefines.h"
#include "WorldStatePackets.h"
#include <algorithm>
#include <atomic>
#include <mutex>
#include <unordered_map>
#include <string>
#include <string_view>
#include <vector>

#include "JournalAccount.h"

#include "JournalTofuGoals.h"
#include "JournalTofuPvpArena.h"
#include "JournalTofuPvpBosses.h"
#include "JournalTofuPvpFigures.h"
#include "JournalTofuPvpProgress.h"
#include "JournalTofuSync.h"
#include "JournalTofuPvpRank.h"
#include "JournalTofuPvpSpend.h"
#include "JournalTofuPvpWire.h"

#if __has_include("TofuBuffVendorRanks.h")
#include "TofuBuffVendorRanks.h"
#define TOFU_PVP_HAS_BUFFIAN 1
#endif

#if __has_include("TofuBattlefieldJoin.h")
#include "TofuBattlefieldJoin.h"
#define TOFU_PVP_HAS_WINTERGRASP_JOIN 1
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

    constexpr uint16 VENTURE_BAY_ALLIANCE_EVENT = 65;
    constexpr uint16 VENTURE_BAY_HORDE_EVENT = 66;

    // Who holds a zone: the holder of what holding it gives, and each faction's part of the whole. of 0 when the zone has no parts.
    //   HP, EP, TF: the holder of every tower, and the towers held (TF: while its towers are locked, the faction that locked them)
    //   ZM: the holder of the graveyard, and the beacons held
    //   NA: Halaa's holder, and its guards left
    //   SI: no holder; the Silithyst each faction has turned in
    //   GH: Venture Bay's holder
    struct Holder { TeamId team = TEAM_NEUTRAL; int32 horde = 0; int32 alliance = 0; int32 of = 0; };

    Holder HolderOf(std::string_view key, OutdoorPvP* pvp)
    {
        Holder h;
        if (!pvp)
            return h;
        if (key == "GH")
        {
            h.team = sGameEventMgr->IsActiveEvent(VENTURE_BAY_ALLIANCE_EVENT) ? TEAM_ALLIANCE : sGameEventMgr->IsActiveEvent(VENTURE_BAY_HORDE_EVENT) ? TEAM_HORDE : TEAM_NEUTRAL;
            return h;
        }
        WorldPackets::WorldState::InitWorldStates states;
        pvp->FillInitialWorldStates(states);
        auto value = [&states](int32 id)
        {
            for (auto const& state : states.Worldstates)
                if (state.VariableID == id)
                    return state.Value;
            return 0;
        };
        auto holder = [&value](int32 alliance, int32 horde) { return value(alliance) ? TEAM_ALLIANCE : value(horde) ? TEAM_HORDE : TEAM_NEUTRAL; };
        auto towers = [&](int32 alliance, int32 horde, int32 of)
        {
            h.alliance = value(alliance);
            h.horde = value(horde);
            h.of = of;
            h.team = h.alliance == of ? TEAM_ALLIANCE : h.horde == of ? TEAM_HORDE : TEAM_NEUTRAL;
        };
        if (key == "HP")
            towers(WORLD_STATE_OPVP_HP_UI_TOWER_COUNT_A, WORLD_STATE_OPVP_HP_UI_TOWER_COUNT_H, 3);
        else if (key == "EP")
            towers(WORLD_STATE_OPVP_EP_UI_TOWER_COUNT_A, WORLD_STATE_OPVP_EP_UI_TOWER_COUNT_H, 4);
        else if (key == "TF")
        {
            towers(WORLD_STATE_OPVP_TF_UI_TOWER_COUNT_A, WORLD_STATE_OPVP_TF_UI_TOWER_COUNT_H, 5);
            if (TeamId locked = holder(WORLD_STATE_OPVP_TF_UI_LOCKED_DISPLAY_ALLIANCE, WORLD_STATE_OPVP_TF_UI_LOCKED_DISPLAY_HORDE); locked != TEAM_NEUTRAL)
                h.team = locked;
        }
        else if (key == "ZM")
        {
            h.alliance = value(WORLD_STATE_OPVP_ZM_MAP_TOWER_WEST_A) + value(WORLD_STATE_OPVP_ZM_MAP_TOWER_EAST_A);
            h.horde = value(WORLD_STATE_OPVP_ZM_MAP_TOWER_WEST_H) + value(WORLD_STATE_OPVP_ZM_MAP_TOWER_EAST_H);
            h.of = 2;
            h.team = holder(WORLD_STATE_OPVP_ZM_MAP_GRAVEYARD_A, WORLD_STATE_OPVP_ZM_MAP_GRAVEYARD_H);
        }
        else if (key == "NA")
        {
            h.team = holder(WORLD_STATE_OPVP_NA_UI_ALLIANCE_GUARDS_SHOW, WORLD_STATE_OPVP_NA_UI_HORDE_GUARDS_SHOW);
            (h.team == TEAM_HORDE ? h.horde : h.alliance) = h.team == TEAM_NEUTRAL ? 0 : value(WORLD_STATE_OPVP_NA_UI_GUARDS_LEFT);
            h.of = value(WORLD_STATE_OPVP_NA_UI_GUARDS_MAX);
        }
        else if (key == "SI")
        {
            h.alliance = value(WORLD_STATE_OPVP_SI_GATHERED_A);
            h.horde = value(WORLD_STATE_OPVP_SI_GATHERED_H);
            h.of = value(WORLD_STATE_OPVP_SI_SILITHYST_MAX);
        }
        return h;
    }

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

    // Seconds an event lasts each time.
    int64 EventLength(uint16 id)
    {
        GameEventMgr::GameEventDataMap const& events = sGameEventMgr->GetEventMap();
        return id < events.size() ? int64(events[id].Length) * MINUTE : 0;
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

    // Map threads: one row per character and target.
    void RecordPvpKill(Player* killer, Player* victim)
    {
        if (!killer || !victim || killer == victim)
            return;
        uint32 now = uint32(GameTime::GetGameTime().count());
        if (RealPlayer(killer) && PvpProgress::IsBountyTarget(victim))
            CharacterDatabase.Execute("INSERT INTO `mod_forever_journal_tofu_pvp_kills` (`guid`, `ganker`, `kills`, `deaths`, `first_kill`, `last_time`) VALUES ({}, {}, 1, 0, {}, {}) "
                "ON DUPLICATE KEY UPDATE `kills` = `kills` + 1, `first_kill` = IF(`first_kill` = 0, VALUES(`first_kill`), `first_kill`), `last_time` = VALUES(`last_time`)",
                killer->GetGUID().GetCounter(), victim->GetGUID().GetCounter(), now, now);
        else if (RealPlayer(victim) && PvpProgress::IsBountyTarget(killer))
            CharacterDatabase.Execute("INSERT INTO `mod_forever_journal_tofu_pvp_kills` (`guid`, `ganker`, `kills`, `deaths`, `first_kill`, `last_time`) VALUES ({}, {}, 0, 1, 0, {}) "
                "ON DUPLICATE KEY UPDATE `deaths` = `deaths` + 1, `last_time` = VALUES(`last_time`)",
                victim->GetGUID().GetCounter(), killer->GetGUID().GetCounter(), now);
    }

    // ---- the Rank section (V6) ----

    // Rank's Auto-sync is sub-tab 0 of the PvP Auto-sync settings (JournalTofuPvpProgress.h); on by default (Chris, 2026-12-20).
    bool AutoSync(Player* player)
    {
        return Journal::PvpProgress::AutoSyncOn(player, 0);
    }

    using PvpProgress::Totals;

    // A team's summed kills and honor.
    Totals SumTeam(std::vector<Journal::Account::Character> const& characters, std::unordered_map<uint32, Totals>& totals, TeamId team)
    {
        Totals sum;
        for (Journal::Account::Character const& c : characters)
            if ((c.team == TEAM_HORDE ? TEAM_HORDE : TEAM_ALLIANCE) == team)
            {
                sum.kills += totals[c.guid].kills;
                sum.honor += totals[c.guid].honor;
            }
        return sum;
    }

    // Each rank's achievement per team (title known criteria, achievement_criteria_data type 23), loaded at the first request.
    std::once_flag sRankAchievementsOnce;
    std::unordered_map<uint32, uint32> sRankAchievement;   // CharTitles id -> achievement

    void LoadRankAchievements()
    {
        std::call_once(sRankAchievementsOnce, []()
        {
            if (QueryResult result = WorldDatabase.Query("SELECT `criteria_id`, `value1` FROM `achievement_criteria_data` WHERE `type` = {}", uint32(ACHIEVEMENT_CRITERIA_DATA_TYPE_S_KNOWN_TITLE)))
                do
                {
                    Field* f = result->Fetch();
                    if (AchievementCriteriaEntry const* c = sAchievementCriteriaStore.LookupEntry(f[0].Get<uint32>()))
                        if (c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_OWN_RANK)
                            sRankAchievement[f[1].Get<uint32>()] = c->referredAchievement;
                } while (result->NextRow());
        });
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

    // Each account's own-team summed kills as last loaded and when, so an honorable kill can tell whether the team rank may have gone up without summing the account again.
    // A sum older than KILLS_FRESH_SECONDS is loaded again, so kills by the account's other characters online at the same time (altbots) are picked up within that time. Map threads.
    constexpr uint32 KILLS_FRESH_SECONDS = 60;
    struct KnownKills { uint32 kills = 0; uint32 at = 0; };
    std::mutex sAccountKillsLock;
    std::unordered_map<uint64, KnownKills> sAccountKills;   // account << 1 | team

    uint64 KillsKey(Player* player)
    {
        return (uint64(player->GetSession()->GetAccountId()) << 1) | (player->GetTeamId(true) == TEAM_HORDE ? 1 : 0);
    }

    void RememberAccountKills(Player* player, uint32 kills)
    {
        std::lock_guard<std::mutex> guard(sAccountKillsLock);
        sAccountKills[KillsKey(player)] = { kills, uint32(GameTime::GetGameTime().count()) };
    }

    uint32 OwnTeamKills(Player* viewer, Journal::Account::Snapshot const& snap)
    {
        std::unordered_map<uint32, Totals> totals = PvpProgress::LoadTotals(snap.characters);
        return SumTeam(snap.characters, totals, viewer->GetTeamId(true)).kills;
    }

    // Grants the own team's rank once the account is summed (Auto-sync). After a kill (counted), the sum is only loaded again when the remembered sum plus that kill reaches a rank the character doesn't hold.
    void AutoSyncNow(Player* player, bool counted)
    {
        if (!AutoSync(player) || !player->GetSession() || Journal::Sync::Closed(player))
            return;
        if (counted)
        {
            std::lock_guard<std::mutex> guard(sAccountKillsLock);
            auto known = sAccountKills.find(KillsKey(player));
            if (known != sAccountKills.end() && uint32(GameTime::GetGameTime().count()) - known->second.at < KILLS_FRESH_SECONDS)
            {
                ++known->second.kills;
                if (PvpRank::For(known->second.kills) <= PvpRank::Held(player))
                    return;
            }
        }
        Journal::Account::Load(player, {}, [](Player* viewer, Journal::Account::Snapshot const& snap)
        {
            if (!viewer)
                return;
            uint32 kills = OwnTeamKills(viewer, snap);
            RememberAccountKills(viewer, kills);
            PvpRank::Grant(viewer, PvpRank::For(kills));
        });
    }

    void HandleSync(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        PvpWire::RankSync const wanted = PvpWire::ReadRankSync(args);
        if (wanted.autoSync == '0' || wanted.autoSync == '1')
            player->UpdatePlayerSetting(Journal::PvpProgress::AUTO_SYNC_SETTING, Journal::PvpProgress::AutoSyncIndex(0), wanted.autoSync == '1' ? 0 : 1);
        auto reply = [req](Player* p, uint32 granted, PvpProgress::Pulled const& honor = {})
        {
            Send(p, "PVPSR:" + req + ":" + std::to_string(granted) + ":" + std::to_string(PvpRank::Held(p)) + ":" + (AutoSync(p) ? "1" : "0") + ":" + std::to_string(honor.granted) + ":" + std::to_string(honor.heldBack) + ":" + (p->IsGameMaster() ? "1" : "0"));
            Send(p, "PVPSE:" + req);
        };
        if (!wanted.grant)
        {
            reply(player, 0);
            return;
        }
        Journal::Account::Load(player, { { Journal::Account::KIND_ACHIEVEMENT, PvpProgress::HonorAchievements() } }, [reply](Player* viewer, Journal::Account::Snapshot const& snap)
        {
            if (!viewer)
                return;
            uint32 kills = OwnTeamKills(viewer, snap);
            RememberAccountKills(viewer, kills);
            uint32 const ranks = Journal::Sync::Closed(viewer) ? 0 : PvpRank::Grant(viewer, PvpRank::For(kills));
            reply(viewer, ranks, PvpProgress::SyncHonor(viewer, snap));
        });
    }

    // PVPK:<req>:<view>: E the whole account, A or H one faction (left out: the player's own). The rank and titles are that faction's (on E the player's own; the K and R rows carry the other faction's too); the sums, today, and yesterday cover the view's characters.
    void HandleRank(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        LoadRankAchievements();
        char view = PvpWire::View(args);
        if (!view)
            view = player->GetTeamId(true) == TEAM_HORDE ? 'H' : 'A';
        Journal::Account::Load(player, {}, [req, view](Player* viewer, Journal::Account::Snapshot const& snap)
        {
            if (!viewer)
                return;
            // Today's and yesterday's kills (the two halves of PLAYER_FIELD_KILLS) and honor; UpdateHonorFields rolls them over if the day changed since the last honor or save. Before LoadTotals, which reads them.
            viewer->UpdateHonorFields();
            std::unordered_map<uint32, Totals> totals = PvpProgress::LoadTotals(snap.characters);
            Totals const horde = SumTeam(snap.characters, totals, TEAM_HORDE);
            Totals const alliance = SumTeam(snap.characters, totals, TEAM_ALLIANCE);
            TeamId const own = viewer->GetTeamId(true);
            RememberAccountKills(viewer, own == TEAM_HORDE ? horde.kills : alliance.kills);
            TeamId const rankTeam = view == 'H' ? TEAM_HORDE : view == 'A' ? TEAM_ALLIANCE : own;
            TeamId const otherTeam = rankTeam == TEAM_HORDE ? TEAM_ALLIANCE : TEAM_HORDE;
            Totals const& ranked = rankTeam == TEAM_HORDE ? horde : alliance;

            // the view's sums: one faction, or both on E
            Totals sum;
            for (Journal::Account::Character const& c : snap.characters)
            {
                TeamId const team = c.team == TEAM_HORDE ? TEAM_HORDE : TEAM_ALLIANCE;
                if (view != 'E' && team != (view == 'H' ? TEAM_HORDE : TEAM_ALLIANCE))
                    continue;
                Totals const& t = totals[c.guid];
                sum.kills += t.kills;
                sum.honor += t.honor;
                sum.todayKills += t.todayKills;
                sum.todayHonor += t.todayHonor;
                sum.yesterdayKills += t.yesterdayKills;
                sum.yesterdayHonor += t.yesterdayHonor;
            }
            Totals const mine = totals[viewer->GetGUID().GetCounter()];
            bool unlocks = false;
#ifdef TOFU_PVP_HAS_BUFFIAN
            unlocks = true;
#endif
            std::vector<std::string> rows;
            rows.push_back(std::string("K,1,") + std::to_string(PvpRank::For(ranked.kills)) + "," + std::to_string(sum.kills) + "," + std::to_string(sum.honor)
                + "," + std::to_string(mine.kills) + "," + std::to_string(mine.honor) + "," + std::to_string(sWorld->getIntConfig(CONFIG_MAX_HONOR_POINTS))
                + "," + std::to_string(sum.todayKills) + "," + std::to_string(sum.todayHonor) + "," + std::to_string(sum.yesterdayKills) + "," + std::to_string(sum.yesterdayHonor)
                + "," + std::to_string(PvpRank::Held(viewer)) + "," + (AutoSync(viewer) ? "1" : "0") + "," + (unlocks ? "1" : "0")
                + "," + std::to_string(PvpRank::For(horde.kills)) + "," + std::to_string(horde.kills) + "," + std::to_string(PvpRank::For(alliance.kills)) + "," + std::to_string(alliance.kills)
                + "," + (rankTeam == TEAM_HORDE ? "H" : "A"));
            auto const rankAchievement = [](uint32 title)
            {
                auto const it = sRankAchievement.find(title);
                return std::to_string(it != sRankAchievement.end() ? it->second : 0);
            };
            // the item a rank's achievement mails: entry, quality, and name
            auto const rankReward = [](uint32 title)
            {
                auto const it = sRankAchievement.find(title);
                AchievementEntry const* ach = it != sRankAchievement.end() ? sAchievementStore.LookupEntry(it->second) : nullptr;
                AchievementReward const* reward = ach ? sAchievementMgr->GetAchievementReward(ach) : nullptr;
                // Without a sender the core mails nothing.
                ItemTemplate const* item = reward && reward->sender && reward->itemId ? sObjectMgr->GetItemTemplate(reward->itemId) : nullptr;
                return item ? std::to_string(item->ItemId) + "," + std::to_string(item->Quality) + "," + Escape(item->Name1, 40) : std::string("0,0,-");
            };
            for (uint8 r = 1; r <= PvpRank::RANKS; ++r)
            {
                uint32 const title = PvpRank::Title(r, rankTeam);
                uint32 const otherTitle = PvpRank::Title(r, otherTeam);
                // last, the other faction's title and rank achievement (the account view shows both factions)
                rows.push_back("R," + std::to_string(r) + "," + std::to_string(PvpRank::Need(r)) + "," + std::to_string(title) + "," + Escape(TitleName(title, viewer->getGender()), 30)
                    + "," + rankAchievement(title) + "," + Escape(TitleName(otherTitle, viewer->getGender()), 30) + "," + rankAchievement(otherTitle)
                    + "," + rankReward(title) + "," + rankReward(otherTitle));
            }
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
                TeamId const team = c.team == TEAM_HORDE ? TEAM_HORDE : TEAM_ALLIANCE;
                if (view != 'E' && team != (view == 'H' ? TEAM_HORDE : TEAM_ALLIANCE))
                    continue;
                Totals const& t = totals[c.guid];
                rows.push_back("P," + std::to_string(c.guid) + "," + std::to_string(c.level) + "," + std::to_string(c.cls) + "," + std::to_string(t.kills) + "," + std::to_string(t.honor)
                    + "," + std::to_string(PvpRank::For(t.kills)) + "," + (c.guid == snap.viewer ? "1" : "0") + "," + Escape(c.name, 16) + "," + (team == TEAM_HORDE ? "H" : "A")
                    + "," + std::to_string(c.race) + "," + std::to_string(c.gender));
            }
            Send(viewer, "PVPKR:" + req + ":" + std::to_string(rows.size()) + ":" + std::string(1, view));
            SendRows(viewer, "PVPKD:" + req, rows);
            Send(viewer, "PVPKE:" + req);
        });
    }

#ifdef TOFU_PVP_HAS_WINTERGRASP_JOIN
    constexpr bool WINTERGRASP_JOIN = true;
#else
    constexpr bool WINTERGRASP_JOIN = false;
#endif

    void HandleWintergraspJoin(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        char const how = PvpWire::WintergraspJoin(args);
        char const* result = "bad";
        if (how && Era::Locked(player, Era::Zone(571, AREA_WINTERGRASP)))
            result = "stage";
#ifdef TOFU_PVP_HAS_WINTERGRASP_JOIN
        else if (how)
            result = TofuBattlefield::JoinWintergrasp(player, how == 'G');
#endif
        Send(player, "PVPWR:" + req + ":" + result);
        Send(player, "PVPWE:" + req);
    }

    void HandlePvp(Player* player, std::string_view command, std::string const& req, std::vector<std::string_view> const& args)
    {
        if (command == "PVPK")
        {
            HandleRank(player, req, args);
            return;
        }
        if (command == "PVPA")
        {
            PvpProgress::HandleBoxes(player, req, args);
            return;
        }
        if (command == "PVPB")
        {
            PvpProgress::HandleBounty(player, req, args);
            return;
        }
        if (command == "PVPL")
        {
            PvpBosses::Handle(player, req, args);
            return;
        }
        if (command == "PVPC")
        {
            PvpProgress::HandleCompletion(player, req);
            return;
        }
        if (command == "PVPY")
        {
            PvpProgress::HandleSync(player, req, args);
            return;
        }
        if (command == "PVPU")
        {
            PvpProgress::HandleAutoSync(player, req, args);
            return;
        }
        if (command == "PVPM")
        {
            Build();
            std::vector<uint32> items;
            for (Currency const& c : sCurrencies)
                items.push_back(c.item);
            PvpProgress::HandleMarks(player, req, args, items);
            return;
        }
        if (command == "PVPG")
        {
            PvpFigures::Handle(player, req);
            return;
        }
        if (command == "PVPF")
        {
            PvpArena::HandleOrganizer(player, req);
            return;
        }
        if (command == "PVPQ")
        {
            PvpArena::HandleQueue(player, req, args);
            return;
        }
        if (command == "PVPV")
        {
            PvpSpend::Handle(player, req, args);
            return;
        }
        if (command == "PVPW")
        {
            HandleWintergraspJoin(player, req, args);
            return;
        }
        if (command == "PVPT")
        {
            PvpArena::HandleRecord(player, req);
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
            + "," + std::to_string(sArenaSeasonMgr->GetCurrentSeason()) + "," + std::to_string(uint32(sWorld->getRate(RATE_HONOR) * 100.0f + 0.5f)));

        {
            Battlefield* wg = sBattlefieldMgr->GetBattlefieldByBattleId(BATTLEFIELD_BATTLEID_WG);
            bool loaded = wg && wg->IsEnabled();
            rows.push_back(std::string("W,") + (loaded ? "1" : "0") + "," + (loaded ? TeamLetter(wg->GetDefenderTeam()) : 'N') + "," + (loaded && wg->IsWarTime() ? "1" : "0")
                + "," + std::to_string(loaded ? wg->GetTimer() / IN_MILLISECONDS : 0) + "," + LockFields(player, Era::Zone(571, AREA_WINTERGRASP))
                + "," + std::to_string(sWorld->getIntConfig(CONFIG_WINTERGRASP_PLR_MIN_LVL)) + "," + (WINTERGRASP_JOIN ? "1" : "0")
                + "," + (loaded && wg->GetPlayersInWarSet(player->GetTeamId()).count(player->GetGUID()) ? "1" : "0")
                + "," + (loaded && wg->GetPlayersQueueSet(player->GetTeamId()).count(player->GetGUID()) ? "1" : "0"));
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
                    + "," + std::to_string(m.SeasonWins) + "," + std::to_string(m.WeekGames) + "," + (ObjectAccessor::FindConnectedPlayer(m.Guid) ? "1" : "0") + "," + Escape(m.Name, 24));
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

        for (std::size_t i = 0; i <= std::size(BATTLEGROUNDS); ++i)
        {
            BattlegroundTypeId const type = i < std::size(BATTLEGROUNDS) ? BATTLEGROUNDS[i].type : BATTLEGROUND_RB;
            BattlegroundTemplate const* t = sBattlegroundMgr->GetBattlegroundTemplateByTypeId(type);
            if (t && t->BattlemasterEntry)
                rows.push_back("Q," + std::to_string(type) + "," + std::to_string(t->BattlemasterEntry->maxGroupSize));
        }

        rows.push_back("A," + LockFields(player, Era::Map(ARENA_MAP)));

        for (Zone const& z : ZONES)
        {
            OutdoorPvP* pvp = sOutdoorPvPMgr->GetOutdoorPvPToZoneId(z.zone);
            Holder const h = HolderOf(z.key, pvp);
            rows.push_back(std::string("Z,") + z.key + "," + std::to_string(z.zone) + "," + (pvp ? "1" : "0") + "," + LockFields(player, Era::Zone(z.map, z.zone)) + "," + Escape(Index::AreaName(z.zone), 40)
                + "," + TeamLetter(h.team) + "," + std::to_string(h.horde) + "," + std::to_string(h.alliance) + "," + std::to_string(h.of));
        }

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
            rows.push_back("V," + std::to_string(id) + "," + (active ? "1" : "0") + "," + std::to_string(delay) + "," + Escape(EventName(id), 50) + "," + std::to_string(EventLength(id)));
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
                PLAYERHOOK_ON_CREATURE_KILL_CREDIT,
                PLAYERHOOK_ON_DELETE_FROM_DB,
                PLAYERHOOK_ON_LOGIN,
                PLAYERHOOK_ON_VICTIM_REWARD_AFTER,
            }) { }

        // Auto-sync: the account rank's titles at login and after each honorable kill; each achievement sub-tab's at login.
        void OnPlayerLogin(Player* player) override
        {
            if (Journal::GetConfig().enabled && player && !Journal::IsBot(player))
            {
                AutoSyncNow(player, false);
                Journal::PvpProgress::AutoSyncAtLogin(player);
            }
        }

        void OnPlayerVictimRewardAfter(Player* player, Player* /*victim*/, uint32& /*killerTitle*/, int32& /*victimRank*/, float& /*honor*/) override
        {
            if (Journal::GetConfig().enabled && player && !Journal::IsBot(player))
                AutoSyncNow(player, true);
        }

        void OnPlayerPVPKill(Player* killer, Player* killed) override
        {
            if (!Journal::GetConfig().enabled)
                return;
            RecordPvpKill(killer, killed);
            Journal::Goals::OnBountyKill(killer, killed);
            Journal::Goals::OnPlayerKill(killer, killed, Journal::PvpFigures::GaveHonor(killer, killed));
            Journal::PvpFigures::RecordKill(killer, killed, false);
        }

        // A pet's or totem's kill of a player counts for its owner.
        void OnPlayerKilledByCreature(Creature* killer, Player* killed) override
        {
            if (!killer || !Journal::GetConfig().enabled)
                return;
            Player* owner = killer->GetCharmerOrOwnerPlayerOrPlayerItself();
            if (!owner)
                Journal::PvpFigures::RecordNpcDeath(killer, killed);
            if (!owner || owner == killed)
                return;
            RecordPvpKill(owner, killed);
            Journal::Goals::OnBountyKill(owner, killed);
            Journal::Goals::OnPlayerKill(owner, killed, Journal::PvpFigures::GaveHonor(owner, killed));
            Journal::PvpFigures::RecordKill(owner, killed, true);
        }

        // Once for each creature that dies with a player to credit: the one who tapped it.
        void OnPlayerCreatureKillCredit(Player* player, Creature* killed) override
        {
            if (Journal::GetConfig().enabled)
                Journal::PvpFigures::RecordNpcKill(player, killed);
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
            Journal::PvpFigures::ForgetOldDays();
            CharacterDatabase.Execute("DELETE k FROM `mod_forever_journal_tofu_pvp_kills` k LEFT JOIN `characters` c ON c.`guid` = k.`guid` LEFT JOIN `characters` g ON g.`guid` = k.`ganker` WHERE c.`guid` IS NULL OR g.`guid` IS NULL");
        }
    };
}

void AddJournalTofuPvp()
{
    // PVP and its sub-commands (PVPA, PVPB, PVPC, PVPF, PVPG, PVPK, PVPL, PVPM, PVPQ, PVPS, PVPT, PVPU, PVPV, PVPW, PVPY), read live each time a sub-tab opens.
    Journal::RegisterCommand("PVP", HandlePvp, 2.0f);
    new JournalTofuPvpPlayer();
    new JournalTofuPvpGameObject();
    new JournalTofuPvpWorld();
    Journal::PvpProgress::AddScripts();
    Journal::PvpArena::AddScripts();
    Journal::PvpFigures::AddScripts();
    Journal::PvpFigures::AddWintergraspScripts();
}
