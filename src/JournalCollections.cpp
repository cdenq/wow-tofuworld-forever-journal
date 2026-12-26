/*
 * mod-forever-journal: the Mounts, Pets and Toys tabs.
 *
 * The catalog, built once at startup:
 *   mounts  spells of the Mounts skill line (777), and any other mount spell an item, a trainer
 *           or a quest teaches (class mounts, custom mounts without a skill line row)
 *   pets    spells of the Companion Pets skill line (778), and any other companion an item teaches
 *   toys    the items in mod_forever_journal_toy (retail's toy box, as far as 3.3.5 has them)
 *   consumables (Tofu, letter K) the items in mod_forever_journal_tofu_collections_consumable: food,
 *           drink, potions, elixirs, flasks, scrolls and bandages
 *   appearance (Tofu, letter A) every tabard and shirt item_template has that some source gives
 *           (test, deprecated and placeholder items left out), whatever ShowUnobtainable says
 *   Toys and appearance items are collected by putting them in their trophy slot
 *   (JournalTofuCollectTrophy.cpp).
 *
 * Where each entry comes from:
 *   V  vendors (npc_vendor and the vendor lists it references; price, honor, arena points and
 *      items, gold only when the core asks for it; vendors only spawned by a world event say so)
 *   D  creature drops, G chests, P pickpocketing, F fishing, I containers, with the chance per
 *      kill, chest, pocket, cast or container worked out like the dungeon journal's loot. Drops of
 *      a dungeon journal boss link to it. R: only through a world drop table, or mod-companion-auras'
 *      world drops (companions nothing else gives, from any creature, 1 in <chance> kills).
 *   Q  quest rewards (items, choices, reward spells), with who starts the quest
 *   A  achievement rewards (achievement_reward)
 *   C  crafted: a profession spell creates the item
 *   T  trainers (class mounts)
 *   S  mod-boss-coins' coin shop in the launcher (mod_boss_coins_shop), price in coins
 *   B  mod-black-market's broker (mod_black_market_template): up for bid some days
 *   U  mod-guild-levels' guild vendors (mod_guild_levels_reward): guild level, guild reputation
 *   N  notes from mod_forever_journal_collection_note, for what the data can't tell
 * The S, B and U tables are read when those modules are installed (the journal doesn't need them).
 * Sources nobody can reach are left out: vendors and creatures with no spawn that nothing
 * summons, quests no one hands out or the realm has disabled. Entries with no source at all
 * (promotions, test spells) are left out unless Journal.Collections.ShowUnobtainable is on.
 *
 * With mod-individual-progression each source carries the era state that opens it: Outland and
 * Northrend spots (of a creature's spawns, the most open one), the dungeon journal's tabs the
 * boss drops it on, vendor and quest conditions on mod-individual-progression's state quests,
 * and what an achievement asks for. An entry is locked while every source is; a flying mount
 * (one that only flies) is never open before Burning Crusade.
 *
 * The client knows which mounts and pets a character has (GetCompanionInfo); for toys the
 * server says which ones are in the character's bags or bank.
 *
 * Messages (see Journal.cpp for the wire format):
 *   C:<req>:<M|P|T|K|A|U|F> -> CR:<req>:<kind>:<entries>, CD rows, CE
 *       <id>,<creature>,<item>,<quality>,<flags>,<class mask>,<source bits>,<era state>,<category>
 *       id = the spell for mounts and pets, the item for toys; category (Tofu): a key of
 *       addon/Journal/CollectionTree.lua, "-" for none (mod_forever_journal_tofu_collections_category)
 *   W:<req>:<kind>:<id>   -> WR:<req>:<kind>:<id>:<sources>, WD rows (below), WE
 *   O:<req>               -> OR:<req>:<rows>, OD rows, OE              toys the account has, consumables used
 *       <item>,<state>[,<character>]   (states at HandleOwnedToys: 0 bank, 1 bags, 2 another
 *       character's, 3 used before, 4 a consumable this character used, 5 a used-up curiosity)
 *   M:<req>:S:<kind>:<id>:<source> -> M:<req>:ok:<where>               a map flag on a source
 *   T:<req>:<kind>:<id>   -> T:<req>:<coins>:<coins in bags>:<bid>:<bids>:<seconds left>
 *       coins: the account's coin wallet (-1 without a coin shop); bid: the entry's Black Market
 *       auction's current bid (its starting bid while <bids> is 0), 0 when it isn't up for bid
 *
 * WD rows, each with the source's index <i> second (for M):
 *   V,<i>,<npc>,<copper>,<honor>,<arena>,<items>,<era>,<placed>,<name>,<where>,<event>
 *   D,<i>,<creature>,<chance x100>,<instance>,<boss>,<era>,<placed>,<rare>,<name>,<where>,<variant>,<tabs>,<base>
 *   G,<i>,<object>,<chance x100>,<instance>,<boss>,<era>,<placed>,<name>,<where>,<variant>,<tabs>
 *       variant: the dungeon journal tab to open (255 = any); tabs: the difficulties it drops on
 *       ("Heroic", "25 Player"), "-" when it drops on all of them; base: the creature as spawned
 *       (a heroic or 25 player template's normal entry, which is what its kills show)
 *   P,<i>,<creature>,<chance x100>,<era>,<placed>,<name>,<where>,<base>
 *   F,<i>,<area>,<chance x100>,<era>,<zone>
 *   I,<i>,<container item>,<chance x100>
 *   R,<i>,<1 in this many kills: mod-companion-auras' world drop, 0 a world drop table>
 *   Q,<i>,<quest>,<level>,<era>,<placed>,<faction 0/1 Alliance/2 Horde>,<title>,<giver>,<where>
 *   A,<i>,<achievement>
 *   C,<i>,<spell>,<skill>,<rank>,<profession>,<recipe item>,<specialisation spell>,<era>
 *   T,<i>,<class>,<level>,<copper>,<era>,<placed>,<trainers>,<name>,<where>
 *   S,<i>,<offer>,<coins>,<era>
 *   B,<i>,<template>,<starting bid copper>,<era>,<placed>,<broker>,<where>,<seller>
 *   U,<i>,<guild level>,<guild reputation rank>,<copper>,<faction 0/1/2>,<era>,<placed>,<vendors>,<name>,<where>
 *   N,<i>,<text>
 *   +,<i>,<row kind>,<more>      more sources of that kind than were sent
 */

#include "Journal.h"
#include "JournalSources.h"
#include "JournalTofuWorld.h"
#include "JournalTofuGoalsProfessions.h"
#include "JournalTofuGoalsQuests.h"
#include "JournalTofuGoals.h"
#include "AchievementMgr.h"
#include "Config.h"
#include "CreatureData.h"
#include "DBCStores.h"
#include "DisableMgr.h"
#include "DatabaseEnv.h"
#include "GameObject.h"
#include "Item.h"
#include "ItemTemplate.h"
#include "Log.h"
#include "MapMgr.h"
#include "ObjectMgr.h"
#include "Player.h"
#include "QueryResult.h"
#include "QuestDef.h"
#include "ScriptMgr.h"
#include "Spell.h"
#include "SpellInfo.h"
#include "SpellMgr.h"
#include "StringFormat.h"
#include "Timer.h"
#include "World.h"
#include "WorldSession.h"
#include <algorithm>
#include <array>
#include <cctype>
#include <cmath>
#include <map>
#include <mutex>
#include <optional>
#include <set>
#include <tuple>
#include <unordered_map>
#include <unordered_set>

// Tofu: random and addclass bots are not recorded (T2).
#if __has_include("RandomPlayerbotMgr.h")
#include "RandomPlayerbotMgr.h"
#define TOFU_COLLECTIONS_HAS_PLAYERBOTS 1
#endif

namespace Journal::Collections
{
    namespace
    {
        enum Kind : uint8
        {
            KIND_MOUNT = 0,
            KIND_PET   = 1,
            KIND_TOY   = 2,
            // Tofu: items and spells the Tofu tabs' providers add (JournalSources.h); looked up
            // like the others, never in a catalog.
            KIND_ITEM  = 3,
            KIND_SPELL = 4,
            // Tofu: the Consumables tab (mod_forever_journal_tofu_collections_consumable).
            KIND_CONSUMABLE = 5,
            // Tofu: the Tabards and Shirts tab (C8), built from item_template at startup.
            KIND_APPEARANCE = 6,
            // Tofu (C15): the Curiosities and Trophy Fish tabs (mod_forever_journal_tofu_collections_curiosity).
            KIND_CURIOSITY = 7,
            KIND_FISH = 8,
            KIND_COUNT = 9,
        };

        // The kinds the C command sends (mounts, pets and toys, and Tofu's consumables, tabards and shirts, curiosities, and trophy fish).
        constexpr uint8 CATALOG_KINDS = 3;
        bool IsCatalogKind(uint8 kind)
        {
            return kind < CATALOG_KINDS || kind >= KIND_CONSUMABLE;
        }

        // Tofu (C8, C15): the kinds collected in trophy slots. An item is of one catalog kind at most.
        constexpr std::array<uint8, 4> TROPHY_KINDS = { KIND_TOY, KIND_APPEARANCE, KIND_CURIOSITY, KIND_FISH };

        // Tofu (C15): the category of the curiosities that are used up (tools/build_curiosities.py, addon/Journal/CollectionTree.lua).
        constexpr char const* CATEGORY_USED = "cosmetic";

        constexpr char KIND_LETTERS[KIND_COUNT] = { 'M', 'P', 'T', 'I', 'S', 'K', 'A', 'U', 'F' };

        static_assert(uint8(KIND_MOUNT) == uint8(Sources::KIND_MOUNT) && uint8(KIND_PET) == uint8(Sources::KIND_PET)
            && uint8(KIND_TOY) == uint8(Sources::KIND_TOY) && uint8(KIND_ITEM) == uint8(Sources::KIND_ITEM)
            && uint8(KIND_SPELL) == uint8(Sources::KIND_SPELL), "JournalSources.h kinds");

        // Tofu: the providers (JournalSources.h), and whether Build has run.
        std::vector<Sources::Provider>& Providers()
        {
            static std::vector<Sources::Provider> providers;
            return providers;
        }
        bool sBuilt = false;

        // The <flags> field of a catalog row.
        enum EntryFlags : uint32
        {
            ENTRY_ALLIANCE     = 0x01, // only Alliance characters can use or buy it
            ENTRY_HORDE        = 0x02,
            ENTRY_FLYING       = 0x04,
            ENTRY_CLASS        = 0x08, // a class's own (the class mask says which)
            ENTRY_UNOBTAINABLE = 0x10, // no source found (only with ShowUnobtainable)
            ENTRY_SCALING      = 0x20, // a ground mount that flies where you can fly (with ENTRY_FLYING)
            ENTRY_USED         = 0x40, // Tofu (C15): a curiosity that is used up, collected once an account's character has used it; it has no trophy slot
        };

        // The <source bits> field: which kinds of source an entry has, for the addon's filters.
        enum SourceBits : uint32
        {
            SRC_VENDOR      = 0x001,
            SRC_DROP        = 0x002, // creatures, chests, pickpocketing, world drops
            SRC_QUEST       = 0x004,
            SRC_ACHIEVEMENT = 0x008,
            SRC_CRAFTED     = 0x010,
            SRC_TRAINER     = 0x020,
            SRC_CONTAINER   = 0x040,
            SRC_FISHING     = 0x080,
            SRC_EVENT       = 0x100, // a world event's vendor
            SRC_NOTE        = 0x200,
            SRC_SHOP        = 0x400, // the coin shop
            SRC_BLACK_MARKET = 0x800,
            SRC_GUILD       = 0x1000, // guild vendors
        };

        // mod-individual-progression states (IndividualProgression.h)
        constexpr uint8 IP_TBC = 8;
        constexpr uint8 IP_SUNWELL = 12;
        constexpr uint8 IP_WOTLK = 13;
        constexpr uint32 IP_QUEST_BASE = 66000;
        constexpr uint32 IP_STATE_MAX = 18;

        constexpr uint32 RACEMASK_ALLIANCE = 1101; // Human, Dwarf, Night Elf, Gnome, Draenei
        constexpr uint32 RACEMASK_HORDE = 690;     // Orc, Undead, Tauren, Troll, Blood Elf
        constexpr uint32 CLASSMASK_ALL = 0x5FF;

        // conditions
        constexpr uint32 COND_SOURCE_QUEST_AVAILABLE = 19;
        constexpr uint32 COND_SOURCE_NPC_VENDOR = 23;
        constexpr uint32 COND_QUESTREWARDED = 8;

        // mod-boss-coins' coin (Tarnished Undermine Real), counted in the bags next to the wallet.
        constexpr uint32 ITEM_BOSS_COIN = 90410;

        // Sources of one kind sent per entry; the rest are counted in a '+' row.
        constexpr std::size_t MAX_PER_KIND = 8;

        // Spawns looked at per creature on Outland's map, where the zone decides the era.
        constexpr std::size_t MAX_ZONE_LOOKUPS = 4;

        // Mounts the core's spell_gen_mount script turns into their flying version in flying
        // zones (their own spell only has the ground aura), by spell_script_names' script name:
        // these run on the ground elsewhere...
        constexpr std::array<char const*, 5> SCALING_FLYERS = { "spell_magic_broom", "spell_headless_horseman_mount",
            "spell_big_love_rocket", "spell_invincible", "spell_celestial_steed" };
        // ...and these only fly (the script has no ground version for them).
        constexpr std::array<char const*, 3> SCRIPTED_FLYERS = { "spell_winged_steed_of_the_ebon_blade",
            "spell_blazing_hippogryph", "spell_x53_touring_rocket" };

        // Achievement criteria the era reads (AchievementCriteriaTypes).
        constexpr uint32 CRITERIA_KILL_CREATURE = 0;
        constexpr uint32 CRITERIA_WIN_BG = 1;
        constexpr uint32 CRITERIA_REACH_LEVEL = 5;
        constexpr uint32 CRITERIA_REACH_SKILL_LEVEL = 7;
        constexpr uint32 CRITERIA_COMPLETE_ACHIEVEMENT = 8;
        constexpr uint32 CRITERIA_COMPLETE_QUESTS_IN_ZONE = 11;
        constexpr uint32 CRITERIA_DEATH_AT_MAP = 16;
        constexpr uint32 CRITERIA_COMPLETE_QUEST = 27;
        constexpr uint32 CRITERIA_LEARN_SKILL_LEVEL = 40;
        constexpr uint32 CRITERIA_WIN_ARENA = 32;
        constexpr uint32 CRITERIA_PLAY_ARENA = 33;
        constexpr uint32 CRITERIA_LEARN_SPELL = 34;
        constexpr uint32 CRITERIA_OWN_ITEM = 36;
        constexpr uint32 CRITERIA_WIN_RATED_ARENA = 37;
        constexpr uint32 CRITERIA_HIGHEST_TEAM_RATING = 38;
        constexpr uint32 CRITERIA_HIGHEST_PERSONAL_RATING = 39;
        constexpr uint32 CRITERIA_LOOT_ITEM = 42;
        constexpr uint32 CRITERIA_EXPLORE_AREA = 43;
        constexpr uint32 CRITERIA_GAIN_REPUTATION = 46;
        constexpr uint32 CRITERIA_EQUIP_ITEM = 57;

        struct Spot
        {
            bool placed = false;
            uint32 map = 0;
            float x = 0.0f;
            float y = 0.0f;
            float z = 0.0f;
            uint32 zone = 0;
        };

        struct Spawn
        {
            uint32 map = 0;
            float x = 0.0f;
            float y = 0.0f;
            float z = 0.0f;
        };

        struct Source
        {
            char kind = 'N';
            uint32 id = 0;
            uint32 a = 0;          // V copper, D/G/P/F/I chance x100, Q level, C skill, T class, S coins,
                                   // B starting bid, U guild level, R 1 in this many kills (0 a loot table)
            uint32 b = 0;          // V honor, D/G instance, C rank, T level, Q faction, U reputation rank
            uint32 c = 0;          // V arena, D/G boss, T/U copper, D rare
            uint32 d = 0;          // T trainer count, U vendor count
            uint8 reqState = 0;
            uint8 variant = 255;   // D/G: the dungeon journal tab it drops on (255 = any)
            uint32 recipe = 0;     // C: the recipe item that teaches the craft
            uint32 reqSpell = 0;   // C: the specialisation the recipe asks for
            std::string items;     // V: extended cost items
            std::string name;
            std::string where;
            std::string extra;     // V: event, Q: who starts it, D/G: the tabs it drops on
            uint32 at = 0;         // T/U: the trainer or vendor whose spot is shown, Q: who starts it
            bool atObject = false; // Q: started by an object
            uint8 team = 0;        // U: 1 Alliance, 2 Horde, 0 both
            std::vector<uint32> trainers; // T/U: every trainer or vendor creature, for the nearest map flag
            Spot spot;
            float sort = 0.0f;     // higher first within a kind
        };

