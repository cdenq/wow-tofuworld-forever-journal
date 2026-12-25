/*
 * mod-forever-journal, Tofu Worldview fork: the Challenges and Progression sub-tabs of Accomplishments (claude/cj/achievements.md), server side. Addon side: addon/Journal/TofuChallenges.lua and TofuProgression.lua.
 *
 * Everything shown is read from the server: the challenges, their rules text, and their rewards from mod-challenge-modes (ChallengeModes.h, as loaded from challenge_modes.conf), the tier names from mod-individual-progression-announce, and what each character did from its player settings (character_settings, source mod-challenge-modes) and rewarded quests.
 *
 *   CHL:<req>  -> CHLR:<req>:<rows>:<module on 0/1>:<master achievement>:<master gold copper>:<reward mail sender's name>:<this character can take challenges now 0/1>, CHLD rows, CHLE
 *       C,<index>,<end level>,<talent points>,<gold copper>,<achievement>,<title bit index>,<name>,<title name>
 *           index   mod-challenge-modes' setting index (0 Hardcore, 2 Self-Made, 3 Threadbare, 6 Wayfarer, 9 The Long Road, 10 Progression, 14 Exiled)
 *           end level 0: it never ends (Progression); rewards are summed over every level; title bit index -1 when there is none
 *       R,<index>,<text>          the rules, in pieces (join them in order)
 *       I,<index>,<item>,<count>  an item in the reward letter
 *       K,<index>,<name>          a redemption code in the reward letter (what it is for)
 *       T,<tier>,<name>,<next>    a progression tier, its name, and the next gate
 *       S,<guid>,<name>,<team 0 Alliance, 1 Horde>,<class>,<level>,<active>,<completed>,<dead 0/1>,<master 0/1>,<tier>
 *           one per character of the account, the viewer first. active and completed are masks, bit 1 << index; dead: a Hardcore character that died; master: it has the master achievement; tier: its progression tier, only for a character on Progression, else -1
 *
 *   CHLT:<req>:<index>  -> CHLTR:<req>:<ok|no>:<reason>, CHLTE   takes a challenge for good; the reason is a sentence for the player, - when it was taken
 *   CHLB:<req>:<player guid>:<spell>  -> CHLBR:<req>:<rows>, CHLBD rows, CHLBE   the lines of one of an online player's status buffs (ChallengeModes::statusLines), one L,<text> each; none for a buff without a list, or no buff
 *
 * The addon counts from the S rows by character, faction, account, and class. The viewer's state comes from memory, every other character's from the database, so an online altbot lags until its next save.
 *
 * Released under the MIT License.
 */

