/*
 * mod-forever-journal, Tofu Worldview fork: progress toward achievements by character, faction, and account (JournalTofuProgress.h, claude/cj/achievements.md).
 *
 *   ACHP:<req>                -> ACHPR:<req>:<rows>, ACHPD rows, ACHPE   every achievement that asks for more than one of something
 *       row  <id>,<kind>,<need>,<of>,<own>,<Alliance>,<Horde>,<account>
 *            kind  N a number, G copper; need: how many it asks for; of: how many criteria it has (more than need: any of them count, as the 74 tabards of Ten Tabards)
 *   ACHC:<req>:<achievement>  -> ACHCR:<req>:<achievement>:<rows>, ACHCD rows, ACHCE   each criterion of one achievement
 *       row  <criterion>,<done>,<own>,<Alliance>,<Horde>,<account>
 *   ACHL:<req>:<achievement>  -> ACHLR:<req>:<achievement>:<rows>:<total>, ACHLD rows, ACHLE   what counts toward a criterion that only gives a number: the quests of a zone, the recipes of a profession
 *       row  <kind Q quest, S spell>,<id>,<done>,<faction A, H, or ->,<name>
 *   done is a mask: 1 the viewer, 2 the account's Alliance characters, 4 its Horde characters, 8 the account
 *
 * The account's progress is the union of what its characters have: mounts, pets, recipes, and quests count once however many characters have them. Counters (kills, honor, gold) add up, and records and levels take the best (JournalTofuCounters.h). An achievement can therefore reach its number on the account before any single character has earned it.
 *
 * Released under the MIT License.
 */

#include "JournalTofuProgress.h"
#include "Journal.h"
#include "JournalAccount.h"
#include "JournalTofuCounters.h"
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
#include <vector>

namespace
{
    using namespace Journal;

    constexpr std::size_t MAX_ELIGIBLE = 400;

    using Values = std::array<uint64, Counters::SIDES>;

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

    // How much a criterion asks for (AchievementMgr::IsCompletedCriteria).
    uint32 Need(AchievementCriteriaEntry const* c)
    {
        if (c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_LEARN_SKILL_LEVEL)
            return c->learn_skill_level.skillLevel * 75;
        return std::max<uint32>(1, c->raw.count);
    }

    // The core's test for a quest that counts toward its zone's achievement.
    bool CountsForZone(Quest const* quest)
    {
        return quest && quest->GetZoneOrSort() > 0 && !quest->HasSpecialFlag(QUEST_SPECIAL_FLAGS_NO_LOREMASTER_COUNT);
    }

    struct Data
    {
        Counters::Table counters;
        Account::Snapshot snap;                      // KIND_SPELL and KIND_QUEST
        std::map<uint32, std::set<uint32>> spells;   // by skill line
        std::map<uint32, Values> known;              // unique spells known, by skill line
        std::map<uint32, Values> zones;              // unique quests done, by zone
        Values quests = {};                          // unique quests done
    };

    void AddTo(Values& values, Account::Snapshot const& snap, Account::Kind kind, uint32 id)
    {
        for (uint8 side = 0; side < Counters::SIDES; ++side)
            if (snap.Has(kind, id, VIEWS[side]))
                ++values[side];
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
        Values out;
        for (uint8 side = 0; side < Counters::SIDES; ++side)
            out[side] = data.counters.Value(c, Counters::Side(side));
        return out;
    }

