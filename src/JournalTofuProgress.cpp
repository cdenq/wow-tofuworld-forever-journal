/*
 * mod-forever-journal, Tofu Worldview fork: progress toward achievements by character, faction, and account (JournalTofuProgress.h, claude/cj/achievements.md).
 *
 *   ACHP:<req>                -> ACHPR:<req>:<rows>, ACHPD rows, ACHPE   every achievement that asks for more than one of something
 *       row  <id>,<kind>,<need>,<of>,<own>,<best Alliance>,<its guid>,<best Horde>,<its guid>,<best account>,<its guid>,<Alliance>,<Horde>,<account>[,<need Alliance>,<need Horde>]
 *            kind  N a number, G copper; need: how many it asks for; of: how many criteria it has (more than need: any of them count, as the 74 tabards of Ten Tabards)
 *            need Alliance, need Horde: only where the factions' numbers may differ (every bounty target there is now, Goals::EveryTargets); need is then that of the account's furthest character
 *            best: the furthest single character of that view and its guid (0 when none has any); the last three: the view's characters together
 *   ACHC:<req>:<achievement>  -> ACHCR:<req>:<achievement>:<rows>, ACHCD rows, ACHCE   each criterion of one achievement
 *       row  <criterion>,<done>,<own>,<Alliance>,<Horde>,<account>
 *   ACHL:<req>:<achievement>  -> ACHLR:<req>:<achievement>:<rows>:<total>, ACHLD rows, ACHLE   what counts toward a criterion that only gives a number: the quests of a zone, the recipes of a profession
 *       row  <kind Q quest, S spell>,<id>,<done>,<faction A, H, or ->,<name>
 *   ACHT:<req>                -> ACHTR:<req>:<rows>, ACHTD rows, ACHTE   the achievements each faction has its own version of under one name (Call to Arms! 908 and 909); two with different names (Storming Stormwind, Death to the Warchief!) are two achievements
 *       row  <Alliance achievement>,<Horde achievement>
 *   done is a mask: 1 the viewer, 2 the account's Alliance characters, 4 its Horde characters, 8 the account
 *
 * Only one character's own progress can complete an achievement, so the bars show the furthest single character of the view (best). "Together" is the union of what the view's characters have: mounts, pets, recipes, quests, and the criteria of a list (Call to Arms!) count once however many characters have them; a counter (kills, honor, gold) is not a set, so together is the best character's too. Together can reach the number before any single character has; the addon says so and does not count it as earned.
 *
 * The zone quest achievements (JournalTofuGoalsQuests.h) are the exception: the account's characters of a faction complete them together, so best is together, with guid 0. So are the recipe ones of the professions (JournalTofuGoalsProfessions.h), over both factions.
 *
 * Two things the counters alone get wrong (JournalTofuProgressRules.h): the core deletes an achievement's progress once it is earned, so a character that has it counts as having the whole number; and an achievement of one faction counts only that faction's characters.
 *
 * Released under the MIT License.
 */

#include "JournalTofuProgress.h"
#include "Journal.h"
#include "JournalAccount.h"
#include "JournalTofuCounters.h"
#include "JournalTofuGoals.h"
#include "JournalTofuGoalsProfessions.h"
#include "JournalTofuGoalsQuests.h"
#include "JournalTofuProfessions.h"
#include "JournalTofuProgressRules.h"
#include "AchievementMgr.h"
#include "DBCStores.h"
#include "ObjectMgr.h"
#include "Player.h"
#include "QuestDef.h"
#include "SpellInfo.h"
#include "SpellMgr.h"
#include "StringFormat.h"
#include <algorithm>
#include <array>
#include <functional>
#include <map>
#include <memory>
#include <set>
#include <tuple>
#include <unordered_map>
#include <vector>

namespace
{
    using namespace Journal;

    constexpr std::size_t MAX_ELIGIBLE = 600; // the longest list is a profession's recipes, 542

    using Values = Progress::Rules::Values;
    static_assert(uint8(Progress::Rules::OWN) == Counters::SIDE_OWN && uint8(Progress::Rules::ALLIANCE) == Counters::SIDE_ALLIANCE && uint8(Progress::Rules::HORDE) == Counters::SIDE_HORDE && uint8(Progress::Rules::ALL) == Counters::SIDE_ALL && uint8(Progress::Rules::SIDES) == Counters::SIDES);
    using PerCharacter = std::unordered_map<uint32, uint64>; // by character guid

