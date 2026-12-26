/*
 * mod-forever-journal: the Quests tab. Every quest a character can be given on this realm, under
 * the headings the quest log uses (the quest's zone or sort): zones by continent, dungeons, raids,
 * battlegrounds, classes, professions, world events and the rest, with who gives it and where.
 *
 * A quest is listed when something hands it out: a creature or an object (some only while a
 * world event runs), an item, a spell, a SmartAI script, the Dungeon Finder or the quest before it
 * in a chain. Disabled quests and the hidden tracking quests are left out.
 *
 * Tofu: also listed are the quests of a daily rotation that are not on offer today (the core takes
 * them out of its giver maps; the pool manager still knows them), and quests whose giver has no
 * spawn. Build writes journal_quest_audit.tsv in the logs folder: every quest of the realm, and
 * where it is listed or why it isn't.
 *
 *   G:<req>:<view>:<order>           -> GR:<req>:<headings>:<the player's heading>, then GD rows:
 *                           G,<group>,<heading>,<quests>,<countable>,<done>,<era state>,<low level>,<high level>,<name>,<territory A/H/->
 *   Z:<req>:<heading>:<view>:<order> -> ZR:<req>:<heading>:<quests sent>:<quests>, ZD rows (Q/R, as Index::HandleQuests), ZE
 *   X:<req>:<text>:<view>:<order>    -> XR:<req>:<quests>, XD rows: C,<quest>,<heading> before its Q/R rows, XE
 *   I:<req>:<quest>:<view>:<order>   -> IR:<req>:<0/1>, ID rows as X's for that one quest, IE
 *
 * Tofu: view is a letter of Journal::Account::View, whose quests are listed and whose progress
 * counts: C (the default) what this character can do, A and H what that faction can, E every quest;
 * done when a character of the view turned it in. In C a quest's versions and alternatives count
 * once, in the others every quest counts on its own. order: S (the default) sorts by source, the
 * quest log's own headings; Z by zone, where a dungeon's or a class's quest is under the zone of its
 * entrance or its giver, and only quests with no place keep a heading of their own (group X).
 *
 * Tofu: every quest has a V row:
 *   V,<quest>,<team A/H/->,<race mask>,<class mask>,<end stage>,<highest level>,<type>,<bits>,<done by>,<characters that did it>,<area>,<unobtainable>
 * race mask: 0 for a whole faction or everyone; class mask: 0 for every class; end stage: the
 * progression stage it goes away at, 0 for never; highest level: 0 for no limit; type: QuestTypes,
 * or 1001 and 1002 for a random dungeon's first and later runs, 1003 for a holiday boss; bits: 1 this
 * character can't do it, 2 this character missed it but another can do it, 4 a world event's,
 * 8 not on offer today. Tofu, in the whole account's view: 16 a quest both factions can do, which counts
 * once for each; 32 an Alliance character did it, 64 a Horde one did. area: the subzone its giver stands in, 0 for none, named by one
 * H,<area>,<name> row per answer; unobtainable: 0, or why nobody can do it (enum Unobtainable).
 *
 * Tofu: what nobody can do has a heading of its own, UNOBTAINABLE, under group X in both orders, and counts for nothing: listed quests found broken by the rules in FindUnobtainable, and quests the realm disables or gives to nobody, when their title was meant to be read and no other listed quest has it.
 *
 * Tofu: where a quest comes from, for the page's right side (registered command QST, cost 1):
 *   QSTI:<req>:<quest>         -> QSTIR:<req>:<quest>:<rows>, QSTID rows, QSTIE
 *       G,<index>,<kind C/G>,<entry>,<map>,<zone>,<area>,<x x10>,<y x10>,<here 0/1>,<name>,<subzone>,<place>   someone who gives it; x and y -1 off the zone's map; here: on the player's map
 *       I,<item>                 an item starts it (its sources: the W command, kind I)
 *       P,<source index>,<map>,<zone>,<x x10>,<y x10>,<here 0/1>   where a source of that item stands
 *       D,<text>                 anything else that starts it
 *       Y,<permanent 0/1>,<text> why the player can't take it now
 *       U,<code>,<text>          why nobody can do it
 *   QSTM:<req>:<quest>:<index> -> QSTMR:<req>:<ok, far, or none>:<where>, QSTME   a map flag on giver <index>; far: it stands on another map, which a flag can't show
 *
 * A quest that's part of a chain has an S row after its Q/R rows: where the chain starts (see
 * Index::HandleQuests).
 *
 * Tofu: breadcrumbs. A quest with breadcrumbs leading into it or into an earlier quest of its chain
 * has up to two B rows after its S row, a breadcrumb has a T row (the quest it leads to):
 *   B,<quest>,<breadcrumb>,<state>,<giver kind>,<title>,<giver>,<where>,<the quest it leads into>
 *   T,<breadcrumb>,<the quest it leads to>,<its title>
 * Tofu: chains. The S row ends with the chain's group (its first quest at startup, the same for
 * every player), and each answer has one N,<group>,<chain name> row per chain in it.
 * A breadcrumb the player went past (not taken, the quest it leads to taken or turned in) is in
 * state QSTATE_MISSED.
 *
 * Versions of one quest (the same name at the same step of a chain under the same heading, of which
 * no character can do two: one per faction, class, or choice) are listed and counted once, as the
 * version the player is furthest along with.
 *
 * groups: E Eastern Kingdoms, K Kalimdor, O Outland, N Northrend, D dungeons, R raids,
 * B battlegrounds, C classes, P professions, W world events, X the rest. Headings are a zone's
 * area id, SORT_BASE + a quest sort, INSTANCE_BASE + a map, or 0 for quests with no place at all.
 * countable (Tofu) counts repeatable, daily, weekly, monthly, and seasonal quests too, done once
 * turned in at least once (the core keeps them in character_queststatus_rewarded for good), and
 * quests the player missed for good, as not done: a breadcrumb gone past, a quest of a progression
 * stage they are past, and one whose highest level they are over (the Dungeon Finder's, say).
 */

#include "Journal.h"
#include "JournalTofu.h"
#include "JournalSources.h"
#include "JournalTofuWorld.h"
#include "JournalAccount.h"
#include "JournalTofuSpawnEras.h"
#include "ConditionMgr.h"
#include "Config.h"
#include "CreatureData.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "DisableMgr.h"
#include "GameObject.h"
#include "ItemTemplate.h"
#include "Log.h"
#include "MapMgr.h"
#include "ObjectMgr.h"
#include "PoolMgr.h"
#include "Player.h"
#include "QueryResult.h"
#include "QuestDef.h"
#include "ReputationMgr.h"
#include "ScriptMgr.h"
#include "SharedDefines.h"
#include "SpellInfo.h"
#include "SpellMgr.h"
#include "StringFormat.h"
#include "Timer.h"
#include "World.h"
#include <algorithm>
#include <cmath>
#include <fstream>
#include <functional>
#include <map>
#include <tuple>
#include <unordered_map>
#include <unordered_set>

namespace Journal::Quests
{
    namespace
    {
        constexpr uint32 OTHER = 0;
        constexpr uint32 SORT_BASE = 100000;
        constexpr uint32 INSTANCE_BASE = 200000;
        constexpr uint32 DUNGEON_FINDER = 300000; // Tofu
        constexpr uint32 UNOBTAINABLE = 400000;   // Tofu: what nobody can do
        constexpr uint32 NAXXRAMAS = 533;
        constexpr uint32 IP_QUEST_BASE = 66000;
        constexpr uint32 IP_STATE_MAX = 18;
        constexpr uint32 A_FEW_GOOD_GNOMES = 25229; // Tofu: Operation: Gnomeregan's first quest, which nothing in the core's data gives: listed so that the chain is whole
        constexpr std::size_t MAX_HEADING_QUESTS = 800; // Icecrown by zone, with the Argent Tournament and Icecrown Citadel, has about 550
        constexpr std::size_t MAX_SEARCH_RESULTS = 50;
        constexpr std::size_t MAX_BREADCRUMB_ROWS = 2; // Tofu: B rows per quest

        // The quest log's sorts (QuestSort.dbc, 3.3.5 names: 41 and 241 were reused for Day of
        // the Dead and the Argent Tournament).
        struct SortInfo
        {
            uint32 sort;
            char group;
            char const* name;
        };

        constexpr SortInfo SORTS[] =
        {
            { QUEST_SORT_EPIC, 'X', "Epic" },
            { QUEST_SORT_SEASONAL, 'W', "Seasonal" },
            { QUEST_SORT_HERBALISM, 'P', "Herbalism" },
            { QUEST_SORT_BATTLEGROUNDS, 'B', "Battlegrounds" },
            { QUEST_SORT_ULDAMN_OLD, 'W', "Day of the Dead" },
            { QUEST_SORT_WARLOCK, 'C', "Warlock" },
            { QUEST_SORT_WARRIOR, 'C', "Warrior" },
            { QUEST_SORT_SHAMAN, 'C', "Shaman" },
            { QUEST_SORT_FISHING, 'P', "Fishing" },
            { QUEST_SORT_BLACKSMITHING, 'P', "Blacksmithing" },
            { QUEST_SORT_PALADIN, 'C', "Paladin" },
            { QUEST_SORT_MAGE, 'C', "Mage" },
            { QUEST_SORT_ROGUE, 'C', "Rogue" },
            { QUEST_SORT_ALCHEMY, 'P', "Alchemy" },
            { QUEST_SORT_LEATHERWORKING, 'P', "Leatherworking" },
            { QUEST_SORT_ENGINEERING, 'P', "Engineering" },
            { QUEST_SORT_TREASURE_MAP, 'X', "Treasure Map" },
            { QUEST_SORT_SUNKEN_TEMPLE_OLD, 'X', "Argent Tournament" },
            { QUEST_SORT_HUNTER, 'C', "Hunter" },
            { QUEST_SORT_PRIEST, 'C', "Priest" },
            { QUEST_SORT_DRUID, 'C', "Druid" },
            { QUEST_SORT_TAILORING, 'P', "Tailoring" },
            { QUEST_SORT_SPECIAL, 'W', "Special" },
            { QUEST_SORT_COOKING, 'P', "Cooking" },
            { QUEST_SORT_FIRST_AID, 'P', "First Aid" },
            { QUEST_SORT_LEGENDARY, 'X', "Legendary" },
            { QUEST_SORT_DARKMOON_FAIRE, 'W', "Darkmoon Faire" },
            { QUEST_SORT_AHN_QIRAJ_WAR, 'X', "Ahn'Qiraj War" },
            { QUEST_SORT_LUNAR_FESTIVAL, 'W', "Lunar Festival" },
            { QUEST_SORT_REPUTATION, 'X', "Reputation" },
            { QUEST_SORT_INVASION, 'W', "Scourge Invasion" },
            { QUEST_SORT_MIDSUMMER, 'W', "Midsummer" },
            { QUEST_SORT_BREWFEST, 'W', "Brewfest" },
            { QUEST_SORT_INSCRIPTION, 'P', "Inscription" },
            { QUEST_SORT_DEATH_KNIGHT, 'C', "Death Knight" },
            { QUEST_SORT_JEWELCRAFTING, 'P', "Jewelcrafting" },
            { QUEST_SORT_NOBLEGARDEN, 'W', "Noblegarden" },
            { QUEST_SORT_PILGRIMS_BOUNTY, 'W', "Pilgrim's Bounty" },
            { QUEST_SORT_LOVE_IS_IN_THE_AIR, 'W', "Love is in the Air" },
        };

        // Tofu: the levels a zone is for (warcraft.wiki.gg, Zones by level (original), with Searing
        // Gorge and Zul'Drak as the teleporter A.R.T.H.A.S has them). The levels of its quests would
        // do worse: a few late quests stretch Westfall to 44.
        struct LevelRange
        {
            uint32 id;
            uint8 low;
            uint8 high;
        };

        constexpr LevelRange ZONE_LEVELS[] =
        {
            { 14, 1, 10 }, { 215, 1, 10 }, { 85, 1, 10 }, { 3430, 1, 10 }, { 12, 1, 10 }, { 1, 1, 10 }, { 141, 1, 10 }, { 3524, 1, 10 },
            { 130, 10, 20 }, { 3433, 10, 20 }, { 40, 10, 20 }, { 38, 10, 20 }, { 148, 10, 20 }, { 3525, 10, 20 }, { 17, 10, 25 },
            { 44, 15, 25 }, { 406, 15, 27 }, { 331, 18, 30 }, { 10, 18, 30 }, { 267, 20, 30 }, { 11, 20, 30 }, { 400, 25, 35 },
            { 36, 30, 40 }, { 45, 30, 40 }, { 405, 30, 40 }, { 33, 30, 45 }, { 15, 35, 45 }, { 3, 35, 45 }, { 8, 35, 45 },
            { 357, 40, 50 }, { 47, 40, 50 }, { 440, 40, 50 }, { 51, 43, 50 }, { 16, 45, 55 }, { 4, 45, 55 }, { 490, 48, 55 }, { 361, 48, 55 },
            { 46, 50, 58 }, { 28, 51, 58 }, { 139, 53, 60 }, { 618, 53, 60 }, { 41, 55, 60 }, { 493, 55, 60 }, { 1377, 55, 60 }, { 4298, 55, 58 },
            { 3483, 58, 63 }, { 3521, 60, 64 }, { 3519, 62, 65 }, { 3518, 64, 67 }, { 3522, 65, 68 }, { 3523, 67, 70 }, { 3520, 67, 70 }, { 4080, 70, 73 },
            { 3537, 68, 72 }, { 495, 68, 72 }, { 65, 71, 75 }, { 394, 73, 75 }, { 66, 74, 77 }, { 3711, 76, 78 }, { 2817, 77, 80 }, { 4742, 77, 80 },
            { 210, 77, 80 }, { 67, 77, 80 }, { 4197, 77, 80 },
        };

        // Tofu: the same for dungeon maps, as A.R.T.H.A.S's menu has them (a dungeon of several wings: all of them).
        constexpr LevelRange DUNGEON_LEVELS[] =
        {
            { 389, 12, 18 }, { 36, 16, 22 }, { 43, 16, 22 }, { 33, 17, 23 }, { 48, 20, 26 }, { 34, 21, 27 }, { 47, 23, 29 }, { 90, 24, 30 },
            { 189, 29, 42 }, { 129, 33, 39 }, { 70, 36, 42 }, { 349, 42, 50 }, { 209, 42, 48 }, { 109, 46, 52 }, { 230, 46, 58 }, { 429, 54, 60 },
            { 229, 56, 60 }, { 289, 57, 60 }, { 329, 58, 60 }, { 543, 60, 62 }, { 542, 61, 63 }, { 547, 62, 64 }, { 546, 63, 65 }, { 557, 64, 66 },
            { 558, 65, 67 }, { 560, 66, 68 }, { 556, 67, 69 }, { 545, 68, 70 }, { 555, 69, 70 }, { 540, 69, 70 }, { 554, 70, 70 }, { 553, 70, 70 },
            { 552, 70, 70 }, { 269, 70, 70 }, { 574, 70, 72 }, { 576, 71, 73 }, { 601, 72, 74 }, { 619, 73, 75 }, { 600, 74, 76 }, { 608, 75, 77 },
            { 604, 76, 78 }, { 599, 77, 79 }, { 602, 79, 80 }, { 578, 79, 80 }, { 575, 79, 80 }, { 595, 79, 80 },
        };

        // Tofu: why nobody can do a quest; the numbers are the wire's.
        enum Unobtainable : uint8
        {
            CAN_BE_DONE = 0,
            DISABLED = 1,      // the realm's data turns it off
            NO_GIVER = 2,      // nothing hands it out
            NO_ENDER = 3,      // nobody takes it back
            TOO_HIGH = 4,      // asks for more than the highest level
            BROKEN_CHAIN = 5,  // needs a quest nobody can do
            EVENT_OVER = 6,    // its event is over for good
            GIVER_AWAY = 7,    // its giver is never there
            NO_ITEM = 8,       // the item that starts it is given by nothing
        };

        // Tofu: givers that no spawn and no script brings (checked by hand, 2026-12-25): a rule can't tell them from the ones a script does bring. One that gets a spawn leaves the list by itself.
        constexpr uint32 GIVER_NEVER_THERE[] = { 4118, 6846, 6847, 6848, 6901, 7001, 7002, 8900, 8901, 8902, 9165, 11022, 11242, 11403, 12062, 12318, 13481, 13482 };
        // Tofu: started by an item nothing gives: 14352 has replaced An Unholy Alliance's.
        constexpr uint32 ITEM_NEVER_FOUND[] = { 6522 };

