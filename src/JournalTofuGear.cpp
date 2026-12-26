/*
 * mod-forever-journal, Tofu Worldview fork: the Gear tab, server side (batch dec18-journal, T4). Addon side: addon/Journal/TofuGear.lua.
 *
 * Six groups of cards, each card a set (or a legendary, a showpiece weapon, or an heirloom) with its pieces, where each piece comes from, and which ones the character has collected:
 *
 *   D  Dungeon sets 1 and 2                    from mod_forever_journal_tofu_gear_set (world database; tools/build_gear_sets.py)
 *   R  Raid tiers 1 to 10 (and 2.5)            the same table; a set with split = 1 has one variant per item level (10 player, 25 player, heroic)
 *   P  PvP: vanilla ranks, Burning Crusade honor, arena seasons 1 to 8 and their honor sets; one card per set and season, the season read from each piece's name (SEASONS below)
 *   L  Legendaries: every quality 5 item with a source on this realm, one card per name (Atiesh's class versions are one card), with the quest chain that rewards it
 *
 * Pieces are every item_template row whose itemset is a listed set, read at startup. Within a variant, pieces are grouped by equipment slot; a slot counts as collected when any of its items is. A variant with no piece that has a source on this realm is left out (stock test copies), and so is a card left with no variant.
 *
 * Sources come from the shared lookup (JournalSources.h): the provider adds every piece, every legendary candidate, the tokens a piece is bought or turned in with (vendor extended costs and quest required items; currencies left out), and the items the legendary quest chains ask for. The addon asks for an item's sources with the upstream W command (kind I) and flags one on the map with M.
 *
 * Collected: the character has the item now (equipped, bags, bank, bank bags; not the guild bank), or has had it since install. "Has had" is mod_forever_journal_tofu_gear_seen (characters database), written when a listed item is stored, bought, equipped, or taken from the mail, and by a scan of the character's items at login, at logout, and at every GEAR request. Random and addclass bots are never recorded.
 *
 *   GEAR:<req>              -> GEARR:<req>:<cards>:<complete>, GEARD rows, GEARE
 *       row  C,<card>,<group>,<sort>,<faction>,<class mask>,<era>,<slots>,<have>,<variants>,<tier>,<name>
 *            group D, R, P, L, W, H (mod_forever_journal_tofu_gear_item lists W); sort orders tiers (and seasons) within the group; faction 0 both, 1 Alliance, 2 Horde; class mask 0 all classes;
 *            era the most open era of its pieces with a source; slots and have: the variant with the most collected slots
 *   GEARC:<req>:<card>      -> GEARCR:<req>:<card>:<rows>, GEARCD rows, GEARCE
 *       row  V,<variant>,<item level>,<quality>,<label>
 *       row  P,<variant>,<slot>,<item>,<have>,<era>,<source bits>,<class mask>,<tokens>       tokens: "id/id" or "-"
 *       row  Q,<step>,<quest>,<level>,<items>,<title>                                         legendaries: the chain, first step first; items: "id*count/id*count" or "-"
 *
 * Released under the MIT License.
 */

#include "Journal.h"
#include "JournalSources.h"
#include "JournalTofu.h"
#include "Bag.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "GameTime.h"
#include "Item.h"
#include "Log.h"
#include "ObjectMgr.h"
#include "Player.h"
#include "QuestDef.h"
#include "ScriptMgr.h"
#include "StringFormat.h"
#include <algorithm>
#include <map>
#include <mutex>
#include <set>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#if __has_include("RandomPlayerbotMgr.h")
#include "RandomPlayerbotMgr.h"
#define TOFU_GEAR_HAS_PLAYERBOTS 1
#endif

namespace
{
    using namespace Journal;

    constexpr char GROUP_DUNGEON = 'D';
    constexpr char GROUP_RAID = 'R';
    constexpr char GROUP_PVP = 'P';
    constexpr char GROUP_LEGENDARY = 'L';
    constexpr char GROUP_SHOWPIECE = 'W';
    constexpr char GROUP_HEIRLOOM = 'H';

    constexpr uint32 CLASSMASK_ALL = 0x5FF;
    constexpr uint32 ITEM_QUALITY_LEGEND = 5;
    constexpr uint32 ITEM_CLASS_CURRENCY = 10;
    constexpr std::size_t MAX_TOKENS = 4;
    constexpr std::size_t MAX_CHAIN = 25;

    // PvP seasons by the start of a piece's name, longest first where one name starts another.
    struct Season
    {
        char const* prefix;
        char const* label;
        uint16 sort;
    };