        struct Entry
        {
            uint8 kind = KIND_MOUNT;
            uint32 id = 0;         // the spell for mounts and pets, the item for toys
            uint32 spell = 0;
            uint32 creature = 0;
            std::vector<uint32> items; // items that teach it (mounts, pets) or the toy itself
            uint8 quality = 1;
            uint32 flags = 0;
            uint32 classMask = 0;
            uint32 sources = 0;
            uint8 reqState = 0;
            std::string category;  // Tofu: its type in the page's sidebar, empty for Miscellaneous
            std::vector<Source> list;
            std::map<char, uint32> more; // kind -> sources left out
        };

        struct Ref
        {
            uint8 kind = 0;
            std::size_t index = 0;
        };

        struct Data
        {
            std::array<std::vector<Entry>, KIND_COUNT> entries;
            std::array<std::unordered_map<uint32, std::size_t>, KIND_COUNT> byId;
            std::unordered_map<uint32, std::vector<Ref>> byItem;   // teaching item or toy -> entries
            std::unordered_map<uint32, std::vector<Ref>> bySpell;  // mount or pet spell -> entries
            // loot id -> catalog items its table can give, per loot store
            std::array<std::unordered_map<uint32, std::unordered_set<uint32>>, Loot::STORE_COUNT> lootItems;
            std::unordered_map<uint32, std::vector<std::pair<uint32, uint32>>> trainers; // spell -> (trainer id, row)
            // Every spawn of the creatures and objects a source names, for the nearest map flag.
            std::unordered_map<uint32, std::vector<Spawn>> creatureSpawns;
            std::unordered_map<uint32, std::vector<Spawn>> objectSpawns;
            // The characters tables HandleLive reads, when their modules are installed.
            bool coinWallet = false;
            bool blackMarket = false;
            uint32 hash = 0;
        };

        Data sData;

        struct TrainerRow
        {
            uint32 trainer = 0;
            uint32 cls = 0;     // class id for class trainers, 0 otherwise
            uint32 cost = 0;
            uint8 level = 0;
        };

        std::unordered_map<uint32, std::vector<TrainerRow>> sTrainerRows; // learned spell -> rows
        std::unordered_map<uint32, std::vector<uint32>> sQuestsBySpell;   // learned spell -> quests
        std::unordered_map<uint32, std::vector<uint32>> sQuestsByItem;    // item -> quests
        std::unordered_set<uint32> sQuestTaught;                          // spells a quest teaches (not just casts)
        std::unordered_map<uint32, uint32> sBaseOf;                       // difficulty entry -> base creature

        // The creature a difficulty entry (a heroic or 25 player boss) is a version of; only the
        // base creature has spawns.
        uint32 BaseOf(uint32 entry)
        {
            auto itr = sBaseOf.find(entry);
            return itr != sBaseOf.end() ? itr->second : entry;
        }

        // ---- helpers ----------------------------------------------------------------------------

        uint32 Fnv(uint32 h, uint32 v)
        {
            for (int i = 0; i < 4; ++i)
            {
                h ^= (v >> (i * 8)) & 0xFF;
                h *= 16777619u;
            }
            return h;
        }

        std::string IdList(std::vector<uint32> const& ids, std::size_t from, std::size_t count)
        {
            std::string list;
            for (std::size_t i = from; i < std::min(ids.size(), from + count); ++i)
            {
                if (!list.empty())
                    list += ',';
                list += std::to_string(ids[i]);
            }
            return list;
        }

        // Runs a query once per 500 ids: "{}" in the text takes the id list.
        template <class Fn>
        void QueryIn(std::string_view text, std::vector<uint32> const& ids, Fn&& onRow)
        {
            for (std::size_t i = 0; i < ids.size(); i += 500)
            {
                std::string query = Acore::StringFormat(text, IdList(ids, i, 500));
                if (QueryResult result = WorldDatabase.Query(query))
                    do
                    {
                        onRow(result->Fetch());
                    } while (result->NextRow());
            }
        }

        template <class Set>
        std::vector<uint32> Sorted(Set const& set)
        {
            std::vector<uint32> out(set.begin(), set.end());
            std::sort(out.begin(), out.end());
            return out;
        }

        // The spell a spell teaches when cast (the "learn" spells items and trainers use), or 0.
        uint32 LearnedBy(SpellInfo const* spell)
        {
            if (!spell)
                return 0;
            for (SpellEffectInfo const& eff : spell->Effects)
                if (eff.Effect == SPELL_EFFECT_LEARN_SPELL && eff.TriggerSpell)
                    return eff.TriggerSpell;
            return 0;
        }

        // A spell that puts you on a mount: the creature it shows, flying or not.
        bool IsMountSpell(SpellInfo const* spell, uint32& creature, bool& flying)
        {
            if (!spell)
                return false;
            bool mount = false;
            for (SpellEffectInfo const& eff : spell->Effects)
            {
                if (eff.Effect != SPELL_EFFECT_APPLY_AURA)
                    continue;
                if (eff.ApplyAuraName == SPELL_AURA_MOUNTED)
                {
                    mount = true;
                    if (eff.MiscValue > 0)
                        creature = uint32(eff.MiscValue);
                }
                else if (eff.ApplyAuraName == SPELL_AURA_MOD_INCREASE_MOUNTED_FLIGHT_SPEED || eff.ApplyAuraName == SPELL_AURA_FLY)
                    flying = true;
            }
            return mount;
        }

        // A spell that summons a companion (a mini pet): the creature.
        bool IsCompanionSpell(SpellInfo const* spell, uint32& creature)
        {
            if (!spell)
                return false;
            for (SpellEffectInfo const& eff : spell->Effects)
            {
                if (eff.Effect != SPELL_EFFECT_SUMMON || eff.MiscValue <= 0)
                    continue;
                SummonPropertiesEntry const* props = sSummonPropertiesStore.LookupEntry(uint32(eff.MiscValueB));
                if (props && props->Type == SUMMON_TYPE_MINIPET)
                {
                    creature = uint32(eff.MiscValue);
                    return true;
                }
            }
            return false;
        }

        Entry* Find(uint8 kind, uint32 id)
        {
            auto itr = sData.byId[kind].find(id);
            return itr != sData.byId[kind].end() ? &sData.entries[kind][itr->second] : nullptr;
        }

        Entry* Get(Ref const& ref)
        {
            return &sData.entries[ref.kind][ref.index];
        }

        // Adds a mount or pet for a spell, or finds the one there is.
        Entry* AddSpellEntry(uint32 spellId)
        {
            SpellInfo const* spell = sSpellMgr->GetSpellInfo(spellId);
            if (!spell)
                return nullptr;
            uint32 creature = 0;
            bool flying = false;
            uint8 kind;
            if (IsMountSpell(spell, creature, flying))
                kind = KIND_MOUNT;
            else if (IsCompanionSpell(spell, creature))
                kind = KIND_PET;
            else
                return nullptr;

            if (Entry* existing = Find(kind, spellId))
                return existing;

            Entry e;
            e.kind = kind;
            e.id = spellId;
            e.spell = spellId;
            e.creature = creature;
            if (flying)
                e.flags |= ENTRY_FLYING;
            sData.byId[kind][spellId] = sData.entries[kind].size();
            sData.bySpell[spellId].push_back({ kind, sData.entries[kind].size() });
            sData.entries[kind].push_back(std::move(e));
            return &sData.entries[kind].back();
        }

        void LinkItem(Entry& e, uint8 kind, std::size_t index, uint32 item)
        {
            if (std::find(e.items.begin(), e.items.end(), item) != e.items.end())
                return;
            e.items.push_back(item);
            sData.byItem[item].push_back({ kind, index });
        }

        // ---- the catalog ------------------------------------------------------------------------

        void ReadTrainers()
        {
            std::unordered_map<uint32, uint32> trainerClass;
            if (QueryResult result = WorldDatabase.Query("SELECT CAST(Id AS UNSIGNED), CAST(Type AS UNSIGNED), "
                "CAST(Requirement AS UNSIGNED) FROM trainer"))
                do
                {
                    Field* f = result->Fetch();
                    // Type 0 = class trainer, its requirement the class.
                    trainerClass[uint32(f[0].Get<uint64>())] = f[1].Get<uint64>() == 0 ? uint32(f[2].Get<uint64>()) : 0;
                } while (result->NextRow());

            if (QueryResult result = WorldDatabase.Query("SELECT CAST(TrainerId AS UNSIGNED), CAST(SpellId AS UNSIGNED), "
                "CAST(MoneyCost AS UNSIGNED), CAST(ReqLevel AS UNSIGNED) FROM trainer_spell"))
                do
                {
                    Field* f = result->Fetch();
                    uint32 spellId = uint32(f[1].Get<uint64>());
                    SpellInfo const* spell = sSpellMgr->GetSpellInfo(spellId);
                    if (!spell)
                        continue;
                    TrainerRow row;
                    row.trainer = uint32(f[0].Get<uint64>());
                    row.cls = trainerClass.count(row.trainer) ? trainerClass[row.trainer] : 0;
                    row.cost = uint32(f[2].Get<uint64>());
                    row.level = uint8(f[3].Get<uint64>());
                    uint32 learned = LearnedBy(spell);
                    sTrainerRows[learned ? learned : spellId].push_back(row);
                } while (result->NextRow());
        }

        void ReadQuestRewards()
        {
            for (auto const& [id, quest] : sObjectMgr->GetQuestTemplates())
            {
                for (uint32 spellId : { quest->GetRewSpell(), uint32(std::max<int32>(0, quest->GetRewSpellCast())) })
                {
                    if (!spellId)
                        continue;
                    uint32 learned = LearnedBy(sSpellMgr->GetSpellInfo(spellId));
                    sQuestsBySpell[learned ? learned : spellId].push_back(id);
                    if (learned)
                        sQuestTaught.insert(learned);
                }
                for (uint32 item : quest->RewardItemId)
                    if (item)
                        sQuestsByItem[item].push_back(id);
                for (uint32 item : quest->RewardChoiceItemId)
                    if (item)
                        sQuestsByItem[item].push_back(id);
            }
        }

        // Tofu: the items and spells the providers add (JournalSources.h). A spell that is a mount
        // or a companion joins the mounts or pets instead.
        void AddProvided(std::vector<uint32> const& items, std::vector<uint32> const& spells)
        {
            for (uint32 itemId : items)
            {
                if (!sObjectMgr->GetItemTemplate(itemId) || Find(KIND_ITEM, itemId))
                    continue;
                Entry e;
                e.kind = KIND_ITEM;
                e.id = itemId;
                std::size_t index = sData.entries[KIND_ITEM].size();
                sData.byId[KIND_ITEM][itemId] = index;
                sData.entries[KIND_ITEM].push_back(std::move(e));
                LinkItem(sData.entries[KIND_ITEM][index], KIND_ITEM, index, itemId);
            }
            for (uint32 spellId : spells)
            {
                if (!sSpellMgr->GetSpellInfo(spellId) || AddSpellEntry(spellId) || Find(KIND_SPELL, spellId))
                    continue;
                Entry e;
                e.kind = KIND_SPELL;
                e.id = spellId;
                e.spell = spellId;
                sData.byId[KIND_SPELL][spellId] = sData.entries[KIND_SPELL].size();
                sData.bySpell[spellId].push_back({ KIND_SPELL, sData.entries[KIND_SPELL].size() });
                sData.entries[KIND_SPELL].push_back(std::move(e));
            }
        }

