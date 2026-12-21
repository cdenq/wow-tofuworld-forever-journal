/*
 * mod-forever-journal, Tofu Worldview fork: the PvP tab's Arena sub-tab, server side. Addon side: addon/Journal/TofuPvpArena.lua. The teams and members are rows of PVP (JournalTofuPvp.cpp).
 *
 *   PVPT:<req>  -> PVPTR:<req>:<rows>, PVPTD rows, PVPTE: this character's own arena record
 *       D,<map>,<name>                                       an arena, in the order it is shown
 *       G,<map>,<size 2|3|5>,<games>,<wins>,<first game>     rated games there with a team of that size
 *       B,<size>,<best rank>,<reached>                       the best rank a team of that size had right after a rated game of this character
 *   PVPQ:<req>:<size 2|3|5>:<mode S|G|R>  -> PVPQR:<req>:<result>, PVPQE: joins the queue: S a skirmish alone, G a skirmish with the group, R a rated game with the arena team
 *       result: ok; stage (progression), level, disabled, battle (in a battleground or arena), queued (already in a queue), leader (no group, or not its leader), team (no arena team of that size), season (no season running), refused (the game's own message says why), bad
 *   PVPF:<req>  -> PVPFR:<req>:<found 0/1>:<where>, PVPFE: the nearest Arena Organizer on the character's map, with a flag on the world map
 *
 * Queueing: WorldSession::HandleBattlemasterJoinArena (core, BattleGroundHandler.cpp) with the same checks and packets in the same order, less the arena battlemaster it needs, plus the arena's progression stage. Runs on the world thread, as the core's handler does. After a core update, compare the two.
 *
 * Results count rated games only, from the day the tables exist, for the characters that played them (random and addclass bots are never recorded; games against them count). A game counts as the core counts a member's: a win only when the gates had opened, and leaving after that as a loss. Peak ratings are not kept here: the core has them per character as statistics (374, 590, and 589: highest 2, 3, and 5 man team rating), which the addon reads.
 * Tables (characters): mod_forever_journal_tofu_pvp_arena_results (character, arena map, team size) and mod_forever_journal_tofu_pvp_arena_ranks (character, team size).
 *
 * Released under the MIT License.
 */

#include "JournalTofuPvpArena.h"

#include "AllBattlegroundScript.h"
#include "ArenaSeasonMgr.h"
#include "ArenaTeam.h"
#include "ArenaTeamMgr.h"
#include "Battleground.h"
#include "BattlegroundMgr.h"
#include "BattlegroundQueue.h"
#include "Chat.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "DisableMgr.h"
#include "GameEventMgr.h"
#include "GameTime.h"
#include "Group.h"
#include "Journal.h"
#include "JournalSources.h"
#include "JournalTofuPvpRank.h"
#include "JournalTofuPvpWire.h"
#include "LFGMgr.h"
#include "ObjectMgr.h"
#include "Player.h"
#include "PlayerScript.h"
#include "ScriptMgr.h"
#include "World.h"
#include "WorldScript.h"
#include "WorldSession.h"
#include <algorithm>
#include <cstdlib>
#include <mutex>
#include <unordered_map>

namespace
{
    using namespace Journal;

    // The arenas, in the order they are shown: Nagrand Arena, Blade's Edge Arena, Ruins of Lordaeron, Dalaran Sewers, and The Ring of Valor. The brackets open with the first (as the sub-tab's lock).
    constexpr uint32 ARENA_MAPS[] = { 559, 562, 572, 617, 618 };

    // ---- queueing ----

    void SendJoinResult(Player* player, GroupJoinBattlegroundResult result)
    {
        WorldPacket data;
        sBattlegroundMgr->BuildGroupJoinedBattlegroundPacket(&data, result);
        player->SendDirectMessage(&data);
    }

    bool UsingDungeonFinder(Player* player)
    {
        lfg::LfgState state = sLFGMgr->GetState(player->GetGUID());
        return state > lfg::LFG_STATE_NONE && (state != lfg::LFG_STATE_QUEUED || !sWorld->getBoolConfig(CONFIG_ALLOW_JOIN_BG_AND_LFG));
    }

