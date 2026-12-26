/*
 * mod-forever-journal, Tofu Worldview fork: the Achievements and Titles sub-tabs of Accomplishments (claude/cj/achievements.md), server side. Addon side: addon/Journal/TofuAccomplish.lua (loading and counting), TofuAchievements.lua, and TofuTitles.lua. Statistics: JournalTofuStatistics.cpp.
 *
 * The client already knows every achievement it has in its Achievement.dbc (name, description, icon, points, criteria, the character's progress and dates) and every title in its CharTitles.dbc. What only the server knows is sent here:
 *
 *   ACH:<req>                   -> ACHR:<req>:<rows>, ACHD rows, ACHE   every achievement and statistic the server has
 *       row  <id>[-<last id>],<flags>,<faction>,<era>,<gone>   (consecutive ids with the same values share a row)
 *            flags   0x01 statistic (counter), 0x02 Realm First, 0x04 Feat of Strength (category 81), 0x08 challenge or progression (Journal::Goals::IsChallenge: 60000 to 60006 and 60100 to 60321), 0x10 mod-retail-achievements or mod-retail-pets (9200 to 9799), 0x20 the other faction has the very same one (Journal::Criteria::IsSame), 0x40 several characters of the account can work on it together (IsSharedWork); every other one must be completed by one character
 *            faction A Alliance only, H Horde only, - both
 *            era     the mod-individual-progression state it can be earned at (Journal::Era::Achievement), 0 without era locks
 *            gone    the progression stage at which it goes away for good (Journal::Criteria::GoneAt), 0 for never
 *   ACHP, ACHC, ACHL, ACHT: progress, what counts toward an achievement, and the pairs of the two factions' versions (JournalTofuProgress.cpp)
 *   ACHG:<req>: the page's category tree and what it lists where (JournalTofuCategories.cpp)
 *   ACHN:<req>: the achievement series (JournalTofuSeries.cpp)
 *   ACHA:<req>                  -> ACHAR:<req>:<rows>, ACHAD rows, ACHAE   what the account's characters have (Journal::Account)
 *       row  <id>,<Alliance guid>,<Alliance date>,<Horde guid>,<Horde date>,<viewer has it 0/1>   the first character of each faction to earn it (0,0 when none did), and whether the viewer has it however many earned it before
 *   ACHF:<req>                  -> ACHFR:<req>:<rows>, ACHFD rows, ACHFE   the faction achievements' texts, for a client that doesn't give the other faction's
 *       row  <id>,<category>,<points>,<name>
 *   ACHI:<req>                  -> ACHIR:<req>:<rows>, ACHID rows, ACHIE   what each achievement rewards, for those with an item or a title
 *       row  <achievement>,<item>,<quality>,<title id>,<item name>,<title name>,<buff spell>,<buff name>,<more items>
 *            item    the item its letter brings, 0 for none; title id: CharTitles.dbc, 0 for none, of the achievement's faction, or the character's for one both can earn; the title name in the character's gender, with its %s
 *            buff    the permanent buff of mod-challenge-modes that finishing it brings, 0 for none
 *            more items   what the letter also carries, "item"x"count" joined with +, - for none (Goals::LetterItems; for the master achievement ChallengeModes.Master.ItemRewards)
 *   ACHW:<req>:<achievement>    -> ACHWR:<req>:<achievement>:<rows>:<need>:<gone>, ACHWD rows, ACHWE   how to do each criterion; need: how many of them are enough, 0 for all; gone: the progression stage at which it goes away for good, 0 for never (Journal::Criteria::GoneAt)
 *       row  <criterion>,<type>,<kind>,<id>,<count>,<pin>,<name>,<where>,<conditions>,<group>,<flags>
 *            kind    U creature, O game object, I item, Q quest, A achievement, S spell, Z zone or area, F faction, K skill, M map, - nothing to point at (the client's criterion text says it all)
 *            id      the creature, object, item, quest, achievement, spell, area, faction, skill or map
 *            count   how many the criterion asks for (0 when it doesn't say)
 *            pin     1 when ACHM can flag it on the map
 *            name    the thing's name, or the criterion's own text when that says more (a spell credit, a count of the module's own on a made-up creature), or our own where the data is wrong (Journal::Criteria), never empty; where: where it is (dungeon boss, nearest spawn, zone, how to get an item); conditions: the server's extra requirements (difficulty, class, race, holiday, scripted)
 *            group   the criterion this one is the same thing as (an item and the spell it teaches, normal and heroic), else itself
 *            flags   1 the name is ours and wins over the client's text, 2 one of several ways, without a source on this server
 *            a criterion that table disables turns off has no row, unless all of them are off
 *   ACHM:<req>:<criterion>      -> ACHMR:<req>:<ok|none>:<where>, ACHME   flags the criterion's creature or object on the map
 *   TTL:<req>                   -> TTLR:<req>:<rows>:<lifetime honorable kills>, TTLD rows, TTLE   every title
 *       row  <title id>,<bit index>,<known 0/1>,<kind>,<id>,<need>,<faction>,<name>,<source name>,<era>,<Alliance guid>,<Horde guid>,<group>,<class mask>,<race mask>,<Alliance date>,<Horde date>,<viewer's date>
 *            kind    A achievement reward, from achievement_reward or mod-realm-first-titles (id = achievement, the viewer's faction's own when each faction has one), Q quest reward (id = quest), H honor rank (Journal::PvpRank; id = the achievement for holding the rank, 0 when the data has none; need = lifetime honorable kills), X unobtainable on this server (the arena season titles), - no source in this server's data
 *            faction A or H when only that faction can get the title, else -
 *            name    the male name (%s is the character), for clients without the title in their CharTitles.dbc; source name: the achievement's or quest's name
 *            era     the progression stage its source opens at; the guids: the character of each faction on the account that has had it longest, 0 when none does
 *            group   the category and subcategory it is listed under (GroupOf)
 *            masks   the classes and races that can get it, bit 1 << (id - 1), 0 for all
 *            dates   when that character earned the title's achievement (Unix time), 0 when nothing keeps a date (quest rewards)
 *
 * Released under the MIT License.
 */

#include "Journal.h"
#include "JournalAccount.h"
#include "JournalSources.h"
#include "JournalTofu.h"
#include "JournalTofuAchievements.h"
#include "JournalTofuCategories.h"
#include "JournalTofuCriteria.h"
#include "JournalTofuDungeons.h"
#include "JournalTofuGoals.h"
#include "JournalTofuGoalsProfessions.h"
#include "JournalTofuGoalsQuests.h"
#include "JournalTofuProgress.h"
#include "JournalTofuPvpRank.h"
#include "JournalTofuSeries.h"
#include "AchievementMgr.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "GameObject.h"
#include "MapMgr.h"
#include "ObjectMgr.h"
#include "Player.h"
#include "QuestDef.h"
#include "ScriptMgr.h"
#include "SpellInfo.h"
#include "SpellMgr.h"
#include "StringFormat.h"
#include "World.h"
#include <algorithm>
#include <cctype>
#include <map>
#include <set>
#include <unordered_map>
#include <vector>

#if __has_include("RealmFirstTitles.h")
#include "RealmFirstTitles.h"
#define TOFU_JOURNAL_HAS_REALM_FIRST_TITLES 1
#endif

#if __has_include("ChallengeModes.h")
#include "ChallengeModes.h"
#define TOFU_JOURNAL_HAS_CHALLENGES 1
#endif

namespace
{
    using namespace Journal;

    constexpr uint32 CATEGORY_FEATS_OF_STRENGTH = 81;
    constexpr uint32 FIRST_RETAIL_ACHIEVEMENT = 9200;
    constexpr uint32 LAST_RETAIL_ACHIEVEMENT = 9799;
    constexpr std::size_t MAX_SPOTS = 64; // spawns kept per creature or object; the nearest of them is shown

