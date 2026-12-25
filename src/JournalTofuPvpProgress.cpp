/*
 * mod-forever-journal, Tofu Worldview fork: the PvP top tab's completion, achievement boxes, Syncs, faction mark totals, and Bounties (PvP silo, build 1, 2026-12-20).
 *
 * Wire (one registration PVP, in JournalTofuPvp.cpp; <team> is A or H, missing = the player's own):
 *
 *   PVPA:<req>:<team>  -> PVPAR:<req>:<rows>:<team>:<objectives tracked 0/1>, PVPAD rows, PVPAE: the achievement boxes and world PvP objectives
 *       X,<box>,<achievement>,<done by the team 0/1>,<first date>,<first by>        an achievement the team can earn
 *       O,<zone>,<objective>,<done by the team 0/1>,<first date>,<first by>,<name>   a world PvP objective (tracked 0 when built without core patch 0010: then only SI and GURU are recorded)
 *   PVPC:<req>         -> PVPCR:<req>:<rows>, PVPCD rows, PVPCE: completion of each sub-tab for both teams
 *       P,<tab>,<Alliance done>,<Alliance total>,<Horde done>,<Horde total>          tab: rank, bg, arena, world, bounty, combat, bosses
 *   PVPY:<req>:<tab>   -> PVPYR:<req>:<achievements granted>:<reputations raised>:<achievements held back by the progression stage>, PVPYE: Sync (tab bg, arena, world, bounty, combat, or bosses)
 *   PVPU:<req>[:<tab>:<0/1>] -> PVPUR:<req>:<rank>:<bg>:<arena>:<world>:<bounty>:<combat>:<bosses>, PVPUE: sets one sub-tab's Auto-sync (tab rank, bg, arena, world, bounty, combat, or bosses), then answers each one's, 1 on
 *   PVPM:<req>:<team>  -> PVPMR:<req>:<rows>:<team>, PVPMD rows, PVPME: marks and tokens
 *       M,<item>,<this character's count>,<the team's account total>
 *   PVPB:<req>:<team>  -> PVPBR:<req>:<rows>:<gankers on 0/1>:<team>, PVPBD rows, PVPBE: Bounties
 *       N,<tier M|A|E>,<guild name>                                                   a target guild: map gankers, assassins, elites
 *       H,<tier>,<guid>,<level>,<class>,<race>,<gender>,<online>,<hunting>,<kills>,<deaths>,<first kill>,<item level>,<zone>,<first by>,<name>,<guild rank>,<team>   an enemy target; kills, deaths, and the first kill are the team's; team: the name of the group it always hunts with, - alone (no bot has one yet)
 *
 * Achievement boxes (built at the first request): the game's PvP achievement categories (from recall, each checked to be a child of Player vs. Player, 95, with a log error when not):
 * Alterac Valley 14801, Arathi Basin 14802, Eye of the Storm 14803, Warsong Gulch 14804, Strand of the Ancients 14881, Isle of Conquest 15003, Wintergrasp 14901, and Arena 165,
 * split into the general box and one box per team size by the highest team or personal rating criterion's team type. Named boxes (achievements matched by their English name
 * anywhere in the achievement data, a missing name logged): Call to Arms, Any Battleground, Gurubashi Arena, Venture Bay, Faction Leaders, and Dueling. City Raids and Defense and the four Bounties boxes are lists of IDs. The server's own achievements go in by ID (OWN_BOXES), after the box's others: the level 19 ones, All Fronts, and Total War in Any Battleground, Every Banner on the Map in Objectives, No Crown in Faction Leaders, Hold the Gates in City Raids and Defense, the bounty ones in Bounties' boxes, and the duel ones in Dueling; Nineteen Flags and Siege Engineer come with their categories. Faction Leaders also takes every achievement for killing the faction bosses, found by its criteria (JournalTofuPvpBosses.h). Combat: every other achievement filed
 * directly under Player vs. Player, except those earned only by winning or playing battlegrounds, which are Any Battleground's. Statistics (counter achievements) and Realm Firsts are left out. A box lists only the achievements a team can earn (requiredFaction).
 *
 * Tabs and their boxes: bg = the six battlegrounds, Any Battleground, Call to Arms, and Wintergrasp; arena = the four arena boxes; world = Gurubashi Arena, Venture Bay, and Objectives (WORLD), plus the world PvP objectives;
 * bounty = All Bounties, Gankers, Assassins, and Elites; combat = Dueling and Combat; bosses (Cities) = Faction Leaders and City Raids and Defense.
 * World PvP objectives (since core patch 0010, Tofu.OutdoorPvP.CaptureHook = 1 in worldserver.conf): a capture point counts for a team once one of its characters stood at it
 * when it turned to that team (OnPlayerOutdoorPvPCapture: Hellfire Peninsula's 3 towers, Eastern Plaguelands' 4, Terokkar Forest's 5, Zangarmarsh's 2 beacons, Halaa,
 * Venture Bay); Silithyst counts once one of its characters turned some in (area triggers 4162 Alliance and 4168 Horde, read before the core's world PvP handler takes it).
 * the Gurubashi Arena chest (gameobject 179697) counts once one of its characters looted it (OnPlayerLootItem, once per chest).
 * Stored per character in mod_forever_journal_tofu_pvp_objectives (captures, first and last time); random and addclass bots are never recorded.
 * Completion: rank = the team's account rank (summed lifetime honorable kills against Journal::PvpRank) of 14; each achievement tab = its boxes' achievements done by any
 * character of the team; bounty = enemy targets (map gankers, assassins, and elites) killed at least once by a character of the team (mod_forever_journal_tofu_pvp_kills), of all of them, plus the bounty achievements; bosses = the city leaders the team hunts killed at least once by one of its characters (not their achievements, which would count the same kills twice), plus the achievements of City Raids and Defense.
 * Sync: every achievement of the tab's boxes that another character of the player's own team has and the player lacks, through Journal::Sync::Grant (titles, points,
 * and mailed item rewards come with it), except those past the player's own progression stage: an achievement's stage is the later of Era::Achievement's and its box's (BoxStage),
 * because arena and some battleground and Wintergrasp criteria name no map. Auto-sync (one switch per sub-tab and character, on by default; Chris, 2026-12-21): at login, the same
 * Sync for each achievement sub-tab whose switch is on, in one account read, silent apart from the player's own achievement pop-ups and the reward mail, skipped in GM mode and for
 * bots (Journal::IsBot, altbots included); Rank's Auto-sync is JournalTofuPvp.cpp's. The battleground Sync also raises each battleground reputation (Warsong Outriders or Silverwing Sentinels, The Defilers or
 * The League of Arathor, Frostwolf Clan or Stormpike Guard) to the team's best standing, never lowering one and with no spillover.
 *
 * Released under the MIT License.
 */

#include "JournalTofuPvpProgress.h"

#include "AchievementMgr.h"
#include "AreaDefines.h"
#include "AreaTriggerScript.h"
#include "Chat.h"
#include "Config.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "GameObjectData.h"
#include "GameTime.h"
#include "Guild.h"
#include "GuildMgr.h"
#include "Journal.h"
#include "JournalAccount.h"
#include "JournalSources.h"
#include "JournalTofuGoals.h"
#include "JournalTofuPvpBosses.h"
#include "JournalTofuPvpRank.h"
#include "JournalTofuPvpWire.h"
#include "JournalTofuSync.h"
#include "JournalTofuSeries.h"
#include "Log.h"
#include "ObjectAccessor.h"
#include "ObjectMgr.h"
#include "Player.h"
#include "PlayerScript.h"
#include "ReputationMgr.h"
#include "WorldScript.h"
#include <algorithm>
#include <array>
#include <atomic>
#include <map>
#include <mutex>
#include <set>
#include <unordered_set>

#if __has_include("RandomPlayerbotMgr.h")
#include "RandomPlayerbotMgr.h"
#define TOFU_PVPP_HAS_RANDOM_BOTS 1
#endif

