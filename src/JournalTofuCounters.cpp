/*
 * mod-forever-journal, Tofu Worldview fork: the achievement counters of a whole account (JournalTofuCounters.h).
 *
 * Released under the MIT License.
 */

#include "JournalTofuCounters.h"
#include "AchievementMgr.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "Player.h"
#include "QueryResult.h"
#include "StringFormat.h"
#include "WorldSession.h"
#include <algorithm>
#include <utility>

namespace
{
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
}

namespace Journal::Counters
{
    void Counter::Add(uint32 value)
    {
        sum += value;
        best = std::max(best, value);
    }

    uint64 Table::Value(AchievementCriteriaEntry const* c, Side side) const
    {
        if (side == SIDE_OWN)
        {
            auto mine = own.find(c->ID);
            return mine != own.end() ? mine->second : 0;
        }
        auto itr = byCriterion.find(c->ID);
        if (itr == byCriterion.end())
            return 0;
        Counter const& a = itr->second[TEAM_ALLIANCE];
        Counter const& h = itr->second[TEAM_HORDE];
        if (IsBest(c->requiredType))
            return side == SIDE_ALLIANCE ? a.best : side == SIDE_HORDE ? h.best : std::max(a.best, h.best);
        return side == SIDE_ALLIANCE ? a.sum : side == SIDE_HORDE ? h.sum : a.sum + h.sum;
    }

    void Load(Player* viewer, std::function<void(Player*, Table const&)> callback)
    {
        WorldSession* session = viewer->GetSession();
        ObjectGuid const guid = viewer->GetGUID();
        std::string const query = Acore::StringFormat(
            "SELECT CAST(c.`guid` AS UNSIGNED), CAST(c.`race` AS UNSIGNED), CAST(p.`criteria` AS UNSIGNED), CAST(p.`counter` AS UNSIGNED) FROM `character_achievement_progress` p "
            "JOIN `characters` c ON c.`guid` = p.`guid` WHERE c.`account` = {} AND c.`deleteInfos_Name` IS NULL AND c.`guid` <> {}",
            session->GetAccountId(), guid.GetCounter());
        session->GetQueryProcessor().AddCallback(CharacterDatabase.AsyncQuery(query).WithCallback([session, guid, callback = std::move(callback)](QueryResult result)
        {
            Player* player = session->GetPlayer();
            if (!player || player->GetGUID() != guid)
                return;
            Table table;
            if (result)
            {
                do
                {
                    Field* f = result->Fetch();
                    TeamId const team = Player::TeamIdForRace(uint8(f[1].Get<uint64>()));
                    uint32 const criterion = uint32(f[2].Get<uint64>());
                    uint32 const counter = uint32(f[3].Get<uint64>());
                    table.byCriterion[criterion][team == TEAM_HORDE ? TEAM_HORDE : TEAM_ALLIANCE].Add(counter);
                    table.byCharacter[criterion][uint32(f[0].Get<uint64>())] = counter;
                } while (result->NextRow());
            }
            uint8 const mine = Player::TeamIdForRace(player->getRace(true)) == TEAM_HORDE ? TEAM_HORDE : TEAM_ALLIANCE;
            for (uint32 i = 0; i < sAchievementCriteriaStore.GetNumRows(); ++i)
                if (AchievementCriteriaEntry const* c = sAchievementCriteriaStore.LookupEntry(i))
                    if (CriteriaProgress const* progress = player->GetAchievementMgr()->GetCriteriaProgress(c))
                    {
                        table.byCriterion[c->ID][mine].Add(progress->counter);
                        table.own[c->ID] = progress->counter;
                        table.byCharacter[c->ID][guid.GetCounter()] = progress->counter;
                    }
            callback(player, table);
        }));
    }
}