    constexpr Season SEASONS[] = {
        { "Knight-Lieutenant's", "Vanilla rare (rank 7 to 10)", 50 },
        { "Blood Guard's", "Vanilla rare (rank 7 to 10)", 50 },
        { "Knight-Captain's", "Vanilla rare (rank 7 to 10)", 50 },
        { "Legionnaire's", "Vanilla rare (rank 7 to 10)", 50 },
        { "Lieutenant Commander's", "Vanilla rare (rank 7 to 10)", 50 },
        { "Champion's", "Vanilla rare (rank 7 to 10)", 50 },
        { "Grand Marshal's", "Burning Crusade honor", 52 },
        { "High Warlord's", "Burning Crusade honor", 52 },
        { "Field Marshal's", "Vanilla epic (rank 12 and 13)", 51 },
        { "Warlord's", "Vanilla epic (rank 12 and 13)", 51 },
        { "Marshal's", "Vanilla epic (rank 12 and 13)", 51 },
        { "General's", "Vanilla epic (rank 12 and 13)", 51 },
        { "Merciless Gladiator's", "Arena Season 2 (Merciless)", 54 },
        { "Vengeful Gladiator's", "Arena Season 3 (Vengeful)", 55 },
        { "Brutal Gladiator's", "Arena Season 4 (Brutal)", 56 },
        { "Savage Gladiator's", "Wrath honor, rare (Savage)", 57 },
        { "Hateful Gladiator's", "Arena Season 5 honor (Hateful)", 58 },
        { "Deadly Gladiator's", "Arena Season 5 (Deadly)", 59 },
        { "Furious Gladiator's", "Arena Season 6 (Furious)", 60 },
        { "Relentless Gladiator's", "Arena Season 7 (Relentless)", 61 },
        { "Wrathful Gladiator's", "Arena Season 8 (Wrathful)", 62 },
        { "Gladiator's", "Arena Season 1 (Gladiator)", 53 },
    };
    // Burning Crusade's level 70 rare PvP sets (Dreadweave, Satin, ...) carry no rank in their names.
    constexpr uint32 TBC_HONOR_ITEM_LEVEL = 115;
    constexpr char const* TBC_HONOR_LABEL = "Burning Crusade honor";
    constexpr uint16 TBC_HONOR_SORT = 52;

    // Variant labels of the tiers that come in several item levels (split = 1).
    char const* VariantLabel(uint32 itemLevel)
    {
        switch (itemLevel)
        {
            case 200: case 219: case 232: case 251: return "10 player";
            case 213: case 226: return "25 player";
            case 245: case 264: return "25 player or 10 heroic";
            case 258: case 277: return "25 heroic";
            default: return nullptr;
        }
    }

    uint8 SlotOf(uint32 inventoryType)
    {
        return inventoryType == INVTYPE_ROBE ? uint8(INVTYPE_CHEST) : uint8(inventoryType);
    }

    uint32 ClassesOf(ItemTemplate const* proto)
    {
        uint32 mask = proto->AllowableClass & CLASSMASK_ALL;
        return mask == CLASSMASK_ALL ? 0 : mask;
    }

    bool Unlisted(std::string const& name)
    {
        std::string lower = Lower(name);
        for (char const* mark : { "unused", "[ph]", "(ph)", "zzold", "(dnd)", "[dnd]", "test", "deprecated", "monster -", "qa " })
            if (lower.find(mark) != std::string::npos)
                return true;
        for (char const* start : { "zz", "old " })
            if (lower.rfind(start, 0) == 0)
                return true;
        return name.empty() || name[0] == '[';
    }

    // ---- filled at startup by the provider (never changed after, so map threads may read them) ------

    struct SetRow
    {
        char group = GROUP_RAID;
        std::string tier;
        uint16 sort = 0;
        bool split = false;
        uint8 faction = 0;
        uint32 classMask = 0;
    };

    struct ChainStep
    {
        uint32 quest = 0;
        std::vector<std::pair<uint32, uint32>> items; // required item, count
    };

    struct Candidate // one card before the sources are known
    {
        char group = GROUP_RAID;
        std::string tier;
        uint16 sort = 0;
        uint32 set = 0;
        uint8 faction = 0;
        uint32 classMask = 0;          // the seed's override, 0: from the pieces
        std::string name;
        std::map<uint32, std::vector<uint32>> variants; // variant key -> items
        std::map<uint32, std::string> labels;           // variant key -> label
        std::vector<ChainStep> chain;  // legendaries
    };

    std::vector<Candidate> sCandidates;
    std::unordered_set<uint32> sTracked;                          // items a character's "seen" record keeps
    std::unordered_map<uint32, std::vector<uint32>> sTokens;      // piece -> tokens it is bought or turned in with

    // ---- built on the first request (the source lookup is ready then) -------------------------------

    struct Piece
    {
        uint32 item = 0;
        uint8 slot = 0;
        uint8 era = 0;
        uint32 bits = 0;
        uint32 classMask = 0;
    };

    struct Variant
    {
        uint32 key = 0;
        uint32 itemLevel = 0;
        uint32 quality = 0;
        std::string label;
        std::vector<Piece> pieces;
        std::vector<uint8> slots;  // distinct slots, in piece order
    };

