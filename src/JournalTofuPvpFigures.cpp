/*
 * mod-forever-journal, Tofu Worldview fork: the PvP tab's figures, server side: the game's own PvP statistics that its pages show, the counts the Journal keeps itself, and the honor gained from duels. Addon side: P.LoadFigures and P.Figure (addon/Journal/TofuPvp.lua), used by World Combat (TofuPvpCombat.lua), Battlegrounds, and Arena.
 *
 *   PVPG:<req>  -> PVPGR:<req>:<rows>, PVPGD rows, PVPGE: each figure for the asking character and for each faction of its account (that character included in its own); the account view adds the two factions
 *       S,<statistic>,<character>,<Horde>,<Alliance>        one of STATISTICS
 *       D,<character>,<Horde>,<Alliance>                    honor gained from duels won
 *       J,<figure>,<character>,<Horde>,<Alliance>           a count the Journal keeps itself, by Figure (JournalTofuPvpFigures.h); 0 is not sent
 *
 * Statistics are the game's own (counter achievements), read from their criteria's progress: the asking character's from memory, the others' from character_achievement_progress as of their last save. A statistic with several criteria is their sum, as the client shows it.
 *
 * Honor from duels: the core pays the winner HonorPointsAfterDuel times Rate.Honor (Player::DuelComplete, Player::RewardHonor) and keeps no total, so it is recorded here from the day this was built, in core's shared record table (KIND_DUEL_HONOR, id 0). OnPlayerDuelEnd runs just before the honor is paid, so the amount is worked out as RewardHonor does. A duel whose loser fled pays nothing and is in neither duel statistic.
 *
 * The Journal's own counts (KIND_PVP_FIGURE, from the day they were built, 2026-12-23; random and addclass bots are never recorded, and count as players killed and killing):
 *   killing blows on players and deaths to the opposite faction: RecordKill, from JournalTofuPvp.cpp's kill hooks. A faction is the character's own, also in a cross-faction battleground. Killing blows of every creature are the game's statistics.
 *   arena honorable kills: the core rewards none in an arena (Player::RewardHonor). The killer and each team mate near enough to share it (IsAtGroupRewardDistance), as Battleground::HandleKillPlayer keeps the scoreboard.
 *   honor earned: the core has no hook and no total, but adds every honor gain to the character's honor of today (PLAYER_FIELD_TODAY_CONTRIBUTION), also past the honor cap. What it rose by since the last look is recorded at each save, so the count is exactly as durable as the honor itself; what the asking character earned since its save is added to the answer.
 *   Wintergrasp workshops and towers: JournalTofuPvpWintergrasp.cpp.
 *
 * Released under the MIT License.
 */

#include "JournalTofuPvpFigures.h"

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
#include <mutex>
#include <unordered_map>
#include <vector>

namespace
{
    using namespace Journal;

    // The statistics the PvP pages show (achievement IDs; which page shows which: claude/cj/pvp.md). Left out on purpose, with the Journal's own count in their place: 318 (deaths to the opposite faction, in which the core counts every death), 383 and 1109 to 1111 (arena honorable kills, which the core never counts), and 1487 and 1488 (killing blows on any creature).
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

    // Every row of the answer, each input by guid. progress: the statistics', the asking character's too; honor: from duels; own: the Journal's own counts, by figure.
    std::vector<std::string> Rows(Account::Snapshot const& snap, std::unordered_map<uint32, Progress> const& progress, std::unordered_map<uint32, uint64> const& honor, std::unordered_map<uint32, Progress> const& own)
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

        std::map<uint32, Figures> counts;
        for (Account::Character const& c : snap.characters)
            if (auto itr = own.find(c.guid); itr != own.end())
                for (auto const& [figure, value] : itr->second)
                    add(counts[figure], c, value);
        for (auto const& [figure, f] : counts)
            rows.push_back("J," + std::to_string(figure) + "," + Row(f));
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

    // ---- honor earned ----

    // The core's honor of today and of yesterday as last looked at, by online character.
    struct HonorSeen { uint32 today = 0; uint32 yesterday = 0; };
    std::mutex sHonorLock;
    std::unordered_map<uint32, HonorSeen> sHonorSeen;

    HonorSeen ReadHonor(Player* player)
    {
        return { player->GetUInt32Value(PLAYER_FIELD_TODAY_CONTRIBUTION), player->GetUInt32Value(PLAYER_FIELD_YESTERDAY_CONTRIBUTION) };
    }

    // The honor earned between two looks. A new day moves today into yesterday (Player::UpdateHonorFields), so what is above the last look is then in yesterday and all of today is new.
    uint32 Earned(HonorSeen const& before, HonorSeen const& now)
    {
        bool const newDay = now.today < before.today || (now.yesterday != before.yesterday && now.yesterday >= before.today);
        if (!newDay)
            return now.today - before.today;
        return now.today + (now.yesterday > before.today ? now.yesterday - before.today : 0);
    }

    // The honor a character earned since it was last recorded. look: from now on it is recorded. 0 for one not seen logging in.
    uint32 EarnedSince(Player* player, bool look)
    {
        HonorSeen const now = ReadHonor(player);
        std::lock_guard<std::mutex> guard(sHonorLock);
        auto itr = sHonorSeen.find(player->GetGUID().GetCounter());
        if (itr == sHonorSeen.end())
        {
            if (look)
                sHonorSeen[player->GetGUID().GetCounter()] = now;
            return 0;
        }
        uint32 const earned = Earned(itr->second, now);
        if (look)
            itr->second = now;
        return earned;
    }

