/*
 * mod-forever-journal, Tofu Worldview fork: the vanilla PvP ranks 1 to 14 (PvP silo, item V7).
 * What it does and why: JournalTofuPvpRank.h.
 *
 * Conf (mod_forever_journal.conf.dist): Journal.PvpRank.Enable (default 0) and
 * Journal.PvpRank.KillRequirement.Rank1 to Rank14. Read at startup and at .reload config.
 *
 * Released under the MIT License.
 */

#include "JournalTofuPvpRank.h"

#include "AchievementMgr.h"
#include "Config.h"
#include "DBCStores.h"
#include "Journal.h"
#include "ObjectMgr.h"
#include "Player.h"
#include "ScriptMgr.h"
#include <algorithm>
#include <array>
#include <string>

#if __has_include("RandomPlayerbotMgr.h")
#include "RandomPlayerbotMgr.h"
#define TOFU_PVPRANK_HAS_PLAYERBOTS 1
#endif

namespace
{
    // The lifetime highest rank byte counts the vanilla ranks from 5 (rank 1) to 18 (rank 14).
    constexpr uint8 LIFETIME_RANK_OFFSET = 4;

    // Tofu Worldview's thresholds (Chris, 2026-12-20 13:06): ranks 1 to 8 in about 25 Arathi Basin games at 19, rank 14 in about 225.
    constexpr std::array<uint32, Journal::PvpRank::RANKS> DEFAULT_NEED = { 50, 200, 500, 1000, 1600, 2500, 3500, 5000, 7500, 11000, 16000, 23000, 32000, 45000 };

    bool sEnabled = false;
    std::array<uint32, Journal::PvpRank::RANKS> sNeed = DEFAULT_NEED;

    void LoadConfig()
    {
        sEnabled = sConfigMgr->GetOption<bool>("Journal.PvpRank.Enable", false);
        for (uint8 r = 1; r <= Journal::PvpRank::RANKS; ++r)
            sNeed[r - 1] = sConfigMgr->GetOption<uint32>("Journal.PvpRank.KillRequirement.Rank" + std::to_string(r), DEFAULT_NEED[r - 1]);
        // A rank never needs fewer kills than the one below it.
        for (uint8 i = 1; i < Journal::PvpRank::RANKS; ++i)
            sNeed[i] = std::max(sNeed[i], sNeed[i - 1]);
    }

    // Grants from the character's own lifetime honorable kills. onlyNew: skip when the kills reach no rank the character lacks.
    void Award(Player* player, bool onlyNew)
    {
        using namespace Journal::PvpRank;
        if (!sEnabled || !Journal::GetConfig().enabled || !player || !player->IsInWorld() || Excluded(player))
            return;
        uint8 rank = For(player->GetUInt32Value(PLAYER_FIELD_LIFETIME_HONORABLE_KILLS));
        if (onlyNew && rank <= Held(player))
            return;
        if (rank)
            Grant(player, rank);
        Refresh(player);
    }

    class JournalTofuPvpRankPlayer : public PlayerScript
    {
    public:
        JournalTofuPvpRankPlayer() : PlayerScript("JournalTofuPvpRankPlayer",
            {
                PLAYERHOOK_ON_LOGIN,
                PLAYERHOOK_ON_MAP_CHANGED,
                PLAYERHOOK_ON_VICTIM_REWARD_AFTER,
            }) { }

        // Login: every rank the kills reach, the rank achievements, and the lifetime highest rank (not saved by the core).
        void OnPlayerLogin(Player* player) override
        {
            Award(player, false);
        }

        // A map change: rank titles a Sync granted since login get their quests and lifetime rank.
        void OnPlayerMapChanged(Player* player) override
        {
            Award(player, false);
        }

        // The core adds the kill to PLAYER_FIELD_LIFETIME_HONORABLE_KILLS before this hook.
        void OnPlayerVictimRewardAfter(Player* player, Player* /*victim*/, uint32& /*killerTitle*/, int32& /*victimRank*/, float& /*honor*/) override
        {
            Award(player, true);
        }
    };

    class JournalTofuPvpRankWorld : public WorldScript
    {
    public:
        JournalTofuPvpRankWorld() : WorldScript("JournalTofuPvpRankWorld", { WORLDHOOK_ON_AFTER_CONFIG_LOAD }) { }

        void OnAfterConfigLoad(bool /*reload*/) override
        {
            LoadConfig();
        }
    };
}

namespace Journal::PvpRank
{
    bool Enabled()
    {
        return sEnabled;
    }

    uint32 Need(uint8 rank)
    {
        return rank >= 1 && rank <= RANKS ? sNeed[rank - 1] : 0;
    }

    uint8 For(uint32 kills)
    {
        uint8 rank = 0;
        for (uint8 r = 1; r <= RANKS; ++r)
            if (Need(r) && kills >= Need(r))
                rank = r;
        return rank;
    }

    uint32 Title(uint8 rank, TeamId team)
    {
        if (rank < 1 || rank > RANKS)
            return 0;
        if (team == TEAM_ALLIANCE)
            return rank;
        if (team == TEAM_HORDE)
            return RANKS + rank;
        return 0;
    }

    uint8 Held(Player* player)
    {
        if (!player)
            return 0;
        TeamId team = player->GetTeamId(true);
        for (uint8 r = RANKS; r >= 1; --r)
            if (CharTitlesEntry const* t = sCharTitlesStore.LookupEntry(Title(r, team)))
                if (player->HasTitle(t))
                    return r;
        return 0;
    }

    uint32 Grant(Player* player, uint8 rank)
    {
        if (!player)
            return 0;
        TeamId team = player->GetTeamId(true);
        uint32 granted = 0;
        for (uint8 r = 1; r <= rank && r <= RANKS; ++r)
            if (CharTitlesEntry const* t = sCharTitlesStore.LookupEntry(Title(r, team)))
                if (!player->HasTitle(t))
                {
                    player->SetTitle(t);
                    ++granted;
                }
        // The core credits each rank achievement whose title is known.
        if (rank)
            player->UpdateAchievementCriteria(ACHIEVEMENT_CRITERIA_TYPE_OWN_RANK);
        Refresh(player);
        return granted;
    }

    void Refresh(Player* player)
    {
        if (!player)
            return;
        uint8 held = Held(player);
        if (!held)
            return;
        // Rewarded without the quest log: hidden quests, read by `conditions` and the officer doors.
        for (uint8 r = 1; r <= held; ++r)
            if (!player->IsQuestRewarded(QUEST_BASE + r) && sObjectMgr->GetQuestTemplate(QUEST_BASE + r))
                player->SetRewardedQuest(QUEST_BASE + r);
        uint8 lifetime = held + LIFETIME_RANK_OFFSET;
        if (player->GetByteValue(PLAYER_FIELD_BYTES, PLAYER_FIELD_BYTES_OFFSET_LIFETIME_MAX_PVP_RANK) < lifetime)
            player->SetByteValue(PLAYER_FIELD_BYTES, PLAYER_FIELD_BYTES_OFFSET_LIFETIME_MAX_PVP_RANK, lifetime);
    }

    bool Excluded(Player* player)
    {
#ifdef TOFU_PVPRANK_HAS_PLAYERBOTS
        return sRandomPlayerbotMgr.IsRandomBot(player) || sRandomPlayerbotMgr.IsAddclassBot(player);
#else
        (void)player;
        return false;
#endif
    }
}

void AddJournalTofuPvpRank()
{
    LoadConfig();
    new JournalTofuPvpRankPlayer();
    new JournalTofuPvpRankWorld();
}