    struct Card
    {
        uint32 id = 0;
        char group = GROUP_RAID;
        std::string tier;
        uint16 sort = 0;
        uint8 faction = 0;
        uint32 classMask = 0;
        uint8 era = 0;
        std::string name;
        std::vector<Variant> variants;
        std::vector<ChainStep> chain;
    };

    std::vector<Card> sCards;
    bool sBuilt = false;

    // ---- per character: items seen since install -----------------------------------------------------

    std::mutex sSeenLock;
    std::unordered_map<uint32, std::unordered_set<uint32>> sSeen; // character guid -> items

    bool Tracked(Player* player)
    {
        if (!player)
            return false;
#ifdef TOFU_GEAR_HAS_PLAYERBOTS
        if (sRandomPlayerbotMgr.IsRandomBot(player) || sRandomPlayerbotMgr.IsAddclassBot(player))
            return false;
#endif
        return true;
    }

    // ---- startup ------------------------------------------------------------------------------------

    std::map<uint32, SetRow> LoadSetRows()
    {
        std::map<uint32, SetRow> rows;
        QueryResult result = WorldDatabase.Query("SELECT `set_id`, `group`, `tier`, `sort`, `split`, `faction`, `class_mask` FROM `mod_forever_journal_tofu_gear_set`");
        if (!result)
        {
            LOG_ERROR("module", "mod-forever-journal: Gear tab: mod_forever_journal_tofu_gear_set is empty or missing; only legendaries are listed");
            return rows;
        }
        do
        {
            Field* f = result->Fetch();
            SetRow& r = rows[f[0].Get<uint32>()];
            std::string group = f[1].Get<std::string>();
            r.group = group.empty() ? GROUP_RAID : group[0];
            r.tier = f[2].Get<std::string>();
            r.sort = f[3].Get<uint16>();
            r.split = f[4].Get<uint8>() != 0;
            r.faction = f[5].Get<uint8>();
            r.classMask = f[6].Get<uint32>();
        } while (result->NextRow());
        return rows;
    }

    std::string SetName(uint32 set)
    {
        if (ItemSetEntry const* entry = sItemSetStore.LookupEntry(set))
            return DbcString(entry->name);
        return Acore::StringFormat("Set {}", set);
    }

    Season const* SeasonOf(std::string const& itemName)
    {
        for (Season const& s : SEASONS)
            if (itemName.rfind(s.prefix, 0) == 0)
                return &s;
        return nullptr;
    }

    // "Gladiator's Regalia" for a Deadly piece is "Deadly Gladiator's Regalia".
    std::string SeasonCardName(std::string const& setName, Season const* season)
    {
        static std::string const base = "Gladiator's";
        std::string prefix = season ? season->prefix : "";
        if (setName.rfind(base, 0) == 0 && prefix.size() > base.size() && prefix.compare(prefix.size() - base.size(), base.size(), base) == 0)
            return prefix + setName.substr(base.size());
        return setName;
    }

    void AddSetCandidates(std::map<uint32, SetRow> const& rows)
    {
        // set -> its items, from item_template (the DBC lists only one version of each piece)
        std::map<uint32, std::vector<ItemTemplate const*>> bySet;
        for (auto const& [entry, proto] : *sObjectMgr->GetItemTemplateStore())
            if (proto.ItemSet && rows.count(proto.ItemSet))
                bySet[proto.ItemSet].push_back(&proto);

        for (auto const& [set, items] : bySet)
        {
            SetRow const& row = rows.at(set);
            std::string setName = SetName(set);
            if (row.group != GROUP_PVP)
            {
                Candidate c;
                c.group = row.group;
                c.tier = row.tier;
                c.sort = row.sort;
                c.set = set;
                c.faction = row.faction;
                c.classMask = row.classMask;
                c.name = setName;
                for (ItemTemplate const* proto : items)
                {
                    uint32 key = row.split ? proto->ItemLevel * 10 + proto->Quality : 0;
                    c.variants[key].push_back(proto->ItemId);
                    if (row.split && !c.labels.count(key))
                    {
                        char const* label = VariantLabel(proto->ItemLevel);
                        c.labels[key] = label ? label : Acore::StringFormat("Item level {}", proto->ItemLevel);
                    }
                }
                sCandidates.push_back(std::move(c));
                continue;
            }
            // PvP: one card per season the set's pieces belong to.
            std::map<uint16, Candidate> bySeason;
            for (ItemTemplate const* proto : items)
            {
                Season const* season = SeasonOf(proto->Name1);
                std::string label = season ? season->label : "";
                uint16 sort = season ? season->sort : 0;
                if (!season)
                {
                    if (proto->ItemLevel != TBC_HONOR_ITEM_LEVEL)
                        continue; // stock test pieces ("LK Arena 6 ...")
                    label = TBC_HONOR_LABEL;
                    sort = TBC_HONOR_SORT;
                }
                Candidate& c = bySeason[sort];
                if (c.name.empty())
                {
                    c.group = GROUP_PVP;
                    c.tier = label;
                    c.sort = sort;
                    c.set = set;
                    c.faction = row.faction;
                    c.classMask = row.classMask;
                    c.name = SeasonCardName(setName, season);
                }
                uint32 key = proto->ItemLevel * 10 + proto->Quality;
                c.variants[key].push_back(proto->ItemId);
                if (!c.labels.count(key))
                {
                    std::string prefix = season ? season->prefix : "";
                    c.labels[key] = prefix.empty() ? Acore::StringFormat("Item level {}", proto->ItemLevel) : prefix;
                }
            }
            for (auto& [sort, c] : bySeason)
                sCandidates.push_back(std::move(c));
        }
    }

