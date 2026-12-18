/*
 * mod-forever-journal, Tofu Worldview fork: the Challenges tab (mod-challenge-modes), server side (batch dec18-journal, T3). Addon side: addon/Journal/TofuChallenges.lua.
 *
 * Reads mod-challenge-modes' own loaded settings (ChallengeModes.h, its definitions as read from challenge_modes.conf) and the character's player settings, so a conf change shows after a restart or .reload config, as the shrine does. Built without mod-challenge-modes, CHL answers with no challenges.
 *
 *   CHL:<req>  -> CHLR:<req>:<rows>:<module on 0/1>:<master achievement>:<master gold copper>:<hard modes done for the master>:<hard modes in all>, CHLD rows, CHLE
 *       C,<index>,<status>,<end level>,<talent points>,<gold copper>,<achievement>,<title bit index>,<name>,<title name>
 *           index   mod-challenge-modes' setting index (0 Hardcore, 2 Self Crafted, 3 Green Quality, 6 Quest Only, 9 One Rate, 10 Progression)
 *           status  0 not taken, 1 active, 2 completed, 3 Hardcore character dead
 *           end level 0: it never ends (Progression); rewards are summed over every level; title bit index -1 when there is none
 *       R,<index>,<text>          the rules, in pieces (join them in order)
 *       I,<index>,<item>,<count>  an item in the reward letter
 *       K,<index>,<name>          a redemption code in the reward letter (what it is for)
 *       P,<tier>,<name>,<next>    the character's progression tier, its name and the next gate (only for a Progression character)
 *
 * Released under the MIT License.
 */

#include "Journal.h"
#include "JournalTofu.h"
#include "AchievementMgr.h"
#include "DBCStores.h"
#include "Player.h"
#include "QuestDef.h"
#include <algorithm>
#include <cctype>
#include <string>
#include <vector>

#if __has_include("ChallengeModes.h")
#include "ChallengeModes.h"
#define TOFU_JOURNAL_HAS_CHALLENGES 1
#endif

#if __has_include("IndividualProgressionAnnounce.h")
#include "IndividualProgressionAnnounce.h"
#define TOFU_JOURNAL_HAS_TIER_NAMES 1
#endif

namespace
{
    using namespace Journal;

    // mod-individual-progression's tier: the highest rewarded hidden quest 66001 to 66018 (as Journal.cpp's ProgressionState reads it).
    constexpr uint32 PROGRESSION_QUEST_BASE = 66000;
    constexpr uint8 PROGRESSION_TIER_MAX = 18;

    // Splits text into pieces short enough for a row, at spaces.
    std::vector<std::string> Pieces(std::string const& text, std::size_t size)
    {
        std::vector<std::string> out;
        std::size_t start = 0;
        while (start < text.size())
        {
            std::size_t end = std::min(text.size(), start + size);
            if (end < text.size())
            {
                std::size_t space = text.rfind(' ', end);
                if (space != std::string::npos && space > start)
                    end = space + 1;
            }
            out.push_back(text.substr(start, end - start));
            start = end;
        }
        return out;
    }

#ifdef TOFU_JOURNAL_HAS_CHALLENGES
    // The challenges in the order the shrine offers them.
    ChallengeModeSettings const CHALLENGES[] = { SETTING_HARDCORE, SETTING_SELF_CRAFTED, SETTING_ITEM_QUALITY_LEVEL, SETTING_ONE_RATE, SETTING_QUEST_XP_ONLY, SETTING_PROGRESSION };

    // The rules in a line, as the shrine's popups put them (mod-challenge-modes, ChallengeModes.cpp, gobject_challenge_modes Describe). Keep in step with the shrine; the module keeps its text private.
    std::string Rules(ChallengeModeSettings setting)
    {
        std::string group = " While it is active you can only group with other challenge characters.";
        switch (setting)
        {
            case SETTING_HARDCORE: return "If you die, this character is dead for good." + group + " Ends at level 80.";
            case SETTING_SELF_CRAFTED: return "You can only equip items you crafted yourself. Exempt: items needed for a quest, starting weapons and gear, tools such as fishing poles, shirts, tabards, and bags." + group + " Ends at level 80.";
            case SETTING_ITEM_QUALITY_LEVEL: return "You can only equip items of green (Uncommon) quality or lower. Exempt: bags and quivers." + group + " Ends at level 80.";
            case SETTING_ONE_RATE: return "Your personal XP rate (.xp) is set to x1 and locked." + group + " Ends at level 80.";
            case SETTING_QUEST_XP_ONLY: return "Kills give you no XP (your pet still gets its kill XP). Your personal XP rate (.xp) is set to x2 and locked, or stays x1 if One Rate is also on, so quests, exploration, and other XP are doubled." + group + " Ends at level 80.";
            case SETTING_PROGRESSION: return "The world opens up raid tier by raid tier, starting in Classic, and your level cap rises as you clear each tier. Rewards at level 80. Ends when you clear the final raid tier.";
            default: return "";
        }
    }

    // A mod-tcg-vendors reward_group key as words: PROMO_LIL_XT -> Lil Xt.
    std::string CodeName(std::string const& key)
    {
        std::string text = key;
        for (char const* prefix : { "PROMO_", "TCG_" })
            if (text.rfind(prefix, 0) == 0)
                text = text.substr(std::string(prefix).size());
        bool start = true;
        for (char& c : text)
        {
            if (c == '_')
            {
                c = ' ';
                start = true;
                continue;
            }
            c = start ? char(std::toupper(uint8(c))) : char(std::tolower(uint8(c)));
            start = false;
        }
        return text;
    }

