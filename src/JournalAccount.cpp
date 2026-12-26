/*
 * mod-forever-journal, Tofu Worldview fork: account-wide progress (JournalAccount.h).
 *
 * Wire (prefix ACCT, cost 2):
 *   ACCT:<req>                    roster. ACCTR:<req>:<characters>, then ACCTD rows
 *                                 C,<guid>,<name>,<race>,<class>,<gender>,<level>,<team>,<stage>,<online>
 *                                 (the viewer first, then by character order), then ACCTE.
 *   ACCTW:<req>:<kind>:<id>       who has one entry. ACCTWR:<req>:<characters>, then ACCTWD rows
 *                                 W,<guid>,<date> (earliest first, dates of 0 last), then ACCTWE.
 *                                 <kind> is a letter: A achievement, Q quest, T title, S spell,
 *                                 K kill, L love, G gear seen, U used, H held, N lore, B book, P ganker, O world PvP objective,
 *                                 M arena games, W arena wins, R arena rank, D duel honor, V PvP figure, Y achievement copied by Sync, I bounty target by kind, X twink item used, Z bigger victim, J twink item bought, F gold lost to Asmongold, C gold paid back on loans.
 *
 * Released under the MIT License.
 */

#include "JournalAccount.h"
#include "Journal.h"
#include "JournalTofu.h"
#include "AchievementMgr.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "GameTime.h"
#include "Log.h"
#include "ObjectAccessor.h"
#include "Player.h"
#include "QueryResult.h"
#include "ScriptMgr.h"
#include "StringFormat.h"
#include "WorldSession.h"
#include <algorithm>
#include <memory>
#include <set>
#include <sstream>

#if __has_include("RandomPlayerbotMgr.h")
#include "RandomPlayerbotMgr.h"
#define TOFU_ACCOUNT_HAS_PLAYERBOTS 1
#endif

namespace Journal::Account
{
    namespace
    {
        constexpr uint32 PROGRESSION_QUEST_BASE = 66000; // mod-individual-progression: quest 66000 + state
        constexpr uint8 STATE_MAX = 18;
        constexpr uint32 KNOWN_TITLE_WORDS = 6;          // characters.knownTitles: KNOWN_TITLES_SIZE * 2 uint32 words

        constexpr std::array<char, KIND_COUNT> LETTERS = { 'A', 'Q', 'T', 'S', 'K', 'L', 'G', 'U', 'H', 'N', 'B', 'P', 'O', 'M', 'W', 'R', 'D', 'V', 'Y', 'I', 'X', 'Z', 'J', 'F', 'C' };

        std::string IdList(std::vector<uint32> const& ids)
        {
            std::string out;
            for (uint32 id : ids)
            {
                if (!out.empty())
                    out += ',';
                out += std::to_string(id);
            }
            return out;
        }

        // The ids of a request, as a set (empty = every entry).
        using Wanted = std::array<std::pair<bool, std::set<uint32>>, KIND_COUNT>;

        bool Wants(Wanted const& wanted, Kind kind, uint32 id)
        {
            return wanted[kind].first && (wanted[kind].second.empty() || wanted[kind].second.count(id));
        }

        // The spells a skill brings along by itself (SkillLineAbility: a Death Knight's bandages, the first recipes of each profession, runes). The core keeps them for the session only, so character_spell lacks them; a character has them by its skill.
        struct Rewarded { uint32 spell; uint32 skill; uint32 value; uint32 races; uint32 classes; };

        std::vector<Rewarded> const& RewardedSpells()
        {
            static std::vector<Rewarded> const all = []
            {
                std::vector<Rewarded> out;
                for (uint32 i = 0; i < sSkillLineAbilityStore.GetNumRows(); ++i)
                    if (SkillLineAbilityEntry const* a = sSkillLineAbilityStore.LookupEntry(i))
                    {
                        if (a->AcquireMethod == SKILL_LINE_ABILITY_LEARNED_ON_SKILL_VALUE)
                            out.push_back({ a->Spell, a->SkillLine, a->MinSkillLineRank, a->RaceMask, a->ClassMask });
                        else if (a->AcquireMethod == SKILL_LINE_ABILITY_LEARNED_ON_SKILL_LEARN)
                            out.push_back({ a->Spell, a->SkillLine, 0, a->RaceMask, a->ClassMask });
                    }
                return out;
            }();
            return all;
        }