    // By Counters::Side.
    constexpr std::array<Account::View, Counters::SIDES> VIEWS = { Account::View::CHARACTER, Account::View::ALLIANCE, Account::View::HORDE, Account::View::ACCOUNT };

    bool Listed(AchievementEntry const* ach)
    {
        return ach && !(ach->flags & (ACHIEVEMENT_FLAG_HIDDEN | ACHIEVEMENT_FLAG_COUNTER));
    }

    AchievementCriteriaEntryList const* CriteriaOf(AchievementEntry const* ach)
    {
        return sAchievementMgr->GetAchievementCriteriaByAchievement(ach->refAchievement ? ach->refAchievement : ach->ID);
    }

    // The skill line whose known spells a criterion counts (mounts 777, pets 778, a profession's recipes), or 0.
    uint32 SkillLineOf(AchievementCriteriaEntry const* c)
    {
        switch (c->requiredType)
        {
            case ACHIEVEMENT_CRITERIA_TYPE_LEARN_SKILLLINE_SPELLS: return c->learn_skillline_spell.skillLine;
            case ACHIEVEMENT_CRITERIA_TYPE_LEARN_SKILL_LINE: return c->learn_skill_line.skillLine;
            default: return 0;
        }
    }

    uint32 Need(AchievementCriteriaEntry const* c)
    {
        return Progress::Rules::Need(c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_LEARN_SKILL_LEVEL, c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_EARN_ACHIEVEMENT_POINTS, c->raw.count);
    }

    // The core's test for a quest that counts toward its zone's achievement.
    bool CountsForZone(Quest const* quest)
    {
        return quest && quest->GetZoneOrSort() > 0 && !quest->HasSpecialFlag(QUEST_SPECIAL_FLAGS_NO_LOREMASTER_COUNT);
    }

    struct Data
    {
        Counters::Table counters;
        Account::Snapshot snap;                      // KIND_ACHIEVEMENT, KIND_SPELL, KIND_QUEST, KIND_BOUNTY_TARGET, and KIND_GANKER
        std::map<uint32, std::set<uint32>> spells;   // by skill line
        std::map<uint32, Values> known;              // unique spells known, by skill line
        std::map<uint32, Values> zones;              // unique quests done, by zone
        Values quests = {};                          // unique quests done
        std::map<uint32, PerCharacter> knownBy;      // spells known by each character, by skill line
        std::map<uint32, PerCharacter> zonesBy;      // quests done by each character, by zone
        PerCharacter questsBy;                       // quests done by each character
    };

    uint32 DoneMask(Account::Snapshot const& snap, Account::Kind kind, uint32 id)
    {
        uint32 mask = 0;
        for (uint8 side = 0; side < Counters::SIDES; ++side)
            if (snap.Has(kind, id, VIEWS[side]))
                mask |= 1u << side;
        return mask;
    }

    bool ViewerIsHorde(Account::Snapshot const& snap)
    {
        Account::Character const* viewer = snap.Find(snap.viewer);
        return viewer && viewer->team == TEAM_HORDE;
    }

    void AddTo(Values& values, Account::Snapshot const& snap, Account::Kind kind, uint32 id)
    {
        for (uint8 side = 0; side < Counters::SIDES; ++side)
            if (snap.Has(kind, id, VIEWS[side]))
                ++values[side];
    }

    void AddTo(PerCharacter& each, Account::Snapshot const& snap, Account::Kind kind, uint32 id)
    {
        if (std::vector<Account::Done> const* who = snap.Who(kind, id))
            for (Account::Done const& d : *who)
                ++each[d.guid];
    }