#if __has_include("TofuAutonomousAlt.h") && __has_include("RandomPlayerbotMgr.h")
#include "RandomPlayerbotMgr.h"
#include "TofuAutonomousAlt.h"
#define TOFU_PVPP_HAS_GANKERS 1
#endif

#if defined(TOFU_PVPP_HAS_GANKERS) && __has_include("TofuPopulation.h")
#include "TofuPopulation.h"
#define TOFU_PVPP_HAS_ELITES 1
#endif

namespace
{
    using namespace Journal;
    using Journal::Account::Snapshot;

    enum Tab : uint8 { TAB_RANK = 0, TAB_BG, TAB_ARENA, TAB_WORLD, TAB_BOUNTY, TAB_COMBAT, TAB_BOSSES, TAB_COUNT };   // Auto-sync settings are stored by this number (AutoSyncIndex): add at the end
    char const* const TAB_KEYS[TAB_COUNT] = { "rank", "bg", "arena", "world", "bounty", "combat", "bosses" };

    struct Box
    {
        std::string key;
        Tab tab;
        std::vector<uint32> ids;
    };

    constexpr uint32 CAT_PVP = 95;
    constexpr uint32 CAT_ARENA = 165;

    struct CategoryBox { char const* key; uint32 category; Tab tab; uint32 map; };   // map: the battleground's, whose stage its achievements open at
    CategoryBox const CATEGORY_BOXES[] =
    {
        { "AV", 14801, TAB_BG, 30 },
        { "AB", 14802, TAB_BG, 529 },
        { "EY", 14803, TAB_BG, 566 },
        { "WS", 14804, TAB_BG, 489 },
        { "SA", 14881, TAB_BG, 607 },
        { "IC", 15003, TAB_BG, 628 },
        { "WG", 14901, TAB_BG, 571 },
    };

    struct NamedBox { char const* key; Tab tab; std::vector<char const*> names; };
    // Achievements matched by English name, both of a Horde and Alliance pair with one name; claimed before the categories are walked.
    std::vector<NamedBox> const NAMED_BOXES =
    {
        { "CTA", TAB_BG, { "Call to Arms!" } },
        { "ANYBG", TAB_BG, { "The Grim Reaper", "Damage Control", "Wrecking Ball", "The Justicar", "The Conqueror", "Battlemaster" } },
        { "GURU", TAB_WORLD, { "Gurubashi Arena Master", "Gurubashi Arena Grand Master" } },
        { "GH", TAB_WORLD, { "Grizzled Veteran" } },   // Venture Bay, Grizzly Hills: its PvP dailies; the key is the objective zone's
        { "LEADERS", TAB_BOSSES, { "For The Horde!", "For The Alliance!" } },   // and every achievement for killing the city leaders (BuildNow)
        { "CITIES", TAB_BOSSES, {} },   // City Raids and Defense
        { "BOUNTIES", TAB_BOUNTY, {} },   // all bounties, then one box per guild of targets
        { "GANKERS", TAB_BOUNTY, {} },
        { "ASSASSINS", TAB_BOUNTY, {} },
        { "ELITES", TAB_BOUNTY, {} },
        { "DUEL", TAB_COMBAT, { "Duel-icious", "Tilted!" } },
        { "WORLD", TAB_WORLD, {} },
    };

    // City Defender and Wrath of the Horde and of the Alliance, Alliance and Horde.
    constexpr uint32 CITY_DEFENDER_A = 388, CITY_DEFENDER_H = 1006, WRATH_OF_THE_HORDE = 603, WRATH_OF_THE_ALLIANCE = 604;

    // The achievements that belong in a box their category or criteria don't say, in the order the box shows them: the server's own (IDs: JournalTofuGoals.h) and the city ones.
    struct OwnBox { char const* key; std::vector<uint32> ids; };
    std::vector<OwnBox> const OWN_BOXES =
    {
        { "ANYBG", { Goals::NINETEEN_WINS, Goals::BIG_FISH_A, Goals::BIG_FISH_H, Goals::FULL_FLAGG, Goals::KING_OF_NINETEENS_A, Goals::KING_OF_NINETEENS_H, Goals::ALL_FRONTS_A, Goals::ALL_FRONTS_H, Goals::TOTAL_WAR_A, Goals::TOTAL_WAR_H } },
        { "LEADERS", { Goals::NO_CROWN_A, Goals::NO_CROWN_H } },
        { "CITIES", { CITY_DEFENDER_A, CITY_DEFENDER_H, WRATH_OF_THE_HORDE, WRATH_OF_THE_ALLIANCE, Goals::HOLD_THE_GATES_A, Goals::HOLD_THE_GATES_H } },
        { "BOUNTIES", { Goals::BOUNTY_BOARD } },
        { "GANKERS", { Goals::CLANKERS_DOZEN, Goals::OUT_OF_ORDER } },
        { "ASSASSINS", { Goals::BROTHERHOOD } },
        { "ELITES", { Goals::METHOD } },
        { "DUEL", { Goals::TEN_PACES_TURN, Goals::TEN_PACES_DRAW } },
        { "WORLD", { Goals::EVERY_BANNER_A, Goals::EVERY_BANNER_H } },
    };

    // World PvP objectives: capture points by their gameobject entry (from the core's OutdoorPvP scripts), Silithyst by its turn-in area trigger, per team, and the Gurubashi Arena chest by its gameobject entry.
    struct Objective { char const* zone; uint32 id; int team; };   // team: -1 both, else the TeamId that can earn it
    Objective const OBJECTIVES[] =
    {
        { "HP", 182175, -1 }, { "HP", 182174, -1 }, { "HP", 182173, -1 },
        { "ZM", 182523, -1 }, { "ZM", 182522, -1 },
        { "TF", 183104, -1 }, { "TF", 183411, -1 }, { "TF", 183412, -1 }, { "TF", 183413, -1 }, { "TF", 183414, -1 },
        { "NA", 182210, -1 },
        { "EP", 182097, -1 }, { "EP", 181899, -1 }, { "EP", 182098, -1 }, { "EP", 182096, -1 },
        { "SI", 4162, TEAM_ALLIANCE }, { "SI", 4168, TEAM_HORDE },
        { "GH", 189310, -1 },
        { "GURU", 179697, -1 },
    };
    constexpr uint32 GURUBASHI_CHEST = 179697;   // Arena Treasure Chest
    constexpr uint32 SILITHYST_FLAG = 29519;   // the aura a player carries Silithyst with (core OutdoorPvPSI.h)

    bool ObjectiveForTeam(Objective const& o, TeamId team)
    {
        return o.team < 0 || TeamId(o.team) == team;
    }

    // Whether this build records an objective: captures need core patch 0010.
    bool ObjectiveTracked(Objective const& o)
    {
#ifdef TOFU_CORE_PATCH_0010_OUTDOOR_PVP_CAPTURE
        (void)o;
        return true;
#else
        return std::string_view(o.zone) == "SI" || std::string_view(o.zone) == "GURU";
#endif
    }

    std::string ObjectiveName(Objective const& o)
    {
        if (std::string_view(o.zone) == "SI")
            return "Silithyst turned in";
        if (GameObjectTemplate const* t = sObjectMgr->GetGameObjectTemplate(o.id))
            if (!t->name.empty())
                return t->name;
        return "Objective " + std::to_string(o.id);
    }

    bool ObjectiveKnown(uint32 id)
    {
        for (Objective const& o : OBJECTIVES)
            if (o.id == id)
                return true;
        return false;
    }