    enum IndexFlags : uint32
    {
        FLAG_STATISTIC   = 0x01,
        FLAG_REALM_FIRST = 0x02,
        FLAG_FEAT        = 0x04,
        FLAG_TOFU        = 0x08,
        FLAG_RETAIL      = 0x10,
        FLAG_SAME        = 0x20,
        FLAG_SHARED_WORK = 0x40,
    };

    // Flags of an ACHWD row.
    constexpr uint32 HOW_LABEL = 0x01;
    constexpr uint32 HOW_NO_SOURCE = 0x02;

    struct Spot
    {
        uint32 map = 0;
        float x = 0.0f;
        float y = 0.0f;
        uint32 zone = 0;
    };

    struct CriteriaCondition
    {
        uint32 type = 0;
        uint32 value1 = 0;
        uint32 value2 = 0;
    };

    struct TitleSource
    {
        char kind = '-';
        uint32 id[2] = { 0, 0 }; // by TeamId: the achievement or quest that gives it to that faction
        uint8 era = 0;
        char faction = '-';
        std::string group = "X";
        uint32 classMask = 0;
        uint32 raceMask = 0;
        std::set<uint32> achievements; // every achievement that gives it, for the date it was earned
    };

    // Filled at startup (OnStartup, while it is safe to ask the map files which zone a spot is in).
    std::unordered_map<uint32, std::vector<Spot>> sCreatureSpots;
    std::unordered_map<uint32, std::vector<Spot>> sObjectSpots;
    std::unordered_map<uint32, std::vector<CriteriaCondition>> sConditions; // achievement_criteria_data by criterion

    // Built on the first request (after startup, so the dungeon index and the era helpers are ready).
    bool sBuilt = false;
    std::vector<std::string> sIndexRows;
    std::map<uint32, TitleSource> sTitleSources; // CharTitles id -> where it comes from
    std::map<uint32, uint32> sRankAchievements;  // CharTitles id of an honor rank -> the achievement for holding it

    bool Listed(AchievementEntry const* ach)
    {
        return ach && !(ach->flags & ACHIEVEMENT_FLAG_HIDDEN);
    }

    // The criteria an achievement is counted by: its own, or the achievement it refers to.
    AchievementCriteriaEntryList const* CriteriaOf(AchievementEntry const* ach)
    {
        return sAchievementMgr->GetAchievementCriteriaByAchievement(ach->refAchievement ? ach->refAchievement : ach->ID);
    }

    // The creature a criterion points at (kill, killed by), or 0.
    uint32 CreatureOf(AchievementCriteriaEntry const* c)
    {
        switch (c->requiredType)
        {
            case ACHIEVEMENT_CRITERIA_TYPE_KILL_CREATURE: return Goals::IsMadeUpAsset(c->kill_creature.creatureID) ? 0 : c->kill_creature.creatureID; // a made-up creature is a count of the module's own
            case ACHIEVEMENT_CRITERIA_TYPE_KILLED_BY_CREATURE: return c->killed_by_creature.creatureEntry;
            default: return 0;
        }
    }

    uint32 ObjectOf(AchievementCriteriaEntry const* c)
    {
        switch (c->requiredType)
        {
            case ACHIEVEMENT_CRITERIA_TYPE_USE_GAMEOBJECT: return c->use_gameobject.goEntry;
            case ACHIEVEMENT_CRITERIA_TYPE_FISH_IN_GAMEOBJECT: return c->fish_in_gameobject.goEntry;
            default: return 0;
        }
    }

    uint32 ItemOf(AchievementCriteriaEntry const* c)
    {
        switch (c->requiredType)
        {
            case ACHIEVEMENT_CRITERIA_TYPE_OWN_ITEM: return c->own_item.itemID;
            case ACHIEVEMENT_CRITERIA_TYPE_USE_ITEM: return c->use_item.itemID;
            case ACHIEVEMENT_CRITERIA_TYPE_LOOT_ITEM: return c->loot_item.itemID;
            case ACHIEVEMENT_CRITERIA_TYPE_EQUIP_ITEM: return c->equip_item.itemID;
            default: return 0;
        }
    }

    // The creature an emote or other criterion must target (achievement_criteria_data type 1), or 0.
    uint32 TargetCreatureOf(uint32 criterion)
    {
        auto itr = sConditions.find(criterion);
        if (itr == sConditions.end())
            return 0;
        for (CriteriaCondition const& d : itr->second)
            if (d.type == ACHIEVEMENT_CRITERIA_DATA_TYPE_T_CREATURE && d.value1)
                return d.value1;
        return 0;
    }

    // Every criterion of a listed achievement.
    template <typename Fn>
    void ForEachCriterion(Fn fn)
    {
        for (uint32 i = 0; i < sAchievementCriteriaStore.GetNumRows(); ++i)
            if (AchievementCriteriaEntry const* c = sAchievementCriteriaStore.LookupEntry(i))
                if (Listed(sAchievementStore.LookupEntry(c->referredAchievement)))
                    fn(c);
    }

    // ---- startup ---------------------------------------------------------------------------------

    void LoadConditions()
    {
        sConditions.clear();
        if (QueryResult result = WorldDatabase.Query("SELECT criteria_id, type, value1, value2 FROM achievement_criteria_data"))
        {
            do
            {
                Field* f = result->Fetch();
                sConditions[f[0].Get<uint32>()].push_back({ f[1].Get<uint32>(), f[2].Get<uint32>(), f[3].Get<uint32>() });
            } while (result->NextRow());
        }
    }

    void AddSpot(std::vector<Spot>& spots, uint32 map, float x, float y, float z)
    {
        if (spots.size() >= MAX_SPOTS)
            return;
        Spot s;
        s.map = map;
        s.x = x;
        s.y = y;
        MapEntry const* entry = sMapStore.LookupEntry(map);
        if (entry && !entry->Instanceable())
        {
            uint32 area = 0;
            sMapMgr->GetZoneAndAreaId(PHASEMASK_NORMAL, s.zone, area, map, x, y, z);
        }
        spots.push_back(s);
    }

    void LoadSpots()
    {
        std::set<uint32> creatures;
        std::set<uint32> objects;
        ForEachCriterion([&](AchievementCriteriaEntry const* c)
        {
            if (uint32 creature = CreatureOf(c))
                creatures.insert(creature);
            if (uint32 object = ObjectOf(c))
                objects.insert(object);
        });
        for (auto const& [criterion, conditions] : sConditions)
            for (CriteriaCondition const& d : conditions)
                if (d.type == ACHIEVEMENT_CRITERIA_DATA_TYPE_T_CREATURE && d.value1)
                    creatures.insert(d.value1);

        sCreatureSpots.clear();
        sObjectSpots.clear();
        for (auto const& [spawnId, data] : sObjectMgr->GetAllCreatureData())
            if (creatures.count(data.id))
                AddSpot(sCreatureSpots[data.id], data.mapid, data.posX, data.posY, data.posZ);
        for (auto const& [spawnId, data] : sObjectMgr->GetAllGOData())
            if (objects.count(data.id))
                AddSpot(sObjectSpots[data.id], data.mapid, data.posX, data.posY, data.posZ);
    }

    // ---- on the first request ----------------------------------------------------------------------

    // What a Realm First asks for, as the Titles list's groups: 1 level 80, 2 with a class, 3 with a race, 4 a profession, 5 everything else.
    char RealmFirstKind(AchievementEntry const* ach)
    {
        AchievementCriteriaEntryList const* criteria = CriteriaOf(ach);
        AchievementCriteriaEntry const* first = criteria && !criteria->empty() ? criteria->front() : nullptr;
        if (first && first->requiredType == ACHIEVEMENT_CRITERIA_TYPE_REACH_SKILL_LEVEL)
            return '4';
        if (!first || first->requiredType != ACHIEVEMENT_CRITERIA_TYPE_REACH_LEVEL)
            return '5';
        if (auto itr = sConditions.find(first->ID); itr != sConditions.end())
            for (CriteriaCondition const& d : itr->second)
                if (d.type == ACHIEVEMENT_CRITERIA_DATA_TYPE_S_PLAYER_CLASS_RACE)
                    return d.value1 ? '2' : '3';
        return '1';
    }