    // Each character's own progress on one criterion.
    PerCharacter EachOf(Data const& data, AchievementCriteriaEntry const* c)
    {
        if (uint32 skill = SkillLineOf(c))
        {
            auto itr = data.knownBy.find(skill);
            return itr != data.knownBy.end() ? itr->second : PerCharacter{};
        }
        if (c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_QUEST_COUNT)
            return data.questsBy;
        if (c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_QUESTS_IN_ZONE)
        {
            auto itr = data.zonesBy.find(c->complete_quests_in_zone.zoneID);
            return itr != data.zonesBy.end() ? itr->second : PerCharacter{};
        }
        PerCharacter out;
        if (auto itr = data.counters.byCharacter.find(c->ID); itr != data.counters.byCharacter.end())
            for (auto const& [guid, counter] : itr->second)
                out[guid] = counter;
        return out;
    }

    // The furthest character of each side and its guid.
    struct Best
    {
        Values value = {};
        std::array<uint32, Counters::SIDES> guid = {};
    };

    Best BestOf(Account::Snapshot const& snap, PerCharacter const& each)
    {
        Best best;
        for (Account::Character const& ch : snap.characters)
        {
            auto itr = each.find(ch.guid);
            uint64 const v = itr != each.end() ? itr->second : 0;
            if (!v)
                continue;
            for (uint8 side = 0; side < Counters::SIDES; ++side)
                if (snap.InView(ch.guid, VIEWS[side]) && v > best.value[side])
                {
                    best.value[side] = v;
                    best.guid[side] = ch.guid;
                }
        }
        return best;
    }

    Values ValuesOf(Data const& data, AchievementCriteriaEntry const* c)
    {
        if (uint32 skill = SkillLineOf(c))
        {
            auto itr = data.known.find(skill);
            return itr != data.known.end() ? itr->second : Values{};
        }
        if (c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_QUEST_COUNT)
            return data.quests;
        if (c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_QUESTS_IN_ZONE)
        {
            auto itr = data.zones.find(c->complete_quests_in_zone.zoneID);
            return itr != data.zones.end() ? itr->second : Values{};
        }
        // A counter is no set: together is the best character's (a sum of two characters' kills completes nothing).
        return BestOf(data.snap, EachOf(data, c)).value;
    }

    // Reads what the achievements (one, or every listed one for 0) need, then calls back on the viewer's session.
    void Load(Player* player, uint32 achievement, std::function<void(Player*, Data const&)> callback)
    {
        auto data = std::make_shared<Data>();
        bool quests = false;
        bool bounties = false;
        std::set<uint32> ids;
        auto collect = [&](AchievementEntry const* ach)
        {
            if (!Listed(ach))
                return;
            bounties = bounties || Goals::IsEveryBounty(ach->ID);
            quests = quests || ZoneQuests::IsEvery(ach->ID);
            for (uint32 spell : ProfessionGoals::RecipesOf(ach->ID))
                ids.insert(spell);
            if (AchievementCriteriaEntryList const* criteria = CriteriaOf(ach))
                for (AchievementCriteriaEntry const* c : *criteria)
                {
                    if (uint32 skill = SkillLineOf(c))
                        data->spells[skill];
                    quests = quests || c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_QUEST_COUNT || c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_QUESTS_IN_ZONE;
                }
        };
        if (achievement)
            collect(sAchievementStore.LookupEntry(achievement));
        else
            for (uint32 id = 0; id < sAchievementStore.GetNumRows(); ++id)
                collect(sAchievementStore.LookupEntry(id));

        if (!data->spells.empty())
            for (uint32 i = 0; i < sSkillLineAbilityStore.GetNumRows(); ++i)
                if (SkillLineAbilityEntry const* sla = sSkillLineAbilityStore.LookupEntry(i))
                    if (auto itr = data->spells.find(sla->SkillLine); itr != data->spells.end())
                    {
                        itr->second.insert(sla->Spell);
                        ids.insert(sla->Spell);
                    }

        Account::Request request;
        request.push_back({ Account::KIND_ACHIEVEMENT, achievement ? std::vector<uint32>{ achievement } : std::vector<uint32>{} });
        if (!ids.empty())
            request.push_back({ Account::KIND_SPELL, std::vector<uint32>(ids.begin(), ids.end()) });
        if (quests)
            request.push_back({ Account::KIND_QUEST, {} });
        if (bounties)
        {
            request.push_back({ Account::KIND_BOUNTY_TARGET, {} });
            request.push_back({ Account::KIND_GANKER, {} });
        }

        Account::Load(player, request, [data, callback](Player* viewer, Account::Snapshot const& snap)
        {
            data->snap = snap;
            for (auto const& [skill, spells] : data->spells)
                for (uint32 spell : spells)
                {
                    AddTo(data->known[skill], snap, Account::KIND_SPELL, spell);
                    AddTo(data->knownBy[skill], snap, Account::KIND_SPELL, spell);
                }
            for (auto const& [id, who] : snap.done[Account::KIND_QUEST])
            {
                AddTo(data->quests, snap, Account::KIND_QUEST, id);
                AddTo(data->questsBy, snap, Account::KIND_QUEST, id);
                Quest const* quest = sObjectMgr->GetQuestTemplate(id);
                if (CountsForZone(quest))
                {
                    AddTo(data->zones[uint32(quest->GetZoneOrSort())], snap, Account::KIND_QUEST, id);
                    AddTo(data->zonesBy[uint32(quest->GetZoneOrSort())], snap, Account::KIND_QUEST, id);
                }
            }
            Counters::Load(viewer, [data, callback](Player* current, Counters::Table const& counters)
            {
                data->counters = counters;
                callback(current, *data);
            });
        });
    }