    // Reads what the achievements (one, or every listed one for 0) need, then calls back on the viewer's session.
    void Load(Player* player, uint32 achievement, std::function<void(Player*, Data const&)> callback)
    {
        auto data = std::make_shared<Data>();
        bool quests = false;
        auto collect = [&](AchievementEntry const* ach)
        {
            if (!Listed(ach))
                return;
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

        std::set<uint32> ids;
        if (!data->spells.empty())
            for (uint32 i = 0; i < sSkillLineAbilityStore.GetNumRows(); ++i)
                if (SkillLineAbilityEntry const* sla = sSkillLineAbilityStore.LookupEntry(i))
                    if (auto itr = data->spells.find(sla->SkillLine); itr != data->spells.end())
                    {
                        itr->second.insert(sla->Spell);
                        ids.insert(sla->Spell);
                    }

        Account::Request request;
        if (!ids.empty())
            request.push_back({ Account::KIND_SPELL, std::vector<uint32>(ids.begin(), ids.end()) });
        if (quests)
            request.push_back({ Account::KIND_QUEST, {} });

        Account::Load(player, request, [data, callback](Player* viewer, Account::Snapshot const& snap)
        {
            data->snap = snap;
            for (auto const& [skill, spells] : data->spells)
                for (uint32 spell : spells)
                    AddTo(data->known[skill], snap, Account::KIND_SPELL, spell);
            for (auto const& [id, who] : snap.done[Account::KIND_QUEST])
            {
                AddTo(data->quests, snap, Account::KIND_QUEST, id);
                Quest const* quest = sObjectMgr->GetQuestTemplate(id);
                if (CountsForZone(quest))
                    AddTo(data->zones[uint32(quest->GetZoneOrSort())], snap, Account::KIND_QUEST, id);
            }
            Counters::Load(viewer, [data, callback](Player* current, Counters::Table const& counters)
            {
                data->counters = counters;
                callback(current, *data);
            });
        });
    }

    // An achievement's progress as one number per side; false when it asks for only one thing.
    bool ProgressOf(Data const& data, AchievementEntry const* ach, uint32& need, uint32& of, Values& values)
    {
        AchievementCriteriaEntryList const* criteria = CriteriaOf(ach);
        if (!criteria || criteria->empty())
            return false;
        of = uint32(criteria->size());
        values = {};
        if (criteria->size() == 1)
        {
            need = Need(criteria->front());
            values = ValuesOf(data, criteria->front());
        }
        else if (ach->flags & ACHIEVEMENT_FLAG_SUMM)
        {
            // The criteria add up to the number each of them names (AchievementMgr::IsCompletedAchievement).
            need = Need(criteria->front());
            for (AchievementCriteriaEntry const* c : *criteria)
            {
                Values const v = ValuesOf(data, c);
                for (uint8 side = 0; side < Counters::SIDES; ++side)
                    values[side] += v[side];
            }
        }
        else
        {
            need = ach->count ? ach->count : of;
            for (AchievementCriteriaEntry const* c : *criteria)
            {
                Values const v = ValuesOf(data, c);
                for (uint8 side = 0; side < Counters::SIDES; ++side)
                    values[side] += v[side] >= Need(c) ? 1 : 0;
            }
        }
        return need > 1;
    }

    bool IsMoney(AchievementEntry const* ach)
    {
        AchievementCriteriaEntryList const* criteria = CriteriaOf(ach);
        return criteria && criteria->size() == 1 && (criteria->front()->flags & ACHIEVEMENT_CRITERIA_FLAG_MONEY_COUNTER);
    }

    uint32 DoneMask(Account::Snapshot const& snap, Account::Kind kind, uint32 id)
    {
        uint32 mask = 0;
        for (uint8 side = 0; side < Counters::SIDES; ++side)
            if (snap.Has(kind, id, VIEWS[side]))
                mask |= 1u << side;
        return mask;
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
                if (Listed(ach) && ProgressOf(data, ach, need, of, v))
                    rows.push_back(Acore::StringFormat("{},{},{},{},{},{},{},{}", id, IsMoney(ach) ? 'G' : 'N', need, of, v[0], v[1], v[2], v[3]));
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
            if (AchievementCriteriaEntryList const* criteria = CriteriaOf(sAchievementStore.LookupEntry(achievement)))
                for (AchievementCriteriaEntry const* c : *criteria)
                {
                    Values const v = ValuesOf(data, c);
                    uint32 mask = 0;
                    for (uint8 side = 0; side < Counters::SIDES; ++side)
                        if (v[side] >= Need(c))
                            mask |= 1u << side;
                    rows.push_back(Acore::StringFormat("{},{},{},{},{},{}", c->ID, mask, v[0], v[1], v[2], v[3]));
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
            AchievementCriteriaEntry const* c = CriteriaOf(sAchievementStore.LookupEntry(achievement))->front();
            std::vector<std::pair<std::string, std::string>> found; // name, row
            if (uint32 skill = SkillLineOf(c))
            {
                if (auto itr = data.spells.find(skill); itr != data.spells.end())
                    for (uint32 spell : itr->second)
                        if (SpellInfo const* info = sSpellMgr->GetSpellInfo(spell))
                        {
                            std::string const name = DbcString(info->SpellName);
                            found.emplace_back(name, Acore::StringFormat("S,{},{},-,{}", spell, DoneMask(data.snap, Account::KIND_SPELL, spell), Escape(name, 60)));
                        }
            }
            else if (c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_QUESTS_IN_ZONE)
                for (auto const& [id, quest] : sObjectMgr->GetQuestTemplates())
                    if (CountsForZone(quest) && uint32(quest->GetZoneOrSort()) == c->complete_quests_in_zone.zoneID && !quest->GetTitle().empty())
                        found.emplace_back(quest->GetTitle(), Acore::StringFormat("Q,{},{},{},{}", id, DoneMask(data.snap, Account::KIND_QUEST, id), QuestFaction(quest), Escape(quest->GetTitle(), 60)));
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
}