    // Counted over several characters of the account (Chris, 2026-12-26): the honor ranks, which look at a number the Journal keeps for the faction, the challenges and progression with every class, the quests and recipes that no single character can finish, and Tea and Temper. Everything else must be completed by one character, and Sync then copies it.
    bool IsSharedWork(AchievementEntry const* ach)
    {
        uint32 const id = ach->ID;
        if (Goals::PlaceOf(id).IsAllClasses() || ZoneQuests::IsShared(id) || ProfessionGoals::IsShared(id) || id == Goals::TEA_AND_TEMPER_A || id == Goals::TEA_AND_TEMPER_H)
            return true;
        if (ach->flags & ACHIEVEMENT_FLAG_COUNTER)
            return false;
        AchievementCriteriaEntryList const* criteria = CriteriaOf(ach);
        return criteria && !criteria->empty() && criteria->front()->requiredType == ACHIEVEMENT_CRITERIA_TYPE_OWN_RANK;
    }

    std::string IndexRow(uint32 first, uint32 last, uint32 flags, char faction, uint8 era, uint8 gone)
    {
        std::string row = std::to_string(first);
        if (last != first)
            row += "-" + std::to_string(last);
        return row + "," + std::to_string(flags) + "," + faction + "," + std::to_string(era) + "," + std::to_string(gone);
    }

    void BuildIndex()
    {
        sIndexRows.clear();
        bool open = false;
        uint32 first = 0, last = 0, flags = 0;
        char faction = '-';
        uint8 era = 0, gone = 0;
        for (uint32 id = 0; id < sAchievementStore.GetNumRows(); ++id)
        {
            AchievementEntry const* ach = sAchievementStore.LookupEntry(id);
            if (!Listed(ach))
                continue;
            uint32 f = 0;
            if (ach->flags & ACHIEVEMENT_FLAG_COUNTER)
                f |= FLAG_STATISTIC;
            if (ach->flags & (ACHIEVEMENT_FLAG_REALM_FIRST_REACH | ACHIEVEMENT_FLAG_REALM_FIRST_KILL))
                f |= FLAG_REALM_FIRST;
            if (ach->categoryId == CATEGORY_FEATS_OF_STRENGTH)
                f |= FLAG_FEAT;
            if (Goals::IsChallenge(id))
                f |= FLAG_TOFU;
            if (id >= FIRST_RETAIL_ACHIEVEMENT && id <= LAST_RETAIL_ACHIEVEMENT)
                f |= FLAG_RETAIL;
            if (Criteria::IsSame(id))
                f |= FLAG_SAME;
            if (IsSharedWork(ach))
                f |= FLAG_SHARED_WORK;
            // Achievement.dbc's faction: 0 Horde, 1 Alliance, -1 both (DBCStructure.h).
            char fac = ach->requiredFaction == 0 ? 'H' : ach->requiredFaction == 1 ? 'A' : '-';
            uint8 e = Era::On() ? Era::Achievement(id) : 0;
            uint8 g = Era::On() ? Criteria::GoneAt(id) : 0;
            if (open && id == last + 1 && f == flags && fac == faction && e == era && g == gone)
            {
                last = id;
                continue;
            }
            if (open)
                sIndexRows.push_back(IndexRow(first, last, flags, faction, era, gone));
            open = true;
            first = last = id;
            flags = f;
            faction = fac;
            era = e;
            gone = g;
        }
        if (open)
            sIndexRows.push_back(IndexRow(first, last, flags, faction, era, gone));
    }

    char FactionOf(bool alliance, bool horde)
    {
        return alliance == horde ? '-' : alliance ? 'A' : 'H';
    }

    // The Titles list's category and subcategory of an achievement's title: D dungeons and raids, PB battlegrounds and combat, F1 to F5 Realm Firsts (RealmFirstKind), WH holidays, WA Argent Tournament, R reputation, Q quests and exploration, T professions, C challenges and progression. Elsewhere: PH honor ranks, X unobtainable.
    std::string GroupOf(AchievementEntry const* ach)
    {
        if (ach->flags & (ACHIEVEMENT_FLAG_REALM_FIRST_REACH | ACHIEVEMENT_FLAG_REALM_FIRST_KILL))
            return std::string("F") + RealmFirstKind(ach);
        if (Goals::IsChallenge(ach->ID))
            return "C";
        uint32 category = ach->categoryId;
        if (category == 14941)
            return "WA";
        // Achievement_Category.dbc: up to the category the client lists at the top.
        for (uint8 depth = 0; depth < 4; ++depth)
        {
            AchievementCategoryEntry const* c = sAchievementCategoryStore.LookupEntry(category);
            if (!c || c->parentCategory < 0)
                break;
            category = uint32(c->parentCategory);
        }
        switch (category)
        {
            case 95:  return "PB";
            case 96:
            case 97:  return "Q";
            case 155: return "WH";
            case 168: return "D";
            case 169: return "T";
            case 201: return "R";
            case CATEGORY_FEATS_OF_STRENGTH:
                return ach->ID == 871 || ach->ID == 2336 ? "R" : "D"; // Bloodsail Admiral and the Insane; the Burning Crusade's raid attunements
            default:  return "Q";
        }
    }

    // The faction the races of a mask belong to, or - for both or no race limit.
    char FactionOfRaces(uint32 raceMask)
    {
        bool side[2] = { false, false };
        for (uint8 race = 1; race <= 32; ++race)
            if (raceMask & (1u << (race - 1)))
                side[Player::TeamIdForRace(race) == TEAM_HORDE ? TEAM_HORDE : TEAM_ALLIANCE] = true;
        return FactionOf(side[TEAM_ALLIANCE], side[TEAM_HORDE]);
    }

