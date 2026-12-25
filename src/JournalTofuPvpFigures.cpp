/*
 * mod-forever-journal, Tofu Worldview fork: the PvP tab's figures, server side: the game's own PvP statistics that its pages show, the counts the Journal keeps itself, and the honor gained from duels. Addon side: P.LoadFigures and P.Figure (addon/Journal/TofuPvp.lua), used by World Combat (TofuPvpCombat.lua), Battlegrounds, and Arena.
 *
 *   PVPG:<req>  -> PVPGR:<req>:<rows>, PVPGD rows, PVPGE: each figure for the asking character and for each faction of its account (that character included in its own); the account view adds the two factions
 *       S,<statistic>,<character>,<Horde>,<Alliance>        one of STATISTICS
 *       D,<character>,<Horde>,<Alliance>                    honor gained from duels won
 *       J,<figure>,<character>,<Horde>,<Alliance>           a count the Journal keeps itself, by Figure (JournalTofuPvpFigures.h); 0 is not sent
 *       P,<what>,<character>,<Horde>,<Alliance>             PvP kills and honor by day: all, today, yesterday (kills), players (kills), honor-today, honor-yesterday
 *       H,<honor held>,<honor cap>                          the asking character's
 *
 * PvP kills (Chris, 2026-12-25), apart from the honorable kills that the honor ranks count: every enemy player or bot of any level, in the world, a battleground, or an arena, and every NPC that belongs to the enemy faction, of any level (guards, townsfolk, battleground troops, leaders). Wild creatures, monsters, neutral NPCs, summoned and player-controlled creatures, and duels never count. Each living group member near enough to share a kill (IsAtGroupRewardDistance) gets one, as with honorable kills.
 *   An honorable kill is always one, so a character's PvP kills are its lifetime honorable kills (the core's own number) and what is recorded here, which is only the kills that gave no honorable kill. So nothing counts twice, and the count starts at each character's honorable kills. The PvP kill series follows it (Goals::OnPvpKill).
 *   An NPC belongs to a faction when its faction template carries that side's flag and not the other's (FactionTemplate.dbc, ourMask): no monster's and no neutral faction's does.
 *
 * Statistics are the game's own (counter achievements), read from their criteria's progress: the asking character's from memory, the others' from character_achievement_progress as of their last save. A statistic with several criteria is their sum, as the client shows it.
 *
 * Honor from duels: the core pays the winner HonorPointsAfterDuel times Rate.Honor (Player::DuelComplete, Player::RewardHonor) and keeps no total, so it is recorded here from the day this was built, in core's shared record table (KIND_DUEL_HONOR, id 0). OnPlayerDuelEnd runs just before the honor is paid, so the amount is worked out as RewardHonor does. A duel whose loser fled pays nothing and is in neither duel statistic.
 *
 * The Journal's own counts (KIND_PVP_FIGURE, from the day they were built, 2026-12-23; random and addclass bots are never recorded, and count as players killed and killing):
 *   killing blows, by place: only honorable ones (Chris, 2026-12-24: PvP counts honorable kills only). One counts when the core credited the killer with an honorable kill for that same death (Credit, below), so its rules are the core's own: an enemy player or bot, not gray to the killer, the killer alive. Arenas have no honor, so there it is any enemy player. The game's own killing blow statistics count every creature and are not shown.
 *   deaths in battlegrounds and to the opposite faction: only to players, bots included, from RecordKill, by JournalTofuPvp.cpp's kill hooks. The game's own battleground deaths count NPCs and falls too and are not shown. A faction is the character's own, also in a cross-faction battleground.
 *   deaths to a player's pet or totem: the game's deaths to other players (1501) counts only a player's own blow, so the page adds these to it.
 *   the kill that ends a match counts (Counting, below).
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
#include "Creature.h"
#include "GameTime.h"
#include "Group.h"
#include "Journal.h"
#include "JournalAccount.h"
#include "JournalTofuGoals.h"
#include "JournalTofuPvpProgress.h"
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

    // The statistics the PvP pages show (achievement IDs; which page shows which: claude/cj/pvp.md). Left out on purpose, with the Journal's own count in their place: 318 (deaths to the opposite faction, in which the core counts every death), 383 and 1109 to 1111 (arena honorable kills, which the core never counts), 1487, 1488, and 1491 to 1499 with 4777 (killing blows, which count every creature), and 56, 57, 59, 1106, and 1500 (battleground deaths, which count NPCs and falls).
    constexpr uint32 STATISTICS[] =
    {
        319, 320, 381, 1501,                                                    // duels won and lost, world honorable kills, deaths from other players
        839, 840, 382,                                                          // all battlegrounds: played, won, honorable kills
        52, 105, 1115, 395, 586,                                                // Warsong Gulch: played, won, honorable kills, flags captured, flags returned
        55, 51, 1114,                                                           // Arathi Basin: played, won, honorable kills
        53, 49, 1113, 394, 393,                                                 // Alterac Valley: the same three, towers assaulted, towers defended
        54, 50, 1112, 585,                                                      // Eye of the Storm: the same three, flags captured
        1549, 1550, 1486,                                                       // Strand of the Ancients: the same three
        4096, 4097, 4779,                                                       // Isle of Conquest: the same three
        1057, 1107, 1108,                                                       // arena, 2v2, 3v3, and 5v5: deaths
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

    // The core's honor day (Player::UpdateHonorFields).
    uint32 Today()
    {
        return uint32(GameTime::GetGameTime().count() / DAY);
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

    // Every row of the answer, each input by guid. progress: the statistics', the asking character's too; honor: from duels; own: the Journal's own counts, by figure; totals: honorable kills and honor.
    std::vector<std::string> Rows(Account::Snapshot const& snap, std::unordered_map<uint32, Progress> const& progress, std::unordered_map<uint32, uint64> const& honor, std::unordered_map<uint32, Progress> const& own, std::unordered_map<uint32, PvpProgress::Totals> const& totals)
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
            if (figure < PvpFigures::KILLS_ON_DAY)
                rows.push_back("J," + std::to_string(figure) + "," + Row(f));

        // PvP kills: the honorable ones and the rest.
        uint32 const day = Today();
        Figures all{}, players{}, today{}, yesterday{}, honorToday{}, honorYesterday{};
        for (Account::Character const& c : snap.characters)
        {
            auto const total = totals.find(c.guid);
            PvpProgress::Totals const t = total == totals.end() ? PvpProgress::Totals() : total->second;
            auto const mine = own.find(c.guid);
            auto extra = [&](uint32 figure) { return mine == own.end() ? uint64(0) : ValueOf(mine->second, figure); };
            add(players, c, t.kills + extra(PvpFigures::PLAYER_KILLS));
            add(all, c, t.kills + extra(PvpFigures::PLAYER_KILLS) + extra(PvpFigures::NPC_KILLS));
            add(today, c, t.todayKills + extra(PvpFigures::KILLS_ON_DAY + day));
            add(yesterday, c, t.yesterdayKills + extra(PvpFigures::KILLS_ON_DAY + day - 1));
            add(honorToday, c, t.todayHonor);
            add(honorYesterday, c, t.yesterdayHonor);
        }
        rows.push_back("P,all," + Row(all));
        rows.push_back("P,players," + Row(players));
        rows.push_back("P,today," + Row(today));
        rows.push_back("P,yesterday," + Row(yesterday));
        rows.push_back("P,honor-today," + Row(honorToday));
        rows.push_back("P,honor-yesterday," + Row(honorYesterday));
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

    // ---- honorable kills ----

    // Who the core credited with an honorable kill for the last such death on this map thread. Unit::Kill gives the credit (Player::RewardHonor) and then calls the kill hooks for the same death, on the same thread and in the same world update, so RecordKill can ask whether the killing blow was honorable without copying the core's rules (by then the victim's auras are gone, and one of them decides it).
    struct Credit
    {
        ObjectGuid victim;
        Milliseconds at{0};
        std::vector<ObjectGuid> players;
    };
    thread_local Credit tCredit;

    bool Honorable(Player* killer, Player* victim)
    {
        return tCredit.victim == victim->GetGUID() && tCredit.at == GameTime::GetGameTimeMS()
            && std::find(tCredit.players.begin(), tCredit.players.end(), killer->GetGUID()) != tCredit.players.end();
    }

    class JournalTofuPvpCredit : public PlayerScript
    {
    public:
        JournalTofuPvpCredit() : PlayerScript("JournalTofuPvpCredit", { PLAYERHOOK_ON_VICTIM_REWARD_AFTER }) { }

        // Runs for every player credited, after the core counted the kill; never in an arena.
        void OnPlayerVictimRewardAfter(Player* player, Player* victim, uint32& /*killerTitle*/, int32& /*victimRank*/, float& /*honor*/) override
        {
            if (!player || !victim)
                return;
            Milliseconds const now = GameTime::GetGameTimeMS();
            if (tCredit.victim != victim->GetGUID() || tCredit.at != now)
            {
                tCredit.victim = victim->GetGUID();
                tCredit.at = now;
                tCredit.players.clear();
            }
            tCredit.players.push_back(player->GetGUID());
        }
    };

    // ---- PvP kills ----

    // The side a character fights on: its team's in a battleground or arena, else its own faction.
    TeamId SideOf(Player* player)
    {
        Battleground* bg = player->GetBattleground();
        return bg ? player->GetBgTeamId() : player->GetTeamId(true);
    }

    // The side an NPC belongs to, or TEAM_NEUTRAL.
    TeamId SideOf(Creature* creature)
    {
        FactionTemplateEntry const* faction = creature->GetFactionTemplateEntry();
        switch (faction ? faction->ourMask & (FACTION_MASK_ALLIANCE | FACTION_MASK_HORDE) : 0)
        {
            case FACTION_MASK_ALLIANCE: return TEAM_ALLIANCE;
            case FACTION_MASK_HORDE: return TEAM_HORDE;
            default: return TEAM_NEUTRAL;
        }
    }

    TeamId EnemyOf(TeamId side)
    {
        return side == TEAM_HORDE ? TEAM_ALLIANCE : TEAM_HORDE;
    }

    // Gives a kill to the killer and the members of its group near enough to share it. honorable(player): the core gave this one an honorable kill for it, which already counts. figure: PLAYER_KILLS or NPC_KILLS.
    template <typename Counted>
    void ShareKill(Player* killer, Unit* victim, TeamId victimSide, uint32 figure, Counted honorable)
    {
        auto give = [&](Player* player)
        {
            // The dead share only in an arena, where the scoreboard counts them too.
            if ((!player->IsAlive() && !player->InArena()) || SideOf(player) != EnemyOf(victimSide) || !Account::Tracked(player))
                return;
            bool const counted = honorable(player);
            if (!counted)
            {
                Account::Record(player, Account::KIND_PVP_FIGURE, figure);
                Account::Record(player, Account::KIND_PVP_FIGURE, PvpFigures::KILLS_ON_DAY + Today());
            }
            Goals::OnPvpKill(player, counted ? 0 : figure);
        };
        Group* group = killer->GetGroup();
        if (!group)
        {
            give(killer);
            return;
        }
        for (GroupReference* itr = group->GetFirstMember(); itr; itr = itr->next())
            if (Player* member = itr->GetSource())
                if (member == killer || member->IsAtGroupRewardDistance(victim))
                    give(member);
    }

    // Whether a kill in a battleground or arena counts: while it runs, and the kill that ends it. The core ends an arena when its last enemy dies, and Alterac Valley and Isle of Conquest when the last reinforcement does, inside Unit::Kill and before the kill hooks; EndBattleground then sets the end time, which runs down from the battleground's next update on.
    bool Counting(Battleground* bg)
    {
        return bg->GetStatus() == STATUS_IN_PROGRESS || (bg->GetStatus() == STATUS_WAIT_LEAVE && bg->GetEndTime() == TIME_TO_AUTOREMOVE);
    }

    // ---- honor earned ----

    // The core's honor of today and of yesterday as last looked at, and the day it was, by online character; random and addclass bots have none.
    struct HonorSeen { uint32 today = 0; uint32 yesterday = 0; uint32 day = 0; };
    std::mutex sHonorLock;
    std::unordered_map<uint32, HonorSeen> sHonorSeen;

    HonorSeen ReadHonor(Player* player)
    {
        return { player->GetUInt32Value(PLAYER_FIELD_TODAY_CONTRIBUTION), player->GetUInt32Value(PLAYER_FIELD_YESTERDAY_CONTRIBUTION), Today() };
    }

    // The honor earned between two looks, each taken right after Player::UpdateHonorFields. A new day moves today into yesterday there, so what is above the last look is then in yesterday and all of today is new.
    uint32 Earned(HonorSeen const& before, HonorSeen const& now)
    {
        if (now.day == before.day)
            return now.today > before.today ? now.today - before.today : 0;
        return now.today + (now.yesterday > before.today ? now.yesterday - before.today : 0);
    }

    // The honor a character earned since it was last recorded. look: from now on it is recorded. 0 for one not seen logging in.
    uint32 EarnedSince(Player* player, bool look)
    {
        HonorSeen const now = ReadHonor(player);
        std::lock_guard<std::mutex> guard(sHonorLock);
        auto itr = sHonorSeen.find(player->GetGUID().GetCounter());
        if (itr == sHonorSeen.end())
            return 0;
        uint32 const earned = Earned(itr->second, now);
        if (look)
            itr->second = now;
        return earned;
    }

    // The core leaves today's honor standing for a character that was away for a whole day or more (the last branch of Player::UpdateHonorFields clears only the kills and yesterday), so an old day's would show as today's. No kills, nothing yesterday, and honor today is what that leaves; a battleground without a kill looks the same, so the last logout decides. Before the first save, which writes a new one.
    void DropOldDay(Player* player)
    {
        if (!player->GetUInt32Value(PLAYER_FIELD_TODAY_CONTRIBUTION) || player->GetUInt32Value(PLAYER_FIELD_YESTERDAY_CONTRIBUTION) || player->GetUInt32Value(PLAYER_FIELD_KILLS))
            return;
        if (QueryResult result = CharacterDatabase.Query("SELECT `logout_time` FROM `characters` WHERE `guid` = {}", player->GetGUID().GetCounter()))
            if (result->Fetch()[0].Get<uint32>() / DAY + 1 < Today())
                player->SetUInt32Value(PLAYER_FIELD_TODAY_CONTRIBUTION, 0);
    }

    class JournalTofuPvpHonor : public PlayerScript
    {
    public:
        JournalTofuPvpHonor() : PlayerScript("JournalTofuPvpHonor", { PLAYERHOOK_ON_LOGIN, PLAYERHOOK_ON_SAVE, PLAYERHOOK_ON_LOGOUT }) { }

        void OnPlayerLogin(Player* player) override
        {
            if (!Account::Tracked(player))
                return;
            DropOldDay(player);
            HonorSeen const now = ReadHonor(player);
            std::lock_guard<std::mutex> guard(sHonorLock);
            sHonorSeen[player->GetGUID().GetCounter()] = now;
        }

        void OnPlayerSave(Player* player) override
        {
            // Forgotten for good: a bot may no longer be known as one at its logout's save.
            if (!Account::Tracked(player))
            {
                std::lock_guard<std::mutex> guard(sHonorLock);
                sHonorSeen.erase(player->GetGUID().GetCounter());
                return;
            }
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
    void RecordKill(Player* killer, Player* victim, bool byPet)
    {
        if (!killer || !victim || killer == victim)
            return;
        if (byPet)
            Account::Record(victim, Account::KIND_PVP_FIGURE, PET_DEATHS);
        Battleground* bg = killer->GetBattleground();
        bool const arena = bg && bg->isArena();
        if ((!bg || Counting(bg)) && SideOf(killer) != SideOf(victim))
            ShareKill(killer, victim, SideOf(victim), PLAYER_KILLS, [victim](Player* player) { return Honorable(player, victim); });
        if (!arena && killer->GetTeamId(true) != victim->GetTeamId(true))
            Account::Record(victim, Account::KIND_PVP_FIGURE, FACTION_DEATHS);
        if (!bg)
        {
            if (Honorable(killer, victim))
                Account::Record(killer, Account::KIND_PVP_FIGURE, WORLD_BLOWS);
            return;
        }
        if (!Counting(bg) || killer->GetBgTeamId() == victim->GetBgTeamId())
            return;
        if (!arena)
        {
            // the battleground itself, also when it was joined as a random one
            uint32 const type = uint32(bg->GetBgTypeID(true));
            Account::Record(victim, Account::KIND_PVP_FIGURE, BATTLEGROUND_DEATHS + type);
            if (Honorable(killer, victim))
                Account::Record(killer, Account::KIND_PVP_FIGURE, BATTLEGROUND_BLOWS + type);
            return;
        }
        Account::Record(killer, Account::KIND_PVP_FIGURE, ARENA_BLOWS + bg->GetArenaType());
        for (auto const& [guid, player] : bg->GetPlayers())
            if (player && player->GetBgTeamId() == killer->GetBgTeamId() && (player == killer || player->IsAtGroupRewardDistance(victim)))
                Account::Record(player, Account::KIND_PVP_FIGURE, ARENA_KILLS + bg->GetArenaType());
    }

    bool GaveHonor(Player* killer, Player* victim)
    {
        return killer && victim && Honorable(killer, victim);
    }

    void RecordNpcKill(Player* player, Creature* killed)
    {
        // Every creature that dies comes here: its side first.
        TeamId const side = killed ? SideOf(killed) : TEAM_NEUTRAL;
        if (!player || side == TEAM_NEUTRAL || side == SideOf(player) || !killed->GetCharmerOrOwnerGUID().IsEmpty() || killed->IsVehicle())
            return;
        Battleground* bg = player->GetBattleground();
        if (!bg || Counting(bg))
            ShareKill(player, killed, side, NPC_KILLS, [](Player*) { return false; });
    }

    void RecordNpcDeath(Creature* killer, Player* killed)
    {
        TeamId const side = killer && killed ? SideOf(killer) : TEAM_NEUTRAL;
        if (side != TEAM_NEUTRAL && side != SideOf(killed))
            Account::Record(killed, Account::KIND_PVP_FIGURE, NPC_DEATHS);
    }

    uint32 PvpKills(Player* player, uint32 extra)
    {
        return player->GetUInt32Value(PLAYER_FIELD_LIFETIME_HONORABLE_KILLS) + extra;
    }

    void ForgetOldDays()
    {
        CharacterDatabase.Execute("DELETE FROM `mod_forever_journal_tofu_account_record` WHERE `kind` = {} AND `id` >= {} AND `id` < {}", uint32(Account::KIND_PVP_FIGURE), uint32(KILLS_ON_DAY), KILLS_ON_DAY + Today() - 1);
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

            // Rolls today's kills and honor over if the day changed since the last honor or save, as Honor Rank does.
            viewer->UpdateHonorFields();
            uint32 const unsaved = EarnedSince(viewer, false);
            auto totals = std::make_shared<std::unordered_map<uint32, PvpProgress::Totals>>(PvpProgress::LoadTotals(snap.characters));

            // Three parts with the same columns: 1 the duel honor (guid, 0, count), 3 the Journal's own counts (guid, figure, count), 2 the statistics' progress of the characters but the viewer (guid, criterion, counter).
            std::string query = Acore::StringFormat("SELECT CAST(IF(`kind` = {}, 1, 3) AS UNSIGNED), CAST(`guid` AS UNSIGNED), CAST(`id` AS UNSIGNED), CAST(`count` AS UNSIGNED) FROM `mod_forever_journal_tofu_account_record` WHERE `guid` IN ({}) AND `kind` IN ({}, {})",
                uint32(Account::KIND_DUEL_HONOR), guids, uint32(Account::KIND_DUEL_HONOR), uint32(Account::KIND_PVP_FIGURE));
            if (!others.empty() && !criteria.empty())
                query += Acore::StringFormat(" UNION ALL SELECT CAST(2 AS UNSIGNED), CAST(`guid` AS UNSIGNED), CAST(`criteria` AS UNSIGNED), CAST(`counter` AS UNSIGNED) FROM `character_achievement_progress` WHERE `guid` IN ({}) AND `criteria` IN ({})", others, criteria);

            // This callback runs on the same session, so the session outlives it; the character may have changed.
            WorldSession* session = viewer->GetSession();
            session->GetQueryProcessor().AddCallback(CharacterDatabase.AsyncQuery(query).WithCallback([session, req, roster, progress, unsaved, totals](QueryResult result)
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
                std::vector<std::string> rows = Rows(*roster, *progress, honor, own, *totals);
                rows.push_back("H," + std::to_string(asker->GetHonorPoints()) + "," + std::to_string(sWorld->getIntConfig(CONFIG_MAX_HONOR_POINTS)));
                Send(asker, "PVPGR:" + req + ":" + std::to_string(rows.size()));
                SendRows(asker, "PVPGD:" + req, rows);
                Send(asker, "PVPGE:" + req);
            }));
        });
    }

    void AddScripts()
    {
        new JournalTofuPvpDuels();
        new JournalTofuPvpCredit();
        new JournalTofuPvpHonor();
    }
}
