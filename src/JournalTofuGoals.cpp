/*
 * mod-forever-journal, Tofu Worldview fork: the rules, counters, and grants of the server's own achievements, 60018 to 60321 (IDs: JournalTofuGoals.h).
 *
 * Guard (CanCheckCriteria): they progress only for characters whose progress is recorded (Journal::Account::Tracked: altbots count, random and addclass bots never), the level 19 ones only at level 19 or lower, and a class's only on that class. mod-retail-achievements asks through the same hook at each login and holds back every other module's criteria of the type it goes through, nested completions included; the login check here runs after it (LOGIN_CHECK_DELAY), so what it held back is counted then.
 *
 * Counters: criteria on made-up creatures are raised to the recorded number, never added to blindly, and never once the achievement is held. What is recorded is read once at login (Counts) and kept up to date in memory as each event comes in, because the tables are written asynchronously and an event's own row cannot be read back yet.
 *   bounties    different targets killed of each kind. A target's kind is its guild, which it can leave, and mod_forever_journal_tofu_pvp_kills keeps no kind, so the first kill of a target of a kind is recorded as KIND_BOUNTY_TARGET (JournalAccount.h). A kill from before that gets the kind its target has at the next login. The rows outlive the target: a deleted bot still counts, and a new one under its reused GUID counts again. Only targets of the other faction count, as on Bounties.
 *   objectives  mod_forever_journal_tofu_pvp_objectives
 *   figures     the Wintergrasp counts of JournalTofuPvpWintergrasp.cpp (KIND_PVP_FIGURE)
 *   vendor lists  using any item of a list. mod-tofu-buff-vendor has no call that tells its lists apart (TofuBuffVendorRanks.h has one flat item list), so VENDOR_ITEMS holds them, and the startup check compares it with TofuBuffVendor.Slot1 to Slot13. Uses from before count when the Consumables tab recorded them (mod_forever_journal_tofu_collections_used).
 *   stages      the hidden progression quests 66001 to 66018. They count only in Progression mode (player settings mod-challenge-modes 10 and mod-tofu-progression 0), because every other character is held at stage 18, and only above the stage the conf starts such a character at (StartStage).
 *
 * Every class: the all-classes achievements are counted over the account's characters of one faction when a character earns a class's and at login, and granted to that character unless someone on the account has it. Their criteria show the character's own class, and never complete them (IsCompletedCriteria). Journal::Account::Load answers no bot, so what an altbot adds is counted when a player next logs in or earns one.
 *
 * Reward letters: one per account for each of these achievements. The core mails the reward at the end of CompletedAchievement, after the achievements that this one completes in turn have been through all of it, so the letters still to come are a stack (tLetters). The first question of the core's SendMailTo is the hook here: when another character of the account has the achievement, it has the draft drop the item, in memory and in the letter's own transaction, which holds the row saved a moment before, and send nothing. The account is asked with one query on the map thread: by the characters' account index and then the achievement table's primary key, and only when one of these achievements is earned.
 *
 * More items: the core puts one item in a letter. The same hook adds the rest (LetterItems: Landro's boxes and the Level-Up Token) as full stacks, saved in a transaction of their own just before the letter's.
 *
 * Duels: achievement_tofu_duel. The core counts a duel won without naming the loser, right after OnPlayerDuelEnd on the same thread, which does.
 *
 * Released under the MIT License.
 */

#include "JournalTofuGoals.h"