    uint8 Status(Player* player, ChallengeModeSettings setting)
    {
        if (setting == SETTING_HARDCORE && player->GetPlayerSetting("mod-challenge-modes", HARDCORE_DEAD).value)
            return 3;
        if (sChallengeModes->challengeEnabledForPlayer(setting, player))
            return 1;
        if (sChallengeModes->isCompleted(player, setting))
            return 2;
        return 0;
    }

    uint8 Tier(Player* player)
    {
        uint8 tier = 0;
        for (uint8 i = 1; i <= PROGRESSION_TIER_MAX; ++i)
            if (player->GetQuestStatus(PROGRESSION_QUEST_BASE + i) == QUEST_STATUS_REWARDED)
                tier = i;
        return tier;
    }
#endif

    void HandleChallenges(Player* player, std::string_view /*command*/, std::string const& req, std::vector<std::string_view> const& /*args*/)
    {
        std::vector<std::string> rows;
        bool on = false;
        uint32 master = 0, masterGold = 0, masterDone = 0, masterOf = 0;
#ifdef TOFU_JOURNAL_HAS_CHALLENGES
        ChallengeModes const* cm = sChallengeModes;
        on = cm->enabled();
        master = cm->masterAchievementId;
        masterGold = cm->masterGoldReward;
        if (on)
        {
            for (ChallengeModeSettings setting : CHALLENGES)
            {
                ChallengeDefinition const* def = cm->getDefinition(setting);
                if (!def || !def->enable)
                    continue;
                uint32 talents = 0, gold = 0, achievement = 0;
                for (auto const& [level, points] : def->talentRewards)
                    talents += points;
                for (auto const& [level, copper] : def->goldRewards)
                    gold += copper;
                for (auto const& [level, ids] : def->achievementRewards)
                    if (!ids.empty() && !achievement)
                        achievement = ids.front();
                // The title comes with the achievement (achievement_reward), as the shrine says; a TitleRewards title otherwise.
                int32 titleBit = -1;
                std::string titleName;
                uint32 titleId = 0;
                if (AchievementEntry const* ach = achievement ? sAchievementStore.LookupEntry(achievement) : nullptr)
                    if (AchievementReward const* reward = sAchievementMgr->GetAchievementReward(ach))
                        titleId = reward->titleId[player->GetTeamId() == TEAM_ALLIANCE ? 0 : 1];
                for (auto const& [level, ids] : def->titleRewards)
                    if (!titleId && !ids.empty())
                        titleId = ids.front();
                if (CharTitlesEntry const* title = titleId ? sCharTitlesStore.LookupEntry(titleId) : nullptr)
                {
                    titleBit = int32(title->bit_index);
                    titleName = DbcString(player->getGender() == GENDER_FEMALE && title->nameFemale[LOCALE_enUS] && *title->nameFemale[LOCALE_enUS] ? title->nameFemale : title->nameMale);
                }
                std::string index = std::to_string(uint32(setting));
                rows.push_back("C," + index + "," + std::to_string(Status(player, setting)) + "," + std::to_string(def->disableLevel) + "," + std::to_string(talents) + "," + std::to_string(gold) + "," + std::to_string(achievement) + "," + std::to_string(titleBit) + "," + Escape(def->displayName, 40) + "," + Escape(titleName, 50));
                for (std::string const& piece : Pieces(Rules(setting), 90))
                    rows.push_back("R," + index + "," + Escape(piece, 90));
                for (auto const& [level, items] : def->itemRewards)
                    for (ChallengeItemReward const& item : items)
                        rows.push_back("I," + index + "," + std::to_string(item.itemId) + "," + std::to_string(item.count));
                for (auto const& [level, keys] : def->tcgCodeRewards)
                    for (std::string const& key : keys)
                        rows.push_back("K," + index + "," + Escape(CodeName(key), 60));
                // Master of Challenges counts the hard modes' achievements (not Progression).
                if (setting != SETTING_PROGRESSION && achievement)
                {
                    ++masterOf;
                    if (player->HasAchieved(achievement))
                        ++masterDone;
                }
            }
            if (cm->challengeEnabledForPlayer(SETTING_PROGRESSION, player))
            {
                uint8 tier = Tier(player);
                std::string name = "Tier " + std::to_string(tier), next = "";
#ifdef TOFU_JOURNAL_HAS_TIER_NAMES
                // A tier with no entry uses the last entry below it (as mod-individual-progression-announce does).
                for (IPAnnounceStateName const& s : IPAnnounceStates)
                    if (s.level <= tier)
                    {
                        name = s.name;
                        next = s.nextGate;
                    }
#endif
                rows.push_back("P," + std::to_string(tier) + "," + Escape(name, 60) + "," + Escape(next, 60));
            }
        }
#endif
        Send(player, "CHLR:" + req + ":" + std::to_string(rows.size()) + ":" + (on ? "1" : "0") + ":" + std::to_string(master) + ":" + std::to_string(masterGold) + ":" + std::to_string(masterDone) + ":" + std::to_string(masterOf));
        SendRows(player, "CHLD:" + req, rows);
        Send(player, "CHLE:" + req);
    }
}

void AddJournalTofuChallenges()
{
    Journal::RegisterCommand("CHL", HandleChallenges, 1.0f);
}