        // The part of the query for those, or empty when none is asked for.
        std::string RewardedQuery(std::string const& owned, std::set<uint32> const& spells)
        {
            std::string list;
            for (Rewarded const& r : RewardedSpells())
                if (spells.count(r.spell))
                    list += list.empty() ? Acore::StringFormat("SELECT {} AS `spell`, {} AS `skill`, {} AS `need`, {} AS `races`, {} AS `classes`", r.spell, r.skill, r.value, r.races, r.classes)
                        : Acore::StringFormat(" UNION ALL SELECT {}, {}, {}, {}, {}", r.spell, r.skill, r.value, r.races, r.classes);
            if (list.empty())
                return list;
            return Acore::StringFormat("SELECT CAST({} AS UNSIGNED), CAST(c.`guid` AS UNSIGNED), CAST(a.`spell` AS UNSIGNED), CAST(0 AS UNSIGNED) FROM ({}) a JOIN `character_skills` x ON x.`skill` = a.`skill` AND x.`value` >= a.`need` JOIN `characters` c ON c.`guid` = x.`guid` "
                "WHERE {} AND (a.`races` = 0 OR (a.`races` & (1 << (c.`race` - 1))) > 0) AND (a.`classes` = 0 OR (a.`classes` & (1 << (c.`class` - 1))) > 0)", uint32(KIND_SPELL), list, owned);
        }

        // One UNION ALL part per kind that the database answers: (kind, guid, id, date), all
        // cast to UNSIGNED so every part has the same column types. Titles come from the roster.
        std::string ProgressQuery(uint32 account, Wanted const& wanted)
        {
            std::string const owned = Acore::StringFormat("c.`account` = {} AND c.`deleteInfos_Name` IS NULL", account);
            std::vector<std::string> parts;
            auto add = [&](Kind kind, std::string const& from, std::string const& idColumn, std::string const& dateColumn, std::string const& extra)
            {
                if (!wanted[kind].first)
                    return;
                std::string filter = extra;
                if (!wanted[kind].second.empty())
                    filter += Acore::StringFormat(" AND {} IN ({})", idColumn, IdList(std::vector<uint32>(wanted[kind].second.begin(), wanted[kind].second.end())));
                parts.push_back(Acore::StringFormat("SELECT CAST({} AS UNSIGNED), CAST(c.`guid` AS UNSIGNED), CAST({} AS UNSIGNED), CAST({} AS UNSIGNED) FROM {} WHERE {}{}",
                    uint32(kind), idColumn, dateColumn, from, owned, filter));
            };
            add(KIND_ACHIEVEMENT, "`character_achievement` x JOIN `characters` c ON c.`guid` = x.`guid`", "x.`achievement`", "x.`date`", "");
            add(KIND_QUEST, "`character_queststatus_rewarded` x JOIN `characters` c ON c.`guid` = x.`guid`", "x.`quest`", "0", " AND x.`active` = 1");
            add(KIND_SPELL, "`character_spell` x JOIN `characters` c ON c.`guid` = x.`guid`", "x.`spell`", "0", "");
            if (wanted[KIND_SPELL].first)
                if (std::string rewarded = RewardedQuery(owned, wanted[KIND_SPELL].second); !rewarded.empty())
                    parts.push_back(std::move(rewarded));
            add(KIND_KILL, "`mod_forever_journal_tofu_bounty_kill` x JOIN `characters` c ON c.`guid` = x.`guid`", "x.`entry`", "x.`first_kill`", " AND x.`kills` > 0");
            add(KIND_LOVE, "`mod_forever_journal_tofu_bounty_kill` x JOIN `characters` c ON c.`guid` = x.`guid`", "x.`entry`", "x.`first_love`", " AND x.`first_love` > 0");
            add(KIND_GEAR, "`mod_forever_journal_tofu_gear_seen` x JOIN `characters` c ON c.`guid` = x.`guid`", "x.`item`", "x.`first_seen`", "");
            add(KIND_USED, "`mod_forever_journal_tofu_collections_used` x JOIN `characters` c ON c.`guid` = x.`guid`", "x.`item`", "x.`first_used`", "");
            add(KIND_HELD, "`character_inventory` ci JOIN `item_instance` ii ON ii.`guid` = ci.`item` JOIN `characters` c ON c.`guid` = ci.`guid`", "ii.`itemEntry`", "0", "");
            add(KIND_LORE, "`mod_forever_journal_lore_known` x JOIN `characters` c ON c.`guid` = x.`guid`", "x.`entry`", "x.`time`", "");
            add(KIND_BOOK, "`mod_forever_journal_book_read` x JOIN `characters` c ON c.`guid` = x.`guid`", "x.`book`", "x.`time`", "");
            add(KIND_GANKER, "`mod_forever_journal_tofu_pvp_kills` x JOIN `characters` c ON c.`guid` = x.`guid`", "x.`ganker`", "x.`first_kill`", " AND x.`kills` > 0");
            add(KIND_OBJECTIVE, "`mod_forever_journal_tofu_pvp_objectives` x JOIN `characters` c ON c.`guid` = x.`guid`", "x.`objective`", "x.`first_time`", "");
            for (uint32 kind = KIND_RECORD_FIRST; kind < KIND_COUNT; ++kind)
                add(Kind(kind), "`mod_forever_journal_tofu_account_record` x JOIN `characters` c ON c.`guid` = x.`guid`", "x.`id`", "x.`first`", Acore::StringFormat(" AND x.`kind` = {}", kind));
            std::string query;
            for (std::string const& part : parts)
            {
                if (!query.empty())
                    query += " UNION ALL ";
                query += part;
            }
            return query;
        }

