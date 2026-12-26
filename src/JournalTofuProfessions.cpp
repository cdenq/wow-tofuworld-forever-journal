/*
 * mod-forever-journal, Tofu Worldview fork: the Professions tab (recipes, who knows them, and the crafting queue), server side. Addon side: addon/Journal/TofuProfessions.lua. The recipe list is shared with the profession achievements (JournalTofuProfessions.h).
 *
 * Every recipe of every profession comes from the server's own data at each start, never from a fixed list (Chris, 2026-12-26): SkillLineAbility and Spell as the server has them loaded, trainer_spell, the recipe items, and skill_discovery_template. A recipe is a SkillLineAbility spell with SPELL_ATTR0_IS_TRADESKILL (what the client lists in its tradeskill window). The sources of each recipe (trainers, quests, and every source of the items that teach it) come from the collections' lookup (JournalSources.h): every recipe spell is added with a provider at startup, and the addon asks for one recipe's sources with the upstream W command, kind S (a poison's: kind I).
 *
 * Who knows what is read from the account's characters each time the addon asks (Journal::Account) and kept nowhere, so a recipe leaves the count with the character or the profession.
 *
 * Faction: a recipe is one faction's when its SkillLineAbility rows, or all the items that teach it, take only that faction's races, or when ONE_FACTION says so for what the data does not show. Unobtainable: MISSING names the recipes nobody can learn; one counts again by itself at the next start once the lookup finds a source for it.
 *
 * Era locks: a recipe's era is the later of its sources' era (Era::Of, kind spell) and the era of the skill it needs (Era::Skill). A locked recipe is sent like any other with the locked flag, so the tab always lists it (grayed out) and shows it as usual once the character's stage reaches it.
 *
 *   PROF:<req>                 -> PROFR:<req>:<rows>:<progression state>, PROFD rows, PROFE
 *       S,<skill>,<group>,<value>,<max>,<name>   each profession of the tab; group 1 Primary, 2 Secondary, 3 Other; value and max 0 for one the character doesn't have
 *       V,<skill>,<view>,<neutral known>,<neutral>,<Horde known>,<Horde>,<Alliance known>,<Alliance>   what a view (C, E, A, H) counts; no C row for a profession the character doesn't have
 *       U,<count>                                the recipes nobody can learn
 *   PROFL:<req>:<skill>        -> PROFLR:<req>:<rows>:<skill>, PROFLD rows, PROFLE
 *       C,<guid>,<name>,<class>,<team A/H>,<value>,<max>   a character of the account that knows one of the rows after it; known by counts these from 1
 *       P,<name>                                 a place where a source of the rows after it is (a zone, an instance, or Trainers); places counts these from 1
 *       R,<spell>,<item>,<count>,<learn at>,<yellow>,<gray>,<flags>,<era>,<source bits>,<reagents>,<faction A/H/->,<known by>,<places>
 *           item       the item it makes (0: it makes none, an enchant or a research spell); count, how many one craft makes
 *           learn at   the skill it can be learned at; orange below yellow, green from (yellow + gray) / 2, gray from gray
 *           flags      1 the character knows it, 2 locked by the character's era, 4 learned on its own with the skill, 8 found by discovery (skill_discovery_template), 16 not for the character's faction, race, or class
 *           era        mod-individual-progression's state it opens at (0 when era locks are off)
 *           source bits  Journal::Sources::SourceBits (vendor 0x1, drop 0x2, quest 0x4, ..., trainer 0x20; JournalSources.h)
 *           reagents   <item>*<count> joined by '/', or - for none
 *           known by   the C rows' numbers joined by '/', or - for nobody
 *           places     the P rows' numbers joined by '/', or - for none
 *       O,<item>,<rogue level>,<era>,<source bits>,<known by>,<name>   skill 40, Poisons: known by a rogue of that level
 *       M,<spell>,<skill>,<item>,<why 1 no teacher, 2 its recipe item has no source>,<makes 1 a finished thing, 2 a thing that does nothing, 3 something else than its name>,<known by>   skill 0: the ones nobody can learn
 *
 * Released under the MIT License.
 */

#include "JournalTofuProfessions.h"

