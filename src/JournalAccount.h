/*
 * mod-forever-journal, Tofu Worldview fork: account-wide progress (Journal silo Account, item X1).
 *
 * What every non-deleted character of the viewer's account has done, shelved characters
 * included: achievements, rewarded quests, titles, learned spells (mounts, pets, anything else),
 * Bounty kills and loves, Gear items seen, toys and consumables used, and items held. A tab asks
 * for the kinds and entries it shows and gets one Snapshot back; it decides on its own how to
 * draw it (claude/todo/journal/index.md, Rules, Account-wide display). Nothing here locks
 * anything: progression locks stay per character (Journal::Era, the viewer's own stage).
 *
 * Data: every character's rows come from the characters database in one async query; a
 * character of the account that is online (the viewer, or an altbot) has its achievements,
 * quests, titles, spells, and held items taken from memory instead, because the database lags
 * until its next save. The Journal's own tables (Bounty, Gear, used) are written as things
 * happen, so they are read from the database for everyone. Nothing is cached: each Load is one
 * roster query and one progress query.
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
        KIND_COUNT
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

    // One character that has an entry; date is unix time, 0 when the data keeps none.
    struct Done
    {
        uint32 guid = 0;
        uint32 date = 0;
    };

    struct Snapshot
    {
        uint32 account = 0;
        uint32 viewer = 0;                   // the viewer's guid
        std::vector<Character> characters;   // the viewer first, then by character order
        std::array<std::unordered_map<uint32, std::vector<Done>>, KIND_COUNT> done;

        // Any character of the account has it.
        bool Has(Kind kind, uint32 id) const;
        // The viewer has it.
        bool ViewerHas(Kind kind, uint32 id) const;
        // Every character that has it, earliest date first (dates of 0 last), or nullptr.
        std::vector<Done> const* Who(Kind kind, uint32 id) const;
        // The first of Who, or nullptr.
        Done const* First(Kind kind, uint32 id) const;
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

    // The wire letter of a kind (A Q T S K L G U H), and back; KIND_COUNT for an unknown letter.
    char KindLetter(Kind kind);
    Kind KindFromLetter(char letter);
}

// Registers ACCT; the loader calls it (Shell item S8).
void AddJournalTofuAccount();

#endif