    // Joins the queue and returns the wire's result word.
    char const* JoinQueue(Player* player, uint8 size, char mode)
    {
        bool const asGroup = mode != 'S';
        bool const rated = mode == 'R';
        uint8 const slot = size == 2 ? 0 : size == 3 ? 1 : 2;

        if (Era::Locked(player, Era::Map(ARENA_MAPS[0])))
            return "stage";
        if (player->InBattleground())
            return "battle";

        Battleground* bgt = sBattlegroundMgr->GetBattlegroundTemplate(BATTLEGROUND_AA);
        if (!bgt || sDisableMgr->IsDisabledFor(DISABLE_TYPE_BATTLEGROUND, BATTLEGROUND_AA, nullptr))
            return "disabled";
        BattlegroundTypeId const bgTypeId = bgt->GetBgTypeID();

        PvPDifficultyEntry const* bracket = GetBattlegroundBracketByLevel(bgt->GetMapId(), player->GetLevel());
        if (!bracket || !player->GetBGAccessByLevel(bgTypeId))
            return "level";

        // One arena queue at a time, and none beside a battleground queue.
        if (player->InBattlegroundQueue())
            return "queued";

        GroupJoinBattlegroundResult err = GroupJoinBattlegroundResult(bgTypeId);
        if (!sScriptMgr->OnPlayerCanJoinInArenaQueue(player, player->GetGUID(), slot, bgTypeId, asGroup, rated, err) && err <= 0)
        {
            SendJoinResult(player, err);
            return "refused";
        }

        BattlegroundQueueTypeId const queueType = BattlegroundMgr::BGQueueTypeId(bgTypeId, size);
        BattlegroundQueue& queue = sBattlegroundMgr->GetBattlegroundQueue(queueType);
        uint32 matchmakerRating = 0;

        if (!asGroup)
        {
            if (UsingDungeonFinder(player))
                err = ERR_LFG_CANT_USE_BATTLEGROUND;
            // A death knight still bound to the Ebon Hold can't be teleported out (as Group::CanJoinBattlegroundQueue).
            else if (player->HasPlayerFlag(PLAYER_FLAGS_NO_PLAY_TIME) || (player->IsClass(CLASS_DEATH_KNIGHT, CLASS_CONTEXT_TELEPORT) && player->GetMapId() == MAP_EBON_HOLD && !player->IsGameMaster() && !player->HasSpell(50977)))
                err = ERR_GROUP_JOIN_BATTLEGROUND_FAIL;
            if (err <= 0)
            {
                SendJoinResult(player, err);
                return "refused";
            }
            if (!player->HasFreeBattlegroundQueueId())
                return "queued";

            GroupQueueInfo* ginfo = queue.AddGroup(player, nullptr, bgTypeId, bracket, size, false, false, 0, 0, 0, 0);
            uint32 const wait = queue.GetAverageQueueWaitTime(ginfo);
            uint32 const queueSlot = player->AddBattlegroundQueueId(queueType);
            WorldPacket data;
            sBattlegroundMgr->BuildBattlegroundStatusPacket(&data, bgt, queueSlot, STATUS_WAIT_QUEUE, wait, 0, size, TEAM_NEUTRAL);
            player->SendDirectMessage(&data);
            sScriptMgr->OnPlayerJoinArena(player);
        }
        else
        {
            Group* group = player->GetGroup();
            if (!group || group->GetLeaderGUID() != player->GetGUID())
                return "leader";

            uint32 teamId = 0;
            uint32 rating = 0;
            uint32 previousOpponents = 0;
            if (rated)
            {
                if (sArenaSeasonMgr->GetSeasonState() == ARENA_SEASON_STATE_DISABLED)
                    return "season";
                teamId = player->GetArenaTeamId(slot);
                ArenaTeam* team = sArenaTeamMgr->GetArenaTeamById(teamId);
                if (!team)
                    return "team";
                rating = std::max<uint32>(team->GetRating(), 1);
                matchmakerRating = team->GetAverageMMR(group);
                previousOpponents = team->GetPreviousOpponents();
            }

            err = group->CanJoinBattlegroundQueue(bgt, queueType, size, size, rated, slot);
            if (err > 0)
                group->DoForAllMembers([&queue, &err](Player* member)
                {
                    if (queue.IsPlayerInvitedToRatedArena(member->GetGUID()))
                        err = ERR_BATTLEGROUND_JOIN_FAILED;
                });
            if (err <= 0)
            {
                group->DoForAllMembers([err](Player* member) { SendJoinResult(member, err); });
                return "refused";
            }

            bgt->SetRated(rated);
            GroupQueueInfo* ginfo = queue.AddGroup(player, group, bgTypeId, bracket, size, rated, false, rating, matchmakerRating, teamId, previousOpponents);
            uint32 const wait = queue.GetAverageQueueWaitTime(ginfo);
            group->DoForAllMembers([&](Player* member)
            {
                uint32 const queueSlot = member->AddBattlegroundQueueId(queueType);
                WorldPacket data;
                sBattlegroundMgr->BuildBattlegroundStatusPacket(&data, bgt, queueSlot, STATUS_WAIT_QUEUE, wait, 0, size, TEAM_NEUTRAL, rated);
                member->SendDirectMessage(&data);
                SendJoinResult(member, err);
                sScriptMgr->OnPlayerJoinArena(member);
            });
        }

        sBattlegroundMgr->ScheduleQueueUpdate(matchmakerRating, size, queueType, bgTypeId, bracket->GetBracketId());
        return "ok";
    }