    // Honor rank titles are not here: their thresholds can change with .reload config, so HandleTitles asks Journal::PvpRank each time.
    void BuildTitleSources()
    {
        sTitleSources.clear();
        sRankAchievements.clear();
        for (auto const& [criterion, conditions] : sConditions)
            for (CriteriaCondition const& d : conditions)
                if (d.type == ACHIEVEMENT_CRITERIA_DATA_TYPE_S_KNOWN_TITLE)
                    if (AchievementCriteriaEntry const* c = sAchievementCriteriaStore.LookupEntry(criterion); c && c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_OWN_RANK)
                        sRankAchievements[d.value1] = c->referredAchievement;
        for (uint32 id = 0; id < sAchievementStore.GetNumRows(); ++id)
        {
            AchievementEntry const* ach = sAchievementStore.LookupEntry(id);
            if (!Listed(ach))
                continue;
            AchievementReward const* reward = sAchievementMgr->GetAchievementReward(ach);
            uint32 own = 0; // mod-realm-first-titles grants its titles itself, most of them without an achievement_reward row
#ifdef TOFU_JOURNAL_HAS_REALM_FIRST_TITLES
            own = RealmFirstTitles::TitleForAchievement(id);
#endif
            if (!reward && !own)
                continue;
            // titleId[0] is the Alliance title, titleId[1] the Horde one (AchievementMgr.cpp, CompletedAchievement). A title both factions can have often comes from two achievements, one for each.
            for (uint8 team : { TEAM_ALLIANCE, TEAM_HORDE })
            {
                uint32 title = own ? own : reward->titleId[team];
                if (!title || ach->requiredFaction == (team == TEAM_ALLIANCE ? 0 : 1))
                    continue;
                TitleSource& s = sTitleSources[title];
                s.kind = 'A';
                if (!s.id[team])
                    s.id[team] = id;
                if (s.achievements.empty())
                    s.group = GroupOf(ach);
                if (s.achievements.insert(id).second)
                    Achievements::RestrictTo(ach, s.classMask, s.raceMask);
            }
        }
        for (auto& [title, s] : sTitleSources)
        {
            s.faction = FactionOf(s.id[TEAM_ALLIANCE] != 0, s.id[TEAM_HORDE] != 0);
            if (s.faction == '-' && s.raceMask)
                s.faction = FactionOfRaces(s.raceMask);
            uint8 const alliance = s.id[TEAM_ALLIANCE] ? Era::Achievement(s.id[TEAM_ALLIANCE]) : 0xFF;
            uint8 const horde = s.id[TEAM_HORDE] ? Era::Achievement(s.id[TEAM_HORDE]) : 0xFF;
            s.era = std::min(alliance, horde);
        }
        for (auto const& [questId, quest] : sObjectMgr->GetQuestTemplates())
        {
            uint32 title = quest ? quest->GetCharTitleId() : 0;
            if (!title || sTitleSources.count(title))
                continue;
            TitleSource s;
            s.kind = 'Q';
            s.group = title == 53 ? "D" : "Q"; // Champion of the Naaru: the attunement to Tempest Keep
            s.id[TEAM_ALLIANCE] = s.id[TEAM_HORDE] = questId;
            if (uint32 map = Index::QuestMap(questId))
                s.era = Era::Map(map);
            sTitleSources[title] = s;
        }
        // Arena season titles (Chris, 2026-12-18): stock gives them only at a season's end to the top of the ladder, and this server ends no season, so they are unobtainable here whatever achievement rewards them. Matched by the title's name with "%s" taken out. Bringing them back: claude/todo/ideas.md, Arena season titles.
        static char const* const ARENA_SEASON_TITLES[] =
        {
            "Gladiator", "Merciless Gladiator", "Vengeful Gladiator", "Brutal Gladiator", "Deadly Gladiator",
            "Furious Gladiator", "Relentless Gladiator", "Wrathful Gladiator", "Duelist", "Rival", "Challenger",
        };
        for (uint32 id = 0; id < sCharTitlesStore.GetNumRows(); ++id)
        {
            CharTitlesEntry const* title = sCharTitlesStore.LookupEntry(id);
            if (!title)
                continue;
            std::string name = DbcString(title->nameMale);
            std::size_t mark = name.find("%s");
            if (mark != std::string::npos)
                name.erase(mark, 2);
            while (!name.empty() && (name.back() == ' ' || name.back() == ','))
                name.pop_back();
            while (!name.empty() && name.front() == ' ')
                name.erase(0, 1);
            for (char const* arena : ARENA_SEASON_TITLES)
                if (name == arena)
                {
                    TitleSource s;
                    s.kind = 'X';
                    sTitleSources[id] = s;
                    break;
                }
        }
    }

    void EnsureBuilt()
    {
        if (sBuilt)
            return;
        sBuilt = true;
        BuildIndex();
        BuildTitleSources();
    }

    // ---- how-to text ----------------------------------------------------------------------------

    std::string CreatureName(uint32 entry)
    {
        CreatureTemplate const* t = sObjectMgr->GetCreatureTemplate(entry);
        return t ? t->Name : "";
    }

    std::string ObjectName(uint32 entry)
    {
        GameObjectTemplate const* t = sObjectMgr->GetGameObjectTemplate(entry);
        return t ? t->name : "";
    }

    std::string ItemName(uint32 entry)
    {
        ItemTemplate const* t = sObjectMgr->GetItemTemplate(entry);
        return t ? t->Name1 : "";
    }

    std::string SpellName(uint32 id)
    {
        SpellInfo const* info = sSpellMgr->GetSpellInfo(id);
        return info ? DbcString(info->SpellName) : "";
    }

    std::string QuestName(uint32 id)
    {
        Quest const* quest = sObjectMgr->GetQuestTemplate(id);
        return quest ? quest->GetTitle() : "";
    }

    std::string AchievementName(uint32 id)
    {
        AchievementEntry const* ach = sAchievementStore.LookupEntry(id);
        return ach ? DbcString(ach->name) : "";
    }

    std::string FactionName(uint32 id)
    {
        FactionEntry const* faction = sFactionStore.LookupEntry(id);
        return faction ? DbcString(faction->name) : "";
    }

    std::string SkillName(uint32 id)
    {
        SkillLineEntry const* skill = sSkillLineStore.LookupEntry(id);
        return skill ? DbcString(skill->name) : "";
    }

    std::string StandingName(uint32 amount)
    {
        // Reputation totals from neutral 0 (ReputationMgr.h): friendly 3000, honored 9000, revered 21000, exalted 42000.
        if (amount >= 42000) return "Exalted";
        if (amount >= 21000) return "Revered";
        if (amount >= 9000) return "Honored";
        if (amount >= 3000) return "Friendly";
        return std::to_string(amount) + " reputation";
    }

    // The spot nearest the player: on the player's map when there is one, else the first.
    Spot const* Nearest(Player* player, std::vector<Spot> const* spots)
    {
        if (!spots || spots->empty())
            return nullptr;
        Spot const* best = nullptr;
        float bestDist = 0.0f;
        for (Spot const& s : *spots)
        {
            if (s.map != player->GetMapId())
                continue;
            float d = player->GetExactDist2d(s.x, s.y);
            if (!best || d < bestDist)
            {
                best = &s;
                bestDist = d;
            }
        }
        return best ? best : &spots->front();
    }

    std::vector<Spot> const* SpotsOf(char kind, uint32 id)
    {
        auto& map = kind == 'O' ? sObjectSpots : sCreatureSpots;
        auto itr = map.find(id);
        return itr == map.end() ? nullptr : &itr->second;
    }

    // Where a creature or object is: the journal boss it is, else its nearest spawn.
    std::string WhereOf(Player* player, char kind, uint32 id, bool& pin)
    {
        pin = false;
        Index::Place place;
        if (kind == 'U' && Index::FindBossOf(id, place))
            return place.label.empty() ? place.name : place.name + " (" + place.label + ")";
        if (kind == 'O' && Index::FindBossOfChest(id, place))
            return place.label.empty() ? place.name : place.name + " (" + place.label + ")";
        Spot const* s = Nearest(player, SpotsOf(kind, id));
        if (!s)
            return kind == 'U' ? "No fixed spawn: summoned or scripted" : "No fixed spawn";
        pin = true;
        std::vector<Spot> const* spots = SpotsOf(kind, id);
        std::string text = Index::WhereText(player, s->map, s->x, s->y, s->zone);
        if (spots->size() > 1)
            text += Acore::StringFormat(" (+{}{} more)", spots->size() - 1, spots->size() >= MAX_SPOTS ? "+" : "");
        return text;
    }

    // How an item is had, from the collections' source lookup (JournalSources.h).
    std::string ItemSourceText(uint32 item)
    {
        uint32 bits = Sources::SourceBits(Sources::KIND_ITEM, item);
        static std::pair<uint32, char const*> const NAMES[] =
        {
            { 0x001, "vendor" }, { 0x002, "drop" }, { 0x004, "quest" }, { 0x008, "achievement" }, { 0x010, "crafted" },
            { 0x020, "trainer" }, { 0x040, "container" }, { 0x080, "fishing" }, { 0x100, "world event vendor" },
            { 0x400, "coin shop" }, { 0x800, "Black Market" }, { 0x1000, "guild vendor" },
        };
        std::string out;
        for (auto const& [bit, name] : NAMES)
            if (bits & bit)
                out += (out.empty() ? "" : ", ") + std::string(name);
        if (out.empty())
            return Sources::Ready() ? "No source found in this server's data" : "";
        out[0] = char(std::toupper(uint8(out[0])));
        return out;
    }