#include "Journal.h"
#include "JournalAccount.h"
#include "JournalTofu.h"
#include "AchievementMgr.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "ObjectAccessor.h"
#include "ObjectMgr.h"
#include "Player.h"
#include "PlayerSettings.h"
#include "QueryResult.h"
#include "QuestDef.h"
#include "StringFormat.h"
#include "WorldSession.h"
#include <algorithm>
#include <cctype>
#include <map>
#include <memory>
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

    // mod-individual-progression's tier: the highest rewarded hidden quest 66001 to 66018 (not Journal::ProgressionState, which is always the last tier in GM mode).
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
    ChallengeModeSettings const CHALLENGES[] = { SETTING_HARDCORE, SETTING_SELF_CRAFTED, SETTING_ITEM_QUALITY_LEVEL, SETTING_ONE_RATE, SETTING_QUEST_XP_ONLY, SETTING_EXILED, SETTING_PROGRESSION };

    // The shrine's own rules text without the name in front. A template, so the module still builds with a mod-challenge-modes that keeps its text private; then there is no text.
    template <typename Modes>
    std::string Rules(Modes const* modes, ChallengeModeSettings setting)
    {
        if constexpr (requires { modes->describe(setting); modes->describeGroupRule(setting); })
        {
            std::string text = modes->describe(setting);
            std::string const name = modes->getDisplayName(setting) + ": ";
            if (text.rfind(name, 0) == 0)
                text.erase(0, name.size());
            if (!text.empty())
                text[0] = char(std::toupper(uint8(text[0])));
            std::string const group = modes->describeGroupRule(setting);
            return group.empty() ? text : text + " " + group;
        }
        else
            return "";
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

    std::string const SETTINGS_SOURCE = "mod-challenge-modes";

    // What one character did with each challenge, from its player settings.
    struct State
    {
        uint32 active = 0;
        uint32 completed = 0;
        bool dead = false;
    };

    State StateFrom(PlayerSettingVector const& settings)
    {
        auto value = [&](uint32 index) { return index < settings.size() ? settings[index].value : 0; };
        State s;
        for (ChallengeModeSettings setting : CHALLENGES)
            if (sChallengeModes->challengeEnabled(setting) && value(setting))
                s.active |= 1u << setting;
        s.completed = value(SETTING_COMPLETED);
        s.dead = value(HARDCORE_DEAD) != 0;
        return s;
    }

    PlayerSettingVector SettingsOf(Player* player)
    {
        PlayerSettingVector out(CHALLENGE_MODE_COUNT); // every index, the flags included
        for (uint32 i = 0; i < out.size(); ++i)
            out[i] = player->GetPlayerSetting(SETTINGS_SOURCE, i);
        return out;
    }

    // The challenges and tiers themselves: the same for every character but the title's wording.
    void AddDefinitions(Player* player, std::vector<std::string>& rows)
    {
        ChallengeModes const* cm = sChallengeModes;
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
            std::string const index = std::to_string(uint32(setting));
            rows.push_back("C," + index + "," + std::to_string(def->disableLevel) + "," + std::to_string(talents) + "," + std::to_string(gold) + "," + std::to_string(achievement) + "," + std::to_string(titleBit) + "," + Escape(def->displayName, 40) + "," + Escape(titleName, 50));
            for (std::string const& piece : Pieces(Rules(cm, setting), 90))
                rows.push_back("R," + index + "," + Escape(piece, 90));
            for (auto const& [level, items] : def->itemRewards)
                for (ChallengeItemReward const& item : items)
                    rows.push_back("I," + index + "," + std::to_string(item.itemId) + "," + std::to_string(item.count));
            for (auto const& [level, keys] : def->tcgCodeRewards)
                for (std::string const& key : keys)
                    rows.push_back("K," + index + "," + Escape(CodeName(key), 60));
        }
#ifdef TOFU_JOURNAL_HAS_TIER_NAMES
        for (IPAnnounceStateName const& s : IPAnnounceStates)
            rows.push_back("T," + std::to_string(s.level) + "," + Escape(s.name, 60) + "," + Escape(s.nextGate, 60));
#endif
    }

    void SendChallenges(Player* player, std::string const& req, Account::Snapshot const& snap, std::map<uint32, State> const& states)
    {
        ChallengeModes const* cm = sChallengeModes;
        std::vector<std::string> rows;
        AddDefinitions(player, rows);
        for (Account::Character const& c : snap.characters)
        {
            auto itr = states.find(c.guid);
            State const s = itr != states.end() ? itr->second : State();
            int32 tier = -1;
            if (s.active & (1u << SETTING_PROGRESSION))
            {
                tier = 0;
                for (uint8 i = 1; i <= PROGRESSION_TIER_MAX; ++i)
                    if (std::vector<Account::Done> const* who = snap.Who(Account::KIND_QUEST, PROGRESSION_QUEST_BASE + i))
                        if (std::any_of(who->begin(), who->end(), [&c](Account::Done const& d) { return d.guid == c.guid; }))
                            tier = i;
            }
            bool master = false;
            if (std::vector<Account::Done> const* who = cm->masterAchievementId ? snap.Who(Account::KIND_ACHIEVEMENT, cm->masterAchievementId) : nullptr)
                master = std::any_of(who->begin(), who->end(), [&c](Account::Done const& d) { return d.guid == c.guid; });
            rows.push_back(Acore::StringFormat("S,{},{},{},{},{},{},{},{},{},{}", c.guid, Escape(c.name), c.team, c.cls, c.level, s.active, s.completed, s.dead ? 1 : 0, master ? 1 : 0, tier));
        }
        CreatureTemplate const* sender = cm->rewardMailSender ? sObjectMgr->GetCreatureTemplate(cm->rewardMailSender) : nullptr;
        Send(player, "CHLR:" + req + ":" + std::to_string(rows.size()) + ":1:" + std::to_string(cm->masterAchievementId) + ":" + std::to_string(cm->masterGoldReward) + ":" + Escape(sender ? sender->Name : "") + ":" + (cm->canTakeChallenges(player) ? "1" : "0"));
        SendRows(player, "CHLD:" + req, rows);
        Send(player, "CHLE:" + req);
    }

    void TakeChallenge(Player* player, std::string const& req, uint32 index)
    {
        std::string reason;
        bool const offered = std::any_of(std::begin(CHALLENGES), std::end(CHALLENGES), [index](ChallengeModeSettings setting) { return uint32(setting) == index; });
        bool const taken = offered && sChallengeModes->takeChallenge(player, ChallengeModeSettings(index), &reason);
        if (!taken && reason.empty())
            reason = "This character cannot take that challenge.";
        Send(player, "CHLTR:" + req + ":" + (taken ? "ok" : "no") + ":" + Escape(taken ? "" : reason, 180));
        Send(player, "CHLTE:" + req);
    }

    void SendStatusLines(Player* player, std::string const& req, uint32 guid, uint32 spell)
    {
        std::vector<std::string> rows;
        if (Player* target = ObjectAccessor::FindPlayerByLowGUID(guid))
            for (std::string const& line : sChallengeModes->statusLines(target, ChallengeStatusBuff(spell)))
                rows.push_back("L," + Escape(line, 90));
        Send(player, "CHLBR:" + req + ":" + std::to_string(rows.size()));
        SendRows(player, "CHLBD:" + req, rows);
        Send(player, "CHLBE:" + req);
    }
