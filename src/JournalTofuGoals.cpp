/*
 * mod-forever-journal, Tofu Worldview fork: the rules, counters, and grants of the server's own achievements, 60018 to 60398, and the guard of all of them (IDs: JournalTofuGoals.h; the counters of 60399 and up: JournalTofuIsland.cpp).
 *
 * Guard (CanCheckCriteria): they progress only for characters whose progress is recorded (Journal::Account::Tracked: altbots count, random and addclass bots never), the level 19 ones only at level 19 or lower, and a class's only on that class. A Warsong Gulch win goes by the level the character entered the game at (EntryLevel), because the honor of the winning game pays experience before the win counts. mod-retail-achievements asks through the same hook at each login and holds back every other module's criteria of the type it goes through, nested completions included; the login check here runs after it (LOGIN_CHECK_DELAY), so what it held back is counted then.
 *
 * Counters: criteria on made-up creatures are raised to the recorded number, never added to blindly, and never once the achievement is held. One whose number was lowered to what a character already has saved is finished here, because the core never looks at a full criterion again. What is recorded is read once at login (Counts) and kept up to date in memory as each event comes in, because the tables are written asynchronously and an event's own row cannot be read back yet.
 *   bounties    different targets killed of each kind. A target's kind is its guild, which it can leave, and mod_forever_journal_tofu_pvp_kills keeps no kind, so the first kill of a target of a kind is recorded as KIND_BOUNTY_TARGET (JournalAccount.h). A kill from before that gets the kind its target has at the next login. The rows outlive the target: a deleted bot still counts, and a new one under its reused GUID counts again. Only targets of the other faction count, as on Bounties.
 *   objectives  mod_forever_journal_tofu_pvp_objectives
 *   figures     the Wintergrasp counts of JournalTofuPvpWintergrasp.cpp (KIND_PVP_FIGURE)
 *   vendor lists  using any item of a list. mod-tofu-buff-vendor has no call that tells its lists apart (TofuBuffVendorRanks.h has one flat item list), so VENDOR_ITEMS holds them, and the startup check compares it with TofuBuffVendor.Slot1 to Slot13. Uses from before count when the Consumables tab recorded them (mod_forever_journal_tofu_collections_used).
 *   stages      the hidden progression quests 66001 to 66018. They count only in Progression mode (player settings mod-challenge-modes 10 and mod-tofu-progression 0), because every other character is held at stage 18, and only above the stage the conf starts such a character at (StartStage).
 *
 *   used items    each twink consumable used at level 19 or lower (KIND_TWINK_USED), for Time Is Money and Fell Off the Back of a Kodo. Rage Potion and Thistle Tea, which only some classes can use, don't count there.
 *   bought items  Rage Potion and Thistle Tea, for Tea and Temper: Bind on Pickup and sold to different classes, so the purchases of every character of the account and the same faction count (KIND_TWINK_BOUGHT)
 *   bigger        each different player at least BIGGER_LEVELS above the killer, killed at level 19 or lower (KIND_BIGGER_VICTIM)
 *   squads        elite duos and trios, from the kills of their members now (PvpProgress::BountyMembers): beaten as often as the least killed member was killed
 *   same target   the most kills of one target of each kind, from mod_forever_journal_tofu_pvp_kills
 *   every target  the guilds' members are read again every ROSTER_SECONDS; the achievement completes when each living enemy member is among the kills, at the kill, at login, or when they are read again. Its criterion only says done or not; the Journal's bar counts the targets there are now, by faction (EveryTargets, JournalTofuProgress.cpp)
 *   states        health, enchants, buffs, paused experience, the Inferno Robe, the Kalu'ak fishing pole, and suffix rerolls are looked at every STATE_CHECK_MS on the world thread, after the maps have updated, for the online characters in sCounts. A reroll count is the day's, and a level only rises, so 10 rerolls seen at level 19 were all made at 19 or lower.
 *
 * One-shot: the first damage to a player at full health by a character of level 19 or lower opens a record of that victim; damage by anyone else (falls and fire count as the victim's own) spoils it, and the kill counts within ONE_SHOT_MS of the opening. A pet's damage is its owner's.
 *
 * Every class: the all-classes achievements are counted over the account's characters of one faction when a character earns a class's and at login, and granted to that character unless someone on the account has it. Their criteria show the character's own class, and never complete them (IsCompletedCriteria). Journal::Account::Load answers no bot, so what an altbot adds is counted when a player next logs in or earns one.
 *
 * Reward letters: every character that gets one of these achievements gets its letter, altbots and copies from Sync included; the core sends it. The core puts one item in a letter, and the rest (LetterItems: Landro's boxes and the Level-Up Token) are added here as full stacks, saved in a transaction of their own just before the letter's, at the first question of the core's SendMailTo. The core mails at the end of CompletedAchievement, after the achievements that this one completes in turn have been through all of it, so the letters still to come are a stack (tLetters).
 *
 * Duels: achievement_tofu_duel. The core counts a duel won without naming the loser, right after OnPlayerDuelEnd on the same thread, which does.
 *
 * Released under the MIT License.
 */

#include "JournalTofuGoals.h"