    std::string ConditionsText(uint32 criterion)
    {
        auto itr = sConditions.find(criterion);
        if (itr == sConditions.end())
            return "";
        std::vector<std::string> parts;
        for (CriteriaCondition const& d : itr->second)
        {
            switch (d.type)
            {
                case ACHIEVEMENT_CRITERIA_DATA_TYPE_MAP_DIFFICULTY:
                    // Map difficulty: 0 10 player or normal, 1 25 player or heroic, 2 10 heroic, 3 25 heroic.
                    parts.push_back(d.value1 == 0 ? "Normal or 10 player" : d.value1 == 1 ? "Heroic or 25 player" : d.value1 == 2 ? "10 player heroic" : "25 player heroic");
                    break;
                case ACHIEVEMENT_CRITERIA_DATA_TYPE_S_PLAYER_CLASS_RACE:
                case ACHIEVEMENT_CRITERIA_DATA_TYPE_T_PLAYER_CLASS_RACE:
                {
                    std::string who = d.type == ACHIEVEMENT_CRITERIA_DATA_TYPE_T_PLAYER_CLASS_RACE ? "Target " : "";
                    if (ChrClassesEntry const* cls = sChrClassesStore.LookupEntry(d.value1))
                        parts.push_back(who + DbcString(cls->name));
                    if (ChrRacesEntry const* race = sChrRacesStore.LookupEntry(d.value2))
                        parts.push_back(who + DbcString(race->name));
                    break;
                }
                case ACHIEVEMENT_CRITERIA_DATA_TYPE_HOLIDAY:
                    parts.push_back("During its holiday");
                    break;
                case ACHIEVEMENT_CRITERIA_DATA_TYPE_SCRIPT:
                case ACHIEVEMENT_CRITERIA_DATA_TYPE_INSTANCE_SCRIPT:
                    parts.push_back("Special condition");
                    break;
                case ACHIEVEMENT_CRITERIA_DATA_TYPE_MAP_ID:
                    parts.push_back("In " + Index::MapName(d.value1));
                    break;
                case ACHIEVEMENT_CRITERIA_DATA_TYPE_S_AREA:
                    parts.push_back("In " + Index::AreaName(d.value1));
                    break;
                case ACHIEVEMENT_CRITERIA_DATA_TYPE_MAP_PLAYER_COUNT:
                    parts.push_back(Acore::StringFormat("At most {} players", d.value1));
                    break;
                case ACHIEVEMENT_CRITERIA_DATA_TYPE_T_LEVEL:
                    parts.push_back(Acore::StringFormat("Target level {}+", d.value1));
                    break;
                default:
                    break;
            }
        }
        std::string out;
        for (std::string const& p : parts)
            out += (out.empty() ? "" : ", ") + p;
        return out;
    }

    // One ACHWD row, shortened until it fits a message.
    std::string HowToRow(AchievementCriteriaEntry const* c, uint32 type, char kind, uint32 id, uint32 count, bool pin, std::string const& name, std::string const& where, std::string const& conditions, uint32 group, uint32 flags, std::size_t budget)
    {
        std::string const tail = "," + std::to_string(group) + "," + std::to_string(flags);
        std::string head = std::to_string(c->ID) + "," + std::to_string(type) + "," + kind + "," + std::to_string(id) + "," + std::to_string(count) + "," + (pin ? "1" : "0") + ",";
        for (std::size_t cap : { std::size_t(60), std::size_t(40), std::size_t(24), std::size_t(12) })
        {
            std::string row = head + Escape(name, cap) + "," + Escape(where, cap + 20) + "," + Escape(conditions, cap) + tail;
            if (row.size() <= budget)
                return row;
        }
        return head + "-,-,-" + tail;
    }

    // ---- handlers ---------------------------------------------------------------------------------

    void HandleIndex(Player* player, std::string const& req)
    {
        EnsureBuilt();
        Send(player, "ACHR:" + req + ":" + std::to_string(sIndexRows.size()));
        SendRows(player, "ACHD:" + req, sIndexRows);
        Send(player, "ACHE:" + req);
    }