    // Map threads: one row per character and objective.
    void RecordObjective(Player* player, uint32 id)
    {
        if (!player || !ObjectiveKnown(id))
            return;
#ifdef TOFU_PVPP_HAS_RANDOM_BOTS
        // Random and addclass bots are on no player's account; altbots are, and count.
        if (sRandomPlayerbotMgr.IsRandomBot(player) || sRandomPlayerbotMgr.IsAddclassBot(player))
            return;
#endif
        uint32 now = uint32(GameTime::GetGameTime().count());
        CharacterDatabase.Execute("INSERT INTO `mod_forever_journal_tofu_pvp_objectives` (`guid`, `objective`, `captures`, `first_time`, `last_time`) VALUES ({}, {}, 1, {}, {}) "
            "ON DUPLICATE KEY UPDATE `captures` = `captures` + 1, `last_time` = VALUES(`last_time`)", player->GetGUID().GetCounter(), id, now, now);
        Goals::OnObjective(player, id);
    }

    // Each objective a team's characters have, with the earliest time and who.
    struct ObjectiveDone { uint32 first = 0; uint32 by = 0; };
    std::unordered_map<uint32, ObjectiveDone> ObjectivesDone(std::string const& guids)
    {
        std::unordered_map<uint32, ObjectiveDone> out;
        if (!guids.empty())
            if (QueryResult result = CharacterDatabase.Query("SELECT `guid`, `objective`, `first_time` FROM `mod_forever_journal_tofu_pvp_objectives` WHERE `guid` IN ({})", guids))
                do
                {
                    Field* f = result->Fetch();
                    ObjectiveDone& d = out[f[1].Get<uint32>()];
                    uint32 first = f[2].Get<uint32>();
                    if (!d.by || (first && first < d.first))
                    {
                        d.first = first;
                        d.by = f[0].Get<uint32>();
                    }
                } while (result->NextRow());
        return out;
    }

    // The battleground reputations, by English faction name, per team.
    struct Reputation { char const* alliance; char const* horde; };
    Reputation const BG_REPUTATIONS[] =
    {
        { "Silverwing Sentinels", "Warsong Outriders" },
        { "The League of Arathor", "The Defilers" },
        { "Stormpike Guard", "Frostwolf Clan" },
    };

    std::once_flag sBuildOnce;
    std::vector<Box> sBoxes;
    std::array<FactionEntry const*, 6> sReputations{};   // Alliance 0 to 2, Horde 3 to 5

    bool Countable(AchievementEntry const* a)
    {
        return a && !(a->flags & (ACHIEVEMENT_FLAG_COUNTER | ACHIEVEMENT_FLAG_REALM_FIRST_REACH | ACHIEVEMENT_FLAG_REALM_FIRST_KILL));
    }

    bool ForTeam(AchievementEntry const* a, TeamId team)
    {
        if (a->requiredFaction == ACHIEVEMENT_FACTION_ANY)
            return true;
        return team == TEAM_HORDE ? a->requiredFaction == ACHIEVEMENT_FACTION_HORDE : a->requiredFaction == ACHIEVEMENT_FACTION_ALLIANCE;
    }

    // The team size of an arena rating achievement (2, 3, or 5), else 0.
    uint32 ArenaTeamType(uint32 achievement)
    {
        if (AchievementCriteriaEntryList const* criteria = sAchievementMgr->GetAchievementCriteriaByAchievement(achievement))
            for (AchievementCriteriaEntry const* c : *criteria)
            {
                if (c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_HIGHEST_TEAM_RATING)
                    return c->highest_team_rating.teamtype;
                if (c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_HIGHEST_PERSONAL_RATING)
                    return c->highest_personal_rating.teamtype;
            }
        return 0;
    }

    // Whether every criterion of an achievement is winning or playing battlegrounds.
    bool OnlyBattlegrounds(uint32 achievement)
    {
        AchievementCriteriaEntryList const* criteria = sAchievementMgr->GetAchievementCriteriaByAchievement(achievement);
        return criteria && !criteria->empty() && std::all_of(criteria->begin(), criteria->end(), [](AchievementCriteriaEntry const* c)
        {
            return c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_WIN_BG || c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_BATTLEGROUND;
        });
    }

    void CheckCategory(uint32 category)
    {
        AchievementCategoryEntry const* c = sAchievementCategoryStore.LookupEntry(category);
        if (!c || uint32(c->parentCategory) != CAT_PVP)
            LOG_ERROR("module", "mod-forever-journal: PvP tab: achievement category {} is not a child of Player vs. Player (95); its box may be empty or wrong", category);
    }

    void BuildNow()
    {
        std::unordered_set<uint32> claimed;
        for (NamedBox const& nb : NAMED_BOXES)
        {
            Box box{ nb.key, nb.tab, {} };
            for (char const* name : nb.names)
            {
                std::string want = Lower(name);
                AchievementEntry const* found = nullptr;
                for (uint32 id = 0; id < sAchievementStore.GetNumRows(); ++id)
                    if (AchievementEntry const* a = sAchievementStore.LookupEntry(id))
                        if (Countable(a) && (!found || a->categoryId == found->categoryId) && Lower(DbcString(a->name)) == want)
                        {
                            found = a;
                            box.ids.push_back(id);
                            claimed.insert(id);
                        }
                if (!found)
                    LOG_ERROR("module", "mod-forever-journal: PvP tab: no achievement named \"{}\" for the {} box", name, nb.key);
            }
            // The leaders' own achievements before the metas, in the order the page shows the leaders.
            if (box.key == "LEADERS")
            {
                std::vector<uint32> own;
                for (uint32 id : PvpBosses::Achievements())
                    if (Countable(sAchievementStore.LookupEntry(id)) && claimed.insert(id).second)
                        own.push_back(id);
                box.ids.insert(box.ids.begin(), own.begin(), own.end());
            }
            for (OwnBox const& own : OWN_BOXES)
                if (box.key == own.key)
                    for (uint32 id : own.ids)
                        if (Countable(sAchievementStore.LookupEntry(id)) && claimed.insert(id).second)
                            box.ids.push_back(id);
            sBoxes.push_back(box);
        }

        for (CategoryBox const& cb : CATEGORY_BOXES)
            CheckCategory(cb.category);
        CheckCategory(CAT_ARENA);

        std::map<uint32, std::size_t> byCategory;
        for (CategoryBox const& cb : CATEGORY_BOXES)
        {
            byCategory[cb.category] = sBoxes.size();
            sBoxes.push_back(Box{ cb.key, cb.tab, {} });
        }
        std::size_t const arena = sBoxes.size();
        sBoxes.push_back(Box{ "ARENA", TAB_ARENA, {} });
        sBoxes.push_back(Box{ "ARENA2", TAB_ARENA, {} });
        sBoxes.push_back(Box{ "ARENA3", TAB_ARENA, {} });
        sBoxes.push_back(Box{ "ARENA5", TAB_ARENA, {} });
        std::size_t const combat = sBoxes.size();
        std::size_t const anyBattleground = std::size_t(std::find_if(sBoxes.begin(), sBoxes.end(), [](Box const& b) { return b.key == "ANYBG"; }) - sBoxes.begin());
        sBoxes.push_back(Box{ "COMBAT", TAB_COMBAT, {} });

        // RANK: the 28 rank Feats of Strength (one per rank title and faction; their criterion is ACHIEVEMENT_CRITERIA_TYPE_OWN_RANK with the rank as its asset), rank 1 to 14, Horde before Alliance. Honor Rank shows them; they stay out of the completion count and of every achievement Sync, because they come only with the faction's rank (PvpRank::Grant).
        {
            std::vector<std::pair<uint32, uint32>> ranks;   // (rank * 2 + Alliance, achievement)
            for (uint32 id = 0; id < sAchievementCriteriaStore.GetNumRows(); ++id)
                if (AchievementCriteriaEntry const* c = sAchievementCriteriaStore.LookupEntry(id))
                    if (c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_OWN_RANK)
                        if (AchievementEntry const* a = sAchievementStore.LookupEntry(c->referredAchievement))
                            if (!claimed.count(a->ID))
                            {
                                ranks.emplace_back(c->own_rank.rank * 2 + (a->requiredFaction == ACHIEVEMENT_FACTION_ALLIANCE ? 1 : 0), a->ID);
                                claimed.insert(a->ID);
                            }
            std::sort(ranks.begin(), ranks.end());
            Box box{ "RANK", TAB_RANK, {} };
            for (auto const& [order, id] : ranks)
                box.ids.push_back(id);
            sBoxes.push_back(box);
        }

        for (uint32 id = 0; id < sAchievementStore.GetNumRows(); ++id)
        {
            AchievementEntry const* a = sAchievementStore.LookupEntry(id);
            if (!Countable(a) || claimed.count(id))
                continue;
            auto itr = byCategory.find(a->categoryId);
            if (itr != byCategory.end())
                sBoxes[itr->second].ids.push_back(id);
            else if (a->categoryId == CAT_ARENA)
            {
                uint32 type = ArenaTeamType(id);
                sBoxes[arena + (type == 2 ? 1 : type == 3 ? 2 : type == 5 ? 3 : 0)].ids.push_back(id);
            }
            else if (a->categoryId == CAT_PVP)
                sBoxes[OnlyBattlegrounds(id) ? anyBattleground : combat].ids.push_back(id);
        }

        std::string summary;
        for (Box const& b : sBoxes)
            summary += (summary.empty() ? "" : ", ") + b.key + " " + std::to_string(b.ids.size());
        LOG_INFO("module", "mod-forever-journal: PvP tab: achievement boxes {}", summary);

        for (std::size_t i = 0; i < std::size(BG_REPUTATIONS); ++i)
            for (uint8 t = 0; t < 2; ++t)
            {
                std::string want = Lower(t == 0 ? BG_REPUTATIONS[i].alliance : BG_REPUTATIONS[i].horde);
                for (uint32 id = 0; id < sFactionStore.GetNumRows(); ++id)
                    if (FactionEntry const* f = sFactionStore.LookupEntry(id))
                        if (f->CanHaveReputation() && Lower(DbcString(f->name)) == want)
                        {
                            sReputations[t * 3 + i] = f;
                            break;
                        }
                if (!sReputations[t * 3 + i])
                    LOG_ERROR("module", "mod-forever-journal: PvP tab: no reputation faction named \"{}\"; the battleground Sync leaves it out", t == 0 ? BG_REPUTATIONS[i].alliance : BG_REPUTATIONS[i].horde);
            }
    }

