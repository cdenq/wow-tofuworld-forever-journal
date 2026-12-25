/*
 * mod-forever-journal, Tofu Worldview fork: "Fish caught" counts only fish.
 *
 * The game data gives the statistics Fish caught (1518) and Fish and other things caught (1456), and the achievements 25 to 1,000 Fish, the same criterion: anything looted by fishing. The core adds every looted stack to all of them and never looks at the item. Here the item just looted decides whether the fish criteria move; Fish and other things caught stays as it is.
 *
 * Player::StoreLootItem stores the item (OnPlayerStoreNewItem) and then, in the same call, updates the criteria (OnPlayerBeforeCriteriaProgress), so the last stored item of the thread is the one being counted. Nothing here is saved, and the addon needs no command. The achievements past 1,000 fish follow the statistic (JournalTofuGoals.cpp).
 *
 * Catches from before this rule were estimated once by the internal repo's sql/db_characters/tofu_2026_12_25_01_fish_caught_estimate.sql.
 *
 * Released under the MIT License.
 */

#include "JournalTofu.h"

#include "DBCStructure.h"
#include "Item.h"
#include "Player.h"
#include "ScriptMgr.h"

#include <algorithm>
#include <array>

namespace
{
    // The criteria that say fish: the statistic Fish caught, then 25, 50, 100, 250, 500, and 1,000 Fish.
    constexpr uint32 CRITERION_FISH_CAUGHT = 5695;
    constexpr uint32 CRITERION_FIRST_FISH_ACHIEVEMENT = 5756;
    constexpr uint32 CRITERION_LAST_FISH_ACHIEVEMENT = 5761;