#include "AchievementCriteriaScript.h"
#include "AchievementMgr.h"
#include "AchievementScript.h"
#include "Config.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "Item.h"
#include "Journal.h"
#include "JournalAccount.h"
#include "JournalTofuPvpFigures.h"
#include "JournalTofuPvpProgress.h"
#include "JournalTofuSync.h"
#include "Log.h"
#include "Mail.h"
#include "MailScript.h"
#include "ObjectMgr.h"
#include "Player.h"
#include "PlayerScript.h"
#include "PlayerSettings.h"
#include "QuestDef.h"
#include "Spell.h"
#include "StringFormat.h"
#include "WorldScript.h"
#include "WorldSession.h"
#include <algorithm>
#include <array>
#include <map>
#include <mutex>
#include <set>
#include <sstream>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace
{
    using namespace Journal;
    using namespace Journal::Goals;

    constexpr Milliseconds LOGIN_CHECK_DELAY = 3s;   // mod-retail-achievements' own check runs after 1 s

    // Player settings: Progression mode, and mod-individual-progression's mark that it has put the character at its start.
    std::string const CHALLENGE_SETTINGS = "mod-challenge-modes";
    constexpr uint32 SETTING_PROGRESSION_MODE = 10;
    std::string const PROGRESSION_SETTINGS = "mod-tofu-progression";
    constexpr uint32 SETTING_PROGRESSION_STARTED = 0;

    constexpr uint32 PROGRESSION_QUEST_BASE = 66000;
    constexpr uint8 LAST_STAGE = 18;

    static_assert(PvpFigures::WORKSHOPS == 3 && PvpFigures::TOWERS == 4, "Goals::FigureCriterion goes by these numbers");

    // What Perrin Gravecamp (lists 1 to 9) and Victor Flagg (10 to 13) sell, by TofuBuffVendor.Slot<list> as shipped on 2026-12-24. No item is in two lists.
    std::array<std::vector<uint32>, VENDOR_LISTS> const VENDOR_ITEMS =
    {{
        { 900154, 900155, 900156, 900157 }, // Scrolls
        { 900158, 900159, 900160, 900161 }, // Battle Elixirs
        { 900108, 900162, 900163, 900164, 900165 }, // Guardian Elixirs
        { 900166, 900167, 900112, 900190, 900220, 900221, 900222, 900223, 900224 }, // Well Fed
        { 900191, 900192, 900193 }, // Perfumes
        { 900194, 900195, 900196, 900197 }, // Lovely Cards
        { 900168, 900169, 900170 }, // Weapon Enhancements
        { 900226, 900227, 900228, 900229 }, // Class Buffs
        { 900109, 900110, 900111, 900198, 900199, 900200, 900201, 900202, 900203, 900204, 900205, 900206, 900207, 900208, 900209, 900210, 900211, 900212, 900213, 900214 }, // Stacking Buffs
        { 900171, 900172, 900173, 900174, 900175, 900176, 900177 }, // Potions
        { 900178, 900179, 900180, 900181, 900215, 900216 }, // Runes
        { 900182, 900183, 900184 }, // Engineering Consumables
        { 900185, 900186, 900187, 900188, 900189, 900114, 900115, 900117, 900118, 900217, 900218, 900219 }, // World Goods
    }};

    // The list an item is in, 1 to 13, or 0.
    uint8 VendorListOf(uint32 item)
    {
        static std::unordered_map<uint32, uint8> const lists = []
        {
            std::unordered_map<uint32, uint8> out;
            for (uint8 list = 0; list < VENDOR_LISTS; ++list)
                for (uint32 id : VENDOR_ITEMS[list])
                    out[id] = list + 1;
            return out;
        }();
        auto itr = lists.find(item);
        return itr == lists.end() ? 0 : itr->second;
    }

    // ---- counters ----

    // A bounty target of a kind in the record table: KIND_BOUNTY_TARGET's id. Character GUIDs stay far below the 2^30 this has room for.
    constexpr uint32 TargetKey(uint32 guid, Bounty kind) { return guid * 4 + kind; }

    Bounty BountyOf(char tier)
    {
        return tier == 'M' ? BOUNTY_MAP : tier == 'A' ? BOUNTY_ASSASSIN : tier == 'E' ? BOUNTY_ELITE : BOUNTY_KINDS;
    }

    // What is recorded of one online character: what the tables held at login and every event since.
    struct Counts
    {
        std::unordered_set<uint32> killed;              // bounty targets killed at least once, of any kind
        std::unordered_set<uint32> targets;             // the same by TargetKey
        std::array<uint32, BOUNTY_KINDS> bounties{};
        std::set<uint32> objectives;
        std::map<uint32, uint32> figures;
        std::set<uint8> vendorLists;
    };

    std::mutex sCountsLock;
    std::unordered_map<uint32, Counts> sCounts;   // by character

    // Reads a character's records, and gives the kills from before kinds were recorded the kind their target has now. One query over primary keys, waited for: altbots' sessions answer no asynchronous one.
    Counts LoadCounts(Player* player)
    {
        Counts out;
        uint32 const guid = player->GetGUID().GetCounter();
        QueryResult result = CharacterDatabase.Query(
            "SELECT CAST(1 AS UNSIGNED), CAST(k.`ganker` AS UNSIGNED), CAST(COALESCE(gm.`guildid`, 0) AS UNSIGNED), CAST(c.`race` AS UNSIGNED) FROM `mod_forever_journal_tofu_pvp_kills` k "
            "JOIN `characters` c ON c.`guid` = k.`ganker` LEFT JOIN `guild_member` gm ON gm.`guid` = k.`ganker` WHERE k.`guid` = {} AND k.`kills` > 0 "
            "UNION ALL SELECT CAST(2 AS UNSIGNED), CAST(`objective` AS UNSIGNED), CAST(0 AS UNSIGNED), CAST(0 AS UNSIGNED) FROM `mod_forever_journal_tofu_pvp_objectives` WHERE `guid` = {} "
            "UNION ALL SELECT CAST(3 AS UNSIGNED), CAST(`id` AS UNSIGNED), CAST(`count` AS UNSIGNED), CAST(`kind` AS UNSIGNED) FROM `mod_forever_journal_tofu_account_record` WHERE `guid` = {} AND `kind` IN ({}, {}) "
            "UNION ALL SELECT CAST(4 AS UNSIGNED), CAST(`item` AS UNSIGNED), CAST(0 AS UNSIGNED), CAST(0 AS UNSIGNED) FROM `mod_forever_journal_tofu_collections_used` WHERE `guid` = {}",
            guid, guid, guid, uint32(Account::KIND_PVP_FIGURE), uint32(Account::KIND_BOUNTY_TARGET), guid);
        if (!result)
            return out;
        struct Kill { uint32 target; uint32 guild; uint8 race; };
        std::vector<Kill> kills;
        std::unordered_set<uint32> known;   // targets with a recorded kind
        do
        {
            Field* f = result->Fetch();
            uint64 const part = f[0].Get<uint64>();
            uint32 const id = uint32(f[1].Get<uint64>());
            uint32 const value = uint32(f[2].Get<uint64>());
            uint64 const extra = f[3].Get<uint64>();
            if (part == 1)
            {
                out.killed.insert(id);
                kills.push_back({ id, value, uint8(extra) });
            }
            else if (part == 2)
                out.objectives.insert(id);
            else if (part == 3 && extra == Account::KIND_PVP_FIGURE)
                out.figures[id] = value;
            else if (part == 3 && id % 4 < BOUNTY_KINDS)
            {
                out.targets.insert(id);
                out.bounties[id % 4] += value;
                known.insert(id / 4);
            }
            else if (part == 4)
                if (uint8 const list = VendorListOf(id))
                    out.vendorLists.insert(list);
        } while (result->NextRow());

        TeamId const team = player->GetTeamId(true);
        for (Kill const& k : kills)
        {
            Bounty const kind = known.count(k.target) || Player::TeamIdForRace(k.race) == team ? BOUNTY_KINDS : BountyOf(PvpProgress::BountyTierOfGuild(k.guild));
            if (kind == BOUNTY_KINDS)
                continue;
            out.targets.insert(TargetKey(k.target, kind));
            ++out.bounties[kind];
            Account::Record(player, Account::KIND_BOUNTY_TARGET, TargetKey(k.target, kind));
        }
        return out;
    }

    // Raises a made-up criterion's progress to the recorded number. The core refuses the other faction's achievements, and every one in GM mode.
    void Raise(Player* player, uint32 criterion, uint32 to)
    {
        AchievementCriteriaEntry const* c = sAchievementCriteriaStore.LookupEntry(criterion);
        AchievementMgr* mgr = player->GetAchievementMgr();
        if (!to || !c || !mgr || c->requiredType != ACHIEVEMENT_CRITERIA_TYPE_KILL_CREATURE || c->kill_creature.creatureID != MadeUpAsset(criterion) || player->HasAchieved(c->referredAchievement))
            return;
        CriteriaProgress const* progress = mgr->GetCriteriaProgress(c);
        uint32 const now = progress ? progress->counter : 0;
        to = std::min<uint32>(to, c->kill_creature.creatureCount);
        if (to > now)
            player->UpdateAchievementCriteria(ACHIEVEMENT_CRITERIA_TYPE_KILL_CREATURE, MadeUpAsset(criterion), to - now);
    }

    void RaiseBounties(Player* player, Bounty kind, uint32 count)
    {
        for (BountyGoal const& goal : BOUNTIES)
            if (goal.kind == kind)
                Raise(player, goal.criterion, count);
    }

    void RaiseObjective(Player* player, uint32 objective)
    {
        Raise(player, ObjectiveCriterion(objective, player->GetTeamId(true)), 1);
    }

    // The fish achievements, to the character's Fish caught.
    void RaiseFish(Player* player)
    {
        AchievementCriteriaEntry const* caught = sAchievementCriteriaStore.LookupEntry(FISH_CAUGHT_CRITERION);
        AchievementMgr* mgr = player->GetAchievementMgr();
        CriteriaProgress const* progress = caught && mgr ? mgr->GetCriteriaProgress(caught) : nullptr;
        if (!progress)
            return;
        // A copy: raising a count changes the map the progress is in.
        uint32 const fish = progress->counter;
        for (uint32 step = 0; step < FISH_STEP_COUNT; ++step)
            Raise(player, FIRST_FISH_CRITERION + step, fish);
    }

    // Everything recorded, at login.
    void RaiseAll(Player* player)
    {
        Counts counts;
        {
            std::lock_guard<std::mutex> guard(sCountsLock);
            auto itr = sCounts.find(player->GetGUID().GetCounter());
            if (itr == sCounts.end())
                return;
            counts = itr->second;
        }
        for (uint8 kind = 0; kind < BOUNTY_KINDS; ++kind)
            RaiseBounties(player, Bounty(kind), counts.bounties[kind]);
        for (uint32 objective : counts.objectives)
            RaiseObjective(player, objective);
        for (auto const& [figure, count] : counts.figures)
            Raise(player, FigureCriterion(figure, player->GetTeamId(true)), count);
        for (uint8 list : counts.vendorLists)
            Raise(player, FIRST_VENDOR_LIST_CRITERION + list - 1, 1);
    }

    // ---- progression ----

    // The stage mod-individual-progression starts a character of Progression mode at, by its conf: that much was given, not played. The defaults are that module's own.
    uint8 StartStage(Player* player)
    {
        uint8 start = sConfigMgr->GetOption<uint8>("IndividualProgression.StartingProgression", 0, false);
        if (player->getRace(true) == RACE_DRAENEI || player->getRace(true) == RACE_BLOODELF)
            start = std::max(start, sConfigMgr->GetOption<uint8>("IndividualProgression.tbcRacesStartingProgression", 0, false));
        if (player->getClass() == DEATH_KNIGHT)
            start = std::max(start, sConfigMgr->GetOption<uint8>("IndividualProgression.DeathKnightStartingProgression", 13, false));
        return start;
    }

    void CheckStage(Player* player, uint8 stage)
    {
        if (!stage || !player->GetPlayerSetting(CHALLENGE_SETTINGS, SETTING_PROGRESSION_MODE).value || !player->GetPlayerSetting(PROGRESSION_SETTINGS, SETTING_PROGRESSION_STARTED).value)
            return;
        uint8 const start = StartStage(player);
        for (Goal goal : { GOAL_CLASSIC, GOAL_OUTLAND, GOAL_NORTHREND })
            if (stage >= StageOf(goal) && StageOf(goal) > start)
                if (uint32 const criterion = CriterionOf(goal, player->getClass(), player->GetTeamId(true)))
                    Raise(player, criterion, 1);
    }

    uint8 ReachedStage(Player* player)
    {
        for (uint8 stage = LAST_STAGE; stage; --stage)
            if (player->IsQuestRewarded(PROGRESSION_QUEST_BASE + stage))
                return stage;
        return 0;
    }

    // ---- every class ----

    // Grants the all-classes achievements the account's characters of this faction have earned together and nobody has yet.
    void CheckAllClasses(Player* player)
    {
        TeamId const team = player->GetTeamId(true);
        std::vector<uint32> ids;
        for (uint8 g = 0; g < GOAL_COUNT; ++g)
        {
            uint32 const all = Id(Goal(g), ALL_CLASSES, team);
            if (!all || player->HasAchieved(all))
                continue;
            ids.push_back(all);
            for (uint8 cls : CLASSES)
                if (uint32 const id = Id(Goal(g), cls, team))
                    ids.push_back(id);
        }
        if (ids.empty())
            return;
        Account::Load(player, { { Account::KIND_ACHIEVEMENT, ids } }, [team](Player* viewer, Account::Snapshot const& snap)
        {
            // In GM mode the core gives no achievement, and says so for each.
            if (!viewer || viewer->IsGameMaster() || viewer->GetTeamId(true) != team)
                return;
            Account::View const view = team == TEAM_HORDE ? Account::View::HORDE : Account::View::ALLIANCE;
            for (uint8 g = 0; g < GOAL_COUNT; ++g)
            {
                uint32 const all = Id(Goal(g), ALL_CLASSES, team);
                AchievementEntry const* ach = sAchievementStore.LookupEntry(all);
                if (!ach || viewer->HasAchieved(all) || snap.Has(Account::KIND_ACHIEVEMENT, all))
                    continue;
                bool const every = std::all_of(std::begin(CLASSES), std::end(CLASSES), [&](uint8 cls)
                {
                    return !Exists(Goal(g), cls) || snap.Has(Account::KIND_ACHIEVEMENT, Id(Goal(g), cls, team), view);
                });
                // The character that gets it has a part of the set itself (an altbot may have earned the last one, and no altbot is asked).
                if (!every || !viewer->HasAchieved(Id(Goal(g), viewer->getClass(), team)))
                    continue;
                viewer->CompletedAchievement(ach);
                LOG_INFO("module", "mod-forever-journal: {} finished achievement {} with every class of its account", viewer->GetName(), all);
            }
        });
    }

    // ---- the login check ----

    // Set while the login check runs on this thread: it asks CheckAllClasses once, at its end.
    thread_local bool tLoginCheck = false;

    // The achievements of ours made of others: (achievement, the one asked for). Filled at startup.
    std::vector<std::pair<uint32, uint32>> sParts;

    void LoginCheck(Player* player)
    {
        tLoginCheck = true;
        RaiseAll(player);
        RaiseFish(player);
        CheckStage(player, ReachedStage(player));
        // What was held before these existed, or while something kept it from counting. An achievement this completes counts for the ones made of it by itself.
        std::set<uint32> held;
        for (auto const& [ach, part] : sParts)
            if (!player->HasAchieved(ach) && player->HasAchieved(part))
                held.insert(part);
        for (uint32 part : held)
            player->UpdateAchievementCriteria(ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_ACHIEVEMENT, part);
        tLoginCheck = false;
        CheckAllClasses(player);
    }

    // ---- reward letters ----

    // Achievements of ours completed on this thread whose letter the core has yet to send, the innermost last.
    struct Letter { ObjectGuid player; uint32 achievement; };
    thread_local std::vector<Letter> tLetters;

    // Letters sent since the server started, by account and achievement: another character's achievement may not be in the database yet.
    std::mutex sSentLock;
    std::map<std::pair<uint32, uint32>, ObjectGuid> sSent;

    // Whether a draft is the achievement's reward letter, written as the core writes it (AchievementMgr::CompletedAchievement).
    bool IsLetterOf(MailDraft const& draft, MailSender const& sender, Player* player, uint32 achievement)
    {
        AchievementEntry const* ach = sAchievementStore.LookupEntry(achievement);
        AchievementReward const* reward = ach ? sAchievementMgr->GetAchievementReward(ach) : nullptr;
        if (!reward || sender.GetMailMessageType() != MAIL_CREATURE || sender.GetSenderId() != reward->sender)
            return false;
        if (reward->mailTemplate)
            return draft.GetMailTemplateId() == reward->mailTemplate;
        std::string subject = reward->subject;
        std::string text = reward->text;
        LocaleConstant const locale = player->GetSession()->GetSessionDbLocaleIndex();
        if (locale != LOCALE_enUS)
            if (AchievementRewardLocale const* loc = sAchievementMgr->GetAchievementRewardLocale(ach))
            {
                ObjectMgr::GetLocaleString(loc->Subject, locale, subject);
                ObjectMgr::GetLocaleString(loc->Text, locale, text);
            }
        return draft.GetSubject() == subject && draft.GetBody() == text;
    }

    // Whether another character of the account has had the letter, or has the achievement it comes with. Remembers this one otherwise.
    bool AccountHadLetter(Player* player, uint32 achievement)
    {
        uint32 const account = player->GetSession()->GetAccountId();
        {
            std::lock_guard<std::mutex> guard(sSentLock);
            auto const [itr, added] = sSent.try_emplace({ account, achievement }, player->GetGUID());
            if (!added)
                return itr->second != player->GetGUID();
        }
        bool const had = CharacterDatabase.Query("SELECT 1 FROM `characters` c JOIN `character_achievement` a ON a.`guid` = c.`guid` AND a.`achievement` = {} WHERE c.`account` = {} AND c.`guid` <> {} LIMIT 1",
            achievement, account, player->GetGUID().GetCounter()) != nullptr;
        if (had)
        {
            // An empty GUID is nobody's: whoever else earns it is refused without asking again.
            std::lock_guard<std::mutex> guard(sSentLock);
            sSent[{ account, achievement }] = ObjectGuid::Empty;
        }
        return had;
    }

    // By achievement, filled at startup and never changed after.
    std::unordered_map<uint32, std::vector<LetterItem>> sLetterItems;

    void LoadLetterItems()
    {
        sLetterItems.clear();
        if (!WorldDatabase.Query("SHOW TABLES LIKE 'tofu_achievement_letter_items'"))
        {
            LOG_ERROR("module", "mod-forever-journal: the world table tofu_achievement_letter_items is missing (the internal repo's SQL), so achievement letters carry only their one item.");
            return;
        }
        if (QueryResult result = WorldDatabase.Query("SELECT `achievement`, `item`, `count` FROM `tofu_achievement_letter_items` ORDER BY `achievement`, `item` DESC"))
            do
            {
                Field* f = result->Fetch();
                uint32 const achievement = f[0].Get<uint16>();
                uint32 const item = f[1].Get<uint32>();
                if (!sObjectMgr->GetItemTemplate(item))
                    LOG_ERROR("module", "mod-forever-journal: the letter of achievement {} has item {}, which does not exist; it is left out", achievement, item);
                else
                    sLetterItems[achievement].push_back({ item, f[2].Get<uint16>() });
            } while (result->NextRow());
    }

    void AddLetterItems(MailDraft& draft, Player* player, uint32 achievement)
    {
        AchievementReward const* reward = sAchievementMgr->GetAchievementReward(sAchievementStore.LookupEntry(achievement));
        uint32 slots = MAX_MAIL_ITEMS - (reward && reward->itemId ? 1 : 0);
        CharacterDatabaseTransaction trans = CharacterDatabase.BeginTransaction();
        for (LetterItem const& extra : LetterItems(achievement))
        {
            uint32 const stack = std::max<uint32>(1, sObjectMgr->GetItemTemplate(extra.item)->GetMaxStackSize());
            for (uint32 left = extra.count; left;)
            {
                if (!slots)
                {
                    LOG_ERROR("module", "mod-forever-journal: the letter of achievement {} to {} has no room for {} more of item {}; does it still stack?", achievement, player->GetName(), left, extra.item);
                    break;
                }
                uint32 const count = std::min(left, stack);
                if (Item* item = Item::CreateItem(extra.item, count, player))
                {
                    item->SaveToDB(trans);
                    draft.AddItem(item);
                    --slots;
                }
                left -= count;
            }
        }
        CharacterDatabase.CommitTransaction(trans);
    }

    // ---- duels ----

    // The last duel won on this thread.
    struct Duel { ObjectGuid winner; bool counts = false; };
    thread_local Duel tDuel;

    // ---- startup ----

    void CheckData()
    {
        std::string wrong;
        auto report = [&wrong](std::string const& what) { wrong += (wrong.empty() ? "" : ", ") + what; };
        auto achievement = [&](uint32 id, int32 faction)
        {
            AchievementEntry const* ach = sAchievementStore.LookupEntry(id);
            if (!ach)
                report("achievement " + std::to_string(id) + " is missing");
            else if (int32(ach->requiredFaction) != faction)
                report("achievement " + std::to_string(id) + " has the wrong faction");
        };
        auto criterion = [&](uint32 id, uint32 ach, uint32 type, uint32 asset)
        {
            AchievementCriteriaEntry const* c = sAchievementCriteriaStore.LookupEntry(id);
            if (!c)
                report("criterion " + std::to_string(id) + " is missing");
            else if (c->referredAchievement != ach || c->requiredType != type || c->kill_creature.creatureID != asset)
                report("criterion " + std::to_string(id) + " is not the one expected");
            // Without a row the core never counts a kill criterion.
            else if (type == ACHIEVEMENT_CRITERIA_TYPE_KILL_CREATURE && !sAchievementMgr->GetCriteriaDataSet(c))
                report("criterion " + std::to_string(id) + " has no achievement_criteria_data row");
        };
        auto madeUp = [&](uint32 id, uint32 ach) { criterion(id, ach, ACHIEVEMENT_CRITERIA_TYPE_KILL_CREATURE, MadeUpAsset(id)); };

        for (uint32 id = FIRST_PVP; id <= LAST_PVP; ++id)
            if (!sAchievementStore.LookupEntry(id))
                report("achievement " + std::to_string(id) + " is missing");
        for (uint8 list = 0; list < VENDOR_LISTS; ++list)
            madeUp(FIRST_VENDOR_LIST_CRITERION + list, FULL_FLAGG);
        for (BountyGoal const& goal : BOUNTIES)
            madeUp(goal.criterion, goal.achievement);
        for (TeamId team : { TEAM_ALLIANCE, TEAM_HORDE })
        {
            int32 const faction = team == TEAM_HORDE ? ACHIEVEMENT_FACTION_HORDE : ACHIEVEMENT_FACTION_ALLIANCE;
            for (uint32 objective : OBJECTIVES)
                madeUp(ObjectiveCriterion(objective ? objective : team == TEAM_HORDE ? SILITHYST_H : SILITHYST_A, team), team == TEAM_HORDE ? EVERY_BANNER_H : EVERY_BANNER_A);
            for (uint32 figure : { uint32(PvpFigures::WORKSHOPS), uint32(PvpFigures::TOWERS) })
                madeUp(FigureCriterion(figure, team), team == TEAM_HORDE ? SIEGE_ENGINEER_H : SIEGE_ENGINEER_A);
            for (uint8 g = 0; g < GOAL_COUNT; ++g)
            {
                Goal const goal = Goal(g);
                uint32 const all = Id(goal, ALL_CLASSES, team);
                achievement(all, faction);
                uint32 part = CriterionOf(goal, ALL_CLASSES, team);
                for (uint8 cls : CLASSES)
                {
                    uint32 const id = Id(goal, cls, team);
                    if (!id)
                        continue;
                    achievement(id, faction);
                    if (StageOf(goal))
                        madeUp(CriterionOf(goal, cls, team), id);
                    else
                        criterion(CriterionOf(goal, cls, team), id, ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_ACHIEVEMENT, ChallengeOf(goal));
                    criterion(part++, all, ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_ACHIEVEMENT, id);
                }
            }
        }
        for (uint32 step = 0; step < FISH_STEP_COUNT; ++step)
        {
            achievement(FIRST_FISHING + step, ACHIEVEMENT_FACTION_ANY);
            madeUp(FIRST_FISH_CRITERION + step, FIRST_FISHING + step);
        }
        achievement(LAST_FISHING, ACHIEVEMENT_FACTION_ANY);
        achievement(FULL_RUN, ACHIEVEMENT_FACTION_ANY);
        madeUp(FULL_RUN_CRITERION, FULL_RUN);
        if (!wrong.empty())
            LOG_ERROR("module", "mod-forever-journal: achievements 60018 to 60321: {}. Those can't be earned until the achievement tables have them (the internal repo's SQL) and the server restarts.", wrong);
    }

    // Whether the vendors still sell what VENDOR_ITEMS says, when mod-tofu-buff-vendor's conf is loaded.
    void CheckVendorLists()
    {
        for (uint8 list = 1; list <= VENDOR_LISTS; ++list)
        {
            std::string const key = "TofuBuffVendor.Slot" + std::to_string(list);
            std::string const slot = sConfigMgr->GetOption<std::string>(key, "", false);
            std::size_t const bar = slot.rfind('|');
            if (bar == std::string::npos)
                continue;
            std::string tokens = slot.substr(bar + 1);
            std::replace(tokens.begin(), tokens.end(), ',', ' ');
            std::istringstream in(tokens);
            std::set<uint32> sold;
            for (std::string token; in >> token;)
            {
                uint32 item = 0;
                if (ParseUInt(std::string_view(token).substr(0, token.find(':')), item))
                    sold.insert(item);
            }
            if (sold != std::set<uint32>(VENDOR_ITEMS[list - 1].begin(), VENDOR_ITEMS[list - 1].end()))
                LOG_ERROR("module", "mod-forever-journal: {} sells other items than VENDOR_ITEMS in JournalTofuGoals.cpp has for list {}; The Full Flagg goes by the latter", key, uint32(list));
        }
    }

    // ---- scripts ----

    class JournalTofuGoalsGuard : public AchievementScript
    {
    public:
        JournalTofuGoalsGuard() : AchievementScript("JournalTofuGoalsGuard", { ACHIEVEMENTHOOK_CAN_CHECK_CRITERIA, ACHIEVEMENTHOOK_IS_COMPLETED_CRITERIA }) { }

        // Map threads, for every criterion the core looks at: the ID first.
        bool CanCheckCriteria(AchievementMgr* mgr, AchievementCriteriaEntry const* criteria) override
        {
            uint32 const id = criteria->referredAchievement;
            if (!IsOurs(id))
                return true;
            Player* player = mgr->GetPlayer();
            if (!player || !Account::Tracked(player))
                return false;
            if (IsLevel19(id) && player->GetLevel() > MAX_LEVEL_19)
                return false;
            Place const place = PlaceOf(id);
            return !place || place.IsAllClasses() || place.classId == player->getClass();
        }

        // One character has one class, so it can't have them all; and should the data ever ask for less, only CheckAllClasses grants these.
        bool IsCompletedCriteria(AchievementMgr* /*mgr*/, AchievementCriteriaEntry const* /*criteria*/, AchievementEntry const* achievement, CriteriaProgress const* /*progress*/) override
        {
            return !PlaceOf(achievement->ID).IsAllClasses();
        }
    };

    class JournalTofuGoalsPlayer : public PlayerScript
    {
    public:
        JournalTofuGoalsPlayer() : PlayerScript("JournalTofuGoalsPlayer",
            {
                PLAYERHOOK_ON_LOGIN,
                PLAYERHOOK_ON_LOGOUT,
                PLAYERHOOK_ON_ACHI_COMPLETE,
                PLAYERHOOK_ON_PLAYER_COMPLETE_QUEST,
                PLAYERHOOK_ON_SPELL_CAST,
                PLAYERHOOK_ON_DUEL_END,
                PLAYERHOOK_ON_CRITERIA_PROGRESS,
            }) { }

        void OnPlayerLogin(Player* player) override
        {
            if (!GetConfig().enabled || !Account::Tracked(player))
                return;
            Counts counts = LoadCounts(player);
            {
                std::lock_guard<std::mutex> guard(sCountsLock);
                sCounts[player->GetGUID().GetCounter()] = std::move(counts);
            }
            // While the character is still loading, its client wouldn't hear of what it earns.
            player->m_Events.AddEventAtOffset([player] { LoginCheck(player); }, LOGIN_CHECK_DELAY);
        }

        void OnPlayerLogout(Player* player) override
        {
            std::lock_guard<std::mutex> guard(sCountsLock);
            sCounts.erase(player->GetGUID().GetCounter());
        }

        // Before the core completes the achievements made of this one and sends the reward.
        void OnPlayerAchievementComplete(Player* player, AchievementEntry const* ach) override
        {
            if (!IsOurs(ach->ID))
                return;
            if (AchievementReward const* reward = sAchievementMgr->GetAchievementReward(ach); reward && reward->sender && (LetterOncePerAccount(ach->ID) || Sync::IsGranting(player)))
                tLetters.push_back({ player->GetGUID(), ach->ID });
            if (Place const place = PlaceOf(ach->ID); place && !place.IsAllClasses() && !tLoginCheck && GetConfig().enabled)
                CheckAllClasses(player);
        }

        void OnPlayerCompleteQuest(Player* player, Quest const* quest) override
        {
            uint32 const id = quest->GetQuestId();
            if (id > PROGRESSION_QUEST_BASE && id <= PROGRESSION_QUEST_BASE + LAST_STAGE && GetConfig().enabled && Account::Tracked(player))
                CheckStage(player, uint8(id - PROGRESSION_QUEST_BASE));
        }

        // As JournalCollections.cpp records a use: any spell cast from the item.
        void OnPlayerSpellCast(Player* player, Spell* spell, bool /*skipCheck*/) override
        {
            Item* item = spell ? spell->m_CastItem : nullptr;
            uint8 const list = item && player ? VendorListOf(item->GetEntry()) : 0;
            if (list && GetConfig().enabled && Account::Tracked(player))
                Raise(player, FIRST_VENDOR_LIST_CRITERION + list - 1, 1);
        }

        // Map threads, for every count that changes: the ID first. Fish caught has just gone up.
        void OnPlayerCriteriaProgress(Player* player, AchievementCriteriaEntry const* criteria) override
        {
            if (criteria->ID == FISH_CAUGHT_CRITERION && GetConfig().enabled && Account::Tracked(player))
                RaiseFish(player);
        }

        void OnPlayerDuelEnd(Player* winner, Player* loser, DuelCompleteType type) override
        {
            tDuel = {};
            if (winner && loser && type == DUEL_WON)
                tDuel = { winner->GetGUID(), winner->GetSession()->GetAccountId() != loser->GetSession()->GetAccountId() };
        }
    };

    class JournalTofuGoalsMail : public MailScript
    {
    public:
        JournalTofuGoalsMail() : MailScript("JournalTofuGoalsMail", { MAILHOOK_ON_BEFORE_MAIL_DRAFT_SEND_MAIL_TO }) { }

        void OnBeforeMailDraftSendMailTo(MailDraft* draft, MailReceiver const& receiver, MailSender const& sender, MailCheckMask& /*checked*/, uint32& /*deliver_delay*/, uint32& /*custom_expiration*/, bool& deleteMailItemsFromDB, bool& sendMail) override
        {
            Player* player = tLetters.empty() ? nullptr : receiver.GetPlayer();
            if (!draft || !player)
                return;
            // Other letters may go out in between: another module's for the same achievement, or a stock achievement's.
            auto const itr = std::find_if(tLetters.rbegin(), tLetters.rend(), [&](Letter const& l) { return l.player == player->GetGUID() && IsLetterOf(*draft, sender, player, l.achievement); });
            if (itr == tLetters.rend())
                return;
            uint32 const achievement = itr->achievement;
            // Those after it were inside it, so their letters are done.
            tLetters.erase(std::next(itr).base(), tLetters.end());
            if (!AccountHadLetter(player, achievement))
            {
                AddLetterItems(*draft, player, achievement);
                return;
            }
            deleteMailItemsFromDB = true;
            sendMail = false;
            LOG_INFO("module", "mod-forever-journal: no reward letter to {} for achievement {}: its account has had it", player->GetName(), achievement);
        }
    };

    // Ten Paces, Turn, and Ten Paces, Draw: a duel against one's own account doesn't count.
    class JournalTofuGoalsDuel : public AchievementCriteriaScript
    {
    public:
        JournalTofuGoalsDuel() : AchievementCriteriaScript("achievement_tofu_duel") { }

        bool OnCheck(Player* source, Unit* /*target*/, uint32 /*criteria*/) override
        {
            return source && tDuel.counts && tDuel.winner == source->GetGUID();
        }
    };

    class JournalTofuGoalsWorld : public WorldScript
    {
    public:
        JournalTofuGoalsWorld() : WorldScript("JournalTofuGoalsWorld", { WORLDHOOK_ON_STARTUP }) { }

        void OnStartup() override
        {
            sParts.clear();
            for (uint32 id = 0; id < sAchievementCriteriaStore.GetNumRows(); ++id)
                if (AchievementCriteriaEntry const* c = sAchievementCriteriaStore.LookupEntry(id))
                    if (IsOurs(c->referredAchievement) && c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_COMPLETE_ACHIEVEMENT && !PlaceOf(c->referredAchievement).IsAllClasses())
                        sParts.emplace_back(c->referredAchievement, c->complete_achievement.linkedAchievement);
            CheckData();
            CheckVendorLists();
            LoadLetterItems();
        }
    };
}