    void Build()
    {
        std::call_once(sBuildOnce, BuildNow);
    }

    std::vector<uint32> AllBoxIds(int tab = -1)
    {
        std::vector<uint32> out;
        for (Box const& b : sBoxes)
            if (tab < 0 || b.tab == tab)
                out.insert(out.end(), b.ids.begin(), b.ids.end());
        return out;
    }

    TeamId CharacterTeam(Account::Character const* c)
    {
        return c && c->team == TEAM_HORDE ? TEAM_HORDE : TEAM_ALLIANCE;
    }

    // The earliest record of a team's character for an entry, or nullptr.
    Account::Done const* DoneOnTeam(Snapshot const& snap, Account::Kind kind, uint32 id, TeamId team)
    {
        if (std::vector<Account::Done> const* who = snap.Who(kind, id))
            for (Account::Done const& d : *who)
                if (Account::Character const* c = snap.Find(d.guid))
                    if (CharacterTeam(c) == team)
                        return &d;
        return nullptr;
    }

    std::string NameOf(Snapshot const& snap, uint32 guid)
    {
        Account::Character const* c = snap.Find(guid);
        return c ? c->name : std::string("-");
    }

    std::string Guids(Snapshot const& snap, TeamId team)
    {
        std::string out;
        for (Account::Character const& c : snap.characters)
            if (CharacterTeam(&c) == team)
                out += (out.empty() ? "" : ",") + std::to_string(c.guid);
        return out;
    }

    char TeamLetter(TeamId team)
    {
        return team == TEAM_HORDE ? 'H' : 'A';
    }

    // ---- bounty targets (the playerbots fork's two ganker guilds and its elite guild) ----

    struct Ganker
    {
        uint32 guid = 0;
        char tier = 'M';
        std::string name;
        uint8 level = 0;
        uint8 cls = 0;
        uint8 race = 0;
        uint8 gender = 0;
        std::string rank;   // its guild rank's name
    };

#ifdef TOFU_PVPP_HAS_ELITES
    // The guild of the fixed random-bot population's elites. Read once, as mod-playerbots does.
    std::string const& EliteGuildName()
    {
        static std::string const name = sConfigMgr->GetOption<std::string>("Playerbots.TofuPopulation.EliteGuild", "Method", false);
        return name;
    }
#endif

    // The guilds whose members are bounty targets, by tier: map gankers, assassins, and elites. A guild with the elites' name led by a player is no role guild (IsRoleGuild) and is left out.
    std::vector<std::pair<char, uint32>> BountyGuilds()
    {
        std::vector<std::pair<char, uint32>> out;
#ifdef TOFU_PVPP_HAS_GANKERS
        TofuAutonomousAlt::GankSettings const settings = TofuAutonomousAlt::GetGankSettings();
        for (auto const& [tier, id] : { std::pair<char, uint32>{ 'M', settings.mapGankerGuildId }, { 'A', settings.assassinGuildId } })
            if (id)
                out.emplace_back(tier, id);
#ifdef TOFU_PVPP_HAS_ELITES
        if (!EliteGuildName().empty())
            if (Guild* elite = sGuildMgr->GetGuildByName(EliteGuildName()))
                if (TofuPopulation::IsRoleGuild(elite->GetId()))
                    out.emplace_back('E', elite->GetId());
#endif
#endif
        return out;
    }

    std::vector<Ganker> LoadGankers(bool& on, std::vector<std::pair<char, std::string>>& guilds)
    {
        std::vector<Ganker> out;
        on = false;
#ifdef TOFU_PVPP_HAS_GANKERS
        on = TofuAutonomousAlt::GetGankSettings().enable;
        std::string ids;
        std::unordered_map<uint32, char> tiers;
        for (auto const& [tier, id] : BountyGuilds())
        {
            if (Guild* guild = sGuildMgr->GetGuildById(id))
                guilds.emplace_back(tier, guild->GetName());
            tiers[id] = tier;
            ids += (ids.empty() ? "" : ",") + std::to_string(id);
        }
        if (!ids.empty())
            if (QueryResult result = CharacterDatabase.Query("SELECT c.`guid`, c.`name`, c.`level`, c.`class`, c.`race`, gm.`guildid`, c.`gender`, gr.`rname` FROM `guild_member` gm JOIN `characters` c ON c.`guid` = gm.`guid` LEFT JOIN `guild_rank` gr ON gr.`guildid` = gm.`guildid` AND gr.`rid` = gm.`rank` WHERE gm.`guildid` IN ({})", ids))
                do
                {
                    Field* f = result->Fetch();
                    Ganker g;
                    g.guid = f[0].Get<uint32>();
                    g.name = f[1].Get<std::string>();
                    g.level = f[2].Get<uint8>();
                    g.cls = f[3].Get<uint8>();
                    g.race = f[4].Get<uint8>();
                    g.tier = tiers[f[5].Get<uint32>()];
                    g.gender = f[6].Get<uint8>();
                    g.rank = f[7].IsNull() ? std::string() : f[7].Get<std::string>();
                    out.push_back(g);
                } while (result->NextRow());
#else
        (void)guilds;
#endif
        return out;
    }

    // The gankers a team's characters have killed at least once.
    std::unordered_set<uint32> KilledGankers(std::string const& guids)
    {
        std::unordered_set<uint32> out;
        if (!guids.empty())
            if (QueryResult result = CharacterDatabase.Query("SELECT DISTINCT `ganker` FROM `mod_forever_journal_tofu_pvp_kills` WHERE `kills` > 0 AND `guid` IN ({})", guids))
                do
                {
                    out.insert(result->Fetch()[0].Get<uint32>());
                } while (result->NextRow());
        return out;
    }