        bool FromViewerMemory(Kind kind)
        {
            return kind == KIND_ACHIEVEMENT || kind == KIND_QUEST || kind == KIND_TITLE || kind == KIND_SPELL || kind == KIND_HELD;
        }

        void AddDone(Snapshot& snap, Kind kind, uint32 id, uint32 guid, uint32 date)
        {
            std::vector<Done>& list = snap.done[kind][id];
            for (Done& d : list)
            {
                if (d.guid == guid)
                {
                    if (date && (!d.date || date < d.date))
                        d.date = date;
                    return;
                }
            }
            list.push_back({ guid, date });
        }

        // Which characters have an achievement only because Sync copied it.
        void MarkCopies(Snapshot& snap)
        {
            for (auto const& [id, copies] : snap.done[KIND_SYNCED_ACHIEVEMENT])
                if (auto itr = snap.done[KIND_ACHIEVEMENT].find(id); itr != snap.done[KIND_ACHIEVEMENT].end())
                    for (Done& d : itr->second)
                        if (std::any_of(copies.begin(), copies.end(), [&d](Done const& c) { return c.guid == d.guid; }))
                            d.copied = true;
        }

        // Titles a knownTitles string holds, as CharTitles ids.
        void AddTitles(Snapshot& snap, Wanted const& wanted, uint32 guid, std::string const& known)
        {
            std::istringstream in(known);
            std::array<uint32, KNOWN_TITLE_WORDS> words = {};
            for (uint32 i = 0; i < KNOWN_TITLE_WORDS && (in >> words[i]); ++i)
                ;
            for (CharTitlesEntry const* title : sCharTitlesStore)
            {
                if (!title)
                    continue;
                uint32 bit = title->bit_index;
                if (bit / 32 < KNOWN_TITLE_WORDS && (words[bit / 32] & (1u << (bit % 32))) && Wants(wanted, KIND_TITLE, title->ID))
                    AddDone(snap, KIND_TITLE, title->ID, guid, 0);
            }
        }