#endif

    void SendOff(Player* player, std::string const& req)
    {
        Send(player, "CHLR:" + req + ":0:0:0:0:-:0");
        Send(player, "CHLE:" + req);
    }

    void HandleChallenges(Player* player, std::string_view command, std::string const& req, [[maybe_unused]] std::vector<std::string_view> const& args)
    {
#ifdef TOFU_JOURNAL_HAS_CHALLENGES
        uint32 number = 0, spell = 0;
        if (command == "CHLT" || command == "CHLB")
        {
            if (args.size() < 3 || !ParseUInt(args[2], number) || (command == "CHLB" && (args.size() < 4 || !ParseUInt(args[3], spell))))
                SendError(player, req, "bad");
            else if (command == "CHLT")
                TakeChallenge(player, req, number);
            else
                SendStatusLines(player, req, number, spell);
            return;
        }
#endif
        if (command != "CHL")
        {
            SendError(player, req, "unknown");
            return;
        }
#ifdef TOFU_JOURNAL_HAS_CHALLENGES
        if (sChallengeModes->enabled())
        {
            std::vector<uint32> tiers;
            for (uint8 i = 1; i <= PROGRESSION_TIER_MAX; ++i)
                tiers.push_back(PROGRESSION_QUEST_BASE + i);
            Account::Request request = { { Account::KIND_QUEST, tiers } };
            if (sChallengeModes->masterAchievementId)
                request.push_back({ Account::KIND_ACHIEVEMENT, { sChallengeModes->masterAchievementId } });
            // The roster, tiers, and master achievement first, then every character's settings.
            Account::Load(player, request, [req](Player* viewer, Account::Snapshot const& loaded)
            {
                auto snap = std::make_shared<Account::Snapshot>(loaded);
                WorldSession* session = viewer->GetSession();
                ObjectGuid const guid = viewer->GetGUID();
                std::string const query = Acore::StringFormat(
                    "SELECT CAST(c.`guid` AS UNSIGNED), s.`data` FROM `character_settings` s JOIN `characters` c ON c.`guid` = s.`guid` "
                    "WHERE c.`account` = {} AND c.`deleteInfos_Name` IS NULL AND s.`source` = '{}'", snap->account, SETTINGS_SOURCE);
                session->GetQueryProcessor().AddCallback(CharacterDatabase.AsyncQuery(query).WithCallback([session, guid, snap, req](QueryResult result)
                {
                    Player* current = session->GetPlayer();
                    if (!current || current->GetGUID() != guid)
                        return;
                    std::map<uint32, State> states;
                    if (result)
                    {
                        do
                        {
                            Field* f = result->Fetch();
                            states[uint32(f[0].Get<uint64>())] = StateFrom(PlayerSettingsStore::ParseSettingsData(f[1].Get<std::string>()));
                        } while (result->NextRow());
                    }
                    states[snap->viewer] = StateFrom(SettingsOf(current));
                    SendChallenges(current, req, *snap, states);
                }));
            });
            return;
        }
#endif
        SendOff(player, req);
    }
}

void AddJournalTofuChallenges()
{
    Journal::RegisterCommand("CHL", HandleChallenges, 2.0f);
}
