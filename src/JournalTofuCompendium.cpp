/*
 * mod-forever-journal, Tofu Worldview fork: the Compendium (Professions, R8; Chris, 2026-12-26), one of every trade good in a slot of its own, on a map of how materials turn into each other. Addon side: the end of addon/Journal/TofuProfessions.lua. Which items are in it, on which page, and what stands behind what: JournalTofuCompendiumRules.h. How an item goes into its slot and comes out: JournalTofuSlots.h; the slots are the account's.
 *
 * Everything is worked out at startup from the server's own data: the items something gives (the collections' source lookup, and here skinning, disenchanting, prospecting, and milling, which that lookup doesn't read), the recipes somebody can learn (JournalTofuProfessions.h), the items that combine on use, and the prospecting and milling loot.
 *
 *   CMPI:<req>              -> CMPIR:<req>:<rows>:<stamp>, CMPID rows, CMPIE    what is in it; the addon keeps it until the stamp changes
 *       I,<item>,<page>,<expansion>,<group>,<quality>,<era>,<uses>,<parent>,<set>,<name>   in the order of the pages; page, expansion, group, parent, and set as in the rules; uses: the recipes for finished goods that take it; era: mod-individual-progression's state it opens at
 *       W,<via>,<skill>,<item made>,<how many>,<item>*<count>[/...]   a recipe (S), transmute (T), or combine (U) between materials
 *       L,<via>,<item>,<item>[/...]   what milling (M) or prospecting (P) the first can give
 *   CMPL:<req>              -> CMPLR:<req>:<rows>:<challenge active 0/1>:<challenges>:<stamp>, CMPLD rows, CMPLE    the account's slots, and what this character could put in
 *       F,<item>,<guid>,<name>,<unix time>   a filled slot, and who filled it
 *       H,<item>,<count>,<B/K>    an empty slot's item this character has: how many with the bank, and whether one is in the bags (B) or only in the bank (K)
 *   CMPH:<req>              -> CMPHR:<req>:<rows>, CMPHD rows, CMPHE    H,<item>,<name>: another character of the account that has the item of an empty slot
 *   CMPP:<req>:<item>       -> CMPPR:<req>:0:<ok|err>:<message>, CMPPE    put one in, from the bags or the bank, wherever the character stands
 *   CMPA:<req>:<page>:<spares 0/1>  -> CMPAR:<req>:0:<ok|err>:<how many, or why not>, CMPAE    put in one of each, of a page (0: every page); spares: only of what the character has two of or more. Only items of its last CMPL answer, so nothing goes in that the player was not shown.
 *   CMPW:<req>:<item>       -> CMPWR:<req>:0:<ok|err>:<message>, CMPWE    take it out
 *   CMPS:<req>:<item>       -> CMPSR:<req>:<rows>, CMPSD rows, CMPSE    sources the W command doesn't know
 *       K,<skill>,<kinds of creature>,<lowest level>,<highest level>,<a few names>   skinned, or picked, mined, or salvaged from a corpse, by skill line
 *       D,<quality>,<lowest item level>,<highest>    disenchanted from armor and weapons
 *
 * Released under the MIT License.
 */

#include "JournalTofuCompendiumRules.h"

