/*
 * mod-forever-journal, Tofu Worldview fork: how the criteria of an achievement are shown (JournalTofuCriteria.h, claude/cj/achievements.md, Criteria). JournalTofuAchievements.cpp sends it with ACHW and ACH.
 *
 * Released under the MIT License.
 */

#include "JournalTofuCriteria.h"
#include "Journal.h"
#include "JournalTofuGoals.h"
#include "AchievementMgr.h"
#include "DBCFileLoader.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "DisableMgr.h"
#include "Field.h"
#include "Log.h"
#include "ObjectMgr.h"
#include "QueryResult.h"
#include "SpellInfo.h"
#include "SpellMgr.h"
#include "World.h"
#include <algorithm>
#include <array>
#include <map>
#include <set>
#include <tuple>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace
{
    using namespace Journal;

    constexpr uint32 CATEGORY_PVP = 95;

    // Names by criterion. The data has a developer's note, a wrong text, or nothing for these (Chris, 2026-12-26).
    std::unordered_map<uint32, char const*> const LABELS =
    {
        { 5601, "Pick up the enemy flag at its base" }, { 5602, "Capture it within 75 seconds" }, { 5603, "Pick up the enemy flag at its base" }, { 7769, "Capture it within 75 seconds" }, // Quick Cap
        { 1802, "Capture the flag 3 times without dying" }, { 1824, "Win Warsong Gulch" }, // Ironman
        { 5605, "Kill the carrier of the Horde flag" }, { 5606, "Kill the carrier of the Alliance flag" }, // Save The Day
        { 3693, "Capture the flag while your side holds all 4 bases" }, // Storm Glory
        { 6800, "Kill a mounted player in the Field of Strife" }, // The Sickly Gazelle
        { 2400, "Damage in Alterac Valley" }, { 2401, "Damage in Arathi Basin" }, { 2402, "Damage in Warsong Gulch" }, { 2403, "Damage in Eye of the Storm" }, { 5076, "Damage in Strand of the Ancients" }, { 12379, "Damage in Isle of Conquest" }, // Damage Control
        { 3364, "Healing in Alterac Valley" }, { 3365, "Healing in Arathi Basin" }, { 3366, "Healing in Eye of the Storm" }, { 3367, "Healing in Warsong Gulch" }, { 5077, "Healing in Strand of the Ancients" }, { 12378, "Healing in Isle of Conquest" },
        { 1820, "Honorable kills in Arathi Basin" }, { 1821, "Honorable kills in Alterac Valley" }, { 1822, "Honorable kills in Eye of the Storm" }, { 1823, "Honorable kills in Warsong Gulch" }, { 12579, "Honorable kills in Isle of Conquest" }, // The Grim Reaper
        { 3368, "Killing blows in Alterac Valley" }, { 3369, "Killing blows in Arathi Basin" }, { 3370, "Killing blows in Eye of the Storm" }, { 3371, "Killing blows in Warsong Gulch" }, { 7623, "Killing blows in Strand of the Ancients" }, { 12578, "Killing blows in Isle of Conquest" }, // Wrecking Ball
        { 3684, "Killing blow while under Berserking" }, // Bloodthirsty Berserker
        { 3826, "Honorable kills as a Little Helper" }, { 3827, "Honorable kills as a Little Helper" }, { 3828, "Honorable kills as a Little Helper" }, { 3829, "Honorable kills as a Little Helper" }, // With a Little Helper from My Friends
        { 5272, "Throw a snowball at Cairne Bloodhoof" }, { 9838, "Throw a snowball at Cairne Bloodhoof" }, { 9839, "Throw a snowball at Cairne Bloodhoof" }, // Scrooge
        { 10441, "Throw a snowball at King Magni Bronzebeard" }, { 10442, "Throw a snowball at King Magni Bronzebeard" }, { 10443, "Throw a snowball at King Magni Bronzebeard" },
        { 4112, "Dance" }, // Disturbing the Peace
        { 977, "Exalted with one faction" }, // Somebody Likes Me
        { 2341, "Visit a barber shop" }, // Shave and a Haircut
        { 2358, "Roll 100 on Greed, item level 185 or higher" }, { 2412, "Roll 100 on Need, item level 185 or higher" }, // Greedy, Needy
        { 3879, "Kill a player under Berserking" }, { 3880, "Kill a player under Speed" }, // Take a Chill Pill, Not So Fast
        { 8758, "Win within 4 minutes" }, { 8759, "Win within 4 minutes" }, // Storm the Beach
        { 5258, "Landmines set off" }, // Mine Sweeper
        { 6261, "Dance with another snowman in Dalaran" }, // A Frosty Shake
        { 7704, "Kills from a vehicle or cannon in Wintergrasp" }, // Vehicular Gnomeslaughter
        { 9858, "Kiss a player in an Elegant Dress" }, // Blushing Bride
        { 9598, "Reach level 40" }, { 9619, "Learn Dual Talent Specialization" }, // Dual Talent Specialization
        { 9798, "Win a mounted duel" }, // Tilted!
        { 10619, "Destroy a turret of Flame Leviathan" }, { 10620, "Destroy a turret of Flame Leviathan" }, // Take Out Those Turrets
        { 10066, "Dark Rune Guardians slain by Flame Breath" }, { 10067, "Dark Rune Guardians slain by Flame Breath" }, // Iron Dwarf, Medium Rare
        { 10305, "Thorim, unhurt by Lightning Charge" }, { 10309, "Thorim, unhurt by Lightning Charge" }, // Don't Stand in the Lightning
        { 10720, "All three Elders within 15 seconds" }, { 10721, "All three Elders within 15 seconds" }, // Lumberjacked
        { 10394, "Freya's adds within 10 seconds" }, { 10395, "Freya's adds within 10 seconds" }, { 10396, "Freya's adds within 10 seconds" }, { 10397, "Freya's adds within 10 seconds" }, // Deforestation
        { 10187, "Kiss Sara" }, { 10189, "Kiss Sara" }, // Kiss and Make Up
        { 10450, "Mimiron" }, { 10463, "Mimiron" }, // Firefighter
        { 11778, "Twin Val'kyr" }, { 12258, "Twin Val'kyr" }, { 11818, "Twin Val'kyr" }, { 11860, "Twin Val'kyr" }, // Salt and Pepper
        { 13033, "Blood Prince Council" }, { 13034, "Blood Prince Council" }, { 12969, "Blood Prince Council" }, { 13032, "Blood Prince Council" }, // The Orb Whisperer
        { 11128, "Turkey Triumph: 40 Wild Turkeys in a row" }, // The Turkinator
        { 11168, "Cranberry Chutney" }, { 11178, "Pumpkin Pie" }, { 11179, "Spice Bread Stuffing" }, { 11180, "Candied Sweet Potatoes" }, { 11181, "Slow-Roasted Turkey" }, // "FOOD FIGHT!"
        { 11803, "Faction Champions within 60 seconds" }, { 11804, "Faction Champions within 60 seconds" }, { 11799, "Faction Champions within 60 seconds" }, { 11800, "Faction Champions within 60 seconds" }, // Resilience Will Fix It
        { 11789, "The Black Knight" }, // I've Had Worse
        { 12280, "Acidmaw and Dreadscale within 10 seconds" }, { 12281, "Acidmaw and Dreadscale within 10 seconds" }, { 12278, "Acidmaw and Dreadscale within 10 seconds" }, { 12279, "Acidmaw and Dreadscale within 10 seconds" }, // Not One, But Two Jormungars
        { 12018, "Archavon, Emalon, and Koralon within 60 seconds" }, { 12019, "Archavon, Emalon, and Koralon within 60 seconds" }, // Earth, Wind & Fire
        { 12756, "Escape from the Lich King" }, // We're Not Retreating; We're Advancing in a Different Direction.
        { 12778, "Deathbringer Saurfang" }, { 13035, "Deathbringer Saurfang" }, { 13036, "Deathbringer Saurfang" }, { 13037, "Deathbringer Saurfang" }, // I've Gone and Made a Mess
        { 12978, "Valithria Dreamwalker" }, { 12979, "Valithria Dreamwalker" }, { 12971, "Valithria Dreamwalker" }, { 12980, "Valithria Dreamwalker" }, // Portal Jockey
        { 10742, "Daily quests for the Venomhide Hatchling" }, // Venomhide Ravasaur
        // The client shows these with another achievement's name.
        { 6624, "Our Daily Bread" }, { 6625, "Our Daily Bread" }, { 5666, "Master Angler of Azeroth" }, { 11258, "Now We're Cookin'" }, { 11267, "Now We're Cookin'" },
        { 10031, "The Siege of Ulduar (25 player)" }, { 10032, "The Antechamber of Ulduar (25 player)" }, { 10033, "The Keepers of Ulduar (25 player)" }, { 10034, "The Descent into Madness (25 player)" },
    };

    // Options without a source here, each among others that have one (Chris, 2026-12-26).
    std::unordered_set<uint32> const NO_SOURCE =
    {
        5276, // The Old Gnome and the Sea: Barrelhead Goby School
        6207, // Have Keg, Will Travel: Brewfest Kodo
        2897, 2898, 2922, 2932, 12599, // Ten Tabards and Twenty-Five Tabards (621, 1020, and 1021)
        4851, 4939, 769, 770, 794, 795, 6250, 6252, 8739, 11223, // 694, 693, 700, 701, 1689, and 3618
        6460, 6473, 6523, 6526, 6542, 6570, 6919, 6986, 7028, 7045, 7099, 7108, 7110, 7951, 7988, 8709, // Tastes Like Chicken (347 and 1832)
        6452, 6942, 6946, 6954, 8871, 8999, 9000, 9013, // It's Happy Hour Somewhere (346 and 1833)
    };

    // Achievements only a Progression character can earn, and the stage at which even that ends (Chris, 2026-12-26).
    std::map<uint32, uint8> const GONE_AT = { { 425, 13 }, { 430, 13 }, { 432, 18 }, { 533, 13 }, { 684, 13 }, { 879, 2 }, { 2019, 16 }, { 2079, 8 }, { 2116, 7 }, { 61600, 2 }, { 61601, 2 }, { 61659, 13 } };

    // Pairs that count as one although the five opposing champions have other names on each side: both Trials of the Champion.
    std::map<uint32, uint32> const SAME_BY_HAND = { { 4296, 3778 }, { 4298, 4297 } };

    std::unordered_map<uint32, std::string> sTexts;
    std::set<uint32> sSame;

    // A criterion as text, for comparing two achievements; one that asks for a merged achievement reads as its partner's.
    using Conditions = std::unordered_map<uint32, std::vector<std::string>>;
    std::string Print(AchievementCriteriaEntry const* c, Conditions const& conditions, std::map<uint32, uint32> const& partner)
    {
        uint32 asset = c->raw.field3;
        if (c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_ACHIEVEMENT)
            if (auto itr = partner.find(asset); itr != partner.end())
                asset = itr->second;
        std::string out = std::to_string(c->requiredType) + ":" + std::to_string(asset) + ":" + std::to_string(c->raw.count) + ":" + std::to_string(c->timeLimit);
        if (auto itr = conditions.find(c->ID); itr != conditions.end())
            for (std::string const& d : itr->second)
                out += "|" + d;
        return out;
    }

    std::vector<std::string> PrintAll(AchievementEntry const* ach, Conditions const& conditions, std::map<uint32, uint32> const& partner)
    {
        std::vector<std::string> out;
        if (AchievementCriteriaEntryList const* criteria = sAchievementMgr->GetAchievementCriteriaByAchievement(ach->refAchievement ? ach->refAchievement : ach->ID))
            for (AchievementCriteriaEntry const* c : *criteria)
                out.push_back(Print(c, conditions, partner));
        std::sort(out.begin(), out.end());
        return out;
    }

    bool IsPvp(uint32 category)
    {
        for (uint8 depth = 0; depth < 8; ++depth)
        {
            if (category == CATEGORY_PVP)
                return true;
            AchievementCategoryEntry const* entry = sAchievementCategoryStore.LookupEntry(category);
            if (!entry || entry->parentCategory < 0 || uint32(entry->parentCategory) == category)
                return false;
            category = uint32(entry->parentCategory);
        }
        return false;
    }

    // Finds the achievements that are the very same for both factions. A meta over merged ones is compared after them, so this runs until nothing new is found.
    void FindSame()
    {
        sSame.clear();
        Conditions conditions;
        if (QueryResult result = WorldDatabase.Query("SELECT criteria_id, type, value1, value2, ScriptName FROM achievement_criteria_data ORDER BY criteria_id, type, value1, value2, ScriptName"))
        {
            do
            {
                Field* f = result->Fetch();
                conditions[f[0].Get<uint32>()].push_back(std::to_string(f[1].Get<uint32>()) + "," + std::to_string(f[2].Get<uint32>()) + "," + std::to_string(f[3].Get<uint32>()) + "," + f[4].Get<std::string>());
            } while (result->NextRow());
        }
        // Same name, category, and points on both sides, one of each.
        std::map<std::tuple<std::string, uint32, uint32>, std::array<std::vector<AchievementEntry const*>, 2>> named;
        for (uint32 id = 0; id < sAchievementStore.GetNumRows(); ++id)
            if (AchievementEntry const* ach = sAchievementStore.LookupEntry(id))
                if ((ach->requiredFaction == 0 || ach->requiredFaction == 1) && !(ach->flags & (ACHIEVEMENT_FLAG_HIDDEN | ACHIEVEMENT_FLAG_COUNTER)) && !Goals::IsChallenge(id) && !IsPvp(ach->categoryId))
                    named[{ DbcString(ach->name), ach->categoryId, ach->points }][ach->requiredFaction].push_back(ach);
        std::map<uint32, uint32> partner; // Alliance achievement -> Horde achievement
        for (auto const& [horde, alliance] : SAME_BY_HAND)
            if (sAchievementStore.LookupEntry(horde) && sAchievementStore.LookupEntry(alliance))
                partner[alliance] = horde;
        for (bool found = true; found;)
        {
            found = false;
            for (auto const& [key, sides] : named)
            {
                if (sides[0].size() != 1 || sides[1].size() != 1)
                    continue;
                AchievementEntry const* horde = sides[0].front();
                AchievementEntry const* alliance = sides[1].front();
                if (partner.count(alliance->ID) || horde->count != alliance->count || horde->flags != alliance->flags)
                    continue;
                std::vector<std::string> const a = PrintAll(alliance, conditions, partner);
                if (!a.empty() && a == PrintAll(horde, conditions, partner))
                {
                    partner[alliance->ID] = horde->ID;
                    found = true;
                }
            }
        }
        for (auto const& [alliance, horde] : partner)
            sSame.insert({ alliance, horde });
    }

    void LoadTexts()
    {
        sTexts.clear();
        // id, 8 numbers, 16 names and their mask, 4 numbers, the order: AchievementCriteriafmt in the core's DBCfmt.h.
        constexpr char FORMAT[] = "niiiiiiiixxxxxxxxxxxxxxxxxiiiix";
        constexpr std::size_t FIRST_NAME = 9;
        std::string const path = sWorld->GetDataPath() + "dbc/Achievement_Criteria.dbc";
        DBCFileLoader file;
        if (file.Load(path.c_str(), FORMAT))
        {
            for (uint32 i = 0; i < file.GetNumRows(); ++i)
            {
                DBCFileLoader::Record const row = file.getRecord(i);
                if (char const* text = row.getString(FIRST_NAME); text && *text)
                    sTexts[row.getUInt(0)] = text;
            }
        }
        else
            LOG_ERROR("module", "Journal: could not read {}; criteria without a name show their achievement's name.", path);
        if (QueryResult result = WorldDatabase.Query("SELECT `ID`, `Description_Lang_enUS` FROM `achievement_criteria_dbc`"))
        {
            do
            {
                Field* f = result->Fetch();
                sTexts[f[0].Get<uint32>()] = f[1].IsNull() ? "" : f[1].Get<std::string>();
            } while (result->NextRow());
        }
    }
}

