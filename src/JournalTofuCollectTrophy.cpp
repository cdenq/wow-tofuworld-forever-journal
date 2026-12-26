/*
 * mod-forever-journal, Tofu Worldview fork: trophy slots (Collections silo, C8).
 *
 * Each toy and each tabard or shirt (JournalCollections.cpp, kinds T and A) has one slot per
 * account. Putting the item in the slot takes it out of the character, the way the core hands an
 * item to the mail: its item_instance row stays as it is (enchantments, charges, the creator) and
 * gets owner_guid 0, so deleting the character that put it in doesn't delete it. Any of the
 * account's characters can take it back out if the item's class, race and faction allow it, with
 * room in its bags. A toy, tabard or shirt is collected while it is in its slot.
 *
 * The item moves are shared with the Compendium's slots (JournalTofuSlots.h, JournalTofuCompendium.cpp), which have a table of their own.
 *
 * Not allowed: bots of any kind (random, addclass, altbots, self-bots), and taking an item out on a
 * character with an active challenge other than Progression (mod-challenge-modes); putting items in
 * is allowed for them. Items come from the bags, the bank, or worn slots; items in a trade window,
 * being looted, or that are bags with something in them are refused, and worn armor follows the
 * core's combat rule (CanUnequipItem). The guild bank is handled by the addon: it withdraws the
 * item into the bags with the stock guild bank call first.
 *
 * Messages (Tofu list answers, src/JournalTofu.h):
 *   TRPL                               -> TRPLR:<req>:<rows>:<challenge active 0/1>:<challenges>, TRPLD rows, TRPLE
 *       <item>,<depositor guid>,<depositor name>,<unix time put in>,<put in by this character 0/1>
 *       challenges: the active challenges' names, escaped, joined by ", " (empty when none)
 *   TRPD:<item>:<where>:<bag>:<slot>   -> TRPDR:<req>:0:<result>:<message>, TRPDE    put an item in
 *       where: P the backpack and bags (client bag 0 to 4), K the bank's own slots (client bag -1,
 *       sent as 0), N the bank bags (client bag 5 to 11), E worn (bag 0, slot the client's inventory
 *       slot 1 to 19); slot is the client's (1-based)
 *   TRPW:<item>                        -> TRPWR:<req>:0:<result>:<message>, TRPWE    take it out
 *       result: ok, or err with the message to show
 *
 * Table (characters): mod_forever_journal_tofu_collections_trophy, one row per account and item.
 * Read per account at its first request, kept in memory; rows whose item_instance is gone or owned
 * by a character again are dropped at startup.
 */

#include "Journal.h"
#include "JournalTofu.h"
#include "JournalTofuSlots.h"
#include "Bag.h"
#include "DatabaseEnv.h"
#include "Item.h"
#include "ItemTemplate.h"
#include "Log.h"
#include "ObjectMgr.h"
#include "Player.h"
#include "QueryResult.h"
#include "ScriptMgr.h"
#include "StringFormat.h"
#include "WorldSession.h"
#include <algorithm>
#include <ctime>
#include <map>
#include <mutex>
#include <string>
#include <unordered_map>
#include <vector>

#if __has_include("ChallengeModes.h")
#include "ChallengeModes.h"
#define TOFU_TROPHY_HAS_CHALLENGES 1
#endif

#if __has_include("PlayerbotMgr.h")
#include "PlayerbotMgr.h"
#define TOFU_TROPHY_HAS_PLAYERBOTS 1
#endif

namespace Journal::Collections
{
    bool TofuIsTrophyItem(uint32 item); // JournalCollections.cpp
}

namespace
{
    using namespace Journal;
    using namespace Journal::Slots;

    Store sTrophies{ "mod_forever_journal_tofu_collections_trophy", Collections::TofuIsTrophyItem, "trophy slot" };

    // The account's slots, read from the table the first time (under the store's lock).
    std::map<uint32, Kept>& AccountSlots(Store& store, uint32 account)
    {
        auto itr = store.accounts.find(account);
        if (itr != store.accounts.end())
            return itr->second;
        std::map<uint32, Kept>& list = store.accounts[account];
        if (QueryResult result = CharacterDatabase.Query("SELECT item, item_guid, depositor, depositor_name, deposited FROM {} WHERE account = {}", store.table, account))
            do
            {
                Field* f = result->Fetch();
                Kept k;
                k.itemGuid = f[1].Get<uint32>();
                k.depositor = f[2].Get<uint32>();
                k.name = f[3].Get<std::string>();
                k.at = f[4].Get<uint32>();
                list[f[0].Get<uint32>()] = std::move(k);
            } while (result->NextRow());
        return list;
    }