    // Every bounty target or squad there is now: how many a team is asked for, how many each character has, and how many the characters of a side have together. A side's need is its team's; the viewer's own side goes by the viewer's team, and the account's by its furthest character's.
    bool BountyProgress(Data const& data, AchievementEntry const* ach, Values& needs, Values& values, PerCharacter& each)
    {
        Account::Kind const kind = ach->ID == Goals::EVERY_SQUAD ? Account::KIND_GANKER : Account::KIND_BOUNTY_TARGET;
        std::array<std::vector<std::vector<uint32>>, 2> const targets = { Goals::EveryTargets(ach->ID, TEAM_ALLIANCE), Goals::EveryTargets(ach->ID, TEAM_HORDE) };
        if (targets[TEAM_ALLIANCE].empty() && targets[TEAM_HORDE].empty())
            return false;
        auto teamOf = [](Account::Character const& ch) { return ch.team == TEAM_HORDE ? TEAM_HORDE : TEAM_ALLIANCE; };
        each.clear();
        for (Account::Character const& ch : data.snap.characters)
            each[ch.guid] = Progress::Rules::ListsDone(targets[teamOf(ch)], [&](uint32 id)
            {
                std::vector<Account::Done> const* who = data.snap.Who(kind, id);
                return who && std::any_of(who->begin(), who->end(), [&](Account::Done const& d) { return d.guid == ch.guid; });
            });
        needs = {};
        needs[Counters::SIDE_ALLIANCE] = targets[TEAM_ALLIANCE].size();
        needs[Counters::SIDE_HORDE] = targets[TEAM_HORDE].size();
        if (std::vector<Account::Done> const* who = data.snap.Who(Account::KIND_ACHIEVEMENT, ach->ID))
            for (Account::Done const& d : *who)
                if (Account::Character const* ch = data.snap.Find(d.guid))
                    each[d.guid] = targets[teamOf(*ch)].size();
        TeamId ahead = ViewerIsHorde(data.snap) ? TEAM_HORDE : TEAM_ALLIANCE;
        needs[Counters::SIDE_OWN] = targets[ahead].size();
        if (Account::Character const* best = data.snap.Find(BestOf(data.snap, each).guid[Counters::SIDE_ALL]))
            ahead = teamOf(*best);
        needs[Counters::SIDE_ALL] = targets[ahead].size();
        values = {};
        for (TeamId team : { TEAM_ALLIANCE, TEAM_HORDE })
        {
            uint8 const side = team == TEAM_HORDE ? Counters::SIDE_HORDE : Counters::SIDE_ALLIANCE;
            values[side] = Progress::Rules::ListsDone(targets[team], [&](uint32 id) { return data.snap.Has(kind, id, VIEWS[side]); });
            if (data.snap.Has(Account::KIND_ACHIEVEMENT, ach->ID, VIEWS[side]))
                values[side] = needs[side];
        }
        values[Counters::SIDE_OWN] = each[data.snap.viewer];
        values[Counters::SIDE_ALL] = values[ahead == TEAM_HORDE ? Counters::SIDE_HORDE : Counters::SIDE_ALLIANCE];
        return true;
    }

