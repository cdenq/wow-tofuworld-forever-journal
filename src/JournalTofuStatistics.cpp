/*
 * mod-forever-journal, Tofu Worldview fork: the Statistics sub-tab of Accomplishments (claude/cj/achievements.md), server side. Addon side: addon/Journal/TofuStatistics.lua.
 *
 * The client gives this character's own values (GetStatistic). What it cannot know is the rest of the account:
 *
 *   STAT:<req>  -> STATR:<req>:<rows>, STATD rows, STATE   every statistic with a value on some character of the account
 *       row  <id>,<kind>,<Alliance>,<Horde>,<account>
 *            kind  N a number, G copper, M the criterion that leads (its id; the client has its name), 0 when nothing counted
 *
 * A statistic is a counter achievement; its value comes from its criteria's counters (character_achievement_progress), put together as Achievement.dbc's flags say: SUMM adds the criteria, MAX_USED names the one with the most, REQ_COUNT counts the finished ones, and otherwise there is one that matters. Over several characters a counter adds up, except records and levels (IsBest), where the best one counts. Averages per day (AVERAGE) have no account value and are left out.
 *
 * The viewer's counters come from memory, every other character's from the database, so an online altbot lags until its next save.
 *
 * Released under the MIT License.
 */

#include "Journal.h"
#include "JournalTofu.h"
#include "AchievementMgr.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "Player.h"
#include "QueryResult.h"
#include "StringFormat.h"
#include "WorldSession.h"
#include <algorithm>
#include <array>
#include <set>
#include <unordered_map>
#include <vector>

namespace
{
    using namespace Journal;

    struct Counter
    {
        uint64 sum = 0;
        uint32 best = 0;

        void Add(uint32 value)
        {
            sum += value;
            best = std::max(best, value);
        }
    };

    // By criterion, then TeamId.
    using Counters = std::unordered_map<uint32, std::array<Counter, 2>>;

    enum Side : uint8
    {
        SIDE_ALLIANCE,
        SIDE_HORDE,
        SIDE_ALL
    };

    // Counters that hold a record, a level, or how many of something one character has: the core sets them, it does not add to them.
    bool IsBest(uint32 type)
    {
        switch (type)
        {
            case ACHIEVEMENT_CRITERIA_TYPE_REACH_LEVEL:
            case ACHIEVEMENT_CRITERIA_TYPE_REACH_SKILL_LEVEL:
            case ACHIEVEMENT_CRITERIA_TYPE_LEARN_SKILL_LEVEL:
            case ACHIEVEMENT_CRITERIA_TYPE_FALL_WITHOUT_DYING:
            case ACHIEVEMENT_CRITERIA_TYPE_HIGHEST_TEAM_RATING:
            case ACHIEVEMENT_CRITERIA_TYPE_HIGHEST_PERSONAL_RATING:
            case ACHIEVEMENT_CRITERIA_TYPE_GAIN_REPUTATION:
            case ACHIEVEMENT_CRITERIA_TYPE_GAIN_EXALTED_REPUTATION:
            case ACHIEVEMENT_CRITERIA_TYPE_GAIN_REVERED_REPUTATION:
            case ACHIEVEMENT_CRITERIA_TYPE_GAIN_HONORED_REPUTATION:
            case ACHIEVEMENT_CRITERIA_TYPE_KNOWN_FACTIONS:
            case ACHIEVEMENT_CRITERIA_TYPE_EQUIP_EPIC_ITEM:
            case ACHIEVEMENT_CRITERIA_TYPE_LEARN_SKILLLINE_SPELLS:
            case ACHIEVEMENT_CRITERIA_TYPE_LEARN_SKILL_LINE:
            case ACHIEVEMENT_CRITERIA_TYPE_HIGHEST_AUCTION_BID:
            case ACHIEVEMENT_CRITERIA_TYPE_HIGHEST_AUCTION_SOLD:
            case ACHIEVEMENT_CRITERIA_TYPE_HIGHEST_GOLD_VALUE_OWNED:
            case ACHIEVEMENT_CRITERIA_TYPE_HIGHEST_HEALTH:
            case ACHIEVEMENT_CRITERIA_TYPE_HIGHEST_POWER:
            case ACHIEVEMENT_CRITERIA_TYPE_HIGHEST_STAT:
            case ACHIEVEMENT_CRITERIA_TYPE_HIGHEST_SPELLPOWER:
            case ACHIEVEMENT_CRITERIA_TYPE_HIGHEST_ARMOR:
            case ACHIEVEMENT_CRITERIA_TYPE_HIGHEST_RATING:
            case ACHIEVEMENT_CRITERIA_TYPE_HIGHEST_HIT_DEALT:
            case ACHIEVEMENT_CRITERIA_TYPE_HIGHEST_HIT_RECEIVED:
            case ACHIEVEMENT_CRITERIA_TYPE_HIGHEST_HEAL_CASTED:
            case ACHIEVEMENT_CRITERIA_TYPE_HIGHEST_HEALING_RECEIVED:
                return true;
            default:
                return false;
        }
    }