        // Tofu: quests only one faction can do, because of the item or the earlier quest they need, where no rule sees it (OneFaction finds the ones after a quest of one faction).
        constexpr uint32 ONLY_ALLIANCE[] = { 927, 968, 8496, 8497, 8540, 8541, 8779, 8782, 8783, 9278, 14082, 14085, 24428 };
        constexpr uint32 ONLY_HORDE[] = { 770, 8805, 8806, 8807, 8808, 8809, 8810, 14086, 14087, 14088, 24429 };

        template <std::size_t N>
        bool In(uint32 const (&list)[N], uint32 id)
        {
            return std::find(std::begin(list), std::end(list), id) != std::end(list);
        }

        struct Spot
        {
            uint32 map = 0;
            float x = 0.0f;
            float y = 0.0f;
            float z = 0.0f;
            uint32 zone = 0;      // 0 in instances
            uint32 area = 0;      // Tofu: the subzone, or the zone where there is none
            bool placed = false;
            // The mod-individual-progression states its spawns are there for, from their
            // npc_ipp_* / gobject_ipp_* scripts: from eraMin, until eraEnd (255: for good).
            uint8 eraMin = 0;
            uint8 eraEnd = 255;
            uint32 phases = 0;    // every phase its spawns are in
        };

        // mod-individual-progression's awareness scripts: the states a creature or object
        // with one shows itself to (IndividualProgressionAwareness.cpp).
        struct EraScript
        {
            char const* name;
            uint8 min;
            uint8 end;
        };

        constexpr EraScript ERA_SCRIPTS[] =
        {
            { "npc_ipp_preaq", 3, 255 }, { "gobject_ipp_preaq", 3, 255 },
            { "npc_ipp_we", 3, 4 },
            { "npc_ipp_aqwewar", 3, 5 },
            { "npc_ipp_aqwar", 4, 5 }, { "gobject_ipp_aqwar", 4, 5 },
            { "npc_ipp_aq", 5, 255 },
            { "npc_ipp_si", 6, 7 }, { "gobject_ipp_si", 6, 7 },
            { "npc_ipp_naxx40", 6, 255 }, { "gobject_ipp_naxx40", 6, 255 },
            { "npc_ipp_pre_naxx40", 0, 6 },
            { "npc_ipp_pre_tbc", 0, 8 }, { "gobject_ipp_pre_tbc", 0, 8 },
            { "npc_ipp_tbc", 8, 255 }, { "gobject_ipp_tbc", 8, 255 },
            { "npc_ipp_tbc_pre_t3", 0, 10 },
            { "npc_ipp_tbc_pvp", 8, 13 },
            { "npc_ipp_tbc_S1", 8, 13 }, { "npc_ipp_tbc_S2", 8, 13 }, { "npc_ipp_tbc_S3", 8, 13 }, { "npc_ipp_tbc_S4", 8, 13 },
            { "npc_ipp_wotlk_S5", 13, 255 }, { "npc_ipp_wotlk_S6", 13, 255 }, { "npc_ipp_wotlk_S7", 13, 255 },
            { "npc_ipp_wotlk_S8", 13, 255 },
            { "npc_ipp_tbc_t3", 10, 255 },
            { "gobject_ipp_tbc_t4", 12, 255 },
            { "npc_ipp_pre_wotlk", 0, 13 },
            { "npc_ipp_wotlk", 13, 255 }, { "gobject_ipp_wotlk", 13, 255 },
            { "npc_ipp_wotlk_ulduar", 14, 255 },
            { "npc_ipp_wotlk_totc", 15, 255 },
            { "npc_ipp_wotlk_icc", 16, 255 },
        };

        // mod-individual-progression's phases (an aura it puts on players by area and stage,
        // checkIPPhasing): the states a giver seen only in one of them is there for, by its zone.
        constexpr uint32 IPP_PHASE = 65536;
        constexpr uint32 IPP_PHASE_II = 131072;
        constexpr uint32 IPP_PHASE_III = 262144;
        constexpr uint32 IPP_PHASE_IV = 524288;

        struct EraPhase
        {
            uint32 phase;
            uint32 zone;
            uint8 min;
            uint8 end;
        };

        constexpr EraPhase ERA_PHASES[] =
        {
            // The AQ war in Silithus and its camps in Darkshore.
            { IPP_PHASE, 1377, 4, 5 }, { IPP_PHASE, 148, 4, 5 }, { IPP_PHASE_II, 1377, 5, 255 },
            // The Emerald Dragons' portals.
            { IPP_PHASE, 331, 2, 255 }, { IPP_PHASE, 47, 2, 255 }, { IPP_PHASE, 357, 2, 255 }, { IPP_PHASE, 10, 2, 255 },
            // The Scourge Invasion.
            { IPP_PHASE, 14, 6, 7 }, { IPP_PHASE, 85, 6, 7 }, { IPP_PHASE, 215, 6, 7 }, { IPP_PHASE, 12, 6, 7 },
            { IPP_PHASE, 1, 6, 7 }, { IPP_PHASE, 141, 6, 7 }, { IPP_PHASE, 139, 6, 7 }, { IPP_PHASE, 4, 6, 7 },
            { IPP_PHASE, 440, 6, 7 }, { IPP_PHASE, 618, 6, 7 }, { IPP_PHASE, 16, 6, 7 }, { IPP_PHASE, 46, 6, 7 },
            { IPP_PHASE, 25, 6, 7 }, { IPP_PHASE, 51, 6, 7 }, { IPP_PHASE, 1519, 6, 7 }, { IPP_PHASE, 1637, 6, 7 },
            // The Argent Tournament.
            { IPP_PHASE, 210, 15, 255 },
            // Silvermoon before the Sunwell, and the Isle of Quel'Danas's offensive.
            { IPP_PHASE_II, 3487, 0, 12 }, { IPP_PHASE_II, 4080, 12, 255 }, { IPP_PHASE_III, 4080, 12, 255 },
            { IPP_PHASE_IV, 4080, 12, 255 },
        };

        // Narrows a spot's era window when every spawn of it is in one of
        // mod-individual-progression's phases.
        void ApplyEraPhase(Spot& spot)
        {
            Config const& config = GetConfig();
            if (!config.progressionEnabled || !config.eraLocks || (spot.phases & PHASEMASK_NORMAL) || !spot.zone)
                return;
            for (EraPhase const& e : ERA_PHASES)
                if ((spot.phases & e.phase) && e.zone == spot.zone)
                {
                    spot.eraMin = std::max(spot.eraMin, e.min);
                    spot.eraEnd = std::min(spot.eraEnd, e.end);
                    return;
                }
        }

        // The states a script id shows its creature or object to; [0, 255) for everything else.
        std::pair<uint8, uint8> EraWindow(uint32 scriptId)
        {
            Config const& config = GetConfig();
            if (!scriptId || !config.progressionEnabled || !config.eraLocks)
                return { 0, 255 };
            std::string const& name = sObjectMgr->GetScriptName(scriptId);
            if (name == "npc_ipp_zg")
                return { config.zulGurubState, 255 };
            if (name == "npc_ipp_za")
                return { config.zulAmanState, 255 };
            if (name == "npc_ipp_ds2")
                return { uint8(sConfigMgr->GetOption<bool>("IndividualProgression.AllowEarlyDungeonSet2", false, false) ? 0 : 3), 255 };
            for (EraScript const& e : ERA_SCRIPTS)
                if (name == e.name)
                    return { e.min, e.end };
            return { 0, 255 };
        }

        // Someone or something that hands a quest out, and the creature's faction (0: anyone may ask).
        struct GiverOption
        {
            char kind = '-';
            uint32 entry = 0;
            std::string name;
            Spot spot;
            uint32 faction = 0;
        };

        struct Entry
        {
            uint32 heading = OTHER;
            uint32 zoneHeading = OTHER; // Tofu: the one it is under by zone
            char giverKind = '-';  // C creature, G gameobject, I item, - something else
            uint32 giverEntry = 0;
            std::string giver;
            Spot spot;
            uint32 giverFaction = 0;
            std::vector<GiverOption> others; // the other creatures that give it (one per faction, say)
            uint8 era = 0;
            uint8 eraEnd = 255;    // the state its giver goes away at
            uint8 step = 0;        // quests before it in its chain
            uint32 first = 0;      // the quest its chain starts with
            uint8 steps = 0;       // quests in its chain's longest line
            uint32 twin = 0;       // its versions' group (the first one's id), 0 when it has none
            int8 team = -1;        // Tofu: the TeamId that alone can do it, -1 for both
            uint32 races = 0;      // Tofu: the playable races that can, 0 when it is a whole faction or everyone
            uint32 classes = 0;    // Tofu: the classes that can, 0 for all
            uint8 minLevel = 0;    // Tofu: the Dungeon Finder's bracket starts here, 0 for the quest's own level
            uint8 maxLevel = 0;    // Tofu: the highest level it can be done at, 0 for no limit
            bool spawned = true;   // Tofu: false when its giver has no spawn
            uint8 unobtainable = CAN_BE_DONE; // Tofu
            uint32 brokenBy = 0;   // Tofu: BROKEN_CHAIN: the earlier quest
            std::string shownTitle; // Tofu: a readable name for a quest whose own is internal
            std::string title;     // lower case, for the search
        };

        struct Heading
        {
            uint32 id = OTHER;
            char group = 'X';
            std::string name;
            uint8 era = 0;
            uint8 low = 0;
            uint8 high = 0;
            uint32 zone = 0;       // the zone a zone heading is
            uint32 map = 0;        // the map an instance heading is
            char territory = '-';  // Tofu: A or H for a zone that is a faction's, - for a contested one
            std::vector<uint32> quests;
        };

        struct Data
        {
            std::unordered_map<uint32, Entry> entries;
            std::unordered_map<uint32, std::vector<uint32>> twins; // group -> the versions of a quest
            std::vector<Heading> headings;
            std::unordered_map<uint32, std::size_t> byId;
            std::vector<Heading> zones;                    // Tofu: the headings by zone
            std::unordered_map<uint32, std::size_t> zoneById;
            std::unordered_map<uint32, uint32> entrances;  // instance map -> the zone its entrance is in, filled by Build
            std::unordered_map<uint32, std::string> chainNames; // Tofu: first quest -> its chain's name
        };

        Data sData;
        Entry const NO_ENTRY; // Tofu: for a quest the tab doesn't list

        // The zone an area is in (an area of a subzone, a subzone of a zone).
        AreaTableEntry const* TopZone(uint32 areaId)
        {
            AreaTableEntry const* area = sAreaTableStore.LookupEntry(areaId);
            for (uint8 i = 0; area && area->zone && i < 4; ++i)
                if (AreaTableEntry const* parent = sAreaTableStore.LookupEntry(area->zone))
                    area = parent;
                else
                    break;
            return area;
        }

        char MapGroup(uint32 mapId)
        {
            switch (mapId)
            {
                case 0: case 609: return 'E'; // Eastern Kingdoms, the Scarlet Enclave
                case 1: return 'K';
                case 530: return 'O';
                case 571: return 'N';
                default: break;
            }
            MapEntry const* map = sMapStore.LookupEntry(mapId);
            if (!map)
                return 'X';
            if (map->IsBattlegroundOrArena())
                return 'B';
            if (map->IsRaid())
                return 'R';
            if (map->Instanceable())
                return 'D';
            return 'X';
        }

        char ZoneGroup(AreaTableEntry const* zone)
        {
            switch (zone->ID)
            {
                case 3430: case 3433: case 3487: case 4080: // Eversong Woods, Ghostlands, Silvermoon, Isle of Quel'Danas
                    return 'E';
                case 3524: case 3525: case 3557:            // Azuremyst Isle, Bloodmyst Isle, the Exodar
                    return 'K';
                default:
                    return MapGroup(zone->mapid);
            }
        }

        // Tofu: whose territory a zone is.
        char TerritoryOf(AreaTableEntry const* zone)
        {
            return zone->team == AREATEAM_ALLY ? 'A' : zone->team == AREATEAM_HORDE ? 'H' : '-';
        }

        Heading& HeadingFor(uint32 id)
        {
            auto [itr, inserted] = sData.byId.emplace(id, sData.headings.size());
            if (inserted)
            {
                sData.headings.emplace_back();
                sData.headings.back().id = id;
            }
            return sData.headings[itr->second];
        }

        Heading& ZoneHeading(AreaTableEntry const* zone)
        {
            bool fresh = !sData.byId.count(zone->ID);
            Heading& h = HeadingFor(zone->ID);
            if (fresh)
            {
                h.group = ZoneGroup(zone);
                h.name = Index::AreaName(zone->ID);
                h.zone = zone->ID;
                h.map = zone->mapid;
                h.era = Collections::ZoneEra(zone->mapid, zone->ID);
                h.territory = TerritoryOf(zone);
                // Battlegrounds aren't in the dungeon journal: by their map's expansion.
                if (MapEntry const* map = sMapStore.LookupEntry(zone->mapid); map && map->Instanceable())
                    h.era = std::max(h.era, Index::MapEra(zone->mapid));
            }
            return h;
        }

        Heading& SortHeading(uint32 sort)
        {
            for (SortInfo const& info : SORTS)
                if (info.sort == sort)
                {
                    bool fresh = !sData.byId.count(SORT_BASE + sort);
                    Heading& h = HeadingFor(SORT_BASE + sort);
                    if (fresh)
                    {
                        h.group = info.group;
                        h.name = info.name;
                    }
                    return h;
                }
            return HeadingFor(OTHER);
        }

        // A quest with neither zone nor sort, given inside an instance.
        Heading& InstanceHeading(uint32 mapId)
        {
            bool fresh = !sData.byId.count(INSTANCE_BASE + mapId);
            Heading& h = HeadingFor(INSTANCE_BASE + mapId);
            if (fresh)
            {
                Index::Place place;
                h.group = MapGroup(mapId);
                h.name = Index::FindInstanceOnMap(mapId, place) ? place.name : Index::MapName(mapId);
                h.map = mapId;
                h.era = Index::MapEra(mapId);
            }
            return h;
        }

        // The zone a spot on an open map is in; 0 in instances. A first start may load terrain
        // here, before the world loop runs: keep the freeze detector from taking it for a hang.
        uint32 ZoneAt(uint32 map, float x, float y, float z, uint32* areaOut = nullptr)
        {
            static uint32 computed = 0;
            MapEntry const* entry = sMapStore.LookupEntry(map);
            if (!entry || entry->Instanceable())
                return 0;
            uint32 zone = 0;
            uint32 area = 0;
            sMapMgr->GetZoneAndAreaId(PHASEMASK_NORMAL, zone, area, map, x, y, z);
            if (++computed % 50 == 0)
                ++World::m_worldLoopCounter;
            if (areaOut)
                *areaOut = area;
            return zone;
        }

        // Where each giver stands: of its spawns, one in the normal phase on an open map in the
        // most open era (a Darkmoon Faire barker in Elwynn rather than Terokkar), else the first.
        // Its era window covers all its spawns: one spawn for classic and one for later is there
        // for good. templateScript: the giver's own script id.
        template <class Spawns, class TemplateScript>
        void ChooseSpots(Spawns const& spawns, std::unordered_map<uint32, Spot>& wanted, TemplateScript&& templateScript)
        {
            std::unordered_map<uint32, uint32> best;
            auto score = [](uint32 map, uint32 phaseMask)
            {
                MapEntry const* entry = sMapStore.LookupEntry(map);
                return ((phaseMask & PHASEMASK_NORMAL) ? 0u : 1000u) + (entry && !entry->Instanceable() ? 0u : 100u)
                    + Index::MapEra(map);
            };
            for (auto const& [spawnId, data] : spawns)
            {
                auto itr = wanted.find(data.id);
                if (itr == wanted.end())
                    continue;
                auto [eraMin, eraEnd] = EraWindow(data.ScriptId ? data.ScriptId : templateScript(data.id));
                uint32 s = score(data.mapid, data.phaseMask);
                auto [b, inserted] = best.emplace(data.id, s);
                itr->second.phases |= data.phaseMask;
                if (!inserted)
                {
                    itr->second.eraMin = std::min(itr->second.eraMin, eraMin);
                    itr->second.eraEnd = std::max(itr->second.eraEnd, eraEnd);
                    if (s >= b->second)
                        continue;
                }
                else
                {
                    itr->second.eraMin = eraMin;
                    itr->second.eraEnd = eraEnd;
                }
                b->second = s;
                Spot& spot = itr->second;
                spot.map = data.mapid;
                spot.x = data.posX;
                spot.y = data.posY;
                spot.z = data.posZ;
                spot.placed = true;
            }
            for (auto& [entry, spot] : wanted)
                if (spot.placed)
                {
                    spot.zone = ZoneAt(spot.map, spot.x, spot.y, spot.z, &spot.area);
                    ApplyEraPhase(spot);
                }
        }