    // Every quest of a zone, or every such achievement of a continent, which the account's characters of one faction do together: how many are asked for and how many each side has. The viewer's own side is its own part.
    bool SharedProgress(Data const& data, AchievementEntry const* ach, uint32& need, Values& values)
    {
        bool const meta = ZoneQuests::IsMeta(ach->ID);
        std::vector<uint32> const ids = meta ? ZoneQuests::PartsOf(ach->ID) : ZoneQuests::QuestsOf(ach->ID);
        if (ids.empty())
            return false;
        need = uint32(ids.size());
        values = {};
        Account::Kind const kind = meta ? Account::KIND_ACHIEVEMENT : Account::KIND_QUEST;
        bool const horde = ViewerIsHorde(data.snap);
        uint8 const team = ach->requiredFaction == 0 ? Counters::SIDE_HORDE : Counters::SIDE_ALLIANCE;
        for (uint32 id : ids)
            for (uint8 side : { uint8(Counters::SIDE_OWN), team })
                values[side] += data.snap.Has(kind, id, VIEWS[side]) ? 1 : 0;
        // Another faction's character may have done one that both can do, but it doesn't count here.
        Progress::Rules::KeepFaction(values, ach->requiredFaction, horde);
        values[Counters::SIDE_ALL] = values[team];
        Progress::Rules::MarkEarned(values, DoneMask(data.snap, Account::KIND_ACHIEVEMENT, ach->ID), need);
        return true;
    }

    // Recipes that the account's characters know together, both factions': how many are asked for and how many each side has.
    bool RecipeProgress(Data const& data, AchievementEntry const* ach, uint32& need, Values& values)
    {
        need = ProfessionGoals::NeedOf(ach->ID);
        if (!need)
            return false;
        values = {};
        for (uint32 spell : ProfessionGoals::RecipesOf(ach->ID))
            AddTo(values, data.snap, Account::KIND_SPELL, spell);
        for (uint64& value : values)
            value = std::min<uint64>(value, need);
        Progress::Rules::MarkEarned(values, DoneMask(data.snap, Account::KIND_ACHIEVEMENT, ach->ID), need);
        return true;
    }

    // An achievement's progress as one number per side; false when it asks for only one thing.
    bool ProgressOf(Data const& data, AchievementEntry const* ach, uint32& need, uint32& of, Values& values, PerCharacter& each)
    {
        AchievementCriteriaEntryList const* criteria = CriteriaOf(ach);
        if (!criteria || criteria->empty())
            return false;
        of = uint32(criteria->size());
        values = {};
        each.clear();
        if (criteria->size() == 1)
        {
            need = Need(criteria->front());
            values = ValuesOf(data, criteria->front());
            each = EachOf(data, criteria->front());
        }
        else if (ach->flags & ACHIEVEMENT_FLAG_SUMM)
        {
            // The criteria add up to the number each of them names (AchievementMgr::IsCompletedAchievement).
            need = Need(criteria->front());
            bool sets = true; // only known spells and done quests can be put together across characters
            for (AchievementCriteriaEntry const* c : *criteria)
            {
                Values const v = ValuesOf(data, c);
                for (uint8 side = 0; side < Counters::SIDES; ++side)
                    values[side] += v[side];
                for (auto const& [guid, value] : EachOf(data, c))
                    each[guid] += value;
                sets = sets && (SkillLineOf(c) || c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_QUEST_COUNT || c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_QUESTS_IN_ZONE);
            }
            // Counters of different characters on different criteria complete nothing together: together is the best character's sum.
            if (!sets)
                values = BestOf(data.snap, each).value;
        }
        else
        {
            need = ach->count ? ach->count : of;
            for (AchievementCriteriaEntry const* c : *criteria)
            {
                Values const v = ValuesOf(data, c);
                for (uint8 side = 0; side < Counters::SIDES; ++side)
                    values[side] += v[side] >= Need(c) ? 1 : 0;
                for (auto const& [guid, value] : EachOf(data, c))
                    if (value >= Need(c))
                        ++each[guid];
            }
        }
        Progress::Rules::KeepFaction(values, ach->requiredFaction, ViewerIsHorde(data.snap));
        for (Account::Character const& ch : data.snap.characters)
            if (!Progress::Rules::CanEarn(ach->requiredFaction, ch.team == TEAM_HORDE))
                each.erase(ch.guid);
        Progress::Rules::MarkEarned(values, DoneMask(data.snap, Account::KIND_ACHIEVEMENT, ach->ID), need);
        if (std::vector<Account::Done> const* who = data.snap.Who(Account::KIND_ACHIEVEMENT, ach->ID))
            for (Account::Done const& d : *who)
                each[d.guid] = std::max<uint64>(each[d.guid], need);
        return need > 1;
    }

