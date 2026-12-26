/*
 * mod-forever-journal, Tofu Worldview fork: counts and grants the zone quest achievements (IDs and rules: JournalTofuGoalsQuests.h).
 *
 * What is counted: the quests turned in by the account's characters of a faction, together. An account's are read once when one of its players logs in (Journal::Account::Load, KIND_QUEST) and kept up to date from OnPlayerCompleteQuest, which altbots fire too. The core calls that hook before it puts the quest into the character's own list, and another character's quests reach the database only at its next save, so what was turned in since the server started is kept by character (fresh) and added to every read.
 *
 * Granting: a zone's achievement has one kill criterion on a creature that does not exist, completed for the character that turns in the last quest, or for the next one of the faction that logs in when a set is complete already (a fixed or removed quest, an altbot's). A meta is granted the same way once the account has all its parts; the core completes it by itself when one character has them all. When a character of the faction on the account has one already, nobody is granted a second: Sync copies it (JournalTofuSync.cpp).
 *
 * Guard: random and addclass bots progress in none of them, the ordinary ones included (Journal::Account::Tracked).
 *
 * Threads: OnPlayerCompleteQuest runs on map threads, the read's callback on the viewer's; sAccounts has a mutex, which is never held while something is granted, because a grant comes back here (OnPlayerAchievementComplete).
 *
 * Released under the MIT License.
 */

#include "JournalTofuGoalsQuests.h"