    // Every quality 5 item worth a look, one card per name, with the quest chain that rewards it.
    void AddLegendaryCandidates()
    {
        // quest -> the quest before it in its chain
        std::unordered_map<uint32, uint32> before;
        std::unordered_map<uint32, std::vector<uint32>> rewardedBy; // item -> quests
        for (auto const& [id, quest] : sObjectMgr->GetQuestTemplates())
        {
            if (quest->GetPrevQuestId() > 0)
                before.emplace(id, uint32(quest->GetPrevQuestId()));
            for (uint32 next : { quest->GetNextQuestInChain(), quest->GetNextQuestId() })
                if (next)
                    before.emplace(next, id);
            for (uint32 i = 0; i < QUEST_REWARDS_COUNT; ++i)
                if (quest->RewardItemId[i])
                    rewardedBy[quest->RewardItemId[i]].push_back(id);
            for (uint32 i = 0; i < QUEST_REWARD_CHOICES_COUNT; ++i)
                if (quest->RewardChoiceItemId[i])
                    rewardedBy[quest->RewardChoiceItemId[i]].push_back(id);
        }

        std::map<std::string, Candidate> byName;
        for (auto const& [entry, proto] : *sObjectMgr->GetItemTemplateStore())
        {
            if (proto.Quality != ITEM_QUALITY_LEGEND || Unlisted(proto.Name1))
                continue;
            Candidate& c = byName[proto.Name1];
            if (c.name.empty())
            {
                c.group = GROUP_LEGENDARY;
                c.name = proto.Name1;
                c.tier = proto.ItemLevel <= 92 ? "Classic" : proto.ItemLevel <= 164 ? "The Burning Crusade" : "Wrath of the Lich King";
                c.sort = proto.ItemLevel <= 92 ? 1 : proto.ItemLevel <= 164 ? 2 : 3;
                // What isn't a weapon: the parts of one, and the few others.
                if (proto.Class != ITEM_CLASS_WEAPON)
                {
                    c.tier = "Parts and Other Legendaries";
                    c.sort = 9;
                }
            }
            c.variants[0].push_back(proto.ItemId);
            if (!c.chain.empty())
                continue;
            auto rewards = rewardedBy.find(proto.ItemId);
            if (rewards == rewardedBy.end())
                continue;
            // The chain of the first quest that rewards it, walked back to its start.
            std::vector<uint32> quests;
            std::unordered_set<uint32> walked;
            uint32 start = *std::min_element(rewards->second.begin(), rewards->second.end());
            for (uint32 q = start; q && quests.size() < MAX_CHAIN && walked.insert(q).second;)
            {
                quests.push_back(q);
                auto prev = before.find(q);
                q = prev == before.end() ? 0 : prev->second;
            }
            std::reverse(quests.begin(), quests.end());
            for (uint32 q : quests)
            {
                Quest const* quest = sObjectMgr->GetQuestTemplate(q);
                if (!quest)
                    continue;
                ChainStep step;
                step.quest = q;
                for (uint32 i = 0; i < QUEST_ITEM_OBJECTIVES_COUNT; ++i)
                    if (quest->RequiredItemId[i])
                        step.items.emplace_back(quest->RequiredItemId[i], quest->RequiredItemCount[i]);
                c.chain.push_back(std::move(step));
            }
        }
        for (auto& [name, c] : byName)
            sCandidates.push_back(std::move(c));
    }

    // Heirlooms, one card each.
    void AddHeirloomCandidates()
    {
        std::map<std::string, Candidate> byName;
        for (auto const& [entry, proto] : *sObjectMgr->GetItemTemplateStore())
        {
            if (proto.Quality != ITEM_QUALITY_HEIRLOOM || (proto.Class != ITEM_CLASS_WEAPON && proto.Class != ITEM_CLASS_ARMOR) || Unlisted(proto.Name1))
                continue;
            Candidate& c = byName[proto.Name1];
            c.group = GROUP_HEIRLOOM;
            c.name = proto.Name1;
            bool const jewelry = proto.InventoryType == INVTYPE_TRINKET || proto.InventoryType == INVTYPE_FINGER;
            c.tier = proto.Class == ITEM_CLASS_WEAPON ? "Weapons" : jewelry ? "Trinkets and Rings" : "Shoulders and Chests";
            c.sort = proto.Class == ITEM_CLASS_WEAPON ? 1 : jewelry ? 3 : 2;
            c.variants[0].push_back(proto.ItemId);
        }
        for (auto& [name, c] : byName)
            sCandidates.push_back(std::move(c));
    }