        // The viewer's own achievements, quests, titles, spells, and items, from memory.
        void AddViewer(Snapshot& snap, Wanted const& wanted, Player* viewer)
        {
            uint32 const guid = viewer->GetGUID().GetCounter();
            if (wanted[KIND_ACHIEVEMENT].first)
                for (auto const& [id, data] : viewer->GetAchievementMgr()->GetCompletedAchievements())
                    if (Wants(wanted, KIND_ACHIEVEMENT, id))
                        AddDone(snap, KIND_ACHIEVEMENT, id, guid, uint32(data.date));
            if (wanted[KIND_QUEST].first)
                for (uint32 id : viewer->getRewardedQuests())
                    if (Wants(wanted, KIND_QUEST, id))
                        AddDone(snap, KIND_QUEST, id, guid, 0);
            if (wanted[KIND_TITLE].first)
                for (CharTitlesEntry const* title : sCharTitlesStore)
                    if (title && viewer->HasTitle(title) && Wants(wanted, KIND_TITLE, title->ID))
                        AddDone(snap, KIND_TITLE, title->ID, guid, 0);
            for (uint32 id : wanted[KIND_SPELL].second)
                if (viewer->HasSpell(id))
                    AddDone(snap, KIND_SPELL, id, guid, 0);
            for (uint32 id : wanted[KIND_HELD].second)
                if (viewer->GetItemCount(id, true))
                    AddDone(snap, KIND_HELD, id, guid, 0);
        }

        void Sort(Snapshot& snap)
        {
            std::unordered_map<uint32, std::size_t> rank;
            for (std::size_t i = 0; i < snap.characters.size(); ++i)
                rank[snap.characters[i].guid] = i;
            for (auto& byId : snap.done)
                for (auto& [id, list] : byId)
                    std::stable_sort(list.begin(), list.end(), [&rank](Done const& a, Done const& b)
                    {
                        if (a.copied != b.copied)
                            return b.copied;
                        if ((a.date == 0) != (b.date == 0))
                            return a.date != 0;
                        if (a.date != b.date)
                            return a.date < b.date;
                        return rank[a.guid] < rank[b.guid];
                    });
        }
    }

    bool Snapshot::InView(uint32 guid, View view) const
    {
        if (view == View::CHARACTER)
            return guid == viewer;
        Character const* c = Find(guid);
        if (!c)
            return false;
        if (view == View::ACCOUNT)
            return true;
        return (c->team == TEAM_HORDE) == (view == View::HORDE);
    }

    bool Snapshot::Has(Kind kind, uint32 id, View view) const
    {
        if (std::vector<Done> const* list = Who(kind, id))
            for (Done const& d : *list)
                if (InView(d.guid, view))
                    return true;
        return false;
    }

    bool Snapshot::ViewerHas(Kind kind, uint32 id) const
    {
        if (std::vector<Done> const* list = Who(kind, id))
            for (Done const& d : *list)
                if (d.guid == viewer)
                    return true;
        return false;
    }

    std::vector<Done> const* Snapshot::Who(Kind kind, uint32 id) const
    {
        if (kind >= KIND_COUNT)
            return nullptr;
        auto itr = done[kind].find(id);
        return itr == done[kind].end() || itr->second.empty() ? nullptr : &itr->second;
    }

    std::vector<Done> Snapshot::Who(Kind kind, uint32 id, View view) const
    {
        std::vector<Done> out;
        if (std::vector<Done> const* list = Who(kind, id))
            for (Done const& d : *list)
                if (InView(d.guid, view))
                    out.push_back(d);
        return out;
    }

    Done const* Snapshot::First(Kind kind, uint32 id, View view) const
    {
        Done const* first = nullptr;
        if (std::vector<Done> const* list = Who(kind, id))
            for (Done const& d : *list)
                if (InView(d.guid, view))
                {
                    if (!d.date)
                        return nullptr;
                    if (!first)
                        first = &d;
                }
        return first;
    }

    Count Snapshot::CountOf(Entry const& entry, View view) const
    {
        Character const* me = Find(viewer);
        bool const mine = me && (entry.team == TEAM_BOTH || (entry.team == TEAM_HORDE) == (me->team == TEAM_HORDE))
            && (!entry.classMask || (me->cls && (entry.classMask & (1u << (me->cls - 1)))));
        if (view == View::CHARACTER || entry.scope == Scope::CHARACTER)
        {
            if (!mine || !InView(viewer, view))
                return {};
            return { ViewerHas(entry.kind, entry.id) ? 1u : 0u, 1 };
        }
        if (view == View::ACCOUNT)
        {
            if (entry.scope == Scope::ACCOUNT)
                return { Has(entry.kind, entry.id) ? 1u : 0u, 1 };
            Count out;
            for (View side : { View::ALLIANCE, View::HORDE })
            {
                Count const c = CountOf(entry, side);
                out.done += c.done;
                out.total += c.total;
            }
            return out;
        }
        if (entry.team != TEAM_BOTH && (entry.team == TEAM_HORDE) != (view == View::HORDE))
            return {};
        return { Has(entry.kind, entry.id, view) ? 1u : 0u, 1 };
    }