    bool CountsForItemLevel(uint8 slot)
    {
        return slot < EQUIPMENT_SLOT_END && slot != EQUIPMENT_SLOT_BODY && slot != EQUIPMENT_SLOT_TABARD;
    }

    // Average item level of what each ganker wears: online ones from memory, the rest from their saved inventory.
    std::unordered_map<uint32, uint32> ItemLevels(std::vector<Ganker const*> const& gankers)
    {
        std::unordered_map<uint32, std::pair<uint32, uint32>> sums;   // guid -> (sum, count)
        std::string offline;
        for (Ganker const* g : gankers)
        {
            Player* bot = ObjectAccessor::FindPlayerByLowGUID(g->guid);
            if (bot && bot->IsInWorld())
            {
                for (uint8 slot = EQUIPMENT_SLOT_START; slot < EQUIPMENT_SLOT_END; ++slot)
                    if (CountsForItemLevel(slot))
                        if (Item* item = bot->GetItemByPos(INVENTORY_SLOT_BAG_0, slot))
                        {
                            sums[g->guid].first += item->GetTemplate()->ItemLevel;
                            ++sums[g->guid].second;
                        }
            }
            else
                offline += (offline.empty() ? "" : ",") + std::to_string(g->guid);
        }
        if (!offline.empty())
            if (QueryResult result = CharacterDatabase.Query("SELECT ci.`guid`, ci.`slot`, ii.`itemEntry` FROM `character_inventory` ci JOIN `item_instance` ii ON ii.`guid` = ci.`item` WHERE ci.`bag` = 0 AND ci.`slot` < {} AND ci.`guid` IN ({})", uint32(EQUIPMENT_SLOT_END), offline))
                do
                {
                    Field* f = result->Fetch();
                    if (!CountsForItemLevel(f[1].Get<uint8>()))
                        continue;
                    if (ItemTemplate const* proto = sObjectMgr->GetItemTemplate(f[2].Get<uint32>()))
                    {
                        sums[f[0].Get<uint32>()].first += proto->ItemLevel;
                        ++sums[f[0].Get<uint32>()].second;
                    }
                } while (result->NextRow());
        std::unordered_map<uint32, uint32> out;
        for (auto const& [guid, s] : sums)
            out[guid] = s.second ? s.first / s.second : 0;
        return out;
    }

    // ---- reputation (battleground Sync) ----

    int32 BaseReputationOf(FactionEntry const* f, uint8 race, uint8 cls)
    {
        uint32 raceMask = race ? (1 << (race - 1)) : 0;
        uint32 classMask = cls ? (1 << (cls - 1)) : 0;
        for (int i = 0; i < 4; ++i)
            if ((f->BaseRepRaceMask[i] & raceMask || (f->BaseRepRaceMask[i] == 0 && f->BaseRepClassMask[i] != 0))
                && (f->BaseRepClassMask[i] & classMask || f->BaseRepClassMask[i] == 0))
                return f->BaseRepValue[i];
        return 0;
    }

    // Raises the viewer's battleground reputations to its team's best standing; returns how many rose.
    uint32 SyncReputations(Player* viewer, Snapshot const& snap)
    {
        TeamId team = viewer->GetTeamId(true);
        std::vector<FactionEntry const*> factions;
        for (std::size_t i = 0; i < std::size(BG_REPUTATIONS); ++i)
            if (FactionEntry const* f = sReputations[(team == TEAM_HORDE ? 3 : 0) + i])
                factions.push_back(f);
        if (factions.empty())
            return 0;

        std::unordered_map<uint32, int32> best;   // faction id -> total standing
        std::string offline;
        for (Account::Character const& c : snap.characters)
        {
            if (CharacterTeam(&c) != team || c.guid == snap.viewer)
                continue;
            Player* other = ObjectAccessor::FindPlayerByLowGUID(c.guid);
            if (other && other->IsInWorld())
            {
                for (FactionEntry const* f : factions)
                {
                    int32 v = other->GetReputationMgr().GetReputation(f);
                    auto itr = best.find(f->ID);
                    if (itr == best.end() || v > itr->second)
                        best[f->ID] = v;
                }
            }
            else
                offline += (offline.empty() ? "" : ",") + std::to_string(c.guid);
        }
        if (!offline.empty())
        {
            std::string ids;
            for (FactionEntry const* f : factions)
                ids += (ids.empty() ? "" : ",") + std::to_string(f->ID);
            if (QueryResult result = CharacterDatabase.Query("SELECT `guid`, `faction`, `standing` FROM `character_reputation` WHERE `guid` IN ({}) AND `faction` IN ({})", offline, ids))
                do
                {
                    Field* fld = result->Fetch();
                    Account::Character const* c = snap.Find(fld[0].Get<uint32>());
                    FactionEntry const* f = sFactionStore.LookupEntry(fld[1].Get<uint32>());
                    if (!c || !f)
                        continue;
                    int32 v = BaseReputationOf(f, c->race, c->cls) + fld[2].Get<int32>();
                    auto itr = best.find(f->ID);
                    if (itr == best.end() || v > itr->second)
                        best[f->ID] = v;
                } while (result->NextRow());
        }

        uint32 raised = 0;
        ReputationMgr& mgr = viewer->GetReputationMgr();
        for (FactionEntry const* f : factions)
        {
            auto itr = best.find(f->ID);
            if (itr == best.end() || itr->second <= mgr.GetReputation(f))
                continue;
            if (mgr.SetOneFactionReputation(f, float(itr->second), false))
                ++raised;
        }
        if (raised)
            mgr.SendStates();
        return raised;
    }

    constexpr uint32 ARENA_MAP = 559;   // Nagrand Arena: the arena brackets open with it (as the Arena sub-tab's lock)

    // The progression stage a box's content opens at; 0 for the boxes of no one place.
    uint8 BoxStage(Box const& box)
    {
        if (box.tab == TAB_ARENA)
            return Era::Map(ARENA_MAP);
        for (CategoryBox const& cb : CATEGORY_BOXES)
            if (box.key == cb.key)
                return box.key == "WG" ? Era::Zone(cb.map, AREA_WINTERGRASP) : Era::Map(cb.map);
        return 0;
    }

    constexpr uint32 TILTED = 2772;          // a mounted duel at the Argent Tournament; its criterion names no place
    constexpr uint32 ZONE_ICECROWN = 210;

    // The progression stage an achievement of a box opens at (Sync's limit and the lock shown).
    uint8 StageOf(Box const& box, uint32 id)
    {
        uint8 const stage = std::max(BoxStage(box), Era::Achievement(id));
        return id == TILTED ? std::max(stage, Era::Zone(571, ZONE_ICECROWN)) : stage;
    }

    Tab TabFromArg(std::string_view arg)
    {
        for (uint8 t = TAB_BG; t < TAB_COUNT; ++t)
            if (arg == TAB_KEYS[t])
                return Tab(t);
        return TAB_COUNT;
    }
}