#include "AchievementCriteriaScript.h"
#include "AllBattlegroundScript.h"
#include "AchievementMgr.h"
#include "AchievementScript.h"
#include "Battleground.h"
#include "Config.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "GameTime.h"
#include "Item.h"
#include "Journal.h"
#include "JournalAccount.h"
#include "JournalTofuPvpFigures.h"
#include "JournalTofuPvpProgress.h"
#include "JournalTofuSync.h"
#include "Log.h"
#include "Mail.h"
#include "MailScript.h"
#include "ObjectAccessor.h"
#include "ObjectMgr.h"
#include "Player.h"
#include "PlayerScript.h"
#include "PlayerSettings.h"
#include "QuestDef.h"
#include "Spell.h"
#include "StringFormat.h"
#include "UnitScript.h"
#include "WorldScript.h"
#include "WorldSession.h"
#include <algorithm>
#include <array>
#include <atomic>
#include <map>
#include <mutex>
#include <set>
#include <sstream>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

#if __has_include("TofuBuffVendorRanks.h")
#include "TofuBuffVendorRanks.h"
#endif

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

    // Whether the vendors sell an item for gold (the stock copies 900154 to 900189 and the four class buffs 900226 to 900229) or for honor (everything smuggled). TofuBuffVendor's conf decides; CheckVendorLists compares.
    constexpr bool SoldForGold(uint32 item) { return (item >= 900154 && item <= 900189) || (item >= 900226 && item <= 900229); }

    constexpr uint32 RAGE_POTION = 900174;
    constexpr uint32 THISTLE_TEA = 900179;
    constexpr bool IsClassLocked(uint32 item) { return item == RAGE_POTION || item == THISTLE_TEA; }
    constexpr uint32 INFERNO_ROBE = 2231;
    constexpr uint32 KALUAK_POLE = 44050;

    // ---- counters ----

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
        std::set<uint32> usedItems;                     // twink consumables used at level 19 or lower
        std::set<uint32> bought;                        // class-locked consumables bought at level 19 or lower by any character of the account and faction
        std::unordered_set<uint32> bigger;              // players at least BIGGER_LEVELS above, killed at level 19 or lower
        std::unordered_map<uint32, uint32> killsOf;     // bounty target: how often killed
        std::array<uint32, BOUNTY_KINDS> same{};        // the most kills of one target of a kind
    };

    std::mutex sCountsLock;
    std::unordered_map<uint32, Counts> sCounts;   // by character

    // Reads a character's records, and gives the kills from before kinds were recorded the kind their target has now. One query over primary keys, waited for: altbots' sessions answer no asynchronous one.
    Counts LoadCounts(Player* player)
    {
        Counts out;
        uint32 const guid = player->GetGUID().GetCounter();
        QueryResult result = CharacterDatabase.Query(
            "SELECT CAST(1 AS UNSIGNED), CAST(k.`ganker` AS UNSIGNED), CAST(COALESCE(gm.`guildid`, 0) AS UNSIGNED), CAST(c.`race` + k.`kills` * 256 AS UNSIGNED) FROM `mod_forever_journal_tofu_pvp_kills` k "
            "JOIN `characters` c ON c.`guid` = k.`ganker` LEFT JOIN `guild_member` gm ON gm.`guid` = k.`ganker` WHERE k.`guid` = {} AND k.`kills` > 0 "
            "UNION ALL SELECT CAST(2 AS UNSIGNED), CAST(`objective` AS UNSIGNED), CAST(0 AS UNSIGNED), CAST(0 AS UNSIGNED) FROM `mod_forever_journal_tofu_pvp_objectives` WHERE `guid` = {} "
            "UNION ALL SELECT CAST(3 AS UNSIGNED), CAST(`id` AS UNSIGNED), CAST(`count` AS UNSIGNED), CAST(`kind` AS UNSIGNED) FROM `mod_forever_journal_tofu_account_record` WHERE `guid` = {} AND `kind` IN ({}, {}, {}, {}) "
            "UNION ALL SELECT CAST(4 AS UNSIGNED), CAST(`item` AS UNSIGNED), CAST(0 AS UNSIGNED), CAST(0 AS UNSIGNED) FROM `mod_forever_journal_tofu_collections_used` WHERE `guid` = {} "
            "UNION ALL SELECT CAST(5 AS UNSIGNED), CAST(r.`id` AS UNSIGNED), CAST(0 AS UNSIGNED), CAST(c.`race` AS UNSIGNED) FROM `mod_forever_journal_tofu_account_record` r JOIN `characters` c ON c.`guid` = r.`guid` WHERE c.`account` = {} AND r.`kind` = {}",
            guid, guid, guid, uint32(Account::KIND_PVP_FIGURE), uint32(Account::KIND_BOUNTY_TARGET), uint32(Account::KIND_TWINK_USED), uint32(Account::KIND_BIGGER_VICTIM), guid, player->GetSession()->GetAccountId(), uint32(Account::KIND_TWINK_BOUGHT));
        if (!result)
            return out;
        struct Kill { uint32 target; uint32 guild; uint8 race; };
        std::vector<Kill> kills;
        std::unordered_set<uint32> known;   // targets with a recorded kind
        TeamId const team = player->GetTeamId(true);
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
                kills.push_back({ id, value, uint8(extra % 256) });
                out.killsOf[id] = uint32(extra / 256);
            }
            else if (part == 2)
                out.objectives.insert(id);
            else if (part == 3 && extra == Account::KIND_PVP_FIGURE)
                out.figures[id] = value;
            else if (part == 3 && extra == Account::KIND_TWINK_USED)
                out.usedItems.insert(id);
            else if (part == 3 && extra == Account::KIND_BIGGER_VICTIM)
                out.bigger.insert(id);
            else if (part == 3 && extra == Account::KIND_BOUNTY_TARGET && id % 4 < BOUNTY_KINDS)
            {
                out.targets.insert(id);
                out.bounties[id % 4] += value;
                known.insert(id / 4);
            }
            else if (part == 4)
                if (uint8 const list = VendorListOf(id))
                    out.vendorLists.insert(list);
            if (part == 5 && Player::TeamIdForRace(uint8(extra)) == team)
                out.bought.insert(id);
        } while (result->NextRow());

        for (Kill const& k : kills)
        {
            Bounty const kind = known.count(k.target) || Player::TeamIdForRace(k.race) == team ? BOUNTY_KINDS : BountyOf(PvpProgress::BountyTierOfGuild(k.guild));
            if (kind == BOUNTY_KINDS)
                continue;
            out.targets.insert(TargetKey(k.target, kind));
            ++out.bounties[kind];
            Account::Record(player, Account::KIND_BOUNTY_TARGET, TargetKey(k.target, kind));
        }
        for (uint32 key : out.targets)
            if (auto itr = out.killsOf.find(key / 4); itr != out.killsOf.end())
                out.same[key % 4] = std::max(out.same[key % 4], itr->second);
        return out;
    }

    // ---- who may get on with which ----

    constexpr uint32 WARSONG_GULCH = 489;

    // The level a character entered its Warsong Gulch game at, by character. A row of an earlier game is told apart by its age, because instance IDs are used again.
    struct Entry { uint32 instance = 0; uint32 at = 0; uint8 level = 0; };
    std::mutex sEntriesLock;
    std::unordered_map<uint32, Entry> sEntries;

    bool IsOfGame(Entry const& e, Battleground* bg)
    {
        constexpr uint32 SLACK_MS = 10000;
        return e.instance == bg->GetInstanceID() && uint32(GameTime::GetGameTimeMS().count()) - e.at <= bg->GetStartTime() + SLACK_MS;
    }

    void NoteEntry(Battleground* bg, Player* player)
    {
        std::lock_guard<std::mutex> guard(sEntriesLock);
        Entry& e = sEntries[player->GetGUID().GetCounter()];
        // Coming back to the same game after a lost connection keeps the first level.
        if (!e.level || !IsOfGame(e, bg))
            e = { bg->GetInstanceID(), uint32(GameTime::GetGameTimeMS().count()), uint8(player->GetLevel()) };
    }

    uint8 EntryLevel(Player* player)
    {
        Battleground* bg = player->GetBattleground();
        if (bg && bg->GetMapId() == WARSONG_GULCH)
        {
            std::lock_guard<std::mutex> guard(sEntriesLock);
            if (auto itr = sEntries.find(player->GetGUID().GetCounter()); itr != sEntries.end() && IsOfGame(itr->second, bg))
                return itr->second.level;
        }
        return player->GetLevel();
    }

    // Whether a character may progress in one of ours now: its progress is recorded, and its level and class fit.
    bool MayProgress(Player* player, uint32 achievement)
    {
        if (!Account::Tracked(player))
            return false;
        uint8 const level = achievement == NINETEEN_WINS || achievement == TEN_WIN ? EntryLevel(player) : player->GetLevel();
        if (IsLevel19(achievement) && level > MAX_LEVEL_19)
            return false;
        if (achievement >= TEN_ENTER && achievement <= TEN_WIN && level != LEVEL_10)
            return false;
        Place const place = PlaceOf(achievement);
        return !place || place.IsAllClasses() || place.classId == player->getClass();
    }

    // Finishes an achievement whose one criterion is already full: its number was lowered to what the character has saved, and the core passes over full criteria (AchievementMgr::CanUpdateCriteria).
    void FinishFull(Player* player, uint32 achievement)
    {
        AchievementEntry const* ach = sAchievementStore.LookupEntry(achievement);
        AchievementCriteriaEntryList const* criteria = sAchievementMgr->GetAchievementCriteriaByAchievement(achievement);
        // The core says so in chat when it refuses one in GM mode.
        if (!ach || !criteria || criteria->size() != 1 || player->IsGameMaster() || (IsOurs(achievement) && !MayProgress(player, achievement)))
            return;
        if (ach->requiredFaction != ACHIEVEMENT_FACTION_ANY && ach->requiredFaction != (player->GetTeamId(true) == TEAM_HORDE ? ACHIEVEMENT_FACTION_HORDE : ACHIEVEMENT_FACTION_ALLIANCE))
            return;
        player->CompletedAchievement(ach);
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
        if (now >= c->kill_creature.creatureCount && to == c->kill_creature.creatureCount)
        {
            FinishFull(player, c->referredAchievement);
            return;
        }
        if (to > now)
            player->UpdateAchievementCriteria(ACHIEVEMENT_CRITERIA_TYPE_KILL_CREATURE, MadeUpAsset(criterion), to - now);
    }

    // The living members of the bounty guilds, by the team that hunts them and by kind. Written on the world thread.
    constexpr uint32 ROSTER_SECONDS = 300;
    std::mutex sRosterLock;
    std::array<std::array<std::vector<uint32>, BOUNTY_KINDS>, 2> sRoster;
    std::array<std::map<uint32, std::vector<uint32>>, 2> sSquads;   // unit -> members, by the team that hunts them

    void ReadRoster()
    {
        std::array<std::array<std::vector<uint32>, BOUNTY_KINDS>, 2> roster;
        std::array<std::map<uint32, std::vector<uint32>>, 2> squads;
        for (PvpProgress::BountyMember const& m : PvpProgress::BountyMembers())
            if (Bounty const kind = BountyOf(m.tier); kind != BOUNTY_KINDS)
            {
                TeamId const hunters = Player::TeamIdForRace(m.race) == TEAM_ALLIANCE ? TEAM_HORDE : TEAM_ALLIANCE;
                roster[hunters][kind].push_back(m.guid);
                if (m.squad)
                    squads[hunters][m.squad].push_back(m.guid);
            }
        std::lock_guard<std::mutex> guard(sRosterLock);
        sRoster = std::move(roster);
        sSquads = std::move(squads);
    }

    bool KilledEvery(TeamId team, Bounty kind, std::unordered_set<uint32> const& targets)
    {
        std::lock_guard<std::mutex> guard(sRosterLock);
        std::vector<uint32> const& members = sRoster[team == TEAM_HORDE ? TEAM_HORDE : TEAM_ALLIANCE][kind];
        return !members.empty() && std::all_of(members.begin(), members.end(), [&](uint32 guid) { return targets.count(TargetKey(guid, kind)) != 0; });
    }

    // The elite goals that go by the units of the elites now.
    struct EliteCounts
    {
        uint32 sameSolo = 0;    // the most kills of one solo elite
        uint32 squads = 0;      // different squads beaten
        uint32 sameSquad = 0;   // the most times one was
        bool everySquad = false;
    };
    EliteCounts CountElites(TeamId team, std::unordered_map<uint32, uint32> const& killsOf)
    {
        EliteCounts out;
        auto kills = [&killsOf](uint32 guid) { auto itr = killsOf.find(guid); return itr == killsOf.end() ? 0u : itr->second; };
        TeamId const own = team == TEAM_HORDE ? TEAM_HORDE : TEAM_ALLIANCE;
        std::lock_guard<std::mutex> guard(sRosterLock);
        std::unordered_set<uint32> mates;
        for (auto const& [unit, members] : sSquads[own])
        {
            uint32 beaten = UINT32_MAX;
            for (uint32 guid : members)
            {
                mates.insert(guid);
                beaten = std::min(beaten, kills(guid));
            }
            out.squads += beaten ? 1 : 0;
            out.sameSquad = std::max(out.sameSquad, beaten);
        }
        out.everySquad = !sSquads[own].empty() && out.squads == sSquads[own].size();
        for (uint32 guid : sRoster[own][BOUNTY_ELITE])
            if (!mates.count(guid))
                out.sameSolo = std::max(out.sameSolo, kills(guid));
        return out;
    }

    void RaiseElites(Player* player, std::unordered_map<uint32, uint32> const& killsOf)
    {
        EliteCounts const elites = CountElites(player->GetTeamId(true), killsOf);
        for (uint32 step = 0; step < SAME_STEPS; ++step)
        {
            Raise(player, FIRST_SAME_CRITERION + SAME_STEPS * BOUNTY_ELITE + step, elites.sameSolo);
            Raise(player, FIRST_SAME_SQUAD_CRITERION + step, elites.sameSquad);
        }
        for (uint32 step = 0; step < SQUAD_STEPS; ++step)
            Raise(player, FIRST_SQUAD_CRITERION + step, elites.squads);
        Raise(player, EVERY_SQUAD_CRITERION, elites.everySquad ? 1 : 0);
    }

    // count: different targets of the kind; same: the most kills of one of them, which RaiseElites counts for elites.
    void RaiseBounties(Player* player, Bounty kind, uint32 count, uint32 same, bool every)
    {
        for (BountyGoal const& goal : BOUNTIES)
            if (goal.kind == kind)
                Raise(player, goal.criterion, count);
        for (BountyGoal const& goal : ALL_BOUNTIES)
            if (goal.kind == kind)
                Raise(player, goal.criterion, every ? 1 : 0);
        for (uint32 step = 0; step < SAME_STEPS && kind != BOUNTY_ELITE; ++step)
            Raise(player, FIRST_SAME_CRITERION + SAME_STEPS * kind + step, same);
    }

    // The achievements that ask for every target, after the guilds were read again: the last one missing may be gone.
    void RaiseEveryBounty(Player* player)
    {
        std::unordered_set<uint32> targets;
        std::unordered_map<uint32, uint32> killsOf;
        {
            std::lock_guard<std::mutex> guard(sCountsLock);
            auto itr = sCounts.find(player->GetGUID().GetCounter());
            if (itr == sCounts.end() || itr->second.targets.empty())
                return;
            targets = itr->second.targets;
            killsOf = itr->second.killsOf;
        }
        TeamId const team = player->GetTeamId(true);
        for (BountyGoal const& goal : ALL_BOUNTIES)
            Raise(player, goal.criterion, KilledEvery(team, goal.kind, targets) ? 1 : 0);
        Raise(player, EVERY_SQUAD_CRITERION, CountElites(team, killsOf).everySquad ? 1 : 0);
    }

    // Time Is Money and Fell Off the Back of a Kodo: the items used.
    void RaiseUsedItems(Player* player, std::set<uint32> const& used)
    {
        uint32 gold = 0, honor = 0;
        for (std::vector<uint32> const& list : VENDOR_ITEMS)
            for (uint32 item : list)
            {
                if (used.count(item) && !IsClassLocked(item))
                    ++(SoldForGold(item) ? gold : honor);
            }
        Raise(player, SecondCriterion(TIME_IS_MONEY), gold);
        Raise(player, SecondCriterion(BACK_OF_A_KODO), honor);
    }

    void RaiseBought(Player* player, std::set<uint32> const& bought)
    {
        TeamId const team = player->GetTeamId(true);
        Raise(player, BoughtCriterion(false, team), bought.count(RAGE_POTION));
        Raise(player, BoughtCriterion(true, team), bought.count(THISTLE_TEA));
    }

    void RaiseBigger(Player* player, uint32 count)
    {
        Raise(player, SecondCriterion(BIGGER_ONE), count);
        Raise(player, SecondCriterion(BIGGER_NINETEEN), count);
    }

    void RaiseObjective(Player* player, uint32 objective)
    {
        Raise(player, ObjectiveCriterion(objective, player->GetTeamId(true)), 1);
    }

    // The enemy faction kill series, to the character's enemy faction kills: its honorable kills and the recorded ones (figures) that gave none.
    void RaiseKills(Player* player, std::map<uint32, uint32> const& figures)
    {
        auto of = [&figures](uint32 figure) { auto itr = figures.find(figure); return itr == figures.end() ? 0u : itr->second; };
        uint32 const kills = PvpFigures::PvpKills(player, of(PvpFigures::PLAYER_KILLS) + of(PvpFigures::NPC_KILLS));
        for (KillStep const& step : KILL_STEPS)
            Raise(player, step.criterion, kills);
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
            RaiseBounties(player, Bounty(kind), counts.bounties[kind], counts.same[kind], KilledEvery(player->GetTeamId(true), Bounty(kind), counts.targets));
        RaiseElites(player, counts.killsOf);
        RaiseUsedItems(player, counts.usedItems);
        RaiseBought(player, counts.bought);
        RaiseBigger(player, uint32(counts.bigger.size()));
        for (uint32 objective : counts.objectives)
            RaiseObjective(player, objective);
        for (auto const& [figure, count] : counts.figures)
            Raise(player, FigureCriterion(figure, player->GetTeamId(true)), count);
        RaiseKills(player, counts.figures);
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
        // Big Fish, Small Pond, from kills made before it existed; the core asks for it only at the next honorable kill.
        player->UpdateAchievementCriteria(ACHIEVEMENT_CRITERIA_TYPE_EARN_HONORABLE_KILL);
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

    // Achievements of ours completed on this thread whose letter carries more than the core's one item and is still to be sent, the innermost last.
    struct Letter { ObjectGuid player; uint32 achievement; };
    thread_local std::vector<Letter> tLetters;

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

    // ---- one-shots ----

    constexpr uint32 ONE_SHOT_MS = 1000;
    struct Opening { ObjectGuid killer; uint32 at = 0; bool alone = false; };
    std::mutex sOpeningsLock;
    std::unordered_map<ObjectGuid, Opening> sOpenings;   // by victim
    std::atomic<uint32> sOpeningCount{0};                // so that damage to a victim without a record takes no lock

    // Map threads, for every hit on the server: cheap tests first. Health is still what it was before the hit.
    void WatchDamage(Unit* attacker, Unit* victim, uint32 damage)
    {
        if (!damage || !victim || !victim->IsPlayer())
            return;
        Player* by = attacker ? attacker->GetCharmerOrOwnerPlayerOrPlayerItself() : nullptr;
        bool const opens = by && by != victim && by->GetLevel() <= MAX_LEVEL_19 && victim->IsFullHealth() && Account::Tracked(by);
        if (!opens && !sOpeningCount.load(std::memory_order_relaxed))
            return;
        std::lock_guard<std::mutex> guard(sOpeningsLock);
        if (opens)
            sOpenings[victim->GetGUID()] = { by->GetGUID(), uint32(GameTime::GetGameTimeMS().count()), true };
        else if (auto itr = sOpenings.find(victim->GetGUID()); itr != sOpenings.end() && (!by || by->GetGUID() != itr->second.killer))
            itr->second.alone = false;
        sOpeningCount.store(uint32(sOpenings.size()), std::memory_order_relaxed);
    }

    // Takes the victim's record: whether the killer brought it down alone from full health in time.
    bool TakeOneShot(Player* killer, Player* victim)
    {
        std::lock_guard<std::mutex> guard(sOpeningsLock);
        auto itr = sOpenings.find(victim->GetGUID());
        if (itr == sOpenings.end())
            return false;
        Opening const o = itr->second;
        sOpenings.erase(itr);
        sOpeningCount.store(uint32(sOpenings.size()), std::memory_order_relaxed);
        return o.alone && o.killer == killer->GetGUID() && uint32(GameTime::GetGameTimeMS().count()) - o.at <= ONE_SHOT_MS;
    }

    void DropOldOpenings()
    {
        uint32 const now = uint32(GameTime::GetGameTimeMS().count());
        std::lock_guard<std::mutex> guard(sOpeningsLock);
        for (auto itr = sOpenings.begin(); itr != sOpenings.end();)
            itr = now - itr->second.at > ONE_SHOT_MS ? sOpenings.erase(itr) : std::next(itr);
        sOpeningCount.store(uint32(sOpenings.size()), std::memory_order_relaxed);
    }

    // ---- states ----

    constexpr uint32 STATE_CHECK_MS = 2000;
    constexpr uint8 ENCHANTED_SLOTS[] = { EQUIPMENT_SLOT_CHEST, EQUIPMENT_SLOT_BACK, EQUIPMENT_SLOT_WRISTS, EQUIPMENT_SLOT_HANDS, EQUIPMENT_SLOT_LEGS, EQUIPMENT_SLOT_FEET, EQUIPMENT_SLOT_MAINHAND };
    constexpr uint8 PERRIN_LISTS = 9;

    uint32 BuffsOf(Player* player)
    {
        uint32 buffs = 0;
        for (uint8 list = 0; list < PERRIN_LISTS; ++list)
            for (uint32 id : VENDOR_ITEMS[list])
                if (ItemTemplate const* proto = sObjectMgr->GetItemTemplate(id))
                    if (std::any_of(std::begin(proto->Spells), std::end(proto->Spells), [player](_Spell const& s) { return s.SpellId > 0 && player->HasAura(uint32(s.SpellId)); }))
                        ++buffs;
        return buffs;
    }

    void CheckStates(Player* player)
    {
#if __has_include("TofuBuffVendorRanks.h")
        uint32 const rerolls = TofuBuffVendor::RerollsToday(player->GetGUID().GetCounter());
        Raise(player, SecondCriterion(HOUSE_ALWAYS_WINS), rerolls);
#else
        uint32 const rerolls = 0;
#endif
        if (player->GetLevel() > MAX_LEVEL_19)
            return;
        Raise(player, SecondCriterion(ONE_MORE_ROLL), rerolls);
        if (player->IsAlive())
            for (uint32 step = 0; step < HEALTH_STEP_COUNT; ++step)
                Raise(player, FIRST_HEALTH_CRITERION + step, player->GetMaxHealth());
        if (player->HasPlayerFlag(PLAYER_FLAGS_NO_XP_GAIN))
            Raise(player, SecondCriterion(STOP_THE_CLOCK), 1);
        if (Item* chest = player->GetItemByPos(INVENTORY_SLOT_BAG_0, EQUIPMENT_SLOT_CHEST); chest && chest->GetEntry() == INFERNO_ROBE)
            Raise(player, RobeCriterion(player->GetTeamId(true)), 1);
        if (!player->HasAchieved(GOT_AWAY) && player->HasItemCount(KALUAK_POLE, 1, true))
            Raise(player, POLE_CRITERION, 1);
        if (!player->HasAchieved(BUFFED))
            Raise(player, SecondCriterion(BUFFED), BuffsOf(player));
        if (!player->HasAchieved(ENCHANTED) && std::all_of(std::begin(ENCHANTED_SLOTS), std::end(ENCHANTED_SLOTS), [player](uint8 slot)
            {
                Item* item = player->GetItemByPos(INVENTORY_SLOT_BAG_0, slot);
                return item && item->GetEnchantmentId(PERM_ENCHANTMENT_SLOT);
            }))
            Raise(player, SecondCriterion(ENCHANTED), 1);
    }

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
        for (BountyGoal const& goal : ALL_BOUNTIES)
            madeUp(goal.criterion, goal.achievement);
        for (uint32 n = 0; n < SAME_STEPS * BOUNTY_KINDS; ++n)
            madeUp(FIRST_SAME_CRITERION + n, FIRST_SAME + n);
        for (uint32 n = 0; n < SQUAD_STEPS; ++n)
            madeUp(FIRST_SQUAD_CRITERION + n, FIRST_SQUAD + n);
        madeUp(EVERY_SQUAD_CRITERION, EVERY_SQUAD);
        for (uint32 n = 0; n < SAME_STEPS; ++n)
            madeUp(FIRST_SAME_SQUAD_CRITERION + n, FIRST_SAME_SQUAD + n);
        for (uint32 step = 0; step < HEALTH_STEP_COUNT; ++step)
            madeUp(FIRST_HEALTH_CRITERION + step, FIRST_HEALTH + step);
        for (uint32 id = BIGGER_ONE; id <= HOUSE_ALWAYS_WINS; ++id)
            if (id != LOST_AND_FOUND && SecondCriterion(id))
                madeUp(SecondCriterion(id), id);
        madeUp(RobeCriterion(TEAM_ALLIANCE), STITCHED_FOR_OUTLAND_A);
        madeUp(RobeCriterion(TEAM_HORDE), STITCHED_FOR_OUTLAND_H);
        achievement(STITCHED_FOR_OUTLAND_A, ACHIEVEMENT_FACTION_ALLIANCE);
        achievement(STITCHED_FOR_OUTLAND_H, ACHIEVEMENT_FACTION_HORDE);
        madeUp(POLE_CRITERION, GOT_AWAY);
        for (bool tea : { false, true })
        {
            madeUp(BoughtCriterion(tea, TEAM_ALLIANCE), TEA_AND_TEMPER_A);
            madeUp(BoughtCriterion(tea, TEAM_HORDE), TEA_AND_TEMPER_H);
        }
        achievement(TEA_AND_TEMPER_A, ACHIEVEMENT_FACTION_ALLIANCE);
        achievement(TEA_AND_TEMPER_H, ACHIEVEMENT_FACTION_HORDE);
        for (uint32 id = FIRST_SECOND; id <= LAST_SECOND; ++id)
            if (!sAchievementStore.LookupEntry(id))
                report("achievement " + std::to_string(id) + " is missing");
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
        for (KillStep const& step : KILL_STEPS)
            madeUp(step.criterion, step.achievement);
        achievement(LAST_FISHING, ACHIEVEMENT_FACTION_ANY);
        achievement(FULL_RUN, ACHIEVEMENT_FACTION_ANY);
        madeUp(FULL_RUN_CRITERION, FULL_RUN);
        if (!wrong.empty())
            LOG_ERROR("module", "mod-forever-journal: achievements 60018 to 60398 and the enemy faction kill series: {}. Those can't be earned until the achievement tables have them (the internal repo's SQL) and the server restarts.", wrong);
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
                {
                    sold.insert(item);
                    if (std::size_t const at = token.find(':'); at != std::string::npos && at + 1 < token.size() && (token[at + 1] == 'g') != SoldForGold(item))
                        LOG_ERROR("module", "mod-forever-journal: {} sells item {} for another currency than SoldForGold in JournalTofuGoals.cpp says; Time Is Money and Fell Off the Back of a Kodo go by the latter", key, item);
                }
            }
            if (sold != std::set<uint32>(VENDOR_ITEMS[list - 1].begin(), VENDOR_ITEMS[list - 1].end()))
                LOG_ERROR("module", "mod-forever-journal: {} sells other items than VENDOR_ITEMS in JournalTofuGoals.cpp has for list {}; The Full Flagg goes by the latter", key, uint32(list));
        }
    }

    // ---- scripts ----

    constexpr uint32 WARSONG_FLAGS_CRITERION = 439;

    class JournalTofuGoalsUnit : public UnitScript
    {
    public:
        JournalTofuGoalsUnit() : UnitScript("JournalTofuGoalsUnit", true, { UNITHOOK_ON_DAMAGE }) { }

        void OnDamage(Unit* attacker, Unit* victim, uint32& damage) override
        {
            WatchDamage(attacker, victim, damage);
        }
    };

    // Warsong Gulch at level 10, and the level each character entered at.
    class JournalTofuGoalsBattleground : public AllBattlegroundScript
    {
    public:
        JournalTofuGoalsBattleground() : AllBattlegroundScript("JournalTofuGoalsBattleground", { ALLBATTLEGROUNDHOOK_ON_BATTLEGROUND_ADD_PLAYER, ALLBATTLEGROUNDHOOK_ON_BATTLEGROUND_END_REWARD }) { }

        void OnBattlegroundAddPlayer(Battleground* bg, Player* player) override
        {
            if (!Counts(bg, player))
                return;
            NoteEntry(bg, player);
            if (player->GetLevel() == LEVEL_10)
                Raise(player, SecondCriterion(TEN_ENTER), 1);
        }

        void OnBattlegroundEndReward(Battleground* bg, Player* player, TeamId winner) override
        {
            if (Counts(bg, player) && EntryLevel(player) == LEVEL_10 && player->GetBgTeamId() == winner)
                Raise(player, SecondCriterion(TEN_WIN), 1);
        }

    private:
        static bool Counts(Battleground* bg, Player* player)
        {
            return bg && player && bg->GetMapId() == WARSONG_GULCH && GetConfig().enabled && Account::Tracked(player);
        }
    };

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
            return player && MayProgress(player, id);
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
                PLAYERHOOK_ON_AFTER_STORE_OR_EQUIP_NEW_ITEM,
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
            if (AchievementReward const* reward = sAchievementMgr->GetAchievementReward(ach); reward && reward->sender && !LetterItems(ach->ID).empty())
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
            if (!list || !GetConfig().enabled || !Account::Tracked(player))
                return;
            Raise(player, FIRST_VENDOR_LIST_CRITERION + list - 1, 1);
            if (player->GetLevel() > MAX_LEVEL_19)
                return;
            std::set<uint32> used;
            {
                std::lock_guard<std::mutex> guard(sCountsLock);
                auto itr = sCounts.find(player->GetGUID().GetCounter());
                if (itr == sCounts.end() || !itr->second.usedItems.insert(item->GetEntry()).second)
                    return;
                used = itr->second.usedItems;
            }
            Account::Record(player, Account::KIND_TWINK_USED, item->GetEntry());
            RaiseUsedItems(player, used);
        }

        // Map threads, for every count that changes: the ID first. Fish caught has just gone up.
        void OnPlayerCriteriaProgress(Player* player, AchievementCriteriaEntry const* criteria) override
        {
            if (criteria->ID == FISH_CAUGHT_CRITERION && GetConfig().enabled && Account::Tracked(player))
                RaiseFish(player);
            // Warsong Gulch flags captured (statistic 395) has just gone up.
            else if (criteria->ID == WARSONG_FLAGS_CRITERION && player->GetLevel() == LEVEL_10 && GetConfig().enabled && Account::Tracked(player))
                Raise(player, SecondCriterion(TEN_FLAG), 1);
        }

        // A purchase from a vendor.
        void OnPlayerAfterStoreOrEquipNewItem(Player* player, uint32 /*vendorslot*/, Item* /*item*/, uint8 /*count*/, uint8 /*bag*/, uint8 /*slot*/, ItemTemplate const* proto, Creature* /*vendor*/, VendorItem const* /*vendorItem*/, bool /*store*/) override
        {
            if (!proto || !IsClassLocked(proto->ItemId) || player->GetLevel() > MAX_LEVEL_19 || !GetConfig().enabled || !Account::Tracked(player))
                return;
            std::set<uint32> bought;
            {
                std::lock_guard<std::mutex> guard(sCountsLock);
                auto itr = sCounts.find(player->GetGUID().GetCounter());
                if (itr == sCounts.end())
                    return;
                itr->second.bought.insert(proto->ItemId);
                bought = itr->second.bought;
            }
            Account::Record(player, Account::KIND_TWINK_BOUGHT, proto->ItemId);
            RaiseBought(player, bought);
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

        void OnBeforeMailDraftSendMailTo(MailDraft* draft, MailReceiver const& receiver, MailSender const& sender, MailCheckMask& /*checked*/, uint32& /*deliver_delay*/, uint32& /*custom_expiration*/, bool& /*deleteMailItemsFromDB*/, bool& /*sendMail*/) override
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
            AddLetterItems(*draft, player, achievement);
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
        JournalTofuGoalsWorld() : WorldScript("JournalTofuGoalsWorld", { WORLDHOOK_ON_STARTUP, WORLDHOOK_ON_UPDATE }) { }

        // The map threads have finished their update here, so characters may be read.
        void OnUpdate(uint32 diff) override
        {
            _states += diff;
            if (_states < STATE_CHECK_MS || !GetConfig().enabled)
                return;
            _roster += _states;
            _states = 0;
            DropOldOpenings();
            std::vector<uint32> online;
            {
                std::lock_guard<std::mutex> guard(sCountsLock);
                for (auto const& [guid, counts] : sCounts)
                    online.push_back(guid);
            }
            if (online.empty())
                return;
            bool const roster = _roster >= ROSTER_SECONDS * IN_MILLISECONDS;
            if (roster)
            {
                _roster = 0;
                ReadRoster();
            }
            for (uint32 guid : online)
                if (Player* player = ObjectAccessor::FindPlayerByLowGUID(guid); player && player->IsInWorld() && !player->IsBeingTeleported())
                {
                    CheckStates(player);
                    if (roster)
                        RaiseEveryBounty(player);
                }
        }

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

    private:
        uint32 _states = 0;
        uint32 _roster = ROSTER_SECONDS * IN_MILLISECONDS;   // read at the first check with someone online
    };
}