        void BuildCatalog(std::vector<uint32> const& providedItems, std::vector<uint32> const& providedSpells)
        {
            AddProvided(providedItems, providedSpells);

            // The skill lines first: their spells are the mounts and pets, whatever teaches them.
            for (uint32 i = 0; i < sSkillLineAbilityStore.GetNumRows(); ++i)
            {
                SkillLineAbilityEntry const* sla = sSkillLineAbilityStore.LookupEntry(i);
                if (!sla || (sla->SkillLine != SKILL_MOUNTS && sla->SkillLine != SKILL_COMPANIONS))
                    continue;
                AddSpellEntry(sla->Spell);
            }

            // Items that teach a mount or a pet: the spell_2 "learn" trigger, or a use spell that
            // teaches one. Custom mounts and pets without a skill line row join here.
            for (auto const& [itemId, proto] : *sObjectMgr->GetItemTemplateStore())
            {
                for (auto const& s : proto.Spells)
                {
                    if (s.SpellId <= 0)
                        continue;
                    uint32 taught = 0;
                    if (s.SpellTrigger == ITEM_SPELLTRIGGER_LEARN_SPELL_ID)
                        taught = uint32(s.SpellId);
                    else if (s.SpellTrigger == ITEM_SPELLTRIGGER_ON_USE)
                        taught = LearnedBy(sSpellMgr->GetSpellInfo(uint32(s.SpellId)));
                    if (!taught)
                        continue;
                    Entry* e = AddSpellEntry(taught);
                    if (!e)
                        e = Find(KIND_SPELL, taught); // Tofu: a provided spell (a recipe's)
                    if (!e)
                        continue;
                    LinkItem(*e, e->kind, sData.byId[e->kind][e->id], itemId);
                }
            }

            // Mounts trainers teach (paladins', warlocks') and quests give (death knights').
            for (auto const& [spellId, rows] : sTrainerRows)
            {
                uint32 creature = 0;
                bool flying = false;
                if (IsMountSpell(sSpellMgr->GetSpellInfo(spellId), creature, flying))
                    AddSpellEntry(spellId);
            }
            // Only mounts a quest teaches: a quest that casts a summon (Nether Ray Desummoner) or
            // a mount aura on you gives no companion of its own, and pets come from their skill
            // line or an item.
            for (uint32 spellId : sQuestTaught)
            {
                uint32 creature = 0;
                bool flying = false;
                if (IsMountSpell(sSpellMgr->GetSpellInfo(spellId), creature, flying))
                    AddSpellEntry(spellId);
            }

            // Mounts the core's spell_gen_mount script turns into flying mounts where you can fly.
            auto markScripted = [](auto const& scripts, uint32 flags)
            {
                std::string names;
                for (char const* name : scripts)
                    names += std::string(names.empty() ? "'" : ",'") + name + "'";
                if (QueryResult result = WorldDatabase.Query("SELECT CAST(spell_id AS SIGNED) FROM spell_script_names "
                    "WHERE ScriptName IN ({})", names))
                    do
                    {
                        int64 spellId = result->Fetch()[0].Get<int64>();
                        if (spellId > 0)
                            if (Entry* e = Find(KIND_MOUNT, uint32(spellId)))
                                e->flags |= flags;
                    } while (result->NextRow());
            };
            markScripted(SCALING_FLYERS, ENTRY_FLYING | ENTRY_SCALING);
            markScripted(SCRIPTED_FLYERS, ENTRY_FLYING);

            // Race and class limits of the skill line, for mounts and pets no item teaches
            // (paladins' Thalassian Charger is for blood elves only).
            // A spell with several rows is open to every row's races and classes; a row without
            // a mask opens it to all.
            std::unordered_map<uint32, std::pair<uint32, uint32>> lineLimits; // spell -> (races, classes)
            for (uint32 i = 0; i < sSkillLineAbilityStore.GetNumRows(); ++i)
                if (SkillLineAbilityEntry const* sla = sSkillLineAbilityStore.LookupEntry(i))
                {
                    if (sla->SkillLine != SKILL_MOUNTS && sla->SkillLine != SKILL_COMPANIONS)
                        continue;
                    auto [itr, added] = lineLimits.try_emplace(sla->Spell, sla->RaceMask, sla->ClassMask);
                    if (added)
                        continue;
                    auto& [races, classes] = itr->second;
                    races = (races && sla->RaceMask) ? (races | sla->RaceMask) : 0;
                    classes = (classes && sla->ClassMask) ? (classes | sla->ClassMask) : 0;
                }

            // Tofu (C15): what is on the Curiosities and Trophy Fish pages (and the few toys that belong with the tabards and shirts), read first: the other lists leave these items out.
            if (QueryResult result = WorldDatabase.Query("SELECT ItemID, Page, Category FROM mod_forever_journal_tofu_collections_curiosity ORDER BY ItemID"))
                do
                {
                    Field* f = result->Fetch();
                    uint32 const itemId = f[0].Get<uint32>();
                    std::string const page = f[1].Get<std::string>();
                    uint8 const kind = page == "F" ? KIND_FISH : page == "A" ? KIND_APPEARANCE : KIND_CURIOSITY;
                    ItemTemplate const* proto = sObjectMgr->GetItemTemplate(itemId);
                    if (!proto || Find(kind, itemId))
                        continue;
                    Entry e;
                    e.kind = kind;
                    e.id = itemId;
                    e.category = f[2].Get<std::string>();
                    if (kind == KIND_CURIOSITY && e.category == CATEGORY_USED)
                        e.flags |= ENTRY_USED;
                    for (auto const& s : proto->Spells)
                        if (s.SpellId > 0 && s.SpellTrigger == ITEM_SPELLTRIGGER_ON_USE)
                        {
                            e.spell = uint32(s.SpellId);
                            break;
                        }
                    std::size_t index = sData.entries[kind].size();
                    sData.byId[kind][itemId] = index;
                    sData.entries[kind].push_back(std::move(e));
                    LinkItem(sData.entries[kind][index], kind, index, itemId);
                } while (result->NextRow());
            else
                LOG_ERROR("server.loading", "mod-forever-journal: mod_forever_journal_tofu_collections_curiosity is empty or missing; the Curiosities and Trophy Fish pages are empty");
            auto listed = [](uint32 itemId) { return Find(KIND_CURIOSITY, itemId) || Find(KIND_FISH, itemId) || Find(KIND_APPEARANCE, itemId); };

            // Toys, and (Tofu) the consumables: one item each, read from their table.
            auto loadItems = [&listed](char const* query, uint8 kind)
            {
                QueryResult result = WorldDatabase.Query(query);
                if (!result)
                    return;
                do
                {
                    uint32 itemId = result->Fetch()[0].Get<uint32>();
                    ItemTemplate const* proto = sObjectMgr->GetItemTemplate(itemId);
                    if (!proto || Find(kind, itemId) || listed(itemId))
                        continue;
                    Entry e;
                    e.kind = kind;
                    e.id = itemId;
                    for (auto const& s : proto->Spells)
                        if (s.SpellId > 0 && s.SpellTrigger == ITEM_SPELLTRIGGER_ON_USE)
                        {
                            e.spell = uint32(s.SpellId);
                            break;
                        }
                    std::size_t index = sData.entries[kind].size();
                    sData.byId[kind][itemId] = index;
                    sData.entries[kind].push_back(std::move(e));
                    LinkItem(sData.entries[kind][index], kind, index, itemId);
                } while (result->NextRow());
            };
            loadItems("SELECT ItemID FROM mod_forever_journal_toy ORDER BY ItemID", KIND_TOY);
            loadItems("SELECT ItemID FROM mod_forever_journal_tofu_collections_consumable ORDER BY ItemID", KIND_CONSUMABLE);

            // Tofu (C8): every tabard and shirt, except test, deprecated and placeholder items and
            // the ones on another page. Those nothing gives are dropped in Build.
            for (auto const& [itemId, proto] : *sObjectMgr->GetItemTemplateStore())
            {
                if (proto.InventoryType != INVTYPE_TABARD && proto.InventoryType != INVTYPE_BODY)
                    continue;
                if (proto.HasFlag(ITEM_FLAG_DEPRECATED) || Find(KIND_TOY, itemId) || Find(KIND_CONSUMABLE, itemId) || listed(itemId))
                    continue;
                std::string lower = proto.Name1;
                std::transform(lower.begin(), lower.end(), lower.begin(), [](unsigned char c) { return char(std::tolower(c)); });
                bool junk = lower.empty() || lower.rfind("zz", 0) == 0 || lower.rfind("old ", 0) == 0 || lower.rfind("monster -", 0) == 0;
                for (char const* word : { "test", "deprecated", "unused", "[ph]", "dnd", "qa ", "(old)" })
                    if (lower.find(word) != std::string::npos)
                        junk = true;
                if (junk)
                    continue;
                Entry e;
                e.kind = KIND_APPEARANCE;
                e.id = itemId;
                std::size_t index = sData.entries[KIND_APPEARANCE].size();
                sData.byId[KIND_APPEARANCE][itemId] = index;
                sData.entries[KIND_APPEARANCE].push_back(std::move(e));
                LinkItem(sData.entries[KIND_APPEARANCE][index], KIND_APPEARANCE, index, itemId);
            }

            // Item details: quality, faction and class.
            for (uint8 kind = 0; kind < KIND_COUNT; ++kind)
                for (Entry& e : sData.entries[kind])
                {
                    uint32 races = 0;
                    uint32 classes = 0;
                    bool anyRace = e.items.empty();
                    bool anyClass = e.items.empty();
                    uint8 quality = 0;
                    for (uint32 itemId : e.items)
                    {
                        ItemTemplate const* proto = sObjectMgr->GetItemTemplate(itemId);
                        if (!proto)
                            continue;
                        quality = std::max<uint8>(quality, uint8(proto->Quality));
                        uint32 r = proto->AllowableRace & (RACEMASK_ALLIANCE | RACEMASK_HORDE);
                        if (proto->HasFlag2(ITEM_FLAG2_FACTION_ALLIANCE))
                            r &= RACEMASK_ALLIANCE;
                        else if (proto->HasFlag2(ITEM_FLAG2_FACTION_HORDE))
                            r &= RACEMASK_HORDE;
                        if (!r || r == (RACEMASK_ALLIANCE | RACEMASK_HORDE))
                            anyRace = true;
                        races |= r;
                        uint32 c = proto->AllowableClass & CLASSMASK_ALL;
                        if (!c || c == CLASSMASK_ALL)
                            anyClass = true;
                        classes |= c;
                    }
                    if (e.items.empty())
                        if (auto limits = lineLimits.find(e.spell); limits != lineLimits.end())
                        {
                            uint32 r = limits->second.first & (RACEMASK_ALLIANCE | RACEMASK_HORDE);
                            if (r && r != (RACEMASK_ALLIANCE | RACEMASK_HORDE))
                            {
                                anyRace = false;
                                races = r;
                            }
                            uint32 c = limits->second.second & CLASSMASK_ALL;
                            if (c && c != CLASSMASK_ALL)
                            {
                                anyClass = false;
                                classes = c;
                            }
                        }
                    e.quality = std::max<uint8>(1, quality);
                    if (!anyRace)
                    {
                        if (!(races & RACEMASK_HORDE))
                            e.flags |= ENTRY_ALLIANCE;
                        else if (!(races & RACEMASK_ALLIANCE))
                            e.flags |= ENTRY_HORDE;
                    }
                    if (!anyClass && classes)
                    {
                        e.flags |= ENTRY_CLASS;
                        e.classMask = classes;
                    }
                }
        }

        // Tofu: the category of each entry, for the page's sidebar.
        void ReadCategories()
        {
            QueryResult result = WorldDatabase.Query("SELECT Kind, ID, Category FROM mod_forever_journal_tofu_collections_category");
            if (!result)
            {
                LOG_ERROR("server.loading", "mod-forever-journal: mod_forever_journal_tofu_collections_category is empty or missing; the Collections pages list everything under Miscellaneous");
                return;
            }
            do
            {
                Field* f = result->Fetch();
                std::string const letter = f[0].Get<std::string>();
                for (uint8 kind = 0; kind < KIND_COUNT; ++kind)
                    if (IsCatalogKind(kind) && letter.size() == 1 && letter[0] == KIND_LETTERS[kind])
                        if (Entry* e = Find(kind, f[1].Get<uint32>()))
                            e->category = f[2].Get<std::string>();
            } while (result->NextRow());
        }

        // ---- loot ids that can give catalog items -----------------------------------------------

        void FindLoot(Loot::LootIds& lootIds)
        {
            std::vector<uint32> items;
            for (auto const& [item, refs] : sData.byItem)
                items.push_back(item);
            std::sort(items.begin(), items.end());
            if (items.empty())
                return;

            // References that reach a catalog item, and which items, all the way up.
            std::unordered_map<uint32, std::unordered_set<uint32>> refItems;
            QueryIn("SELECT CAST(Entry AS UNSIGNED), CAST(Item AS UNSIGNED) FROM reference_loot_template "
                "WHERE Reference = 0 AND Item IN ({})", items, [&](Field* f)
            {
                refItems[uint32(f[0].Get<uint64>())].insert(uint32(f[1].Get<uint64>()));
            });
            std::vector<uint32> frontier = Sorted(std::unordered_set<uint32>([&]
            {
                std::unordered_set<uint32> s;
                for (auto const& [ref, set] : refItems)
                    s.insert(ref);
                return s;
            }()));
            // The reference links of every table, read once each: an IN list on Reference can't
            // use an index, so asking per chunk of ids would scan the table again every time.
            auto readLinks = [](char const* table)
            {
                std::unordered_map<uint32, std::vector<uint32>> parents; // referenced table -> tables using it
                if (QueryResult result = WorldDatabase.Query("SELECT CAST(Entry AS UNSIGNED), CAST(ABS(Reference) AS UNSIGNED) "
                    "FROM {} WHERE Reference <> 0", table))
                    do
                    {
                        Field* f = result->Fetch();
                        parents[uint32(f[1].Get<uint64>())].push_back(uint32(f[0].Get<uint64>()));
                    } while (result->NextRow());
                return parents;
            };
            std::unordered_map<uint32, std::vector<uint32>> refParents = readLinks("reference_loot_template");
            for (uint32 depth = 0; depth < 6 && !frontier.empty(); ++depth)
            {
                std::unordered_set<uint32> next;
                for (uint32 child : frontier)
                {
                    auto users = refParents.find(child);
                    if (users == refParents.end())
                        continue;
                    for (uint32 parent : users->second)
                    {
                        if (parent == child)
                            continue;
                        auto& set = refItems[parent];
                        std::size_t before = set.size();
                        set.insert(refItems[child].begin(), refItems[child].end());
                        if (set.size() != before)
                            next.insert(parent);
                    }
                }
                frontier = Sorted(next);
            }
            static char const* const TABLES[Loot::STORE_COUNT] = { "creature_loot_template", "gameobject_loot_template",
                "item_loot_template", "fishing_loot_template", "pickpocketing_loot_template" };
            for (std::size_t store = 0; store < Loot::STORE_COUNT; ++store)
            {
                auto& found = sData.lootItems[store];
                QueryIn(Acore::StringFormat("SELECT CAST(Entry AS UNSIGNED), CAST(Item AS UNSIGNED) FROM {} "
                    "WHERE Reference = 0 AND Item IN ({{}})", TABLES[store]), items, [&](Field* f)
                {
                    found[uint32(f[0].Get<uint64>())].insert(uint32(f[1].Get<uint64>()));
                });
                for (auto const& [ref, users] : readLinks(TABLES[store]))
                {
                    auto set = refItems.find(ref);
                    if (set == refItems.end())
                        continue;
                    for (uint32 loot : users)
                        found[loot].insert(set->second.begin(), set->second.end());
                }
                std::unordered_set<uint32> have(lootIds[store].begin(), lootIds[store].end());
                for (auto const& [loot, set] : found)
                    if (have.insert(loot).second)
                        lootIds[store].push_back(loot);
            }
        }

        // ---- places and eras --------------------------------------------------------------------

        uint8 WorldEra(uint32 map, uint32 zone)
        {
            Config const& config = GetConfig();
            if (!config.progressionEnabled || !config.eraLocks)
                return 0;
            if (map == 530)
            {
                switch (zone)
                {
                    case 3430: case 3433: case 3487:  // Eversong Woods, Ghostlands, Silvermoon
                    case 3524: case 3525: case 3557:  // Azuremyst Isle, Bloodmyst Isle, the Exodar
                        return 0;
                    case 4080:                        // Isle of Quel'Danas
                        return IP_SUNWELL;
                    default:
                        return IP_TBC;
                }
            }
            if (map == 571 || map == 609)             // Northrend, Ebon Hold
                return IP_WOTLK;
            Index::Place place;
            if (Index::FindInstanceOnMap(map, place))
                return place.reqState;
            return 0;
        }

        // The zone a spot on an open map is in; 0 in instances. A first start may load terrain
        // here, before the world loop runs: keep the freeze detector from taking it for a hang.
        uint32 ZoneAt(uint32 map, float x, float y, float z)
        {
            static uint32 computed = 0;
            MapEntry const* entry = sMapStore.LookupEntry(map);
            if (!entry || entry->Instanceable())
                return 0;
            uint32 zone = 0;
            uint32 area = 0;
            sMapMgr->GetZoneAndAreaId(PHASEMASK_NORMAL, zone, area, map, x, y, z);
            if (++computed % 50 == 0)
                ++World::m_worldLoopCounter;
            return zone;
        }

        // Where each wanted creature or object stands: of all its spawns, the one in the most
        // open era (a Darkmoon Faire vendor in Elwynn rather than Terokkar), placed in its zone.
        // Every spawn is kept for the map flag, which picks the nearest.
        class Spots
        {
        public:
            void WantCreature(uint32 entry) { _creatures.emplace(entry, Spot()); }
            void WantObject(uint32 entry) { _objects.emplace(entry, Spot()); }

            void Resolve()
            {
                for (auto const& [spawnId, data] : sObjectMgr->GetAllCreatureData())
                    if (_creatures.count(data.id))
                        sData.creatureSpawns[data.id].push_back({ data.mapid, data.posX, data.posY, data.posZ });
                for (auto const& [spawnId, data] : sObjectMgr->GetAllGOData())
                    if (_objects.count(data.id))
                        sData.objectSpawns[data.id].push_back({ data.mapid, data.posX, data.posY, data.posZ });
                Choose(_creatures, sData.creatureSpawns);
                Choose(_objects, sData.objectSpawns);
            }

            Spot const& Creature(uint32 entry) const { return Lookup(_creatures, entry); }
            Spot const& Object(uint32 entry) const { return Lookup(_objects, entry); }

        private:
            static void Choose(std::unordered_map<uint32, Spot>& wanted, std::unordered_map<uint32, std::vector<Spawn>> const& spawns)
            {
                for (auto& [entry, spot] : wanted)
                {
                    auto itr = spawns.find(entry);
                    if (itr == spawns.end() || itr->second.empty())
                        continue;
                    uint8 bestEra = 255;
                    std::size_t lookups = 0;
                    for (Spawn const& s : itr->second)
                    {
                        // Only Outland needs the zone to tell the era; elsewhere the map does.
                        uint32 zone = 0;
                        if (s.map == 530)
                        {
                            if (lookups >= MAX_ZONE_LOOKUPS)
                                continue;
                            ++lookups;
                            zone = ZoneAt(s.map, s.x, s.y, s.z);
                        }
                        uint8 era = WorldEra(s.map, zone);
                        if (era < bestEra)
                        {
                            bestEra = era;
                            spot = { true, s.map, s.x, s.y, s.z, zone };
                        }
                        if (era == 0)
                            break;
                    }
                    if (spot.placed && !spot.zone && spot.map != 530)
                        spot.zone = ZoneAt(spot.map, spot.x, spot.y, spot.z);
                }
            }

            static Spot const& Lookup(std::unordered_map<uint32, Spot> const& set, uint32 entry)
            {
                static Spot const none;
                auto itr = set.find(entry);
                return itr != set.end() ? itr->second : none;
            }

            std::unordered_map<uint32, Spot> _creatures;
            std::unordered_map<uint32, Spot> _objects;
        };

        // A spot's zone name, or its instance's, or its map's.
        std::string PlaceName(Spot const& spot)
        {
            if (!spot.placed)
                return "";
            if (spot.zone)
                return Index::AreaName(spot.zone);
            Index::Place place;
            if (Index::FindInstanceOnMap(spot.map, place))
                return place.name;
            return Index::MapName(spot.map);
        }

        uint8 SpotEra(Spot const& spot)
        {
            return spot.placed ? WorldEra(spot.map, spot.zone) : 0;
        }