    void HandleHowTo(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        uint32 achId = 0;
        AchievementEntry const* ach = args.size() > 2 && ParseUInt(args[2], achId) ? sAchievementStore.LookupEntry(achId) : nullptr;
        if (!Listed(ach))
        {
            SendError(player, req, "none");
            return;
        }
        std::string const header = "ACHWD:" + req;
        std::size_t const budget = MAX_PAYLOAD - header.size() - 1;
        std::vector<std::string> rows;
        if (AchievementCriteriaEntryList const* criteria = CriteriaOf(ach))
        {
            bool const allOff = std::all_of(criteria->begin(), criteria->end(), [](AchievementCriteriaEntry const* c) { return Criteria::IsOff(c->ID); });
            std::map<std::string, uint32> byName; // the first criterion of each name
            std::map<uint32, uint32> bySpell;     // and of each spell that a criterion asks to be learned, for the items that teach it
            for (AchievementCriteriaEntry const* c : *criteria)
                if (c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_LEARN_SPELL)
                    bySpell[c->learn_spell.spellID] = 0;
            for (AchievementCriteriaEntry const* c : *criteria)
            {
                if (!allOff && Criteria::IsOff(c->ID))
                    continue;
                char kind = '-';
                uint32 id = 0;
                uint32 count = 0;
                bool pin = false;
                std::string name, where;
                switch (c->requiredType)
                {
                    case ACHIEVEMENT_CRITERIA_TYPE_KILL_CREATURE:
                    case ACHIEVEMENT_CRITERIA_TYPE_KILLED_BY_CREATURE:
                        kind = 'U';
                        id = CreatureOf(c);
                        count = c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_KILL_CREATURE ? c->kill_creature.creatureCount : 0;
                        if (id)
                        {
                            name = CreatureName(id);
                            where = WhereOf(player, kind, id, pin);
                        }
                        break;
                    case ACHIEVEMENT_CRITERIA_TYPE_USE_GAMEOBJECT:
                    case ACHIEVEMENT_CRITERIA_TYPE_FISH_IN_GAMEOBJECT:
                        kind = 'O';
                        id = ObjectOf(c);
                        count = c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_USE_GAMEOBJECT ? c->use_gameobject.useCount : c->fish_in_gameobject.lootCount;
                        name = ObjectName(id);
                        where = WhereOf(player, kind, id, pin);
                        break;
                    case ACHIEVEMENT_CRITERIA_TYPE_OWN_ITEM:
                    case ACHIEVEMENT_CRITERIA_TYPE_USE_ITEM:
                    case ACHIEVEMENT_CRITERIA_TYPE_LOOT_ITEM:
                    case ACHIEVEMENT_CRITERIA_TYPE_EQUIP_ITEM:
                        kind = 'I';
                        id = ItemOf(c);
                        count = c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_OWN_ITEM ? c->own_item.itemCount
                            : c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_USE_ITEM ? c->use_item.itemCount
                            : c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_LOOT_ITEM ? c->loot_item.itemCount : c->equip_item.count;
                        name = ItemName(id);
                        where = ItemSourceText(id);
                        break;
                    case ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_QUEST:
                    {
                        kind = 'Q';
                        id = c->complete_quest.questID;
                        name = QuestName(id);
                        if (Quest const* quest = sObjectMgr->GetQuestTemplate(id))
                            if (quest->GetZoneOrSort() > 0)
                                where = Index::AreaName(uint32(quest->GetZoneOrSort()));
                        break;
                    }
                    case ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_ACHIEVEMENT:
                        kind = 'A';
                        id = c->complete_achievement.linkedAchievement;
                        name = AchievementName(id);
                        break;
                    case ACHIEVEMENT_CRITERIA_TYPE_BE_SPELL_TARGET:
                    case ACHIEVEMENT_CRITERIA_TYPE_BE_SPELL_TARGET2:
                        kind = 'S';
                        id = c->be_spell_target.spellID;
                        count = c->be_spell_target.spellCount;
                        name = SpellName(id);
                        break;
                    case ACHIEVEMENT_CRITERIA_TYPE_CAST_SPELL:
                    case ACHIEVEMENT_CRITERIA_TYPE_CAST_SPELL2:
                        kind = 'S';
                        id = c->cast_spell.spellID;
                        count = c->cast_spell.castCount;
                        name = SpellName(id);
                        break;
                    case ACHIEVEMENT_CRITERIA_TYPE_LEARN_SPELL:
                        kind = 'S';
                        id = c->learn_spell.spellID;
                        name = SpellName(id);
                        break;
                    case ACHIEVEMENT_CRITERIA_TYPE_EXPLORE_AREA:
                    {
                        kind = 'Z';
                        if (WorldMapOverlayEntry const* overlay = sWorldMapOverlayStore.LookupEntry(c->explore_area.areaReference))
                            for (uint32 area : overlay->areatableID)
                                if (area)
                                {
                                    id = area;
                                    break;
                                }
                        name = id ? Index::AreaName(id) : "";
                        break;
                    }
                    case ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_QUESTS_IN_ZONE:
                        kind = 'Z';
                        id = c->complete_quests_in_zone.zoneID;
                        count = c->complete_quests_in_zone.questCount;
                        name = Index::AreaName(id);
                        break;
                    case ACHIEVEMENT_CRITERIA_TYPE_HONORABLE_KILL_AT_AREA:
                        kind = 'Z';
                        id = c->honorable_kill_at_area.areaID;
                        count = c->honorable_kill_at_area.killCount;
                        name = Index::AreaName(id);
                        break;
                    case ACHIEVEMENT_CRITERIA_TYPE_GAIN_REPUTATION:
                        kind = 'F';
                        id = c->gain_reputation.factionID;
                        name = FactionName(id);
                        where = StandingName(c->gain_reputation.reputationAmount);
                        break;
                    case ACHIEVEMENT_CRITERIA_TYPE_REACH_SKILL_LEVEL:
                        kind = 'K';
                        id = c->reach_skill_level.skillID;
                        count = c->reach_skill_level.skillLevel;
                        name = SkillName(id);
                        break;
                    case ACHIEVEMENT_CRITERIA_TYPE_LEARN_SKILL_LEVEL:
                        kind = 'K';
                        id = c->learn_skill_level.skillID;
                        count = c->learn_skill_level.skillLevel * 75; // apprentice 1 to grand master 6
                        name = SkillName(id);
                        break;
                    case ACHIEVEMENT_CRITERIA_TYPE_LEARN_SKILLLINE_SPELLS:
                    case ACHIEVEMENT_CRITERIA_TYPE_LEARN_SKILL_LINE:
                        kind = 'K';
                        id = c->learn_skillline_spell.skillLine;
                        count = c->learn_skillline_spell.spellCount;
                        name = SkillName(id);
                        break;
                    case ACHIEVEMENT_CRITERIA_TYPE_WIN_BG:
                        kind = 'M';
                        id = c->win_bg.bgMapID;
                        count = c->win_bg.winCount;
                        name = Index::MapName(id);
                        break;
                    case ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_BATTLEGROUND:
                    case ACHIEVEMENT_CRITERIA_TYPE_DEATH_AT_MAP:
                    case ACHIEVEMENT_CRITERIA_TYPE_PLAY_ARENA:
                        kind = 'M';
                        id = c->complete_battleground.mapID;
                        name = Index::MapName(id);
                        break;
                    case ACHIEVEMENT_CRITERIA_TYPE_WIN_ARENA:
                        kind = 'M';
                        id = c->win_arena.mapID;
                        count = c->win_arena.count;
                        name = Index::MapName(id);
                        break;
                    case ACHIEVEMENT_CRITERIA_TYPE_DO_EMOTE:
                        if (uint32 target = TargetCreatureOf(c->ID))
                        {
                            kind = 'U';
                            id = target;
                            name = CreatureName(id);
                            where = WhereOf(player, kind, id, pin);
                        }
                        count = c->do_emote.count;
                        break;
                    default:
                        count = c->raw.count;
                        break;
                }
                // Every quest of a zone (JournalTofuGoalsQuests.h): the addon lists them (ACHL) as it does for a criterion that counts a zone's quests.
                uint32 type = c->requiredType;
                if (ZoneQuests::IsEvery(ach->ID))
                {
                    type = ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_QUESTS_IN_ZONE;
                    kind = 'Z';
                    id = ZoneQuests::ZoneOf(ach->ID).id;
                }
                // Recipes over the account (JournalTofuGoalsProfessions.h): listed the same way, as a criterion that counts a profession's recipes.
                else if (uint32 const need = ProfessionGoals::NeedOf(ach->ID))
                {
                    type = ACHIEVEMENT_CRITERIA_TYPE_LEARN_SKILLLINE_SPELLS;
                    kind = 'K';
                    id = ProfessionGoals::Of(ach->ID).skill;
                    count = need;
                }
                if (id == 0)
                    kind = '-';
                if (ach->flags & ACHIEVEMENT_FLAG_SUMM)
                    count = 0; // they add up to one number, which the bar shows
                uint32 flags = 0;
                if (std::string const label = Criteria::Label(c->ID); !label.empty())
                {
                    name = label;
                    flags |= HOW_LABEL;
                }
                else if (name.empty() || Criteria::IsPlaceholder(name) || c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_DO_EMOTE || (kind == 'S' && c->requiredType != ACHIEVEMENT_CRITERIA_TYPE_LEARN_SPELL))
                    if (std::string const text = Criteria::Text(c->ID); !text.empty())
                        name = text;
                if (name.empty())
                    name = AchievementName(ach->ID);
                if (Criteria::HasNoSource(c->ID))
                    flags |= HOW_NO_SOURCE;
                uint32 group = byName.emplace(name, c->ID).first->second;
                if (uint32 const spell = c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_LEARN_SPELL ? id : kind == 'I' ? Criteria::TaughtBy(id) : 0)
                    if (auto itr = bySpell.find(spell); itr != bySpell.end())
                    {
                        if (!itr->second)
                            itr->second = group;
                        group = itr->second;
                    }
                rows.push_back(HowToRow(c, type, kind, id, count, pin, name, where, ConditionsText(c->ID), group, flags, budget));
            }
        }
        Send(player, "ACHWR:" + req + ":" + std::to_string(ach->ID) + ":" + std::to_string(rows.size()) + ":" + std::to_string(ach->count) + ":" + std::to_string(Criteria::GoneAt(ach->ID)));
        SendRows(player, header, rows);
        Send(player, "ACHWE:" + req);
    }

    void HandlePin(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        uint32 criterion = 0;
        AchievementCriteriaEntry const* c = args.size() > 2 && ParseUInt(args[2], criterion) ? sAchievementCriteriaStore.LookupEntry(criterion) : nullptr;
        char kind = 'U';
        uint32 id = 0;
        if (c)
        {
            id = CreatureOf(c);
            if (!id && c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_DO_EMOTE)
                id = TargetCreatureOf(c->ID);
            if (!id && (id = ObjectOf(c)))
                kind = 'O';
        }
        Spot const* s = id ? Nearest(player, SpotsOf(kind, id)) : nullptr;
        if (!s || !Listed(sAchievementStore.LookupEntry(c->referredAchievement)))
        {
            Send(player, "ACHMR:" + req + ":none:-");
            Send(player, "ACHME:" + req);
            return;
        }
        std::string name = kind == 'O' ? ObjectName(id) : CreatureName(id);
        Index::SendPoi(player, s->map, s->x, s->y, name);
        Send(player, "ACHMR:" + req + ":ok:" + Escape(Index::WhereText(player, s->map, s->x, s->y, s->zone), 120));
        Send(player, "ACHME:" + req);
    }

