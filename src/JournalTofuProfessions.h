/*
 * mod-forever-journal, Tofu Worldview fork: the server's recipes by profession, the one list that the Professions tab shows and the profession achievements count (Chris, 2026-12-26; claude/cj/professions.md). Built once at startup from the server's own data (JournalTofuProfessions.cpp), read-only after it, so any thread may read it.
 *
 * A character knows a recipe or doesn't; nothing here is stored. What an account knows is the union of what its characters know at that moment (Journal::Account, KIND_SPELL), so a recipe leaves the count when its character unlearns the profession, moves to another account, or is deleted.
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_PROFESSIONS_H
#define MOD_JOURNAL_TOFU_PROFESSIONS_H

#include "Define.h"
#include <string>
#include <vector>

class Player;

namespace Journal::Recipes
{
    // The Professions tab's subtabs.
    enum Group : uint8 { PRIMARY = 1, SECONDARY = 2, OTHER = 3 };

    // Skill lines (SkillLine.dbc).
    enum Skill : uint32
    {
        POISONS        = 40,    // no recipe in 3.3.5a: the poisons a rogue buys, each usable from a level on
        FIRST_AID      = 129,
        BLACKSMITHING  = 164,
        LEATHERWORKING = 165,
        ALCHEMY        = 171,
        HERBALISM      = 182,
        COOKING        = 185,
        MINING         = 186,
        TAILORING      = 197,
        ENGINEERING    = 202,
        ENCHANTING     = 333,
        FISHING        = 356,
        SKINNING       = 393,
        LOCKPICKING    = 633,
        JEWELCRAFTING  = 755,
        RIDING         = 762,
        INSCRIPTION    = 773,
        RUNEFORGING    = 776,
    };

    struct Profession { uint32 skill; Group group; };

    // The professions with recipes, in the order of the tab.
    constexpr Profession PROFESSIONS[] =
    {
        { ALCHEMY, PRIMARY }, { BLACKSMITHING, PRIMARY }, { ENCHANTING, PRIMARY }, { ENGINEERING, PRIMARY }, { INSCRIPTION, PRIMARY }, { JEWELCRAFTING, PRIMARY }, { LEATHERWORKING, PRIMARY }, { MINING, PRIMARY }, { TAILORING, PRIMARY },
        { COOKING, SECONDARY }, { FIRST_AID, SECONDARY },
        { RUNEFORGING, OTHER }, { POISONS, OTHER },
    };

    constexpr int8 BOTH_TEAMS = -1;

    // One way a recipe reaches a character: a row of SkillLineAbility.dbc. A mask of 0 is everyone.
    struct Way
    {
        uint32 raceMask = 0;
        uint32 classMask = 0;
        bool automatic = false;     // learned on its own with the skill
    };

    // Why nobody can learn a recipe (Chris, 2026-12-26: tracked, never counted).
    enum class Missing : uint8
    {
        NOT = 0,
        TEACHER = 1,    // no trainer, item, or quest teaches it
        ITEM = 2,       // its recipe item exists, but nothing gives it
    };
    // What such a recipe would make.
    enum class Product : uint8
    {
        FINISHED = 1,   // an item or enchant with its own data
        EMPTY = 2,      // a name and a picture: it does nothing
        MIXED_UP = 3,   // points at something else than its name says
    };

    struct Recipe
    {
        uint32 spell = 0;
        uint32 item = 0;            // the item it makes; 0 for none (an enchant, a research spell, a rune)
        uint32 count = 1;           // how many one craft makes
        uint32 learnAt = 0;         // the skill it can be learned at, by its trainer, its recipe item, or its discovery
        uint32 yellow = 0;
        uint32 gray = 0;
        int8 team = BOTH_TEAMS;     // TeamId when the other faction's characters cannot learn it
        uint8 era = 0;              // the progression stage it opens at
        uint32 discoveredBy = 0;    // the spell whose casts discover it (skill_discovery_template), with discovery set
        bool discovery = false;
        Missing missing = Missing::NOT;
        Product product = Product::FINISHED;
        std::vector<Way> ways;
        std::string reagents;       // <item>*<count> joined by '/', or empty

        // Whether a character of this race and class could learn it.
        bool For(uint32 raceMask, uint32 classMask) const;
    };

    // What a set of recipes is made of.
    enum class Part : uint8 { ALL, NEUTRAL, FACTION };

    // A profession's recipes, by the skill they are learned at, then by spell; the ones nobody can learn included. Empty before startup and for another skill.
    std::vector<Recipe> const& Of(uint32 skill);
    // The spells of a profession that count: every one somebody can learn here.
    std::vector<uint32> Countable(uint32 skill, Part part = Part::ALL);
    // The recipe of a spell, or nullptr.
    Recipe const* Find(uint32 spell);
}

// The Compendium, the tab's fourth subtab (JournalTofuCompendium.cpp); AddJournalTofuProfessions calls it.
void AddJournalTofuCompendium();

#endif