    Count Snapshot::CountOf(std::vector<Entry> const& entries, View view) const
    {
        Count out;
        for (Entry const& entry : entries)
        {
            Count const c = CountOf(entry, view);
            out.done += c.done;
            out.total += c.total;
        }
        return out;
    }

    Character const* Snapshot::Find(uint32 guid) const
    {
        for (Character const& c : characters)
            if (c.guid == guid)
                return &c;
        return nullptr;
    }

    bool Tracked(Player* player)
    {
        if (!player)
            return false;
#ifdef TOFU_ACCOUNT_HAS_PLAYERBOTS
        if (sRandomPlayerbotMgr.IsRandomBot(player) || sRandomPlayerbotMgr.IsAddclassBot(player))
            return false;
#endif
        return true;
    }

    namespace
    {
        bool Recordable(Player* player, Kind kind)
        {
            return kind >= KIND_RECORD_FIRST && kind < KIND_COUNT && Journal::GetConfig().enabled && Tracked(player);
        }
    }

    bool Record(Player* player, Kind kind, uint32 id, uint32 amount)
    {
        if (!amount || !Recordable(player, kind))
            return false;
        uint32 const now = uint32(GameTime::GetGameTime().count());
        CharacterDatabase.Execute("INSERT INTO `mod_forever_journal_tofu_account_record` (`guid`, `kind`, `id`, `count`, `first`, `last`) VALUES ({}, {}, {}, {}, {}, {}) "
            "ON DUPLICATE KEY UPDATE `count` = `count` + VALUES(`count`), `last` = VALUES(`last`)",
            player->GetGUID().GetCounter(), uint32(kind), id, amount, now, now);
        return true;
    }

    bool RecordBest(Player* player, Kind kind, uint32 id, uint32 value, Best best)
    {
        if (!Recordable(player, kind))
            return false;
        uint32 const now = uint32(GameTime::GetGameTime().count());
        // `last` is set before `count`: the assignments run in order, and it compares with the old value.
        CharacterDatabase.Execute("INSERT INTO `mod_forever_journal_tofu_account_record` (`guid`, `kind`, `id`, `count`, `first`, `last`) VALUES ({}, {}, {}, {}, {}, {}) "
            "ON DUPLICATE KEY UPDATE `last` = IF(VALUES(`count`) {} `count`, VALUES(`last`), `last`), `count` = {}(`count`, VALUES(`count`))",
            player->GetGUID().GetCounter(), uint32(kind), id, value, now, now, best == Best::LOWEST ? "<" : ">", best == Best::LOWEST ? "LEAST" : "GREATEST");
        return true;
    }

    char ViewLetter(View view)
    {
        switch (view)
        {
            case View::CHARACTER: return 'C';
            case View::ALLIANCE: return 'A';
            case View::HORDE: return 'H';
            default: return 'E';
        }
    }

    View ViewFromLetter(char letter, View fallback)
    {
        switch (letter)
        {
            case 'C': return View::CHARACTER;
            case 'E': return View::ACCOUNT;
            case 'A': return View::ALLIANCE;
            case 'H': return View::HORDE;
            default: return fallback;
        }
    }

    char KindLetter(Kind kind)
    {
        return kind < KIND_COUNT ? LETTERS[kind] : '?';
    }

    Kind KindFromLetter(char letter)
    {
        for (uint8 i = 0; i < KIND_COUNT; ++i)
            if (LETTERS[i] == letter)
                return Kind(i);
        return KIND_COUNT;
    }

