/*
 * mod-forever-journal, Tofu Worldview fork: the PvP tab's Arena sub-tab, server side. Addon side: addon/Journal/TofuPvpArena.lua. The teams and members are rows of PVP (JournalTofuPvp.cpp).
 *
 *   PVPT:<req>  -> PVPTR:<req>:<rows>, PVPTD rows, PVPTE: the whole account's arena record; the addon picks what each view shows (Character, Horde, Alliance, or Account)
 *       D,<map>,<name>                                       an arena, in the order it is shown
 *       C,<guid>,<faction A|H>,<class>,<viewer 0/1>,<name>   a character of the account, shelved ones included, the asking one first
 *       T,<team>,<size 2|3|5>,<rating>,<week games>,<week wins>,<season games>,<season wins>,<rank>,<name>     an arena team at least one of them is on, once
 *       E,<team>,<background>,<emblem>,<emblem color>,<border>,<border color>                                  its banner, colors as ARGB numbers
 *       M,<team>,<guid>,<class>,<personal rating>,<season games>,<season wins>,<week games>,<online 0/1>,<name>,<race>,<gender>     a member of it, anyone's
 *       K,<guid>,<size>,<team rating>,<personal rating>      the highest ratings a character reached with any team of that size (the game's statistics; another character's as of its last save)
 *       B,<guid>,<size>,<best rank>,<reached>                the best rank a team of that size had right after a rated game of the character
 *       G,<guid>,<map>,<size>,<games>,<wins>,<first game>,<faction repeats>,<their wins>,<account repeats>,<their wins>     a character's rated games there with a team of that size
 *     A repeat is a game another character of the account had already counted on the same side: a faction's games are its characters' games less their faction repeats, the account's all games less the account repeats, so a match played by two of them counts once (Chris, 2026-12-21).
 *   PVPQ:<req>:<size 2|3|5>:<mode S|G|R>  -> PVPQR:<req>:<result>, PVPQE: joins the queue: S a skirmish alone, G a skirmish with the group, R a rated game with the arena team
 *       result: ok; stage (progression), level, disabled, battle (in a battleground or arena), queued (already in a queue), leader (no group, or not its leader), team (no arena team of that size), season (no season running), refused (the game's own message says why), bad
 *   PVPF:<req>  -> PVPFR:<req>:<found 0/1>:<where>, PVPFE: the nearest Arena Organizer on the character's map, with a flag on the world map
 *
 * Queueing: WorldSession::HandleBattlemasterJoinArena (core, BattleGroundHandler.cpp) with the same checks and packets in the same order, less the arena battlemaster it needs, plus the arena's progression stage. Runs on the world thread, as the core's handler does. After a core update, compare the two.
 *
 * Results count rated games only, from the day recording began, for the characters that played them (random and addclass bots are never recorded; games against them count). A game counts as the core counts a member's: a win only when the gates had opened, and leaving after that as a loss. Peak ratings are not kept here: the core has them per character as statistics (PEAKS).
 * Kept in core's shared record table (JournalAccount.h): KIND_ARENA_GAMES and KIND_ARENA_WINS by arena map * 10 + team size, and KIND_ARENA_RANK by team size. Repeats are rows of the first two kinds with FACTION_REPEAT or ACCOUNT_REPEAT added to the id.
 *
 * Released under the MIT License.
 */

#include "JournalTofuPvpArena.h"

#include "AchievementMgr.h"
#include "AllBattlegroundScript.h"
#include "ArenaSeasonMgr.h"
#include "ArenaTeam.h"
#include "ArenaTeamMgr.h"
#include "Battleground.h"
#include "BattlegroundMgr.h"
#include "BattlegroundQueue.h"
#include "CharacterCache.h"
#include "Chat.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "DisableMgr.h"
#include "GameEventMgr.h"
#include "Group.h"
#include "Journal.h"
#include "JournalAccount.h"
#include "JournalSources.h"
#include "JournalTofuPvpRank.h"
#include "JournalTofuPvpWire.h"
#include "LFGMgr.h"
#include "ObjectAccessor.h"
#include "ObjectMgr.h"
#include "Player.h"
#include "ScriptMgr.h"
#include "World.h"
#include "WorldSession.h"
#include <algorithm>
#include <cstdlib>
#include <map>
#include <memory>
#include <mutex>
#include <set>
#include <tuple>
#include <unordered_map>

namespace
{
    using namespace Journal;