    class JournalTofuPvpHonor : public PlayerScript
    {
    public:
        JournalTofuPvpHonor() : PlayerScript("JournalTofuPvpHonor", { PLAYERHOOK_ON_LOGIN, PLAYERHOOK_ON_SAVE, PLAYERHOOK_ON_LOGOUT }) { }

        void OnPlayerLogin(Player* player) override
        {
            HonorSeen const now = ReadHonor(player);
            std::lock_guard<std::mutex> guard(sHonorLock);
            sHonorSeen[player->GetGUID().GetCounter()] = now;
        }

        void OnPlayerSave(Player* player) override
        {
            if (uint32 const earned = EarnedSince(player, true))
                Account::Record(player, Account::KIND_PVP_FIGURE, PvpFigures::HONOR_EARNED, earned);
        }

        // After the last save.
        void OnPlayerLogout(Player* player) override
        {
            std::lock_guard<std::mutex> guard(sHonorLock);
            sHonorSeen.erase(player->GetGUID().GetCounter());
        }
    };
}

namespace Journal::PvpFigures
{
    void RecordKill(Player* killer, Player* victim)
    {
        if (!killer || !victim || killer == victim)
            return;
        Battleground* bg = killer->GetBattleground();
        bool const arena = bg && bg->isArena();
        if (!arena && killer->GetTeamId(true) != victim->GetTeamId(true))
            Account::Record(victim, Account::KIND_PVP_FIGURE, FACTION_DEATHS);
        if (!bg)
        {
            Account::Record(killer, Account::KIND_PVP_FIGURE, WORLD_BLOWS);
            return;
        }
        if (bg->GetStatus() != STATUS_IN_PROGRESS)
            return;
        if (!arena)
        {
            // the battleground itself, also when it was joined as a random one
            Account::Record(killer, Account::KIND_PVP_FIGURE, BATTLEGROUND_BLOWS + uint32(bg->GetBgTypeID(true)));
            return;
        }
        Account::Record(killer, Account::KIND_PVP_FIGURE, ARENA_BLOWS + bg->GetArenaType());
        for (auto const& [guid, player] : bg->GetPlayers())
            if (player && player->GetBgTeamId() == killer->GetBgTeamId() && (player == killer || player->IsAtGroupRewardDistance(victim)))
                Account::Record(player, Account::KIND_PVP_FIGURE, ARENA_KILLS + bg->GetArenaType());
    }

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

            uint32 const unsaved = EarnedSince(viewer, false);

            // Three parts with the same columns: 1 the duel honor (guid, 0, count), 3 the Journal's own counts (guid, figure, count), 2 the statistics' progress of the characters but the viewer (guid, criterion, counter).
            std::string query = Acore::StringFormat("SELECT CAST(IF(`kind` = {}, 1, 3) AS UNSIGNED), CAST(`guid` AS UNSIGNED), CAST(`id` AS UNSIGNED), CAST(`count` AS UNSIGNED) FROM `mod_forever_journal_tofu_account_record` WHERE `guid` IN ({}) AND `kind` IN ({}, {})",
                uint32(Account::KIND_DUEL_HONOR), guids, uint32(Account::KIND_DUEL_HONOR), uint32(Account::KIND_PVP_FIGURE));
            if (!others.empty() && !criteria.empty())
                query += Acore::StringFormat(" UNION ALL SELECT CAST(2 AS UNSIGNED), CAST(`guid` AS UNSIGNED), CAST(`criteria` AS UNSIGNED), CAST(`counter` AS UNSIGNED) FROM `character_achievement_progress` WHERE `guid` IN ({}) AND `criteria` IN ({})", others, criteria);

            // This callback runs on the same session, so the session outlives it; the character may have changed.
            WorldSession* session = viewer->GetSession();
            session->GetQueryProcessor().AddCallback(CharacterDatabase.AsyncQuery(query).WithCallback([session, req, roster, progress, unsaved](QueryResult result)
            {
                Player* asker = session->GetPlayer();
                if (!asker || asker->GetGUID().GetCounter() != roster->viewer)
                    return;
                std::unordered_map<uint32, uint64> honor;
                std::unordered_map<uint32, Progress> own;
                if (unsaved)
                    own[roster->viewer][HONOR_EARNED] = unsaved;
                if (result)
                    do
                    {
                        Field* f = result->Fetch();
                        uint32 const guid = uint32(f[1].Get<uint64>());
                        uint64 const part = f[0].Get<uint64>();
                        if (part == 1)
                            honor[guid] += f[3].Get<uint64>();
                        else if (part == 3)
                            own[guid][uint32(f[2].Get<uint64>())] += f[3].Get<uint64>();
                        else
                            (*progress)[guid][uint32(f[2].Get<uint64>())] = f[3].Get<uint64>();
                    } while (result->NextRow());
                std::vector<std::string> const rows = Rows(*roster, *progress, honor, own);
                Send(asker, "PVPGR:" + req + ":" + std::to_string(rows.size()));
                SendRows(asker, "PVPGD:" + req, rows);
                Send(asker, "PVPGE:" + req);
            }));
        });
    }

    void AddScripts()
    {
        new JournalTofuPvpDuels();
        new JournalTofuPvpHonor();
    }
}