namespace Journal::Goals
{
    std::vector<LetterItem> const& LetterItems(uint32 achievement)
    {
        static std::vector<LetterItem> const none;
        auto const itr = sLetterItems.find(achievement);
        return itr == sLetterItems.end() ? none : itr->second;
    }

    void OnBountyKill(Player* killer, Player* victim)
    {
        if (!killer || !victim || killer == victim || killer->GetTeamId(true) == victim->GetTeamId(true) || !Account::Tracked(killer))
            return;
        Bounty const kind = BountyOf(PvpProgress::BountyTier(victim));
        if (kind == BOUNTY_KINDS)
            return;
        uint32 const target = victim->GetGUID().GetCounter();
        uint32 count = 0;
        bool added = false;
        {
            std::lock_guard<std::mutex> guard(sCountsLock);
            auto itr = sCounts.find(killer->GetGUID().GetCounter());
            if (itr == sCounts.end())
                return;   // not seen logging in; the next login reads the kill
            Counts& counts = itr->second;
            // A target with a kind recorded but no kill is a new character under a deleted one's GUID (the kill rows go with the target).
            bool const first = counts.killed.insert(target).second;
            added = counts.targets.insert(TargetKey(target, kind)).second || first;
            if (added)
                ++counts.bounties[kind];
            count = counts.bounties[kind];
        }
        if (added)
            Account::Record(killer, Account::KIND_BOUNTY_TARGET, TargetKey(target, kind));
        RaiseBounties(killer, kind, count);
    }

    void OnObjective(Player* player, uint32 objective)
    {
        if (!player || !Account::Tracked(player))
            return;
        {
            std::lock_guard<std::mutex> guard(sCountsLock);
            if (auto itr = sCounts.find(player->GetGUID().GetCounter()); itr != sCounts.end())
                itr->second.objectives.insert(objective);
        }
        RaiseObjective(player, objective);
    }

    void OnFigure(Player* player, uint32 figure, uint32 amount)
    {
        if (!player || !Account::Tracked(player))
            return;
        uint32 count = 0;
        {
            std::lock_guard<std::mutex> guard(sCountsLock);
            auto itr = sCounts.find(player->GetGUID().GetCounter());
            if (itr == sCounts.end())
                return;
            count = itr->second.figures[figure] += amount;
        }
        Raise(player, FigureCriterion(figure, player->GetTeamId(true)), count);
    }
}

void AddJournalTofuGoals()
{
    new JournalTofuGoalsGuard();
    new JournalTofuGoalsPlayer();
    new JournalTofuGoalsMail();
    new JournalTofuGoalsDuel();
    new JournalTofuGoalsWorld();
}