        // Tofu: a quest title without its part marker ("(Part 2)", "Part II", a trailing numeral),
        // so the steps of "The Missing Diplomat" share one stem.
        std::string ChainStem(std::string title)
        {
            auto trim = [](std::string& t)
            {
                while (!t.empty() && (t.back() == ' ' || t.back() == '-' || t.back() == ':' || t.back() == ','))
                    t.pop_back();
            };
            auto isNumber = [](std::string const& w)
            {
                static char const* const ROMAN[] = { "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X" };
                if (!w.empty() && std::all_of(w.begin(), w.end(), [](char c) { return c >= '0' && c <= '9'; }))
                    return true;
                for (char const* r : ROMAN)
                    if (w == r)
                        return true;
                return false;
            };
            trim(title);
            // "(Part 2)", "(2)", "(II)"
            if (!title.empty() && title.back() == ')')
                if (std::size_t open = title.rfind('('); open != std::string::npos)
                {
                    std::string inner = title.substr(open + 1, title.size() - open - 2);
                    if (inner.rfind("Part ", 0) == 0)
                        inner = inner.substr(5);
                    if (isNumber(inner))
                    {
                        title.resize(open);
                        trim(title);
                        return title;
                    }
                }
            // "... Part 2", "... II", "... 2"
            if (std::size_t space = title.rfind(' '); space != std::string::npos && isNumber(title.substr(space + 1)))
            {
                title.resize(space);
                trim(title);
                if (title.size() > 5 && title.compare(title.size() - 5, 5, " Part") == 0)
                    title.resize(title.size() - 5);
                trim(title);
            }
            return title;
        }

        // The quest before this one: the one it asks for, or the one that offers it on turn-in.
        uint32 ParentOf(Quest const* q)
        {
            if (q->GetPrevQuestId() > 0)
                return uint32(q->GetPrevQuestId());
            if (!q->prevChainQuests.empty())
                return q->prevChainQuests.front();
            return 0;
        }

        // Tofu: whether a quest can be turned in more than once, in a day, a week, or a year.
        bool ComesBack(Quest const* q)
        {
            return q->IsRepeatable() || q->IsDailyOrWeekly() || q->IsMonthly() || q->IsSeasonal();
        }

        // Tofu: the exclusive group a quest is in, when a character can only ever do one quest of it (Player::SatisfyQuestExclusiveGroup), else 0. Two quests that come back don't shut each other out for good, so a group with two such isn't one.
        int32 ChoiceOf(Quest const* q)
        {
            int32 group = q->GetExclusiveGroup();
            if (group <= 0)
                return 0;
            uint32 comeBack = 0;
            auto range = sObjectMgr->mExclusiveQuestGroups.equal_range(group);
            for (auto itr = range.first; itr != range.second; ++itr)
                if (Quest const* other = sObjectMgr->GetQuestTemplate(itr->second); other && ComesBack(other) && ++comeBack > 1)
                    return 0;
            return group;
        }

        // Tofu: whether no character can do both quests: other factions, races, or classes, one choice, the Aldor's and the Scryers', or quests that follow two such.
        bool EitherOr(uint32 a, uint32 b, uint8 depth = 0)
        {
            Quest const* qa = sObjectMgr->GetQuestTemplate(a);
            Quest const* qb = sObjectMgr->GetQuestTemplate(b);
            auto ea = sData.entries.find(a), eb = sData.entries.find(b);
            if (!qa || !qb || a == b)
                return false;
            if (ea != sData.entries.end() && eb != sData.entries.end())
            {
                Entry const& x = ea->second;
                Entry const& y = eb->second;
                if ((x.team >= 0 && y.team >= 0 && x.team != y.team) || (x.races && y.races && !(x.races & y.races)) || (x.classes && y.classes && !(x.classes & y.classes)))
                    return true;
            }
            if (int32 choice = ChoiceOf(qa); choice && choice == ChoiceOf(qb))
                return true;
            constexpr uint32 ALDOR = 932, SCRYERS = 934;
            uint32 fa = qa->GetRequiredMinRepFaction(), fb = qb->GetRequiredMinRepFaction();
            if ((fa == ALDOR && fb == SCRYERS) || (fa == SCRYERS && fb == ALDOR))
                return true;
            uint32 pa = ParentOf(qa), pb = ParentOf(qb);
            return depth < 60 && pa && pb && pa != pb && EitherOr(pa, pb, depth + 1);
        }

        constexpr uint32 RACES_ALLIANCE = 1101;
        constexpr uint32 RACES_HORDE = 690;

        // Tofu: the faction (TeamId) a giver belongs to, -1 for one of neither. Only the Alliance's
        // and the Horde's own count: a neutral faction that starts out hostile (the Frost Vrykul of
        // the Storm Peaks) can turn friendly, so it keeps a quest from nobody.
        int8 TeamOfFaction(uint32 faction)
        {
            FactionTemplateEntry const* theirs = faction ? sFactionTemplateStore.LookupEntry(faction) : nullptr;
            FactionTemplateEntry const* human = sFactionTemplateStore.LookupEntry(1);
            FactionTemplateEntry const* orc = sFactionTemplateStore.LookupEntry(2);
            if (!theirs || !human || !orc)
                return -1;
            bool alliance = (theirs->ourMask & FACTION_MASK_ALLIANCE) != 0;
            bool horde = (theirs->ourMask & FACTION_MASK_HORDE) != 0;
            if (alliance && !horde && theirs->IsHostileTo(*orc))
                return TEAM_ALLIANCE;
            if (horde && !alliance && theirs->IsHostileTo(*human))
                return TEAM_HORDE;
            return -1;
        }

        // Tofu: the title of a quest that was never meant to be seen.
        bool IsInternalTitle(std::string const& title)
        {
            if (title.empty() || title == "REUSE")
                return true;
            static char const* const MARKS[] = { "<UNUSED", "<DEPRECATED", "<NYI", "<TXT", "<CHANGE", "[UNUSED", "[DEPRECATED", "[PH]", "[NYI",
                "UNUSED", "DEPRECATED", "DESTROY THIS QUEST", "zzOLD", "ZZOLD" };
            return std::any_of(std::begin(MARKS), std::end(MARKS), [&](char const* m) { return title.find(m) != std::string::npos; });
        }

        // Tofu: whether the title of a quest nobody gets reads like a quest's, not like a developer's note.
        bool IsReadableTitle(std::string const& title)
        {
            if (IsInternalTitle(title) || title.find_first_not_of("-? ") == std::string::npos)
                return false;
            std::string const lower = Lower(title);
            if (lower.size() > 5 && lower.compare(lower.size() - 5, 5, " test") == 0)
                return false;
            static char const* const NOTES[] = { "<", "[txt", "deprec", "depric", "reuse", "test quest", "faction test", "daily test", "test copy", "test kill", "hunter test", "zzold", "nyi", "[ph", "temp ",
                "not a quest", "this is a breadcrumb", "peninsula: -", "penninsula: -", " copy", "dnd ", "flag" };
            return std::none_of(std::begin(NOTES), std::end(NOTES), [&](char const* n) { return lower.find(n) != std::string::npos; });
        }

        // Tofu: a breadcrumb the player went past: not taken or turned in, and the quest it leads to
        // is in their log or turned in, so the core won't give it any more (SatisfyQuestBreadcrumb).
        bool IsMissedBreadcrumb(Player* player, Quest const* q)
        {
            uint32 target = q->GetBreadcrumbForQuestId();
            if (!target || player->IsQuestRewarded(q->GetQuestId()))
                return false;
            QuestStatus own = player->GetQuestStatus(q->GetQuestId());
            if (own == QUEST_STATUS_INCOMPLETE || own == QUEST_STATUS_COMPLETE || own == QUEST_STATUS_FAILED)
                return false;
            QuestStatus status = player->GetQuestStatus(target);
            return player->IsQuestRewarded(target) || status == QUEST_STATUS_INCOMPLETE || status == QUEST_STATUS_COMPLETE
                || status == QUEST_STATUS_FAILED;
        }

        // Tofu: whether a quest belongs to a rotation and isn't on offer today.
        bool RestsToday(uint32 questId)
        {
            return sPoolMgr->IsPartOfAPool<Quest>(questId) && !sPoolMgr->IsSpawnedObject<Quest>(questId);
        }

        // Tofu: the quest of the same choice the player turned in instead of this one, 0 for none.
        uint32 TakenInstead(Player* player, Quest const* q)
        {
            int32 choice = ChoiceOf(q);
            if (choice <= 0 || q->IsRepeatable())
                return 0;
            auto range = sObjectMgr->mExclusiveQuestGroups.equal_range(choice);
            for (auto itr = range.first; itr != range.second; ++itr)
                if (itr->second != q->GetQuestId() && player->IsQuestRewarded(itr->second))
                    if (Quest const* other = sObjectMgr->GetQuestTemplate(itr->second); other && !other->IsSeasonal())
                        return itr->second;
            return 0;
        }

        // maxLevel (Tofu): the highest level the quest can be done at, 0 for no limit.
        QuestState StateOf(Player* player, Quest const* q, uint8 era, uint8 eraEnd, uint8 minLevel, uint8 maxLevel)
        {
            uint32 questId = q->GetQuestId();
            QuestStatus status = player->GetQuestStatus(questId);
            if (status == QUEST_STATUS_COMPLETE)
                return QSTATE_COMPLETE;
            if (status == QUEST_STATUS_INCOMPLETE || status == QUEST_STATUS_FAILED)
                return QSTATE_ACTIVE;
            bool rewarded = player->IsQuestRewarded(questId);
            if (rewarded && !q->IsRepeatable())
                return QSTATE_DONE;
            // Tofu: a repeatable turned in before is done, unless it can be taken again now (then
            // Available, with the "done before" flag on its Q row).
            if (rewarded)
                return player->CanTakeQuest(q, false) ? QSTATE_AVAILABLE : QSTATE_DONE;
            // Tofu: a breadcrumb the player went past.
            if (IsMissedBreadcrumb(player, q))
                return QSTATE_MISSED;
            if (era && ProgressionState(player) < era)
                return QSTATE_ERA;
            // Tofu: gone at the character's stage (game masters see every spawn), or over its highest
            // level: missed for good.
            if (eraEnd < 255 && !player->IsGameMaster() && ProgressionState(player) >= eraEnd)
                return QSTATE_MISSED;
            if (maxLevel && player->GetLevel() > maxLevel)
                return QSTATE_MISSED;
            if (player->GetLevel() < minLevel || !player->SatisfyQuestLevel(q, false))
                return QSTATE_LOW_LEVEL;
            // Tofu: the Dungeon Finder hands its reward quests out itself.
            if (q->IsDFQuest())
                return QSTATE_AVAILABLE;
            if (!player->SatisfyQuestPreviousQuest(q, false) || !player->SatisfyQuestPrevChain(q, false))
                return QSTATE_PREREQ;
            if (player->CanTakeQuest(q, false))
                return QSTATE_AVAILABLE;
            // Tofu: another quest of its choice was turned in instead: gone for good.
            if (TakenInstead(player, q))
                return QSTATE_MISSED;
            return QSTATE_LOCKED;
        }

        QuestState StateOf(Player* player, Quest const* q, Entry const& e)
        {
            QuestState state = StateOf(player, q, e.era, e.eraEnd, e.minLevel, e.maxLevel);
            // Tofu: nobody can take it; one in the log or turned in keeps its state.
            if (e.unobtainable && state != QSTATE_COMPLETE && state != QSTATE_ACTIVE && !player->IsQuestRewarded(q->GetQuestId()))
                return QSTATE_LOCKED;
            // Tofu: a quest of a rotation that isn't on offer today.
            if (state == QSTATE_AVAILABLE && RestsToday(q->GetQuestId()))
                return player->IsQuestRewarded(q->GetQuestId()) ? QSTATE_DONE : QSTATE_LOCKED;
            return state;
        }

        // A giver the player can talk to: one whose faction isn't hostile to theirs.
        bool Friendly(Player* player, uint32 faction)
        {
            if (!faction)
                return true;
            FactionTemplateEntry const* theirs = sFactionTemplateStore.LookupEntry(faction);
            FactionTemplateEntry const* mine = player->GetFactionTemplateEntry();
            return !theirs || !mine || !theirs->IsHostileTo(*mine);
        }

        // The continent a map lies on (an instance: the one its entrance is on).
        uint32 ContinentOf(uint32 map)
        {
            int32 entrance = 0;
            float x = 0.0f, y = 0.0f;
            MapEntry const* entry = sMapStore.LookupEntry(map);
            return entry && entry->Instanceable() && entry->GetEntrancePos(entrance, x, y) ? uint32(entrance) : map;
        }

        // The giver to show the player: one their faction can talk to, one on their continent first.
        GiverOption PickGiver(Player* player, Entry const& e)
        {
            GiverOption best{ e.giverKind, e.giverEntry, e.giver, e.spot, e.giverFaction };
            if (e.others.empty())
                return best;
            uint32 continent = ContinentOf(player->GetMapId());
            auto here = [&](GiverOption const& g) { return g.spot.placed && ContinentOf(g.spot.map) == continent; };
            bool bestFriendly = Friendly(player, best.faction);
            bool bestHere = here(best);
            for (GiverOption const& g : e.others)
            {
                bool friendly = Friendly(player, g.faction);
                bool onContinent = here(g);
                if ((friendly && !bestFriendly) || (friendly == bestFriendly && onContinent && !bestHere))
                {
                    best = g;
                    bestFriendly = friendly;
                    bestHere = onContinent;
                }
            }
            return best;
        }

        // Tofu: whether the player's race, class, and faction can do a quest. A quest is the other
        // faction's when its races are, or when every giver belongs to that faction (as Fel'zerul's
        // Sunken Temple quest is Horde only).
        bool Mine(Player* player, Quest const* q)
        {
            if (!player->SatisfyQuestRace(q, false) || !player->SatisfyQuestClass(q, false))
                return false;
            auto itr = sData.entries.find(q->GetQuestId());
            if (itr == sData.entries.end())
                return true;
            Entry const& e = itr->second;
            return (!e.classes || (e.classes & player->getClassMask())) && (e.team < 0 || e.team == int8(player->GetTeamId(true)));
        }

        bool CanSee(Player* player, Quest const* q)
        {
            return player->IsGameMaster() || Mine(player, q);
        }

        // Where a chain starts for the player: back through the quests before it, taking the one
        // they can do where a chain has a start per faction (Deliana's or Mokvar's).
        // The quest before this one for the player (0 at a chain's start).
        uint32 ParentFor(Player* player, Quest const* cur)
        {
            if (cur->GetPrevQuestId() > 0)
                return uint32(cur->GetPrevQuestId());
            uint32 parent = 0;
            for (uint32 id : cur->prevChainQuests)
            {
                Quest const* before = sObjectMgr->GetQuestTemplate(id);
                if (!before)
                    continue;
                if (!parent)
                    parent = id;
                if (CanSee(player, before))
                    return id;
            }
            return parent;
        }

        // This quest and the ones before it in its chain for the player, this one first.
        std::vector<uint32> ChainFor(Player* player, uint32 questId)
        {
            std::vector<uint32> chain{ questId };
            std::unordered_set<uint32> seen{ questId };
            for (uint8 step = 0; step < 60; ++step)
            {
                Quest const* cur = sObjectMgr->GetQuestTemplate(chain.back());
                if (!cur)
                    break;
                uint32 parent = ParentFor(player, cur);
                if (!parent || !seen.insert(parent).second || !sObjectMgr->GetQuestTemplate(parent))
                    break;
                chain.push_back(parent);
            }
            return chain;
        }

        uint32 FirstFor(Player* player, uint32 questId)
        {
            return ChainFor(player, questId).back();
        }

        // Which of a quest's versions to show: the one furthest along.
        uint8 StateRank(QuestState state)
        {
            switch (state)
            {
                case QSTATE_COMPLETE: return 0;
                case QSTATE_ACTIVE: return 1;
                case QSTATE_AVAILABLE: return 2;
                case QSTATE_DONE: return 3;
                case QSTATE_PREREQ: return 4;
                case QSTATE_LOW_LEVEL: return 5;
                case QSTATE_LOCKED: return 6;
                case QSTATE_MISSED: return 7;
                default: return 8;
            }
        }

        // Tofu: instances whose entrance Map.dbc doesn't have (none, or 0, 0, a spot in the Alterac Mountains) or has in a neighboring zone, and the zone each is in.
        struct Entrance
        {
            uint32 map;
            uint32 zone;
        };