namespace Journal::PvpProgress
{
    std::unordered_map<uint32, Totals> LoadTotals(std::vector<Journal::Account::Character> const& characters)
    {
        std::unordered_map<uint32, Totals> out;
        std::string offline;
        for (Journal::Account::Character const& c : characters)
        {
            Player* p = ObjectAccessor::FindPlayerByLowGUID(c.guid);
            if (p && p->IsInWorld())
            {
                uint32 const kills = p->GetUInt32Value(PLAYER_FIELD_KILLS);
                out[c.guid] = { p->GetUInt32Value(PLAYER_FIELD_LIFETIME_HONORABLE_KILLS), p->GetHonorPoints(), PAIR32_LOPART(kills), p->GetUInt32Value(PLAYER_FIELD_TODAY_CONTRIBUTION),
                    PAIR32_HIPART(kills), p->GetUInt32Value(PLAYER_FIELD_YESTERDAY_CONTRIBUTION) };
            }
            else
                offline += (offline.empty() ? "" : ",") + std::to_string(c.guid);
        }
        if (!offline.empty())
        {
            // The core rolls today into yesterday on the first honor update of a new day (Player::UpdateHonorFields); a character logged out since then still holds the old day's figures.
            uint64 const now = uint64(GameTime::GetGameTime().count());
            uint64 const today = now / DAY * DAY;
            uint64 const yesterday = today - DAY;
            if (QueryResult result = CharacterDatabase.Query("SELECT `guid`, `totalKills`, `totalHonorPoints`, `todayKills`, `todayHonorPoints`, `yesterdayKills`, `yesterdayHonorPoints`, `logout_time` FROM `characters` WHERE `guid` IN ({})", offline))
                do
                {
                    Field* f = result->Fetch();
                    Totals t{ f[1].Get<uint32>(), f[2].Get<uint32>(), f[3].Get<uint16>(), f[4].Get<uint32>(), f[5].Get<uint16>(), f[6].Get<uint32>() };
                    uint64 const logout = f[7].Get<uint32>();
                    if (logout < today)
                    {
                        if (logout >= yesterday)
                        {
                            t.yesterdayKills = t.todayKills;
                            t.yesterdayHonor = t.todayHonor;
                        }
                        else
                            t.yesterdayKills = t.yesterdayHonor = 0;
                        t.todayKills = t.todayHonor = 0;
                    }
                    out[f[0].Get<uint32>()] = t;
                } while (result->NextRow());
        }
        return out;
    }

    TeamId RequestedTeam(Player* player, std::vector<std::string_view> const& args)
    {
        char const letter = PvpWire::Team(args);
        return letter == 'A' ? TEAM_ALLIANCE : letter == 'H' ? TEAM_HORDE : player->GetTeamId(true);
    }

    void HandleBoxes(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        Build();
        TeamId team = RequestedTeam(player, args);
        Account::Load(player, { { Account::KIND_ACHIEVEMENT, AllBoxIds() } }, [req, team](Player* viewer, Snapshot const& snap)
        {
            if (!viewer)
                return;
            std::vector<std::string> rows;
            for (Box const& b : sBoxes)
            {
                for (uint32 id : b.ids)
                {
                    AchievementEntry const* a = sAchievementStore.LookupEntry(id);
                    if (!a || !ForTeam(a, team))
                        continue;
                    // last, the stage it opens at, by the same rule as Sync (PullTab)
                    Account::Done const* d = DoneOnTeam(snap, Account::KIND_ACHIEVEMENT, id, team);
                    rows.push_back("X," + b.key + "," + std::to_string(id) + "," + (d ? "1" : "0") + "," + std::to_string(d ? d->date : 0) + "," + Escape(d ? NameOf(snap, d->guid) : std::string("-"), 16)
                        + "," + std::to_string(StageOf(b, id)));
                }
            }
            std::unordered_map<uint32, ObjectiveDone> objectives = ObjectivesDone(Guids(snap, team));
            for (Objective const& o : OBJECTIVES)
            {
                if (!ObjectiveForTeam(o, team))
                    continue;
                auto itr = objectives.find(o.id);
                bool done = itr != objectives.end();
                rows.push_back(std::string("O,") + o.zone + "," + std::to_string(o.id) + "," + (done ? "1" : "0") + "," + std::to_string(done ? itr->second.first : 0)
                    + "," + Escape(done ? NameOf(snap, itr->second.by) : std::string("-"), 16) + "," + Escape(ObjectiveName(o), 40));
            }
#ifdef TOFU_CORE_PATCH_0010_OUTDOOR_PVP_CAPTURE
            bool const tracked = true;
#else
            bool const tracked = false;
#endif
            Send(viewer, "PVPAR:" + req + ":" + std::to_string(rows.size()) + ":" + TeamLetter(team) + ":" + (tracked ? "1" : "0"));
            SendRows(viewer, "PVPAD:" + req, rows);
            Send(viewer, "PVPAE:" + req);
        });
    }

    void HandleCompletion(Player* player, std::string const& req)
    {
        Build();
        // AllBoxIds holds the bosses' achievements too (the LEADERS box), as PvpBosses::FirstKill needs.
        Account::Load(player, { { Account::KIND_ACHIEVEMENT, AllBoxIds() }, { Account::KIND_KILL, PvpBosses::Entries() } }, [req](Player* viewer, Snapshot const& snap)
        {
            if (!viewer)
                return;
            struct Count { uint32 done = 0; uint32 total = 0; };
            std::array<std::array<Count, TAB_COUNT>, 2> counts{};

            std::unordered_map<uint32, Totals> totals = LoadTotals(snap.characters);
            std::array<uint32, 2> kills{};
            for (Account::Character const& c : snap.characters)
                kills[CharacterTeam(&c)] += totals[c.guid].kills;
            for (uint8 t = 0; t < 2; ++t)
                counts[t][TAB_RANK] = { PvpRank::For(kills[t]), PvpRank::RANKS };

            for (PvpBosses::Boss const& b : PvpBosses::ALL)
            {
                Count& c = counts[b.hunters][TAB_BOSSES];
                ++c.total;
                if (Account::Done first; PvpBosses::FirstKill(snap, b.entry, b.hunters, first))
                    ++c.done;
            }

            // Honor Rank counts ranks and Cities leaders (above), not the boxes of the same things.
            for (Box const& b : sBoxes)
            {
                if (b.tab == TAB_RANK || b.key == "LEADERS")
                    continue;
                // A series counts once, at its last step, as the addon's boxes list it (J.Series.Rows).
                for (uint8 t = 0; t < 2; ++t)
                {
                    std::vector<uint32> ids;
                    for (uint32 id : b.ids)
                        if (AchievementEntry const* a = sAchievementStore.LookupEntry(id))
                            if (ForTeam(a, TeamId(t)))
                                ids.push_back(id);
                    for (uint32 id : Series::FinalSteps(ids))
                    {
                        ++counts[t][b.tab].total;
                        if (DoneOnTeam(snap, Account::KIND_ACHIEVEMENT, id, TeamId(t)))
                            ++counts[t][b.tab].done;
                    }
                }
            }

            // World PvP objectives count only where they can be tracked.
            for (uint8 t = 0; t < 2; ++t)
            {
                std::unordered_map<uint32, ObjectiveDone> objectives = ObjectivesDone(Guids(snap, TeamId(t)));
                for (Objective const& o : OBJECTIVES)
                    if (ObjectiveForTeam(o, TeamId(t)) && ObjectiveTracked(o))
                    {
                        ++counts[t][TAB_WORLD].total;
                        if (objectives.count(o.id))
                            ++counts[t][TAB_WORLD].done;
                    }
            }

            bool on = false;
            std::vector<std::pair<char, std::string>> guilds;
            std::vector<Ganker> gankers = LoadGankers(on, guilds);
            for (uint8 t = 0; t < 2; ++t)
            {
                std::unordered_set<uint32> killed = KilledGankers(Guids(snap, TeamId(t)));
                for (Ganker const& g : gankers)
                    if (Player::TeamIdForRace(g.race) != TeamId(t))
                    {
                        ++counts[t][TAB_BOUNTY].total;
                        if (killed.count(g.guid))
                            ++counts[t][TAB_BOUNTY].done;
                    }
            }

            std::vector<std::string> rows;
            for (uint8 tab = 0; tab < TAB_COUNT; ++tab)
                rows.push_back(std::string("P,") + TAB_KEYS[tab] + "," + std::to_string(counts[TEAM_ALLIANCE][tab].done) + "," + std::to_string(counts[TEAM_ALLIANCE][tab].total)
                    + "," + std::to_string(counts[TEAM_HORDE][tab].done) + "," + std::to_string(counts[TEAM_HORDE][tab].total));
            Send(viewer, "PVPCR:" + req + ":" + std::to_string(rows.size()));
            SendRows(viewer, "PVPCD:" + req, rows);
            Send(viewer, "PVPCE:" + req);
        });
    }