    // Every catch that is a fish: fish and sea creatures that are eaten, cooked, or used by alchemists, quest fish, daily ones included, fish of the two fishing contests, and trophy fish held in the off hand. Not here: clams, fish used as weapons, the Baby Crocolisk of a daily quest, the other fish that open like a bag, and junk. Sorted by item ID.
    constexpr std::array<uint32, 105> FISH =
    {
        1467, // Spotted Sunfish
        4603, // Raw Spotted Yellowtail
        6289, // Raw Longjaw Mud Snapper
        6291, // Raw Brilliant Smallfish
        6292, // 10 Pound Mud Snapper
        6294, // 12 Pound Mud Snapper
        6295, // 15 Pound Mud Snapper
        6299, // Sickly Looking Fish
        6303, // Raw Slitherskin Mackerel
        6308, // Raw Bristle Whisker Catfish
        6309, // 17 Pound Catfish
        6310, // 19 Pound Catfish
        6311, // 22 Pound Catfish
        6317, // Raw Loch Frenzy
        6358, // Oily Blackmouth
        6359, // Firefin Snapper
        6361, // Raw Rainbow Fin Albacore
        6362, // Raw Rockscale Cod
        6363, // 26 Pound Catfish
        6364, // 32 Pound Catfish
        6522, // Deviate Fish
        6717, // Gaffer Jack
        6718, // Electropeller
        8365, // Raw Mithril Head Trout
        12238, // Darkshore Grouper
        13422, // Stonescale Eel
        13754, // Raw Glossy Mightfish
        13755, // Winter Squid
        13756, // Raw Summer Bass
        13757, // Lightning Eel
        13758, // Raw Redgill
        13759, // Raw Nightfin Snapper
        13760, // Raw Sunscale Salmon
        13882, // 42 Pound Redgill
        13883, // 45 Pound Redgill
        13884, // 49 Pound Redgill
        13885, // 34 Pound Redgill
        13886, // 37 Pound Redgill
        13887, // 52 Pound Redgill
        13888, // Darkclaw Lobster
        13889, // Raw Whitescale Salmon
        13890, // Plated Armorfish
        13893, // Large Raw Mightfish
        13901, // 15 Pound Salmon
        13902, // 18 Pound Salmon
        13903, // 22 Pound Salmon
        13904, // 25 Pound Salmon
        13905, // 29 Pound Salmon
        13914, // 70 Pound Mightfish
        13915, // 85 Pound Mightfish
        13916, // 92 Pound Mightfish
        13917, // 103 Pound Mightfish
        16967, // Feralas Ahi
        16968, // Sar'theris Striker
        16969, // Savage Coast Blue Sailfin
        16970, // Misty Reed Mahi Mahi
        19803, // Brownell's Blue Striped Racer
        19805, // Keefer's Angelfish
        19806, // Dezian Queenfish
        19807, // Speckled Tastyfish
        19975, // Zulian Mudskunk
        21071, // Raw Sagefish
        21153, // Raw Greater Sagefish
        27422, // Barbed Gill Trout
        27425, // Spotted Feltail
        27429, // Zangarian Sporefish
        27435, // Figluster's Mudfish
        27437, // Icefin Bluefish
        27438, // Golden Darter
        27439, // Furious Crawdad
        27515, // Huge Spotted Feltail
        27516, // Enormous Barbed Gill Trout
        33823, // Bloodfin Catfish
        33824, // Crescent-Tail Skullfish
        34484, // Old Ironjaw
        34486, // Old Crafty
        34865, // Blackfin Darter
        34867, // Monstrous Felblood Snapper
        34868, // World's Largest Mudfish
        35285, // Giant Sunfish
        35313, // Bloated Barbed Gill Trout
        40199, // Pygmy Suckerfish
        41800, // Deep Sea Monsterbelly
        41801, // Moonglow Cuttlefish
        41802, // Imperial Manta Ray
        41803, // Rockfin Grouper
        41805, // Borean Man O' War
        41806, // Musselback Sculpin
        41807, // Dragonfin Angelfish
        41808, // Bonescale Snapper
        41809, // Glacial Salmon
        41810, // Fangtooth Herring
        41812, // Barrelhead Goby
        41813, // Nettlefish
        41814, // Glassfin Minnow
        43571, // Sewer Carp
        43572, // Magic Eater
        43646, // Fountain Goldfish
        43647, // Shimmering Minnow
        43652, // Slippery Eel
        45328, // Bloated Slippery Eel
        45902, // Phantom Ghostfish
        45904, // Terrorfish
        45905, // Bloodtooth Frenzy
        50289, // Blacktip Shark
    };

    static_assert(std::is_sorted(FISH.begin(), FISH.end()), "FISH must be sorted for the binary search");

    // The item this thread stored last. Maps update on several threads, each with its own players.
    struct LastStored
    {
        ObjectGuid player;
        uint32 entry = 0;
    };
    thread_local LastStored tLastStored;

    bool CountsFish(uint32 criterion)
    {
        return criterion == CRITERION_FISH_CAUGHT || (criterion >= CRITERION_FIRST_FISH_ACHIEVEMENT && criterion <= CRITERION_LAST_FISH_ACHIEVEMENT);
    }

    class JournalTofuFishingPlayer : public PlayerScript
    {
    public:
        JournalTofuFishingPlayer() : PlayerScript("JournalTofuFishingPlayer",
            {
                PLAYERHOOK_ON_STORE_NEW_ITEM,
                PLAYERHOOK_ON_BEFORE_CRITERIA_PROGRESS,
            }) { }

        void OnPlayerStoreNewItem(Player* player, Item* item, uint32 /*count*/) override
        {
            if (item)
                tLastStored = { player->GetGUID(), item->GetEntry() };
        }

        bool OnPlayerBeforeCriteriaProgress(Player* player, AchievementCriteriaEntry const* criteria) override
        {
            if (!CountsFish(criteria->ID) || tLastStored.player != player->GetGUID())
                return true;
            return std::binary_search(FISH.begin(), FISH.end(), tLastStored.entry);
        }
    };
}

void AddJournalTofuFishing()
{
    new JournalTofuFishingPlayer();
}