#include "Journal.h"
#include "JournalAccount.h"
#include "JournalSources.h"
#include "JournalTofu.h"
#include "DBCStores.h"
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
#include <algorithm>
#include <array>
#include <map>
#include <memory>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace
{
    using namespace Journal;
    using namespace Journal::Recipes;

    enum RecipeFlags : uint32
    {
        RECIPE_KNOWN     = 0x1,
        RECIPE_LOCKED    = 0x2,
        RECIPE_AUTO      = 0x4,
        RECIPE_DISCOVERY = 0x8,
        RECIPE_NOT_YOURS = 0x10,
    };

    constexpr uint32 RACES_ALLIANCE = 1101;
    constexpr uint32 RACES_HORDE = 690;
    constexpr uint32 RACES_ALL = RACES_ALLIANCE | RACES_HORDE;
    constexpr std::size_t MAX_PLACES = 6;       // of one recipe, in the list by place
    constexpr uint32 CLASS_MASK_ROGUE = 1u << (CLASS_ROGUE - 1);

    // Recipes of one faction whose items don't say so: bound items that only one side's Winter Veil and Pilgrim's Bounty vendors sell.
    struct OneFaction { uint32 spell; TeamId team; };
    constexpr OneFaction ONE_FACTION[] =
    {
        { 44950, TEAM_HORDE }, { 44958, TEAM_ALLIANCE },    // Green and Red Winter Clothes
        { 62044, TEAM_ALLIANCE }, { 62045, TEAM_ALLIANCE }, { 62049, TEAM_ALLIANCE }, { 62050, TEAM_ALLIANCE }, { 62051, TEAM_ALLIANCE },    // the Bountiful Cookbook's
        { 66034, TEAM_HORDE }, { 66035, TEAM_HORDE }, { 66036, TEAM_HORDE }, { 66037, TEAM_HORDE }, { 66038, TEAM_HORDE },
    };

    // The recipes nobody can learn here, traced through every trainer, loot, vendor, quest, and script source on 2026-12-26 (claude/cj/professions.md, Unobtainable recipes).
    struct MissingRecipe { uint32 spell; Missing why; Product product; };
    constexpr MissingRecipe MISSING[] =
    {
        { 2336, Missing::TEACHER, Product::EMPTY },         // Elixir of Tongues
        { 17579, Missing::TEACHER, Product::FINISHED },     // Greater Holy Protection Potion
        { 54020, Missing::TEACHER, Product::EMPTY },        // Transmute: Eternal Might
        { 2671, Missing::TEACHER, Product::FINISHED },      // Rough Bronze Bracers
        { 8366, Missing::TEACHER, Product::FINISHED },      // Ironforge Chain
        { 8368, Missing::TEACHER, Product::FINISHED },      // Ironforge Gauntlets
        { 9942, Missing::TEACHER, Product::FINISHED },      // Mithril Scale Gloves
        { 16960, Missing::TEACHER, Product::FINISHED },     // Thorium Greatsword
        { 16965, Missing::TEACHER, Product::FINISHED },     // Bleakwood Hew
        { 16967, Missing::TEACHER, Product::FINISHED },     // Inlaid Thorium Hammer
        { 16980, Missing::TEACHER, Product::FINISHED },     // Rune Edge
        { 16986, Missing::TEACHER, Product::FINISHED },     // Blood Talon
        { 16987, Missing::TEACHER, Product::FINISHED },     // Darkspear
        { 43549, Missing::ITEM, Product::FINISHED },        // Heavy Copper Longsword
        { 28021, Missing::TEACHER, Product::FINISHED },     // Arcane Dust
        { 44612, Missing::TEACHER, Product::FINISHED },     // Enchant Gloves - Greater Blasting
        { 62257, Missing::ITEM, Product::FINISHED },        // Enchant Weapon - Titanguard
        { 12720, Missing::TEACHER, Product::EMPTY },        // Goblin "Boom" Box
        { 12722, Missing::TEACHER, Product::EMPTY },        // Goblin Radio
        { 12900, Missing::TEACHER, Product::MIXED_UP },     // Mobile Alarm: its use is Explosive Sheep's
        { 12904, Missing::TEACHER, Product::EMPTY },        // Gnomish Ham Radio
        { 30342, Missing::TEACHER, Product::FINISHED },     // Red Smoke Flare
        { 30343, Missing::TEACHER, Product::FINISHED },     // Blue Smoke Flare
        { 30549, Missing::ITEM, Product::FINISHED },        // Critter Enlarger
        { 30561, Missing::TEACHER, Product::FINISHED },     // Goblin Tonk Controller
        { 30573, Missing::TEACHER, Product::FINISHED },     // Gnomish Tonk Controller
        { 67790, Missing::TEACHER, Product::MIXED_UP },     // Dimensional Folder: K3 makes Wormhole Generator: Northrend, which 67920 teaches
        { 57231, Missing::TEACHER, Product::MIXED_UP },     // Death Knight Glyph 25 makes Glyph of Aimed Shot
        { 25614, Missing::TEACHER, Product::FINISHED },     // Silver Rose Pendant
        { 26918, Missing::TEACHER, Product::FINISHED },     // Arcanite Sword Pendant
        { 26920, Missing::TEACHER, Product::FINISHED },     // Blood Crown
        { 32810, Missing::TEACHER, Product::FINISHED },     // Primal Stone Statue
        { 53857, Missing::ITEM, Product::FINISHED },        // Mystic Sun Crystal
        { 53865, Missing::ITEM, Product::FINISHED },        // Mysterious Shadow Crystal
        { 53875, Missing::ITEM, Product::FINISHED },        // Resplendent Huge Citrine
        { 53879, Missing::ITEM, Product::FINISHED },        // Lucent Huge Citrine
        { 53884, Missing::ITEM, Product::FINISHED },        // Durable Huge Citrine
        { 53888, Missing::ITEM, Product::FINISHED },        // Empowered Huge Citrine
        { 53919, Missing::ITEM, Product::FINISHED },        // Steady Dark Jade
        { 53924, Missing::ITEM, Product::FINISHED },        // Turbid Dark Jade
        { 53929, Missing::ITEM, Product::FINISHED },        // Opaque Dark Jade
        { 53932, Missing::ITEM, Product::FINISHED },        // Tense Dark Jade
        { 53933, Missing::ITEM, Product::FINISHED },        // Shattered Dark Jade
        { 53943, Missing::ITEM, Product::FINISHED },        // Stormy Chalcedony
        { 10550, Missing::TEACHER, Product::FINISHED },     // Nightscape Cloak
        { 19106, Missing::ITEM, Product::FINISHED },        // Onyxia Scale Breastplate
        { 55243, Missing::TEACHER, Product::FINISHED },     // Bracers of Deflection
        { 7636, Missing::TEACHER, Product::FINISHED },      // Green Woolen Robe
        { 8778, Missing::TEACHER, Product::FINISHED },      // Boots of Darkness
        { 12062, Missing::TEACHER, Product::FINISHED },     // Stormcloth Pants
        { 12063, Missing::TEACHER, Product::FINISHED },     // Stormcloth Gloves
        { 12068, Missing::TEACHER, Product::FINISHED },     // Stormcloth Vest
        { 12083, Missing::TEACHER, Product::FINISHED },     // Stormcloth Headband
        { 12087, Missing::TEACHER, Product::FINISHED },     // Stormcloth Shoulders
        { 12090, Missing::TEACHER, Product::FINISHED },     // Stormcloth Boots
        { 31461, Missing::ITEM, Product::FINISHED },        // Heavy Netherweave Net
        { 36665, Missing::TEACHER, Product::FINISHED },     // Netherflame Robe
        { 36667, Missing::TEACHER, Product::FINISHED },     // Netherflame Belt
        { 36668, Missing::TEACHER, Product::FINISHED },     // Netherflame Boots
        { 36669, Missing::TEACHER, Product::FINISHED },     // Lifeblood Leggings
        { 36670, Missing::TEACHER, Product::FINISHED },     // Lifeblood Belt
        { 36672, Missing::TEACHER, Product::FINISHED },     // Lifeblood Bracers
        { 56048, Missing::TEACHER, Product::FINISHED },     // Duskweave Boots
    };

    struct Poison
    {
        uint32 item = 0;
        uint32 level = 0;
        uint8 era = 0;
    };

    // Written once at startup (Build), read by any thread after it.
    std::map<uint32, std::vector<Recipe>> sRecipes;                         // by skill line
    std::unordered_map<uint32, std::pair<uint32, std::size_t>> sBySpell;    // spell -> its skill and place there
    std::unordered_map<uint32, std::vector<std::string>> sPlaces;           // recipe spell -> where its sources are, already escaped
    std::vector<Poison> sPoisons;                                           // by level, then item
    std::vector<uint32> sSpells;                                            // every recipe, for the account's query

    Profession const* ProfessionOf(uint32 skill)
    {
        for (Profession const& p : PROFESSIONS)
            if (p.skill == skill)
                return &p;
        return nullptr;
    }

    // The recipe spells of the tab's professions, for the provider (before the source lookup) and the list (after it).
    template <typename Fn>
    void ForEachRecipe(Fn&& fn)
    {
        for (uint32 i = 0; i < sSkillLineAbilityStore.GetNumRows(); ++i)
        {
            SkillLineAbilityEntry const* ability = sSkillLineAbilityStore.LookupEntry(i);
            SpellInfo const* info = ability && ProfessionOf(ability->SkillLine) ? sSpellMgr->GetSpellInfo(ability->Spell) : nullptr;
            if (info && info->HasAttribute(SPELL_ATTR0_IS_TRADESKILL))
                fn(ability, info);
        }
    }

    // A rogue's poison: a consumable for rogues alone that puts a temporary enchant on a weapon.
    bool IsPoison(ItemTemplate const& item)
    {
        if (item.Class != ITEM_CLASS_CONSUMABLE || item.AllowableClass != CLASS_MASK_ROGUE)
            return false;
        return std::any_of(std::begin(item.Spells), std::end(item.Spells), [](_Spell const& s)
        {
            SpellInfo const* info = s.SpellId > 0 ? sSpellMgr->GetSpellInfo(uint32(s.SpellId)) : nullptr;
            return info && info->HasEffect(SPELL_EFFECT_ENCHANT_ITEM_TEMPORARY);
        });
    }

    // What the data says about learning a spell: the lowest skill, and the races that can.
    struct Lesson
    {
        uint32 skill = 0;       // 0: nothing says
        uint32 races = 0;
        void Add(uint32 rank, uint32 raceMask)
        {
            if (rank && (!skill || rank < skill))
                skill = rank;
            races |= raceMask;
        }
    };

    using Lessons = std::unordered_map<uint32, Lesson>;

    // A spell, and what it teaches when it is one that teaches.
    template <typename Fn>
    void ForTaught(uint32 spell, Fn&& fn)
    {
        fn(spell);
        if (SpellInfo const* info = sSpellMgr->GetSpellInfo(spell))
            for (SpellEffectInfo const& eff : info->Effects)
                if (eff.Effect == SPELL_EFFECT_LEARN_SPELL && eff.TriggerSpell)
                    fn(eff.TriggerSpell);
    }

    Lessons ReadLessons()
    {
        Lessons lessons;
        if (QueryResult result = WorldDatabase.Query("SELECT CAST(`SpellId` AS UNSIGNED), CAST(MIN(`ReqSkillRank`) AS UNSIGNED) FROM `trainer_spell` GROUP BY `SpellId`"))
            do
            {
                uint32 const rank = std::max<uint32>(1, uint32((*result)[1].Get<uint64>()));
                ForTaught(uint32((*result)[0].Get<uint64>()), [&](uint32 spell) { lessons[spell].Add(rank, RACES_ALL); });
            } while (result->NextRow());
        for (auto const& [id, item] : *sObjectMgr->GetItemTemplateStore())
        {
            if (item.Class != ITEM_CLASS_RECIPE)
                continue;
            uint32 const races = item.AllowableRace & RACES_ALL;
            for (_Spell const& s : item.Spells)
                if (s.SpellId > 0)
                    ForTaught(uint32(s.SpellId), [&](uint32 spell) { lessons[spell].Add(item.RequiredSkillRank, races ? races : RACES_ALL); });
        }
        return lessons;
    }

    int8 TeamOfRaces(uint32 races)
    {
        if (!races || ((races & RACES_ALLIANCE) && (races & RACES_HORDE)))
            return BOTH_TEAMS;
        return (races & RACES_HORDE) ? TEAM_HORDE : TEAM_ALLIANCE;
    }

    // Where a recipe's sources are, each place once, the first few: from the rows the W command would send (JournalCollections.cpp), whose place is at a fixed field of each kind.
    std::vector<std::string> PlacesOf(uint32 spell)
    {
        std::vector<std::string> out;
        for (std::string const& row : Sources::Rows(Sources::KIND_SPELL, spell))
        {
            std::size_t field = 0;
            switch (row.empty() ? ' ' : row[0])
            {
                case 'V': case 'D': case 'U': field = 10; break;
                case 'G': case 'Q': field = 9; break;
                case 'P': case 'B': field = 7; break;
                case 'F': field = 5; break;
                case 'T': break;    // any of its trainers
                default: continue;
            }
            std::string place = "Trainers";
            if (field)
            {
                std::size_t from = 0;
                for (std::size_t i = 0; i < field && from != std::string::npos; ++i)
                    if ((from = row.find(',', from)) != std::string::npos)
                        ++from;
                if (from == std::string::npos)
                    continue;
                place = row.substr(from, row.find(',', from) - from);
            }
            if (!place.empty() && place != "-" && out.size() < MAX_PLACES && std::find(out.begin(), out.end(), place) == out.end())
                out.push_back(std::move(place));
        }
        return out;
    }

    // After the Journal's own startup, which runs the source lookup.
    void Build()
    {
        sRecipes.clear();
        sBySpell.clear();
        sPlaces.clear();
        sPoisons.clear();
        sSpells.clear();

        std::map<uint32, std::map<uint32, Recipe>> found;   // by skill, by spell
        ForEachRecipe([&](SkillLineAbilityEntry const* ability, SpellInfo const* info)
        {
            auto [itr, added] = found[ability->SkillLine].try_emplace(info->Id);
            Recipe& r = itr->second;
            // One row for each group of classes or races that learns it its own way (First Aid's: Death Knights with the skill, everyone else at a trainer).
            r.ways.push_back({ ability->RaceMask, ability->ClassMask, ability->AcquireMethod == SKILL_LINE_ABILITY_LEARNED_ON_SKILL_VALUE || ability->AcquireMethod == SKILL_LINE_ABILITY_LEARNED_ON_SKILL_LEARN });
            if (!added)
                return;
            r.spell = info->Id;
            r.learnAt = ability->MinSkillLineRank;
            r.yellow = ability->TrivialSkillLineRankLow;
            r.gray = ability->TrivialSkillLineRankHigh;
            for (SpellEffectInfo const& eff : info->Effects)
                if ((eff.Effect == SPELL_EFFECT_CREATE_ITEM || eff.Effect == SPELL_EFFECT_CREATE_ITEM_2) && eff.ItemType)
                {
                    r.item = eff.ItemType;
                    r.count = uint32(std::max(1, eff.BasePoints + 1));
                    break;
                }
            for (uint8 i = 0; i < MAX_SPELL_REAGENTS; ++i)
                if (info->Reagent[i] > 0 && info->ReagentCount[i])
                {
                    if (!r.reagents.empty())
                        r.reagents += '/';
                    r.reagents += std::to_string(info->Reagent[i]) + "*" + std::to_string(info->ReagentCount[i]);
                }
        });

        struct Discovery { uint32 by = 0; uint32 skill = 0; };
        std::unordered_map<uint32, Discovery> discoveries;
        if (QueryResult result = WorldDatabase.Query("SELECT CAST(`spellId` AS UNSIGNED), CAST(`reqSpell` AS UNSIGNED), CAST(`reqSkillValue` AS UNSIGNED) FROM `skill_discovery_template`"))
            do
            {
                // Listed more than once: the ordinary way over the Book of Glyph Mastery's comes with the lower skill.
                Discovery const d{ uint32((*result)[1].Get<uint64>()), uint32((*result)[2].Get<uint64>()) };
                auto [itr, added] = discoveries.try_emplace(uint32((*result)[0].Get<uint64>()), d);
                if (!added && d.skill < itr->second.skill)
                    itr->second = d;
            } while (result->NextRow());

        Lessons const lessons = ReadLessons();
        std::map<uint32, MissingRecipe> missing;
        for (MissingRecipe const& m : MISSING)
            missing.emplace(m.spell, m);

        std::size_t gone = 0, total = 0;
        std::string back;
        for (auto& [skill, bySpell] : found)
        {
            std::vector<Recipe>& list = sRecipes[skill];
            for (auto& [spell, r] : bySpell)
            {
                uint32 races = 0;
                for (Way const& way : r.ways)
                    races |= way.raceMask ? way.raceMask & RACES_ALL : RACES_ALL;
                r.team = TeamOfRaces(races);
                if (auto itr = lessons.find(spell); itr != lessons.end())
                {
                    if (itr->second.skill)
                        r.learnAt = itr->second.skill;
                    if (r.team == BOTH_TEAMS)
                        r.team = TeamOfRaces(itr->second.races);
                }
                for (OneFaction const& one : ONE_FACTION)
                    if (one.spell == spell)
                        r.team = int8(one.team);
                if (auto itr = discoveries.find(spell); itr != discoveries.end())
                {
                    r.discovery = true;
                    r.discoveredBy = itr->second.by;
                    if (itr->second.skill && lessons.find(spell) == lessons.end())
                        r.learnAt = itr->second.skill;
                }
                bool const sourced = r.discovery || (Sources::Ready() && Sources::SourceBits(Sources::KIND_SPELL, spell));
                if (auto itr = missing.find(spell); itr != missing.end())
                {
                    if (sourced)
                        back += (back.empty() ? "" : ", ") + std::to_string(spell);
                    else
                    {
                        r.missing = itr->second.why;
                        r.product = itr->second.product;
                    }
                }
                r.era = std::max(Era::Of(Sources::KIND_SPELL, spell), Era::Skill(r.learnAt));
                gone += r.missing != Missing::NOT;
                total += r.missing == Missing::NOT;
                sPlaces[spell] = PlacesOf(spell);
                sSpells.push_back(spell);
                list.push_back(std::move(r));
            }
            std::sort(list.begin(), list.end(), [](Recipe const& a, Recipe const& b) { return a.learnAt != b.learnAt ? a.learnAt < b.learnAt : a.spell < b.spell; });
            for (std::size_t i = 0; i < list.size(); ++i)
                sBySpell[list[i].spell] = { skill, i };
        }

        for (auto const& [id, item] : *sObjectMgr->GetItemTemplateStore())
            if (IsPoison(item))
                sPoisons.push_back({ id, item.RequiredLevel, Era::Of(Sources::KIND_ITEM, id) });
        std::sort(sPoisons.begin(), sPoisons.end(), [](Poison const& a, Poison const& b) { return a.level != b.level ? a.level < b.level : a.item < b.item; });

        LOG_INFO("module", "mod-forever-journal: Professions: {} recipes that can be learned, {} that nobody can, and {} poisons", total, gone, sPoisons.size());
        if (!back.empty())
            LOG_INFO("module", "mod-forever-journal: Professions: these recipes have a source now and count again; take them out of MISSING (JournalTofuProfessions.cpp): {}", back);
    }

    // Which recipes a view lists, and whose knowledge counts there.
    struct ViewOf { char letter; Account::View view; int8 team; };
    constexpr std::array<ViewOf, 4> VIEWS = { { { 'C', Account::View::CHARACTER, BOTH_TEAMS }, { 'E', Account::View::ACCOUNT, BOTH_TEAMS }, { 'A', Account::View::ALLIANCE, TEAM_ALLIANCE }, { 'H', Account::View::HORDE, TEAM_HORDE } } };

    bool ForPlayer(Player* player, Recipe const& r)
    {
        if (r.team != BOTH_TEAMS && r.team != int8(player->GetTeamId(true)))
            return false;
        return r.For(player->getRaceMask(), player->getClassMask());
    }

    bool HasProfession(Player* player, uint32 skill)
    {
        return skill == POISONS ? player->getClass() == CLASS_ROGUE : player->HasSkill(skill);
    }

    std::string SkillName(uint32 skill)
    {
        SkillLineEntry const* entry = sSkillLineStore.LookupEntry(skill);
        return entry ? std::string(DbcString(entry->name)) : ("Skill " + std::to_string(skill));
    }

    // The highest rogue of a view, 0 for none.
    uint8 RogueLevel(Account::Snapshot const& snap, Account::View view)
    {
        uint8 level = 0;
        for (Account::Character const& ch : snap.characters)
            if (ch.cls == CLASS_ROGUE && snap.InView(ch.guid, view))
                level = std::max(level, ch.level);
        return level;
    }

    void HandleList(Player* player, std::string const& req)
    {
        Account::Load(player, { { Account::KIND_SPELL, sSpells } }, [req](Player* viewer, Account::Snapshot const& snap)
        {
            if (!viewer)
                return;
            std::vector<std::string> rows;
            for (Profession const& p : PROFESSIONS)
            {
                bool const mine = HasProfession(viewer, p.skill);
                bool const trained = mine && p.skill != POISONS;
                rows.push_back("S," + std::to_string(p.skill) + "," + std::to_string(uint32(p.group)) + "," + std::to_string(trained ? viewer->GetSkillValue(p.skill) : 0) + "," + std::to_string(trained ? viewer->GetMaxSkillValue(p.skill) : 0) + "," + Escape(SkillName(p.skill), 40));
                for (ViewOf const& v : VIEWS)
                {
                    if (v.view == Account::View::CHARACTER && !mine)
                        continue;
                    // Known and all: neutral, Horde, Alliance.
                    std::array<std::pair<uint32, uint32>, 3> counts = {};
                    if (p.skill == POISONS)
                    {
                        uint8 const level = RogueLevel(snap, v.view);
                        for (Poison const& poison : sPoisons)
                        {
                            counts[0].first += level && poison.level <= level;
                            ++counts[0].second;
                        }
                    }
                    else
                        for (Recipe const& r : Of(p.skill))
                        {
                            if (r.missing != Missing::NOT || (v.team != BOTH_TEAMS && r.team != BOTH_TEAMS && r.team != v.team) || (v.view == Account::View::CHARACTER && !ForPlayer(viewer, r)))
                                continue;
                            auto& [known, all] = counts[r.team == BOTH_TEAMS ? 0 : r.team == TEAM_HORDE ? 1 : 2];
                            known += snap.Has(Account::KIND_SPELL, r.spell, v.view);
                            ++all;
                        }
                    std::string row = "V," + std::to_string(p.skill) + "," + v.letter;
                    for (auto const& [known, all] : counts)
                        row += "," + std::to_string(known) + "," + std::to_string(all);
                    rows.push_back(std::move(row));
                }
            }
            std::size_t gone = 0;
            for (auto const& [skill, list] : sRecipes)
                gone += std::count_if(list.begin(), list.end(), [](Recipe const& r) { return r.missing != Missing::NOT; });
            rows.push_back("U," + std::to_string(gone));
            Send(viewer, "PROFR:" + req + ":" + std::to_string(rows.size()) + ":" + std::to_string(uint32(Era::State(viewer))));
            SendRows(viewer, "PROFD:" + req, rows);
            Send(viewer, "PROFE:" + req);
        });
    }

    // The characters named in one answer, numbered from 1 as they come up.
    class Knowers
    {
    public:
        explicit Knowers(Account::Snapshot const& snap) : _snap(snap) { }

        std::string Of(uint32 spell)
        {
            std::string out;
            if (std::vector<Account::Done> const* who = _snap.Who(Account::KIND_SPELL, spell))
                for (Account::Done const& d : *who)
                    Add(out, d.guid);
            return out.empty() ? "-" : out;
        }

        std::string Rogues(uint32 level)
        {
            std::string out;
            for (Account::Character const& ch : _snap.characters)
                if (ch.cls == CLASS_ROGUE && ch.level >= level)
                    Add(out, ch.guid);
            return out.empty() ? "-" : out;
        }

        std::vector<uint32> const& Guids() const { return _guids; }

    private:
        void Add(std::string& out, uint32 guid)
        {
            auto itr = std::find(_guids.begin(), _guids.end(), guid);
            std::size_t const at = itr - _guids.begin();
            if (itr == _guids.end())
                _guids.push_back(guid);
            out += (out.empty() ? "" : "/") + std::to_string(at + 1);
        }

        Account::Snapshot const& _snap;
        std::vector<uint32> _guids;
    };

    void AnswerRecipes(Player* viewer, std::string const& req, uint32 skill, std::vector<std::string> const& rows)
    {
        Send(viewer, "PROFLR:" + req + ":" + std::to_string(rows.size()) + ":" + std::to_string(skill));
        SendRows(viewer, "PROFLD:" + req, rows);
        Send(viewer, "PROFLE:" + req);
    }

    void HandleRecipes(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        uint32 skill = 0;
        if (args.size() < 3 || !ParseUInt(args[2], skill) || (skill && !ProfessionOf(skill)))
        {
            SendError(player, req, "bad");
            return;
        }
        std::vector<uint32> spells;
        for (auto const& [id, list] : sRecipes)
            for (Recipe const& r : list)
                if (skill ? id == skill && r.missing == Missing::NOT : r.missing != Missing::NOT)
                    spells.push_back(r.spell);
        Account::Load(player, { { Account::KIND_SPELL, spells } }, [req, skill, spells](Player* viewer, Account::Snapshot const& snap)
        {
            if (!viewer)
                return;
            Knowers knowers(snap);
            std::vector<std::string> rows, places;
            auto placesOf = [&places](uint32 spell)
            {
                std::string out;
                auto const known = sPlaces.find(spell);
                for (std::string const& name : known == sPlaces.end() ? std::vector<std::string>() : known->second)
                {
                    std::size_t const at = std::find(places.begin(), places.end(), name) - places.begin();
                    if (at == places.size())
                        places.push_back(name);
                    out += (out.empty() ? "" : "/") + std::to_string(at + 1);
                }
                return out.empty() ? std::string("-") : out;
            };
            bool const sources = Sources::Ready();
            if (skill == POISONS)
                for (Poison const& p : sPoisons)
                {
                    ItemTemplate const* item = sObjectMgr->GetItemTemplate(p.item);
                    rows.push_back("O," + std::to_string(p.item) + "," + std::to_string(p.level) + "," + std::to_string(uint32(Era::On() ? p.era : 0)) + "," + std::to_string(sources ? Sources::SourceBits(Sources::KIND_ITEM, p.item) : 0) + "," + knowers.Rogues(p.level) + "," + Escape(item ? item->Name1 : "", 40));
                }
            else
                for (uint32 spell : spells)
                {
                    Recipe const& r = *Find(spell);
                    if (!skill)
                    {
                        rows.push_back("M," + std::to_string(r.spell) + "," + std::to_string(sBySpell.at(spell).first) + "," + std::to_string(r.item) + "," + std::to_string(uint32(r.missing)) + "," + std::to_string(uint32(r.product)) + "," + knowers.Of(spell));
                        continue;
                    }
                    uint32 flags = 0;
                    if (snap.ViewerHas(Account::KIND_SPELL, spell))
                        flags |= RECIPE_KNOWN;
                    else if (Era::Locked(viewer, r.era))
                        flags |= RECIPE_LOCKED;
                    for (Way const& way : r.ways)
                        if (way.automatic && (!way.classMask || (way.classMask & viewer->getClassMask())))
                            flags |= RECIPE_AUTO;
                    if (r.discovery)
                        flags |= RECIPE_DISCOVERY;
                    if (!ForPlayer(viewer, r))
                        flags |= RECIPE_NOT_YOURS;
                    uint32 const bits = sources ? Sources::SourceBits(Sources::KIND_SPELL, spell) : 0;
                    rows.push_back("R," + std::to_string(r.spell) + "," + std::to_string(r.item) + "," + std::to_string(r.count) + "," + std::to_string(r.learnAt) + "," + std::to_string(r.yellow) + "," + std::to_string(r.gray) + "," + std::to_string(flags) + "," + std::to_string(uint32(Era::On() ? r.era : 0)) + "," + std::to_string(bits) + "," + (r.reagents.empty() ? std::string("-") : r.reagents) + "," + (r.team == BOTH_TEAMS ? "-" : r.team == TEAM_HORDE ? "H" : "A") + "," + knowers.Of(spell) + "," + placesOf(spell));
                }
            for (std::string& name : places)
                name = "P," + name;
            rows.insert(rows.begin(), places.begin(), places.end());

            // The skill of each character named, which only the viewer has in memory.
            std::vector<Account::Character> named;
            std::string guids;
            for (uint32 guid : knowers.Guids())
                if (Account::Character const* ch = snap.Find(guid))
                {
                    named.push_back(*ch);
                    guids += (guids.empty() ? "" : ",") + std::to_string(guid);
                }
            auto answer = [req, skill, named, rows](Player* current, std::unordered_map<uint32, std::pair<uint32, uint32>> const& values)
            {
                std::vector<std::string> all;
                for (Account::Character const& ch : named)
                {
                    auto itr = values.find(ch.guid);
                    std::pair<uint32, uint32> value = itr != values.end() ? itr->second : std::pair<uint32, uint32>{ 0, 0 };
                    if (ch.guid == current->GetGUID().GetCounter() && skill && skill != POISONS)
                        value = { current->GetPureSkillValue(skill), current->GetPureMaxSkillValue(skill) };
                    all.push_back("C," + std::to_string(ch.guid) + "," + Escape(ch.name, 24) + "," + std::to_string(uint32(ch.cls)) + "," + (ch.team == TEAM_HORDE ? "H" : "A") + "," + std::to_string(skill == POISONS ? ch.level : value.first) + "," + std::to_string(value.second));
                }
                all.insert(all.end(), rows.begin(), rows.end());
                AnswerRecipes(current, req, skill, all);
            };
            if (guids.empty() || !skill || skill == POISONS)
            {
                answer(viewer, {});
                return;
            }
            WorldSession* session = viewer->GetSession();
            ObjectGuid const asked = viewer->GetGUID();
            session->GetQueryProcessor().AddCallback(CharacterDatabase.AsyncQuery(Acore::StringFormat("SELECT CAST(`guid` AS UNSIGNED), CAST(`value` AS UNSIGNED), CAST(`max` AS UNSIGNED) FROM `character_skills` WHERE `skill` = {} AND `guid` IN ({})", skill, guids))
                .WithCallback([session, asked, answer](QueryResult result)
                {
                    Player* current = session->GetPlayer();
                    if (!current || current->GetGUID() != asked)
                        return;
                    std::unordered_map<uint32, std::pair<uint32, uint32>> values;
                    if (result)
                        do
                            values[uint32((*result)[0].Get<uint64>())] = { uint32((*result)[1].Get<uint64>()), uint32((*result)[2].Get<uint64>()) };
                        while (result->NextRow());
                    answer(current, values);
                }));
        });
    }

    void HandleProfessions(Player* player, std::string_view command, std::string const& req, std::vector<std::string_view> const& args)
    {
        if (command == "PROF")
            HandleList(player, req);
        else if (command == "PROFL")
            HandleRecipes(player, req, args);
        else
            SendError(player, req, "unknown");
    }

    class JournalTofuProfessionsWorld : public WorldScript
    {
    public:
        JournalTofuProfessionsWorld() : WorldScript("JournalTofuProfessionsWorld", { WORLDHOOK_ON_STARTUP }) { }

        // After the Journal's own, which runs the source lookup: the loader registers that one first.
        void OnStartup() override
        {
            if (GetConfig().enabled)
                Build();
        }
    };
}