    // The Showpiece Weapons of mod_forever_journal_tofu_gear_item (tools/build_curiosities.py), one card per name and tier.
    void AddShowpieceCandidates()
    {
        QueryResult result = WorldDatabase.Query("SELECT `ItemID`, `Tier`, `Sort` FROM `mod_forever_journal_tofu_gear_item`");
        if (!result)
        {
            LOG_ERROR("module", "mod-forever-journal: mod_forever_journal_tofu_gear_item is empty or missing; the Armory has no Showpiece Weapons");
            return;
        }
        std::map<std::pair<uint16, std::string>, std::vector<ItemTemplate const*>> byName;
        std::map<uint16, std::string> tiers;
        do
        {
            Field* f = result->Fetch();
            ItemTemplate const* proto = sObjectMgr->GetItemTemplate(f[0].Get<uint32>());
            if (!proto)
                continue;
            uint16 const sort = f[2].Get<uint16>();
            tiers[sort] = f[1].Get<std::string>();
            byName[{ sort, proto->Name1 }].push_back(proto);
        } while (result->NextRow());
        for (auto const& [key, protos] : byName)
        {
            Candidate c;
            c.group = GROUP_SHOWPIECE;
            c.sort = key.first;
            c.tier = tiers[key.first];
            c.name = key.second;
            // Items of one name for the same slot are versions of it; for different slots (the Warblades of the Hakkari) they are a pair.
            std::unordered_set<uint32> slots;
            for (ItemTemplate const* proto : protos)
                slots.insert(proto->InventoryType);
            bool const versions = slots.size() < protos.size();
            for (ItemTemplate const* proto : protos)
            {
                uint32 const variant = versions ? proto->ItemLevel : 0;
                c.variants[variant].push_back(proto->ItemId);
                if (versions)
                {
                    char const* label = VariantLabel(proto->ItemLevel);
                    c.labels[variant] = label ? label : Acore::StringFormat("Item level {}", proto->ItemLevel);
                }
            }
            sCandidates.push_back(std::move(c));
        }
    }

    // The tokens each piece is bought or turned in with: vendor extended cost items and quest required items, currencies left out.
    void FindTokens()
    {
        auto add = [](uint32 piece, uint32 token)
        {
            ItemTemplate const* proto = sObjectMgr->GetItemTemplate(token);
            if (!proto || proto->Class == ITEM_CLASS_CURRENCY || token == piece)
                return;
            std::vector<uint32>& list = sTokens[piece];
            if (list.size() < MAX_TOKENS && std::find(list.begin(), list.end(), token) == list.end())
                list.push_back(token);
        };
        for (auto const& [entry, cinfo] : *sObjectMgr->GetCreatureTemplates())
        {
            VendorItemData const* vendor = sObjectMgr->GetNpcVendorItemList(entry);
            if (!vendor)
                continue;
            for (VendorItem const* v : vendor->m_items)
            {
                if (!v || !v->ExtendedCost || !sTracked.count(v->item))
                    continue;
                if (ItemExtendedCostEntry const* cost = sItemExtendedCostStore.LookupEntry(v->ExtendedCost))
                    for (uint32 i = 0; i < MAX_ITEM_EXTENDED_COST_REQUIREMENTS; ++i)
                        if (cost->reqitem[i])
                            add(v->item, cost->reqitem[i]);
            }
        }
        for (auto const& [id, quest] : sObjectMgr->GetQuestTemplates())
        {
            std::vector<uint32> pieces;
            for (uint32 i = 0; i < QUEST_REWARDS_COUNT; ++i)
                if (quest->RewardItemId[i] && sTracked.count(quest->RewardItemId[i]))
                    pieces.push_back(quest->RewardItemId[i]);
            for (uint32 i = 0; i < QUEST_REWARD_CHOICES_COUNT; ++i)
                if (quest->RewardChoiceItemId[i] && sTracked.count(quest->RewardChoiceItemId[i]))
                    pieces.push_back(quest->RewardChoiceItemId[i]);
            for (uint32 piece : pieces)
                for (uint32 i = 0; i < QUEST_ITEM_OBJECTIVES_COUNT; ++i)
                    if (quest->RequiredItemId[i])
                        add(piece, quest->RequiredItemId[i]);
        }
    }

