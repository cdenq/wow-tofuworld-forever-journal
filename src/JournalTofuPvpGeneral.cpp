/*
 * mod-forever-journal, Tofu Worldview fork: the PvP tab's General sub-tab, server side. Addon side: addon/Journal/TofuPvpGeneral.lua. Its achievements are boxes DUEL, COMBAT, and LEADERS of PVPA (JournalTofuPvpProgress.cpp).
 *
 *   PVPG:<req>  -> PVPGR:<req>:<rows>, PVPGD rows, PVPGE: each figure for the asking character and for each faction of its account (that character included in its own); the account view adds the two factions
 *       S,<statistic>,<character>,<Horde>,<Alliance>,<best 0/1>               a statistic of the game's Player vs. Player category or a subcategory; best 1: the highest of the characters (ratings), which the account view compares instead of adding
 *       M,<statistic>,<character>,<Horde>,<Alliance>,<account>                Battleground played the most (2396) and won the most (2397): a battleground's name, or - without a game
 *       D,<character>,<Horde>,<Alliance>                                      honor gained from duels won
 *
 * Statistics are the game's own (counter achievements), read from their criteria's progress: the asking character's from memory, the others' from character_achievement_progress as of their last save. A statistic with several criteria is their sum, as the client shows it. The two "the most" statistics have no criteria; the client works them out from its own character, so they are worked out here from the criteria of Battlegrounds played (839) and won (840), one per battleground. Names and order come from the client.
 *
 * Honor from duels: the core pays the winner HonorPointsAfterDuel times Rate.Honor (Player::DuelComplete, Player::RewardHonor) and keeps no total, so it is recorded here from the day this was built, in core's shared record table (KIND_DUEL_HONOR, id 0). OnPlayerDuelEnd runs just before the honor is paid, so the amount is worked out as RewardHonor does. A duel whose loser fled pays nothing and is in neither duel statistic.
 *
 * Released under the MIT License.
 */

#include "JournalTofuPvpGeneral.h"

#include "AchievementMgr.h"
#include "Battleground.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "Journal.h"
#include "JournalAccount.h"
#include "Log.h"
#include "Player.h"
#include "ScriptMgr.h"
#include "World.h"
#include "WorldSession.h"
#include <algorithm>
#include <array>
#include <map>
#include <memory>
#include <unordered_map>
#include <vector>

namespace
{
    using namespace Journal;

    constexpr uint32 CAT_STATISTICS = 1;
    constexpr uint32 CAT_STATISTICS_PVP = 21;

    // The statistics that name a battleground, and the ones whose criteria they are worked out from.
    struct Most { uint32 statistic; uint32 source; };
    constexpr Most MOSTS[] = { { 2396, 839 }, { 2397, 840 } };

    // Whose figure: the asking character's, or a faction's.
    enum Column : uint8 { COL_CHARACTER = 0, COL_HORDE, COL_ALLIANCE, COL_COUNT };
    using Figures = std::array<uint64, COL_COUNT>;

    struct Statistic
    {
        uint32 id = 0;
        bool best = false;
        std::vector<AchievementCriteriaEntry const*> criteria;
    };

    bool UnderPvp(uint32 category)
    {
        for (uint8 depth = 0; depth < 8; ++depth)
        {
            if (category == CAT_STATISTICS_PVP)
                return true;
            AchievementCategoryEntry const* c = sAchievementCategoryStore.LookupEntry(category);
            if (!c || c->parentCategory < 0)
                return false;
            category = uint32(c->parentCategory);
        }
        return false;
    }

    // Every statistic with criteria under Player vs. Player, once.
    std::vector<Statistic> const& Statistics()
    {
        static std::vector<Statistic> const statistics = []()
        {
            AchievementCategoryEntry const* pvp = sAchievementCategoryStore.LookupEntry(CAT_STATISTICS_PVP);
            if (!pvp || uint32(pvp->parentCategory) != CAT_STATISTICS)
                LOG_ERROR("module", "mod-forever-journal: PvP tab: statistics category {} is not a child of Statistics ({}); General's figures may be missing", CAT_STATISTICS_PVP, CAT_STATISTICS);
            std::vector<Statistic> out;
            for (uint32 id = 0; id < sAchievementStore.GetNumRows(); ++id)
            {
                AchievementEntry const* a = sAchievementStore.LookupEntry(id);
                if (!a || !(a->flags & ACHIEVEMENT_FLAG_COUNTER) || !UnderPvp(a->categoryId))
                    continue;
                AchievementCriteriaEntryList const* list = sAchievementMgr->GetAchievementCriteriaByAchievement(id);
                if (!list || list->empty())
                    continue;
                Statistic s;
                s.id = id;
                s.criteria.assign(list->begin(), list->end());
                s.best = std::all_of(s.criteria.begin(), s.criteria.end(), [](AchievementCriteriaEntry const* c)
                {
                    return c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_HIGHEST_TEAM_RATING || c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_HIGHEST_PERSONAL_RATING;
                });
                out.push_back(std::move(s));
            }
            LOG_INFO("module", "mod-forever-journal: PvP tab: {} PvP statistics", out.size());
            return out;
        }();
        return statistics;
    }