    // ---- recording ----

    // The characters in each running rated arena, and whether this game is recorded for them yet: by instance, then guid. Map threads.
    std::mutex sGamesLock;
    std::unordered_map<uint32, std::unordered_map<uint32, bool>> sGames;

    // True the first time for a character that played in this arena; a game master who only watched never joined it.
    bool TakeGame(Battleground* bg, Player* player)
    {
        std::lock_guard<std::mutex> guard(sGamesLock);
        auto game = sGames.find(bg->GetInstanceID());
        if (game == sGames.end())
            return false;
        auto itr = game->second.find(player->GetGUID().GetCounter());
        if (itr == game->second.end() || itr->second)
            return false;
        itr->second = true;
        return true;
    }

    // The gates have opened. The core's test for a game that counts (Arena::EndBattleground): the delay runs down to 0 and stays there, and the arena has existed for 15 seconds.
    bool Started(Battleground* bg)
    {
        return bg->GetStartDelayTime() <= 0 && bg->GetStartTime() >= 15 * IN_MILLISECONDS;
    }

    void RecordGame(Battleground* bg, Player* player, bool won)
    {
        uint32 const now = uint32(GameTime::GetGameTime().count());
        CharacterDatabase.Execute("INSERT INTO `mod_forever_journal_tofu_pvp_arena_results` (`guid`, `map`, `size`, `games`, `wins`, `first_time`, `last_time`) VALUES ({}, {}, {}, 1, {}, {}, {}) "
            "ON DUPLICATE KEY UPDATE `games` = `games` + 1, `wins` = `wins` + VALUES(`wins`), `last_time` = VALUES(`last_time`)",
            player->GetGUID().GetCounter(), bg->GetMapId(), uint32(bg->GetArenaType()), won ? 1 : 0, now, now);
    }

    // The rank is worked out by the core just before the end-of-match hook.
    void RecordRank(Battleground* bg, Player* player)
    {
        ArenaTeam* team = sArenaTeamMgr->GetArenaTeamById(bg->GetArenaTeamIdForTeam(player->GetBgTeamId()));
        if (!team || !team->GetStats().Rank)
            return;
        CharacterDatabase.Execute("INSERT INTO `mod_forever_journal_tofu_pvp_arena_ranks` (`guid`, `size`, `best_rank`, `reached`) VALUES ({}, {}, {}, {}) "
            "ON DUPLICATE KEY UPDATE `reached` = IF(VALUES(`best_rank`) < `best_rank`, VALUES(`reached`), `reached`), `best_rank` = LEAST(`best_rank`, VALUES(`best_rank`))",
            player->GetGUID().GetCounter(), uint32(bg->GetArenaType()), team->GetStats().Rank, uint32(GameTime::GetGameTime().count()));
    }

    bool Recorded(Battleground* bg, Player* player)
    {
        return bg && player && bg->isArena() && bg->isRated() && GetConfig().enabled && !PvpRank::Excluded(player);
    }

    class JournalTofuPvpArenaGames : public AllBattlegroundScript
    {
    public:
        JournalTofuPvpArenaGames() : AllBattlegroundScript("JournalTofuPvpArenaGames",
            {
                ALLBATTLEGROUNDHOOK_ON_BATTLEGROUND_ADD_PLAYER,
                ALLBATTLEGROUNDHOOK_ON_BATTLEGROUND_END_REWARD,
                ALLBATTLEGROUNDHOOK_ON_BATTLEGROUND_REMOVE_PLAYER_AT_LEAVE,
                ALLBATTLEGROUNDHOOK_ON_BATTLEGROUND_DESTROY,
            }) { }