        constexpr Entrance ENTRANCES[] =
        {
            { 30, 36 },    // Alterac Valley, Alterac Mountains
            { 489, 331 },  // Warsong Gulch, Ashenvale
            { 529, 45 },   // Arathi Basin, Arathi Highlands
            { 566, 3523 }, // Eye of the Storm, Netherstorm
            { 607, 65 },   // Strand of the Ancients, Dragonblight
            { 628, 210 },  // Isle of Conquest, Icecrown
            { 533, 65 },   // Naxxramas, Dragonblight
            { 550, 3523 }, { 552, 3523 }, { 553, 3523 }, { 554, 3523 }, // Tempest Keep and its dungeons, Netherstorm
            { 724, 65 },   // the Ruby Sanctum, Dragonblight
            // Map.dbc's own spot is across the border, in Darkshore, Loch Modan, Zul'Drak, and Crystalsong Forest.
            { 48, 331 },   // Blackfathom Deeps, Ashenvale
            { 70, 3 },     // Uldaman, Badlands
            { 600, 394 },  // Drak'Tharon Keep, Grizzly Hills
            { 608, 4395 }, // the Violet Hold, Dalaran
        };

        // Tofu: the zone an instance's entrance is in, 0 when it has none (battlegrounds). Only for
        // Build: it reads terrain, which isn't safe once maps update.
        uint32 EntranceZone(uint32 mapId)
        {
            auto [itr, inserted] = sData.entrances.emplace(mapId, 0);
            if (inserted)
            {
                int32 map = 0;
                float x = 0.0f, y = 0.0f;
                MapEntry const* entry = sMapStore.LookupEntry(mapId);
                auto known = std::find_if(std::begin(ENTRANCES), std::end(ENTRANCES), [mapId](Entrance const& e) { return e.map == mapId; });
                if (known != std::end(ENTRANCES))
                    itr->second = known->zone;
                else if (entry && entry->Instanceable() && entry->GetEntrancePos(map, x, y) && (x != 0.0f || y != 0.0f))
                    if (AreaTableEntry const* zone = TopZone(ZoneAt(uint32(map), x, y, 0.0f)))
                        itr->second = zone->ID;
            }
            return itr->second;
        }

        // Tofu: the headings by zone, made from the ones by source: a quest under a zone stays there,
        // a dungeon's goes to the zone of its entrance, any other to its giver's zone. World events,
        // the Dungeon Finder, and what has no place keep their heading, under Miscellaneous.
        void BuildZones()
        {
            auto zoneOf = [](Heading const& h, Entry const& e) -> uint32
            {
                if (h.id == UNOBTAINABLE)
                    return 0;
                MapEntry const* map = h.map || h.zone ? sMapStore.LookupEntry(h.map) : nullptr;
                bool instance = map && map->Instanceable();
                if (h.zone && !instance)
                    return h.zone;
                if (h.id == DUNGEON_FINDER || h.group == 'W')
                    return 0;
                // Naxxramas was in the Eastern Plaguelands before Northrend: its quests go where their givers are.
                if (instance && !(h.map == NAXXRAMAS && e.spot.placed && e.spot.zone && e.spot.map == 0))
                    if (uint32 zone = EntranceZone(h.map))
                        return zone;
                if (!e.spot.placed)
                    return 0;
                if (!e.spot.zone)
                    return EntranceZone(e.spot.map);
                AreaTableEntry const* zone = TopZone(e.spot.zone);
                return zone ? zone->ID : 0;
            };
            std::unordered_map<uint32, std::size_t> index;
            for (Heading const& h : sData.headings)
                for (uint32 questId : h.quests)
                {
                    Entry& e = sData.entries[questId];
                    uint32 zoneId = zoneOf(h, e);
                    uint32 id = zoneId ? zoneId : h.id;
                    auto [itr, inserted] = index.emplace(id, sData.zones.size());
                    if (inserted)
                    {
                        Heading fresh;
                        fresh.id = id;
                        if (AreaTableEntry const* zone = zoneId ? sAreaTableStore.LookupEntry(zoneId) : nullptr)
                        {
                            fresh.group = ZoneGroup(zone);
                            fresh.name = Index::AreaName(zoneId);
                            fresh.zone = zoneId;
                            fresh.map = zone->mapid;
                            fresh.era = Collections::ZoneEra(zone->mapid, zoneId);
                            fresh.territory = TerritoryOf(zone);
                        }
                        else
                        {
                            fresh.group = 'X';
                            fresh.name = h.name;
                            fresh.era = h.era;
                        }
                        sData.zones.push_back(std::move(fresh));
                    }
                    sData.zones[itr->second].quests.push_back(questId);
                    e.zoneHeading = id;
                }
        }

        // Tofu: a heading's level range: the zone's or dungeon's own, none for a city, else the range
        // most of its quests are in.
        void SetLevels(Heading& h)
        {
            MapEntry const* map = h.map || h.zone ? sMapStore.LookupEntry(h.map) : nullptr;
            bool instance = map && map->Instanceable();
            if (h.zone && !instance)
            {
                for (LevelRange const& r : ZONE_LEVELS)
                    if (r.id == h.zone)
                    {
                        h.low = r.low;
                        h.high = r.high;
                    }
                return;
            }
            if (instance)
                for (LevelRange const& r : DUNGEON_LEVELS)
                    if (r.id == h.map)
                    {
                        h.low = r.low;
                        h.high = r.high;
                        return;
                    }
            std::vector<uint32> levels;
            for (uint32 id : h.quests)
                if (Quest const* q = sObjectMgr->GetQuestTemplate(id); q && q->GetQuestLevel() > 0)
                    levels.push_back(uint32(q->GetQuestLevel()));
            std::sort(levels.begin(), levels.end());
            if (!levels.empty())
            {
                h.low = uint8(std::min<uint32>(levels[levels.size() / 10], 255));
                h.high = uint8(std::min<uint32>(levels[(levels.size() - 1) * 9 / 10], 255));
            }
        }

        // Group by group, then in levelling order (cities, which have no levels, last).
        void SortHeadings(std::vector<Heading>& headings)
        {
            std::string const groups = "EKONDRBCPWX";
            std::sort(headings.begin(), headings.end(), [&](Heading const& a, Heading const& b)
            {
                std::size_t ga = groups.find(a.group), gb = groups.find(b.group);
                if (ga != gb)
                    return ga < gb;
                if (a.id == UNOBTAINABLE || b.id == UNOBTAINABLE)
                    return b.id == UNOBTAINABLE && a.id != UNOBTAINABLE;
                if (a.id == OTHER || b.id == OTHER)
                    return b.id == OTHER && a.id != OTHER;
                if (a.id == DUNGEON_FINDER || b.id == DUNGEON_FINDER)
                    return a.id == DUNGEON_FINDER && b.id != DUNGEON_FINDER;
                // Classes, professions and events by name; places by level.
                if (a.group != 'C' && a.group != 'P' && a.group != 'W' && a.group != 'X')
                {
                    uint32 la = a.low ? a.low : 256, lb = b.low ? b.low : 256;
                    if (la != lb)
                        return la < lb;
                }
                return a.name < b.name;
            });
        }

        // Where the giver is, said only when it isn't the heading itself.
        std::string WhereOf(Spot const& spot, Heading const* heading)
        {
            if (!spot.placed)
                return "";
            if (spot.zone)
                return heading && heading->zone == spot.zone ? "" : Index::AreaName(spot.zone);
            if (heading && heading->map == spot.map)
                return "";
            Index::Place place;
            if (Index::FindInstanceOnMap(spot.map, place))
                return place.name;
            return Index::MapName(spot.map);
        }

        std::string WhereOf(Entry const& e, Heading const* heading)
        {
            return WhereOf(e.spot, heading);
        }

        // Tofu: the name a quest is shown under.
        std::string TitleOf(Quest const* q)
        {
            auto itr = sData.entries.find(q->GetQuestId());
            return itr == sData.entries.end() || itr->second.shownTitle.empty() ? q->GetTitle() : itr->second.shownTitle;
        }

        // Tofu: why nobody can do a quest, for the player and the audit file; empty when someone can.
        std::string WhyUnobtainable(Entry const& e)
        {
            switch (e.unobtainable)
            {
                case DISABLED: return "Turned off in this version of the game";
                case NO_GIVER: return "Nothing in the game gives it";
                case NO_ENDER: return "Nobody takes it back once it is done";
                case TOO_HIGH: return "Asks for a level nobody can reach";
                case BROKEN_CHAIN:
                {
                    Quest const* before = sObjectMgr->GetQuestTemplate(e.brokenBy);
                    return "Needs " + (before && !before->GetTitle().empty() ? before->GetTitle() : std::string("an earlier quest")) + ", which nobody can do";
                }
                case EVENT_OVER: return "Its event is over";
                case GIVER_AWAY: return "Its giver never appears";
                case NO_ITEM: return "Nothing gives the item that starts it";
                default: return "";
            }
        }

        // Tofu: journal_quest_audit.tsv in the logs folder: every quest of the realm, where it is
        // listed and who can do it, or why it isn't listed. Rewritten at every startup.
        void WriteAudit(std::map<uint32, char const*> const& leftOut)
        {
            std::ofstream out(sLog->GetLogsDir() + "journal_quest_audit.tsv", std::ios::trunc);
            if (!out)
            {
                LOG_WARN("server.loading", "mod-forever-journal: couldn't write {}journal_quest_audit.tsv", sLog->GetLogsDir());
                return;
            }
            auto clean = [](std::string text)
            {
                std::replace_if(text.begin(), text.end(), [](char c) { return c == '\t' || c == '\n' || c == '\r'; }, ' ');
                return text;
            };
            out << "quest\ttitle\tzone_or_sort\tresult\theading\tteam\traces\tclasses\tgiver\tgiver_name\tspawned\trotation\tstage\tend_stage\tmax_level\ttype\tunobtainable\n";
            std::map<uint32, Quest const*> all(sObjectMgr->GetQuestTemplates().begin(), sObjectMgr->GetQuestTemplates().end());
            for (auto const& [questId, q] : all)
            {
                out << questId << '\t' << clean(q->GetTitle()) << '\t' << q->GetZoneOrSort() << '\t';
                auto itr = sData.entries.find(questId);
                if (itr == sData.entries.end())
                {
                    auto why = leftOut.find(questId);
                    out << "left out: " << (why == leftOut.end() ? "?" : why->second) << "\t\t\t\t\t\t\t\t\t\t\t\t" << q->GetType() << "\t\n";
                    continue;
                }
                Entry const& e = itr->second;
                auto heading = sData.byId.find(e.heading);
                out << "listed\t" << (heading == sData.byId.end() ? "?" : clean(sData.headings[heading->second].name)) << '\t'
                    << (e.team == TEAM_ALLIANCE ? "Alliance" : e.team == TEAM_HORDE ? "Horde" : "both") << '\t' << e.races << '\t' << e.classes << '\t'
                    << e.giverKind << e.giverEntry << '\t' << clean(e.giver) << '\t' << (e.spawned ? 1 : 0) << '\t'
                    << (sPoolMgr->IsPartOfAPool<Quest>(questId) ? 1 : 0) << '\t' << uint32(e.era) << '\t' << (e.eraEnd < 255 ? uint32(e.eraEnd) : 0) << '\t'
                    << uint32(e.maxLevel) << '\t' << q->GetType() << '\t' << WhyUnobtainable(e) << '\n';
            }
        }

        // Tofu: who asks, and whose quests and progress they look at. snapshot: the account's
        // turned-in quests, null in the character's own view.
        struct Look
        {
            Player* player = nullptr;
            Account::View view = Account::View::CHARACTER;
            Account::Snapshot const* snapshot = nullptr;
            bool byZone = false;
            mutable std::unordered_set<uint32> named; // the subzones this answer has named already

            bool Own() const { return view == Account::View::CHARACTER; }
            std::vector<Heading> const& Headings() const { return byZone ? sData.zones : sData.headings; }
            uint32 HeadingOf(Entry const& e) const { return byZone ? e.zoneHeading : e.heading; }
            Heading const* Find(uint32 id) const
            {
                auto const& index = byZone ? sData.zoneById : sData.byId;
                auto itr = index.find(id);
                return itr == index.end() ? nullptr : &Headings()[itr->second];
            }
        };

        // Whether a view lists a quest.
        bool Lists(Look const& look, Quest const* q, Entry const& e)
        {
            switch (look.view)
            {
                case Account::View::ACCOUNT: return true;
                case Account::View::ALLIANCE: return e.team != TEAM_HORDE;
                case Account::View::HORDE: return e.team != TEAM_ALLIANCE;
                default: return Mine(look.player, q);
            }
        }

        bool DoneIn(Look const& look, uint32 questId)
        {
            return look.snapshot ? look.snapshot->Has(Account::KIND_QUEST, questId, look.view) : look.player->IsQuestRewarded(questId);
        }

        // Whether the player can do a quest and their progress counts in the view.
        bool CanDo(Look const& look, Quest const* q)
        {
            if ((look.view == Account::View::ALLIANCE && look.player->GetTeamId(true) != TEAM_ALLIANCE)
                || (look.view == Account::View::HORDE && look.player->GetTeamId(true) != TEAM_HORDE))
                return false;
            return Mine(look.player, q);
        }

        constexpr uint32 BIT_NOT_YOURS = 1;
        constexpr uint32 BIT_MISSED_HERE = 2;
        constexpr uint32 BIT_WORLD_EVENT = 4;
        constexpr uint32 BIT_RESTS = 8;
        // The whole account's view, a quest both factions can do: which of them has done it. It counts once for each (Chris, 2026-12-26).
        constexpr uint32 BIT_TWICE = 16;
        constexpr uint32 BIT_DONE_ALLIANCE = 32;
        constexpr uint32 BIT_DONE_HORDE = 64;

        // Whether a view counts a quest for each faction.
        bool CountsTwice(Look const& look, Entry const& e)
        {
            return look.view == Account::View::ACCOUNT && e.team == -1;
        }

        bool DoneBy(Look const& look, uint32 questId, Account::View side)
        {
            return look.snapshot && look.snapshot->Has(Account::KIND_QUEST, questId, side);
        }

        // A quest's state in a view, and what the player should know about it (bits).
        QuestState StateIn(Look const& look, Quest const* q, Entry const& e, uint32& bits)
        {
            uint32 questId = q->GetQuestId();
            if (RestsToday(questId))
                bits |= BIT_RESTS;
            if (look.Own())
                return StateOf(look.player, q, e);
            bool can = CanDo(look, q);
            QuestState own = can ? StateOf(look.player, q, e) : QSTATE_LOCKED;
            if (!can)
                bits |= BIT_NOT_YOURS;
            if (CountsTwice(look, e))
            {
                bits |= BIT_TWICE;
                if (DoneBy(look, questId, Account::View::ALLIANCE))
                    bits |= BIT_DONE_ALLIANCE;
                if (DoneBy(look, questId, Account::View::HORDE))
                    bits |= BIT_DONE_HORDE;
            }
            if (own == QSTATE_COMPLETE || own == QSTATE_ACTIVE)
                return own;
            // Done by one faction only: what the player's own character still has of it, unless its own faction is the one.
            uint32 const mine = look.player->GetTeamId(true) == TEAM_HORDE ? BIT_DONE_HORDE : BIT_DONE_ALLIANCE;
            if (DoneIn(look, questId) && !((bits & BIT_TWICE) && !(bits & mine)))
                return q->IsRepeatable() && own == QSTATE_AVAILABLE ? QSTATE_AVAILABLE : QSTATE_DONE;
            if (own == QSTATE_MISSED)
            {
                bits |= BIT_MISSED_HERE;
                return QSTATE_LOCKED;
            }
            return own;
        }

        void AppendRowsIn(Look const& look, Quest const* q, char giverKind, uint32 giverEntry, std::string_view giver,
            std::string_view where, std::vector<std::string>& rows);

        void AppendEntry(Look const& look, Quest const* q, Entry const& e, Heading const* heading, std::vector<std::string>& rows)
        {
            GiverOption g = PickGiver(look.player, e);
            AppendRowsIn(look, q, g.kind, g.entry, g.name, WhereOf(g.spot, heading), rows);
        }
    }

    // Tofu: what the Dungeon Finder pays with a reward quest.
    struct DungeonFinderQuest
    {
        uint32 low = 0;
        uint32 high = 0;
        uint32 expansion = 0;
        bool random = false;  // a random dungeon's, not a holiday boss's
        bool again = false;   // for the runs after the day's first
        std::string name;
    };

    namespace
    {
        // The other earlier quests a quest can need: any one is enough (Player::SatisfyQuestPreviousQuest). Negative: it has to be in the log.
        std::vector<int32> EarlierOf(Quest const* q)
        {
            std::vector<int32> out;
            for (int32 id : q->prevQuests)
                if (sObjectMgr->GetQuestTemplate(uint32(std::abs(id))))
                    out.push_back(id);
            return out;
        }