    bool IsBot(Player* player)
    {
#ifdef TOFU_TROPHY_HAS_PLAYERBOTS
        return PlayerbotsMgr::instance().GetPlayerbotAI(player) != nullptr;
#else
        (void)player;
        return false;
#endif
    }

    // Not in a trade window, being looted, or a bag with something in it.
    bool CanMove(Item* item)
    {
        return !item->IsInTrade() && !item->m_lootGenerated && !item->IsNotEmptyBag();
    }

    // Puts one of the item in its slot, under the store's lock, as part of the transaction; false when it can't be. The caller saves the inventory and commits.
    bool Keep(Player* player, Store& store, std::map<uint32, Kept>& list, Place const& place, CharacterDatabaseTransaction trans)
    {
        Item* item = place.item;
        uint32 const entry = item->GetEntry();
        uint32 const account = player->GetSession()->GetAccountId();
        Item* stored = nullptr;
        if (item->GetCount() > 1)
        {
            // One off a stack: a new item, and the stack goes down by one.
            stored = item->CloneItem(1, player);
            if (!stored)
                return false;
            stored->RemoveFromUpdateQueueOf(player); // it is saved here, never with the character
            uint32 one = 1;
            player->DestroyItemCount(item, one, true);
        }
        else
        {
            if (item->IsBOPTradable())
                item->ClearSoulboundTradeable(player);
            item->SetNotRefundable(player);
            player->MoveItemFromInventory(place.bag, place.slot, true);
            item->DeleteFromInventoryDB(trans);
            stored = item;
        }
        if (stored->GetState() == ITEM_UNCHANGED)
            stored->FSetState(ITEM_CHANGED);
        stored->SetOwnerGUID(ObjectGuid::Empty);
        stored->SaveToDB(trans); // not in an inventory, saved on its own (as the mail does)

        Kept k;
        k.itemGuid = stored->GetGUID().GetCounter();
        k.depositor = player->GetGUID().GetCounter();
        k.name = player->GetName();
        k.at = uint32(std::time(nullptr));
        trans->Append(Acore::StringFormat("INSERT INTO {} (account, item, item_guid, depositor, depositor_name, deposited) VALUES ({}, {}, {}, {}, '{}', {})",
            store.table, account, entry, k.itemGuid, k.depositor, k.name, k.at));
        delete stored;
        LOG_INFO("module", "mod-forever-journal: {} (account {}) put item {} (guid {}) in its {}", player->GetName(), account, entry, k.itemGuid, store.slotName);
        list[entry] = std::move(k);
        return true;
    }

    void HandleList(Player* player, std::string const& req)
    {
        uint32 const account = player->GetSession()->GetAccountId();
        uint32 const me = player->GetGUID().GetCounter();
        std::vector<std::string> rows;
        {
            std::lock_guard<std::mutex> guard(sTrophies.lock);
            for (auto const& [item, t] : AccountSlots(sTrophies, account))
                rows.push_back(Acore::StringFormat("{},{},{},{},{}", item, t.depositor, Escape(t.name, 24), t.at, t.depositor == me ? 1 : 0));
        }
        std::string const challenges = BlockingChallenges(player);
        Send(player, "TRPLR:" + req + ":" + std::to_string(rows.size()) + ":" + (challenges.empty() ? "0" : "1") + ":" + Escape(challenges, 120));
        if (!rows.empty())
            SendRows(player, "TRPLD:" + req, rows);
        Send(player, "TRPLE:" + req);
    }