namespace Journal::Goals
{
    void RaiseTo(Player* player, uint32 criterion, uint32 to)
    {
        Raise(player, criterion, to);
    }

    std::vector<LetterItem> const& LetterItems(uint32 achievement)
    {
        static std::vector<LetterItem> const none;
        auto const itr = sLetterItems.find(achievement);
        return itr == sLetterItems.end() ? none : itr->second;
    }

    std::vector<std::vector<uint32>> EveryTargets(uint32 achievement, TeamId team)
    {
        std::vector<std::vector<uint32>> out;
        TeamId const own = team == TEAM_HORDE ? TEAM_HORDE : TEAM_ALLIANCE;
        std::lock_guard<std::mutex> guard(sRosterLock);
        if (achievement == EVERY_SQUAD)
            for (auto const& [unit, members] : sSquads[own])
                out.push_back(members);
        for (BountyGoal const& goal : ALL_BOUNTIES)
            if (goal.achievement == achievement)
                for (uint32 guid : sRoster[own][goal.kind])
                    out.push_back({ TargetKey(guid, goal.kind) });
        return out;
    }

    void OnBountyKill(Player* killer, Player* victim)
    {
        if (!killer || !victim || killer == victim || killer->GetTeamId(true) == victim->GetTeamId(true) || !Account::Tracked(killer))
            return;
        Bounty const kind = BountyOf(PvpProgress::BountyTier(victim));
        if (kind == BOUNTY_KINDS)
            return;
        uint32 const target = victim->GetGUID().GetCounter();
        uint32 count = 0, same = 0;
        bool added = false;
        std::unordered_set<uint32> targets;
        std::unordered_map<uint32, uint32> killsOf;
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
            same = counts.same[kind] = std::max(counts.same[kind], ++counts.killsOf[target]);
            targets = counts.targets;
            if (kind == BOUNTY_ELITE)
                killsOf = counts.killsOf;
        }
        if (added)
            Account::Record(killer, Account::KIND_BOUNTY_TARGET, TargetKey(target, kind));
        RaiseBounties(killer, kind, count, same, KilledEvery(killer->GetTeamId(true), kind, targets));
        if (kind == BOUNTY_ELITE)
            RaiseElites(killer, killsOf);
    }

    void OnPlayerKill(Player* killer, Player* victim, bool honorable)
    {
        if (!killer || !victim || killer == victim)
            return;
        bool const oneShot = TakeOneShot(killer, victim);
        if (killer->GetLevel() > MAX_LEVEL_19 || !Account::Tracked(killer))
            return;
        if (oneShot && honorable)
            Raise(killer, SecondCriterion(ONE_SHOT), 1);
        if (victim->GetLevel() < killer->GetLevel() + BIGGER_LEVELS)
            return;
        uint32 const guid = victim->GetGUID().GetCounter();
        uint32 count = 0;
        {
            std::lock_guard<std::mutex> guard(sCountsLock);
            auto itr = sCounts.find(killer->GetGUID().GetCounter());
            if (itr == sCounts.end() || !itr->second.bigger.insert(guid).second)
                return;
            count = uint32(itr->second.bigger.size());
        }
        Account::Record(killer, Account::KIND_BIGGER_VICTIM, guid);
        RaiseBigger(killer, count);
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

    void OnPvpKill(Player* player, uint32 figure)
    {
        if (!player || !Account::Tracked(player))
            return;
        std::map<uint32, uint32> figures;
        {
            std::lock_guard<std::mutex> guard(sCountsLock);
            auto itr = sCounts.find(player->GetGUID().GetCounter());
            if (itr == sCounts.end())
                return;   // not seen logging in; the next login reads the kill
            if (figure)
                ++itr->second.figures[figure];
            for (uint32 id : { uint32(PvpFigures::PLAYER_KILLS), uint32(PvpFigures::NPC_KILLS) })
                figures[id] = itr->second.figures[id];
        }
        RaiseKills(player, figures);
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
    new JournalTofuGoalsUnit();
    new JournalTofuGoalsBattleground();
    new JournalTofuGoalsWorld();
}