        // Tofu: gives a quest the faction that alone can do every quest it can follow, step by step down each chain.
        void OneFaction(std::vector<Quest const*> const& quests)
        {
            for (Quest const* q : quests)
                if (Entry& e = sData.entries[q->GetQuestId()]; e.team == -1)
                    e.team = In(ONLY_ALLIANCE, q->GetQuestId()) ? int8(TEAM_ALLIANCE) : In(ONLY_HORDE, q->GetQuestId()) ? int8(TEAM_HORDE) : int8(-1);
            for (bool changed = true; changed;)
            {
                changed = false;
                for (Quest const* q : quests)
                {
                    Entry& e = sData.entries[q->GetQuestId()];
                    if (e.team != -1)
                        continue;
                    int8 team = -1;
                    bool one = true, any = false;
                    for (int32 before : EarlierOf(q))
                    {
                        auto itr = sData.entries.find(uint32(std::abs(before)));
                        if (itr == sData.entries.end())
                            continue;
                        one = one && itr->second.team != -1 && (!any || itr->second.team == team);
                        team = itr->second.team;
                        any = true;
                    }
                    if (any && one)
                    {
                        e.team = team;
                        changed = true;
                    }
                }
            }
        }

        // Tofu: marks what nobody can do, by rules, so that a quest that gets fixed leaves the list at the next start.
        void FindUnobtainable(std::vector<Quest const*> const& quests, std::unordered_map<uint32, DungeonFinderQuest> const& dungeonFinder,
            std::unordered_set<uint32> const& handedOut, std::unordered_map<uint32, std::vector<uint32>> const& creatureGivers,
            std::unordered_map<uint32, std::vector<uint32>> const& objectGivers, std::unordered_set<uint32> const& itemGivers)
        {
            std::unordered_set<uint32> enders;
            for (auto const& [creature, quest] : *sObjectMgr->GetCreatureQuestInvolvedRelationMap())
                enders.insert(quest);
            for (auto const& [object, quest] : *sObjectMgr->GetGOQuestInvolvedRelationMap())
                enders.insert(quest);

            // Creatures there only during events that are over for good (the war effort of Ahn'Qiraj, Zalazane's Fall). A holiday's dates are set while the server runs, and world_event 5 is started by scripts: neither says anything.
            std::string const over = "e.end_time <= NOW() AND e.holiday = 0 AND e.world_event <> 5";
            std::unordered_set<uint32> gone;
            if (QueryResult result = WorldDatabase.Query("SELECT CAST(c.id AS UNSIGNED) FROM creature c JOIN game_event_creature g ON g.guid = c.guid AND g.eventEntry > 0 "
                "JOIN game_event e ON e.eventEntry = g.eventEntry AND " + over + " WHERE c.id NOT IN (SELECT c2.id FROM creature c2 LEFT JOIN game_event_creature g2 ON g2.guid = c2.guid "
                "LEFT JOIN game_event e2 ON e2.eventEntry = g2.eventEntry WHERE g2.guid IS NULL OR g2.eventEntry < 0 OR e2.eventEntry IS NULL OR e2.end_time > NOW() OR e2.holiday <> 0 OR e2.world_event = 5) GROUP BY c.id"))
                do
                {
                    gone.insert(uint32(result->Fetch()[0].Get<uint64>()));
                } while (result->NextRow());
            // Quests their givers have only during such an event.
            std::unordered_set<uint32> eventOver;
            if (QueryResult result = WorldDatabase.Query("SELECT CAST(q.quest AS UNSIGNED) FROM game_event_creature_quest q JOIN game_event e ON e.eventEntry = q.eventEntry AND " + over
                + " WHERE q.quest NOT IN (SELECT quest FROM creature_queststarter)"))
                do
                {
                    eventOver.insert(uint32(result->Fetch()[0].Get<uint64>()));
                } while (result->NextRow());

            uint32 const highest = sWorld->getIntConfig(CONFIG_MAX_PLAYER_LEVEL);
            for (Quest const* q : quests)
            {
                uint32 questId = q->GetQuestId();
                Entry& e = sData.entries[questId];
                if (e.unobtainable || dungeonFinder.count(questId))
                    continue;
                auto creatures = creatureGivers.find(questId);
                bool onlyGone = creatures != creatureGivers.end() && !objectGivers.count(questId) && !itemGivers.count(questId)
                    && std::all_of(creatures->second.begin(), creatures->second.end(), [&](uint32 c) { return gone.count(c) != 0; });
                if (e.giverKind == '-' && !handedOut.count(questId))
                    e.unobtainable = NO_GIVER;
                else if (q->GetMinLevel() > highest)
                    e.unobtainable = TOO_HIGH;
                else if (!enders.count(questId))
                    e.unobtainable = NO_ENDER;
                else if (onlyGone || eventOver.count(questId))
                    e.unobtainable = EVENT_OVER;
                else if (!e.spawned && In(GIVER_NEVER_THERE, questId))
                    e.unobtainable = GIVER_AWAY;
                else if (e.giverKind == 'I' && In(ITEM_NEVER_FOUND, questId))
                    e.unobtainable = NO_ITEM;
            }

            auto possible = [](uint32 id)
            {
                auto itr = sData.entries.find(id);
                if (itr != sData.entries.end())
                    return !itr->second.unobtainable;
                Quest const* q = sObjectMgr->GetQuestTemplate(id);
                return q && q->HasFlag(QUEST_FLAGS_TRACKING); // hidden, turned in by scripts
            };
            for (bool changed = true; changed;)
            {
                changed = false;
                for (Quest const* q : quests)
                {
                    Entry& e = sData.entries[q->GetQuestId()];
                    if (e.unobtainable || dungeonFinder.count(q->GetQuestId()))
                        continue;
                    std::vector<int32> const earlier = EarlierOf(q);
                    if (earlier.empty())
                        continue;
                    bool open = std::any_of(earlier.begin(), earlier.end(), [&](int32 before)
                    {
                        uint32 id = uint32(std::abs(before));
                        if (!possible(id))
                            return false;
                        // A negative group asks for all of its quests.
                        int32 group = sObjectMgr->GetQuestTemplate(id)->GetExclusiveGroup();
                        if (before < 0 || group >= 0)
                            return true;
                        auto range = sObjectMgr->mExclusiveQuestGroups.equal_range(group);
                        return std::all_of(range.first, range.second, [&](auto const& other) { return possible(other.second); });
                    });
                    if (open)
                        continue;
                    e.unobtainable = BROKEN_CHAIN;
                    e.brokenBy = uint32(std::abs(earlier.front()));
                    changed = true;
                }
            }
        }
    }

