/*
 * mod-forever-journal, Tofu Worldview fork: achievement credit the core leaves out (claude/cj/achievements.md, Credit the core leaves out).
 *
 * Trial of the Champion (3778, 4296, 4297, 4298): the achievements ask for all five champions of the other side, a run beats three of them, and the core's instance script casts the credit from one only. The credit is read by who cast it, so the other two count nothing. Here each champion standing there when the credit is cast counts, and the core's own credit stays.
 *
 * Spring Fling (2419, 2497): the core's Spring Rabbit pet looks for another Spring Rabbit within 10 yards. The ones of tofu_2026_12_26_01_achievement_fixes.sql, one a town during Noblegarden, are the other one; each has left half a minute after it was met, and a new one comes, so that the next player finds one that isn't in love yet.
 *
 * Released under the MIT License.
 */

#include "Creature.h"
#include "CreatureScript.h"
#include "GlobalScript.h"
#include "Map.h"
#include "ObjectMgr.h"
#include "Player.h"
#include "ScriptedCreature.h"
#include <array>
#include <chrono>
#include <list>

namespace
{
    constexpr uint32 MAP_TRIAL_OF_THE_CHAMPION = 650;
    constexpr uint32 SPELL_GRAND_CHAMPIONS_CREDIT = 68572;
    constexpr float ARENA_RANGE = 200.0f;

    // Creature entries: Jaelyne Evensong, Colosos, Ambrose Boltspark, Lana Stouthammer, and Marshal Jacob Alerius; Eressea Dawnsinger, Zul'tore, Runok Wildmane, Mokra the Skullcrusher, and Deathstalker Visceri.
    constexpr std::array<uint32, 10> CHAMPIONS = { 34657, 34701, 34702, 34703, 34705, 35569, 35570, 35571, 35572, 35617 };

    class JournalTofuChampionCredit : public GlobalScript
    {
    public:
        JournalTofuChampionCredit() : GlobalScript("JournalTofuChampionCredit", { GLOBALHOOK_ON_AFTER_UPDATE_ENCOUNTER_STATE }) { }

        void OnAfterUpdateEncounterState(Map* map, EncounterCreditType type, uint32 creditEntry, Unit* source, Difficulty /*difficulty_fixed*/, DungeonEncounterList const* /*encounters*/, uint32 /*dungeonCompleted*/, bool /*updated*/) override
        {
            if (!map || !source || map->GetId() != MAP_TRIAL_OF_THE_CHAMPION || type != ENCOUNTER_CREDIT_CAST_SPELL || creditEntry != SPELL_GRAND_CHAMPIONS_CREDIT)
                return;
            for (uint32 entry : CHAMPIONS)
            {
                std::list<Creature*> champions;
                source->GetCreatureListWithEntryInGrid(champions, entry, ARENA_RANGE);
                for (Creature* champion : champions)
                    if (champion != source)
                        map->DoForAllPlayers([champion](Player* player)
                        {
                            player->UpdateAchievementCriteria(ACHIEVEMENT_CRITERIA_TYPE_BE_SPELL_TARGET, SPELL_GRAND_CHAMPIONS_CREDIT, 0, champion);
                        });
            }
        }
    };

    class npc_tofu_spring_rabbit : public CreatureScript
    {
    public:
        npc_tofu_spring_rabbit() : CreatureScript("npc_tofu_spring_rabbit") { }

        struct npc_tofu_spring_rabbitAI : public ScriptedAI
        {
            npc_tofu_spring_rabbitAI(Creature* creature) : ScriptedAI(creature) { }

            // The pet's own script calls this once the two have met.
            void DoAction(int32 /*param*/) override
            {
                me->DespawnOrUnsummon(30s, 5s);
            }

            void MoveInLineOfSight(Unit* /*who*/) override { }
            void AttackStart(Unit* /*who*/) override { }
            void UpdateAI(uint32 /*diff*/) override { }
        };

        CreatureAI* GetAI(Creature* creature) const override
        {
            return new npc_tofu_spring_rabbitAI(creature);
        }
    };
}

void AddJournalTofuCredit()
{
    new JournalTofuChampionCredit();
    new npc_tofu_spring_rabbit();
}
