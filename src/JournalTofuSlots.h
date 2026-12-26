/*
 * mod-forever-journal, Tofu Worldview fork: slots that hold a real item for a whole account, one per item, shared by the trophy slots (Collections) and the Compendium (Professions). Code: JournalTofuCollectTrophy.cpp, whose header says how an item goes in and comes out.
 *
 * Each kind of slot is a Store: its own table and its own list of items it takes. Every function runs on the world thread (command handlers).
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_SLOTS_H
#define MOD_JOURNAL_TOFU_SLOTS_H

#include "Define.h"
#include <map>
#include <mutex>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

class Item;
class Player;

namespace Journal::Slots
{
    // An item in its slot.
    struct Kept
    {
        uint32 itemGuid = 0;    // item_instance.guid
        uint32 depositor = 0;   // the character that put it in
        std::string name;       // its name then
        uint32 at = 0;          // unix time
    };

    struct Store
    {
        char const* table;              // characters table: account, item, item_guid, depositor, depositor_name, deposited
        bool (*accepts)(uint32 item);   // whether the item has a slot here
        char const* slotName;           // for the log: "trophy slot"
        std::mutex lock = {};
        std::unordered_map<uint32, std::map<uint32, Kept>> accounts = {};    // account -> item -> kept, read at the account's first request
    };

    // Where an item is in a character's bags or bank, in the core's numbering.
    struct Place { uint8 bag = 0; uint8 slot = 0; Item* item = nullptr; };

    // The account's filled slots, by item.
    std::map<uint32, Kept> Filled(Store& store, uint32 account);

    // The active challenges that stop this character taking items out (every one but Progression), joined by ", "; empty for none.
    std::string BlockingChallenges(Player* player);

    // Every item of the store that the character carries or has in its bank and whose slot is empty, with one place each: the smallest stack, the bags before the bank. In a trade, being looted, or a bag with something in it does not count.
    std::map<uint32, Place> Missing(Player* player, Store& store);

    // Puts one of each item in its slot, from the places Missing finds, in one transaction. Returns the items that went in; none for a bot.
    std::vector<uint32> PutIn(Player* player, Store& store, std::vector<uint32> const& items);

    // Answers a command with "<CMD>R:<req>:0:<ok|err>:<message>" and "<CMD>E:<req>".
    void Reply(Player* player, std::string_view command, std::string const& req, bool ok, std::string const& message);

    // Takes an item out of its slot into the bags, and answers the command.
    void TakeOut(Player* player, Store& store, std::string_view command, std::string const& req, uint32 entry);

    // Drops the slots whose item is gone or owned by a character again, and returns how many are left. At startup.
    uint64 Purge(Store const& store);
}

#endif