    void Build()
    {
        uint32 start = getMSTime();
        sData = Data();

        // Who hands each quest out.
        std::unordered_map<uint32, std::pair<char, uint32>> giver;
        std::unordered_map<uint32, std::vector<uint32>> creatureGivers; // every creature that gives each
        for (auto const& [creature, quest] : *sObjectMgr->GetCreatureQuestRelationMap())
        {
            giver.emplace(quest, std::make_pair('C', creature));
            creatureGivers[quest].push_back(creature);
        }
        std::unordered_map<uint32, std::vector<uint32>> objectGivers;
        // Tofu: a rotation's quests that aren't on offer today are only in the pool manager's lists.
        for (auto const& [quest, creature] : sPoolMgr->mQuestCreatureRelation)
        {
            giver.emplace(quest, std::make_pair('C', creature));
            creatureGivers[quest].push_back(creature);
        }
        for (auto const& [object, quest] : *sObjectMgr->GetGOQuestRelationMap())
        {
            giver.emplace(quest, std::make_pair('G', object));
            objectGivers[quest].push_back(object);
        }
        for (auto const& [quest, object] : sPoolMgr->mQuestGORelation)
        {
            giver.emplace(quest, std::make_pair('G', object));
            objectGivers[quest].push_back(object);
        }
        // Holiday quests are given out only while their event runs.
        if (QueryResult result = WorldDatabase.Query("SELECT CAST(quest AS UNSIGNED), CAST(id AS UNSIGNED) FROM game_event_creature_quest"))
            do
            {
                Field* f = result->Fetch();
                giver.emplace(uint32(f[0].Get<uint64>()), std::make_pair('C', uint32(f[1].Get<uint64>())));
                creatureGivers[uint32(f[0].Get<uint64>())].push_back(uint32(f[1].Get<uint64>()));
            } while (result->NextRow());
        if (QueryResult result = WorldDatabase.Query("SELECT CAST(quest AS UNSIGNED), CAST(id AS UNSIGNED) FROM game_event_gameobject_quest"))
            do
            {
                Field* f = result->Fetch();
                giver.emplace(uint32(f[0].Get<uint64>()), std::make_pair('G', uint32(f[1].Get<uint64>())));
                objectGivers[uint32(f[0].Get<uint64>())].push_back(uint32(f[1].Get<uint64>()));
            } while (result->NextRow());
        std::unordered_set<uint32> itemGivers;
        for (auto const& [entry, proto] : *sObjectMgr->GetItemTemplateStore())
            if (proto.StartQuest)
            {
                giver.emplace(proto.StartQuest, std::make_pair('I', entry));
                itemGivers.insert(proto.StartQuest);
            }

        // Quests something else hands out: a spell, a SmartAI script, the Dungeon Finder's reward
        // quests, or the quest before them in a chain. handedOut (Tofu): the same without the last, which hands out nothing by itself: the core offers the next quest only from an NPC that starts it too.
        std::unordered_set<uint32> started, handedOut;
        for (uint32 i = 0; i < sSpellMgr->GetSpellInfoStoreSize(); ++i)
            if (SpellInfo const* spell = sSpellMgr->GetSpellInfo(i))
                for (SpellEffectInfo const& eff : spell->Effects)
                    if (eff.Effect == SPELL_EFFECT_QUEST_START && eff.MiscValue > 0)
                        started.insert(uint32(eff.MiscValue));
        if (QueryResult result = WorldDatabase.Query("SELECT CAST(action_param1 AS UNSIGNED) FROM smart_scripts WHERE action_type = 7"))
            do
            {
                started.insert(uint32(result->Fetch()[0].Get<uint64>())); // SMART_ACTION_OFFER_QUEST
            } while (result->NextRow());
        // Tofu: each with the levels it is given at: a random dungeon's row covers the levels from the
        // one after the row before it to its maxLevel, the last row to the dungeon's own highest
        // level (LFGMgr::GetRandomDungeonReward, GetRandomAndSeasonalDungeons).
        std::unordered_map<uint32, DungeonFinderQuest> dungeonFinder;
        if (QueryResult result = WorldDatabase.Query("SELECT CAST(dungeonId AS UNSIGNED), CAST(maxLevel AS UNSIGNED), CAST(firstQuestId AS UNSIGNED), "
            "CAST(otherQuestId AS UNSIGNED) FROM lfg_dungeon_rewards ORDER BY dungeonId, maxLevel"))
        {
            struct Row
            {
                uint32 dungeon, maxLevel, first, other;
            };
            std::vector<Row> rewards;
            do
            {
                Field* f = result->Fetch();
                rewards.push_back({ uint32(f[0].Get<uint64>()), uint32(f[1].Get<uint64>()), uint32(f[2].Get<uint64>()), uint32(f[3].Get<uint64>()) });
            } while (result->NextRow());
            for (std::size_t i = 0; i < rewards.size(); ++i)
            {
                Row const& r = rewards[i];
                LFGDungeonEntry const* dungeon = sLFGDungeonStore.LookupEntry(r.dungeon);
                bool firstRow = i == 0 || rewards[i - 1].dungeon != r.dungeon;
                bool lastRow = i + 1 == rewards.size() || rewards[i + 1].dungeon != r.dungeon;
                DungeonFinderQuest d;
                d.low = firstRow ? (dungeon ? dungeon->MinLevel : 1) : rewards[i - 1].maxLevel + 1;
                d.high = lastRow && dungeon ? dungeon->MaxLevel : r.maxLevel;
                d.name = dungeon && dungeon->Name[0] ? dungeon->Name[0] : "Random Dungeon";
                d.expansion = dungeon ? dungeon->ExpansionLevel : 0;
                d.random = r.other != 0;
                for (uint32 quest : { r.first, r.other })
                {
                    if (!quest)
                        continue;
                    d.again = quest == r.other;
                    dungeonFinder.emplace(quest, d);
                    started.insert(quest);
                }
            }
        }
        handedOut = started;
        for (auto const& [id, quest] : sObjectMgr->GetQuestTemplates())
            if (quest->GetNextQuestInChain())
                started.insert(quest->GetNextQuestInChain());

        // The highest mod-individual-progression state a quest's own conditions ask for.
        std::unordered_map<uint32, uint8> conditionEra;
        if (GetConfig().progressionEnabled && GetConfig().eraLocks)
            if (QueryResult result = WorldDatabase.Query("SELECT CAST(SourceEntry AS UNSIGNED), CAST(ConditionValue1 AS UNSIGNED) "
                "FROM conditions WHERE SourceTypeOrReferenceId = {} AND ConditionTypeOrReference = {} AND NegativeCondition = 0 "
                "AND ConditionValue1 BETWEEN {} AND {}", uint32(CONDITION_SOURCE_TYPE_QUEST_AVAILABLE), uint32(CONDITION_QUESTREWARDED),
                IP_QUEST_BASE + 1, IP_QUEST_BASE + IP_STATE_MAX))
                do
                {
                    Field* f = result->Fetch();
                    uint8 state = uint8(f[1].Get<uint64>() - IP_QUEST_BASE);
                    uint8& era = conditionEra[uint32(f[0].Get<uint64>())];
                    era = std::max(era, state);
                } while (result->NextRow());

        // Tofu: and the lowest one that closes them (NOT rewarded: mod-individual-progression's quests of an era that ends).
        std::unordered_map<uint32, uint8> conditionEnd;
        if (GetConfig().progressionEnabled && GetConfig().eraLocks)
            if (QueryResult result = WorldDatabase.Query("SELECT CAST(SourceEntry AS UNSIGNED), CAST(MIN(ConditionValue1) AS UNSIGNED) "
                "FROM conditions WHERE SourceTypeOrReferenceId = {} AND ConditionTypeOrReference = {} AND NegativeCondition = 1 "
                "AND ConditionValue1 BETWEEN {} AND {} GROUP BY SourceEntry", uint32(CONDITION_SOURCE_TYPE_QUEST_AVAILABLE),
                uint32(CONDITION_QUESTREWARDED), IP_QUEST_BASE + 1, IP_QUEST_BASE + IP_STATE_MAX))
                do
                {
                    Field* f = result->Fetch();
                    conditionEnd[uint32(f[0].Get<uint64>())] = uint8(f[1].Get<uint64>() - IP_QUEST_BASE);
                } while (result->NextRow());

        // The quests, and where their givers stand. leftOut (Tofu): why a quest isn't listed, for the audit file.
        std::map<uint32, char const*> leftOut;
        std::vector<Quest const*> quests;
        std::unordered_map<uint32, Spot> creatureSpots, objectSpots;
        std::unordered_set<std::string> titles; // Tofu: the titles of the listed ones
        std::map<uint32, uint8> nobody;         // Tofu: left out only because nobody can get it: listed under Unobtainable when no listed quest has its title
        auto addQuest = [&](uint32 questId, Quest const* quest)
        {
            auto g = giver.find(questId);
            quests.push_back(quest);
            Entry& e = sData.entries[questId];
            e.maxLevel = uint8(std::min<uint32>(quest->GetMaxLevel(), 255));
            if (auto d = dungeonFinder.find(questId); d != dungeonFinder.end())
            {
                DungeonFinderQuest const& f = d->second;
                e.minLevel = uint8(f.low);
                e.maxLevel = f.high >= sWorld->getIntConfig(CONFIG_MAX_PLAYER_LEVEL) ? 0 : uint8(f.high);
                e.era = f.expansion >= 2 ? 13 : f.expansion == 1 ? 8 : 0;
                e.shownTitle = f.name;
                if (f.random)
                    e.shownTitle += Acore::StringFormat(" ({}-{}): {}", f.low, f.high, f.again ? "another run" : "first of the day");
            }
            e.title = Lower(e.shownTitle.empty() ? quest->GetTitle() : e.shownTitle);
            if (g == giver.end())
                return;
            e.giverKind = g->second.first;
            e.giverEntry = g->second.second;
            for (uint32 object : objectGivers[questId])
                objectSpots.emplace(object, Spot());
            if (e.giverKind == 'C')
            {
                creatureSpots.emplace(e.giverEntry, Spot());
                if (CreatureTemplate const* t = sObjectMgr->GetCreatureTemplate(e.giverEntry))
                {
                    e.giver = t->Name;
                    e.giverFaction = t->faction;
                }
                for (uint32 other : creatureGivers[questId])
                {
                    CreatureTemplate const* t = sObjectMgr->GetCreatureTemplate(other);
                    if (other == e.giverEntry || !t || std::any_of(e.others.begin(), e.others.end(),
                        [other](GiverOption const& g) { return g.entry == other; }))
                        continue;
                    creatureSpots.emplace(other, Spot());
                    e.others.push_back({ 'C', other, t->Name, Spot(), t->faction });
                }
            }
            else if (e.giverKind == 'G')
            {
                if (GameObjectTemplate const* t = sObjectMgr->GetGameObjectTemplate(e.giverEntry))
                    e.giver = t->name;
            }
            else if (ItemTemplate const* t = sObjectMgr->GetItemTemplate(e.giverEntry))
                e.giver = t->Name1;
        };
        for (auto const& [questId, quest] : sObjectMgr->GetQuestTemplates())
        {
            char const* why = nullptr;
            uint8 reason = CAN_BE_DONE;
            if (quest->HasFlag(QUEST_FLAGS_TRACKING))
                why = "hidden tracking quest";
            else if (DisableMgr::IsDisabledFor(DISABLE_TYPE_QUEST, questId, nullptr) && !dungeonFinder.count(questId)) // the Dungeon Finder pays a disabled one all the same
            {
                why = "disabled";
                reason = DISABLED;
            }
            else if (IsInternalTitle(quest->GetTitle()))
                why = "unused or untitled";
            else if (!giver.count(questId) && !started.count(questId) && questId != A_FEW_GOOD_GNOMES)
            {
                why = "nothing starts it";
                reason = NO_GIVER;
            }
            if (!why)
            {
                titles.insert(quest->GetTitle());
                addQuest(questId, quest);
                continue;
            }
            leftOut[questId] = why;
            if (reason && IsReadableTitle(quest->GetTitle()))
                nobody[questId] = reason;
        }
        for (auto const& [questId, reason] : nobody)
        {
            Quest const* quest = sObjectMgr->GetQuestTemplate(questId);
            if (titles.count(quest->GetTitle()))
                continue; // another version of it is listed
            leftOut.erase(questId);
            addQuest(questId, quest);
            sData.entries[questId].unobtainable = reason;
        }
        ChooseSpots(sObjectMgr->GetAllCreatureData(), creatureSpots, [](uint32 entry)
        {
            CreatureTemplate const* t = sObjectMgr->GetCreatureTemplate(entry);
            return t ? t->ScriptID : 0u;
        });
        ChooseSpots(sObjectMgr->GetAllGOData(), objectSpots, [](uint32 entry)
        {
            GameObjectTemplate const* t = sObjectMgr->GetGameObjectTemplate(entry);
            return t ? t->ScriptId : 0u;
        });

        // Tofu: a quest whose first giver has no spawn takes another that has; with none it stays listed
        // (a script may bring its giver, as with Brann Bronzebeard's in the Storm Peaks).
        for (Quest const* q : quests)
        {
            Entry& e = sData.entries[q->GetQuestId()];
            if (e.giverKind == 'G')
                for (uint32 object : objectGivers[q->GetQuestId()])
                    if (!objectSpots[e.giverEntry].placed && objectSpots[object].placed)
                    {
                        e.giverEntry = object;
                        if (GameObjectTemplate const* t = sObjectMgr->GetGameObjectTemplate(object))
                            e.giver = t->name;
                    }
            if (e.giverKind != 'C')
            {
                e.spawned = e.giverKind != 'G' || objectSpots[e.giverEntry].placed;
                continue;
            }
            auto there = [&](uint32 entry) { return creatureSpots[entry].placed || Index::IsSummonable(entry); };
            if (there(e.giverEntry))
                continue;
            auto other = std::find_if(e.others.begin(), e.others.end(), [&](GiverOption const& g) { return there(g.entry); });
            if (other != e.others.end())
            {
                std::swap(e.giverEntry, other->entry);
                std::swap(e.giver, other->name);
                std::swap(e.giverFaction, other->faction);
                continue;
            }
            for (uint32 object : objectGivers[q->GetQuestId()])
                if (objectSpots[object].placed)
                {
                    e.giverKind = 'G';
                    e.giverEntry = object;
                    GameObjectTemplate const* t = sObjectMgr->GetGameObjectTemplate(object);
                    e.giver = t ? t->name : "";
                    e.others.clear();
                    break;
                }
            e.spawned = e.giverKind == 'G';
        }

        // Tofu: who can do each: its races, its class, and else the faction all its givers belong to.
        for (Quest const* q : quests)
        {
            uint32 questId = q->GetQuestId();
            Entry& e = sData.entries[questId];
            e.classes = q->GetRequiredClasses() & CLASSMASK_ALL_PLAYABLE;
            if (e.classes == CLASSMASK_ALL_PLAYABLE)
                e.classes = 0;
            if (!e.classes && q->GetZoneOrSort() < 0)
                if (uint8 cls = ClassByQuestSort(-q->GetZoneOrSort()))
                    e.classes = 1u << (cls - 1);
            if (uint32 races = q->GetAllowableRaces() & (RACES_ALLIANCE | RACES_HORDE))
            {
                if (!(races & RACES_HORDE))
                    e.team = TEAM_ALLIANCE;
                else if (!(races & RACES_ALLIANCE))
                    e.team = TEAM_HORDE;
                if (races != RACES_ALLIANCE && races != RACES_HORDE && races != (RACES_ALLIANCE | RACES_HORDE))
                    e.races = races;
            }
            else if (questId == A_FEW_GOOD_GNOMES)
                e.team = TEAM_ALLIANCE;
            else if (e.giverKind == 'C' && objectGivers[questId].empty() && !itemGivers.count(questId))
            {
                int8 team = TeamOfFaction(e.giverFaction);
                for (GiverOption const& g : e.others)
                    if ((creatureSpots[g.entry].placed || Index::IsSummonable(g.entry)) && TeamOfFaction(g.faction) != team)
                        team = -1;
                e.team = team;
            }
        }

        OneFaction(quests);
        FindUnobtainable(quests, dungeonFinder, handedOut, creatureGivers, objectGivers, itemGivers);

        // Headings, and each quest's era.
        for (Quest const* q : quests)
        {
            Entry& e = sData.entries[q->GetQuestId()];
            if (e.giverKind == 'C')
                e.spot = creatureSpots[e.giverEntry];
            else if (e.giverKind == 'G')
                e.spot = objectSpots[e.giverEntry];
            for (GiverOption& g : e.others)
                g.spot = creatureSpots[g.entry];
            // A creature that's never spawned (nor summoned) gives nothing.
            e.others.erase(std::remove_if(e.others.begin(), e.others.end(), [](GiverOption const& g)
            {
                return !g.spot.placed && !Index::IsSummonable(g.entry);
            }), e.others.end());

            AreaTableEntry const* zone = nullptr;
            int32 sort = q->GetZoneOrSort();
            if (sort > 0)
                zone = TopZone(uint32(sort));
            else if (sort == 0 && e.spot.placed && e.spot.zone)
                zone = TopZone(e.spot.zone);

            // A quest the dungeon journal lists under an instance is under that instance here too
            // (Gnomeregan's quests are sorted under its subzone of Dun Morogh), unless it is a
            // class, profession or event quest.
            uint32 instanceMap = sort >= 0 ? Index::QuestMap(q->GetQuestId()) : 0;

            Heading* h;
            if (e.unobtainable)
            {
                h = &HeadingFor(UNOBTAINABLE);
                h->group = 'X';
                h->name = "Unobtainable";
            }
            else if (dungeonFinder.count(q->GetQuestId()))
            {
                h = &HeadingFor(DUNGEON_FINDER);
                h->group = 'D';
                h->name = "Dungeon Finder";
            }
            else if (instanceMap && !(zone && zone->mapid == instanceMap))
                h = &InstanceHeading(instanceMap);
            else if (zone)
                h = &ZoneHeading(zone);
            else if (sort < 0)
                h = &SortHeading(uint32(-sort));
            else if (sort == 0 && e.spot.placed && !e.spot.zone)
                h = &InstanceHeading(e.spot.map);
            else
                h = &HeadingFor(OTHER);
            e.heading = h->id;
            h->quests.push_back(q->GetQuestId());

            uint8 era = std::max({ h->era, e.spot.eraMin, e.era });
            // It goes away when the last of its givers does.
            e.eraEnd = itemGivers.count(q->GetQuestId()) ? 255 : e.spot.eraEnd;
            for (GiverOption const& g : e.others)
                e.eraEnd = std::max(e.eraEnd, g.spot.eraEnd);
            for (uint32 object : objectGivers[q->GetQuestId()])
                if (objectSpots[object].placed)
                    e.eraEnd = std::max(e.eraEnd, objectSpots[object].eraEnd);
            if (auto itr = conditionEnd.find(q->GetQuestId()); itr != conditionEnd.end())
                e.eraEnd = std::min(e.eraEnd, itr->second);
            if (e.spot.placed)
                era = std::max(era, Collections::ZoneEra(e.spot.map, e.spot.zone));
            if (auto itr = conditionEra.find(q->GetQuestId()); itr != conditionEra.end())
                era = std::max(era, itr->second);
            e.era = era;
        }
        if (Heading* other = sData.byId.count(OTHER) ? &sData.headings[sData.byId[OTHER]] : nullptr)
            other->name = "Miscellaneous";

        // Quests with neither zone nor sort given inside an instance, and the dungeon journal's
        // quests of an instance, join the instance's own heading, when its other quests made one.
        for (Heading& h : sData.headings)
        {
            if (h.id < INSTANCE_BASE || h.id == DUNGEON_FINDER || h.id == UNOBTAINABLE || h.quests.empty())
                continue;
            for (Heading& zone : sData.headings)
            {
                if (!zone.zone || zone.map != h.map)
                    continue;
                for (uint32 questId : h.quests)
                    sData.entries[questId].heading = zone.id;
                zone.quests.insert(zone.quests.end(), h.quests.begin(), h.quests.end());
                h.quests.clear();
                break;
            }
        }
        sData.headings.erase(std::remove_if(sData.headings.begin(), sData.headings.end(),
            [](Heading const& h) { return h.quests.empty(); }), sData.headings.end());

        // Chains: how many quests come before each, and the quest that starts it, so a heading
        // lists a chain's quests one after another, in the order they're done.
        std::unordered_map<uint32, std::pair<uint32, uint8>> chain; // quest -> (first quest, step)
        for (Quest const* q : quests)
        {
            uint32 root = q->GetQuestId();
            uint8 step = 0;
            std::unordered_set<uint32> seen{ root };
            while (step < 60)
            {
                Quest const* cur = sObjectMgr->GetQuestTemplate(root);
                uint32 parent = cur ? ParentOf(cur) : 0;
                if (!parent || !seen.insert(parent).second || !sObjectMgr->GetQuestTemplate(parent))
                    break;
                root = parent;
                ++step;
            }
            chain[q->GetQuestId()] = { root, step };
            sData.entries[q->GetQuestId()].step = step;
        }
        // Versions of one quest: the same name at the same step of a chain under one heading, when no character can do two of them. Same-named quests one character can do side by side (every inn's Candy Bucket) stay apart.
        for (Heading const& h : sData.headings)
        {
            std::map<std::pair<std::string, uint8>, std::vector<uint32>> byName;
            for (uint32 questId : h.quests)
                if (Quest const* q = sObjectMgr->GetQuestTemplate(questId))
                    byName[{ q->GetTitle(), chain[questId].second }].push_back(questId);
            for (auto& [key, ids] : byName)
            {
                if (ids.size() < 2)
                    continue;
                std::sort(ids.begin(), ids.end());
                std::vector<std::vector<uint32>> versions;
                for (uint32 questId : ids)
                {
                    auto group = std::find_if(versions.begin(), versions.end(), [questId](std::vector<uint32> const& v)
                    {
                        return std::all_of(v.begin(), v.end(), [questId](uint32 other) { return EitherOr(questId, other); });
                    });
                    if (group != versions.end())
                        group->push_back(questId);
                    else
                        versions.push_back({ questId });
                }
                for (std::vector<uint32> const& v : versions)
                {
                    if (v.size() < 2)
                        continue;
                    for (uint32 questId : v)
                        sData.entries[questId].twin = v.front();
                    sData.twins[v.front()] = v;
                }
            }
        }

        std::unordered_map<uint32, uint8> chainSteps; // first quest -> quests in its longest line
        for (auto const& [questId, c] : chain)
        {
            uint8& steps = chainSteps[c.first];
            steps = std::max(steps, uint8(c.second + 1));
        }
        for (auto const& [questId, c] : chain)
        {
            Entry& e = sData.entries[questId];
            e.first = c.first;
            e.steps = chainSteps[c.first];
        }

        // Tofu: a name for each chain of two or more quests: the title that two or more of its
        // quests share once their part markers are cut (the most such quests, then the earliest
        // step), else its first quest's title. 3.3.5a has no quest line names of its own.
        {
            struct Stem
            {
                std::unordered_set<std::string> titles;
                uint8 step = 255;
            };
            std::unordered_map<uint32, std::map<std::string, Stem>> stems;
            for (auto const& [questId, c] : chain)
            {
                if (chainSteps[c.first] < 2)
                    continue;
                Quest const* q = sObjectMgr->GetQuestTemplate(questId);
                if (!q)
                    continue;
                std::string stem = ChainStem(q->GetTitle());
                if (stem.empty())
                    continue;
                Stem& s = stems[c.first][stem];
                s.titles.insert(q->GetTitle());
                s.step = std::min(s.step, c.second);
            }
            for (auto const& [root, steps] : chainSteps)
            {
                if (steps < 2)
                    continue;
                Quest const* first = sObjectMgr->GetQuestTemplate(root);
                if (!first)
                    continue;
                std::string name = first->GetTitle();
                std::size_t bestCount = 1;
                uint8 bestStep = 255;
                if (auto itr = stems.find(root); itr != stems.end())
                    for (auto const& [stem, s] : itr->second)
                        if (s.titles.size() > bestCount || (s.titles.size() == bestCount && bestCount > 1 && s.step < bestStep))
                        {
                            name = stem;
                            bestCount = s.titles.size();
                            bestStep = s.step;
                        }
                sData.chainNames[root] = name;
            }
        }

        auto levelOf = [](Quest const* q) { return uint32(q->GetQuestLevel() > 0 ? q->GetQuestLevel() : q->GetMinLevel()); };
        auto key = [&](uint32 id)
        {
            Quest const* q = sObjectMgr->GetQuestTemplate(id);
            auto [rootId, step] = chain[id];
            Quest const* root = sObjectMgr->GetQuestTemplate(rootId);
            return std::make_tuple(root->GetMinLevel(), levelOf(root), rootId, step, levelOf(q), id);
        };
        BuildZones();
        for (std::vector<Heading>* headings : { &sData.headings, &sData.zones })
        {
            for (Heading& h : *headings)
            {
                std::sort(h.quests.begin(), h.quests.end(), [&](uint32 a, uint32 b) { return key(a) < key(b); });
                SetLevels(h);
            }
            SortHeadings(*headings);
        }
        sData.byId.clear();
        for (std::size_t i = 0; i < sData.headings.size(); ++i)
            sData.byId[sData.headings[i].id] = i;
        for (std::size_t i = 0; i < sData.zones.size(); ++i)
            sData.zoneById[sData.zones[i].id] = i;

        WriteAudit(leftOut);
        LOG_INFO("server.loading", ">> mod-forever-journal: {} quests under {} headings ({} left out, see journal_quest_audit.tsv) in {} ms",
            quests.size(), sData.headings.size(), leftOut.size(), GetMSTimeDiffToNow(start));
    }

    std::vector<uint32> OfZone(uint32 zoneId, uint8 team, uint8& era)
    {
        std::vector<uint32> out;
        era = 0;
        auto itr = sData.zoneById.find(zoneId);
        if (itr == sData.zoneById.end())
            return out;
        for (uint32 questId : sData.zones[itr->second].quests)
        {
            auto entry = sData.entries.find(questId);
            if (entry == sData.entries.end() || (entry->second.team != -1 && entry->second.team != int8(team)))
                continue;
            out.push_back(questId);
            era = std::max(era, entry->second.era);
        }
        return out;
    }

    uint32 ShownVersion(Player* player, uint32 questId)
    {
        auto itr = sData.entries.find(questId);
        if (itr == sData.entries.end() || !itr->second.twin)
            return questId;
        uint32 best = 0;
        uint8 bestRank = 255;
        for (uint32 id : sData.twins[itr->second.twin])
        {
            Quest const* q = sObjectMgr->GetQuestTemplate(id);
            if (!q || !CanSee(player, q))
                continue;
            Entry const& e = sData.entries[id];
            // Tofu: a game master sees every version, the ones they could do themselves first.
            uint8 rank = StateRank(StateOf(player, q, e)) + (Mine(player, q) ? 0 : 100);
            if (rank < bestRank)
            {
                best = id;
                bestRank = rank;
            }
        }
        return best ? best : questId;
    }