        // Highest mod-individual-progression state quest a condition group asks for, per
        // (source group, source entry).
        std::map<std::pair<uint32, uint32>, uint8> ReadEraConditions(uint32 sourceType)
        {
            std::map<std::pair<uint32, uint32>, uint8> out;
            if (!GetConfig().progressionEnabled || !GetConfig().eraLocks)
                return out;
            if (QueryResult result = WorldDatabase.Query("SELECT CAST(SourceGroup AS UNSIGNED), CAST(SourceEntry AS SIGNED), "
                "CAST(ConditionValue1 AS UNSIGNED) FROM conditions "
                "WHERE SourceTypeOrReferenceId = {} AND ConditionTypeOrReference = {} AND NegativeCondition = 0 "
                "AND ConditionValue1 BETWEEN {} AND {}", sourceType, COND_QUESTREWARDED, IP_QUEST_BASE + 1, IP_QUEST_BASE + IP_STATE_MAX))
                do
                {
                    Field* f = result->Fetch();
                    auto key = std::make_pair(uint32(f[0].Get<uint64>()), uint32(f[1].Get<int64>()));
                    uint8 state = uint8(f[2].Get<uint64>() - IP_QUEST_BASE);
                    out[key] = std::max(out[key], state);
                } while (result->NextRow());
            return out;
        }

        // ---- sources ----------------------------------------------------------------------------

        std::string CreatureName(uint32 entry)
        {
            CreatureTemplate const* t = sObjectMgr->GetCreatureTemplate(entry);
            return t ? t->Name : std::string();
        }

        void AddSource(Ref const& ref, Source source)
        {
            Get(ref)->list.push_back(std::move(source));
        }

        void AddSourceForItem(uint32 item, Source const& source)
        {
            auto itr = sData.byItem.find(item);
            if (itr == sData.byItem.end())
                return;
            for (Ref const& ref : itr->second)
                AddSource(ref, source);
        }

        void BuildVendors(Spots& spots, std::vector<std::pair<uint32, Source>>& pending)
        {
            std::vector<uint32> items;
            for (auto const& [item, refs] : sData.byItem)
                items.push_back(item);
            std::sort(items.begin(), items.end());

            // Vendor lists other vendors reference (npc_vendor rows with a negative item).
            std::unordered_map<uint32, std::vector<uint32>> users;
            if (QueryResult result = WorldDatabase.Query("SELECT CAST(entry AS UNSIGNED), CAST(-item AS UNSIGNED) FROM npc_vendor WHERE item < 0"))
                do
                {
                    Field* f = result->Fetch();
                    users[uint32(f[1].Get<uint64>())].push_back(uint32(f[0].Get<uint64>()));
                } while (result->NextRow());

            auto eras = ReadEraConditions(COND_SOURCE_NPC_VENDOR);

            struct Sale { uint32 vendor; uint32 item; uint32 extendedCost; };
            std::vector<Sale> sales;
            QueryIn("SELECT CAST(entry AS UNSIGNED), CAST(item AS UNSIGNED), CAST(ExtendedCost AS UNSIGNED) FROM npc_vendor "
                "WHERE item IN ({})", items, [&](Field* f)
            {
                uint32 list = uint32(f[0].Get<uint64>());
                uint32 item = uint32(f[1].Get<uint64>());
                uint32 cost = uint32(f[2].Get<uint64>());
                std::vector<uint32> vendors = { list };
                std::unordered_set<uint32> seen = { list };
                for (std::size_t i = 0; i < vendors.size() && i < 64; ++i)
                    if (auto itr = users.find(vendors[i]); itr != users.end())
                        for (uint32 v : itr->second)
                            if (seen.insert(v).second)
                                vendors.push_back(v);
                for (uint32 v : vendors)
                    if (sObjectMgr->GetCreatureTemplate(v))
                        sales.push_back({ v, item, cost });
            });

            // Vendors only spawned by a world event.
            std::unordered_set<uint32> vendorSet;
            for (Sale const& s : sales)
                vendorSet.insert(s.vendor);
            std::vector<uint32> vendors = Sorted(vendorSet);
            std::unordered_map<uint32, std::string> eventNames;
            if (QueryResult result = WorldDatabase.Query("SELECT CAST(eventEntry AS UNSIGNED), description FROM game_event"))
                do
                {
                    Field* f = result->Fetch();
                    eventNames[uint32(f[0].Get<uint64>())] = f[1].Get<std::string>();
                } while (result->NextRow());
            std::unordered_map<uint32, std::pair<uint32, uint32>> spawnCounts; // vendor -> (spawns, event spawns)
            std::unordered_map<uint32, uint32> vendorEvent;
            QueryIn("SELECT CAST(c.id AS UNSIGNED), COUNT(*), CAST(COALESCE(SUM(e.eventEntry > 0), 0) AS UNSIGNED), "
                "CAST(COALESCE(MAX(GREATEST(e.eventEntry, 0)), 0) AS UNSIGNED) "
                "FROM creature c LEFT JOIN game_event_creature e ON e.guid = c.guid WHERE c.id IN ({}) GROUP BY c.id",
                vendors, [&](Field* f)
            {
                uint64 all = f[1].Get<uint64>();
                uint64 onEvent = f[2].Get<uint64>();
                uint64 eventId = f[3].Get<uint64>();
                if (all > 0 && onEvent >= all && eventId)
                    vendorEvent[uint32(f[0].Get<uint64>())] = uint32(eventId);
            });

            for (Sale const& s : sales)
            {
                spots.WantCreature(s.vendor);
                Source src;
                src.kind = 'V';
                src.id = s.vendor;
                // Gold only when the core asks for it (VendorItem::IsGoldRequired): an item with an
                // extended cost is bought with that alone unless it is flagged to take gold too.
                if (ItemTemplate const* proto = sObjectMgr->GetItemTemplate(s.item))
                    if (!s.extendedCost || proto->HasFlag2(ITEM_FLAG2_DONT_IGNORE_BUY_PRICE))
                        src.a = uint32(std::max<int32>(0, proto->BuyPrice));
                if (ItemExtendedCostEntry const* cost = s.extendedCost ? sItemExtendedCostStore.LookupEntry(s.extendedCost) : nullptr)
                {
                    src.b = cost->reqhonorpoints;
                    src.c = cost->reqarenapoints;
                    src.items = Index::ItemList(cost->reqitem, cost->reqitemcount, MAX_ITEM_EXTENDED_COST_REQUIREMENTS);
                }
                src.name = CreatureName(s.vendor);
                if (auto itr = vendorEvent.find(s.vendor); itr != vendorEvent.end())
                    if (auto name = eventNames.find(itr->second); name != eventNames.end())
                        src.extra = name->second;
                if (auto itr = eras.find({ s.vendor, s.item }); itr != eras.end())
                    src.reqState = itr->second;
                src.sort = -float(src.a);
                pending.emplace_back(s.item, std::move(src));
            }
        }

        // Every catalog item a loot id's table gives, with its chance.
        template <class Fn>
        void ForEachDrop(Loot::Store store, uint32 lootId, Fn&& fn)
        {
            auto const& wanted = sData.lootItems[std::size_t(store)];
            auto itr = wanted.find(lootId);
            if (itr == wanted.end())
                return;
            std::unordered_set<uint32> left = itr->second;
            for (Loot::Drop const& d : Loot::For(store, lootId))
                if (left.erase(d.item))
                    fn(d.item, d.chance);
            // Reached only through a world drop table, which the loot leaves out.
            for (uint32 item : left)
                fn(item, -1.0f);
        }

        void BuildDrops(Spots& spots, std::vector<std::pair<uint32, Source>>& pending, std::unordered_set<uint32>& worldDrops)
        {
            auto chanceOf = [](float chance) { return uint32(std::lround(std::max(0.0f, chance) * 100.0f)); };

            // Creatures and pickpocketing, by loot id.
            std::unordered_map<uint32, std::vector<uint32>> byLoot, byPocket;
            for (auto const& [entry, t] : *sObjectMgr->GetCreatureTemplates())
            {
                if (t.lootid && sData.lootItems[std::size_t(Loot::Store::Creature)].count(t.lootid))
                    byLoot[t.lootid].push_back(entry);
                if (t.pickpocketLootId && sData.lootItems[std::size_t(Loot::Store::Pickpocket)].count(t.pickpocketLootId))
                    byPocket[t.pickpocketLootId].push_back(entry);
            }
            for (auto const& [loot, entries] : byLoot)
                ForEachDrop(Loot::Store::Creature, loot, [&](uint32 item, float chance)
                {
                    if (chance < 0.0f)
                    {
                        worldDrops.insert(item);
                        return;
                    }
                    for (uint32 entry : entries)
                    {
                        CreatureTemplate const* t = sObjectMgr->GetCreatureTemplate(entry);
                        Source src;
                        src.kind = 'D';
                        src.id = entry;
                        src.a = chanceOf(chance);
                        src.name = t->Name;
                        src.c = 0;
                        src.d = (t->rank == CREATURE_ELITE_RARE || t->rank == CREATURE_ELITE_RAREELITE) ? 1 : 0;
                        Index::Place place;
                        if (Index::FindBossOf(entry, place))
                        {
                            src.b = place.instance;
                            src.c = place.boss;
                            src.where = place.name;
                            src.reqState = place.reqState;
                            src.variant = place.variant;
                            src.extra = place.label;
                        }
                        spots.WantCreature(entry);
                        spots.WantCreature(BaseOf(entry));
                        src.sort = chance;
                        pending.emplace_back(item, std::move(src));
                    }
                });
            for (auto const& [loot, entries] : byPocket)
                ForEachDrop(Loot::Store::Pickpocket, loot, [&](uint32 item, float chance)
                {
                    if (chance < 0.0f)
                        return;
                    for (uint32 entry : entries)
                    {
                        Source src;
                        src.kind = 'P';
                        src.id = entry;
                        src.a = chanceOf(chance);
                        src.name = CreatureName(entry);
                        spots.WantCreature(entry);
                        spots.WantCreature(BaseOf(entry));
                        src.sort = chance;
                        pending.emplace_back(item, std::move(src));
                    }
                });

            // Chests and other objects.
            std::unordered_map<uint32, std::vector<uint32>> byObjectLoot;
            for (auto const& [entry, t] : *sObjectMgr->GetGameObjectTemplates())
                if (uint32 loot = t.GetLootId(); loot && sData.lootItems[std::size_t(Loot::Store::GameObject)].count(loot))
                    byObjectLoot[loot].push_back(entry);
            for (auto const& [loot, entries] : byObjectLoot)
                ForEachDrop(Loot::Store::GameObject, loot, [&](uint32 item, float chance)
                {
                    if (chance < 0.0f)
                        return;
                    for (uint32 entry : entries)
                    {
                        GameObjectTemplate const* t = sObjectMgr->GetGameObjectTemplate(entry);
                        Source src;
                        src.kind = 'G';
                        src.id = entry;
                        src.a = chanceOf(chance);
                        src.name = t->name;
                        Index::Place place;
                        if (Index::FindBossOfChest(entry, place))
                        {
                            src.b = place.instance;
                            src.c = place.boss;
                            src.where = place.name;
                            src.reqState = place.reqState;
                            src.variant = place.variant;
                            src.extra = place.label;
                        }
                        spots.WantObject(entry);
                        src.sort = chance;
                        pending.emplace_back(item, std::move(src));
                    }
                });

            // Containers (the loot id is the container item) and fishing (the loot id is the zone).
            for (auto const& [loot, set] : sData.lootItems[std::size_t(Loot::Store::Item)])
                ForEachDrop(Loot::Store::Item, loot, [&](uint32 item, float chance)
                {
                    if (chance < 0.0f || !sObjectMgr->GetItemTemplate(loot))
                        return;
                    Source src;
                    src.kind = 'I';
                    src.id = loot;
                    src.a = chanceOf(chance);
                    src.sort = chance;
                    pending.emplace_back(item, std::move(src));
                });
            for (auto const& [loot, set] : sData.lootItems[std::size_t(Loot::Store::Fishing)])
                ForEachDrop(Loot::Store::Fishing, loot, [&](uint32 item, float chance)
                {
                    if (chance < 0.0f)
                        return;
                    AreaTableEntry const* area = sAreaTableStore.LookupEntry(loot);
                    Source src;
                    src.kind = 'F';
                    src.id = loot;
                    src.a = chanceOf(chance);
                    src.name = Index::AreaName(loot);
                    if (area)
                        src.reqState = WorldEra(area->mapid, area->zone ? area->zone : area->ID);
                    src.sort = chance;
                    pending.emplace_back(item, std::move(src));
                });
        }

        void BuildQuests(Spots& spots)
        {
            std::unordered_set<uint32> questSet;
            for (auto const& [item, quests] : sQuestsByItem)
                if (sData.byItem.count(item))
                    questSet.insert(quests.begin(), quests.end());
            for (auto const& [spell, quests] : sQuestsBySpell)
                if (sData.bySpell.count(spell))
                    questSet.insert(quests.begin(), quests.end());
            std::vector<uint32> quests = Sorted(questSet);

            // Who starts each quest: a creature or an object, the first found.
            std::unordered_map<uint32, std::pair<char, uint32>> giver;
            QueryIn("SELECT CAST(quest AS UNSIGNED), CAST(id AS UNSIGNED) FROM creature_queststarter WHERE quest IN ({})", quests,
                [&](Field* f) { giver.emplace(uint32(f[0].Get<uint64>()), std::make_pair('C', uint32(f[1].Get<uint64>()))); });
            QueryIn("SELECT CAST(quest AS UNSIGNED), CAST(id AS UNSIGNED) FROM gameobject_queststarter WHERE quest IN ({})", quests,
                [&](Field* f) { giver.emplace(uint32(f[0].Get<uint64>()), std::make_pair('G', uint32(f[1].Get<uint64>()))); });
            // Holiday quests (Children's Week's orphans) are handed out only while their event runs.
            QueryIn("SELECT CAST(quest AS UNSIGNED), CAST(id AS UNSIGNED) FROM game_event_creature_quest WHERE quest IN ({})", quests,
                [&](Field* f) { giver.emplace(uint32(f[0].Get<uint64>()), std::make_pair('C', uint32(f[1].Get<uint64>()))); });
            QueryIn("SELECT CAST(quest AS UNSIGNED), CAST(id AS UNSIGNED) FROM game_event_gameobject_quest WHERE quest IN ({})", quests,
                [&](Field* f) { giver.emplace(uint32(f[0].Get<uint64>()), std::make_pair('G', uint32(f[1].Get<uint64>()))); });
            for (auto const& [quest, g] : giver)
            {
                if (g.first == 'C')
                    spots.WantCreature(g.second);
                else
                    spots.WantObject(g.second);
            }

            // Quests something else hands out: an item that starts them, a spell, a SmartAI
            // script, the Dungeon Finder's reward quests, or the quest before them in a chain.
            std::unordered_set<uint32> started;
            for (auto const& [itemId, proto] : *sObjectMgr->GetItemTemplateStore())
                if (proto.StartQuest)
                    started.insert(proto.StartQuest);
            for (uint32 i = 0; i < sSpellMgr->GetSpellInfoStoreSize(); ++i)
                if (SpellInfo const* spell = sSpellMgr->GetSpellInfo(i))
                    for (SpellEffectInfo const& eff : spell->Effects)
                        if (eff.Effect == SPELL_EFFECT_QUEST_START && eff.MiscValue > 0)
                            started.insert(uint32(eff.MiscValue));
            if (QueryResult result = WorldDatabase.Query("SELECT CAST(action_param1 AS UNSIGNED) FROM smart_scripts WHERE action_type = 7"))
                do
                {
                    started.insert(uint32(result->Fetch()[0].Get<uint64>())); // SMART_ACTION_OFFER_QUEST
                } while (result->NextRow());
            if (QueryResult result = WorldDatabase.Query("SELECT CAST(firstQuestId AS UNSIGNED), CAST(otherQuestId AS UNSIGNED) FROM lfg_dungeon_rewards"))
                do
                {
                    Field* f = result->Fetch();
                    started.insert(uint32(f[0].Get<uint64>()));
                    started.insert(uint32(f[1].Get<uint64>()));
                } while (result->NextRow());
            for (auto const& [id, quest] : sObjectMgr->GetQuestTemplates())
                if (quest->GetNextQuestInChain())
                    started.insert(quest->GetNextQuestInChain());

            spots.Resolve(); // everything wanted so far: vendors, drops, trainers, quest givers

            auto eras = ReadEraConditions(COND_SOURCE_QUEST_AVAILABLE);

            auto make = [&](uint32 questId) -> std::optional<Source>
            {
                Quest const* q = sObjectMgr->GetQuestTemplate(questId);
                if (!q)
                    return std::nullopt;
                // Nobody can take a quest with no one to give it (Kanrethad's Quest), or one the
                // realm has disabled.
                if (!giver.count(questId) && !started.count(questId))
                    return std::nullopt;
                if (DisableMgr::IsDisabledFor(DISABLE_TYPE_QUEST, questId, nullptr))
                    return std::nullopt;
                Source src;
                src.kind = 'Q';
                src.id = questId;
                src.a = uint32(std::max<int32>(0, q->GetQuestLevel()));
                uint32 races = q->GetAllowableRaces() & (RACEMASK_ALLIANCE | RACEMASK_HORDE);
                if (races && !(races & RACEMASK_HORDE))
                    src.b = 1;
                else if (races && !(races & RACEMASK_ALLIANCE))
                    src.b = 2;
                src.name = q->GetTitle();
                if (auto itr = giver.find(questId); itr != giver.end())
                {
                    src.at = itr->second.second;
                    if (itr->second.first == 'C')
                    {
                        src.extra = CreatureName(itr->second.second);
                        src.spot = spots.Creature(itr->second.second);
                    }
                    else if (GameObjectTemplate const* t = sObjectMgr->GetGameObjectTemplate(itr->second.second))
                    {
                        src.atObject = true;
                        src.extra = t->name;
                        src.spot = spots.Object(itr->second.second);
                    }
                }
                src.where = PlaceName(src.spot);
                src.reqState = SpotEra(src.spot);
                if (auto itr = eras.find({ 0u, questId }); itr != eras.end())
                    src.reqState = std::max(src.reqState, itr->second);
                return src;
            };

            for (auto const& [item, qs] : sQuestsByItem)
                if (sData.byItem.count(item))
                    for (uint32 questId : qs)
                        if (auto src = make(questId))
                            AddSourceForItem(item, *src);
            for (auto const& [spell, qs] : sQuestsBySpell)
                if (auto itr = sData.bySpell.find(spell); itr != sData.bySpell.end())
                    for (uint32 questId : qs)
                        if (auto src = make(questId))
                            for (Ref const& ref : itr->second)
                                AddSource(ref, *src);
        }

