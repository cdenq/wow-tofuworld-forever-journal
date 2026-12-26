/*
 * mod-forever-journal, Tofu Worldview fork: what the core leaves out of the dungeon and raid achievements (JournalTofuDungeons.h): random and addclass bots earn none of them, and the encounters without an ordinary kill count.
 *
 * Released under the MIT License.
 */

#include "JournalTofuDungeons.h"
#include "JournalAccount.h"
#include "JournalTofuGoals.h"
#include "AchievementMgr.h"
#include "AchievementScript.h"
#include "DBCStores.h"
#include "GlobalScript.h"
#include "Log.h"
#include "Map.h"
#include "Player.h"
#include "UnitScript.h"
#include "WorldScript.h"
#include <iterator>

namespace
{
    using namespace Journal;

    // Everyone in the instance, on the map's own thread. A criterion of quantity 1 takes no second kill.
    void Credit(Map* map, uint32 criterion)
    {
        map->DoForAllPlayers([criterion](Player* player)
        {
            player->UpdateAchievementCriteria(ACHIEVEMENT_CRITERIA_TYPE_KILL_CREATURE, Goals::MadeUpAsset(criterion), 1);
        });
    }

    class JournalTofuDungeonsGuard : public AchievementScript
    {
    public:
        JournalTofuDungeonsGuard() : AchievementScript("JournalTofuDungeonsGuard", { ACHIEVEMENTHOOK_CAN_CHECK_CRITERIA }) { }

        // Map threads, for every criterion the core looks at: the ID first.
        bool CanCheckCriteria(AchievementMgr* mgr, AchievementCriteriaEntry const* criteria) override
        {
            return !Dungeons::Is(criteria->referredAchievement) || (mgr->GetPlayer() && Account::Tracked(mgr->GetPlayer()));
        }
    };

    class JournalTofuDungeonsCredit : public GlobalScript
    {
    public:
        JournalTofuDungeonsCredit() : GlobalScript("JournalTofuDungeonsCredit", { GLOBALHOOK_ON_AFTER_UPDATE_ENCOUNTER_STATE }) { }

        void OnAfterUpdateEncounterState(Map* map, EncounterCreditType type, uint32 creditEntry, Unit* /*source*/, Difficulty /*difficulty_fixed*/, DungeonEncounterList const* /*encounters*/, uint32 /*dungeonCompleted*/, bool /*updated*/) override
        {
            if (!map || type != ENCOUNTER_CREDIT_KILL_CREATURE)
                return;
            for (Dungeons::Encounter const& e : Dungeons::SCRIPTED)
                if (e.creature == creditEntry && e.map == map->GetId())
                    Credit(map, e.criterion);
        }
    };

    class JournalTofuDungeonsDeath : public UnitScript
    {
    public:
        JournalTofuDungeonsDeath() : UnitScript("JournalTofuDungeonsDeath", true, { UNITHOOK_ON_UNIT_DEATH }) { }

        void OnUnitDeath(Unit* unit, Unit* /*killer*/) override
        {
            uint32 const entry = unit->GetEntry();
            if (entry < Dungeons::EITHER[0].creature || entry > std::rbegin(Dungeons::EITHER)->creature || !unit->IsCreature())
                return;
            for (Dungeons::Encounter const& e : Dungeons::EITHER)
                if (e.creature == entry && e.map == unit->GetMapId())
                    Credit(unit->GetMap(), e.criterion);
        }
    };

    class JournalTofuDungeonsWorld : public WorldScript
    {
    public:
        JournalTofuDungeonsWorld() : WorldScript("JournalTofuDungeonsWorld", { WORLDHOOK_ON_STARTUP }) { }

        // The criteria are rows of the internal repo: one that moved would count nothing, and no one would see it.
        void OnStartup() override
        {
            auto check = [](Dungeons::Encounter const& e)
            {
                AchievementCriteriaEntry const* c = sAchievementCriteriaStore.LookupEntry(e.criterion);
                if (!c || !Dungeons::Is(c->referredAchievement) || c->requiredType != ACHIEVEMENT_CRITERIA_TYPE_KILL_CREATURE || c->kill_creature.creatureID != Goals::MadeUpAsset(e.criterion))
                    LOG_ERROR("module", "mod-forever-journal: achievement criterion {} (creature {}) is not the dungeon achievements' (sql/db_world/tofu_2026_12_24_01_achievement_overhaul.sql): that encounter counts for nothing", e.criterion, e.creature);
            };
            for (Dungeons::Encounter const& e : Dungeons::SCRIPTED)
                check(e);
            for (Dungeons::Encounter const& e : Dungeons::EITHER)
                check(e);
        }
    };
}

void AddJournalTofuDungeons()
{
    new JournalTofuDungeonsGuard();
    new JournalTofuDungeonsCredit();
    new JournalTofuDungeonsDeath();
    new JournalTofuDungeonsWorld();
}