    void Load(Player* viewer, Request request, Callback callback)
    {
        if (!viewer || !viewer->GetSession() || Journal::IsBot(viewer) || !callback)
            return;

        auto wanted = std::make_shared<Wanted>();
        for (auto& [kind, ids] : request)
        {
            if (kind >= KIND_COUNT)
                continue;
            if (ids.empty() && (kind == KIND_SPELL || kind == KIND_HELD))
                continue;
            (*wanted)[kind].first = true;
            (*wanted)[kind].second.insert(ids.begin(), ids.end());
        }
        // MarkCopies needs the copies of whatever achievements are asked for.
        if ((*wanted)[KIND_ACHIEVEMENT].first)
            (*wanted)[KIND_SYNCED_ACHIEVEMENT] = (*wanted)[KIND_ACHIEVEMENT];

        WorldSession* session = viewer->GetSession();
        ObjectGuid const viewerGuid = viewer->GetGUID();
        uint32 const account = session->GetAccountId();
        bool const stages = Journal::GetConfig().progressionEnabled && Journal::GetConfig().eraLocks;
        auto snap = std::make_shared<Snapshot>();
        snap->account = account;
        snap->viewer = viewerGuid.GetCounter();
        auto titles = std::make_shared<std::vector<std::pair<uint32, std::string>>>();

        std::string const roster = Acore::StringFormat(
            "SELECT CAST(c.`guid` AS UNSIGNED), c.`name`, CAST(c.`race` AS UNSIGNED), CAST(c.`class` AS UNSIGNED), CAST(c.`gender` AS UNSIGNED), "
            "CAST(c.`level` AS UNSIGNED), COALESCE(c.`knownTitles`, ''), CAST(COALESCE((SELECT MAX(q.`quest`) FROM `character_queststatus_rewarded` q "
            "WHERE q.`guid` = c.`guid` AND q.`active` = 1 AND q.`quest` BETWEEN {} AND {}), 0) AS UNSIGNED) "
            "FROM `characters` c WHERE c.`account` = {} AND c.`deleteInfos_Name` IS NULL ORDER BY COALESCE(c.`order`, c.`guid`)",
            PROGRESSION_QUEST_BASE + 1, PROGRESSION_QUEST_BASE + STATE_MAX, account);
        std::string const progress = ProgressQuery(account, *wanted);

        // Checked on the viewer's session after each query: the character must still be the one that asked.
        auto current = [session, viewerGuid]() -> Player*
        {
            Player* player = session->GetPlayer();
            return player && player->GetGUID() == viewerGuid ? player : nullptr;
        };

        auto finish = [snap, wanted, titles, current, callback](QueryResult result)
        {
            Player* player = current();
            if (!player)
                return;
            uint32 const me = snap->viewer;
            if (result)
            {
                do
                {
                    Field* f = result->Fetch();
                    Kind kind = Kind(f[0].Get<uint64>());
                    uint32 guid = uint32(f[1].Get<uint64>());
                    if (kind >= KIND_COUNT || (guid == me && FromViewerMemory(kind)) || !snap->Find(guid))
                        continue;
                    AddDone(*snap, kind, uint32(f[2].Get<uint64>()), guid, uint32(f[3].Get<uint64>()));
                } while (result->NextRow());
            }
            if ((*wanted)[KIND_TITLE].first)
                for (auto const& [guid, known] : *titles)
                    if (guid != me)
                        AddTitles(*snap, *wanted, guid, known);
            AddViewer(*snap, *wanted, player);
            MarkCopies(*snap);
            Sort(*snap);
            callback(player, *snap);
        };

        session->GetQueryProcessor().AddCallback(CharacterDatabase.AsyncQuery(roster)
            .WithChainingCallback([snap, titles, current, stages, progress, finish](QueryCallback& next, QueryResult result)
            {
                Player* player = current();
                if (!player)
                    return;
                if (result)
                {
                    do
                    {
                        Field* f = result->Fetch();
                        Character c;
                        c.guid = uint32(f[0].Get<uint64>());
                        c.name = f[1].Get<std::string>();
                        c.race = uint8(f[2].Get<uint64>());
                        c.cls = uint8(f[3].Get<uint64>());
                        c.gender = uint8(f[4].Get<uint64>());
                        c.level = uint8(f[5].Get<uint64>());
                        titles->emplace_back(c.guid, f[6].Get<std::string>());
                        uint64 quest = f[7].Get<uint64>();
                        c.stage = !stages ? STATE_MAX : quest > PROGRESSION_QUEST_BASE ? uint8(quest - PROGRESSION_QUEST_BASE) : 0;
                        c.team = uint8(Player::TeamIdForRace(c.race));
                        c.online = ObjectAccessor::FindConnectedPlayer(ObjectGuid::Create<HighGuid::Player>(c.guid)) != nullptr;
                        snap->characters.push_back(std::move(c));
                    } while (result->NextRow());
                }
                // The viewer first, with its live level and stage.
                auto self = std::find_if(snap->characters.begin(), snap->characters.end(), [&snap](Character const& c) { return c.guid == snap->viewer; });
                if (self != snap->characters.end())
                {
                    self->level = player->GetLevel();
                    self->stage = Journal::ProgressionState(player);
                    self->online = true;
                    std::rotate(snap->characters.begin(), self, self + 1);
                }
                if (progress.empty())
                {
                    finish(QueryResult(nullptr));
                    return;
                }
                // SetNextQuery takes only the next query's result, not its callbacks, so finish is added to this chain first.
                next.WithCallback(std::function<void(QueryResult)>(finish)).SetNextQuery(CharacterDatabase.AsyncQuery(progress));
            }));
    }
}