        uint8 SkillEra(uint32 skill)
        {
            return skill > 375 ? IP_WOTLK : skill > 300 ? IP_TBC : 0;
        }

        constexpr uint32 MAP_ZUL_GURUB = 309;
        constexpr uint32 MAP_HYJAL = 534;
        constexpr uint32 MAP_KARAZHAN = 532;
        constexpr uint32 MAP_SERPENTSHRINE = 548;
        constexpr uint32 MAP_NAGRAND_ARENA = 559;
        constexpr uint32 MAP_BLACK_TEMPLE = 564;
        constexpr uint32 MAP_ICECROWN_CITADEL = 631;
        constexpr uint32 MAP_TRIAL_OF_THE_CRUSADER = 649;

        // The era of the expansion a category (Achievement_Category.dbc) belongs to; 0 for the others.
        uint8 AchievementCategoryEra(uint32 category)
        {
            switch (category)
            {
                case 14779: case 14862: case 14865: case 14805: case 14803: // Outland; The Burning Crusade's quests, reputation, and dungeons; Eye of the Storm
                    return IP_TBC;
                case 165: // Arena
                    return Index::MapEra(MAP_NAGRAND_ARENA);
                case 14780: case 14863: case 14866: case 14806: case 14921: case 14922: case 14923: // Northrend; Wrath's quests, reputation, dungeons, and raids
                case 14961: case 14962: case 15001: case 15002: case 15041: case 15042:             // Ulduar, the Crusade, Icecrown
                case 14881: case 14901: case 15003: case 14941:                                     // Strand of the Ancients, Wintergrasp, Isle of Conquest, Argent Tournament
                    return IP_WOTLK;
                default:
                    return 0;
            }
        }

        // The era of the stock achievements whose data names no place, level, or skill, read from their texts and criteria (Achievement.dbc, Achievement_Criteria.dbc); 0 for the others.
        uint8 AchievementListedEra(uint32 id)
        {
            switch (id)
            {
                case 560: // Deadliest Catch: Gahz'ranka
                    return Index::MapEra(MAP_ZUL_GURUB);
                case 144: // The Lurker Above
                    return Index::MapEra(MAP_SERPENTSHRINE);
                case 4079: case 4156: // A Tribute to Immortality
                    return Index::MapEra(MAP_TRIAL_OF_THE_CRUSADER);
                case 275:                                                       // Veteran Nanny: the three Outland orphans' pets
                case 726: case 905: case 1243: case 1257:                       // Mr. Pinchy, Old Man Barlowned, Fish Don't Leave Footprints, The Scavenger (Zangarmarsh)
                case 877: case 906: case 1800: case 1801:                       // The Cake Is Not A Lie, Kickin' It Up a Notch, The Outland Gourmet, Captain Rumsey's Lager
                case 890: case 892:                                             // flying: Into The Wild Blue Yonder, The Right Stuff
                case 968: case 969: case 1030: case 1033: case 1282:            // holidays in Outland
                case 1165:                                                      // My Sack is "Gigantique"
                case 1786:                                                      // School of Hard Knocks, Eye of the Storm included
                case 418: case 419: case 420: case 886: case 887: case 888: case 2316: // The Burning Crusade's gladiators and their mounts
                case 4476: case 4477: case 4478:                                // Looking For More, Many, Multitudes: random heroics
                    return IP_TBC;
                case 137: case 141:                                             // Stocking Up, Ultimate Triage: frostweave
                case 245:                                                       // That Takes Class: death knights
                case 556: case 557: case 558: case 559:                         // Epic, Superior, Greedy, Needy: item levels
                case 1187: case 1206: case 2556: case 2557:                     // The Keymaster (Violet Hold), the squirrels (Borean Frog), Pest Control
                case 910:                                                       // Elders of the Dungeons, Northrend's included
                case 1291: case 1690: case 1788:                                // Lonely?, A Frosty Shake, Bad Example: Dalaran
                case 1687: case 1699:                                           // Let It Snow, Fistful of Love: death knights
                case 1704:                                                      // I Pitied The Fool: Wintergrasp, Naxxramas
                case 3096: case 3336: case 3436: case 3756: case 3757: case 3758: case 4599: case 4600: // Wrath's gladiators and their mounts
                case 1777: case 1778: case 1779: case 1780: case 1781: case 1782: case 1783: case 1785: // Northrend cooking
                case 1998: case 1999: case 2000: case 2001: case 2002: case 3296:                       // Dalaran cooking
                case 1958: case 3217: case 3218:                                // Dalaran fishing and turtles
                case 2016: case 2017:                                           // Grizzled Veteran
                case 699:                                                       // World Wide Winner: level 80, Dalaran Sewers, and The Ring of Valor
                case 908: case 909:                                             // Call to Arms!: its quests ask for level 71
                case Journal::Goals::EVERY_BANNER_A: case Journal::Goals::EVERY_BANNER_H: // Every Banner on the Map: Venture Bay
                case 2018: case 2019: case 4784: case 4785:                     // Timear Foresees, Proof of Demise, Emblematic
                case 3838: case 3839: case 3840: case 3841: case 3842: case 3843: case 3844: case 3876: case 4316: // Dungeon and raid emblems
                    return IP_WOTLK;
                default:
                    break;
            }
            // Outland Reclaimed and Northrend Reclaimed open with the first stage of their expansion.
            Journal::Goals::Goal const goal = Journal::Goals::PlaceOf(id).goal;
            return goal == Journal::Goals::GOAL_OUTLAND ? IP_TBC : goal == Journal::Goals::GOAL_NORTHREND ? IP_WOTLK : uint8(0);
        }

        // The era a reputation can be raised to its end at: its raid's, else its expansion's (the group it stands under in the reputation list).
        uint8 ReputationEra(uint32 factionId)
        {
            switch (factionId)
            {
                case 270:  return Index::MapEra(MAP_ZUL_GURUB);       // Zandalar Tribe
                case 967:  return Index::MapEra(MAP_KARAZHAN);        // The Violet Eye
                case 990:  return Index::MapEra(MAP_HYJAL);           // The Scale of the Sands
                case 1012: return Index::MapEra(MAP_BLACK_TEMPLE);    // Ashtongue Deathsworn
                case 1077: return IP_SUNWELL;                         // Shattered Sun Offensive
                case 1156: return Index::MapEra(MAP_ICECROWN_CITADEL); // The Ashen Verdict
                default:   break;
            }
            for (uint8 depth = 0; factionId && depth < 4; ++depth)
            {
                if (factionId == 980)  // The Burning Crusade
                    return IP_TBC;
                if (factionId == 1097) // Wrath of the Lich King
                    return IP_WOTLK;
                FactionEntry const* faction = sFactionStore.LookupEntry(factionId);
                factionId = faction ? faction->team : 0;
            }
            return 0;
        }

        // The era state an achievement can be earned at: the most closed of its map, its category's expansion, the achievements it is made of, and what its criteria ask for (a boss's instance, a quest's zone, a level or skill past classic's, the arena, a reputation, a mount's or item's sources). One that needs only some of its criteria opens with that many of them. Glory of the Raider is Wrath's; Leading the Cavalry (count mounts) has no era.
        // sources: the source lookup is built, so items and mounts have their eras; without it they say nothing.
        uint8 AchievementEra(uint32 id, std::unordered_map<uint32, uint8>& memo, bool sources, uint32 depth = 0)
        {
            if (auto itr = memo.find(id); itr != memo.end())
                return itr->second;
            AchievementEntry const* ach = sAchievementStore.LookupEntry(id);
            if (!ach || depth > 4 || !GetConfig().progressionEnabled || !GetConfig().eraLocks)
                return 0; // not remembered: asked again nearer the top, it is worked out then
            memo[id] = 0; // a loop in the data ends here
            uint8 era = std::max({ AchievementCategoryEra(ach->categoryId), AchievementListedEra(id), ZoneQuests::EraOf(id), ProfessionGoals::EraOf(id) });
            AchievementEntry const* ref = ach->refAchievement ? sAchievementStore.LookupEntry(ach->refAchievement) : nullptr;
            for (AchievementEntry const* a : { ach, ref })
                // Killed in Quel'Thalas and Putting Out the Light: Silvermoon and the Exodar are on Outland's map and open from the start (WorldEra).
                if (a && a->mapID >= 0 && a->ID != 613 && a->ID != 618)
                    era = std::max(era, Index::MapEra(uint32(a->mapID)));

            auto questEra = [&](uint32 questId) -> uint8
            {
                uint8 e = 0;
                Quest const* q = sObjectMgr->GetQuestTemplate(questId);
                if (q && q->GetZoneOrSort() > 0)
                    if (AreaTableEntry const* area = sAreaTableStore.LookupEntry(uint32(q->GetZoneOrSort())))
                        e = WorldEra(area->mapid, area->zone ? area->zone : area->ID);
                // A quest that names no zone may still belong to an instance. Holiday, profession, and daily quests of the open world say nothing: AchievementListedEra has theirs.
                if (sources && !e)
                    if (uint32 map = Index::QuestMap(questId))
                        e = Index::MapEra(map);
                return e;
            };
            // Nothing when the lookup does not know where it comes from.
            auto sourceEra = [&](std::initializer_list<uint8> kinds, uint32 entry) -> std::optional<uint8>
            {
                if (sources)
                    for (uint8 kind : kinds)
                        if (Entry const* e = Find(kind, entry); e && !e->list.empty())
                            return e->reqState;
                return std::nullopt;
            };
            std::optional<uint8> bossEra; // the earliest boss among the criteria
            auto criterionEra = [&](AchievementCriteriaEntry const* c) -> std::optional<uint8>
            {
                switch (c->requiredType)
                {
                    case CRITERIA_KILL_CREATURE:
                    {
                        Index::Place place;
                        if (!Index::FindBossOf(c->kill_creature.creatureID, place))
                            return uint8(0);
                        bossEra = std::min(bossEra.value_or(place.reqState), place.reqState);
                        return place.reqState;
                    }
                    case CRITERIA_WIN_BG:
                        return Index::MapEra(c->win_bg.bgMapID);
                    case CRITERIA_DEATH_AT_MAP:
                        return Index::MapEra(c->death_at_map.mapID);
                    case CRITERIA_WIN_ARENA:
                    case CRITERIA_PLAY_ARENA:
                    case CRITERIA_WIN_RATED_ARENA:
                    case CRITERIA_HIGHEST_TEAM_RATING:
                    case CRITERIA_HIGHEST_PERSONAL_RATING:
                        return Index::MapEra(MAP_NAGRAND_ARENA);
                    case CRITERIA_REACH_LEVEL:
                        return c->reach_level.level > 70 ? IP_WOTLK : c->reach_level.level > 60 ? IP_TBC : uint8(0);
                    case CRITERIA_REACH_SKILL_LEVEL:
                        return SkillEra(c->reach_skill_level.skillLevel);
                    case CRITERIA_LEARN_SKILL_LEVEL:
                        // apprentice 1 ... master 5 (TBC), grand master 6 (Wrath)
                        return c->learn_skill_level.skillLevel >= 6 ? IP_WOTLK : c->learn_skill_level.skillLevel == 5 ? IP_TBC : uint8(0);
                    case CRITERIA_COMPLETE_ACHIEVEMENT:
                        return AchievementEra(c->complete_achievement.linkedAchievement, memo, sources, depth + 1);
                    case CRITERIA_COMPLETE_QUEST:
                        return questEra(c->complete_quest.questID);
                    case CRITERIA_COMPLETE_QUESTS_IN_ZONE:
                        if (AreaTableEntry const* area = sAreaTableStore.LookupEntry(c->complete_quests_in_zone.zoneID))
                            return WorldEra(area->mapid, area->zone ? area->zone : area->ID);
                        return uint8(0);
                    case CRITERIA_EXPLORE_AREA:
                        if (WorldMapOverlayEntry const* overlay = sWorldMapOverlayStore.LookupEntry(c->explore_area.areaReference))
                            if (AreaTableEntry const* area = sAreaTableStore.LookupEntry(overlay->areatableID[0]))
                                return WorldEra(area->mapid, area->zone ? area->zone : area->ID);
                        return uint8(0);
                    case CRITERIA_GAIN_REPUTATION:
                        return ReputationEra(c->gain_reputation.factionID);
                    case CRITERIA_LEARN_SPELL:
                        return sourceEra({ KIND_MOUNT, KIND_PET, KIND_SPELL }, c->learn_spell.spellID);
                    case CRITERIA_OWN_ITEM:
                        return sourceEra({ KIND_ITEM, KIND_TOY, KIND_CURIOSITY, KIND_FISH }, c->own_item.itemID);
                    case CRITERIA_LOOT_ITEM:
                        return sourceEra({ KIND_ITEM, KIND_TOY, KIND_CURIOSITY, KIND_FISH }, c->loot_item.itemID);
                    case CRITERIA_EQUIP_ITEM:
                        return sourceEra({ KIND_ITEM, KIND_TOY, KIND_CURIOSITY, KIND_FISH }, c->equip_item.itemID);
                    default:
                        return uint8(0);
                }
            };
            if (AchievementCriteriaEntryList const* criteria = sAchievementMgr->GetAchievementCriteriaByAchievement(ach->refAchievement ? ach->refAchievement : id))
            {
                std::vector<uint8> eras;
                for (AchievementCriteriaEntry const* c : *criteria)
                    if (std::optional<uint8> e = criterionEra(c))
                        eras.push_back(*e);
                if (!eras.empty())
                {
                    std::sort(eras.begin(), eras.end());
                    // As AchievementMgr::IsCompletedAchievement: a sum fills from any criterion, a count needs that many, else all.
                    std::size_t const need = ach->flags & ACHIEVEMENT_FLAG_SUMM ? 1 : ach->count ? std::min<std::size_t>(ach->count, eras.size()) : eras.size();
                    // A raid's "kill the boss, or own what it drops" opens with the boss, whatever is known of the drops.
                    era = std::max({ era, eras[need - 1], bossEra.value_or(0) });
                }
            }
            memo[id] = era;
            return era;
        }