#include "AchievementMgr.h"
#include "AchievementScript.h"
#include "DBCStores.h"
#include "Journal.h"
#include "JournalAccount.h"
#include "JournalSources.h"
#include "JournalTofuGoals.h"
#include "JournalTofuSync.h"
#include "Log.h"
#include "Player.h"
#include "PlayerScript.h"
#include "QuestDef.h"
#include "WorldScript.h"
#include "WorldSession.h"
#include <algorithm>
#include <array>
#include <mutex>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace
{
    using namespace Journal;
    using namespace Journal::ZoneQuests;

    constexpr Milliseconds LOGIN_READ_DELAY = 4s;   // after JournalTofuGoals.cpp's login check, so that what it completes is seen

    struct Goal
    {
        std::vector<uint32> quests;
        uint8 era = 0;
    };

    // Written once at startup, read by any thread after it.
    std::unordered_map<uint32, Goal> sGoals;                              // achievement -> what it asks for
    std::array<std::unordered_map<uint32, uint32>, 2> sGoalOf;            // by team: quest -> the zone's achievement (a quest is under one zone)
    bool sBuilt = false;

    // What one account's characters did, by the team they are on.
    struct Progress
    {
        bool read = false;                                                // the database's part is in
        std::array<std::unordered_set<uint32>, 2> quests;                 // turned in, only the ones some goal asks for
        std::array<std::unordered_set<uint32>, 2> held;                   // achievements of ours someone has
        struct Fresh { uint8 team = 0; std::vector<uint32> quests; };
        std::unordered_map<uint32, Fresh> fresh;                          // by character: turned in since the server started
    };
    std::mutex sAccountsLock;
    std::unordered_map<uint32, Progress> sAccounts;

    uint8 TeamOf(Player* player)
    {
        return player->GetTeamId(true) == TEAM_HORDE ? TEAM_HORDE : TEAM_ALLIANCE;
    }

    bool Counts(Player* player)
    {
        return sBuilt && player && player->GetSession() && GetConfig().enabled && Account::Tracked(player);
    }

    // Whether a team's characters turned in everything a zone's achievement asks for. Under the lock.
    bool AllDone(Progress const& progress, uint8 team, uint32 achievement)
    {
        auto itr = sGoals.find(achievement);
        return itr != sGoals.end() && !itr->second.quests.empty() && std::all_of(itr->second.quests.begin(), itr->second.quests.end(), [&](uint32 quest) { return progress.quests[team].count(quest) != 0; });
    }

    void GrantMetas(Player* player)
    {
        uint8 const team = TeamOf(player);
        // Continents first, so that the last one completes the one over all four at once.
        for (uint32 continent = 0; continent <= CONTINENTS; ++continent)
        {
            uint32 const meta = Meta(continent, team);
            AchievementEntry const* ach = sAchievementStore.LookupEntry(meta);
            if (!ach || player->HasAchieved(meta))
                continue;
            {
                std::lock_guard<std::mutex> guard(sAccountsLock);
                auto itr = sAccounts.find(player->GetSession()->GetAccountId());
                if (itr == sAccounts.end() || !itr->second.read)
                    return;
                std::unordered_set<uint32> const& held = itr->second.held[team];
                std::vector<uint32> const parts = PartsOf(meta);
                if (held.count(meta) || !std::all_of(parts.begin(), parts.end(), [&](uint32 id) { return held.count(id) != 0; }))
                    continue;
            }
            player->CompletedAchievement(ach);
            LOG_INFO("module", "mod-forever-journal: {} finished achievement {} with its account's characters", player->GetName(), meta);
        }
    }

    // In GM mode the core gives no achievement, and says so in chat for each; the next login counts it.
    void GrantZones(Player* player, std::vector<uint32> const& ready)
    {
        if (player->IsGameMaster())
            return;
        for (uint32 id : ready)
            Goals::RaiseTo(player, CriterionOfEvery(id), 1);
        GrantMetas(player);
    }

    void Read(Player* player)
    {
        Account::Load(player, { { Account::KIND_QUEST, {} }, { Account::KIND_ACHIEVEMENT, {} } }, [](Player* viewer, Account::Snapshot const& snap)
        {
            if (!viewer)
                return;
            uint8 const own = TeamOf(viewer);
            std::vector<uint32> ready;
            {
                std::lock_guard<std::mutex> guard(sAccountsLock);
                Progress& progress = sAccounts[snap.account];
                progress.read = true;
                for (uint8 team : { uint8(TEAM_ALLIANCE), uint8(TEAM_HORDE) })
                {
                    Account::View const view = team == TEAM_HORDE ? Account::View::HORDE : Account::View::ALLIANCE;
                    std::unordered_set<uint32>& quests = progress.quests[team];
                    std::unordered_set<uint32>& held = progress.held[team];
                    quests.clear();
                    held.clear();
                    for (auto const& [quest, goal] : sGoalOf[team])
                        if (snap.Has(Account::KIND_QUEST, quest, view))
                            quests.insert(quest);
                    for (auto const& [id, who] : snap.done[Account::KIND_ACHIEVEMENT])
                        if (IsShared(id) && snap.Has(Account::KIND_ACHIEVEMENT, id, view))
                            held.insert(id);
                }
                // A character that was deleted or moved to another account is no longer in the roster.
                for (auto itr = progress.fresh.begin(); itr != progress.fresh.end();)
                    if (Account::Character const* ch = snap.Find(itr->first))
                    {
                        itr->second.team = ch->team == TEAM_HORDE ? TEAM_HORDE : TEAM_ALLIANCE;
                        progress.quests[itr->second.team].insert(itr->second.quests.begin(), itr->second.quests.end());
                        ++itr;
                    }
                    else
                        itr = progress.fresh.erase(itr);
                for (uint32 place = 0; place < ZONE_COUNT; ++place)
                    if (uint32 const id = Every(place, own); id && !progress.held[own].count(id) && AllDone(progress, own, id))
                        ready.push_back(id);
            }
            GrantZones(viewer, ready);
        });
    }

    void Build()
    {
        sGoals.clear();
        for (auto& goals : sGoalOf)
            goals.clear();
        std::string empty;
        std::string wrong;
        std::size_t quests = 0;
        auto need = [&wrong](uint32 achievement, uint32 criterion, uint32 type, uint32 asset)
        {
            AchievementEntry const* ach = sAchievementStore.LookupEntry(achievement);
            AchievementCriteriaEntry const* c = criterion ? sAchievementCriteriaStore.LookupEntry(criterion) : nullptr;
            if (!ach || (criterion && (!c || c->referredAchievement != achievement || c->requiredType != type || c->kill_creature.creatureID != asset || !sAchievementMgr->GetCriteriaDataSet(c))))
                wrong += (wrong.empty() ? "" : ", ") + std::to_string(achievement);
        };
        for (uint32 place = 0; place < ZONE_COUNT; ++place)
            for (uint8 team : { uint8(TEAM_ALLIANCE), uint8(TEAM_HORDE) })
                if (uint32 const id = Every(place, team))
                {
                    need(id, CriterionOfEvery(id), ACHIEVEMENT_CRITERIA_TYPE_KILL_CREATURE, Goals::MadeUpAsset(CriterionOfEvery(id)));
                    Goal& goal = sGoals[id];
                    goal.quests = Quests::OfZone(ZONES[place].id, team, goal.era);
                    quests += goal.quests.size();
                    for (uint32 quest : goal.quests)
                        sGoalOf[team][quest] = id;
                    if (goal.quests.empty())
                        empty += (empty.empty() ? "" : ", ") + std::to_string(id);
                }
        for (uint32 id = FIRST_META; id <= LAST_META; ++id)
            need(id, 0, 0, 0);
        sBuilt = GetConfig().quests;
        if (!wrong.empty())
            LOG_ERROR("module", "mod-forever-journal: zone quest achievements missing or not the ones expected: {}. Those can't be earned until the achievement tables have them (the internal repo's SQL) and the server restarts.", wrong);
        if (sBuilt && !empty.empty())
            LOG_ERROR("module", "mod-forever-journal: zone quest achievements whose zone lists no quest (JournalTofuGoalsQuests.h, ZONES): {}", empty);
        if (sBuilt)
            LOG_INFO("module", "mod-forever-journal: {} zone quest achievements ask for {} quests, each faction's counted", sGoals.size(), quests);
    }

    class JournalTofuGoalsQuestsGuard : public AchievementScript
    {
    public:
        JournalTofuGoalsQuestsGuard() : AchievementScript("JournalTofuGoalsQuestsGuard", { ACHIEVEMENTHOOK_CAN_CHECK_CRITERIA }) { }

        // Map threads, for every criterion the core looks at: the ID first.
        bool CanCheckCriteria(AchievementMgr* mgr, AchievementCriteriaEntry const* criteria) override
        {
            return !Is(criteria->referredAchievement) || (mgr->GetPlayer() && Account::Tracked(mgr->GetPlayer()));
        }
    };

    class JournalTofuGoalsQuestsPlayer : public PlayerScript
    {
    public:
        JournalTofuGoalsQuestsPlayer() : PlayerScript("JournalTofuGoalsQuestsPlayer", { PLAYERHOOK_ON_LOGIN, PLAYERHOOK_ON_PLAYER_COMPLETE_QUEST, PLAYERHOOK_ON_ACHI_COMPLETE }) { }

        // Account::Load answers no bot: an altbot adds to what its account's player read.
        void OnPlayerLogin(Player* player) override
        {
            if (Counts(player) && !IsBot(player))
                player->m_Events.AddEventAtOffset([player] { Read(player); }, LOGIN_READ_DELAY);
        }

        void OnPlayerCompleteQuest(Player* player, Quest const* quest) override
        {
            if (!quest || !Counts(player))
                return;
            uint8 const team = TeamOf(player);
            uint32 const id = quest->GetQuestId();
            auto const goal = sGoalOf[team].find(id);
            if (goal == sGoalOf[team].end())
                return;
            bool ready = false;
            {
                std::lock_guard<std::mutex> guard(sAccountsLock);
                Progress& progress = sAccounts[player->GetSession()->GetAccountId()];
                if (!progress.quests[team].insert(id).second)
                    return;   // someone of the account had it: the last one missing is another
                Progress::Fresh& fresh = progress.fresh[player->GetGUID().GetCounter()];
                fresh.team = team;
                fresh.quests.push_back(id);
                ready = progress.read && !progress.held[team].count(goal->second) && AllDone(progress, team, goal->second);
            }
            if (ready)
                GrantZones(player, { goal->second });
        }

        // Ours, from here, from the core, from a GM, or from Sync.
        void OnPlayerAchievementComplete(Player* player, AchievementEntry const* ach) override
        {
            if (!IsShared(ach->ID) || !Counts(player))
                return;
            {
                std::lock_guard<std::mutex> guard(sAccountsLock);
                sAccounts[player->GetSession()->GetAccountId()].held[TeamOf(player)].insert(ach->ID);
            }
            // A copy brings no meta of its own: the account has that already, or a character earns it.
            if (!Sync::IsGranting(player))
                GrantMetas(player);
        }
    };

    class JournalTofuGoalsQuestsWorld : public WorldScript
    {
    public:
        JournalTofuGoalsQuestsWorld() : WorldScript("JournalTofuGoalsQuestsWorld", { WORLDHOOK_ON_STARTUP }) { }

        // After the Journal's own, which builds the quest index: the loader registers that one first.
        void OnStartup() override
        {
            Build();
        }
    };
}

namespace Journal::ZoneQuests
{
    std::vector<uint32> const& QuestsOf(uint32 achievement)
    {
        static std::vector<uint32> const none;
        auto const itr = sGoals.find(achievement);
        return itr == sGoals.end() ? none : itr->second.quests;
    }

    uint8 EraOf(uint32 achievement)
    {
        if (!IsEvery(achievement))
            return 0;
        AreaTableEntry const* zone = sAreaTableStore.LookupEntry(ZoneOf(achievement).id);
        uint8 const opens = zone ? Era::Zone(zone->mapid, zone->ID) : 0;
        auto const itr = sGoals.find(achievement);
        return itr == sGoals.end() ? opens : std::max(opens, itr->second.era);
    }
}

void AddJournalTofuGoalsQuests()
{
    new JournalTofuGoalsQuestsGuard();
    new JournalTofuGoalsQuestsPlayer();
    new JournalTofuGoalsQuestsWorld();
}