        void OnBattlegroundAddPlayer(Battleground* bg, Player* player) override
        {
            if (!Recorded(bg, player))
                return;
            std::lock_guard<std::mutex> guard(sGamesLock);
            sGames[bg->GetInstanceID()].emplace(player->GetGUID().GetCounter(), false);
        }

        // Once for each player still in the arena when it ends; a draw (TEAM_NEUTRAL) is a game without a win.
        void OnBattlegroundEndReward(Battleground* bg, Player* player, TeamId winnerTeamId) override
        {
            if (!Recorded(bg, player) || !TakeGame(bg, player))
                return;
            bool const won = player->GetBgTeamId() == winnerTeamId;
            if (won && !Started(bg))
                return;
            RecordGame(bg, player, won);
            RecordRank(bg, player);
        }

        // Leaving a running fight is a loss, whoever wins it later. The last player to leave ends the fight before this hook, so the status doesn't tell; leaving after the end finds the game recorded.
        void OnBattlegroundRemovePlayerAtLeave(Battleground* bg, Player* player) override
        {
            if (Recorded(bg, player) && Started(bg) && TakeGame(bg, player))
                RecordGame(bg, player, false);
        }

        void OnBattlegroundDestroy(Battleground* bg) override
        {
            if (!bg || !bg->isArena())
                return;
            std::lock_guard<std::mutex> guard(sGamesLock);
            sGames.erase(bg->GetInstanceID());
        }
    };

    class JournalTofuPvpArenaPlayer : public PlayerScript
    {
    public:
        JournalTofuPvpArenaPlayer() : PlayerScript("JournalTofuPvpArenaPlayer", { PLAYERHOOK_ON_DELETE_FROM_DB }) { }

        void OnPlayerDeleteFromDB(CharacterDatabaseTransaction trans, uint32 guid) override
        {
            trans->Append("DELETE FROM `mod_forever_journal_tofu_pvp_arena_results` WHERE `guid` = {}", guid);
            trans->Append("DELETE FROM `mod_forever_journal_tofu_pvp_arena_ranks` WHERE `guid` = {}", guid);
        }
    };

    class JournalTofuPvpArenaWorld : public WorldScript
    {
    public:
        JournalTofuPvpArenaWorld() : WorldScript("JournalTofuPvpArenaWorld", { WORLDHOOK_ON_STARTUP }) { }

        // Rows of characters deleted with plain SQL, before their GUIDs are reused.
        void OnStartup() override
        {
            if (!GetConfig().enabled)
                return;
            for (char const* table : { "mod_forever_journal_tofu_pvp_arena_results", "mod_forever_journal_tofu_pvp_arena_ranks" })
                CharacterDatabase.Execute("DELETE a FROM `{}` a LEFT JOIN `characters` c ON c.`guid` = a.`guid` WHERE c.`guid` IS NULL", table);
        }
    };
}

namespace Journal::PvpArena
{
    void HandleQueue(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        PvpWire::ArenaJoin const join = PvpWire::ReadArenaJoin(args);
        char const* result = join.size && join.mode ? JoinQueue(player, join.size, join.mode) : "bad";
        Send(player, "PVPQR:" + req + ":" + result);
        Send(player, "PVPQE:" + req);
    }