    // Runs once at startup, from the source lookup (JournalSources.h).
    void Provide(std::vector<uint32>& items, std::vector<uint32>& /*spells*/)
    {
        sCandidates.clear();
        sTracked.clear();
        sTokens.clear();
        AddSetCandidates(LoadSetRows());
        AddLegendaryCandidates();
        AddShowpieceCandidates();
        AddHeirloomCandidates();
        for (Candidate const& c : sCandidates)
            for (auto const& [key, list] : c.variants)
                sTracked.insert(list.begin(), list.end());
        FindTokens();

        std::unordered_set<uint32> wanted(sTracked.begin(), sTracked.end());
        for (auto const& [piece, tokens] : sTokens)
            wanted.insert(tokens.begin(), tokens.end());
        for (Candidate const& c : sCandidates)
            for (ChainStep const& step : c.chain)
                for (auto const& [item, count] : step.items)
                    wanted.insert(item);
        items.insert(items.end(), wanted.begin(), wanted.end());
        LOG_INFO("module", "mod-forever-journal: Gear tab: {} candidates, {} pieces, {} items looked up", sCandidates.size(), sTracked.size(), wanted.size());
    }

    // After startup: keep what has a source on this realm.
    void Ensure()
    {
        if (sBuilt || !Sources::Ready())
            return;
        sBuilt = true;
        sCards.clear();
        for (Candidate const& c : sCandidates)
        {
            Card card;
            card.group = c.group;
            card.tier = c.tier;
            card.sort = c.sort;
            card.faction = c.faction;
            card.name = c.name;
            card.chain = c.chain;
            uint32 classes = 0;
            bool anyEra = false;
            for (auto const& [key, list] : c.variants)
            {
                Variant v;
                v.key = key;
                auto label = c.labels.find(key);
                v.label = label != c.labels.end() ? label->second : "";
                bool sourced = false;
                for (uint32 item : list)
                {
                    ItemTemplate const* proto = sObjectMgr->GetItemTemplate(item);
                    if (!proto)
                        continue;
                    Piece p;
                    p.item = item;
                    p.slot = SlotOf(proto->InventoryType);
                    p.bits = Sources::SourceBits(Sources::KIND_ITEM, item);
                    p.era = Era::Of(Sources::KIND_ITEM, item);
                    p.classMask = ClassesOf(proto);
                    v.itemLevel = std::max(v.itemLevel, proto->ItemLevel);
                    v.quality = std::max(v.quality, proto->Quality);
                    if (p.bits)
                    {
                        sourced = true;
                        if (!anyEra || p.era < card.era)
                            card.era = p.era;
                        anyEra = true;
                    }
                    v.pieces.push_back(p);
                }
                if (!sourced)
                    continue;
                // Slot order: the item's slot; within a slot the sourced items first.
                std::stable_sort(v.pieces.begin(), v.pieces.end(), [](Piece const& a, Piece const& b)
                {
                    if (a.slot != b.slot)
                        return a.slot < b.slot;
                    return (a.bits != 0) > (b.bits != 0);
                });
                for (Piece const& p : v.pieces)
                {
                    if (v.slots.empty() || v.slots.back() != p.slot)
                        v.slots.push_back(p.slot);
                    if (p.bits)
                        classes |= p.classMask;
                }
                card.variants.push_back(std::move(v));
            }
            if (card.variants.empty())
                continue;
            std::sort(card.variants.begin(), card.variants.end(), [](Variant const& a, Variant const& b) { return a.key < b.key; });
            card.classMask = c.classMask ? c.classMask : classes;
            card.id = uint32(sCards.size()) + 1;
            sCards.push_back(std::move(card));
        }
        LOG_INFO("module", "mod-forever-journal: Gear tab: {} cards", sCards.size());
    }

    // ---- what the character has ---------------------------------------------------------------------

    template<typename Fn>
    void ForEachItem(Player* player, Fn&& fn)
    {
        auto bagContents = [&](uint8 bagSlot)
        {
            if (Bag* bag = player->GetBagByPos(bagSlot))
                for (uint32 j = 0; j < bag->GetBagSize(); ++j)
                    if (Item* item = bag->GetItemByPos(uint8(j)))
                        fn(item->GetEntry());
        };
        for (uint8 slot = EQUIPMENT_SLOT_START; slot < INVENTORY_SLOT_ITEM_END; ++slot)
            if (Item* item = player->GetItemByPos(INVENTORY_SLOT_BAG_0, slot))
                fn(item->GetEntry());
        for (uint8 slot = INVENTORY_SLOT_BAG_START; slot < INVENTORY_SLOT_BAG_END; ++slot)
            bagContents(slot);
        for (uint8 slot = BANK_SLOT_ITEM_START; slot < BANK_SLOT_ITEM_END; ++slot)
            if (Item* item = player->GetItemByPos(INVENTORY_SLOT_BAG_0, slot))
                fn(item->GetEntry());
        for (uint8 slot = BANK_SLOT_BAG_START; slot < BANK_SLOT_BAG_END; ++slot)
            bagContents(slot);
    }