    // The client's bag and slot as the core's: false when they name no place an item can be put in from.
    bool ServerPosition(char where, uint32 bag, uint32 slot, uint8& outBag, uint8& outSlot)
    {
        if (!slot)
            return false;
        switch (where)
        {
            case 'P': // backpack (0) and bags (1 to 4)
                if (bag == 0 && slot <= INVENTORY_SLOT_ITEM_END - INVENTORY_SLOT_ITEM_START)
                {
                    outBag = INVENTORY_SLOT_BAG_0;
                    outSlot = uint8(INVENTORY_SLOT_ITEM_START + slot - 1);
                    return true;
                }
                if (bag >= 1 && bag <= INVENTORY_SLOT_BAG_END - INVENTORY_SLOT_BAG_START && slot <= MAX_BAG_SIZE)
                {
                    outBag = uint8(INVENTORY_SLOT_BAG_START + bag - 1);
                    outSlot = uint8(slot - 1);
                    return true;
                }
                return false;
            case 'K': // the bank's own slots
                if (slot > BANK_SLOT_ITEM_END - BANK_SLOT_ITEM_START)
                    return false;
                outBag = INVENTORY_SLOT_BAG_0;
                outSlot = uint8(BANK_SLOT_ITEM_START + slot - 1);
                return true;
            case 'N': // bank bags (client 5 to 11)
                if (bag < 5 || bag > 4 + (BANK_SLOT_BAG_END - BANK_SLOT_BAG_START) || slot > MAX_BAG_SIZE)
                    return false;
                outBag = uint8(BANK_SLOT_BAG_START + bag - 5);
                outSlot = uint8(slot - 1);
                return true;
            case 'E': // worn (client inventory slot 1 to 19)
                if (slot > EQUIPMENT_SLOT_END)
                    return false;
                outBag = INVENTORY_SLOT_BAG_0;
                outSlot = uint8(slot - 1);
                return true;
            default:
                return false;
        }
    }

    void HandleDeposit(Player* player, std::string_view command, std::string const& req, std::vector<std::string_view> const& args)
    {
        uint32 entry = 0, bag = 0, slot = 0;
        if (args.size() < 6 || !ParseUInt(args[2], entry) || args[3].size() != 1 || !ParseUInt(args[4], bag) || !ParseUInt(args[5], slot))
        {
            SendError(player, req, "bad");
            return;
        }
        if (IsBot(player))
        {
            Reply(player, command, req, false, "Bots can't use trophy slots.");
            return;
        }
        if (!Collections::TofuIsTrophyItem(entry))
        {
            Reply(player, command, req, false, "That item has no trophy slot.");
            return;
        }
        uint8 b = 0, s = 0;
        Item* item = ServerPosition(args[3][0], bag, slot, b, s) ? player->GetItemByPos(b, s) : nullptr;
        if (!item || item->GetEntry() != entry)
        {
            Reply(player, command, req, false, "That item isn't where it was picked up from. Try again.");
            return;
        }
        if (!CanMove(item))
        {
            Reply(player, command, req, false, "That item can't be put in right now.");
            return;
        }
        uint16 const pos = uint16(b) << 8 | s;
        if (Player::IsEquipmentPos(b, s))
        {
            InventoryResult msg = player->CanUnequipItem(pos, false);
            if (msg != EQUIP_ERR_OK)
            {
                player->SendEquipError(msg, item);
                Reply(player, command, req, false, "You can't take that off right now.");
                return;
            }
        }

        std::lock_guard<std::mutex> guard(sTrophies.lock);
        std::map<uint32, Kept>& list = AccountSlots(sTrophies, player->GetSession()->GetAccountId());
        if (list.count(entry))
        {
            Reply(player, command, req, false, "Its slot already holds one.");
            return;
        }
        CharacterDatabaseTransaction trans = CharacterDatabase.BeginTransaction();
        if (!Keep(player, sTrophies, list, { b, s, item }, trans))
        {
            Reply(player, command, req, false, "That item can't be put in right now.");
            return;
        }
        player->SaveInventoryAndGoldToDB(trans);
        CharacterDatabase.CommitTransaction(trans);
        Reply(player, command, req, true, "");
    }

    void HandleWithdraw(Player* player, std::string_view command, std::string const& req, std::vector<std::string_view> const& args)
    {
        uint32 entry = 0;
        if (args.size() < 3 || !ParseUInt(args[2], entry))
            SendError(player, req, "bad");
        else
            TakeOut(player, sTrophies, command, req, entry);
    }

    void HandleTrophy(Player* player, std::string_view command, std::string const& req, std::vector<std::string_view> const& args)
    {
        if (command == "TRPL")
            HandleList(player, req);
        else if (command == "TRPD")
            HandleDeposit(player, command, req, args);
        else if (command == "TRPW")
            HandleWithdraw(player, command, req, args);
        else
            SendError(player, req, "unknown");
    }

    class JournalTofuCollectTrophyWorld : public WorldScript
    {
    public:
        JournalTofuCollectTrophyWorld() : WorldScript("JournalTofuCollectTrophyWorld", { WORLDHOOK_ON_STARTUP }) { }

