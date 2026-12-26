/*
 * mod-forever-journal, Tofu Worldview fork: the profession achievements, 60600 to 60749 (Chris, 2026-12-26; claude/cj/achievements.md, Profession achievements). GOALS is the one table of them, by ID; the internal repo's tools/tofu-achievements/{achievements,criteria}/professions.tsv has the same ones, which tools/goals_test.cpp checks.
 *
 * Two kinds:
 *   Recipes (STEP to BOOK)   counted over every character of the account, both factions, from what they know at that moment (Journal::Recipes, Journal::Account). One made-up kill criterion of 1, completed by JournalTofuGoalsProfessions.cpp. How many "every" is comes from the server's recipes at each start, so no text names it.
 *   Work (BREW to UNLEARN)   counted for each character by itself; the step's own made-up kill criterion holds the number.
 * FISH and FLYING have stock criteria (own an item, learn a spell) that the core counts by itself.
 *
 * Criteria: FIRST_CRITERION + the place in GOALS; the ten fish of None of Them Got Away have FIRST_FISH_CRITERION and up.
 *
 * Other modules include this behind __has_include("JournalTofuGoalsProfessions.h") and call OnProfessionUnlearned.
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_GOALS_PROFESSIONS_H
#define MOD_JOURNAL_TOFU_GOALS_PROFESSIONS_H

#include "Define.h"
#include "JournalTofuProfessions.h"
#include <vector>

class Player;

namespace Journal::ProfessionGoals
{
    using enum Journal::Recipes::Skill;

    enum What : uint8
    {
        // Recipes.
        STEP,           // know this many of the profession's
        EVERY,          // know every one
        NEUTRAL,        // know every one both factions can learn
        ONE_SIDE,       // know every one that only one faction can learn, both factions'
        SET,            // know the eight of RECIPE_SETS
        BOOK,           // know this many of the glyphs only Books of Glyph Mastery teach
        // Work, one for each time.
        BREW,           // a mixture, no transmute
        TRANSMUTE,
        ARMOR,
        WEAPON,
        ENCHANT,        // an item or a vellum
        DISENCHANT,     // the stock statistic's number, so earlier ones count
        DEVICE,         // anything of Engineering but explosives
        EXPLOSIVE,
        GLYPH,
        MILL,
        GEM,
        PROSPECT,
        KIT,            // armor kits and leg armors
        BAG,
        BOLT,
        CRAFT,          // anything of the profession
        GATHER,         // a herb, a vein, a corpse, or a lock
        SKILL,          // the skill's value
        UNLEARN,        // give up a profession at UNLEARN_AT
        // The core's.
        FISH,
        FLYING,
    };

    struct Goal { What what; uint32 skill; uint32 count; };  // count 0: worked out from the recipes there are

    constexpr Goal GOALS[] =
    {
        { UNLEARN, 0, 1 }, // 60600 Forget Everything I Know
        { STEP, ALCHEMY, 63 }, // 60601 Bottled Curiosity
        { STEP, ALCHEMY, 126 }, // 60602 Shelf Space
        { STEP, ALCHEMY, 189 }, // 60603 Volatile Personality
        { EVERY, ALCHEMY, 0 }, // 60604 The Philosopher's Own Notes
        { BREW, ALCHEMY, 100 }, // 60605 Stir Clockwise
        { BREW, ALCHEMY, 500 }, // 60606 Shaken, Then Stirred
        { BREW, ALCHEMY, 1000 }, // 60607 Bubble, Bubble
        { BREW, ALCHEMY, 2500 }, // 60608 A Cauldron of One's Own
        { TRANSMUTE, ALCHEMY, 25 }, // 60609 Something from Something Else
        { TRANSMUTE, ALCHEMY, 100 }, // 60610 Equivalent Exchange
        { TRANSMUTE, ALCHEMY, 250 }, // 60611 Lead Had It Coming
        { SET, ALCHEMY, 8 }, // 60612 Found in a Dead Man's Pocket
        { STEP, BLACKSMITHING, 126 }, // 60613 Apprentice's Burns
        { STEP, BLACKSMITHING, 252 }, // 60614 The Hammer Remembers
        { STEP, BLACKSMITHING, 378 }, // 60615 Ring of the Anvil
        { EVERY, BLACKSMITHING, 0 }, // 60616 Thaurissan Would Weep
        { ARMOR, BLACKSMITHING, 100 }, // 60617 Strike While It's Hot
        { ARMOR, BLACKSMITHING, 500 }, // 60618 Sparks Fly
        { ARMOR, BLACKSMITHING, 1000 }, // 60619 Standing Order
        { ARMOR, BLACKSMITHING, 2500 }, // 60620 Armorer of Azeroth
        { WEAPON, BLACKSMITHING, 25 }, // 60621 Pointy End First
        { WEAPON, BLACKSMITHING, 100 }, // 60622 Sharp Practice
        { WEAPON, BLACKSMITHING, 250 }, // 60623 War Profiteer
        { SET, BLACKSMITHING, 8 }, // 60624 Plans Nobody Meant to Drop
        { STEP, ENCHANTING, 74 }, // 60625 A Little Sparkle
        { STEP, ENCHANTING, 148 }, // 60626 Faintly Glowing
        { STEP, ENCHANTING, 222 }, // 60627 Brighter Than Dalaran
        { EVERY, ENCHANTING, 0 }, // 60628 Every Rune in the Violet Citadel
        { ENCHANT, ENCHANTING, 50 }, // 60629 Hold Still
        { ENCHANT, ENCHANTING, 250 }, // 60630 Now It Glows
        { ENCHANT, ENCHANTING, 500 }, // 60631 Tips Appreciated
        { ENCHANT, ENCHANTING, 1000 }, // 60632 Everyone's Sword Is on Fire
        { DISENCHANT, ENCHANTING, 100 }, // 60633 Dust to Dust
        { DISENCHANT, ENCHANTING, 500 }, // 60634 It Was Vendor Trash Anyway
        { DISENCHANT, ENCHANTING, 2500 }, // 60635 Unmaker of Things
        { SET, ENCHANTING, 8 }, // 60636 Formulae from the Fallen
        { STEP, ENGINEERING, 74 }, // 60637 Some Assembly Required
        { STEP, ENGINEERING, 148 }, // 60638 Probably Safe
        { STEP, ENGINEERING, 222 }, // 60639 Warranty Void
        { EVERY, ENGINEERING, 0 }, // 60640 Everything but the Shredder
        { DEVICE, ENGINEERING, 100 }, // 60641 Spare Parts
        { DEVICE, ENGINEERING, 500 }, // 60642 Assembly Line
        { DEVICE, ENGINEERING, 1000 }, // 60643 Mass Production
        { DEVICE, ENGINEERING, 2500 }, // 60644 Union of One
        { EXPLOSIVE, ENGINEERING, 100 }, // 60645 Short Fuse
        { EXPLOSIVE, ENGINEERING, 500 }, // 60646 Stand Back
        { EXPLOSIVE, ENGINEERING, 2500 }, // 60647 Gnomeregan Was an Accident
        { SET, ENGINEERING, 8 }, // 60648 Borrowed Blueprints
        { STEP, INSCRIPTION, 110 }, // 60649 First Draft
        { STEP, INSCRIPTION, 220 }, // 60650 Revised Edition
        { STEP, INSCRIPTION, 330 }, // 60651 Footnotes
        { EVERY, INSCRIPTION, 0 }, // 60652 The Complete Works
        { GLYPH, INSCRIPTION, 100 }, // 60653 Ink-Stained
        { GLYPH, INSCRIPTION, 500 }, // 60654 Writer's Cramp
        { GLYPH, INSCRIPTION, 1000 }, // 60655 Publish or Perish
        { GLYPH, INSCRIPTION, 2500 }, // 60656 Bestseller
        { MILL, INSCRIPTION, 100 }, // 60657 The Daily Grind
        { MILL, INSCRIPTION, 500 }, // 60658 Herbs Were Harmed
        { MILL, INSCRIPTION, 2500 }, // 60659 Pulp Nonfiction
        { BOOK, INSCRIPTION, 10 }, // 60660 Ten Pages of a Lost Book
        { STEP, JEWELCRAFTING, 136 }, // 60661 Rough Cut
        { STEP, JEWELCRAFTING, 271 }, // 60662 Many Facets
        { STEP, JEWELCRAFTING, 407 }, // 60663 Crown Jeweler
        { EVERY, JEWELCRAFTING, 0 }, // 60664 Every Color of Light
        { GEM, JEWELCRAFTING, 100 }, // 60665 Cutting Corners
        { GEM, JEWELCRAFTING, 500 }, // 60666 Measure Twice
        { GEM, JEWELCRAFTING, 1000 }, // 60667 A Cut Above
        { GEM, JEWELCRAFTING, 2500 }, // 60668 Carat and Stick
        { PROSPECT, JEWELCRAFTING, 100 }, // 60669 Sifting Through
        { PROSPECT, JEWELCRAFTING, 500 }, // 60670 Gravel for Sale
        { PROSPECT, JEWELCRAFTING, 2500 }, // 60671 Motherlode
        { SET, JEWELCRAFTING, 8 }, // 60672 Designs of the Departed
        { STEP, LEATHERWORKING, 134 }, // 60673 Thick-Skinned
        { STEP, LEATHERWORKING, 268 }, // 60674 Cut from the Same Hide
        { STEP, LEATHERWORKING, 402 }, // 60675 Tanned and Tested
        { EVERY, LEATHERWORKING, 0 }, // 60676 Nothing Left of the Beast
        { ARMOR, LEATHERWORKING, 100 }, // 60677 A Stitch in Time
        { ARMOR, LEATHERWORKING, 500 }, // 60678 Tough as Leather
        { ARMOR, LEATHERWORKING, 1000 }, // 60679 Hide and Chic
        { ARMOR, LEATHERWORKING, 2500 }, // 60680 Outfitter of Armies
        { KIT, LEATHERWORKING, 25 }, // 60681 Extra Padding
        { KIT, LEATHERWORKING, 100 }, // 60682 Reinforcements
        { KIT, LEATHERWORKING, 250 }, // 60683 Fully Kitted Out
        { SET, LEATHERWORKING, 8 }, // 60684 Patterns of the Wild
        { STEP, TAILORING, 104 }, // 60685 Loose Threads
        { STEP, TAILORING, 207 }, // 60686 Cut from Good Cloth
        { STEP, TAILORING, 310 }, // 60687 Spun Gold
        { EVERY, TAILORING, 0 }, // 60688 The Emperor's New Everything
        { ARMOR, TAILORING, 100 }, // 60689 Hemming and Hawing
        { ARMOR, TAILORING, 500 }, // 60690 Sew It Goes
        { ARMOR, TAILORING, 1000 }, // 60691 Made to Measure
        { ARMOR, TAILORING, 2500 }, // 60692 By Appointment to the Kirin Tor
        { BAG, TAILORING, 10 }, // 60693 Carry-On
        { BAG, TAILORING, 50 }, // 60694 Excess Baggage
        { BAG, TAILORING, 100 }, // 60695 A Bag for Every Bag
        { BOLT, TAILORING, 250 }, // 60696 Rolling Along
        { BOLT, TAILORING, 1000 }, // 60697 Bolt Action
        { BOLT, TAILORING, 5000 }, // 60698 Miles of Silk
        { SET, TAILORING, 8 }, // 60699 Woven from Rumor
        { GATHER, HERBALISM, 100 }, // 60700 Green Thumb
        { GATHER, HERBALISM, 500 }, // 60701 Stop and Pick the Peacebloom
        { GATHER, HERBALISM, 1000 }, // 60702 Bane of Briarthorn
        { GATHER, HERBALISM, 2500 }, // 60703 Reaper of Meadows
        { GATHER, HERBALISM, 5000 }, // 60704 Nothing Left to Bloom
        { EVERY, MINING, 0 }, // 60705 The Whole Vein
        { GATHER, MINING, 100 }, // 60706 Chip off the Old Vein
        { GATHER, MINING, 500 }, // 60707 You No Take Ore
        { GATHER, MINING, 1000 }, // 60708 Rich Vein
        { GATHER, MINING, 2500 }, // 60709 Deeper Shaft
        { GATHER, MINING, 5000 }, // 60710 Mountain, Removed
        { CRAFT, MINING, 100 }, // 60711 Heavy Metal
        { CRAFT, MINING, 500 }, // 60712 Slag Heap
        { CRAFT, MINING, 2500 }, // 60713 Hotter Than Blackrock
        { GATHER, SKINNING, 100 }, // 60714 First Cut
        { GATHER, SKINNING, 500 }, // 60715 No Hide Left Behind
        { GATHER, SKINNING, 1000 }, // 60716 Leather or Not
        { GATHER, SKINNING, 2500 }, // 60717 Nesingwary Would Be Proud
        { GATHER, SKINNING, 5000 }, // 60718 The Bare Necessities
        { EVERY, COOKING, 0 }, // 60719 Every Dish in Every Kitchen
        { CRAFT, COOKING, 100 }, // 60720 Something's Burning
        { CRAFT, COOKING, 500 }, // 60721 Soup's On
        { CRAFT, COOKING, 1000 }, // 60722 Feeding the Front
        { CRAFT, COOKING, 2500 }, // 60723 Iron Stomach, Iron Skillet
        { SET, COOKING, 8 }, // 60724 Grandmother Never Wrote These Down
        { EVERY, FIRST_AID, 0 }, // 60725 Read the Whole Manual
        { CRAFT, FIRST_AID, 100 }, // 60726 Just a Scratch
        { CRAFT, FIRST_AID, 500 }, // 60727 Apply Pressure
        { CRAFT, FIRST_AID, 1000 }, // 60728 Walking Wounded
        { CRAFT, FIRST_AID, 2500 }, // 60729 Wrapped in Runecloth
        { FISH, FISHING, 10 }, // 60730 None of Them Got Away
        { FLYING, RIDING, 1 }, // 60731 Frost on the Reins
        { SKILL, LOCKPICKING, 100 }, // 60732 Light Fingers
        { SKILL, LOCKPICKING, 200 }, // 60733 Tumbler and Pin
        { SKILL, LOCKPICKING, 300 }, // 60734 Nothing Stays Shut
        { SKILL, LOCKPICKING, 400 }, // 60735 The Vault Has Been Informed
        { GATHER, LOCKPICKING, 25 }, // 60736 It Was Already Open
        { GATHER, LOCKPICKING, 100 }, // 60737 Knock, Knock
        { GATHER, LOCKPICKING, 250 }, // 60738 Anybody Home?
        { GATHER, LOCKPICKING, 1000 }, // 60739 A Locksmith's Nightmare
        { NEUTRAL, BLACKSMITHING, 0 }, // 60740 Neutral Steel
        { ONE_SIDE, BLACKSMITHING, 0 }, // 60741 Forged on Both Sides
        { NEUTRAL, ENGINEERING, 0 }, // 60742 Steamwheedle Approved
        { ONE_SIDE, ENGINEERING, 0 }, // 60743 Two Wheels, Two Flags
        { NEUTRAL, LEATHERWORKING, 0 }, // 60744 Any Hide Will Do
        { ONE_SIDE, LEATHERWORKING, 0 }, // 60745 Both Sides of the Hide
        { NEUTRAL, TAILORING, 0 }, // 60746 Cut for Any Banner
        { ONE_SIDE, TAILORING, 0 }, // 60747 Red Thread, Blue Thread
        { NEUTRAL, COOKING, 0 }, // 60748 Open Kitchen
        { ONE_SIDE, COOKING, 0 }, // 60749 Two Tables, One Feast
    };
    constexpr uint32 GOAL_COUNT = sizeof(GOALS) / sizeof(GOALS[0]);

    constexpr uint32 FIRST = 60600;
    constexpr uint32 LAST = FIRST + GOAL_COUNT - 1;
    constexpr uint32 FIRST_CRITERION = 61200;
    constexpr uint32 FIRST_FISH_CRITERION = 61400;
    constexpr uint32 FISH_COUNT = 10;
    constexpr uint32 UNLEARN_AT = 450;
    static_assert(LAST == 60749);

    // The eight recipes of each SET, by profession.
    struct RecipeSet { uint32 skill; uint32 spells[8]; };
    constexpr RecipeSet RECIPE_SETS[] =
    {
        { ALCHEMY, { 17571, 11466, 26277, 22732, 3175, 17563, 28564, 38961 } },             // Elixir of the Mongoose, Gift of Arthas, Elixir of Greater Firepower, Major Rejuvenation Potion, Limited Invulnerability Potion, Transmute: Undeath to Water, Haste Potion, Fel Mana Potion
        { BLACKSMITHING, { 16729, 16746, 27829, 16994, 16990, 16991, 16988, 22757 } },      // Lionheart Helm, Invulnerable Mail, Titanic Leggings, Arcanite Reaper, Arcanite Champion, Annihilator, Hammer of the Titans, Elemental Sharpening Stone
        { ENCHANTING, { 20034, 20032, 20033, 13898, 20029, 22749, 27984, 42974 } },         // Crusader, Lifestealing, Unholy Weapon, Fiery Weapon, Icy Chill, Spellpower, Mongoose, Executioner
        { ENGINEERING, { 12620, 19833, 22797, 22795, 22793, 23082, 23129, 30332 } },        // Sniper Scope, Flawless Arcanite Rifle, Force Reactive Disk, Core Marksman Rifle, Biznicks 247x128 Accurascope, Ultra-Flash Shadow Reflector, World Enlarger, Khorium Scope
        { JEWELCRAFTING, { 26873, 26882, 26900, 26909, 31056, 31077, 31088, 44794 } },      // Golden Hare, Truesilver Boar, Ruby Serpent, Emerald Owl, Khorium Band of Leaves, Coronet of Verdant Flame, Runed Living Ruby, Chaotic Skyfire Diamond
        { LEATHERWORKING, { 19097, 22927, 22926, 19054, 22727, 36358, 41160, 63199 } },     // Devilsaur Leggings, Hide of the Wild, Chromatic Cloak, Red Dragonscale Breastplate, Core Armor Kit, Boots of the Crimson Hawk, Swiftstrike Shoulders, Footpads of Silence
        { TAILORING, { 18455, 18445, 18454, 18456, 18458, 22866, 26087, 41206 } },          // Bottomless Bag, Mooncloth Bag, Gloves of Spell Mastery, Truefaith Vestments, Robe of the Void, Belt of the Archmage, Core Felcloth Bag, Mantle of Nimble Thought
        { COOKING, { 8238, 58512, 58521, 58523, 58525, 45695, 43758, 43779 } },             // Savory Deviate Delight, Tasty Cupcake, Last Week's Mammoth, Bad Clams, Haunted Herring, Captain Rumsey's Lager, Stormchops, Delicious Chocolate Cake
    };
    constexpr uint32 BOOK_OF_GLYPH_MASTERY = 64323;     // the spell its glyphs are discovered by

    constexpr bool Is(uint32 achievement) { return achievement >= FIRST && achievement <= LAST; }
    constexpr Goal const& Of(uint32 achievement) { return GOALS[achievement - FIRST]; }
    constexpr bool IsRecipes(What what) { return what <= BOOK; }
    constexpr bool IsStock(What what) { return what >= FISH; }
    // Counted over the account's characters together.
    constexpr bool IsShared(uint32 achievement) { return Is(achievement) && IsRecipes(Of(achievement).what); }
    constexpr uint32 CriterionOf(uint32 achievement) { return FIRST_CRITERION + (achievement - FIRST); }

    // The recipes an IsShared achievement counts, and how many of them it asks for; empty and 0 before startup. Any thread.
    std::vector<uint32> const& RecipesOf(uint32 achievement);
    uint32 NeedOf(uint32 achievement);

    // The progression stage from which it can be done.
    uint8 EraOf(uint32 achievement);

    // mod-tofu-skill-unlearn: the player gave up a profession at a value of UNLEARN_AT or more. On the character's own session or map thread.
    void OnProfessionUnlearned(Player* player, uint32 skill);
}

// Registers the counters, the guard, and the grants; the loader calls it after AddJournalTofuProfessions, whose startup lists the recipes.
void AddJournalTofuGoalsProfessions();

#endif