    // The arenas, in the order they are shown: Nagrand Arena, Blade's Edge Arena, Ruins of Lordaeron, Dalaran Sewers, and The Ring of Valor. The brackets open with the first (as the sub-tab's lock).
    constexpr uint32 ARENA_MAPS[] = { 559, 562, 572, 617, 618 };

    // Added to the id of a KIND_ARENA_GAMES or KIND_ARENA_WINS row that counts a character's repeats: games another character of the account had already counted on the same side, one of the same faction or any.
    constexpr uint32 FACTION_REPEAT = 100000;
    constexpr uint32 ACCOUNT_REPEAT = 200000;

    // The game's statistics "Highest <size> man team rating" and "Highest <size> man personal rating".
    struct Peak { uint32 size; uint32 team; uint32 personal; };
    constexpr Peak PEAKS[] = { { 2, 374, 370 }, { 3, 590, 595 }, { 5, 589, 596 } };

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

    // A running rated arena.
    struct Game
    {
        std::unordered_map<uint32, bool> players;                       // guid -> this game is recorded for the character
        std::map<std::tuple<uint32, uint8, uint8>, bool> counted;       // account, side, and faction (ANY_FACTION for the account's own entry) that has the game already -> as a win
    };
    constexpr uint8 ANY_FACTION = 255;

    // By instance. Map threads.
    std::mutex sGamesLock;
    std::unordered_map<uint32, Game> sGames;

    // True the first time for a character that played in this arena; a game master who only watched never joined it.
    bool TakeGame(Battleground* bg, Player* player)
    {
        std::lock_guard<std::mutex> guard(sGamesLock);
        auto game = sGames.find(bg->GetInstanceID());
        if (game == sGames.end())
            return false;
        auto itr = game->second.players.find(player->GetGUID().GetCounter());
        if (itr == game->second.players.end() || itr->second)
            return false;
        itr->second = true;
        return true;
    }

    // The gates have opened. The core's test for a game that counts (Arena::EndBattleground): the delay runs down to 0 and stays there, and the arena has existed for 15 seconds.
    bool Started(Battleground* bg)
    {
        return bg->GetStartDelayTime() <= 0 && bg->GetStartTime() >= 15 * IN_MILLISECONDS;
    }

    // Counts the game for the account or one of its factions: whether it had the game already, and whether it had it as a win.
    std::pair<bool, bool> CountOnce(Battleground* bg, Player* player, uint8 faction, bool won)
    {
        std::lock_guard<std::mutex> guard(sGamesLock);
        auto game = sGames.find(bg->GetInstanceID());
        if (game == sGames.end())
            return { false, false };
        auto [itr, first] = game->second.counted.try_emplace({ player->GetSession()->GetAccountId(), uint8(player->GetBgTeamId()), faction }, won);
        bool const before = itr->second;
        itr->second = before || won;
        return { !first, !first && before };
    }

    void RecordGame(Battleground* bg, Player* player, bool won)
    {
        uint32 const id = bg->GetMapId() * 10 + uint32(bg->GetArenaType());
        Account::Record(player, Account::KIND_ARENA_GAMES, id);
        if (won)
            Account::Record(player, Account::KIND_ARENA_WINS, id);
        for (auto const& [faction, offset] : { std::pair<uint8, uint32>(uint8(player->GetTeamId(true)), FACTION_REPEAT), std::pair<uint8, uint32>(ANY_FACTION, ACCOUNT_REPEAT) })
        {
            auto const [repeat, wonBefore] = CountOnce(bg, player, faction, won);
            if (!repeat)
                continue;
            Account::Record(player, Account::KIND_ARENA_GAMES, id + offset);
            if (won && wonBefore)
                Account::Record(player, Account::KIND_ARENA_WINS, id + offset);
        }
    }