        // Slots whose item is gone or owned by a character again are dropped.
        void OnStartup() override
        {
            LOG_INFO("server.loading", ">> mod-forever-journal: {} items in trophy slots", Purge(sTrophies));
        }
    };
}

namespace Journal::Slots
{
    // The challenges that stop this character taking items out: every active one but Progression.
    std::string BlockingChallenges(Player* player)
    {
        std::string names;
#ifdef TOFU_TROPHY_HAS_CHALLENGES
        for (uint8 i = 0; i < CHALLENGE_MODE_COUNT; ++i)
        {
            ChallengeModeSettings const setting = ChallengeModeSettings(i);
            if (setting == HARDCORE_DEAD || setting == SETTING_PROGRESSION)
                continue;
            if (!sChallengeModes->challengeEnabledForPlayer(setting, player))
                continue;
            if (!names.empty())
                names += ", ";
            names += sChallengeModes->getDisplayName(setting);
        }
#else
        (void)player;
#endif
        return names;
    }

    void Reply(Player* player, std::string_view command, std::string const& req, bool ok, std::string const& message)
    {
        std::string const cmd(command);
        Send(player, cmd + "R:" + req + ":0:" + (ok ? "ok" : "err") + ":" + Escape(message, 160));
        Send(player, cmd + "E:" + req);
    }

    std::map<uint32, Kept> Filled(Store& store, uint32 account)
    {
        std::lock_guard<std::mutex> guard(store.lock);
        return AccountSlots(store, account);
    }

    std::map<uint32, Place> Missing(Player* player, Store& store)
    {
        std::map<uint32, Kept> const filled = Filled(store, player->GetSession()->GetAccountId());
        std::map<uint32, Place> out;
        std::map<uint32, uint32> size;      // the stack picked so far
        auto look = [&](uint8 bag, uint8 slot)
        {
            Item* item = player->GetItemByPos(bag, slot);
            if (!item || !store.accepts(item->GetEntry()) || filled.count(item->GetEntry()) || !CanMove(item))
                return;
            auto const [itr, added] = size.try_emplace(item->GetEntry(), item->GetCount());
            if (!added && item->GetCount() >= itr->second)
                return;
            itr->second = item->GetCount();
            out[item->GetEntry()] = { bag, slot, item };
        };
        auto lookIn = [&](uint8 from, uint8 to, uint8 bagFrom, uint8 bagTo)
        {
            std::map<uint32, Place> const before = out;
            for (uint8 slot = from; slot < to; ++slot)
                look(INVENTORY_SLOT_BAG_0, slot);
            for (uint8 bag = bagFrom; bag < bagTo; ++bag)
                if (Bag* container = player->GetBagByPos(bag))
                    for (uint32 slot = 0; slot < container->GetBagSize(); ++slot)
                        look(bag, uint8(slot));
            for (auto const& [entry, place] : before)   // what the bags have stays theirs
                out[entry] = place;
        };
        lookIn(INVENTORY_SLOT_ITEM_START, INVENTORY_SLOT_ITEM_END, INVENTORY_SLOT_BAG_START, INVENTORY_SLOT_BAG_END);
        lookIn(BANK_SLOT_ITEM_START, BANK_SLOT_ITEM_END, BANK_SLOT_BAG_START, BANK_SLOT_BAG_END);
        return out;
    }

    std::vector<uint32> PutIn(Player* player, Store& store, std::vector<uint32> const& items)
    {
        std::vector<uint32> done;
        if (IsBot(player))
            return done;
        std::map<uint32, Place> const places = Missing(player, store);
        std::lock_guard<std::mutex> guard(store.lock);
        std::map<uint32, Kept>& list = AccountSlots(store, player->GetSession()->GetAccountId());
        CharacterDatabaseTransaction trans = CharacterDatabase.BeginTransaction();
        for (uint32 entry : items)
            if (auto const itr = places.find(entry); itr != places.end() && !list.count(entry) && Keep(player, store, list, itr->second, trans))
                done.push_back(entry);
        if (done.empty())
            return done;
        player->SaveInventoryAndGoldToDB(trans);
        CharacterDatabase.CommitTransaction(trans);
        return done;
    }

