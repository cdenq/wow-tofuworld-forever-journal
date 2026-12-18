/*
 * mod-forever-journal, Tofu Worldview fork: the Professions tab (recipes and crafting queue), server side (batch dec18-journal, T5). Addon side: addon/Journal/TofuProfessions.lua.
 *
 * Every recipe of every profession, read from the server's own DBC stores (SkillLineAbility, Spell) and skill_discovery_template, so custom trainers, vendors, and recipe items show as this server has them. A recipe is a SkillLineAbility spell with SPELL_ATTR0_IS_TRADESKILL (what the client lists in its tradeskill window), for the character's race and class. The sources of each recipe (trainers, quests, and every source of the items that teach it) come from the collections' lookup (JournalSources.h): every recipe spell is added with a provider at startup, and the addon asks for one recipe's sources with the upstream W command, kind S.
 *
 * Era locks: a recipe's era is the later of its sources' era (Era::Of, kind spell) and the era of the skill it needs (Era::Skill). A locked recipe is sent like any other with the locked flag, so the tab always lists it (grayed out) and shows it as usual once the character's stage reaches it.
 *
 *   PROF:<req>                 -> PROFR:<req>:<rows>:<progression state>, PROFD rows, PROFE
 *       S,<skill>,<value>,<max>,<recipes>,<known>,<name>   each tradeskill the character has, with its recipe count and how many it knows
 *   PROFL:<req>:<skill>        -> PROFLR:<req>:<rows>:<skill>, PROFLD rows, PROFLE (no rows for a skill the character doesn't have)
 *       R,<spell>,<item>,<count>,<learn at>,<yellow>,<gray>,<flags>,<era>,<source bits>,<reagents>
 *           item       the item it makes (0: it makes none, an enchant or a research spell); count, how many one craft makes
 *           learn at   the skill it can be learned at; orange below yellow, green from (yellow + gray) / 2, gray from gray
 *           flags      1 known, 2 locked by the character's era, 4 learned on its own with the skill, 8 found by discovery (skill_discovery_template)
 *           era        mod-individual-progression's state it opens at (0 when era locks are off)
 *           source bits  Journal::Sources::SourceBits (vendor 0x1, drop 0x2, quest 0x4, ..., trainer 0x20; JournalSources.h)
 *           reagents   <item>*<count> joined by '/', or - for none
 *
 * Released under the MIT License.
 */

#include "Journal.h"
#include "JournalSources.h"
#include "JournalTofu.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "Player.h"
#include "SharedDefines.h"
#include "SpellInfo.h"
#include "SpellMgr.h"
#include <algorithm>
#include <map>
#include <string>
#include <unordered_set>
#include <vector>

namespace
{
    using namespace Journal;

    enum RecipeFlags : uint32
    {
        RECIPE_KNOWN     = 0x1,
        RECIPE_LOCKED    = 0x2,
        RECIPE_AUTO      = 0x4,
        RECIPE_DISCOVERY = 0x8,
    };

    struct Recipe
    {
        uint32 spell = 0;
        uint32 item = 0;
        uint32 count = 1;
        uint32 learnAt = 0;
        uint32 yellow = 0;
        uint32 gray = 0;
        uint32 raceMask = 0;
        uint32 classMask = 0;
        bool autoLearned = false;
        std::string reagents;
    };

    // Skill line -> its recipes, in the order the tradeskill window sorts them (skill needed, then spell).
    std::map<uint32, std::vector<Recipe>> sRecipes;
    std::unordered_set<uint32> sDiscoveries;
    bool sBuilt = false;

    bool IsRecipe(SkillLineAbilityEntry const* ability, SpellInfo const*& info)
    {
        info = ability ? sSpellMgr->GetSpellInfo(ability->Spell) : nullptr;
        return info && info->HasAttribute(SPELL_ATTR0_IS_TRADESKILL);
    }

    // The recipe spells, for the provider (at startup) and the index (at the first request).
    template <typename Fn>
    void ForEachRecipe(Fn&& fn)
    {
        for (uint32 i = 0; i < sSkillLineAbilityStore.GetNumRows(); ++i)
        {
            SkillLineAbilityEntry const* ability = sSkillLineAbilityStore.LookupEntry(i);
            SpellInfo const* info = nullptr;
            if (IsRecipe(ability, info))
                fn(ability, info);
        }
    }