    // Who on the account has each achievement: the first character of each faction.
    void HandleAccount(Player* player, std::string const& req)
    {
        Account::Load(player, { { Account::KIND_ACHIEVEMENT, {} } }, [req](Player* viewer, Account::Snapshot const& snap)
        {
            std::vector<std::string> rows;
            for (auto const& [id, who] : snap.done[Account::KIND_ACHIEVEMENT])
            {
                if (!Listed(sAchievementStore.LookupEntry(id)))
                    continue;
                std::string row = std::to_string(id);
                for (Account::View view : { Account::View::ALLIANCE, Account::View::HORDE })
                {
                    std::vector<Account::Done> const list = snap.Who(Account::KIND_ACHIEVEMENT, id, view);
                    row += list.empty() ? std::string(",0,0") : "," + std::to_string(list.front().guid) + "," + std::to_string(list.front().date);
                }
                row += snap.ViewerHas(Account::KIND_ACHIEVEMENT, id) ? ",1" : ",0";
                rows.push_back(row);
            }
            Send(viewer, "ACHAR:" + req + ":" + std::to_string(rows.size()));
            SendRows(viewer, "ACHAD:" + req, rows);
            Send(viewer, "ACHAE:" + req);
        });
    }

    void HandleFactionTexts(Player* player, std::string const& req)
    {
        std::vector<std::string> rows;
        for (uint32 id = 0; id < sAchievementStore.GetNumRows(); ++id)
        {
            AchievementEntry const* ach = sAchievementStore.LookupEntry(id);
            if (Listed(ach) && ach->requiredFaction >= 0)
                rows.push_back(std::to_string(id) + "," + std::to_string(ach->categoryId) + "," + std::to_string(ach->points) + "," + Escape(AchievementName(id), 60));
        }
        Send(player, "ACHFR:" + req + ":" + std::to_string(rows.size()));
        SendRows(player, "ACHFD:" + req, rows);
        Send(player, "ACHFE:" + req);
    }

    // The item and title of every achievement that has one.
    // The permanent buff an achievement stands for: one challenge, every challenge, or Progression through its last raid. 0 while the buffs are off.
    uint32 StatusBuffOf([[maybe_unused]] uint32 achievement)
    {
#ifdef TOFU_JOURNAL_HAS_CHALLENGES
        if (!sChallengeModes->enabled() || !sChallengeModes->statusBuffEnabled)
            return 0;
        if (sChallengeModes->masterAchievementId && achievement == sChallengeModes->masterAchievementId)
            return CHALLENGE_BUFF_CHALLENGES;
        for (uint8 i = 0; i < CHALLENGE_MODE_COUNT; ++i)
            if (i != HARDCORE_DEAD)
                if (ChallengeDefinition const* def = sChallengeModes->getDefinition(ChallengeModeSettings(i)); def && def->enable)
                    for (auto const& [level, ids] : def->achievementRewards)
                        if (std::find(ids.begin(), ids.end(), achievement) != ids.end())
                            return CHALLENGE_BUFF_SOME;
        Goals::Place const place = Goals::PlaceOf(achievement);
        if (place && !place.IsAllClasses())
        {
            if (place.goal == Goals::GOAL_ALL_CHALLENGES)
                return CHALLENGE_BUFF_CHALLENGES;
            if (place.goal == Goals::GOAL_NORTHREND)
                return CHALLENGE_BUFF_PROGRESSION;
            if (place.goal < Goals::GOAL_ALL_CHALLENGES || place.goal == Goals::GOAL_EXILED)
                return CHALLENGE_BUFF_SOME;
        }
#endif
        return 0;
    }

    void HandleRewards(Player* player, std::string const& req)
    {
        std::string const header = "ACHID:" + req;
        std::size_t const budget = MAX_PAYLOAD - header.size() - 1;
        uint8 const own = player->GetTeamId(true) == TEAM_HORDE ? TEAM_HORDE : TEAM_ALLIANCE;
        std::vector<std::string> rows;
        for (uint32 id = 0; id < sAchievementStore.GetNumRows(); ++id)
        {
            AchievementEntry const* ach = sAchievementStore.LookupEntry(id);
            if (!Listed(ach))
                continue;
            AchievementReward const* reward = sAchievementMgr->GetAchievementReward(ach);
            uint8 const team = ach->requiredFaction == ACHIEVEMENT_FACTION_HORDE ? uint8(TEAM_HORDE) : ach->requiredFaction == ACHIEVEMENT_FACTION_ALLIANCE ? uint8(TEAM_ALLIANCE) : own;
            // 1793, For the Children, gives its title by gender (AchievementMgr::CompletedAchievement).
            uint32 titleId = reward ? reward->titleId[id == 1793 ? uint8(player->getGender()) : team] : 0;
#ifdef TOFU_JOURNAL_HAS_REALM_FIRST_TITLES
            if (uint32 const title = RealmFirstTitles::TitleForAchievement(id))
                titleId = title;
#endif
            CharTitlesEntry const* title = titleId ? sCharTitlesStore.LookupEntry(titleId) : nullptr;
            // Without a sender the core mails nothing.
            ItemTemplate const* item = reward && reward->sender && reward->itemId ? sObjectMgr->GetItemTemplate(reward->itemId) : nullptr;
            SpellInfo const* buff = sSpellMgr->GetSpellInfo(StatusBuffOf(id));
            // Landro's boxes and the like: item x count, joined with + (; and , are the protocol's own)
            std::vector<Goals::LetterItem> letter = Goals::LetterItems(id);
#ifdef TOFU_JOURNAL_HAS_CHALLENGES
            if (id == sChallengeModes->masterAchievementId)
                for (ChallengeItemReward const& extra : sChallengeModes->masterItemRewards)
                    letter.push_back({ extra.itemId, extra.count });
#endif
            if (!title && !item && !buff && letter.empty())
                continue;
            std::string buffTail = buff ? "," + std::to_string(buff->Id) + "," + Escape(DbcString(buff->SpellName), 40) : std::string(",0,-");
            std::string letterText;
            for (Goals::LetterItem const& extra : letter)
                letterText += (letterText.empty() ? "" : "+") + std::to_string(extra.item) + "x" + std::to_string(extra.count);
            buffTail += "," + (letterText.empty() ? std::string("-") : letterText);
            std::string titleName = title ? DbcString(player->getGender() == GENDER_FEMALE ? title->nameFemale : title->nameMale) : "";
            if (title && titleName.empty())
                titleName = DbcString(title->nameMale);
            std::string const head = std::to_string(id) + "," + std::to_string(item ? item->ItemId : 0) + "," + std::to_string(item ? item->Quality : 0) + "," + std::to_string(title ? title->ID : 0) + ",";
            std::string row = head + "-,-" + buffTail;
            for (std::size_t cap : { std::size_t(60), std::size_t(30) })
                if (std::string const full = head + Escape(item ? item->Name1 : "", cap) + "," + Escape(titleName, cap) + buffTail; full.size() <= budget)
                {
                    row = full;
                    break;
                }
            rows.push_back(row);
        }
        Send(player, "ACHIR:" + req + ":" + std::to_string(rows.size()));
        SendRows(player, header, rows);
        Send(player, "ACHIE:" + req);
    }