    void AppendRows(Player* player, Quest const* q, char giverKind, uint32 giverEntry, std::string_view giver,
        std::string_view where, std::vector<std::string>& rows)
    {
        Look look;
        look.player = player;
        AppendRowsIn(look, q, giverKind, giverEntry, giver, where, rows);
    }

    // Tofu: JournalTofuSpawnEras.h.
    std::pair<uint8, uint8> SpawnEras(uint32 scriptId)
    {
        return EraWindow(scriptId);
    }

    namespace
    {
    void AppendBreadcrumbRows(Look const& look, Quest const* q, std::vector<std::string>& rows);

    // Tofu: the V row (the file's header).
    std::string LimitsRow(Look const& look, Quest const* q, Entry const& e, uint32 bits, uint32 area)
    {
        uint32 questId = q->GetQuestId();
        uint32 type = q->GetType();
        if (q->IsDFQuest() && e.heading == DUNGEON_FINDER)
            type = e.shownTitle.find("another run") != std::string::npos ? 1002 : e.shownTitle.find("first of the day") != std::string::npos ? 1001 : 1003;
        if (auto h = sData.byId.find(e.heading); h != sData.byId.end() && sData.headings[h->second].group == 'W')
            bits |= BIT_WORLD_EVENT;
        std::string by = "-";
        std::size_t count = 0;
        if (look.snapshot)
        {
            std::vector<Account::Done> who = look.snapshot->Who(Account::KIND_QUEST, questId, look.view);
            count = who.size();
            if (!who.empty())
                if (Account::Character const* c = look.snapshot->Find(who.front().guid))
                    by = c->name;
        }
        return Acore::StringFormat("V,{},{},{},{},{},{},{},{},{},{},{},{}", questId, e.team == TEAM_ALLIANCE ? 'A' : e.team == TEAM_HORDE ? 'H' : '-',
            e.races, e.classes, e.eraEnd < 255 ? uint32(e.eraEnd) : 0, uint32(e.maxLevel), type, bits, Escape(by, 20), count, area, uint32(e.unobtainable));
    }

    void AppendRowsIn(Look const& look, Quest const* q, char giverKind, uint32 giverEntry, std::string_view giver,
        std::string_view where, std::vector<std::string>& rows)
    {
        Player* player = look.player;
        uint32 questId = q->GetQuestId();
        auto known = sData.entries.find(questId);
        Entry const& e = known != sData.entries.end() ? known->second : NO_ENTRY;
        uint8 era = e.era;
        uint8 step = e.step;
        uint32 first = e.first;
        uint8 steps = e.steps;
        uint32 group = first; // Tofu: the chain's first quest at startup, the same for every player
        uint32 bits = 0;
        QuestState state = StateIn(look, q, e, bits);

        uint32 flags = 0;
        if (q->IsDaily())
            flags |= 1;
        if (q->IsWeekly())
            flags |= 2;
        if (q->IsRepeatable())
            flags |= 4;
        switch (q->GetType())
        {
            case QUEST_TYPE_ELITE:
            case QUEST_TYPE_DUNGEON:
                flags |= 8;
                break;
            case QUEST_TYPE_HEROIC:
                flags |= 8 | 16;
                break;
            case QUEST_TYPE_RAID:
            case QUEST_TYPE_RAID_10:
            case QUEST_TYPE_RAID_25:
                flags |= 32;
                break;
            default:
                break;
        }
        if (q->GetRequiredClasses() || (q->GetZoneOrSort() < 0 && ClassByQuestSort(-q->GetZoneOrSort())))
            flags |= 64;
        // Tofu: a repeatable the player has turned in before ("done before").
        if (q->IsRepeatable() && DoneIn(look, questId))
            flags |= 128;

        uint32 xp = 0;
        int64 money = q->GetRewOrReqMoney(player->GetLevel());
        if (player->GetLevel() < sWorld->getIntConfig(CONFIG_MAX_PLAYER_LEVEL))
        {
            xp = player->CalculateQuestRewardXP(q);
            sScriptMgr->OnPlayerQuestComputeXP(player, q, xp);
        }
        else
            money += q->GetRewMoneyMaxLevel();

        rows.push_back(Acore::StringFormat("Q,{},{},{},{},{},{},{},{},{},{},{},{},{},{}", questId, uint32(state),
            q->GetQuestLevel() > 0 ? q->GetQuestLevel() : 0, std::max<uint32>(q->GetMinLevel(), e.minLevel), flags, xp, money > 0 ? money : 0,
            giverKind, giverEntry, Escape(TitleOf(q), 60), Escape(giver, 30), Escape(where, 30), uint32(step), uint32(era)));
        rows.push_back(Acore::StringFormat("R,{},{},{}", questId,
            Index::ItemList(q->RewardItemId, q->RewardItemIdCount, QUEST_REWARDS_COUNT),
            Index::ItemList(q->RewardChoiceItemId, q->RewardChoiceItemCount, QUEST_REWARD_CHOICES_COUNT)));

        // Tofu: the subzone of the giver the player is shown, named once per answer.
        uint32 area = 0;
        if (GiverOption g = PickGiver(player, e); g.spot.placed && g.spot.area)
        {
            area = g.spot.area;
            if (look.named.insert(area).second)
                rows.push_back(Acore::StringFormat("H,{},{}", area, Escape(Index::AreaName(area), 40)));
        }
        rows.push_back(LimitsRow(look, q, e, bits, area));

        // Where its chain starts for the player: the first quest, who gives it and where.
        if (steps > 1)
            first = FirstFor(player, questId);
        Quest const* firstQuest = steps > 1 ? sObjectMgr->GetQuestTemplate(first) : nullptr;
        if (firstQuest)
        {
            char kind = '-';
            std::string giverOfFirst, whereOfFirst;
            if (auto itr = sData.entries.find(first); itr != sData.entries.end())
            {
                GiverOption g = PickGiver(player, itr->second);
                kind = g.kind;
                giverOfFirst = g.name;
                whereOfFirst = WhereOf(g.spot, nullptr);
            }
            rows.push_back(Acore::StringFormat("S,{},{},{},{},{},{},{},{}", questId, first, uint32(steps), kind,
                Escape(TitleOf(firstQuest), 60), Escape(giverOfFirst, 30), Escape(whereOfFirst, 30), group));
            // Tofu: the chain's name, once per answer.
            if (auto name = sData.chainNames.find(group); name != sData.chainNames.end())
            {
                std::string prefix = Acore::StringFormat("N,{},", group);
                if (std::none_of(rows.begin(), rows.end(), [&](std::string const& r) { return r.rfind(prefix, 0) == 0; }))
                    rows.push_back(prefix + Escape(name->second, 60));
            }
        }

        AppendBreadcrumbRows(look, q, rows);
    }

    // Tofu: the T row of a breadcrumb (the quest it leads to), and up to MAX_BREADCRUMB_ROWS B rows:
    // the breadcrumbs the view lists that lead into this quest or an earlier quest of its chain,
    // the nearest step first, one version each.
    void AppendBreadcrumbRows(Look const& look, Quest const* q, std::vector<std::string>& rows)
    {
        Player* player = look.player;
        uint32 questId = q->GetQuestId();
        if (uint32 target = q->GetBreadcrumbForQuestId())
            if (Quest const* to = sObjectMgr->GetQuestTemplate(target))
                rows.push_back(Acore::StringFormat("T,{},{},{}", questId, target, Escape(to->GetTitle(), 60)));

        std::size_t sent = 0;
        std::unordered_set<uint32> shown;
        for (uint32 into : ChainFor(player, questId))
        {
            std::vector<uint32> const* breadcrumbs = sObjectMgr->GetBreadcrumbsForQuest(into);
            if (!breadcrumbs)
                continue;
            for (uint32 id : *breadcrumbs)
            {
                if (sent >= MAX_BREADCRUMB_ROWS)
                    return;
                Quest const* b = sObjectMgr->GetQuestTemplate(id);
                auto itr = sData.entries.find(id);
                if (!b || itr == sData.entries.end() || !Lists(look, b, itr->second))
                    continue;
                if ((look.Own() && ShownVersion(player, id) != id) || !shown.insert(id).second)
                    continue;
                Entry const& e = itr->second;
                uint32 bits = 0;
                GiverOption g = PickGiver(player, e);
                rows.push_back(Acore::StringFormat("B,{},{},{},{},{},{},{},{}", questId, id,
                    uint32(StateIn(look, b, e, bits)), g.kind, Escape(TitleOf(b), 60), Escape(g.name, 30),
                    Escape(WhereOf(g.spot, nullptr), 30), into));
                ++sent;
            }
        }
    }

    // Tofu: reads the view and the order from a request (their places in args), and calls answer with
    // them: at once for the character's own view, else when the account's quests are read.
    void Answer(Player* player, std::vector<std::string_view> const& args, std::size_t at, std::function<void(Look const&)> answer)
    {
        Look look;
        look.player = player;
        if (args.size() > at && !args[at].empty())
            look.view = Account::ViewFromLetter(args[at].front(), Account::View::CHARACTER);
        look.byZone = args.size() > at + 1 && !args[at + 1].empty() && args[at + 1].front() == 'Z';
        if (look.Own())
        {
            answer(look);
            return;
        }
        Account::Load(player, { { Account::KIND_QUEST, {} } }, [look, answer = std::move(answer)](Player* viewer, Account::Snapshot const& snapshot) mutable
        {
            if (!viewer)
                return;
            look.player = viewer;
            look.snapshot = &snapshot;
            answer(look);
        });
    }

    // How many quests of a heading a view lists, counts, and has done. In the character's own view a
    // choice (ChoiceOf) and a quest with versions count once; in the whole account's, a quest both factions can do counts once for each.
    struct HeadingCount
    {
        uint32 total = 0;
        uint32 countable = 0;
        uint32 done = 0;
    };

    // The quest a choice counts as for the player, wherever its others are listed: the one turned in, else the first they can do.
    uint32 PickOf(Player* player, int32 choice)
    {
        uint32 first = 0;
        auto range = sObjectMgr->mExclusiveQuestGroups.equal_range(choice);
        for (auto itr = range.first; itr != range.second; ++itr)
        {
            uint32 id = itr->second;
            Quest const* q = sObjectMgr->GetQuestTemplate(id);
            auto entry = sData.entries.find(id);
            if (!q || entry == sData.entries.end() || entry->second.unobtainable || !Mine(player, q))
                continue;
            if (player->IsQuestRewarded(id))
                return id;
            if (!first || id < first)
                first = id;
        }
        return first;
    }

    HeadingCount CountHeading(Look const& look, Heading const& h)
    {
        HeadingCount c;
        std::unordered_map<uint32, uint32> shown; // a version group's shown quest, worked out once
        std::unordered_map<int32, uint32> picks;  // a choice's counted quest, the same
        for (uint32 questId : h.quests)
        {
            Quest const* q = sObjectMgr->GetQuestTemplate(questId);
            Entry const& e = sData.entries[questId];
            if (!q || !Lists(look, q, e))
                continue;
            bool done = DoneIn(look, questId);
            if (look.Own())
            {
                bool row = true;
                if (e.twin)
                {
                    auto [itr, inserted] = shown.emplace(e.twin, 0);
                    if (inserted)
                        itr->second = ShownVersion(look.player, questId);
                    row = itr->second == questId;
                }
                if (row)
                    ++c.total;
                if (e.unobtainable)
                    continue;
                if (int32 choice = ChoiceOf(q))
                {
                    auto [itr, inserted] = picks.emplace(choice, 0);
                    if (inserted)
                        itr->second = PickOf(look.player, choice);
                    if (itr->second != questId)
                        continue;
                }
                else if (!row)
                    continue;
                else if (e.twin)
                    for (uint32 version : sData.twins[e.twin])
                        done = done || look.player->IsQuestRewarded(version);
            }
            else
                ++c.total;
            if (e.unobtainable)
                continue;
            if (CountsTwice(look, e))
            {
                c.countable += 2;
                c.done += (DoneBy(look, questId, Account::View::ALLIANCE) ? 1 : 0) + (DoneBy(look, questId, Account::View::HORDE) ? 1 : 0);
                continue;
            }
            ++c.countable;
            if (done)
                ++c.done;
        }
        return c;
    }

    void SendCategories(Look const& look, std::string const& req)
    {
        std::vector<std::string> rows;
        for (Heading const& h : look.Headings())
            if (HeadingCount c = CountHeading(look, h); c.total)
                rows.push_back(Acore::StringFormat("G,{},{},{},{},{},{},{},{},{},{}", h.group, h.id, c.total, c.countable, c.done,
                    uint32(h.era), uint32(h.low), uint32(h.high), Escape(h.name, 40), h.territory));

        // The heading of where the player is: their zone, or the instance they're in (by zone: its entrance's zone).
        Player* player = look.player;
        uint32 here = OTHER;
        if (AreaTableEntry const* zone = TopZone(player->GetZoneId()); zone && look.Find(zone->ID))
            here = zone->ID;
        else if (look.Find(INSTANCE_BASE + player->GetMapId()))
            here = INSTANCE_BASE + player->GetMapId();
        else if (auto entrance = sData.entrances.find(player->GetMapId()); look.byZone && entrance != sData.entrances.end() && look.Find(entrance->second))
            here = entrance->second;

        Send(player, "GR:" + req + ":" + std::to_string(rows.size()) + ":" + std::to_string(here));
        SendRows(player, "GD:" + req, rows);
        Send(player, "GE:" + req);
    }

    // Whether a view has a row for a quest: the character's own shows one version of it.
    bool ShowsRow(Look const& look, Quest const* q, Entry const& e)
    {
        return q && Lists(look, q, e) && (!look.Own() || ShownVersion(look.player, q->GetQuestId()) == q->GetQuestId());
    }

    void SendCategory(Look const& look, std::string const& req, uint32 id)
    {
        Heading const* h = look.Find(id);
        if (!h)
        {
            SendError(look.player, req, "bad");
            return;
        }
        std::vector<std::string> rows;
        uint32 count = 0;
        uint32 total = 0;
        for (uint32 questId : h->quests)
        {
            Quest const* q = sObjectMgr->GetQuestTemplate(questId);
            Entry const& e = sData.entries[questId];
            if (!ShowsRow(look, q, e))
                continue;
            if (++total > MAX_HEADING_QUESTS)
                continue;
            AppendEntry(look, q, e, h, rows);
            ++count;
        }
        Send(look.player, "ZR:" + req + ":" + std::to_string(h->id) + ":" + std::to_string(count) + ":" + std::to_string(total));
        SendRows(look.player, "ZD:" + req, rows);
        Send(look.player, "ZE:" + req);
    }

    void SendSearch(Look const& look, std::string const& req, std::string const& text)
    {
        std::vector<std::string> rows;
        uint32 count = 0;
        for (Heading const& h : look.Headings())
            for (uint32 questId : h.quests)
            {
                if (count >= MAX_SEARCH_RESULTS)
                    break;
                Entry const& e = sData.entries[questId];
                if (e.title.find(text) == std::string::npos)
                    continue;
                Quest const* q = sObjectMgr->GetQuestTemplate(questId);
                if (!ShowsRow(look, q, e))
                    continue;
                rows.push_back(Acore::StringFormat("C,{},{}", questId, h.id));
                AppendEntry(look, q, e, &h, rows);
                ++count;
            }
        Send(look.player, "XR:" + req + ":" + std::to_string(count));
        SendRows(look.player, "XD:" + req, rows);
        Send(look.player, "XE:" + req);
    }

    void SendQuest(Look const& look, std::string const& req, uint32 questId)
    {
        std::vector<std::string> rows;
        // Asked for a version that isn't listed: the one that is.
        if (Quest const* asked = sObjectMgr->GetQuestTemplate(questId); asked && look.Own() && Mine(look.player, asked))
            questId = ShownVersion(look.player, questId);
        Quest const* q = sObjectMgr->GetQuestTemplate(questId);
        if (auto itr = sData.entries.find(questId); q && itr != sData.entries.end() && Lists(look, q, itr->second))
            if (Heading const* h = look.Find(look.HeadingOf(itr->second)))
            {
                rows.push_back(Acore::StringFormat("C,{},{}", questId, h->id));
                AppendEntry(look, q, itr->second, h, rows);
            }
        Send(look.player, "IR:" + req + ":" + std::string(rows.empty() ? "0" : "1"));
        SendRows(look.player, "ID:" + req, rows);
        Send(look.player, "IE:" + req);
    }
    }