    void TakeOut(Player* player, Store& store, std::string_view command, std::string const& req, uint32 entry)
    {
        if (IsBot(player))
        {
            Reply(player, command, req, false, "Bots can't use these slots.");
            return;
        }
        std::string const challenges = BlockingChallenges(player);
        if (!challenges.empty())
        {
            Reply(player, command, req, false, "You're on a challenge (" + challenges + "): you can take items out once you finish it.");
            return;
        }
        ItemTemplate const* proto = sObjectMgr->GetItemTemplate(entry);
        if (!proto)
        {
            Reply(player, command, req, false, "That item no longer exists.");
            return;
        }
        if ((proto->AllowableClass & player->getClassMask()) == 0)
        {
            Reply(player, command, req, false, "Your class can't take this one out.");
            return;
        }
        if ((proto->AllowableRace & player->getRaceMask()) == 0
            || (proto->HasFlag2(ITEM_FLAG2_FACTION_HORDE) && player->GetTeamId() != TEAM_HORDE)
            || (proto->HasFlag2(ITEM_FLAG2_FACTION_ALLIANCE) && player->GetTeamId() != TEAM_ALLIANCE))
        {
            Reply(player, command, req, false, "Your race or faction can't take this one out.");
            return;
        }

        uint32 const account = player->GetSession()->GetAccountId();
        std::lock_guard<std::mutex> guard(store.lock);
        std::map<uint32, Kept>& list = AccountSlots(store, account);
        auto itr = list.find(entry);
        if (itr == list.end())
        {
            Reply(player, command, req, false, "Its slot is empty.");
            return;
        }
        Kept const t = itr->second;

        QueryResult result = CharacterDatabase.Query("SELECT creatorGuid, giftCreatorGuid, count, duration, charges, flags, enchantments, "
            "randomPropertyId, durability, playedTime, text, owner_guid FROM item_instance WHERE guid = {}", t.itemGuid);
        if (!result || result->Fetch()[11].Get<uint32>() != 0)
        {
            // Gone, or a character's again: the slot was stale.
            CharacterDatabase.Execute("DELETE FROM {} WHERE account = {} AND item = {}", store.table, account, entry);
            list.erase(itr);
            LOG_ERROR("module", "mod-forever-journal: {} of item {} on account {} pointed at item guid {}, which is missing or owned; slot cleared", store.slotName, entry, account, t.itemGuid);
            Reply(player, command, req, false, "That item is missing. Its slot was cleared.");
            return;
        }
        Item* item = NewItemOrBag(proto);
        if (!item->LoadFromDB(t.itemGuid, player->GetGUID(), result->Fetch(), entry))
        {
            delete item;
            Reply(player, command, req, false, "That item couldn't be loaded.");
            return;
        }
        ItemPosCountVec dest;
        InventoryResult msg = player->CanStoreItem(NULL_BAG, NULL_SLOT, dest, item, false);
        if (msg != EQUIP_ERR_OK)
        {
            player->SendEquipError(msg, item);
            delete item;
            Reply(player, command, req, false, msg == EQUIP_ERR_INVENTORY_FULL ? "Your bags are full." : "You can't carry that right now.");
            return;
        }

        CharacterDatabaseTransaction trans = CharacterDatabase.BeginTransaction();
        item->SetState(ITEM_UNCHANGED);
        player->MoveItemToInventory(dest, item, true);
        trans->Append(Acore::StringFormat("DELETE FROM {} WHERE account = {} AND item = {}", store.table, account, entry));
        player->SaveInventoryAndGoldToDB(trans);
        CharacterDatabase.CommitTransaction(trans);
        list.erase(itr);
        LOG_INFO("module", "mod-forever-journal: {} (account {}) took item {} (guid {}) out of its {}", player->GetName(), account, entry, t.itemGuid, store.slotName);
        Reply(player, command, req, true, "");
    }

    uint64 Purge(Store const& store)
    {
        CharacterDatabase.DirectExecute("DELETE t FROM {} t LEFT JOIN item_instance ii ON ii.guid = t.item_guid WHERE ii.guid IS NULL OR ii.owner_guid <> 0", store.table);
        QueryResult result = CharacterDatabase.Query("SELECT COUNT(*) FROM {}", store.table);
        return result ? result->Fetch()[0].Get<uint64>() : 0;
    }
}

void AddJournalTofuCollectTrophy()
{
    Journal::RegisterCommand("TRP", HandleTrophy, 2.0f);
    new JournalTofuCollectTrophyWorld();
}