#include "Journal.h"
#include "JournalAccount.h"
#include "JournalSources.h"
#include "JournalTofu.h"
#include "JournalTofuProfessions.h"
#include "JournalTofuSlots.h"
#include "CreatureData.h"
#include "DatabaseEnv.h"
#include "ItemTemplate.h"
#include "Log.h"
#include "ObjectMgr.h"
#include "Player.h"
#include "SharedDefines.h"
#include "SpellInfo.h"
#include "SpellMgr.h"
#include "WorldScript.h"
#include "WorldSession.h"
#include <map>
#include <set>
#include <string>
#include <tuple>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace
{
    using namespace Journal;
    using namespace Journal::Compendium;

    constexpr uint32 SRC_CRAFTED = 0x10;            // Journal::Sources::SourceBits
    constexpr std::size_t MAX_CREATURE_NAMES = 5;   // of one item's skinning source

    // Skinned, or picked, mined, or salvaged from the corpse.
    struct Skinned
    {
        std::map<std::string, uint32> creatures;    // name -> spawns
        uint32 low = 0;
        uint32 high = 0;
    };

    std::vector<uint32> sItems;                     // every item with a slot, in the order of the pages
    std::unordered_map<uint32, Page> sPages;
    std::vector<std::string> sRows;                 // the CMPI answer
    std::string sStamp = "0";
    std::unordered_map<uint32, std::map<uint32, Skinned>> sSkinned;     // item -> skill line -> creatures
    std::unordered_map<uint32, std::map<uint32, std::pair<uint32, uint32>>> sDisenchanted;     // item -> quality -> item levels

    // What each character was last told it could put in (CMPL). World thread only.
    std::unordered_map<uint32, std::set<uint32>> sShown;

    bool HasSlot(uint32 item) { return sPages.count(item) != 0; }
    Slots::Store sStore{ "mod_forever_journal_tofu_professions_compendium", HasSlot, "Compendium slot" };

    Material MaterialOf(ItemTemplate const& item)
    {
        Material m;
        m.id = item.ItemId;
        m.name = item.Name1;
        m.itemClass = item.Class;
        m.subClass = item.SubClass;
        m.itemLevel = item.ItemLevel;
        m.quality = item.Quality;
        m.gemProperties = item.GemProperties;
        std::tie(m.page, m.group) = PageOf(m);
        m.expansion = ExpansionOf(m);
        return m;
    }

    // A loot table with its references followed: loot ID -> items.
    using LootItems = std::unordered_map<uint32, std::set<uint32>>;
    LootItems ReadLoot(char const* table)
    {
        LootItems out;
        std::unordered_map<uint32, std::set<uint32>> refs;      // loot ID -> references
        std::set<uint32> open;
        auto read = [](QueryResult result, LootItems& items, std::unordered_map<uint32, std::set<uint32>>& links, std::set<uint32>& next)
        {
            if (result)
                do
                {
                    Field* f = result->Fetch();
                    uint32 const entry = uint32(f[0].Get<uint64>());
                    if (uint32 const ref = uint32(f[2].Get<uint64>()))
                    {
                        links[entry].insert(ref);
                        next.insert(ref);
                    }
                    else
                        items[entry].insert(uint32(f[1].Get<uint64>()));
                } while (result->NextRow());
        };
        read(WorldDatabase.Query("SELECT CAST(`Entry` AS UNSIGNED), CAST(`Item` AS UNSIGNED), CAST(ABS(`Reference`) AS UNSIGNED) FROM `{}`", table), out, refs, open);

        LootItems refItems;
        std::unordered_map<uint32, std::set<uint32>> refRefs;
        std::set<uint32> seen;
        while (!open.empty())
        {
            std::string ids;
            for (uint32 ref : open)
                if (seen.insert(ref).second)
                    ids += (ids.empty() ? "" : ",") + std::to_string(ref);
            open.clear();
            if (!ids.empty())
                read(WorldDatabase.Query("SELECT CAST(`Entry` AS UNSIGNED), CAST(`Item` AS UNSIGNED), CAST(ABS(`Reference`) AS UNSIGNED) FROM `reference_loot_template` WHERE `Entry` IN ({})", ids), refItems, refRefs, open);
        }
        for (auto const& [entry, links] : refs)
        {
            std::set<uint32> done;
            std::vector<uint32> todo(links.begin(), links.end());
            while (!todo.empty())
            {
                uint32 const ref = todo.back();
                todo.pop_back();
                if (!done.insert(ref).second)
                    continue;
                out[entry].insert(refItems[ref].begin(), refItems[ref].end());
                todo.insert(todo.end(), refRefs[ref].begin(), refRefs[ref].end());
            }
        }
        return out;
    }

    void ReadSkinning()
    {
        std::unordered_map<uint32, uint32> spawns;
        for (auto const& [spawnId, data] : sObjectMgr->GetAllCreatureData())
            ++spawns[data.id];
        LootItems const loot = ReadLoot("skinning_loot_template");
        for (auto const& [entry, count] : spawns)
        {
            CreatureTemplate const* c = sObjectMgr->GetCreatureTemplate(entry);
            if (!c || !c->SkinLootId)
                continue;
            auto const items = loot.find(c->SkinLootId);
            if (items == loot.end())
                continue;
            for (uint32 item : items->second)
            {
                Skinned& s = sSkinned[item][c->GetRequiredLootSkill()];
                s.creatures[c->Name] += count;
                s.low = s.low ? std::min<uint32>(s.low, c->minlevel) : c->minlevel;
                s.high = std::max<uint32>(s.high, c->maxlevel);
            }
        }
    }

    void ReadDisenchanting()
    {
        LootItems const loot = ReadLoot("disenchant_loot_template");
        for (auto const& [id, item] : *sObjectMgr->GetItemTemplateStore())
        {
            if (!item.DisenchantID || (item.Class != ITEM_CLASS_WEAPON && item.Class != ITEM_CLASS_ARMOR))
                continue;
            auto const items = loot.find(item.DisenchantID);
            if (items == loot.end())
                continue;
            for (uint32 gives : items->second)
            {
                auto const [itr, added] = sDisenchanted[gives].try_emplace(item.Quality, item.ItemLevel, item.ItemLevel);
                if (!added)
                    itr->second = { std::min(itr->second.first, item.ItemLevel), std::max(itr->second.second, item.ItemLevel) };
            }
        }
    }

    // Every way one item is made from others: the recipes somebody can learn, and the items that turn into others on use.
    std::vector<Way> ReadWays()
    {
        std::vector<Way> ways;
        for (Recipes::Profession const& p : Recipes::PROFESSIONS)
            for (Recipes::Recipe const& r : Recipes::Of(p.skill))
            {
                if (!r.item || r.missing != Recipes::Missing::NOT || r.reagents.empty())
                    continue;
                Way w;
                SpellInfo const* info = sSpellMgr->GetSpellInfo(r.spell);
                bool const transmute = p.skill == Recipes::ALCHEMY && info && info->SpellName[LOCALE_enUS] && Has(info->SpellName[LOCALE_enUS], "Transmute");
                w.via = transmute ? TRANSMUTE : CRAFT;
                w.skill = p.skill;
                w.out = r.item;
                w.count = r.count;
                for (uint8 i = 0; info && i < MAX_SPELL_REAGENTS; ++i)
                    if (info->Reagent[i] > 0 && info->ReagentCount[i])
                        w.in.emplace_back(uint32(info->Reagent[i]), info->ReagentCount[i]);
                ways.push_back(std::move(w));
            }
        for (auto const& [id, item] : *sObjectMgr->GetItemTemplateStore())
            for (_Spell const& s : item.Spells)
            {
                SpellInfo const* info = s.SpellId > 0 && s.SpellTrigger == ITEM_SPELLTRIGGER_ON_USE ? sSpellMgr->GetSpellInfo(uint32(s.SpellId)) : nullptr;
                if (!info)
                    continue;
                for (SpellEffectInfo const& eff : info->Effects)
                {
                    if (eff.Effect != SPELL_EFFECT_CREATE_ITEM || !eff.ItemType)
                        continue;
                    Way w;
                    w.via = COMBINE;
                    w.out = eff.ItemType;
                    w.count = uint32(std::max(1, eff.BasePoints + 1));
                    // The used item itself goes too when it has a charge to lose.
                    uint32 self = s.SpellCharges < 0 ? 1 : 0;
                    for (uint8 i = 0; i < MAX_SPELL_REAGENTS; ++i)
                        if (info->Reagent[i] > 0 && info->ReagentCount[i])
                        {
                            bool const same = uint32(info->Reagent[i]) == id;
                            w.in.emplace_back(uint32(info->Reagent[i]), info->ReagentCount[i] + (same ? self : 0));
                            if (same)
                                self = 0;
                        }
                    if (self)
                        w.in.emplace_back(id, self);
                    if (!w.in.empty())
                        ways.push_back(std::move(w));
                }
            }
        return ways;
    }

    std::string Join(std::vector<std::string> const& parts)
    {
        std::string out;
        for (std::string const& part : parts)
            out += (out.empty() ? "" : "/") + part;
        return out;
    }

    // After the source lookup and the recipe list.
    void Build()
    {
        ReadSkinning();
        ReadDisenchanting();
        std::vector<Way> const allWays = ReadWays();
        std::vector<Yield> yields;
        for (auto const& [via, table] : { std::pair{ PROSPECT, "prospecting_loot_template" }, std::pair{ MILL, "milling_loot_template" } })
            for (auto const& [in, items] : ReadLoot(table))
                if (!items.empty())
                    yields.push_back({ via, in, { items.begin(), items.end() } });

        std::unordered_set<uint32> given;   // by what the source lookup doesn't read
        for (auto const& [item, by] : sSkinned)
            given.insert(item);
        for (auto const& [item, by] : sDisenchanted)
            given.insert(item);
        for (Yield const& l : yields)
            given.insert(l.out.begin(), l.out.end());
        for (Way const& w : allWays)
            given.insert(w.out);

        std::vector<Material> materials;
        for (auto const& [id, item] : *sObjectMgr->GetItemTemplateStore())
        {
            Material m = MaterialOf(item);
            // The lookup counts a recipe nobody can learn as a source; allWays has the others.
            if (m.page != NO_PAGE && (given.count(id) || (Sources::SourceBits(Sources::KIND_ITEM, id) & ~SRC_CRAFTED)))
            {
                sPages.emplace(id, m.page);
                materials.push_back(std::move(m));
            }
        }

        std::vector<Way> ways;
        std::unordered_map<uint32, uint32> uses;
        for (Way const& w : allWays)
        {
            if (HasSlot(w.out))
            {
                if (std::all_of(w.in.begin(), w.in.end(), [](auto const& in) { return HasSlot(in.first); }))
                    ways.push_back(w);
            }
            else if (w.via != COMBINE)
                for (auto const& [in, count] : w.in)
                    ++uses[in];
        }
        Arrange(materials, ways, yields);

        std::string const comma = ",";
        for (Material const& m : materials)
        {
            sItems.push_back(m.id);
            uint8 const era = m.expansion == NORTHREND ? Era::WOTLK : m.expansion == OUTLAND ? Era::TBC : Era::CLASSIC;
            sRows.push_back("I," + std::to_string(m.id) + comma + std::to_string(uint32(m.page)) + comma + std::to_string(uint32(m.expansion)) + comma + std::to_string(uint32(m.group)) + comma + std::to_string(m.quality) + comma
                + std::to_string(uint32(Era::On() ? std::max(era, Era::Of(Sources::KIND_ITEM, m.id)) : 0)) + comma + std::to_string(uses[m.id]) + comma + std::to_string(m.parent) + comma + std::to_string(m.set) + comma + Escape(m.name, 60));
        }
        for (Way const& w : ways)
        {
            std::vector<std::string> in;
            for (auto const& [item, count] : w.in)
                in.push_back(std::to_string(item) + "*" + std::to_string(count));
            sRows.push_back(std::string("W,") + char(w.via) + comma + std::to_string(w.skill) + comma + std::to_string(w.out) + comma + std::to_string(w.count) + comma + Join(in));
        }
        for (Yield const& l : yields)
        {
            std::vector<std::string> out;
            for (uint32 item : l.out)
                if (HasSlot(item))
                    out.push_back(std::to_string(item));
            if (HasSlot(l.in) && !out.empty())
                sRows.push_back(std::string("L,") + char(l.via) + comma + std::to_string(l.in) + comma + Join(out));
        }
        std::sort(sRows.begin() + std::ptrdiff_t(sItems.size()), sRows.end());  // the stores have no order of their own: the stamp must not change by itself
        uint32 h = 2166136261u;
        for (std::string const& row : sRows)
            for (char c : row)
                h = (h ^ uint8(c)) * 16777619u;
        sStamp = std::to_string(h);

        LOG_INFO("module", "mod-forever-journal: Compendium: {} items, {} ways between them, and {} filled slots", sItems.size(), ways.size(), Slots::Purge(sStore));
    }

    void HandleItems(Player* player, std::string const& req)
    {
        Send(player, "CMPIR:" + req + ":" + std::to_string(sRows.size()) + ":" + sStamp);
        if (!sRows.empty())
            SendRows(player, "CMPID:" + req, sRows);
        Send(player, "CMPIE:" + req);
    }

    void HandleSlots(Player* player, std::string const& req)
    {
        std::vector<std::string> rows;
        for (auto const& [item, k] : Slots::Filled(sStore, player->GetSession()->GetAccountId()))
            if (HasSlot(item))
                rows.push_back("F," + std::to_string(item) + "," + std::to_string(k.depositor) + "," + Escape(k.name, 24) + "," + std::to_string(k.at));
        std::set<uint32>& shown = sShown[player->GetGUID().GetCounter()];
        shown.clear();
        for (auto const& [item, place] : Slots::Missing(player, sStore))
        {
            shown.insert(item);
            rows.push_back("H," + std::to_string(item) + "," + std::to_string(player->GetItemCount(item, true)) + "," + (Player::IsBankPos(place.bag, place.slot) ? "K" : "B"));
        }
        std::string const challenges = Slots::BlockingChallenges(player);
        Send(player, "CMPLR:" + req + ":" + std::to_string(rows.size()) + ":" + (challenges.empty() ? "0" : "1") + ":" + Escape(challenges, 120) + ":" + sStamp);
        if (!rows.empty())
            SendRows(player, "CMPLD:" + req, rows);
        Send(player, "CMPLE:" + req);
    }

    void HandleHolders(Player* player, std::string const& req)
    {
        Account::Load(player, { { Account::KIND_HELD, sItems } }, [req](Player* viewer, Account::Snapshot const& snap)
        {
            if (!viewer)
                return;
            std::map<uint32, Slots::Kept> const filled = Slots::Filled(sStore, viewer->GetSession()->GetAccountId());
            std::vector<std::string> rows;
            for (uint32 item : sItems)
            {
                std::vector<Account::Done> const* who = filled.count(item) ? nullptr : snap.Who(Account::KIND_HELD, item);
                if (!who)
                    continue;
                for (Account::Done const& d : *who)
                    if (Account::Character const* ch = d.guid != snap.viewer ? snap.Find(d.guid) : nullptr)
                    {
                        rows.push_back("H," + std::to_string(item) + "," + Escape(ch->name, 24));
                        break;
                    }
            }
            Send(viewer, "CMPHR:" + req + ":" + std::to_string(rows.size()));
            if (!rows.empty())
                SendRows(viewer, "CMPHD:" + req, rows);
            Send(viewer, "CMPHE:" + req);
        });
    }

    void HandlePutIn(Player* player, std::string_view command, std::string const& req, uint32 item)
    {
        if (!HasSlot(item))
            Slots::Reply(player, command, req, false, "That item has no slot in the Compendium.");
        else if (Slots::Filled(sStore, player->GetSession()->GetAccountId()).count(item))
            Slots::Reply(player, command, req, false, "Its slot already holds one.");
        else if (Slots::PutIn(player, sStore, { item }).empty())
            Slots::Reply(player, command, req, false, "You don't have one that can be put in right now.");
        else
            Slots::Reply(player, command, req, true, "");
    }

    void HandlePutAll(Player* player, std::string_view command, std::string const& req, uint32 page, bool spares)
    {
        std::vector<uint32> items;
        for (uint32 item : sShown[player->GetGUID().GetCounter()])
            if (auto const itr = sPages.find(item); itr != sPages.end() && (!page || itr->second == page) && (!spares || player->GetItemCount(item, true) > 1))
                items.push_back(item);
        std::size_t const done = items.empty() ? 0 : Slots::PutIn(player, sStore, items).size();
        Slots::Reply(player, command, req, done != 0, done ? std::to_string(done) : "Nothing to put in.");
    }

    void HandleSources(Player* player, std::string const& req, uint32 item)
    {
        std::vector<std::string> rows;
        if (auto const itr = sSkinned.find(item); itr != sSkinned.end())
            for (auto const& [skill, s] : itr->second)
            {
                std::vector<std::pair<uint32, std::string>> common;     // the most spawned first
                for (auto const& [name, spawns] : s.creatures)
                    common.emplace_back(spawns, name);
                std::sort(common.begin(), common.end(), [](auto const& a, auto const& b) { return a.first != b.first ? a.first > b.first : a.second < b.second; });
                std::string names;
                for (std::size_t i = 0; i < common.size() && i < MAX_CREATURE_NAMES; ++i)
                    names += (names.empty() ? "" : ", ") + common[i].second;
                rows.push_back("K," + std::to_string(skill) + "," + std::to_string(common.size()) + "," + std::to_string(s.low) + "," + std::to_string(s.high) + "," + Escape(names, 150));
            }
        if (auto const itr = sDisenchanted.find(item); itr != sDisenchanted.end())
            for (auto const& [quality, levels] : itr->second)
                rows.push_back("D," + std::to_string(quality) + "," + std::to_string(levels.first) + "," + std::to_string(levels.second));
        Send(player, "CMPSR:" + req + ":" + std::to_string(rows.size()));
        if (!rows.empty())
            SendRows(player, "CMPSD:" + req, rows);
        Send(player, "CMPSE:" + req);
    }

    void HandleCompendium(Player* player, std::string_view command, std::string const& req, std::vector<std::string_view> const& args)
    {
        uint32 id = 0, spares = 0;
        if (command == "CMPI")
            HandleItems(player, req);
        else if (command == "CMPL")
            HandleSlots(player, req);
        else if (command == "CMPH")
            HandleHolders(player, req);
        else if (args.size() < 3 || !ParseUInt(args[2], id))
            SendError(player, req, "bad");
        else if (command == "CMPP")
            HandlePutIn(player, command, req, id);
        else if (command == "CMPA" && args.size() > 3 && ParseUInt(args[3], spares))
            HandlePutAll(player, command, req, id, spares != 0);
        else if (command == "CMPW")
            Slots::TakeOut(player, sStore, command, req, id);
        else if (command == "CMPS")
            HandleSources(player, req, id);
        else
            SendError(player, req, "unknown");
    }

    class JournalTofuCompendiumWorld : public WorldScript
    {
    public:
        JournalTofuCompendiumWorld() : WorldScript("JournalTofuCompendiumWorld", { WORLDHOOK_ON_STARTUP }) { }

        // After the Journal's own, which runs the source lookup, and the Professions tab's, which reads the recipes: both register first.
        void OnStartup() override
        {
            if (GetConfig().enabled)
                Build();
        }
    };
}

// Called by AddJournalTofuProfessions (JournalTofuProfessions.h).
void AddJournalTofuCompendium()
{
    // Every item that could have a slot gets its sources looked up with the collections'.
    Journal::Sources::AddProvider([](std::vector<uint32>& items, std::vector<uint32>& /*spells*/)
    {
        for (auto const& [id, item] : *sObjectMgr->GetItemTemplateStore())
            if (MaterialOf(item).page != NO_PAGE)
                items.push_back(id);
    });
    Journal::RegisterCommand("CMP", HandleCompendium, 2.0f);
    new JournalTofuCompendiumWorld();
}