    void Record(Player* player, uint32 entry)
    {
        if (!sTracked.count(entry) || !Tracked(player))
            return;
        uint32 guid = player->GetGUID().GetCounter();
        {
            std::lock_guard<std::mutex> lock(sSeenLock);
            if (!sSeen[guid].insert(entry).second)
                return;
        }
        CharacterDatabase.Execute("INSERT IGNORE INTO `mod_forever_journal_tofu_gear_seen` (`guid`, `item`, `first_seen`) VALUES ({}, {}, {})",
            guid, entry, uint32(GameTime::GetGameTime().count()));
    }

    // Everything listed the character has now, recorded as seen; returns it with everything seen before.
    std::unordered_set<uint32> Collected(Player* player)
    {
        std::unordered_set<uint32> have;
        ForEachItem(player, [&](uint32 entry)
        {
            if (sTracked.count(entry))
                have.insert(entry);
        });
        for (uint32 entry : have)
            Record(player, entry);
        std::lock_guard<std::mutex> lock(sSeenLock);
        auto itr = sSeen.find(player->GetGUID().GetCounter());
        if (itr != sSeen.end())
            have.insert(itr->second.begin(), itr->second.end());
        return have;
    }

    void LoadSeen(Player* player)
    {
        uint32 guid = player->GetGUID().GetCounter();
        std::unordered_set<uint32> seen;
        if (QueryResult result = CharacterDatabase.Query("SELECT `item` FROM `mod_forever_journal_tofu_gear_seen` WHERE `guid` = {}", guid))
        {
            do
                seen.insert(result->Fetch()[0].Get<uint32>());
            while (result->NextRow());
        }
        std::lock_guard<std::mutex> lock(sSeenLock);
        sSeen[guid] = std::move(seen);
    }

    // Collected slots of a variant.
    uint32 HaveSlots(Variant const& v, std::unordered_set<uint32> const& have)
    {
        uint32 count = 0;
        uint8 last = 0;
        bool first = true;
        bool counted = false;
        for (Piece const& p : v.pieces)
        {
            if (first || p.slot != last)
            {
                first = false;
                last = p.slot;
                counted = false;
            }
            if (!counted && have.count(p.item))
            {
                ++count;
                counted = true;
            }
        }
        return count;
    }

    // ---- commands -----------------------------------------------------------------------------------

    void HandleCatalog(Player* player, std::string const& req)
    {
        std::unordered_set<uint32> have = Collected(player);
        std::vector<std::string> rows;
        uint32 complete = 0;
        rows.reserve(sCards.size());
        for (Card const& c : sCards)
        {
            uint32 bestHave = 0;
            uint32 bestSlots = 0;
            for (Variant const& v : c.variants)
            {
                uint32 got = HaveSlots(v, have);
                uint32 slots = uint32(v.slots.size());
                if (bestSlots == 0 || got > bestHave || (got == bestHave && got == slots && slots > bestSlots))
                {
                    bestHave = got;
                    bestSlots = slots;
                }
            }
            if (bestSlots && bestHave == bestSlots)
                ++complete;
            rows.push_back(Acore::StringFormat("C,{},{},{},{},{},{},{},{},{},{},{}", c.id, c.group, c.sort, c.faction, c.classMask, c.era,
                bestSlots, bestHave, c.variants.size(), Escape(c.tier, 40), Escape(c.name, 48)));
        }
        Send(player, Acore::StringFormat("GEARR:{}:{}:{}", req, rows.size(), complete));
        SendRows(player, "GEARD:" + req, rows);
        Send(player, "GEARE:" + req);
    }

    void HandleCard(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        uint32 id = 0;
        if (args.size() < 3 || !ParseUInt(args[2], id) || id == 0 || id > sCards.size())
        {
            SendError(player, req, "card");
            return;
        }
        Card const& c = sCards[id - 1];
        std::unordered_set<uint32> have = Collected(player);
        std::vector<std::string> rows;
        for (std::size_t vi = 0; vi < c.variants.size(); ++vi)
        {
            Variant const& v = c.variants[vi];
            rows.push_back(Acore::StringFormat("V,{},{},{},{}", vi, v.itemLevel, v.quality, Escape(v.label, 40)));
            for (Piece const& p : v.pieces)
            {
                std::string tokens;
                auto t = sTokens.find(p.item);
                if (t != sTokens.end())
                    for (uint32 token : t->second)
                        tokens += (tokens.empty() ? "" : "/") + std::to_string(token);
                rows.push_back(Acore::StringFormat("P,{},{},{},{},{},{},{},{}", vi, p.slot, p.item, have.count(p.item) ? 1 : 0, p.era, p.bits,
                    p.classMask, tokens.empty() ? "-" : tokens));
            }
        }
        for (std::size_t si = 0; si < c.chain.size(); ++si)
        {
            ChainStep const& step = c.chain[si];
            Quest const* quest = sObjectMgr->GetQuestTemplate(step.quest);
            if (!quest)
                continue;
            std::string items;
            for (auto const& [item, count] : step.items)
                items += (items.empty() ? "" : "/") + Acore::StringFormat("{}*{}", item, count);
            rows.push_back(Acore::StringFormat("Q,{},{},{},{},{}", si, step.quest, quest->GetQuestLevel() > 0 ? quest->GetQuestLevel() : 0,
                items.empty() ? "-" : items, Escape(quest->GetTitle(), 60)));
        }
        Send(player, Acore::StringFormat("GEARCR:{}:{}:{}", req, id, rows.size()));
        SendRows(player, "GEARCD:" + req, rows);
        Send(player, "GEARCE:" + req);
    }