    bool IsMoney(AchievementEntry const* ach)
    {
        AchievementCriteriaEntryList const* criteria = CriteriaOf(ach);
        return criteria && criteria->size() == 1 && (criteria->front()->flags & ACHIEVEMENT_CRITERIA_FLAG_MONEY_COUNTER);
    }

    constexpr uint32 RACES_ALLIANCE = 1101;
    constexpr uint32 RACES_HORDE = 690;

    char QuestFaction(Quest const* quest)
    {
        uint32 const races = quest->GetAllowableRaces();
        bool const alliance = !races || (races & RACES_ALLIANCE);
        bool const horde = !races || (races & RACES_HORDE);
        return alliance == horde ? '-' : alliance ? 'A' : 'H';
    }
}

namespace Journal::Progress
{
    void SendAll(Player* player, std::string const& req)
    {
        Load(player, 0, [req](Player* viewer, Data const& data)
        {
            std::vector<std::string> rows;
            for (uint32 id = 0; id < sAchievementStore.GetNumRows(); ++id)
            {
                AchievementEntry const* ach = sAchievementStore.LookupEntry(id);
                uint32 need = 0, of = 0;
                Values v;
                PerCharacter each;
                std::string sides;
                // No one character is ahead: the bar is what they have together.
                if (Listed(ach) && (ZoneQuests::IsShared(id) || ProfessionGoals::IsShared(id)))
                {
                    if (ProfessionGoals::IsShared(id) ? RecipeProgress(data, ach, need, v) : SharedProgress(data, ach, need, v))
                        rows.push_back(Acore::StringFormat("{},N,{},1,{},{},0,{},0,{},0,{},{},{}", id, need, v[Counters::SIDE_OWN], v[Counters::SIDE_ALLIANCE], v[Counters::SIDE_HORDE], v[Counters::SIDE_ALL], v[Counters::SIDE_ALLIANCE], v[Counters::SIDE_HORDE], v[Counters::SIDE_ALL]));
                    continue;
                }
                if (Listed(ach) && Goals::IsEveryBounty(id))
                {
                    Values needs = {};
                    if (!BountyProgress(data, ach, needs, v, each))
                        continue;
                    need = uint32(needs[Counters::SIDE_ALL]);
                    of = 1;
                    sides = Acore::StringFormat(",{},{}", needs[Counters::SIDE_ALLIANCE], needs[Counters::SIDE_HORDE]);
                }
                else if (!Listed(ach) || !ProgressOf(data, ach, need, of, v, each))
                    continue;
                Best const b = BestOf(data.snap, each);
                rows.push_back(Acore::StringFormat("{},{},{},{},{},{},{},{},{},{},{},{},{},{}", id, IsMoney(ach) ? 'G' : 'N', need, of,
                    b.value[Counters::SIDE_OWN], b.value[Counters::SIDE_ALLIANCE], b.guid[Counters::SIDE_ALLIANCE], b.value[Counters::SIDE_HORDE], b.guid[Counters::SIDE_HORDE],
                    b.value[Counters::SIDE_ALL], b.guid[Counters::SIDE_ALL], v[Counters::SIDE_ALLIANCE], v[Counters::SIDE_HORDE], v[Counters::SIDE_ALL]) + sides);
            }
            Send(viewer, "ACHPR:" + req + ":" + std::to_string(rows.size()));
            SendRows(viewer, "ACHPD:" + req, rows);
            Send(viewer, "ACHPE:" + req);
        });
    }