    // One sub-tab's Sync on a loaded snapshot (Sync now and Auto-sync): the achievements of its boxes the player's own team has and the player lacks, up to the player's stage, and for bg the battleground reputations. The caller checks GM mode first.
    struct Pulled { uint32 granted = 0; uint32 raised = 0; uint32 heldBack = 0; };

    Pulled PullTab(Player* viewer, Snapshot const& snap, Tab tab, char const* how)
    {
        Pulled out;
        TeamId team = viewer->GetTeamId(true);
        for (Box const& b : sBoxes)
        {
            if (b.tab != tab)
                continue;
            for (uint32 id : b.ids)
            {
                AchievementEntry const* a = sAchievementStore.LookupEntry(id);
                if (!a || !ForTeam(a, team) || viewer->HasAchieved(id) || !DoneOnTeam(snap, Account::KIND_ACHIEVEMENT, id, team))
                    continue;
                if (Era::Locked(viewer, StageOf(b, id)))
                {
                    ++out.heldBack;
                    continue;
                }
                if (Sync::Grant(viewer, a))
                    ++out.granted;
            }
        }
        out.raised = tab == TAB_BG ? SyncReputations(viewer, snap) : 0;
        if (out.granted || out.raised)
            LOG_INFO("module", "mod-forever-journal: PvP {} ({}): {} got {} achievement(s) and {} reputation(s) from its account", how, TAB_KEYS[tab], viewer->GetName(), out.granted, out.raised);
        return out;
    }

    void HandleSync(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        Build();
        Tab tab = TabFromArg(PvpWire::Tab(args));
        if (tab == TAB_COUNT || tab == TAB_RANK)
        {
            SendError(player, req, "tab");
            return;
        }
        Account::Load(player, { { Account::KIND_ACHIEVEMENT, AllBoxIds(tab) } }, [req, tab](Player* viewer, Snapshot const& snap)
        {
            if (!viewer)
                return;
            // The core gives no achievement in GM mode, and says so once per achievement; tell the player once instead.
            if (viewer->IsGameMaster())
            {
                ChatHandler(viewer->GetSession()).SendSysMessage("Sync gives no achievements in GM mode. Type .gm off, then Sync again.");
                Send(viewer, "PVPYR:" + req + ":0:0:0");
                Send(viewer, "PVPYE:" + req);
                return;
            }
            Pulled const p = PullTab(viewer, snap, tab, "Sync");
            Send(viewer, "PVPYR:" + req + ":" + std::to_string(p.granted) + ":" + std::to_string(p.raised) + ":" + std::to_string(p.heldBack));
            Send(viewer, "PVPYE:" + req);
        });
    }

    bool AutoSyncOn(Player* player, uint8 tab)
    {
        return player->GetPlayerSetting(AUTO_SYNC_SETTING, AutoSyncIndex(tab)).value == 0;
    }

    void HandleAutoSync(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        PvpWire::AutoSet const wanted = PvpWire::ReadAutoSet(args);
        if (!wanted.tab.empty())
        {
            Tab tab = wanted.tab == TAB_KEYS[TAB_RANK] ? TAB_RANK : TabFromArg(wanted.tab);
            if (tab == TAB_COUNT || !wanted.value)
            {
                SendError(player, req, "tab");
                return;
            }
            player->UpdatePlayerSetting(AUTO_SYNC_SETTING, AutoSyncIndex(tab), wanted.value == '1' ? 0 : 1);
        }
        std::string reply = "PVPUR:" + req;
        for (uint8 t = 0; t < TAB_COUNT; ++t)
            reply += AutoSyncOn(player, t) ? ":1" : ":0";
        Send(player, reply);
        Send(player, "PVPUE:" + req);
    }

    void AutoSyncAtLogin(Player* player)
    {
        if (!player || player->IsGameMaster())
            return;
        Build();
        std::vector<Tab> tabs;
        std::vector<uint32> ids;
        for (uint8 t = TAB_BG; t < TAB_COUNT; ++t)
            if (AutoSyncOn(player, t))
            {
                tabs.push_back(Tab(t));
                std::vector<uint32> more = AllBoxIds(t);
                ids.insert(ids.end(), more.begin(), more.end());
            }
        if (tabs.empty() || ids.empty())
            return;
        Account::Load(player, { { Account::KIND_ACHIEVEMENT, ids } }, [tabs](Player* viewer, Snapshot const& snap)
        {
            // GM mode may have been turned on since login; the core would refuse every achievement.
            if (!viewer || viewer->IsGameMaster())
                return;
            for (Tab tab : tabs)
                PullTab(viewer, snap, tab, "Auto-sync");
        });
    }

    void HandleMarks(Player* player, std::string const& req, std::vector<std::string_view> const& args, std::vector<uint32> const& items)
    {
        TeamId team = RequestedTeam(player, args);
        Account::Load(player, {}, [req, team, items](Player* viewer, Snapshot const& snap)
        {
            if (!viewer)
                return;
            std::unordered_map<uint32, uint32> total;
            std::string offline;
            for (Account::Character const& c : snap.characters)
            {
                if (CharacterTeam(&c) != team)
                    continue;
                Player* p = ObjectAccessor::FindPlayerByLowGUID(c.guid);
                if (p && p->IsInWorld())
                {
                    for (uint32 item : items)
                        total[item] += p->GetItemCount(item, true);
                }
                else
                    offline += (offline.empty() ? "" : ",") + std::to_string(c.guid);
            }
            if (!offline.empty() && !items.empty())
            {
                std::string ids;
                for (uint32 item : items)
                    ids += (ids.empty() ? "" : ",") + std::to_string(item);
                // Bags and bank (with the bank's bags), as GetItemCount(item, true) counts an online character; mail is left out for both.
                if (QueryResult result = CharacterDatabase.Query("SELECT ii.`itemEntry`, SUM(ii.`count`) FROM `character_inventory` ci JOIN `item_instance` ii ON ii.`guid` = ci.`item` WHERE ci.`guid` IN ({}) AND ii.`itemEntry` IN ({}) GROUP BY ii.`itemEntry`", offline, ids))
                    do
                    {
                        Field* f = result->Fetch();
                        total[f[0].Get<uint32>()] += uint32(f[1].Get<uint64>());
                    } while (result->NextRow());
            }
            bool own = viewer->GetTeamId(true) == team;
            std::vector<std::string> rows;
            for (uint32 item : items)
                rows.push_back("M," + std::to_string(item) + "," + std::to_string(own ? viewer->GetItemCount(item, true) : 0) + "," + std::to_string(total[item]));
            Send(viewer, "PVPMR:" + req + ":" + std::to_string(rows.size()) + ":" + TeamLetter(team));
            SendRows(viewer, "PVPMD:" + req, rows);
            Send(viewer, "PVPME:" + req);
        });
    }

    char BountyTier(Player* player)
    {
#ifdef TOFU_PVPP_HAS_GANKERS
        if (!player)
            return 0;
        TofuAutonomousAlt::GankTier tier = TofuAutonomousAlt::GetGankTier(player);
        if (tier == TofuAutonomousAlt::GankTier::MAP)
            return 'M';
        if (tier == TofuAutonomousAlt::GankTier::ASSASSIN)
            return 'A';
#ifdef TOFU_PVPP_HAS_ELITES
        uint32 guildId = player->GetGuildId();
        if (guildId && TofuPopulation::IsRoleGuild(guildId) && sRandomPlayerbotMgr.IsRandomBot(player))
            if (Guild* guild = sGuildMgr->GetGuildById(guildId))
                if (guild->GetName() == EliteGuildName())
                    return 'E';
#endif
#else
        (void)player;
#endif
        return 0;
    }