namespace Journal::Criteria
{
    void Load()
    {
        LoadTexts();
        FindSame();
    }

    std::string Label(uint32 criterion)
    {
        auto itr = LABELS.find(criterion);
        return itr != LABELS.end() ? itr->second : "";
    }

    std::string Text(uint32 criterion)
    {
        auto itr = sTexts.find(criterion);
        if (itr == sTexts.end())
            return "";
        std::string text = itr->second;
        text.erase(0, text.find_first_not_of(" \t\r\n"));
        text.erase(text.find_last_not_of(" \t\r\n") + 1);
        return text.find_first_not_of("0123456789") == std::string::npos ? "" : text; // a bare number is a developer's spell id
    }

    bool IsPlaceholder(std::string const& name)
    {
        return name.find("NPC Equip") != std::string::npos || name.find("QUEST FLAG") != std::string::npos;
    }

    bool IsOff(uint32 criterion)
    {
        return sDisableMgr->IsDisabledFor(DISABLE_TYPE_ACHIEVEMENT_CRITERIA, criterion, nullptr);
    }

    bool HasNoSource(uint32 criterion)
    {
        return NO_SOURCE.count(criterion) > 0;
    }

    uint32 TaughtBy(uint32 item)
    {
        ItemTemplate const* proto = sObjectMgr->GetItemTemplate(item);
        if (!proto)
            return 0;
        for (_Spell const& spell : proto->Spells)
            if (spell.SpellId > 0 && spell.SpellTrigger == ITEM_SPELLTRIGGER_LEARN_SPELL_ID)
                return uint32(spell.SpellId);
        // An item whose use is the mount or pet itself.
        return proto->Spells[0].SpellId > 0 ? uint32(proto->Spells[0].SpellId) : 0;
    }

    uint8 GoneAt(uint32 achievement)
    {
        auto itr = GONE_AT.find(achievement);
        return itr != GONE_AT.end() ? itr->second : 0;
    }

    bool IsSame(uint32 achievement)
    {
        return sSame.count(achievement) > 0;
    }
}
