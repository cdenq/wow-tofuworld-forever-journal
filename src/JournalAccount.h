/*
 * mod-forever-journal, Tofu Worldview fork: account-wide progress and completion scopes (claude/cj/core.md, Account data, and Completion scopes and storage).
 *
 * Reading: Load answers with a Snapshot of what every non-deleted character of the viewer's account has done, shelved characters included. A tab asks for the kinds and entries it shows and decides on its own how to draw them. Nothing here locks anything: progression locks stay per character (Journal::Era, the viewer's own stage).
 *
 * Counting: every record belongs to one character. A View picks whose records count, and an Entry's Scope says how often the entry counts:
 *
 *   scope      View::CHARACTER     View::ACCOUNT              View::ALLIANCE, View::HORDE
 *   ACCOUNT    1, the viewer       1, any character           1, any character of that faction
 *   FACTION    1, the viewer       2, one per faction         1, any character of that faction
 *   CHARACTER  1, the viewer       1, the viewer              1, the viewer, on its own faction only
 *
 * An entry only one faction can do has that team: it counts once and is not in the other faction's view. View::CHARACTER leaves out what the viewer's faction or class cannot do. The scope belongs to the tab's list, not to the id: the same achievement is FACTION in the PvP tab and ACCOUNT in the Achievements tab.
 *
 * Data: one async query for the roster and one for the progress, no cache. The viewer's achievements, quests, titles, spells, and held items come from memory; every other character's come from the database, so an online altbot lags until its next save. The Journal's own tables are written as things happen, so they are read from the database for everyone.
 *
 * Recording: Record (a count) and RecordBest (the lowest or highest value) write the shared table mod_forever_journal_tofu_account_record, one row per character, kind, and id. A new tracker adds its kind at the end of Kind and calls one of them; reading, character deletion, and orphan rows are handled here.
 *
 * Addon: ACCT answers the roster, ACCTW one entry's characters (wire in JournalAccount.cpp).
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_ACCOUNT_H
#define MOD_JOURNAL_ACCOUNT_H

#include "Define.h"
#include <array>
#include <functional>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

class Player;

namespace Journal::Account
{
    enum Kind : uint8
    {
        KIND_ACHIEVEMENT = 0, // achievement id; date: completion
        KIND_QUEST       = 1, // quest id (rewarded, active rows only); no date
        KIND_TITLE       = 2, // CharTitles.dbc id; no date
        KIND_SPELL       = 3, // spell id the character knows (mounts, companions, recipes); no date; ids required
        KIND_KILL        = 4, // creature entry killed (Bounty table); date: first kill
        KIND_LOVE        = 5, // creature entry /loved (Bounty table); date: first love
        KIND_GEAR        = 6, // item entry had (Gear table); date: first seen
        KIND_USED        = 7, // item entry used (Toys and Consumables table); date: first use
        KIND_HELD        = 8, // item entry in bags, bank, or worn; no date; ids required
        KIND_LORE        = 9, // lore entry found (Lore table); date: found, 0 when credited at login
        KIND_BOOK        = 10, // book read, by its first page_text id (Library table); date: read
        KIND_GANKER      = 11, // ganker character killed (PvP table); date: first kill
        KIND_OBJECTIVE   = 12, // world PvP objective (PvP table); date: first capture or turn-in
        // Kinds from here on live in the shared record table, which stores these numbers: add at the end, never renumber or reuse one.
        KIND_RECORD_FIRST = 13,
        KIND_ARENA_GAMES  = 13, // rated arena games, by arena map * 10 + team size; date: first game
        KIND_ARENA_WINS   = 14, // rated arena wins, same ids; date: first win
        KIND_ARENA_RANK   = 15, // best (lowest) arena team rank, by team size; date: first ranked game
        KIND_DUEL_HONOR   = 16, // honor gained from duels won, id 0; date: first such duel
        KIND_PVP_FIGURE   = 17, // a PvP count the game keeps no statistic of, by Journal::PvpFigures::Figure (JournalTofuPvpFigures.h); date: first
        KIND_SYNCED_ACHIEVEMENT = 18, // achievement id Sync copied to the character (Journal::Sync, JournalTofuSync.h); date: the copy
        KIND_BOUNTY_TARGET = 19, // bounty target killed, by its character * 4 + Journal::Goals::Bounty, the kind it was when killed (JournalTofuGoals.cpp); date: the first such kill
        KIND_TWINK_USED = 20,    // twink consumable used at level 19 or lower, by item (JournalTofuGoals.cpp); date: the first use
        KIND_BIGGER_VICTIM = 21, // player at least 10 levels above, killed at level 19 or lower, by its character (JournalTofuGoals.cpp); date: the kill
        KIND_TWINK_BOUGHT = 22,  // Rage Potion or Thistle Tea bought at level 19 or lower, by item (JournalTofuGoals.cpp); date: the first purchase
        KIND_GOLD_LOST = 23,     // gold lost to Asmongold, id 0, count in silver (JournalTofuIsland.cpp); date: the first loss
        KIND_LOAN_REPAID = 24,   // gold paid back to Blackwater Lending, the fee included, id 0, count in copper (JournalTofuIsland.cpp); date: the first payment
        KIND_COUNT
    };

    // Whose records count.
    enum class View : uint8
    {
        CHARACTER, // wire letter C: the viewer
        ACCOUNT,   // E: every character
        ALLIANCE,  // A: the account's Alliance characters
        HORDE      // H: the account's Horde characters
    };

    // How often an entry counts (the table above).
    enum class Scope : uint8
    {
        ACCOUNT,
        FACTION,
        CHARACTER
    };

    constexpr int8 TEAM_BOTH = -1;

    // One countable entry of a tab.
    struct Entry
    {
        Kind kind = KIND_COUNT;
        uint32 id = 0;
        Scope scope = Scope::ACCOUNT;
        int8 team = TEAM_BOTH;  // TeamId when only that faction can do it
        uint32 classMask = 0;   // bit 1 << (class - 1); 0 for every class
    };

    struct Count
    {
        uint32 done = 0;
        uint32 total = 0;
    };

    struct Character
    {
        uint32 guid = 0;
        std::string name;
        uint8 race = 0;
        uint8 cls = 0;
        uint8 gender = 0;
        uint8 level = 0;
        uint8 team = 0;   // TeamId: 0 Alliance, 1 Horde
        uint8 stage = 0;  // mod-individual-progression state 0 to 18 (Journal::ProgressionState rules)
        bool online = false;
    };

    // One character that has an entry; date is unix time, 0 when the data keeps none; copied: Sync gave it the achievement, it did not earn it (KIND_ACHIEVEMENT only).
    struct Done
    {
        uint32 guid = 0;
        uint32 date = 0;
        bool copied = false;
    };

    struct Snapshot
    {
        uint32 account = 0;
        uint32 viewer = 0;                   // the viewer's guid
        std::vector<Character> characters;   // the viewer first, then by character order
        std::array<std::unordered_map<uint32, std::vector<Done>>, KIND_COUNT> done;

        // Any character of the view has it.
        bool Has(Kind kind, uint32 id, View view = View::ACCOUNT) const;
        // The viewer has it.
        bool ViewerHas(Kind kind, uint32 id) const;
        // Every character that has it, earliest date first (dates of 0 last, then Sync's copies), or nullptr.
        std::vector<Done> const* Who(Kind kind, uint32 id) const;
        // The same for one view; empty when nobody has it.
        std::vector<Done> Who(Kind kind, uint32 id, View view) const;
        // The first of the view to do it, or nullptr when nobody did or when a date is missing (then nobody can be called first; use Who).
        Done const* First(Kind kind, uint32 id, View view = View::ACCOUNT) const;
        // How often an entry counts in a view (0: not in it), and how many of those are done.
        Count CountOf(Entry const& entry, View view) const;
        Count CountOf(std::vector<Entry> const& entries, View view) const;
        // Whether a character's records count in a view.
        bool InView(uint32 guid, View view) const;
        Character const* Find(uint32 guid) const;
    };

    // One kind and its entries; empty ids means every entry of that kind (refused, and left
    // out, for KIND_SPELL and KIND_HELD, which need ids).
    using Request = std::vector<std::pair<Kind, std::vector<uint32>>>;

    // Called on the viewer's session (map thread while in world, as every session query
    // callback). The viewer is null when it logged out or changed character before the answer;
    // then nothing should be sent.
    using Callback = std::function<void(Player* viewer, Snapshot const& snapshot)>;

    // Starts the two queries and calls back once with the result. Bots and a viewer without a
    // session get no callback.
    void Load(Player* viewer, Request request, Callback callback);

    // Whether a character's progress is recorded: everyone but random and addclass bots.
    bool Tracked(Player* player);

    // Adds to a character's row of a record kind (KIND_RECORD_FIRST on): its count, and the times of the first and last. Safe from map threads. False for an untracked character or another kind.
    bool Record(Player* player, Kind kind, uint32 id, uint32 amount = 1);

    enum class Best : uint8
    {
        LOWEST,
        HIGHEST
    };

    // Keeps the best value a character reached in its row of a record kind: count holds the value, last when it was reached, first when any value was first recorded. An equal or worse value changes nothing. Safe from map threads. False as Record. A kind uses Record or RecordBest, never both.
    bool RecordBest(Player* player, Kind kind, uint32 id, uint32 value, Best best);

    // The wire letter of a view (C E A H), and back; fallback for an unknown letter.
    char ViewLetter(View view);
    View ViewFromLetter(char letter, View fallback);

    // The wire letter of a kind (A Q T S K L G U H N B P O M W R D V Y I X Z J F C), and back; KIND_COUNT for an unknown letter.
    char KindLetter(Kind kind);
    Kind KindFromLetter(char letter);
}

// Registers ACCT and the record table's cleanup; the loader calls it.
void AddJournalTofuAccount();

#endif