    void HandleCategories(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        Answer(player, args, 2, [req](Look const& look) { SendCategories(look, req); });
    }

    void HandleCategory(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        uint32 id = 0;
        if (args.size() < 3 || !ParseUInt(args[2], id))
        {
            SendError(player, req, "bad");
            return;
        }
        Answer(player, args, 3, [req, id](Look const& look) { SendCategory(look, req, id); });
    }

    void HandleSearch(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        std::string text = args.size() > 2 ? Lower(args[2]) : std::string();
        if (text.size() < 3)
        {
            SendError(player, req, "bad");
            return;
        }
        Answer(player, args, 3, [req, text](Look const& look) { SendSearch(look, req, text); });
    }

    void HandleQuest(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        uint32 questId = 0;
        if (args.size() < 3 || !ParseUInt(args[2], questId))
        {
            SendError(player, req, "bad");
            return;
        }
        Answer(player, args, 3, [req, questId](Look const& look) { SendQuest(look, req, questId); });
    }

    namespace
    {
    char const* const RANKS[] = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" };

    std::string NameOf(uint32 questId)
    {
        Quest const* q = sObjectMgr->GetQuestTemplate(questId);
        return q ? TitleOf(q) : std::string("another quest");
    }

    // Tofu: why the player can't take a quest now, the core's own tests in its order (Player::CanTakeQuest); empty when they can, or when its state says it all. permanent: they never will.
    std::string WhyNot(Player* player, Quest const* q, Entry const& e, bool& permanent)
    {
        uint32 questId = q->GetQuestId();
        permanent = false;
        QuestState state = StateOf(player, q, e);
        if (state == QSTATE_AVAILABLE || state == QSTATE_ACTIVE || state == QSTATE_COMPLETE || state == QSTATE_DONE || e.unobtainable)
            return "";
        if (state == QSTATE_ERA)
            return Acore::StringFormat("Opens at progression stage {}", uint32(e.era));
        if (state == QSTATE_MISSED)
        {
            permanent = true;
            if (IsMissedBreadcrumb(player, q))
                return "You took " + NameOf(q->GetBreadcrumbForQuestId()) + " first, which it leads to";
            if (uint32 other = TakenInstead(player, q))
                return "You did " + NameOf(other) + " instead; only one of them can be done";
            if (e.maxLevel && player->GetLevel() > e.maxLevel)
                return Acore::StringFormat("Only up to level {}", uint32(e.maxLevel));
            return Acore::StringFormat("It went away at progression stage {}", uint32(e.eraEnd));
        }
        if (!Mine(player, q))
        {
            permanent = true;
            return "Not for this character";
        }
        if (int32 choice = ChoiceOf(q))
        {
            auto range = sObjectMgr->mExclusiveQuestGroups.equal_range(choice);
            for (auto itr = range.first; itr != range.second; ++itr)
                if (itr->second != questId && player->GetQuestStatus(itr->second) != QUEST_STATUS_NONE)
                    return "You have " + NameOf(itr->second) + " instead; only one of them can be done";
        }
        if (!player->SatisfyQuestExclusiveGroup(q, false))
            return "You did another quest of its rotation today";
        if (player->GetLevel() < std::max<uint32>(q->GetMinLevel(), e.minLevel))
            return Acore::StringFormat("Needs level {}", std::max<uint32>(q->GetMinLevel(), e.minLevel));
        if (uint32 skill = q->GetRequiredSkill(); skill && player->GetSkillValue(skill) < q->GetRequiredSkillValue())
        {
            SkillLineEntry const* line = sSkillLineStore.LookupEntry(skill);
            return Acore::StringFormat("Needs {} {}", line ? DbcString(line->name) : std::string("a profession at"), q->GetRequiredSkillValue());
        }
        if (uint32 faction = q->GetRequiredMinRepFaction(); faction && player->GetReputationMgr().GetReputation(faction) < q->GetRequiredMinRepValue())
        {
            FactionEntry const* f = sFactionStore.LookupEntry(faction);
            return Acore::StringFormat("Needs {} with {}", RANKS[std::min<uint32>(ReputationMgr::ReputationToRank(q->GetRequiredMinRepValue()), 7)], f ? DbcString(f->name) : std::string("a faction"));
        }
        if (uint32 faction = q->GetRequiredMaxRepFaction(); faction && player->GetReputationMgr().GetReputation(faction) >= q->GetRequiredMaxRepValue())
        {
            FactionEntry const* f = sFactionStore.LookupEntry(faction);
            return "Your standing with " + (f ? DbcString(f->name) : std::string("a faction")) + " is too high for it";
        }
        if (!player->SatisfyQuestPreviousQuest(q, false))
        {
            // The earlier quest nearest to done: one the player can do rather than another faction's.
            int32 best = 0;
            for (int32 id : EarlierOf(q))
                if (Quest const* before = sObjectMgr->GetQuestTemplate(uint32(std::abs(id))); before && (!best || Mine(player, before)))
                {
                    best = id;
                    if (Mine(player, before) && !player->IsQuestRewarded(uint32(std::abs(id))))
                        break;
                }
            if (best > 0 && player->IsQuestRewarded(uint32(best))) // one of a group that has to be done whole
            {
                auto range = sObjectMgr->mExclusiveQuestGroups.equal_range(sObjectMgr->GetQuestTemplate(uint32(best))->GetExclusiveGroup());
                for (auto itr = range.first; itr != range.second; ++itr)
                    if (!player->IsQuestRewarded(itr->second))
                    {
                        best = int32(itr->second);
                        break;
                    }
            }
            return best < 0 ? "Have " + NameOf(uint32(-best)) + " in your quest log" : "Finish " + (best ? NameOf(uint32(best)) : std::string("an earlier quest")) + " first";
        }
        if (!player->SatisfyQuestTimed(q, false))
            return "Finish your other timed quest first";
        if (!player->SatisfyQuestNextChain(q, false))
            return "You're past this part of the chain";
        if (!player->SatisfyQuestPrevChain(q, false))
            return "Turn in the quest before it first";
        if (!player->SatisfyQuestBreadcrumb(q, false))
            return "Turn in the quest that leads to it first";
        if (!player->SatisfyQuestDay(q, false))
            return "Done for today";
        if (!player->SatisfyQuestWeek(q, false))
            return "Done for this week";
        if (!player->SatisfyQuestMonth(q, false))
            return "Done for this month";
        if (!player->SatisfyQuestSeasonal(q, false))
            return "Done for this year";
        if (RestsToday(questId))
            return "Not on offer today";
        return "Needs something else this server checks";
    }

    // A spot on its zone's map, in tenths of a percent; -1, -1 off it.
    std::pair<int32, int32> OnZoneMap(uint32 zone, float x, float y)
    {
        if (!zone)
            return { -1, -1 };
        float zx = x, zy = y;
        if (zone == 4395) // Dalaran has no box in WorldMapArea.dbc: its streets' is DungeonMap.dbc 27's
        {
            zx = (1052.51f - y) / (1052.51f - 222.495f) * 100.0f;
            zy = (6066.67f - x) / (6066.67f - 5513.33f) * 100.0f;
        }
        else
            Map2ZoneCoordinates(zx, zy, zone);
        if (!(zx >= 0.0f && zx <= 100.0f && zy >= 0.0f && zy <= 100.0f))
            return { -1, -1 };
        return { int32(std::lround(zx * 10.0f)), int32(std::lround(zy * 10.0f)) };
    }

    uint32 ZoneOf(uint32 areaId)
    {
        AreaTableEntry const* zone = areaId ? TopZone(areaId) : nullptr;
        return zone ? zone->ID : 0;
    }

    // The givers with a spot, the one to show first.
    std::vector<GiverOption> GiversOf(Player* player, Entry const& e)
    {
        std::vector<GiverOption> out;
        GiverOption const best = PickGiver(player, e);
        if (best.kind == 'C' || best.kind == 'G')
            out.push_back(best);
        auto add = [&](GiverOption const& g)
        {
            if ((g.kind == 'C' || g.kind == 'G') && g.spot.placed && g.entry != best.entry && out.size() < 6)
                out.push_back(g);
        };
        add({ e.giverKind, e.giverEntry, e.giver, e.spot, e.giverFaction });
        for (GiverOption const& g : e.others)
            add(g);
        return out;
    }

    // QSTI and QSTM (the file's header).
    void HandleSource(Player* player, std::string_view command, std::string const& req, std::vector<std::string_view> const& args)
    {
        uint32 questId = 0;
        if (args.size() < 3 || !ParseUInt(args[2], questId))
        {
            SendError(player, req, "bad");
            return;
        }
        Quest const* q = sObjectMgr->GetQuestTemplate(questId);
        auto itr = sData.entries.find(questId);
        if (!GetConfig().enabled || !q || itr == sData.entries.end())
        {
            SendError(player, req, "unknown");
            return;
        }
        Entry const& e = itr->second;
        std::vector<GiverOption> const givers = GiversOf(player, e);

        if (command == "QSTM")
        {
            uint32 index = 0;
            std::string answer = "none:-";
            if (args.size() > 3 && ParseUInt(args[3], index) && index < givers.size() && givers[index].spot.placed)
            {
                Spot const& spot = givers[index].spot;
                bool const here = player->GetMapId() == spot.map;
                if (here)
                    Index::SendPoi(player, spot.map, spot.x, spot.y, givers[index].name);
                answer = std::string(here ? "ok:" : "far:") + Escape(Index::WhereText(player, spot.map, spot.x, spot.y, spot.zone), 120);
            }
            Send(player, "QSTMR:" + req + ":" + answer);
            Send(player, "QSTME:" + req);
            return;
        }
        if (command != "QSTI")
        {
            SendError(player, req, "unknown");
            return;
        }

        std::vector<std::string> rows;
        for (std::size_t i = 0; i < givers.size(); ++i)
        {
            GiverOption const& g = givers[i];
            uint32 const zone = ZoneOf(g.spot.zone);
            auto [x, y] = g.spot.placed ? OnZoneMap(zone, g.spot.x, g.spot.y) : std::pair<int32, int32>(-1, -1);
            rows.push_back(Acore::StringFormat("G,{},{},{},{},{},{},{},{},{},{},{},{}", i, g.kind, g.entry, g.spot.map, zone, g.spot.area, x, y,
                g.spot.placed && g.spot.map == player->GetMapId() ? 1 : 0, Escape(g.name, 40),
                Escape(g.spot.area && g.spot.area != zone ? Index::AreaName(g.spot.area) : std::string(), 40), Escape(WhereOf(g.spot, nullptr), 40)));
        }
        if (e.giverKind == 'I')
        {
            rows.push_back(Acore::StringFormat("I,{}", e.giverEntry));
            for (Sources::SourceSpot const& s : Sources::Spots(Sources::KIND_ITEM, e.giverEntry))
            {
                uint32 const zone = ZoneOf(s.zone);
                auto [x, y] = OnZoneMap(zone, s.x, s.y);
                rows.push_back(Acore::StringFormat("P,{},{},{},{},{},{}", s.index, s.map, zone, x, y, s.map == player->GetMapId() ? 1 : 0));
            }
        }
        else if (e.heading == DUNGEON_FINDER)
            rows.push_back("D," + Escape("The Dungeon Finder pays it when the dungeon is done", 80));
        else if (e.giverKind == '-' && !e.unobtainable)
            rows.push_back("D," + Escape("Starts by itself during play", 80));
        bool permanent = false;
        if (std::string why = WhyNot(player, q, e, permanent); !why.empty())
            rows.push_back(Acore::StringFormat("Y,{},{}", permanent ? 1 : 0, Escape(why, 150)));
        if (e.unobtainable)
            rows.push_back(Acore::StringFormat("U,{},{}", uint32(e.unobtainable), Escape(WhyUnobtainable(e), 150)));
        Send(player, Acore::StringFormat("QSTIR:{}:{}:{}", req, questId, rows.size()));
        SendRows(player, "QSTID:" + req, rows);
        Send(player, "QSTIE:" + req);
    }
    }

    void RegisterSources()
    {
        // Every item that starts a quest, so that the page can say who drops it.
        Sources::AddProvider([](std::vector<uint32>& items, std::vector<uint32>& /*spells*/)
        {
            for (auto const& [entry, item] : *sObjectMgr->GetItemTemplateStore())
                if (item.StartQuest)
                    items.push_back(entry);
        });
        Journal::RegisterCommand("QST", HandleSource, 1.0f);
    }

    bool GiverOf(uint32 questId, char& kind, uint32& entry, std::string& giver, std::string& where)
    {
        auto itr = sData.entries.find(questId);
        if (itr == sData.entries.end() || itr->second.giverKind == '-' || itr->second.unobtainable == DISABLED)
            return false;
        kind = itr->second.giverKind;
        entry = itr->second.giverEntry;
        giver = itr->second.giver;
        where = WhereOf(itr->second, nullptr);
        return true;
    }

    bool ShowGiver(Player* player, std::string const& req, uint32 questId)
    {
        auto itr = sData.entries.find(questId);
        if (itr == sData.entries.end())
            return false;
        GiverOption g = PickGiver(player, itr->second);
        if (!g.spot.placed)
            return false;
        Index::SendPoi(player, g.spot.map, g.spot.x, g.spot.y, g.name);
        Send(player, "M:" + req + ":ok:" + Escape(Index::WhereText(player, g.spot.map, g.spot.x, g.spot.y, g.spot.zone), 120));
        return true;
    }

    bool Visible(Player* player, Quest const* quest)
    {
        return CanSee(player, quest);
    }

    bool GiverFor(Player* player, uint32 questId, char& kind, uint32& entry, std::string& giver, std::string& where)
    {
        auto itr = sData.entries.find(questId);
        if (itr == sData.entries.end() || itr->second.giverKind == '-' || itr->second.unobtainable == DISABLED)
            return false;
        GiverOption g = PickGiver(player, itr->second);
        kind = g.kind;
        entry = g.entry;
        giver = g.name;
        where = WhereOf(g.spot, nullptr);
        return true;
    }

    // Tofu: for the Library. Where a quest is listed by zone, 0 when that is no zone; team as Entry's.
    bool PlaceOf(uint32 questId, uint32& zone, int8& team)
    {
        auto itr = sData.entries.find(questId);
        if (itr == sData.entries.end() || itr->second.unobtainable) // what nobody can do gives nothing
            return false;
        auto heading = sData.zoneById.find(itr->second.zoneHeading);
        zone = heading != sData.zoneById.end() ? sData.zones[heading->second].zone : 0;
        team = itr->second.team;
        return true;
    }

    // Tofu: for the Exploration map. Who gives the quests a view lists in a zone and where they stand, with how many of theirs the view lists and has not done.
    std::vector<GiverPin> GiversIn(Player* player, Account::View view, Account::Snapshot const& snapshot, uint32 zoneId)
    {
        std::vector<GiverPin> out;
        Look look;
        look.player = player;
        look.view = view;
        look.byZone = true;
        if (!look.Own())
            look.snapshot = &snapshot;
        Heading const* h = look.Find(zoneId);
        if (!h)
            return out;
        std::map<std::pair<char, uint32>, std::size_t> index;
        for (uint32 questId : h->quests)
        {
            Quest const* q = sObjectMgr->GetQuestTemplate(questId);
            Entry const& e = sData.entries[questId];
            if (!ShowsRow(look, q, e))
                continue;
            GiverOption g = PickGiver(player, e);
            if (!g.spot.placed || g.kind == '-')
                continue;
            AreaTableEntry const* top = g.spot.zone ? TopZone(g.spot.zone) : nullptr;
            if (!top || top->ID != zoneId)
                continue;
            auto [itr, inserted] = index.emplace(std::make_pair(g.kind, g.entry), out.size());
            if (inserted)
            {
                GiverPin pin;
                pin.kind = g.kind;
                pin.entry = g.entry;
                pin.name = g.name;
                pin.map = g.spot.map;
                pin.x = g.spot.x;
                pin.y = g.spot.y;
                out.push_back(std::move(pin));
            }
            GiverPin& pin = out[itr->second];
            ++pin.total;
            bool done = CountsTwice(look, e) ? DoneBy(look, questId, Account::View::ALLIANCE) && DoneBy(look, questId, Account::View::HORDE) : DoneIn(look, questId);
            if (!done)
                ++pin.left;
        }
        return out;
    }

    char GroupOfZone(uint32 zoneId)
    {
        AreaTableEntry const* zone = sAreaTableStore.LookupEntry(zoneId);
        return zone ? ZoneGroup(zone) : 'X';
    }
}

void AddJournalTofuQuests()
{
    Journal::Quests::RegisterSources();
}