    // The rank is worked out by the core just before the end-of-match hook.
    void RecordRank(Battleground* bg, Player* player)
    {
        ArenaTeam* team = sArenaTeamMgr->GetArenaTeamById(bg->GetArenaTeamIdForTeam(player->GetBgTeamId()));
        if (!team || !team->GetStats().Rank)
            return;
        Account::RecordBest(player, Account::KIND_ARENA_RANK, uint32(bg->GetArenaType()), team->GetStats().Rank, Account::Best::LOWEST);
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
            sGames[bg->GetInstanceID()].players.emplace(player->GetGUID().GetCounter(), false);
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

    // ---- reading ----

    std::string Row(char kind, std::initializer_list<uint32> values, std::string const& name = "")
    {
        std::string row(1, kind);
        for (uint32 v : values)
            row += "," + std::to_string(v);
        return name.empty() ? row : row + "," + name;
    }

    // The T and M rows of every team one of the account's characters is on, by team id. World thread only: map threads change the teams at the end of a game.
    std::map<uint32, std::vector<std::string>> TeamRows(uint32 account)
    {
        std::map<uint32, std::vector<std::string>> teams;
        for (auto const& [id, team] : sArenaTeamMgr->GetArenaTeams())
        {
            if (!team || std::none_of(team->GetMembers().begin(), team->GetMembers().end(), [account](ArenaTeamMember const& m) { return sCharacterCache->GetCharacterAccountIdByGuid(m.Guid) == account; }))
                continue;
            ArenaTeamStats const& s = team->GetStats();
            std::vector<std::string>& rows = teams[id];
            rows.push_back(Row('T', { id, team->GetType(), s.Rating, s.WeekGames, s.WeekWins, s.SeasonGames, s.SeasonWins, s.Rank }, Escape(team->GetName(), 30)));
            for (ArenaTeamMember const& m : team->GetMembers())
            {
                CharacterCacheEntry const* known = sCharacterCache->GetCharacterCacheByGuid(m.Guid);
                rows.push_back(Row('M', { id, m.Guid.GetCounter(), m.Class, m.PersonalRating, m.SeasonGames, m.SeasonWins, m.WeekGames, ObjectAccessor::FindConnectedPlayer(m.Guid) ? 1u : 0u }, Escape(m.Name, 24)) + "," + std::to_string(known ? known->Race : 0) + "," + std::to_string(known ? known->Sex : 0));
            }
        }
        return teams;
    }

    // The criterion of a statistic with exactly one, else null.
    AchievementCriteriaEntry const* StatisticCriterion(uint32 achievement)
    {
        AchievementCriteriaEntryList const* criteria = sAchievementMgr->GetAchievementCriteriaByAchievement(achievement);
        return criteria && criteria->size() == 1 ? criteria->front() : nullptr;
    }

    // Three parts with the same columns: 1 the record rows (guid, kind, id, count, first, last), 2 the peak statistics of the characters but the viewer (guid, criterion, value), 3 the banners (team, colors and styles).
    std::string RecordQuery(std::string const& guids, std::string const& others, std::string const& criteria, std::string const& teams)
    {
        std::string query = Acore::StringFormat("SELECT CAST(1 AS UNSIGNED), CAST(`guid` AS UNSIGNED), CAST(`kind` AS UNSIGNED), CAST(`id` AS UNSIGNED), CAST(`count` AS UNSIGNED), CAST(`first` AS UNSIGNED), CAST(`last` AS UNSIGNED) FROM `mod_forever_journal_tofu_account_record` WHERE `guid` IN ({}) AND `kind` IN ({}, {}, {})",
            guids, uint32(Account::KIND_ARENA_GAMES), uint32(Account::KIND_ARENA_WINS), uint32(Account::KIND_ARENA_RANK));
        if (!others.empty() && !criteria.empty())
            query += Acore::StringFormat(" UNION ALL SELECT CAST(2 AS UNSIGNED), CAST(`guid` AS UNSIGNED), CAST(`criteria` AS UNSIGNED), CAST(`counter` AS UNSIGNED), CAST(0 AS UNSIGNED), CAST(0 AS UNSIGNED), CAST(0 AS UNSIGNED) FROM `character_achievement_progress` WHERE `guid` IN ({}) AND `criteria` IN ({})", others, criteria);
        if (!teams.empty())
            query += Acore::StringFormat(" UNION ALL SELECT CAST(3 AS UNSIGNED), CAST(`arenaTeamId` AS UNSIGNED), CAST(`backgroundColor` AS UNSIGNED), CAST(`emblemStyle` AS UNSIGNED), CAST(`emblemColor` AS UNSIGNED), CAST(`borderStyle` AS UNSIGNED), CAST(`borderColor` AS UNSIGNED) FROM `arena_team` WHERE `arenaTeamId` IN ({})", teams);
        return query;
    }

    // A character's games on one arena with one team size: its own, its faction repeats, and its account repeats.
    struct Results
    {
        uint32 games[3] = {};
        uint32 wins[3] = {};
        uint32 first = 0;
    };

    // The rows the database answers for: E, B, G, and K.
    void AddRecordRows(std::vector<std::string>& rows, QueryResult result, Player* viewer)
    {
        std::map<std::pair<uint32, uint32>, Results> games;                         // guid and arena map * 10 + size
        std::map<std::pair<uint32, uint32>, uint32> statistics;                     // guid and criterion
        std::set<uint32> withPeaks;
        if (result)
            do
            {
                Field* f = result->Fetch();
                uint32 v[7];
                for (uint8 i = 0; i < 7; ++i)
                    v[i] = uint32(f[i].Get<uint64>());
                if (v[0] == 3)
                    rows.push_back(Row('E', { v[1], v[2], v[3], v[4], v[5], v[6] }));
                else if (v[0] == 2)
                {
                    statistics[{ v[1], v[2] }] = v[3];
                    withPeaks.insert(v[1]);
                }
                else if (v[2] == uint32(Account::KIND_ARENA_RANK))
                    rows.push_back(Row('B', { v[1], v[3], v[4], v[6] }));
                else
                {
                    uint32 const part = v[3] / FACTION_REPEAT;
                    if (part > 2)
                        continue;
                    Results& r = games[{ v[1], v[3] % FACTION_REPEAT }];
                    if (v[2] == uint32(Account::KIND_ARENA_WINS))
                        r.wins[part] = v[4];
                    else
                    {
                        r.games[part] = v[4];
                        if (!part)
                            r.first = v[5];
                    }
                }
            } while (result->NextRow());
        for (auto const& [key, r] : games)
            rows.push_back(Row('G', { key.first, key.second / 10, key.second % 10, r.games[0], r.wins[0], r.first, r.games[1], r.wins[1], r.games[2], r.wins[2] }));

        uint32 const me = viewer->GetGUID().GetCounter();
        withPeaks.insert(me);
        for (uint32 guid : withPeaks)
            for (Peak const& peak : PEAKS)
            {
                auto value = [&](uint32 statistic) -> uint32
                {
                    AchievementCriteriaEntry const* criterion = StatisticCriterion(statistic);
                    if (!criterion)
                        return 0;
                    if (guid == me)
                    {
                        CriteriaProgress const* progress = viewer->GetAchievementMgr()->GetCriteriaProgress(criterion);
                        return progress ? progress->counter : 0;
                    }
                    auto itr = statistics.find({ guid, criterion->ID });
                    return itr == statistics.end() ? 0 : itr->second;
                };
                uint32 const team = value(peak.team);
                uint32 const personal = value(peak.personal);
                if (team || personal)
                    rows.push_back(Row('K', { guid, peak.size, team, personal }));
            }
    }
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
        // Read here, on the world thread; Load's callback runs on a map thread.
        auto teams = std::make_shared<std::map<uint32, std::vector<std::string>>>(TeamRows(player->GetSession()->GetAccountId()));
        Account::Load(player, {}, [req, teams](Player* viewer, Account::Snapshot const& snap)
        {
            auto join = [](std::string& list, uint32 id) { list += (list.empty() ? "" : ",") + std::to_string(id); };
            auto rows = std::make_shared<std::vector<std::string>>();
            for (uint32 map : ARENA_MAPS)
                rows->push_back(Row('D', { map }, Escape(Index::MapName(map), 40)));
            std::string guids, others, criteria, teamIds;
            for (Account::Character const& c : snap.characters)
            {
                rows->push_back("C," + std::to_string(c.guid) + (c.team == TEAM_HORDE ? ",H," : ",A,") + std::to_string(c.cls) + (c.guid == snap.viewer ? ",1," : ",0,") + Escape(c.name, 24));
                join(guids, c.guid);
                if (c.guid != snap.viewer)
                    join(others, c.guid);
            }
            if (guids.empty())
                join(guids, snap.viewer);
            for (auto const& [id, teamRows] : *teams)
            {
                rows->insert(rows->end(), teamRows.begin(), teamRows.end());
                join(teamIds, id);
            }
            for (Peak const& peak : PEAKS)
                for (uint32 statistic : { peak.team, peak.personal })
                    if (AchievementCriteriaEntry const* criterion = StatisticCriterion(statistic))
                        join(criteria, criterion->ID);

            // The second callback runs on this session too, so the session outlives it; the character may have changed.
            WorldSession* session = viewer->GetSession();
            uint32 const guid = snap.viewer;
            session->GetQueryProcessor().AddCallback(CharacterDatabase.AsyncQuery(RecordQuery(guids, others, criteria, teamIds)).WithCallback([session, guid, req, rows](QueryResult result)
            {
                Player* asker = session->GetPlayer();
                if (!asker || asker->GetGUID().GetCounter() != guid)
                    return;
                AddRecordRows(*rows, result, asker);
                Send(asker, "PVPTR:" + req + ":" + std::to_string(rows->size()));
                SendRows(asker, "PVPTD:" + req, *rows);
                Send(asker, "PVPTE:" + req);
            }));
        });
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
    }
}