    void SendCriteria(Player* player, std::string const& req, uint32 achievement)
    {
        if (!Listed(sAchievementStore.LookupEntry(achievement)))
        {
            SendError(player, req, "none");
            return;
        }
        Load(player, achievement, [req, achievement](Player* viewer, Data const& data)
        {
            std::vector<std::string> rows;
            AchievementEntry const* ach = sAchievementStore.LookupEntry(achievement);
            // A SUMM achievement's criteria add up to one number: each is done for a side once that side's best character has the whole number.
            uint32 summ = 0;
            if (ach->flags & ACHIEVEMENT_FLAG_SUMM)
            {
                uint32 need = 0, of = 0;
                Values v;
                PerCharacter each;
                if (ProgressOf(data, ach, need, of, v, each))
                {
                    Best const b = BestOf(data.snap, each);
                    for (uint8 side = 0; side < Counters::SIDES; ++side)
                        if (b.value[side] >= need)
                            summ |= 1u << side;
                }
            }
            if (AchievementCriteriaEntryList const* criteria = CriteriaOf(ach))
            {
                bool const horde = ViewerIsHorde(data.snap);
                bool const all = !(ach->flags & ACHIEVEMENT_FLAG_SUMM) && Rules::EarnedNeedsAll(ach->count, uint32(criteria->size()));
                uint32 const earned = all ? DoneMask(data.snap, Account::KIND_ACHIEVEMENT, achievement) : 0;
                for (AchievementCriteriaEntry const* c : *criteria)
                {
                    Values v = ValuesOf(data, c);
                    Rules::KeepFaction(v, ach->requiredFaction, horde);
                    Rules::MarkEarned(v, earned, Need(c));
                    uint32 mask = summ;
                    if (!(ach->flags & ACHIEVEMENT_FLAG_SUMM))
                        for (uint8 side = 0; side < Counters::SIDES; ++side)
                            if (v[side] >= Need(c))
                                mask |= 1u << side;
                    rows.push_back(Acore::StringFormat("{},{},{},{},{},{}", c->ID, mask, v[0], v[1], v[2], v[3]));
                }
            }
            Send(viewer, "ACHCR:" + req + ":" + std::to_string(achievement) + ":" + std::to_string(rows.size()));
            SendRows(viewer, "ACHCD:" + req, rows);
            Send(viewer, "ACHCE:" + req);
        });
    }