    void HandleCommand(Player* player, std::string_view command, std::string const& req, std::vector<std::string_view> const& args)
    {
        if (!GetConfig().collections || !Sources::Ready())
        {
            SendError(player, req, "unknown");
            return;
        }
        Ensure();
        if (command == "GEAR")
            HandleCatalog(player, req);
        else if (command == "GEARC")
            HandleCard(player, req, args);
        else
            SendError(player, req, "unknown");
    }

    // ---- hooks --------------------------------------------------------------------------------------

    class JournalTofuGearPlayer : public PlayerScript
    {
    public:
        JournalTofuGearPlayer() : PlayerScript("JournalTofuGearPlayer",
            {
                PLAYERHOOK_ON_LOGIN,
                PLAYERHOOK_ON_LOGOUT,
                PLAYERHOOK_ON_STORE_NEW_ITEM,
                PLAYERHOOK_ON_AFTER_STORE_OR_EQUIP_NEW_ITEM,
                PLAYERHOOK_ON_EQUIP,
                PLAYERHOOK_ON_AFTER_TAKE_ITEM_FROM_MAIL,
                PLAYERHOOK_ON_DELETE_FROM_DB,
            }) { }

        void OnPlayerLogin(Player* player) override
        {
            if (sTracked.empty() || !Tracked(player))
                return;
            LoadSeen(player);
            ForEachItem(player, [&](uint32 entry) { Record(player, entry); });
        }

        void OnPlayerLogout(Player* player) override
        {
            if (!sTracked.empty() && Tracked(player))
                ForEachItem(player, [&](uint32 entry) { Record(player, entry); });
            std::lock_guard<std::mutex> lock(sSeenLock);
            sSeen.erase(player->GetGUID().GetCounter());
        }

        void OnPlayerStoreNewItem(Player* player, Item* item, uint32 /*count*/) override
        {
            if (item)
                Record(player, item->GetEntry());
        }

        // Vendor purchases, including ones equipped straight away.
        void OnPlayerAfterStoreOrEquipNewItem(Player* player, uint32 /*vendorslot*/, Item* item, uint8 /*count*/, uint8 /*bag*/, uint8 /*slot*/,
            ItemTemplate const* /*pProto*/, Creature* /*pVendor*/, VendorItem const* /*crItem*/, bool /*bStore*/) override
        {
            if (item)
                Record(player, item->GetEntry());
        }

        void OnPlayerEquip(Player* player, Item* item, uint8 /*bag*/, uint8 /*slot*/, bool /*update*/) override
        {
            if (item)
                Record(player, item->GetEntry());
        }

        void OnPlayerAfterTakeItemFromMail(Player* player, Item* item, uint32 /*count*/) override
        {
            if (item)
                Record(player, item->GetEntry());
        }

        void OnPlayerDeleteFromDB(CharacterDatabaseTransaction trans, uint32 guid) override
        {
            trans->Append("DELETE FROM `mod_forever_journal_tofu_gear_seen` WHERE `guid` = {}", guid);
        }
    };

    class JournalTofuGearWorld : public WorldScript
    {
    public:
        JournalTofuGearWorld() : WorldScript("JournalTofuGearWorld", { WORLDHOOK_ON_STARTUP }) { }

        void OnStartup() override
        {
            // Rows of characters deleted with plain SQL (random bot accounts), before their GUIDs are reused.
            CharacterDatabase.Execute("DELETE g FROM `mod_forever_journal_tofu_gear_seen` g LEFT JOIN `characters` c ON c.`guid` = g.`guid` WHERE c.`guid` IS NULL");
        }
    };
}

void AddJournalTofuGear()
{
    // GEAR walks every card for the character; GEARC is one card.
    Journal::RegisterCommand("GEAR", HandleCommand, 3.0f);
    Journal::Sources::AddProvider(Provide);
    new JournalTofuGearPlayer();
    new JournalTofuGearWorld();
}
