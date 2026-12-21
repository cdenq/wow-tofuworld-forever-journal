/*
 * mod-forever-journal, Tofu Worldview fork: the Statistics sub-tab of Accomplishments (claude/cj/achievements.md), server side. Addon side: addon/Journal/TofuStatistics.lua.
 *
 * The client gives this character's own values (GetStatistic). What it cannot know is the rest of the account:
 *
 *   STAT:<req>  -> STATR:<req>:<rows>, STATD rows, STATE   every statistic with a value on some character of the account
 *       row  <id>,<kind>,<Alliance>,<Horde>,<account>
 *            kind  N a number, G copper, M the criterion that leads (its id; the client has its name), 0 when nothing counted
 *
 * A statistic is a counter achievement; its value comes from its criteria's counters (character_achievement_progress), put together as Achievement.dbc's flags say: SUMM adds the criteria, MAX_USED names the one with the most, REQ_COUNT counts the finished ones, and otherwise there is one that matters. How counters of several characters go together: JournalTofuCounters.h. Averages per day (AVERAGE) have no account value and are left out.
 *
 * Released under the MIT License.
 */

#include "Journal.h"
#include "JournalTofu.h"
#include "JournalTofuCounters.h"
#include "AchievementMgr.h"
#include "DBCStores.h"
#include "Player.h"
#include "StringFormat.h"
#include <algorithm>
#include <vector>

namespace
{
    using namespace Journal;

    bool IsStatistic(AchievementEntry const* ach)
    {
        return ach && (ach->flags & ACHIEVEMENT_FLAG_COUNTER) && !(ach->flags & (ACHIEVEMENT_FLAG_HIDDEN | ACHIEVEMENT_FLAG_AVERAGE));
    }

    // The value of one side; for MAX_USED the id of the leading criterion.
    uint64 StatisticValue(Counters::Table const& counters, AchievementEntry const* ach, AchievementCriteriaEntryList const& criteria, Counters::Side side)
    {
        uint64 out = 0;
        uint64 lead = 0;
        for (AchievementCriteriaEntry const* c : criteria)
        {
            uint64 const value = counters.Value(c, side);
            if (ach->flags & ACHIEVEMENT_FLAG_MAX_USED)
            {
                if (value > lead)
                {
                    lead = value;
                    out = c->ID;
                }
            }
            else if (ach->flags & ACHIEVEMENT_FLAG_REQ_COUNT)
                out += value >= std::max<uint32>(1, c->raw.count) ? 1 : 0;
            else if (ach->flags & ACHIEVEMENT_FLAG_SUMM)
                out += value;
            else
                out = std::max(out, value);
        }
        return out;
    }

    template <typename Fn>
    void ForEachStatistic(Fn fn)
    {
        for (uint32 id = 0; id < sAchievementStore.GetNumRows(); ++id)
        {
            AchievementEntry const* ach = sAchievementStore.LookupEntry(id);
            if (!IsStatistic(ach))
                continue;
            if (AchievementCriteriaEntryList const* criteria = sAchievementMgr->GetAchievementCriteriaByAchievement(ach->refAchievement ? ach->refAchievement : ach->ID))
                fn(ach, *criteria);
        }
    }

    void SendStatistics(Player* player, std::string const& req, Counters::Table const& counters)
    {
        std::vector<std::string> rows;
        ForEachStatistic([&](AchievementEntry const* ach, AchievementCriteriaEntryList const& criteria)
        {
            uint64 const all = StatisticValue(counters, ach, criteria, Counters::SIDE_ALL);
            if (!all)
                return;
            bool const money = std::any_of(criteria.begin(), criteria.end(), [](AchievementCriteriaEntry const* c) { return (c->flags & ACHIEVEMENT_CRITERIA_FLAG_MONEY_COUNTER) != 0; });
            char const kind = (ach->flags & ACHIEVEMENT_FLAG_MAX_USED) ? 'M' : money ? 'G' : 'N';
            rows.push_back(Acore::StringFormat("{},{},{},{},{}", ach->ID, kind, StatisticValue(counters, ach, criteria, Counters::SIDE_ALLIANCE), StatisticValue(counters, ach, criteria, Counters::SIDE_HORDE), all));
        });
        Send(player, "STATR:" + req + ":" + std::to_string(rows.size()));
        SendRows(player, "STATD:" + req, rows);
        Send(player, "STATE:" + req);
    }

    void HandleStatistics(Player* player, std::string_view command, std::string const& req, std::vector<std::string_view> const& /*args*/)
    {
        if (command != "STAT")
        {
            SendError(player, req, "unknown");
            return;
        }
        Counters::Load(player, [req](Player* viewer, Counters::Table const& counters) { SendStatistics(viewer, req, counters); });
    }
}

void AddJournalTofuStatistics()
{
    Journal::RegisterCommand("STAT", HandleStatistics, 2.0f);
}