    void Build()
    {
        if (sBuilt)
            return;
        sBuilt = true;

        if (QueryResult result = WorldDatabase.Query("SELECT CAST(spellId AS UNSIGNED) FROM skill_discovery_template"))
            do
                sDiscoveries.insert(uint32((*result)[0].Get<uint64>()));
            while (result->NextRow());

        std::map<uint32, std::unordered_set<uint32>> seen;
        ForEachRecipe([&](SkillLineAbilityEntry const* ability, SpellInfo const* info)
        {
            if (!seen[ability->SkillLine].insert(info->Id).second)
                return;
            Recipe r;
            r.spell = info->Id;
            r.learnAt = ability->MinSkillLineRank;
            r.yellow = ability->TrivialSkillLineRankLow;
            r.gray = ability->TrivialSkillLineRankHigh;
            r.raceMask = ability->RaceMask;
            r.classMask = ability->ClassMask;
            r.autoLearned = ability->AcquireMethod == SKILL_LINE_ABILITY_LEARNED_ON_SKILL_VALUE || ability->AcquireMethod == SKILL_LINE_ABILITY_LEARNED_ON_SKILL_LEARN;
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
            sRecipes[ability->SkillLine].push_back(std::move(r));
        });
        for (auto& [skill, list] : sRecipes)
            std::sort(list.begin(), list.end(), [](Recipe const& a, Recipe const& b) { return a.learnAt != b.learnAt ? a.learnAt < b.learnAt : a.spell < b.spell; });
    }

    bool ForPlayer(Player* player, Recipe const& r)
    {
        if (r.raceMask && !(r.raceMask & player->getRaceMask()))
            return false;
        if (r.classMask && !(r.classMask & player->getClassMask()))
            return false;
        return true;
    }

    std::string SkillName(uint32 skill)
    {
        SkillLineEntry const* entry = sSkillLineStore.LookupEntry(skill);
        return entry ? std::string(DbcString(entry->name)) : ("Skill " + std::to_string(skill));
    }

    void HandleList(Player* player, std::string const& req)
    {
        std::vector<std::string> rows;
        for (auto const& [skill, list] : sRecipes)
        {
            if (!player->HasSkill(skill))
                continue;
            uint32 total = 0, known = 0;
            for (Recipe const& r : list)
            {
                if (!ForPlayer(player, r))
                    continue;
                ++total;
                if (player->HasSpell(r.spell))
                    ++known;
            }
            if (!total)
                continue;
            rows.push_back("S," + std::to_string(skill) + "," + std::to_string(player->GetSkillValue(skill)) + "," + std::to_string(player->GetMaxSkillValue(skill)) + "," + std::to_string(total) + "," + std::to_string(known) + "," + Escape(SkillName(skill), 40));
        }
        Send(player, "PROFR:" + req + ":" + std::to_string(rows.size()) + ":" + std::to_string(uint32(Era::State(player))));
        SendRows(player, "PROFD:" + req, rows);
        Send(player, "PROFE:" + req);
    }

    void HandleRecipes(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        uint32 skill = 0;
        if (args.size() < 3 || !ParseUInt(args[2], skill))
        {
            SendError(player, req, "bad");
            return;
        }
        std::vector<std::string> rows;
        auto it = sRecipes.find(skill);
        if (it != sRecipes.end() && player->HasSkill(skill))
        {
            bool sources = Sources::Ready();
            for (Recipe const& r : it->second)
            {
                if (!ForPlayer(player, r))
                    continue;
                uint8 era = std::max(Era::Of(Sources::KIND_SPELL, r.spell), Era::Skill(r.learnAt));
                uint32 flags = 0;
                if (player->HasSpell(r.spell))
                    flags |= RECIPE_KNOWN;
                else if (Era::Locked(player, era))
                    flags |= RECIPE_LOCKED;
                if (r.autoLearned)
                    flags |= RECIPE_AUTO;
                if (sDiscoveries.count(r.spell))
                    flags |= RECIPE_DISCOVERY;
                uint32 bits = sources ? Sources::SourceBits(Sources::KIND_SPELL, r.spell) : 0;
                rows.push_back("R," + std::to_string(r.spell) + "," + std::to_string(r.item) + "," + std::to_string(r.count) + "," + std::to_string(r.learnAt) + "," + std::to_string(r.yellow) + "," + std::to_string(r.gray) + "," + std::to_string(flags) + "," + std::to_string(uint32(Era::On() ? era : 0)) + "," + std::to_string(bits) + "," + (r.reagents.empty() ? std::string("-") : r.reagents));
            }
        }
        Send(player, "PROFLR:" + req + ":" + std::to_string(rows.size()) + ":" + std::to_string(skill));
        SendRows(player, "PROFLD:" + req, rows);
        Send(player, "PROFLE:" + req);
    }

    void HandleProfessions(Player* player, std::string_view command, std::string const& req, std::vector<std::string_view> const& args)
    {
        Build();
        if (command == "PROF")
            HandleList(player, req);
        else if (command == "PROFL")
            HandleRecipes(player, req, args);
        else
            SendError(player, req, "unknown");
    }
}

void AddJournalTofuProfessions()
{
    // Every recipe spell gets its sources looked up with the collections' (trainers, quests, recipe items and their vendors, drops, and the rest).
    Journal::Sources::AddProvider([](std::vector<uint32>& /*items*/, std::vector<uint32>& spells)
    {
        std::unordered_set<uint32> added;
        ForEachRecipe([&](SkillLineAbilityEntry const* /*ability*/, SpellInfo const* info)
        {
            if (added.insert(info->Id).second)
                spells.push_back(info->Id);
        });
    });
    Journal::RegisterCommand("PROF", HandleProfessions, 3.0f);
}