    void HandleAchievementCommand(Player* player, std::string_view command, std::string const& req, std::vector<std::string_view> const& args)
    {
        uint32 id = 0;
        if (args.size() > 2)
            ParseUInt(args[2], id);
        if (command == "ACH")
            HandleIndex(player, req);
        else if (command == "ACHA")
            HandleAccount(player, req);
        else if (command == "ACHP")
            Progress::SendAll(player, req);
        else if (command == "ACHC")
            Progress::SendCriteria(player, req, id);
        else if (command == "ACHL")
            Progress::SendEligible(player, req, id);
        else if (command == "ACHT")
            Progress::SendPairs(player, req);
        else if (command == "ACHF")
            HandleFactionTexts(player, req);
        else if (command == "ACHI")
            HandleRewards(player, req);
        else if (command == "ACHN")
            Series::SendAll(player, req);
        else if (command == "ACHG")
            Categories::SendAll(player, req);
        else if (command == "ACHW")
            HandleHowTo(player, req, args);
        else if (command == "ACHM")
            HandlePin(player, req, args);
        else
            SendError(player, req, "unknown");
    }

    // A title's source: an honor rank by the Journal's own thresholds, else what BuildTitleSources found.
    TitleSource SourceOfTitle(uint32 title, uint32& need)
    {
        need = 0;
        if (PvpRank::Enabled())
            for (uint8 rank = 1; rank <= PvpRank::RANKS; ++rank)
                for (TeamId team : { TEAM_ALLIANCE, TEAM_HORDE })
                    if (PvpRank::Title(rank, team) == title)
                    {
                        TitleSource s;
                        s.kind = 'H';
                        s.group = "PH";
                        if (auto itr = sRankAchievements.find(title); itr != sRankAchievements.end())
                        {
                            s.achievements.insert(itr->second);
                            s.id[team] = itr->second;
                        }
                        s.faction = team == TEAM_ALLIANCE ? 'A' : 'H';
                        need = PvpRank::Need(rank);
                        return s;
                    }
        auto itr = sTitleSources.find(title);
        return itr != sTitleSources.end() ? itr->second : TitleSource();
    }

    // Who of a view has had a title longest, and since when: the earliest dated of its achievements among the characters that hold the title; the first holder, undated, when none is dated.
    Account::Done EarliestHolder(Account::Snapshot const& snap, uint32 title, TitleSource const& s, Account::View view)
    {
        std::vector<Account::Done> const holders = snap.Who(Account::KIND_TITLE, title, view);
        Account::Done out;
        if (holders.empty())
            return out;
        out.guid = holders.front().guid;
        for (uint32 ach : s.achievements)
            for (Account::Done const& d : snap.Who(Account::KIND_ACHIEVEMENT, ach, view))
                if (d.date && (!out.date || d.date < out.date) && std::any_of(holders.begin(), holders.end(), [&](Account::Done const& h) { return h.guid == d.guid; }))
                    out = d;
        return out;
    }

    void HandleTitles(Player* player, std::string_view /*command*/, std::string const& req, std::vector<std::string_view> const& /*args*/)
    {
        EnsureBuilt();
        std::vector<uint32> achievements;
        for (auto const& [title, s] : sTitleSources)
            achievements.insert(achievements.end(), s.achievements.begin(), s.achievements.end());
        for (auto const& [title, ach] : sRankAchievements)
            achievements.push_back(ach);
        Account::Load(player, { { Account::KIND_TITLE, {} }, { Account::KIND_ACHIEVEMENT, achievements } }, [req](Player* viewer, Account::Snapshot const& snap)
        {
            std::string const header = "TTLD:" + req;
            std::size_t const budget = MAX_PAYLOAD - header.size() - 1;
            uint8 const team = viewer->GetTeamId() == TEAM_HORDE ? TEAM_HORDE : TEAM_ALLIANCE;
            std::vector<std::string> rows;
            for (uint32 id = 0; id < sCharTitlesStore.GetNumRows(); ++id)
            {
                CharTitlesEntry const* title = sCharTitlesStore.LookupEntry(id);
                if (!title)
                    continue;
                uint32 need = 0;
                TitleSource const s = SourceOfTitle(id, need);
                uint32 const sourceId = s.id[team] ? s.id[team] : s.id[team == TEAM_HORDE ? TEAM_ALLIANCE : TEAM_HORDE];
                std::string head = std::to_string(id) + "," + std::to_string(title->bit_index) + "," + (viewer->HasTitle(title) ? "1" : "0") + "," + s.kind + "," + std::to_string(sourceId) + "," + std::to_string(need) + "," + s.faction + ",";
                std::string tail = "," + std::to_string(Era::On() ? s.era : 0);
                Account::Done const alliance = EarliestHolder(snap, id, s, Account::View::ALLIANCE);
                Account::Done const horde = EarliestHolder(snap, id, s, Account::View::HORDE);
                tail += "," + std::to_string(alliance.guid) + "," + std::to_string(horde.guid) + "," + s.group + "," + std::to_string(s.classMask) + "," + std::to_string(s.raceMask) + "," + std::to_string(alliance.date) + "," + std::to_string(horde.date)
                    + "," + std::to_string(EarliestHolder(snap, id, s, Account::View::CHARACTER).date);
                std::string source = s.kind == 'A' || (s.kind == 'H' && sourceId) ? AchievementName(sourceId) : s.kind == 'Q' ? QuestName(sourceId) : "";
                std::string row = head + Escape(DbcString(title->nameMale), 60) + "," + Escape(source, 60) + tail;
                if (row.size() > budget)
                    row = head + Escape(DbcString(title->nameMale), 30) + "," + Escape(source, 30) + tail;
                if (row.size() > budget)
                    row = head + "-,-" + tail;
                rows.push_back(row);
            }
            Send(viewer, "TTLR:" + req + ":" + std::to_string(rows.size()) + ":" + std::to_string(viewer->GetUInt32Value(PLAYER_FIELD_LIFETIME_HONORABLE_KILLS)));
            SendRows(viewer, header, rows);
            Send(viewer, "TTLE:" + req);
        });
    }

    class JournalTofuAchievementsWorld : public WorldScript
    {
    public:
        JournalTofuAchievementsWorld() : WorldScript("JournalTofuAchievementsWorld", { WORLDHOOK_ON_STARTUP }) { }

        // While the map files may still be read for zones (as the upstream index does in OnStartup).
        void OnStartup() override
        {
            if (!GetConfig().enabled)
                return;
            LoadConditions();
            Criteria::Load();
            LoadSpots();
        }
    };
}

void Journal::Achievements::RestrictTo(AchievementEntry const* ach, uint32& classMask, uint32& raceMask)
{
    AchievementCriteriaEntryList const* criteria = CriteriaOf(ach);
    if (!criteria)
        return;
    for (AchievementCriteriaEntry const* c : *criteria)
        if (auto itr = sConditions.find(c->ID); itr != sConditions.end())
            for (CriteriaCondition const& d : itr->second)
                if (d.type == ACHIEVEMENT_CRITERIA_DATA_TYPE_S_PLAYER_CLASS_RACE)
                {
                    if (d.value1)
                        classMask |= 1u << (d.value1 - 1);
                    if (d.value2)
                        raceMask |= 1u << (d.value2 - 1);
                }
}

void AddJournalTofuCredit(); // JournalTofuCredit.cpp

void AddJournalTofuAchievements()
{
    // Items the criteria ask for, so the collections' source lookup works out where each comes from.
    Journal::Sources::AddProvider([](std::vector<uint32>& items, std::vector<uint32>& /*spells*/)
    {
        ForEachCriterion([&](AchievementCriteriaEntry const* c)
        {
            if (uint32 item = ItemOf(c))
                if (sObjectMgr->GetItemTemplate(item))
                    items.push_back(item);
        });
    });
    // ACH's commands are long or read the database; TTL reads the account's titles.
    Journal::RegisterCommand("ACH", HandleAchievementCommand, 2.0f);
    Journal::RegisterCommand("TTL", HandleTitles, 2.0f);
    new JournalTofuAchievementsWorld();
    AddJournalTofuDungeons(); // here, because the loader belongs to every tab
    AddJournalTofuCredit();
}