namespace Journal::Recipes
{
    bool Recipe::For(uint32 raceMask, uint32 classMask) const
    {
        return std::any_of(ways.begin(), ways.end(), [&](Way const& way) { return (!way.raceMask || (way.raceMask & raceMask)) && (!way.classMask || (way.classMask & classMask)); });
    }

    std::vector<Recipe> const& Of(uint32 skill)
    {
        static std::vector<Recipe> const none;
        auto const itr = sRecipes.find(skill);
        return itr == sRecipes.end() ? none : itr->second;
    }

    std::vector<uint32> Countable(uint32 skill, Part part)
    {
        std::vector<uint32> out;
        for (Recipe const& r : Of(skill))
            if (r.missing == Missing::NOT && (part == Part::ALL || (part == Part::NEUTRAL) == (r.team == BOTH_TEAMS)))
                out.push_back(r.spell);
        return out;
    }

    Recipe const* Find(uint32 spell)
    {
        auto const itr = sBySpell.find(spell);
        return itr == sBySpell.end() ? nullptr : &sRecipes.at(itr->second.first)[itr->second.second];
    }
}

void AddJournalTofuProfessions()
{
    // Every recipe spell and poison gets its sources looked up with the collections' (trainers, quests, recipe items and their vendors, drops, and the rest).
    Journal::Sources::AddProvider([](std::vector<uint32>& items, std::vector<uint32>& spells)
    {
        std::unordered_set<uint32> added;
        ForEachRecipe([&](SkillLineAbilityEntry const* /*ability*/, SpellInfo const* info)
        {
            if (added.insert(info->Id).second)
                spells.push_back(info->Id);
        });
        for (auto const& [id, item] : *sObjectMgr->GetItemTemplateStore())
            if (IsPoison(item))
                items.push_back(id);
    });
    Journal::RegisterCommand("PROF", HandleProfessions, 3.0f);
    new JournalTofuProfessionsWorld();
    AddJournalTofuCompendium();     // after this one: its startup reads the recipes
}