        void BuildAchievements()
        {
            std::vector<uint32> items;
            for (auto const& [item, refs] : sData.byItem)
                items.push_back(item);
            std::sort(items.begin(), items.end());
            std::unordered_map<uint32, uint8> memo;
            QueryIn("SELECT CAST(ID AS UNSIGNED), CAST(ItemID AS UNSIGNED) FROM achievement_reward WHERE ItemID IN ({})", items,
                [&](Field* f)
            {
                Source src;
                src.kind = 'A';
                src.id = uint32(f[0].Get<uint64>());
                src.reqState = AchievementEra(src.id, memo, false);
                AddSourceForItem(uint32(f[1].Get<uint64>()), src);
            });
        }

        void BuildCrafted()
        {
            // Craft spell -> the recipe item that teaches it (its RequiredSpell is the
            // specialisation, such as Gnomish Engineer).
            std::unordered_map<uint32, ItemTemplate const*> recipes;
            for (auto const& [itemId, proto] : *sObjectMgr->GetItemTemplateStore())
            {
                if (proto.Class != ITEM_CLASS_RECIPE)
                    continue;
                for (auto const& s : proto.Spells)
                    if (s.SpellId > 0 && s.SpellTrigger == ITEM_SPELLTRIGGER_LEARN_SPELL_ID)
                        recipes.emplace(uint32(s.SpellId), &proto);
            }

            for (uint32 i = 0; i < sSkillLineAbilityStore.GetNumRows(); ++i)
            {
                SkillLineAbilityEntry const* sla = sSkillLineAbilityStore.LookupEntry(i);
                if (!sla)
                    continue;
                SkillLineEntry const* skill = sSkillLineStore.LookupEntry(sla->SkillLine);
                if (!skill || (skill->categoryId != SKILL_CATEGORY_PROFESSION && skill->categoryId != SKILL_CATEGORY_SECONDARY))
                    continue;
                SpellInfo const* spell = sSpellMgr->GetSpellInfo(sla->Spell);
                if (!spell)
                    continue;
                for (SpellEffectInfo const& eff : spell->Effects)
                {
                    if (eff.Effect != SPELL_EFFECT_CREATE_ITEM || !eff.ItemType || !sData.byItem.count(eff.ItemType))
                        continue;
                    Source src;
                    src.kind = 'C';
                    src.id = sla->Spell;
                    src.a = sla->SkillLine;
                    src.b = std::max(sla->MinSkillLineRank, sla->TrivialSkillLineRankLow);
                    char const* name = skill->name[sWorld->GetDefaultDbcLocale()];
                    src.name = name && *name ? name : skill->name[LOCALE_enUS];
                    // A recipe past 300 skill is Burning Crusade's, past 375 Wrath's. Recipes at
                    // exactly 300 are both eras'; flying mounts made at 300 (the Flying Machine)
                    // still come out as Burning Crusade's, since every flying mount is (Finish).
                    if (GetConfig().progressionEnabled && GetConfig().eraLocks)
                        src.reqState = SkillEra(src.b);
                    if (auto recipe = recipes.find(sla->Spell); recipe != recipes.end())
                    {
                        src.recipe = recipe->second->ItemId;
                        src.reqSpell = recipe->second->RequiredSpell;
                    }
                    AddSourceForItem(eff.ItemType, src);
                }
            }
        }

        // Trainer sources, before the spots are resolved; FinishTrainers places them after.
        void BuildTrainers(Spots& spots, std::vector<std::pair<Ref, Source>>& found)
        {
            // Trainer id -> its creatures.
            std::unordered_map<uint32, std::vector<uint32>> creatures;
            if (QueryResult result = WorldDatabase.Query("SELECT CAST(CreatureId AS UNSIGNED), CAST(TrainerId AS UNSIGNED) "
                "FROM creature_default_trainer"))
                do
                {
                    Field* f = result->Fetch();
                    creatures[uint32(f[1].Get<uint64>())].push_back(uint32(f[0].Get<uint64>()));
                } while (result->NextRow());

            for (auto const& [spell, refs] : sData.bySpell)
            {
                auto itr = sTrainerRows.find(spell);
                if (itr == sTrainerRows.end())
                    continue;
                // One source per class: the cheapest row, the first trainer that teaches it.
                std::map<uint32, std::pair<TrainerRow, std::vector<uint32>>> byClass;
                for (TrainerRow const& row : itr->second)
                {
                    auto who = creatures.find(row.trainer);
                    if (who == creatures.end())
                        continue;
                    auto [slot, inserted] = byClass.try_emplace(row.cls, row, std::vector<uint32>());
                    if (!inserted && row.cost < slot->second.first.cost)
                        slot->second.first = row;
                    slot->second.second.insert(slot->second.second.end(), who->second.begin(), who->second.end());
                }
                for (auto const& [cls, rowAndTrainers] : byClass)
                {
                    auto const& [row, trainers] = rowAndTrainers;
                    Source src;
                    src.kind = 'T';
                    src.id = row.trainer;
                    src.a = cls;
                    src.b = row.level;
                    src.c = row.cost;
                    src.d = uint32(trainers.size());
                    src.trainers = trainers;
                    for (uint32 t : trainers)
                        spots.WantCreature(t);
                    for (Ref const& ref : refs)
                    {
                        Entry* e = Get(ref);
                        if (cls)
                        {
                            e->flags |= ENTRY_CLASS;
                            e->classMask |= 1u << (cls - 1);
                        }
                        found.emplace_back(ref, src);
                    }
                }
            }
        }

        // The trainer (or guild vendor, or Black Market broker) shown is the one in the most open
        // era (a class trainer in a capital rather than Shattrath); the map flag picks the nearest
        // one that isn't hostile.
        void FinishTrainers(Spots const& spots, std::vector<std::pair<Ref, Source>>& found)
        {
            for (auto& [ref, src] : found)
            {
                uint8 best = 255;
                for (uint32 t : src.trainers)
                {
                    Spot const& spot = spots.Creature(t);
                    if (!spot.placed)
                        continue;
                    uint8 era = SpotEra(spot);
                    if (era < best)
                    {
                        best = era;
                        src.at = t;
                        src.spot = spot;
                    }
                }
                if (!src.at && !src.trainers.empty())
                    src.at = src.trainers.front();
                // A broker or vendor nobody can meet sells nothing.
                if (src.kind != 'T' && !src.spot.placed)
                    continue;
                src.name = CreatureName(src.at);
                // Guild vendors stand in every capital: the one picked is only one of them (the map
                // flag finds the player's own), so no place is named.
                src.where = src.kind == 'U' && src.trainers.size() > 1 ? std::string() : PlaceName(src.spot);
                src.reqState = std::max(src.reqState, SpotEra(src.spot));
                AddSource(ref, src);
            }
        }

        // Whether another module's table is there: the journal runs without those modules.
        template <class Database>
        bool HasTable(Database& db, std::string_view table)
        {
            return bool(db.Query(Acore::StringFormat("SELECT 1 FROM information_schema.tables "
                "WHERE table_schema = DATABASE() AND table_name = '{}'", table)));
        }

        // A source for every catalog entry an item teaches, to be finished once the spots are known.
        void AddFound(uint32 item, Source const& src, std::vector<std::pair<Ref, Source>>& found)
        {
            auto itr = sData.byItem.find(item);
            if (itr == sData.byItem.end())
                return;
            for (Ref const& ref : itr->second)
                found.emplace_back(ref, src);
        }

        // Creatures by script name: the brokers and vendors of the modules below.
        std::vector<uint32> CreaturesWithScript(std::string_view script)
        {
            std::vector<uint32> out;
            if (QueryResult result = WorldDatabase.Query(Acore::StringFormat(
                "SELECT CAST(entry AS UNSIGNED) FROM creature_template WHERE ScriptName = '{}' ORDER BY entry", script)))
                do
                {
                    out.push_back(uint32(result->Fetch()[0].Get<uint64>()));
                } while (result->NextRow());
            return out;
        }

        // mod-boss-coins' coin shop: bought in the launcher with the account's coins, from the
        // offer's progression phase on.
        void BuildCoinShop()
        {
            if (!HasTable(WorldDatabase, "mod_boss_coins_shop"))
                return;
            sData.coinWallet = HasTable(CharacterDatabase, "mod_boss_coins_wallet");
            if (QueryResult result = WorldDatabase.Query("SELECT CAST(id AS UNSIGNED), CAST(item AS UNSIGNED), "
                "CAST(price AS UNSIGNED), CAST(phase AS UNSIGNED) FROM mod_boss_coins_shop WHERE enabled = 1 AND item > 0"))
                do
                {
                    Field* f = result->Fetch();
                    Source src;
                    src.kind = 'S';
                    src.id = uint32(f[0].Get<uint64>());
                    src.a = uint32(f[2].Get<uint64>());
                    src.reqState = uint8(std::min<uint64>(f[3].Get<uint64>(), IP_STATE_MAX));
                    src.sort = -float(src.a);
                    AddSourceForItem(uint32(f[1].Get<uint64>()), src);
                } while (result->NextRow());
        }

        // mod-black-market: its broker puts a few items up for bid each day, picked at random.
        void BuildBlackMarket(Spots& spots, std::vector<std::pair<Ref, Source>>& found)
        {
            if (!HasTable(WorldDatabase, "mod_black_market_template"))
                return;
            sData.blackMarket = HasTable(CharacterDatabase, "mod_black_market_auction");
            std::vector<uint32> brokers = CreaturesWithScript("npc_black_market_broker");
            for (uint32 broker : brokers)
                spots.WantCreature(broker);
            if (QueryResult result = WorldDatabase.Query("SELECT CAST(id AS UNSIGNED), CAST(item AS UNSIGNED), "
                "CAST(min_bid AS UNSIGNED), CAST(ip_state AS UNSIGNED), seller FROM mod_black_market_template "
                "WHERE enabled = 1 AND weight > 0"))
                do
                {
                    Field* f = result->Fetch();
                    Source src;
                    src.kind = 'B';
                    src.id = uint32(f[0].Get<uint64>());
                    // The table's opening bid is in gold.
                    src.a = uint32(std::min<uint64>(f[2].Get<uint64>() * GOLD, MAX_MONEY_AMOUNT));
                    src.reqState = uint8(std::min<uint64>(f[3].Get<uint64>(), IP_STATE_MAX));
                    src.extra = f[4].Get<std::string>();
                    src.trainers = brokers;
                    src.sort = -float(src.a);
                    AddFound(uint32(f[1].Get<uint64>()), src, found);
                } while (result->NextRow());
        }

        // mod-guild-levels' guild vendors in the capitals: a guild level and the character's
        // reputation with the guild, then gold.
        void BuildGuildRewards(Spots& spots, std::vector<std::pair<Ref, Source>>& found)
        {
            if (!HasTable(WorldDatabase, "mod_guild_levels_reward"))
                return;
            // Which side each vendor serves, from its faction (one friendly to both serves both).
            std::array<std::vector<uint32>, 3> byTeam; // 0 every vendor, 1 Alliance, 2 Horde
            for (uint32 vendor : CreaturesWithScript("npc_guild_levels_vendor"))
            {
                CreatureTemplate const* t = sObjectMgr->GetCreatureTemplate(vendor);
                FactionTemplateEntry const* faction = t ? sFactionTemplateStore.LookupEntry(t->faction) : nullptr;
                bool alliance = !faction || (faction->ourMask & FACTION_MASK_ALLIANCE) || !(faction->ourMask & FACTION_MASK_HORDE);
                bool horde = !faction || (faction->ourMask & FACTION_MASK_HORDE) || !(faction->ourMask & FACTION_MASK_ALLIANCE);
                byTeam[0].push_back(vendor);
                if (alliance)
                    byTeam[1].push_back(vendor);
                if (horde)
                    byTeam[2].push_back(vendor);
                spots.WantCreature(vendor);
            }
            if (byTeam[0].empty())
                return;
            if (QueryResult result = WorldDatabase.Query("SELECT CAST(item AS UNSIGNED), CAST(team AS UNSIGNED), "
                "CAST(guild_level AS UNSIGNED), CAST(rep_rank AS UNSIGNED), CAST(price AS UNSIGNED) FROM mod_guild_levels_reward"))
                do
                {
                    Field* f = result->Fetch();
                    Source src;
                    src.kind = 'U';
                    src.id = uint32(f[0].Get<uint64>());
                    src.team = uint8(std::min<uint64>(f[1].Get<uint64>(), 2));
                    src.a = uint32(f[2].Get<uint64>());
                    src.b = uint32(f[3].Get<uint64>());
                    src.c = uint32(f[4].Get<uint64>());
                    src.trainers = byTeam[src.team];
                    src.d = uint32(src.trainers.size());
                    if (src.trainers.empty())
                        continue;
                    AddFound(src.id, src, found);
                } while (result->NextRow());
        }

        void BuildNotes()
        {
            if (QueryResult result = WorldDatabase.Query("SELECT Kind, ID, Note FROM mod_forever_journal_collection_note ORDER BY Kind, ID, Sort"))
                do
                {
                    Field* f = result->Fetch();
                    std::string kindText = f[0].Get<std::string>();
                    uint8 kind = kindText == "P" ? KIND_PET : kindText == "T" ? KIND_TOY : KIND_MOUNT;
                    uint32 const id = f[1].Get<uint32>();
                    Entry* e = Find(kind, id);
                    // Tofu (C15): a toy's note goes with it to the page it is on.
                    if (!e && kind == KIND_TOY)
                        for (uint8 other : { KIND_CURIOSITY, KIND_FISH, KIND_APPEARANCE })
                            if (!e)
                                e = Find(other, id);
                    if (e)
                    {
                        Source src;
                        src.kind = 'N';
                        src.name = f[2].Get<std::string>();
                        e->list.push_back(std::move(src));
                    }
                } while (result->NextRow());
        }

        // mod-companion-auras: companions nothing else gives (obtainable = 0) drop from any creature,
        // 1 in CompanionAuras.WorldDrop.Chance kills (its default 20000, 0 = off). Read when the
        // module is installed (its table is there); module confs share the config manager.
        void BuildCompanionWorldDrops()
        {
            if (!HasTable(WorldDatabase, "mod_companion_auras"))
                return;
            uint32 chance = sConfigMgr->GetOption<uint32>("CompanionAuras.WorldDrop.Chance", 20000, false);
            if (!chance)
                return;
            if (QueryResult result = WorldDatabase.Query("SELECT item_entry FROM mod_companion_auras WHERE obtainable = 0"))
                do
                {
                    Source src;
                    src.kind = 'R';
                    src.a = chance;
                    AddSourceForItem(result->Fetch()[0].Get<uint32>(), src);
                } while (result->NextRow());
        }

        uint32 BitOf(char kind)
        {
            switch (kind)
            {
                case 'V': return SRC_VENDOR;
                case 'D': case 'G': case 'P': case 'R': return SRC_DROP;
                case 'Q': return SRC_QUEST;
                case 'A': return SRC_ACHIEVEMENT;
                case 'C': return SRC_CRAFTED;
                case 'T': return SRC_TRAINER;
                case 'I': return SRC_CONTAINER;
                case 'F': return SRC_FISHING;
                case 'N': return SRC_NOTE;
                case 'S': return SRC_SHOP;
                case 'B': return SRC_BLACK_MARKET;
                case 'U': return SRC_GUILD;
                default: return 0;
            }
        }