    void HandleRecord(Player* player, std::string const& req)
    {
        uint32 const guid = player->GetGUID().GetCounter();
        WorldSession* session = player->GetSession();
        std::string const query = Acore::StringFormat("SELECT CAST(0 AS UNSIGNED), CAST(`size` AS UNSIGNED), CAST(`best_rank` AS UNSIGNED), CAST(0 AS UNSIGNED), CAST(`reached` AS UNSIGNED) FROM `mod_forever_journal_tofu_pvp_arena_ranks` WHERE `guid` = {} "
            "UNION ALL SELECT CAST(`map` AS UNSIGNED), CAST(`size` AS UNSIGNED), CAST(`games` AS UNSIGNED), CAST(`wins` AS UNSIGNED), CAST(`first_time` AS UNSIGNED) FROM `mod_forever_journal_tofu_pvp_arena_results` WHERE `guid` = {}", guid, guid);
        // The callback runs on this session, so the session outlives it; the character may have changed.
        session->GetQueryProcessor().AddCallback(CharacterDatabase.AsyncQuery(query).WithCallback([session, guid, req](QueryResult result)
        {
            Player* viewer = session->GetPlayer();
            if (!viewer || viewer->GetGUID().GetCounter() != guid)
                return;
            std::vector<std::string> rows;
            for (uint32 map : ARENA_MAPS)
                rows.push_back("D," + std::to_string(map) + "," + Escape(Index::MapName(map), 40));
            if (result)
                do
                {
                    Field* f = result->Fetch();
                    uint32 v[5];
                    for (uint8 i = 0; i < 5; ++i)
                        v[i] = uint32(f[i].Get<uint64>());
                    if (!v[0])
                        rows.push_back("B," + std::to_string(v[1]) + "," + std::to_string(v[2]) + "," + std::to_string(v[4]));
                    else
                        rows.push_back("G," + std::to_string(v[0]) + "," + std::to_string(v[1]) + "," + std::to_string(v[2]) + "," + std::to_string(v[3]) + "," + std::to_string(v[4]));
                } while (result->NextRow());
            Send(viewer, "PVPTR:" + req + ":" + std::to_string(rows.size()));
            SendRows(viewer, "PVPTD:" + req, rows);
            Send(viewer, "PVPTE:" + req);
        }));
    }

    void HandleOrganizer(Player* player, std::string const& req)
    {
        // Every spawned Arena Organizer: a petitioner that isn't a tabard designer, as the core's petition handler tells arena charters from guild charters. World thread only.
        // event: the game event that spawns it (Arena Tournament, 31, has some near every starting area and capital), negative when the event takes it away, 0 for none.
        struct Organizer { uint32 entry; uint32 map; uint32 phaseMask; float x; float y; int32 event; };
        static std::vector<Organizer> const organizers = []()
        {
            std::unordered_map<uint32, int32> events;
            if (QueryResult result = WorldDatabase.Query("SELECT CAST(`guid` AS UNSIGNED), CAST(`eventEntry` AS SIGNED) FROM `game_event_creature`"))
                do
                    events[uint32(result->Fetch()[0].Get<uint64>())] = int32(result->Fetch()[1].Get<int64>());
                while (result->NextRow());
            std::vector<Organizer> out;
            for (auto const& [spawn, data] : sObjectMgr->GetAllCreatureData())
                if (CreatureTemplate const* t = sObjectMgr->GetCreatureTemplate(data.id))
                    if ((t->npcflag & UNIT_NPC_FLAG_PETITIONER) && !(t->npcflag & UNIT_NPC_FLAG_TABARDDESIGNER))
                        out.push_back({ data.id, data.mapid, data.phaseMask, data.posX, data.posY, events.count(uint32(spawn)) ? events[uint32(spawn)] : 0 });
            return out;
        }();

        Organizer const* best = nullptr;
        float bestDistance = 0.0f;
        FactionTemplateEntry const* own = player->GetFactionTemplateEntry();
        for (Organizer const& o : organizers)
        {
            if (o.map != player->GetMapId() || !(o.phaseMask & player->GetPhaseMask()) || (o.event && sGameEventMgr->IsActiveEvent(uint16(std::abs(o.event))) != (o.event > 0)))
                continue;
            CreatureTemplate const* t = sObjectMgr->GetCreatureTemplate(o.entry);
            FactionTemplateEntry const* faction = t ? sFactionTemplateStore.LookupEntry(t->faction) : nullptr;
            if (!t || (faction && own && faction->IsHostileTo(*own)))
                continue;
            float const distance = player->GetDistance2d(o.x, o.y);
            if (!best || distance < bestDistance)
            {
                best = &o;
                bestDistance = distance;
            }
        }
        std::string where = "-";
        if (best)
        {
            std::string const& name = sObjectMgr->GetCreatureTemplate(best->entry)->Name;
            where = Escape(name + ", " + std::to_string(uint32(bestDistance)) + " yards away");
            Index::SendPoi(player, best->map, best->x, best->y, name);
        }
        Send(player, "PVPFR:" + req + ":" + (best ? "1" : "0") + ":" + where);
        Send(player, "PVPFE:" + req);
    }

    void AddScripts()
    {
        new JournalTofuPvpArenaGames();
        new JournalTofuPvpArenaPlayer();
        new JournalTofuPvpArenaWorld();
    }
}