    void SendEligible(Player* player, std::string const& req, uint32 achievement)
    {
        AchievementEntry const* ach = sAchievementStore.LookupEntry(achievement);
        AchievementCriteriaEntryList const* criteria = Listed(ach) ? CriteriaOf(ach) : nullptr;
        if (!criteria || criteria->size() != 1)
        {
            SendError(player, req, "none");
            return;
        }
        Load(player, achievement, [req, achievement](Player* viewer, Data const& data)
        {
            AchievementEntry const* ach = sAchievementStore.LookupEntry(achievement);
            AchievementCriteriaEntry const* c = CriteriaOf(ach)->front();
            bool const horde = ViewerIsHorde(data.snap);
            // What only the other faction can do doesn't count toward an achievement of one faction.
            char const other = ach->requiredFaction == 0 ? 'A' : ach->requiredFaction == 1 ? 'H' : 0;
            auto done = [&](Account::Kind kind, uint32 id) { return Rules::KeepFaction(DoneMask(data.snap, kind, id), ach->requiredFaction, horde); };
            std::vector<std::pair<std::string, std::string>> found; // name, row
            if (ZoneQuests::IsEvery(achievement))
            {
                for (uint32 id : ZoneQuests::QuestsOf(achievement))
                    if (Quest const* quest = sObjectMgr->GetQuestTemplate(id))
                        found.emplace_back(quest->GetTitle(), Acore::StringFormat("Q,{},{},{},{}", id, done(Account::KIND_QUEST, id), QuestFaction(quest), Escape(quest->GetTitle(), 60)));
            }
            else if (ProfessionGoals::IsShared(achievement))
            {
                for (uint32 spell : ProfessionGoals::RecipesOf(achievement))
                    if (SpellInfo const* info = sSpellMgr->GetSpellInfo(spell))
                    {
                        Recipes::Recipe const* r = Recipes::Find(spell);
                        char const side = !r || r->team == Recipes::BOTH_TEAMS ? '-' : r->team == TEAM_HORDE ? 'H' : 'A';
                        std::string const name = DbcString(info->SpellName);
                        found.emplace_back(name, Acore::StringFormat("S,{},{},{},{}", spell, done(Account::KIND_SPELL, spell), side, Escape(name, 60)));
                    }
            }
            else if (uint32 skill = SkillLineOf(c))
            {
                if (auto itr = data.spells.find(skill); itr != data.spells.end())
                    for (uint32 spell : itr->second)
                        if (SpellInfo const* info = sSpellMgr->GetSpellInfo(spell))
                        {
                            std::string const name = DbcString(info->SpellName);
                            found.emplace_back(name, Acore::StringFormat("S,{},{},-,{}", spell, done(Account::KIND_SPELL, spell), Escape(name, 60)));
                        }
            }
            else if (c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_QUESTS_IN_ZONE)
                for (auto const& [id, quest] : sObjectMgr->GetQuestTemplates())
                    if (CountsForZone(quest) && uint32(quest->GetZoneOrSort()) == c->complete_quests_in_zone.zoneID && !quest->GetTitle().empty() && QuestFaction(quest) != other)
                        found.emplace_back(quest->GetTitle(), Acore::StringFormat("Q,{},{},{},{}", id, done(Account::KIND_QUEST, id), QuestFaction(quest), Escape(quest->GetTitle(), 60)));
            std::sort(found.begin(), found.end());
            std::vector<std::string> rows;
            for (auto const& [name, row] : found)
                if (rows.size() < MAX_ELIGIBLE)
                    rows.push_back(row);
            Send(viewer, "ACHLR:" + req + ":" + std::to_string(achievement) + ":" + std::to_string(rows.size()) + ":" + std::to_string(found.size()));
            SendRows(viewer, "ACHLD:" + req, rows);
            Send(viewer, "ACHLE:" + req);
        });
    }

    // The pairs of the core's faction change table that have one name (Chris, 2026-12-25: two names are two achievements, each with a card of its own), then, for what it lacks (the retail modules'), the one achievement of each faction with the same name, category, and points.
    static std::vector<std::pair<uint32, uint32>> BuildPairs()
    {
        std::vector<std::pair<uint32, uint32>> pairs;
        std::set<uint32> paired;
        auto of = [](uint32 id, int32 faction)
        {
            AchievementEntry const* ach = sAchievementStore.LookupEntry(id);
            return Listed(ach) && ach->requiredFaction == faction;
        };
        for (auto const& [alliance, horde] : sObjectMgr->FactionChangeAchievements)
            if (of(alliance, 1) && of(horde, 0))
            {
                if (Lower(DbcString(sAchievementStore.LookupEntry(alliance)->name)) == Lower(DbcString(sAchievementStore.LookupEntry(horde)->name)))
                    pairs.emplace_back(alliance, horde);
                paired.insert({ alliance, horde });
            }
        std::map<std::tuple<std::string, uint32, uint32>, std::array<std::vector<uint32>, 2>> left;
        for (uint32 id = 0; id < sAchievementStore.GetNumRows(); ++id)
            if ((of(id, 0) || of(id, 1)) && !paired.count(id))
            {
                AchievementEntry const* ach = sAchievementStore.LookupEntry(id);
                left[{ DbcString(ach->name), ach->categoryId, ach->points }][ach->requiredFaction].push_back(id);
            }
        for (auto const& [key, ids] : left)
            if (ids[0].size() == 1 && ids[1].size() == 1)
                pairs.emplace_back(ids[1].front(), ids[0].front());
        return pairs;
    }

    void SendPairs(Player* player, std::string const& req)
    {
        static std::vector<std::pair<uint32, uint32>> const pairs = BuildPairs();
        std::vector<std::string> rows;
        for (auto const& [alliance, horde] : pairs)
            rows.push_back(std::to_string(alliance) + "," + std::to_string(horde));
        Send(player, "ACHTR:" + req + ":" + std::to_string(rows.size()));
        SendRows(player, "ACHTD:" + req, rows);
        Send(player, "ACHTE:" + req);
    }
}