        // Sorts an entry's sources (open ones first, then by kind and chance or price), keeps
        // MAX_PER_KIND of each kind and works out its source bits and era.
        void Finish(Entry& e)
        {
            static std::string const ORDER = "NVUQATCDGPIFSBR";
            std::stable_sort(e.list.begin(), e.list.end(), [](Source const& a, Source const& b)
            {
                std::size_t ka = ORDER.find(a.kind);
                std::size_t kb = ORDER.find(b.kind);
                if (ka != kb)
                    return ka < kb;
                if (a.reqState != b.reqState)
                    return a.reqState < b.reqState;
                return a.sort > b.sort;
            });
            // The same creature or vendor can come twice (two teaching items): keep the first.
            std::vector<Source> kept;
            std::map<char, uint32> perKind;
            std::set<std::pair<char, uint32>> seen;
            for (Source& s : e.list)
            {
                if (s.kind != 'N' && s.kind != 'R' && !seen.insert({ s.kind, s.id }).second)
                    continue;
                if (++perKind[s.kind] > MAX_PER_KIND)
                {
                    ++e.more[s.kind];
                    continue;
                }
                kept.push_back(std::move(s));
            }
            e.list = std::move(kept);

            // Containers and world drops carry no era of their own: they only open an entry when
            // it has no other source to go by. (Achievements carry theirs: AchievementEra.)
            auto eraless = [](char kind) { return kind == 'N' || kind == 'I' || kind == 'R' || kind == '+'; };
            bool anyDated = std::any_of(e.list.begin(), e.list.end(), [&](Source const& s) { return !eraless(s.kind); });
            e.sources = 0;
            uint8 era = 255;
            for (Source const& s : e.list)
            {
                e.sources |= BitOf(s.kind);
                if (s.kind == 'V' && !s.extra.empty())
                    e.sources |= SRC_EVENT;
                if (s.kind != 'N' && (!anyDated || !eraless(s.kind)))
                    era = std::min(era, s.reqState);
            }
            e.reqState = era == 255 ? 0 : era;
            // There is nowhere to fly before Outland, wherever the mount comes from. (Mounts that
            // scale run on the ground too.)
            if (e.kind == KIND_MOUNT && (e.flags & ENTRY_FLYING) && !(e.flags & ENTRY_SCALING)
                && GetConfig().progressionEnabled && GetConfig().eraLocks)
                e.reqState = std::max(e.reqState, IP_TBC);
            if (e.list.empty())
                e.flags |= ENTRY_UNOBTAINABLE;
        }
    }

    // ---- build ----------------------------------------------------------------------------------

    void Prepare(Loot::LootIds& lootIds)
    {
        sData = Data();
        sTrainerRows.clear();
        sQuestsBySpell.clear();
        sQuestsByItem.clear();
        sQuestTaught.clear();
        sBaseOf.clear();
        for (auto const& [entry, cinfo] : *sObjectMgr->GetCreatureTemplates())
            for (uint32 diff : cinfo.DifficultyEntry)
                if (diff)
                    sBaseOf.emplace(diff, entry);

        ReadTrainers();
        ReadQuestRewards();
        sBuilt = false;
        std::vector<uint32> providedItems;
        std::vector<uint32> providedSpells;
        for (Sources::Provider const& provider : Providers())
            provider(providedItems, providedSpells);
        BuildCatalog(providedItems, providedSpells);
        ReadCategories();
        FindLoot(lootIds);
    }

    void Build()
    {
        uint32 start = getMSTime();
        Spots spots;
        std::vector<std::pair<uint32, Source>> pending;
        std::unordered_set<uint32> worldDrops;
        std::vector<std::pair<Ref, Source>> trainers;
        BuildVendors(spots, pending);
        BuildDrops(spots, pending, worldDrops);
        BuildTrainers(spots, trainers);
        BuildBlackMarket(spots, trainers);
        BuildGuildRewards(spots, trainers);
        BuildQuests(spots); // resolves the spots of everything wanted so far
        FinishTrainers(spots, trainers);

        for (auto& [item, src] : pending)
        {
            if (src.kind == 'V' || src.kind == 'D' || src.kind == 'P' || src.kind == 'G')
            {
                src.spot = src.kind == 'G' ? spots.Object(src.id) : spots.Creature(src.id);
                if (src.kind != 'G' && !src.spot.placed)
                    src.spot = spots.Creature(BaseOf(src.id)); // a heroic version stands where its base does
                // A vendor or creature with no spawn that nothing summons (an unused template)
                // can't be met: it gives nothing.
                if (src.kind != 'G' && !src.spot.placed && !Index::IsSummonable(src.id))
                    continue;
                if (src.where.empty())
                    src.where = PlaceName(src.spot);
                // A journal boss's era is its instance's; otherwise the spot's (and the vendor's own).
                // (b is the instance only on D and G rows; on V rows it's the honor price.)
                if ((src.kind != 'D' && src.kind != 'G') || !src.b)
                    src.reqState = std::max(src.reqState, SpotEra(src.spot));
            }
            AddSourceForItem(item, src);
        }
        for (uint32 item : worldDrops)
        {
            Source src;
            src.kind = 'R';
            AddSourceForItem(item, src);
        }
        BuildAchievements();
        BuildCrafted();
        BuildCoinShop();
        BuildNotes();
        BuildCompanionWorldDrops();

        uint32 h = 2166136261u;
        std::array<std::size_t, KIND_COUNT> shown = {};
        for (uint8 kind = 0; kind < KIND_COUNT; ++kind)
        {
            auto& list = sData.entries[kind];
            for (Entry& e : list)
                Finish(e);
            // Tofu (C8, C15): a tabard, shirt, curiosity, or trophy fish nothing gives is left out even with ShowUnobtainable.
            if ((!GetConfig().showUnobtainable && IsCatalogKind(kind)) || kind == KIND_APPEARANCE || kind == KIND_CURIOSITY || kind == KIND_FISH)
                list.erase(std::remove_if(list.begin(), list.end(), [](Entry const& e) { return e.list.empty(); }), list.end());
            std::sort(list.begin(), list.end(), [](Entry const& a, Entry const& b) { return a.id < b.id; });
            sData.byId[kind].clear();
            for (std::size_t i = 0; i < list.size(); ++i)
            {
                Entry const& e = list[i];
                sData.byId[kind][e.id] = i;
                h = Fnv(Fnv(Fnv(Fnv(Fnv(h, e.id), e.creature), e.flags), e.sources), e.reqState);
                h = Fnv(Fnv(Fnv(h, e.quality), e.classMask), e.items.empty() ? 0 : e.items.front());
                for (char c : e.category)
                    h = Fnv(h, uint8(c));
                for (Source const& s : e.list)
                    h = Fnv(Fnv(Fnv(h, uint32(s.kind)), s.id), s.a);
            }
            shown[kind] = list.size();
        }
        sData.byItem.clear();
        sData.bySpell.clear();
        sData.lootItems = {};
        sTrainerRows.clear();
        sQuestsBySpell.clear();
        sQuestsByItem.clear();
        sQuestTaught.clear();
        sData.hash = Fnv(h, uint32(GetConfig().showUnobtainable));

        sBuilt = true;

        LOG_INFO("server.loading", ">> mod-forever-journal: {} mounts, {} pets, {} toys, {} consumables, {} tabards and shirts, {} curiosities and {} trophy fish, and sources of {} items and {} spells for the Tofu tabs, in {} ms",
            shown[KIND_MOUNT], shown[KIND_PET], shown[KIND_TOY], shown[KIND_CONSUMABLE], shown[KIND_APPEARANCE], shown[KIND_CURIOSITY], shown[KIND_FISH], shown[KIND_ITEM], shown[KIND_SPELL], GetMSTimeDiffToNow(start));
    }

    uint32 Hash(uint32 seed)
    {
        return Fnv(seed, sData.hash);
    }

    uint8 ZoneEra(uint32 map, uint32 zone)
    {
        return WorldEra(map, zone);
    }

    // ---- requests -------------------------------------------------------------------------------

    namespace
    {
        bool ParseKind(std::string_view text, uint8& kind, uint8 kinds = KIND_COUNT)
        {
            for (uint8 k = 0; k < kinds; ++k)
                if (text.size() == 1 && text[0] == KIND_LETTERS[k])
                {
                    kind = k;
                    return true;
                }
            return false;
        }

        Entry const* FindEntry(std::vector<std::string_view> const& args, std::size_t at, uint8& kind)
        {
            uint32 id = 0;
            if (args.size() <= at + 1 || !ParseKind(args[at], kind) || !ParseUInt(args[at + 1], id))
                return nullptr;
            return Find(kind, id);
        }

        // A note, escaped, then cut to 200 bytes so its row fits one message (escaping can
        // triple a character): never inside a %XX or a UTF-8 character.
        std::string NoteText(std::string const& text)
        {
            constexpr std::size_t LIMIT = 200;
            std::string out = Escape(text, LIMIT);
            if (out.size() <= LIMIT)
                return out;
            std::size_t cut = LIMIT;
            if (out[cut - 1] == '%')
                cut -= 1;
            else if (out[cut - 2] == '%')
                cut -= 2;
            while (cut > 0 && (uint8(out[cut]) & 0xC0) == 0x80)
                --cut;
            out.resize(cut);
            return out;
        }

        std::string Row(Source const& s, std::size_t i)
        {
            uint32 placed = s.spot.placed ? 1 : 0;
            switch (s.kind)
            {
                case 'V':
                    return Acore::StringFormat("V,{},{},{},{},{},{},{},{},{},{},{}", i, s.id, s.a, s.b, s.c, s.items.empty() ? "-" : s.items,
                        s.reqState, placed, Escape(s.name, 40), Escape(s.where, 40), Escape(s.extra, 30));
                case 'D':
                    return Acore::StringFormat("D,{},{},{},{},{},{},{},{},{},{},{},{}", i, s.id, s.a, s.b, s.c, s.reqState, placed, s.d,
                        Escape(s.name, 40), Escape(s.where, 40), s.variant, Escape(s.extra, 40), BaseOf(s.id));
                case 'G':
                    return Acore::StringFormat("G,{},{},{},{},{},{},{},{},{},{},{}", i, s.id, s.a, s.b, s.c, s.reqState, placed,
                        Escape(s.name, 40), Escape(s.where, 40), s.variant, Escape(s.extra, 40));
                case 'P':
                    return Acore::StringFormat("P,{},{},{},{},{},{},{},{}", i, s.id, s.a, s.reqState, placed, Escape(s.name, 40),
                        Escape(s.where, 40), BaseOf(s.id));
                case 'F':
                    return Acore::StringFormat("F,{},{},{},{},{}", i, s.id, s.a, s.reqState, Escape(s.name, 40));
                case 'I':
                    return Acore::StringFormat("I,{},{},{}", i, s.id, s.a);
                case 'R':
                    return Acore::StringFormat("R,{},{}", i, s.a);
                case 'Q':
                    return Acore::StringFormat("Q,{},{},{},{},{},{},{},{},{}", i, s.id, s.a, s.reqState, placed, s.b,
                        Escape(s.name, 48), Escape(s.extra, 30), Escape(s.where, 30));
                case 'A':
                    return Acore::StringFormat("A,{},{}", i, s.id);
                case 'C':
                    return Acore::StringFormat("C,{},{},{},{},{},{},{},{}", i, s.id, s.a, s.b, Escape(s.name, 30), s.recipe,
                        s.reqSpell, s.reqState);
                case 'T':
                    return Acore::StringFormat("T,{},{},{},{},{},{},{},{},{}", i, s.a, s.b, s.c, s.reqState, placed, s.d,
                        Escape(s.name, 40), Escape(s.where, 40));
                case 'S':
                    return Acore::StringFormat("S,{},{},{},{}", i, s.id, s.a, s.reqState);
                case 'B':
                    return Acore::StringFormat("B,{},{},{},{},{},{},{},{}", i, s.id, s.a, s.reqState, placed,
                        Escape(s.name, 40), Escape(s.where, 40), Escape(s.extra, 40));
                case 'U':
                    return Acore::StringFormat("U,{},{},{},{},{},{},{},{},{},{}", i, s.a, s.b, s.c, s.team, s.reqState, placed,
                        s.d, Escape(s.name, 40), Escape(s.where, 40));
                case 'N':
                default:
                    return Acore::StringFormat("N,{},{}", i, NoteText(s.name));
            }
        }
    }

    namespace
    {
        // An entry's WD rows (W and JournalSources.h's Sources::Rows).
        std::vector<std::string> EntryRows(Entry const& e)
        {
            std::vector<std::string> rows;
            for (std::size_t i = 0; i < e.list.size(); ++i)
                rows.push_back(Row(e.list[i], i));
            std::size_t i = e.list.size();
            for (auto const& [letter, more] : e.more)
                rows.push_back(Acore::StringFormat("+,{},{},{}", i++, letter, more));
            return rows;
        }
    }

    void HandleCatalog(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        uint8 kind = 0;
        if (args.size() < 3 || !ParseKind(args[2], kind) || !IsCatalogKind(kind))
        {
            SendError(player, req, "bad");
            return;
        }
        std::vector<std::string> rows;
        rows.reserve(sData.entries[kind].size());
        for (Entry const& e : sData.entries[kind])
            rows.push_back(Acore::StringFormat("{},{},{},{},{},{},{},{},{}", e.id, e.creature, e.items.empty() ? 0 : e.items.front(),
                e.quality, e.flags, e.classMask, e.sources, e.reqState, e.category.empty() ? "-" : e.category));
        std::string const letter(1, KIND_LETTERS[kind]);
        Send(player, "CR:" + req + ":" + letter + ":" + std::to_string(rows.size()));
        SendRows(player, "CD:" + req, rows);
        Send(player, "CE:" + req);
    }

    void HandleSources(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        uint8 kind = 0;
        Entry const* e = FindEntry(args, 2, kind);
        if (!e)
        {
            SendError(player, req, "none");
            return;
        }
        std::vector<std::string> rows = EntryRows(*e);
        Send(player, "WR:" + req + ":" + std::string(1, KIND_LETTERS[kind]) + ":" + std::to_string(e->id) + ":" + std::to_string(rows.size()));
        SendRows(player, "WD:" + req, rows);
        Send(player, "WE:" + req);
    }

    // ---- Tofu: toys and consumables used (T2) ------------------------------------------------

    namespace
    {
        // Tofu (C15): the kinds the O command sends as held, used before, or on another character.
        constexpr std::array<uint8, 3> HELD_KINDS = { KIND_TOY, KIND_CURIOSITY, KIND_FISH };

        // Items each character used this run, so an answer shows a use before its row is written.
        // OnPlayerSpellCast runs on the map threads.
        std::mutex sUsedLock;
        std::unordered_map<uint32, std::unordered_set<uint32>> sUsedRun;

        std::vector<uint32> UsedThisRun(uint32 guid)
        {
            std::lock_guard<std::mutex> guard(sUsedLock);
            auto itr = sUsedRun.find(guid);
            return itr == sUsedRun.end() ? std::vector<uint32>() : std::vector<uint32>(itr->second.begin(), itr->second.end());
        }
    }

    // What is used from its page (a toy, a consumable, a curiosity, a fishing prize): used ones are recorded.
    bool TofuTracksUse(uint32 item)
    {
        return sBuilt && (Find(KIND_TOY, item) || Find(KIND_CONSUMABLE, item) || Find(KIND_CURIOSITY, item) || Find(KIND_FISH, item));
    }

    // Tofu (C8): an item that is collected by putting it in its trophy slot (TROPHY_KINDS, less what is used up). JournalTofuCollectTrophy.cpp asks; false until the catalog is built.
    bool TofuIsTrophyItem(uint32 item)
    {
        if (!sBuilt)
            return false;
        for (uint8 kind : TROPHY_KINDS)
            if (Entry const* e = Find(kind, item))
                return !(e->flags & ENTRY_USED);
        return false;
    }

    // True the first time this run the character uses the item.
    bool TofuMarkUsed(uint32 guid, uint32 item)
    {
        std::lock_guard<std::mutex> guard(sUsedLock);
        return sUsedRun[guid].insert(item).second;
    }

    void TofuForgetCharacter(uint32 guid)
    {
        std::lock_guard<std::mutex> guard(sUsedLock);
        sUsedRun.erase(guid);
    }