namespace
{
    using namespace Journal::Account;

    void HandleAccount(Player* player, std::string_view command, std::string const& req, std::vector<std::string_view> const& args)
    {
        std::string const cmd(command);
        if (cmd == "ACCT")
        {
            Load(player, {}, [req, cmd](Player* viewer, Snapshot const& snap)
            {
                std::vector<std::string> rows;
                for (Character const& c : snap.characters)
                    rows.push_back(Acore::StringFormat("C,{},{},{},{},{},{},{},{},{}", c.guid, Journal::Escape(c.name), c.race, c.cls, c.gender, c.level, c.team, c.stage, c.online ? 1 : 0));
                Journal::Send(viewer, cmd + "R:" + req + ":" + std::to_string(rows.size()));
                Journal::SendRows(viewer, cmd + "D:" + req, rows);
                Journal::Send(viewer, cmd + "E:" + req);
            });
            return;
        }
        if (cmd == "ACCTW")
        {
            uint32 id = 0;
            Kind kind = args.size() > 2 && args[2].size() == 1 ? KindFromLetter(args[2][0]) : KIND_COUNT;
            if (kind == KIND_COUNT || args.size() < 4 || !Journal::ParseUInt(args[3], id))
            {
                Journal::SendError(player, req, "bad request");
                return;
            }
            Load(player, { { kind, { id } } }, [req, cmd, kind, id](Player* viewer, Snapshot const& snap)
            {
                std::vector<std::string> rows;
                if (std::vector<Done> const* who = snap.Who(kind, id))
                    for (Done const& d : *who)
                        rows.push_back(Acore::StringFormat("W,{},{}", d.guid, d.date));
                Journal::Send(viewer, cmd + "R:" + req + ":" + std::to_string(rows.size()));
                Journal::SendRows(viewer, cmd + "D:" + req, rows);
                Journal::Send(viewer, cmd + "E:" + req);
            });
            return;
        }
        Journal::SendError(player, req, "unknown");
    }

    // The shared record table's rows go with their character.
    class JournalAccountRecordPlayer : public PlayerScript
    {
    public:
        JournalAccountRecordPlayer() : PlayerScript("JournalAccountRecordPlayer", { PLAYERHOOK_ON_DELETE_FROM_DB }) { }

        void OnPlayerDeleteFromDB(CharacterDatabaseTransaction trans, uint32 guid) override
        {
            trans->Append("DELETE FROM `mod_forever_journal_tofu_account_record` WHERE `guid` = {}", guid);
        }
    };

    class JournalAccountRecordWorld : public WorldScript
    {
    public:
        JournalAccountRecordWorld() : WorldScript("JournalAccountRecordWorld", { WORLDHOOK_ON_STARTUP }) { }

        // Rows of characters deleted with plain SQL, before their GUIDs are reused.
        void OnStartup() override
        {
            if (Journal::GetConfig().enabled)
                CharacterDatabase.Execute("DELETE r FROM `mod_forever_journal_tofu_account_record` r LEFT JOIN `characters` c ON c.`guid` = r.`guid` WHERE c.`guid` IS NULL");
        }
    };
}

void AddJournalTofuAccount()
{
    Journal::RegisterCommand("ACCT", HandleAccount, 2.0f);
    new JournalAccountRecordPlayer();
    new JournalAccountRecordWorld();
}