    // One character's progress, by criterion.
    using Progress = std::unordered_map<uint32, uint64>;

    uint64 ValueOf(Progress const& progress, uint32 criterion)
    {
        auto itr = progress.find(criterion);
        return itr == progress.end() ? 0 : itr->second;
    }

    std::string Row(char kind, uint32 id, Figures const& f)
    {
        return std::string(1, kind) + "," + std::to_string(id) + "," + std::to_string(f[COL_CHARACTER]) + "," + std::to_string(f[COL_HORDE]) + "," + std::to_string(f[COL_ALLIANCE]);
    }

    // The battleground with the highest count of a column; - without a game. column COL_COUNT: both factions together.
    std::string MostPlayed(std::vector<std::pair<uint32, Figures>> const& maps, uint8 column)
    {
        uint32 best = 0;
        uint64 most = 0;
        for (auto const& [map, f] : maps)
        {
            uint64 const value = column == COL_COUNT ? f[COL_HORDE] + f[COL_ALLIANCE] : f[column];
            if (value > most)
            {
                most = value;
                best = map;
            }
        }
        return most ? Escape(Index::MapName(best), 40) : std::string("-");
    }

    // Every row of the answer. progress: by guid, the asking character's too.
    std::vector<std::string> Rows(Account::Snapshot const& snap, std::unordered_map<uint32, Progress> const& progress, std::unordered_map<uint32, uint64> const& honor)
    {
        // Adds a character's value to its own column and its faction's.
        auto add = [&snap](Figures& f, Account::Character const& c, uint64 value, bool best)
        {
            uint8 const faction = c.team == TEAM_HORDE ? COL_HORDE : COL_ALLIANCE;
            f[faction] = best ? std::max(f[faction], value) : f[faction] + value;
            if (c.guid == snap.viewer)
                f[COL_CHARACTER] = value;
        };

        std::vector<std::string> rows;
        for (Statistic const& s : Statistics())
        {
            Figures f{};
            for (Account::Character const& c : snap.characters)
            {
                auto itr = progress.find(c.guid);
                if (itr == progress.end())
                    continue;
                uint64 value = 0;
                for (AchievementCriteriaEntry const* criterion : s.criteria)
                    value = s.best ? std::max(value, ValueOf(itr->second, criterion->ID)) : value + ValueOf(itr->second, criterion->ID);
                add(f, c, value, s.best);
            }
            rows.push_back(Row('S', s.id, f) + (s.best ? ",1" : ",0"));
        }

        for (Most const& m : MOSTS)
        {
            std::vector<std::pair<uint32, Figures>> maps;
            if (AchievementCriteriaEntryList const* list = sAchievementMgr->GetAchievementCriteriaByAchievement(m.source))
                for (AchievementCriteriaEntry const* criterion : *list)
                {
                    uint32 const map = criterion->requiredType == ACHIEVEMENT_CRITERIA_TYPE_WIN_BG ? criterion->win_bg.bgMapID : criterion->complete_battleground.mapID;
                    Figures f{};
                    for (Account::Character const& c : snap.characters)
                        if (auto itr = progress.find(c.guid); itr != progress.end())
                            add(f, c, ValueOf(itr->second, criterion->ID), false);
                    maps.emplace_back(map, f);
                }
            rows.push_back("M," + std::to_string(m.statistic) + "," + MostPlayed(maps, COL_CHARACTER) + "," + MostPlayed(maps, COL_HORDE) + "," + MostPlayed(maps, COL_ALLIANCE) + "," + MostPlayed(maps, COL_COUNT));
        }

        Figures duels{};
        for (Account::Character const& c : snap.characters)
            if (auto itr = honor.find(c.guid); itr != honor.end())
                add(duels, c, itr->second, false);
        rows.push_back("D," + std::to_string(duels[COL_CHARACTER]) + "," + std::to_string(duels[COL_HORDE]) + "," + std::to_string(duels[COL_ALLIANCE]));
        return rows;
    }