    // Tofu: toys are the account's and count once used, consumables count once eaten or drunk
    // (JournalCollections.cpp, end of file). The rows are "<item>,<state>[,<character>]":
    //   1  in this character's bags (or worn): it can be used
    //   0  only in this character's bank: collected, but it can't be used from there
    //   2  in the bags or bank of another of the account's characters (named)
    //   3  used before by one of the account's characters, held by none now (a used-up toy)
    //   4  a consumable this character has used
    //   5  a curiosity that is used up, used by one of the account's characters
    // Curiosities and trophy fish are sent like toys.
    // 0 and 1 are upstream's; an old addon reads 2 and 3 as collected, and lists no consumables.
    void HandleOwnedToys(Player* player, std::string const& req)
    {
        std::map<uint32, std::string> rows;
        for (uint8 kind : HELD_KINDS)
            for (Entry const& e : sData.entries[kind])
                if (!(e.flags & ENTRY_USED) && player->HasItemCount(e.id, 1, true))
                    rows[e.id] = Acore::StringFormat("{},{}", e.id, player->HasItemCount(e.id, 1, false) ? 1 : 0);
        auto send = [](Player* player, std::string const& req, std::map<uint32, std::string> const& rows)
        {
            std::vector<std::string> list;
            list.reserve(rows.size());
            for (auto const& [item, row] : rows)
                list.push_back(row);
            Send(player, "OR:" + req + ":" + std::to_string(list.size()));
            SendRows(player, "OD:" + req, list);
            Send(player, "OE:" + req);
        };
        if (sData.entries[KIND_TOY].empty() && sData.entries[KIND_CONSUMABLE].empty() && sData.entries[KIND_CURIOSITY].empty() && sData.entries[KIND_FISH].empty())
        {
            send(player, req, rows);
            return;
        }

        // One round trip: the toys the account's other characters hold, and everything the
        // account's characters have used. Items used this run are added from memory, so a use
        // shows before its row is written.
        static std::string const toyList = []
        {
            std::vector<uint32> ids;
            for (uint8 kind : HELD_KINDS)
                for (Entry const& e : sData.entries[kind])
                    if (!(e.flags & ENTRY_USED))
                        ids.push_back(e.id);
            return ids.empty() ? std::string("0") : IdList(ids, 0, ids.size());
        }();
        WorldSession* session = player->GetSession();
        ObjectGuid const guid = player->GetGUID();
        uint32 const account = session->GetAccountId();
        uint32 const me = guid.GetCounter();
        std::string query = Acore::StringFormat(
            "SELECT CAST(0 AS UNSIGNED), CAST(c.guid AS UNSIGNED), c.name, CAST(ii.itemEntry AS UNSIGNED) FROM characters c "
            "JOIN character_inventory ci ON ci.guid = c.guid JOIN item_instance ii ON ii.guid = ci.item "
            "WHERE c.account = {} AND c.guid <> {} AND ii.itemEntry IN ({}) "
            "UNION ALL SELECT CAST(1 AS UNSIGNED), CAST(u.guid AS UNSIGNED), c.name, CAST(u.item AS UNSIGNED) "
            "FROM mod_forever_journal_tofu_collections_used u JOIN characters c ON c.guid = u.guid WHERE c.account = {}",
            account, me, toyList, account);
        session->GetQueryProcessor().AddCallback(CharacterDatabase.AsyncQuery(query)
            .WithCallback([session, guid, req, rows, send, me](QueryResult result) mutable
            {
                Player* player = session->GetPlayer();
                if (!player || player->GetGUID() != guid)
                    return;
                std::map<uint32, std::pair<uint32, std::string>> elsewhere; // toy -> (guid, name)
                std::set<uint32> usedToys;
                std::set<uint32> consumed;
                std::set<uint32> usedUp;
                auto noteUse = [&](uint32 item, bool mine)
                {
                    for (uint8 kind : HELD_KINDS)
                        if (Entry const* e = Find(kind, item))
                        {
                            (e->flags & ENTRY_USED ? usedUp : usedToys).insert(item);
                            return;
                        }
                    if (mine && Find(KIND_CONSUMABLE, item))
                        consumed.insert(item);
                };
                if (result)
                    do
                    {
                        Field* f = result->Fetch();
                        uint32 kind = uint32(f[0].Get<uint64>());
                        uint32 owner = uint32(f[1].Get<uint64>());
                        std::string name = f[2].Get<std::string>();
                        uint32 item = uint32(f[3].Get<uint64>());
                        if (kind == 0)
                            elsewhere.try_emplace(item, owner, name);
                        else
                            noteUse(item, owner == me);
                    } while (result->NextRow());
                for (uint32 item : UsedThisRun(me))
                    noteUse(item, true);
                for (auto const& [item, who] : elsewhere)
                    if (!rows.count(item))
                        rows[item] = Acore::StringFormat("{},2,{}", item, Escape(who.second, 24));
                for (uint32 item : usedToys)
                    if (!rows.count(item))
                        rows[item] = Acore::StringFormat("{},3", item);
                for (uint32 item : consumed)
                    rows[item] = Acore::StringFormat("{},4", item);
                for (uint32 item : usedUp)
                    rows[item] = Acore::StringFormat("{},5", item);
                send(player, req, rows);
            }));
    }

    void HandleMapPin(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        uint8 kind = 0;
        uint32 index = 0;
        Entry const* e = FindEntry(args, 3, kind);
        if (!e || args.size() < 6 || !ParseUInt(args[5], index) || index >= e->list.size())
        {
            SendError(player, req, "none");
            return;
        }
        Source const& s = e->list[index];
        if (!s.spot.placed)
        {
            SendError(player, req, "none");
            return;
        }

        // The nearest spawn on the player's map of whoever the source names (any of a class's
        // trainers), leaving out creatures hostile to the player; else the spot the row shows.
        std::vector<uint32> creatures;
        std::vector<uint32> objects;
        switch (s.kind)
        {
            case 'V': case 'D': case 'P': creatures = { s.id, BaseOf(s.id) }; break;
            case 'G': objects = { s.id }; break;
            case 'T': case 'U': case 'B': creatures = s.trainers; break;
            case 'Q':
                if (s.at)
                    (s.atObject ? objects : creatures).push_back(s.at);
                break;
            default: break;
        }
        FactionTemplateEntry const* mine = player->GetFactionTemplateEntry();
        Spot spot = s.spot;
        std::string name = s.kind == 'Q' && !s.extra.empty() ? s.extra : s.name;
        float best = -1.0f;
        auto consider = [&](std::vector<Spawn> const& spawns, std::string const& who)
        {
            for (Spawn const& sp : spawns)
            {
                if (sp.map != player->GetMapId())
                    continue;
                float dist = player->GetExactDist2d(sp.x, sp.y);
                if (best >= 0.0f && dist >= best)
                    continue;
                best = dist;
                spot = { true, sp.map, sp.x, sp.y, sp.z, 0 };
                name = who;
            }
        };
        for (uint32 c : creatures)
        {
            CreatureTemplate const* t = sObjectMgr->GetCreatureTemplate(c);
            if (!t)
                continue;
            // The other faction's vendors, trainers and quest givers are no use; drops and
            // pockets come from creatures you fight anyway.
            FactionTemplateEntry const* theirs = sFactionTemplateStore.LookupEntry(t->faction);
            if ((s.kind == 'V' || s.kind == 'T' || s.kind == 'Q' || s.kind == 'U' || s.kind == 'B') && mine && theirs
                && theirs->IsHostileTo(*mine))
                continue;
            if (auto itr = sData.creatureSpawns.find(c); itr != sData.creatureSpawns.end())
                consider(itr->second, s.kind == 'Q' && !s.extra.empty() ? s.extra : t->Name);
        }
        for (uint32 o : objects)
            if (auto itr = sData.objectSpawns.find(o); itr != sData.objectSpawns.end())
                consider(itr->second, name);
        if (best >= 0.0f)
            spot.zone = ZoneAt(spot.map, spot.x, spot.y, spot.z);

        Index::SendPoi(player, spot.map, spot.x, spot.y, name);
        Send(player, "M:" + req + ":ok:" + Escape(Index::WhereText(player, spot.map, spot.x, spot.y, spot.zone), 120));
    }

    void HandleLive(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        uint8 kind = 0;
        Entry const* e = FindEntry(args, 2, kind);
        if (!e)
        {
            SendError(player, req, "none");
            return;
        }
        auto has = [e](char k) { return std::any_of(e->list.begin(), e->list.end(), [k](Source const& s) { return s.kind == k; }); };
        bool shop = sData.coinWallet && has('S');
        bool auction = sData.blackMarket && has('B') && !e->items.empty();
        uint32 bags = shop ? player->GetItemCount(ITEM_BOSS_COIN, false) : 0;
        if (!shop && !auction)
        {
            Send(player, "T:" + req + ":-1:0:0:0:0");
            return;
        }

        // One round trip for both: the wallet (no row = no coins) and the auction ending first.
        std::string wallet = shop ? Acore::StringFormat("(SELECT coins FROM mod_boss_coins_wallet WHERE account = {})",
            player->GetSession()->GetAccountId()) : "NULL";
        std::string bid = auction ? Acore::StringFormat("(SELECT CONCAT(IF(num_bids > 0, current_bid, min_bid), ',', num_bids, ',', "
            "CAST(end_time AS SIGNED) - UNIX_TIMESTAMP()) FROM mod_black_market_auction WHERE item IN ({}) "
            "AND end_time > UNIX_TIMESTAMP() ORDER BY end_time LIMIT 1)", IdList(e->items, 0, e->items.size())) : "NULL";
        WorldSession* session = player->GetSession();
        ObjectGuid const guid = player->GetGUID();
        session->GetQueryProcessor().AddCallback(CharacterDatabase.AsyncQuery(Acore::StringFormat("SELECT {}, {}", wallet, bid))
            .WithCallback([session, guid, req, shop, bags](QueryResult result)
            {
                Player* player = session->GetPlayer();
                if (!player || player->GetGUID() != guid)
                    return;
                int64 coins = shop ? 0 : -1;
                std::string auctionText = "0:0:0";
                if (result)
                {
                    Field* f = result->Fetch();
                    if (shop && !f[0].IsNull())
                        coins = f[0].Get<int64>();
                    // "<bid>,<bids>,<seconds left>", all numbers
                    if (!f[1].IsNull())
                    {
                        std::string text = f[1].Get<std::string>();
                        if (std::count(text.begin(), text.end(), ',') == 2
                            && text.find_first_not_of("0123456789,") == std::string::npos)
                        {
                            std::replace(text.begin(), text.end(), ',', ':');
                            auctionText = text;
                        }
                    }
                }
                Send(player, Acore::StringFormat("T:{}:{}:{}:{}", req, coins, bags, auctionText));
            }));
    }
}

// ---- Tofu: JournalSources.h ---------------------------------------------------------------------

namespace Journal::Sources
{
    using namespace Journal::Collections;

    void AddProvider(Provider provider)
    {
        if (provider)
            Providers().push_back(std::move(provider));
    }

    bool Ready()
    {
        return sBuilt;
    }

    bool Has(Kind kind, uint32 id)
    {
        return uint8(kind) < uint8(KIND_COUNT) && Find(kind, id);
    }

    uint32 SourceBits(Kind kind, uint32 id)
    {
        Entry const* e = uint8(kind) < uint8(KIND_COUNT) ? Find(kind, id) : nullptr;
        return e ? e->sources : 0;
    }

    std::vector<std::string> Rows(Kind kind, uint32 id)
    {
        Entry const* e = uint8(kind) < uint8(KIND_COUNT) ? Find(kind, id) : nullptr;
        return e ? EntryRows(*e) : std::vector<std::string>();
    }

    std::vector<uint32> Places(Kind kind, uint32 id)
    {
        std::vector<uint32> out;
        Entry const* e = uint8(kind) < uint8(KIND_COUNT) ? Find(kind, id) : nullptr;
        if (!e)
            return out;
        for (Source const& s : e->list)
        {
            uint32 place = 0;
            if (s.kind == 'F')
                place = s.id;
            else if (s.spot.placed)
            {
                MapEntry const* map = sMapStore.LookupEntry(s.spot.map);
                place = map && map->Instanceable() ? INSTANCE_PLACE + s.spot.map : s.spot.zone;
            }
            if (place && std::find(out.begin(), out.end(), place) == out.end())
                out.push_back(place);
        }
        return out;
    }

    std::vector<SourceSpot> Spots(Kind kind, uint32 id)
    {
        std::vector<SourceSpot> out;
        Entry const* e = uint8(kind) < uint8(KIND_COUNT) ? Find(kind, id) : nullptr;
        if (!e)
            return out;
        for (std::size_t i = 0; i < e->list.size(); ++i)
            if (Spot const& spot = e->list[i].spot; spot.placed && spot.zone)
                out.push_back({ uint32(i), spot.map, spot.zone, spot.x, spot.y });
        return out;
    }

    uint8 TeamOf(Kind kind, uint32 id)
    {
        Entry const* e = uint8(kind) < uint8(KIND_COUNT) ? Find(kind, id) : nullptr;
        if (!e || e->list.empty())
            return 0;
        uint8 team = 0;
        for (Source const& s : e->list)
        {
            // A quest that names no races can still be one faction's by who gives it, which Quests knows.
            uint32 side = s.b, zone = 0;
            int8 listed = -1;
            if (s.kind == 'Q' && Journal::Quests::PlaceOf(s.id, zone, listed) && listed != -1)
                side = listed == TEAM_ALLIANCE ? 1 : 2;
            if (s.kind != 'Q' || !side || (team && team != side))
                return 0;
            team = uint8(side);
        }
        return team;
    }
}

namespace Journal::Era
{
    using namespace Journal::Collections;

    bool On()
    {
        return GetConfig().progressionEnabled && GetConfig().eraLocks;
    }

    uint8 State(Player* player)
    {
        return ProgressionState(player);
    }

    bool Locked(Player* player, uint8 era)
    {
        return State(player) < era;
    }

    uint8 Map(uint32 map)
    {
        return Index::MapEra(map);
    }

    uint8 Zone(uint32 map, uint32 zone)
    {
        return Collections::ZoneEra(map, zone);
    }

    uint8 Skill(uint32 skillLevel)
    {
        return On() ? SkillEra(skillLevel) : 0;
    }

    uint8 Achievement(uint32 achievementId)
    {
        // Worked out once per achievement; asked from the world thread and from map threads alike.
        static std::mutex lock;
        static std::unordered_map<uint32, uint8> memo;
        std::lock_guard<std::mutex> guard(lock);
        return AchievementEra(achievementId, memo, true);
    }

    uint8 Of(Sources::Kind kind, uint32 id)
    {
        Entry const* e = uint8(kind) < uint8(KIND_COUNT) ? Find(kind, id) : nullptr;
        return e ? e->reqState : 0;
    }

    uint8 Mount(uint32 spell)
    {
        return Of(Sources::KIND_MOUNT, spell);
    }

    uint8 Pet(uint32 spell)
    {
        return Of(Sources::KIND_PET, spell);
    }

    uint8 Toy(uint32 item)
    {
        return Of(Sources::KIND_TOY, item);
    }
}

// ---- Tofu: recording toy and consumable use (T2) --------------------------------------------------

class JournalTofuCollectionsPlayerScript : public PlayerScript
{
public:
    JournalTofuCollectionsPlayerScript() : PlayerScript("JournalTofuCollectionsPlayerScript",
        {
            PLAYERHOOK_ON_SPELL_CAST,
            PLAYERHOOK_ON_DELETE
        }) { }

    // A spell cast from an item (eating, drinking, a toy's use, a trinket put on and used): the
    // first use of a toy or consumable is written, once per character and item. Random and
    // addclass bots are never recorded; the account's own altbots are.
    void OnPlayerSpellCast(Player* player, Spell* spell, bool /*skipCheck*/) override
    {
        Item* item = spell ? spell->m_CastItem : nullptr;
        if (!item || !player)
            return;
        uint32 const entry = item->GetEntry();
        if (!Journal::Collections::TofuTracksUse(entry))
            return;
#ifdef TOFU_COLLECTIONS_HAS_PLAYERBOTS
        if (sRandomPlayerbotMgr.IsRandomBot(player) || sRandomPlayerbotMgr.IsAddclassBot(player))
            return;
#endif
        uint32 const guid = player->GetGUID().GetCounter();
        if (!Journal::Collections::TofuMarkUsed(guid, entry))
            return;
        CharacterDatabase.Execute("INSERT IGNORE INTO mod_forever_journal_tofu_collections_used (guid, item, first_used) "
            "VALUES ({}, {}, UNIX_TIMESTAMP())", guid, entry);
    }

    void OnPlayerDelete(ObjectGuid guid, uint32 /*accountId*/) override
    {
        CharacterDatabase.Execute("DELETE FROM mod_forever_journal_tofu_collections_used WHERE guid = {}", guid.GetCounter());
        Journal::Collections::TofuForgetCharacter(guid.GetCounter());
    }
};

void AddJournalTofuCollectTrophy(); // JournalTofuCollectTrophy.cpp (C8)

void AddJournalTofuCollections()
{
    new JournalTofuCollectionsPlayerScript();
    AddJournalTofuCollectTrophy();
}
