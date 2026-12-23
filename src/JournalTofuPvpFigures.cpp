/*
 * mod-forever-journal, Tofu Worldview fork: the PvP tab's figures, server side: the game's own PvP statistics that its pages show, and the honor gained from duels. Addon side: P.LoadFigures and P.Figure (addon/Journal/TofuPvp.lua), used by World Combat (TofuPvpCombat.lua), Battlegrounds, and Arena.
 *
 *   PVPG:<req>  -> PVPGR:<req>:<rows>, PVPGD rows, PVPGE: each figure for the asking character and for each faction of its account (that character included in its own); the account view adds the two factions
 *       S,<statistic>,<character>,<Horde>,<Alliance>        one of STATISTICS
 *       D,<character>,<Horde>,<Alliance>                    honor gained from duels won
 *
 * Statistics are the game's own (counter achievements), read from their criteria's progress: the asking character's from memory, the others' from character_achievement_progress as of their last save. A statistic with several criteria is their sum, as the client shows it.
 *
 * Honor from duels: the core pays the winner HonorPointsAfterDuel times Rate.Honor (Player::DuelComplete, Player::RewardHonor) and keeps no total, so it is recorded here from the day this was built, in core's shared record table (KIND_DUEL_HONOR, id 0). OnPlayerDuelEnd runs just before the honor is paid, so the amount is worked out as RewardHonor does. A duel whose loser fled pays nothing and is in neither duel statistic.
 *
 * Released under the MIT License.
 */

#include "JournalTofuPvpFigures.h"

#include "AchievementMgr.h"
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
#include <memory>
#include <unordered_map>
#include <vector>

namespace
{
    using namespace Journal;

    // The statistics the PvP pages show (achievement IDs; which page shows which: claude/cj/pvp.md). Left out on purpose: 318 (the core counts every death in it), 383 and 1109 to 1111 (arena honorable kills, which the core never counts), and 1487 and 1488 (killing blows on any creature).
    constexpr uint32 STATISTICS[] =
    {
        319, 320, 381, 1501,                                                    // duels won and lost, world honorable kills, deaths from other players
        839, 840, 382, 1491,                                                    // all battlegrounds: played, won, honorable kills, killing blows
        52, 105, 1115, 1497, 56, 395, 586,                                      // Warsong Gulch: played, won, honorable kills, killing blows, deaths, flags captured, flags returned
        55, 51, 1114, 1496, 59,                                                 // Arathi Basin: played, won, honorable kills, killing blows, deaths
        53, 49, 1113, 1495, 57, 394, 393,                                       // Alterac Valley: the same five, towers captured, towers defended
        54, 50, 1112, 1498, 1106, 585,                                          // Eye of the Storm: the same five, flags captured
        1549, 1550, 1486, 1499, 1500,                                           // Strand of the Ancients: the same five
        4096, 4097, 4779, 4777,                                                 // Isle of Conquest: played, won, honorable kills, killing blows (the game counts no deaths there)
        1492, 1493, 1494, 1057, 1107, 1108,                                     // arena, 2v2, 3v3, and 5v5: killing blows, then deaths
    };

    // Whose figure: the asking character's, or a faction's.
    enum Column : uint8 { COL_CHARACTER = 0, COL_HORDE, COL_ALLIANCE, COL_COUNT };
    using Figures = std::array<uint64, COL_COUNT>;

    struct Statistic
    {
        uint32 id = 0;
        std::vector<AchievementCriteriaEntry const*> criteria;
    };

    // STATISTICS with their criteria, once; one that the server's data lacks is logged and left out.
    std::vector<Statistic> const& Statistics()
    {
        static std::vector<Statistic> const statistics = []()
        {
            std::vector<Statistic> out;
            for (uint32 id : STATISTICS)
            {
                AchievementEntry const* a = sAchievementStore.LookupEntry(id);
                AchievementCriteriaEntryList const* list = sAchievementMgr->GetAchievementCriteriaByAchievement(id);
                if (!a || !(a->flags & ACHIEVEMENT_FLAG_COUNTER) || !list || list->empty())
                {
                    LOG_ERROR("module", "mod-forever-journal: PvP tab: {} is not a statistic with criteria; its figure shows 0", id);
                    continue;
                }
                Statistic s;
                s.id = id;
                s.criteria.assign(list->begin(), list->end());
                out.push_back(std::move(s));
            }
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

    std::string Row(Figures const& f)
    {
        return std::to_string(f[COL_CHARACTER]) + "," + std::to_string(f[COL_HORDE]) + "," + std::to_string(f[COL_ALLIANCE]);
    }

    // Every row of the answer. progress: by guid, the asking character's too.
    std::vector<std::string> Rows(Account::Snapshot const& snap, std::unordered_map<uint32, Progress> const& progress, std::unordered_map<uint32, uint64> const& honor)
    {
        // Adds a character's value to its own column and its faction's.
        auto add = [&snap](Figures& f, Account::Character const& c, uint64 value)
        {
            f[c.team == TEAM_HORDE ? COL_HORDE : COL_ALLIANCE] += value;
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
                    value += ValueOf(itr->second, criterion->ID);
                add(f, c, value);
            }
            rows.push_back("S," + std::to_string(s.id) + "," + Row(f));
        }

        Figures duels{};
        for (Account::Character const& c : snap.characters)
            if (auto itr = honor.find(c.guid); itr != honor.end())
                add(duels, c, itr->second);
        rows.push_back("D," + Row(duels));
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

namespace Journal::PvpFigures
{
    void Handle(Player* player, std::string const& req)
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