    // The honor the core is about to pay the winner of a duel (Player::RewardHonor without a victim), at most what still fits under the honor cap.
    uint32 DuelHonor(Player* winner)
    {
        uint32 const amount = sWorld->getIntConfig(CONFIG_HONOR_AFTER_DUEL);
        if (!amount || winner->InArena() || winner->HasAura(SPELL_AURA_PLAYER_INACTIVE))
            return 0;
        uint32 const paid = uint32(float(amount) * sWorld->getRate(RATE_HONOR));
        uint32 const cap = sWorld->getIntConfig(CONFIG_MAX_HONOR_POINTS);
        uint32 const held = winner->GetHonorPoints();
        return held >= cap ? 0 : std::min(paid, cap - held);
    }

    class JournalTofuPvpDuels : public PlayerScript
    {
    public:
        JournalTofuPvpDuels() : PlayerScript("JournalTofuPvpDuels", { PLAYERHOOK_ON_DUEL_END }) { }

        // Map threads. Record leaves out random and addclass bots; a duel against one counts for its winner.
        void OnPlayerDuelEnd(Player* winner, Player* /*loser*/, DuelCompleteType type) override
        {
            if (winner && type == DUEL_WON)
                Account::Record(winner, Account::KIND_DUEL_HONOR, 0, DuelHonor(winner));
        }
    };
}

namespace Journal::PvpGeneral
{
    void HandleStatistics(Player* player, std::string const& req)
    {
        Account::Load(player, {}, [req](Player* viewer, Account::Snapshot const& snap)
        {
            if (!viewer)
                return;
            auto progress = std::make_shared<std::unordered_map<uint32, Progress>>();
            auto roster = std::make_shared<Account::Snapshot>(snap);
            std::string guids, others, criteria;
            auto join = [](std::string& list, uint32 id) { list += (list.empty() ? "" : ",") + std::to_string(id); };
            for (Account::Character const& c : snap.characters)
            {
                join(guids, c.guid);
                if (c.guid != snap.viewer)
                    join(others, c.guid);
            }
            if (guids.empty())
                join(guids, snap.viewer);
            Progress& own = (*progress)[snap.viewer];
            AchievementMgr* mgr = viewer->GetAchievementMgr();
            for (Statistic const& s : Statistics())
                for (AchievementCriteriaEntry const* criterion : s.criteria)
                {
                    join(criteria, criterion->ID);
                    if (CriteriaProgress const* p = mgr ? mgr->GetCriteriaProgress(criterion) : nullptr)
                        own[criterion->ID] = p->counter;
                }

            // Two parts with the same columns: 1 the duel honor (guid, 0, count), 2 the statistics' progress of the characters but the viewer (guid, criterion, counter).
            std::string query = Acore::StringFormat("SELECT CAST(1 AS UNSIGNED), CAST(`guid` AS UNSIGNED), CAST(0 AS UNSIGNED), CAST(`count` AS UNSIGNED) FROM `mod_forever_journal_tofu_account_record` WHERE `guid` IN ({}) AND `kind` = {}",
                guids, uint32(Account::KIND_DUEL_HONOR));
            if (!others.empty() && !criteria.empty())
                query += Acore::StringFormat(" UNION ALL SELECT CAST(2 AS UNSIGNED), CAST(`guid` AS UNSIGNED), CAST(`criteria` AS UNSIGNED), CAST(`counter` AS UNSIGNED) FROM `character_achievement_progress` WHERE `guid` IN ({}) AND `criteria` IN ({})", others, criteria);

            // This callback runs on the same session, so the session outlives it; the character may have changed.
            WorldSession* session = viewer->GetSession();
            session->GetQueryProcessor().AddCallback(CharacterDatabase.AsyncQuery(query).WithCallback([session, req, roster, progress](QueryResult result)
            {
                Player* asker = session->GetPlayer();
                if (!asker || asker->GetGUID().GetCounter() != roster->viewer)
                    return;
                std::unordered_map<uint32, uint64> honor;
                if (result)
                    do
                    {
                        Field* f = result->Fetch();
                        uint32 const guid = uint32(f[1].Get<uint64>());
                        if (f[0].Get<uint64>() == 1)
                            honor[guid] += f[3].Get<uint64>();
                        else
                            (*progress)[guid][uint32(f[2].Get<uint64>())] = f[3].Get<uint64>();
                    } while (result->NextRow());
                std::vector<std::string> const rows = Rows(*roster, *progress, honor);
                Send(asker, "PVPGR:" + req + ":" + std::to_string(rows.size()));
                SendRows(asker, "PVPGD:" + req, rows);
                Send(asker, "PVPGE:" + req);
            }));
        });
    }

    void AddScripts()
    {
        new JournalTofuPvpDuels();
    }
}