    char BountyTierOfGuild(uint32 guildId)
    {
        for (auto const& [tier, id] : BountyGuilds())
            if (id == guildId)
                return tier;
        return 0;
    }

    bool IsBountyTarget(Player* player)
    {
        return BountyTier(player) != 0;
    }

    void HandleBounty(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        TeamId team = RequestedTeam(player, args);
        Account::Load(player, {}, [req, team](Player* viewer, Snapshot const& snap)
        {
            if (!viewer)
                return;
            bool on = false;
            std::vector<std::pair<char, std::string>> guilds;
            std::vector<Ganker> gankers = LoadGankers(on, guilds);
            std::vector<Ganker const*> enemies;
            for (Ganker const& g : gankers)
                if (Player::TeamIdForRace(g.race) != team)
                    enemies.push_back(&g);

            // The team's records against each ganker, summed over its characters; the first kill is the earliest, with who made it.
            struct Record { uint32 kills = 0; uint32 deaths = 0; uint32 first = 0; uint32 firstBy = 0; };
            std::unordered_map<uint32, Record> records;
            std::string guids = Guids(snap, team);
            if (!guids.empty())
                if (QueryResult result = CharacterDatabase.Query("SELECT `guid`, `ganker`, `kills`, `deaths`, `first_kill` FROM `mod_forever_journal_tofu_pvp_kills` WHERE `guid` IN ({})", guids))
                    do
                    {
                        Field* f = result->Fetch();
                        Record& r = records[f[1].Get<uint32>()];
                        r.kills += f[2].Get<uint32>();
                        r.deaths += f[3].Get<uint32>();
                        uint32 first = f[4].Get<uint32>();
                        if (first && (!r.first || first < r.first))
                        {
                            r.first = first;
                            r.firstBy = f[0].Get<uint32>();
                        }
                    } while (result->NextRow());

            std::unordered_map<uint32, uint32> levels = ItemLevels(enemies);
            std::vector<std::string> rows;
            for (auto const& [tier, name] : guilds)
                rows.push_back(std::string("N,") + tier + "," + Escape(name, 30));
            for (Ganker const* g : enemies)
            {
                Player* bot = ObjectAccessor::FindPlayerByLowGUID(g->guid);
                bool online = bot && bot->IsInWorld();
                bool hunting = false;
#ifdef TOFU_PVPP_HAS_GANKERS
                hunting = online && TofuAutonomousAlt::IsHunting(bot);
#endif
                Record const& r = records[g->guid];
                rows.push_back(std::string("H,") + g->tier + "," + std::to_string(g->guid) + "," + std::to_string(online ? bot->GetLevel() : g->level) + "," + std::to_string(g->cls) + "," + std::to_string(g->race) + "," + std::to_string(g->gender)
                    + "," + (online ? "1" : "0") + "," + (hunting ? "1" : "0") + "," + std::to_string(r.kills) + "," + std::to_string(r.deaths) + "," + std::to_string(r.first)
                    + "," + std::to_string(levels[g->guid]) + "," + Escape(online ? Index::AreaName(bot->GetZoneId()) : std::string("-"), 30)
                    + "," + Escape(r.firstBy ? NameOf(snap, r.firstBy) : std::string("-"), 16) + "," + Escape(g->name, 16) + "," + Escape(g->rank, 20) + ",-");
            }
            Send(viewer, "PVPBR:" + req + ":" + std::to_string(rows.size()) + ":" + (on ? "1" : "0") + ":" + TeamLetter(team));
            SendRows(viewer, "PVPBD:" + req, rows);
            Send(viewer, "PVPBE:" + req);
        });
    }
}

namespace
{
    // World PvP objectives: captures (core patch 0010), the Gurubashi Arena chest, Silithyst turn-ins (the area trigger script below), deleted characters, and orphan rows.
    class JournalTofuPvpObjectivesPlayer : public PlayerScript
    {
    public:
        JournalTofuPvpObjectivesPlayer() : PlayerScript("JournalTofuPvpObjectivesPlayer",
            {
#ifdef TOFU_CORE_PATCH_0010_OUTDOOR_PVP_CAPTURE
                PLAYERHOOK_ON_OUTDOOR_PVP_CAPTURE,
#endif
                PLAYERHOOK_ON_LOOT_ITEM,
                PLAYERHOOK_ON_DELETE_FROM_DB,
            }) { }

#ifdef TOFU_CORE_PATCH_0010_OUTDOOR_PVP_CAPTURE
        void OnPlayerOutdoorPvPCapture(Player* player, uint32 capturePointEntry) override
        {
            if (Journal::GetConfig().enabled)
                RecordObjective(player, capturePointEntry);
        }
#endif

        // The first item taken from a chest counts it for whoever took it; the rest of that chest's items don't. Every booty run brings a new chest with a GUID of its own.
        void OnPlayerLootItem(Player* player, Item* /*item*/, uint32 /*count*/, ObjectGuid lootguid) override
        {
            if (!lootguid.IsGameObject() || lootguid.GetEntry() != GURUBASHI_CHEST || !Journal::GetConfig().enabled)
                return;
            if (_lastChest.exchange(lootguid.GetRawValue()) != lootguid.GetRawValue())
                RecordObjective(player, GURUBASHI_CHEST);
        }

        void OnPlayerDeleteFromDB(CharacterDatabaseTransaction trans, uint32 guid) override
        {
            trans->Append("DELETE FROM `mod_forever_journal_tofu_pvp_objectives` WHERE `guid` = {}", guid);
        }

    private:
        std::atomic<uint64> _lastChest{0};   // the last chest counted; map threads
    };

    // Area triggers 4162 (Alliance) and 4168 (Horde), bound in areatrigger_scripts by the module's world SQL. The core asks this script first and, as it returns false, then
    // runs the Silithus world PvP handler, which takes the Silithyst on the same conditions read here: the trigger's own team and the Silithyst aura.
    class JournalTofuPvpSilithyst : public AreaTriggerScript
    {
    public:
        JournalTofuPvpSilithyst() : AreaTriggerScript("journal_tofu_pvp_silithyst") { }

        bool OnTrigger(Player* player, AreaTrigger const* trigger) override
        {
            if (!Journal::GetConfig().enabled || !player || !trigger || !player->HasAura(SILITHYST_FLAG))
                return false;
            TeamId team = trigger->entry == 4162 ? TEAM_ALLIANCE : trigger->entry == 4168 ? TEAM_HORDE : TEAM_NEUTRAL;
            if (team != TEAM_NEUTRAL && player->GetTeamId() == team)
                RecordObjective(player, trigger->entry);
            return false;
        }
    };

    class JournalTofuPvpObjectivesWorld : public WorldScript
    {
    public:
        JournalTofuPvpObjectivesWorld() : WorldScript("JournalTofuPvpObjectivesWorld", { WORLDHOOK_ON_STARTUP }) { }

        // Rows of characters deleted with plain SQL, before their GUIDs are reused.
        void OnStartup() override
        {
            if (Journal::GetConfig().enabled)
                CharacterDatabase.Execute("DELETE o FROM `mod_forever_journal_tofu_pvp_objectives` o LEFT JOIN `characters` c ON c.`guid` = o.`guid` WHERE c.`guid` IS NULL");
#ifndef TOFU_CORE_PATCH_0010_OUTDOOR_PVP_CAPTURE
            LOG_INFO("module", "mod-forever-journal: PvP tab: built without core patch 0010, so world PvP captures are not tracked (Silithyst turn-ins and the Gurubashi Arena chest are)");
#endif
        }
    };
}

namespace Journal::PvpProgress
{
    void AddScripts()
    {
        new JournalTofuPvpObjectivesPlayer();
        new JournalTofuPvpSilithyst();
        new JournalTofuPvpObjectivesWorld();
    }
}