    bool IsStatistic(AchievementEntry const* ach)
    {
        return ach && (ach->flags & ACHIEVEMENT_FLAG_COUNTER) && !(ach->flags & (ACHIEVEMENT_FLAG_HIDDEN | ACHIEVEMENT_FLAG_AVERAGE));
    }

    uint64 CriterionValue(Counters const& counters, AchievementCriteriaEntry const* c, Side side)
    {
        auto itr = counters.find(c->ID);
        if (itr == counters.end())
            return 0;
        Counter const& a = itr->second[TEAM_ALLIANCE];
        Counter const& h = itr->second[TEAM_HORDE];
        if (IsBest(c->requiredType))
            return side == SIDE_ALLIANCE ? a.best : side == SIDE_HORDE ? h.best : std::max(a.best, h.best);
        return side == SIDE_ALLIANCE ? a.sum : side == SIDE_HORDE ? h.sum : a.sum + h.sum;
    }

    // The value of one side; for MAX_USED the id of the leading criterion.
    uint64 StatisticValue(Counters const& counters, AchievementEntry const* ach, AchievementCriteriaEntryList const& criteria, Side side)
    {
        uint64 out = 0;
        uint64 lead = 0;
        for (AchievementCriteriaEntry const* c : criteria)
        {
            uint64 const value = CriterionValue(counters, c, side);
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

    void SendStatistics(Player* player, std::string const& req, Counters const& counters)
    {
        std::vector<std::string> rows;
        ForEachStatistic([&](AchievementEntry const* ach, AchievementCriteriaEntryList const& criteria)
        {
            uint64 const all = StatisticValue(counters, ach, criteria, SIDE_ALL);
            if (!all)
                return;
            bool const money = std::any_of(criteria.begin(), criteria.end(), [](AchievementCriteriaEntry const* c) { return (c->flags & ACHIEVEMENT_CRITERIA_FLAG_MONEY_COUNTER) != 0; });
            char const kind = (ach->flags & ACHIEVEMENT_FLAG_MAX_USED) ? 'M' : money ? 'G' : 'N';
            rows.push_back(Acore::StringFormat("{},{},{},{},{}", ach->ID, kind, StatisticValue(counters, ach, criteria, SIDE_ALLIANCE), StatisticValue(counters, ach, criteria, SIDE_HORDE), all));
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
        WorldSession* session = player->GetSession();
        ObjectGuid const guid = player->GetGUID();
        std::string const query = Acore::StringFormat(
            "SELECT CAST(c.`race` AS UNSIGNED), CAST(p.`criteria` AS UNSIGNED), CAST(p.`counter` AS UNSIGNED) FROM `character_achievement_progress` p "
            "JOIN `characters` c ON c.`guid` = p.`guid` WHERE c.`account` = {} AND c.`deleteInfos_Name` IS NULL AND c.`guid` <> {}",
            session->GetAccountId(), guid.GetCounter());
        session->GetQueryProcessor().AddCallback(CharacterDatabase.AsyncQuery(query).WithCallback([session, guid, req](QueryResult result)
        {
            Player* viewer = session->GetPlayer();
            if (!viewer || viewer->GetGUID() != guid)
                return;
            Counters counters;
            if (result)
            {
                do
                {
                    Field* f = result->Fetch();
                    TeamId const team = Player::TeamIdForRace(uint8(f[0].Get<uint64>()));
                    counters[uint32(f[1].Get<uint64>())][team == TEAM_HORDE ? TEAM_HORDE : TEAM_ALLIANCE].Add(uint32(f[2].Get<uint64>()));
                } while (result->NextRow());
            }
            uint8 const mine = Player::TeamIdForRace(viewer->getRace(true)) == TEAM_HORDE ? TEAM_HORDE : TEAM_ALLIANCE;
            std::set<uint32> added; // two statistics may count the same criteria (refAchievement)
            ForEachStatistic([&](AchievementEntry const* /*ach*/, AchievementCriteriaEntryList const& criteria)
            {
                for (AchievementCriteriaEntry const* c : criteria)
                    if (!added.insert(c->ID).second)
                        continue;
                    else if (CriteriaProgress const* progress = viewer->GetAchievementMgr()->GetCriteriaProgress(c))
                        counters[c->ID][mine].Add(progress->counter);
            });
            SendStatistics(viewer, req, counters);
        }));
    }
}

void AddJournalTofuStatistics()
{
    Journal::RegisterCommand("STAT", HandleStatistics, 2.0f);
}
