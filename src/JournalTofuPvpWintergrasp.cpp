/*
 * mod-forever-journal, Tofu Worldview fork: what the core keeps no per-character record of in Wintergrasp (Chris, 2026-12-23). Shown on Battlegrounds' Wintergrasp card (P.WintergraspCard, addon/Journal/TofuPvp.lua) from PVPG's J rows.
 *
 * Workshops captured (PvpFigures::WORKSHOPS): the core has no hook and no public accessor for a workshop's capture, but it publishes each workshop's holder as a world state (Battlefield::FillInitialWorldStates). During a battle those are read every second, after the maps and the battlefield have updated. When one of the four workshops that can change hands turns to a faction, each of its fighters in the battle within the capture radius of that workshop's banner who could contest it (Player::IsOutdoorPvPActive, the core's own rule) has captured it. The first read of a battle only learns who starts with what.
 * Towers destroyed (PvpFigures::TOWERS): the player who brought down a tower of the other side, siege engines included (AllGameObjectScript::OnGameObjectDestroyed names the player behind the last hit): the fortress towers for attackers, the three southern ones for defenders.
 * Leaning Tower (achievement 1727, changed on this server; Chris, 2026-12-23): stock credits it only to the defenders, when a southern tower falls (BattlefieldWG::UpdatedDestroyedTowerCount). When a fortress tower falls, the attackers in the battle get the same credit here. Its text says so since sql/db_world/tofu_2026_11_19_08_challenge_achievements.sql (internal repo).
 * Both counts also go to Siege Engineer (Goals::OnFigure, JournalTofuGoals.cpp).
 *
 * Released under the MIT License.
 */

#include "JournalTofuPvpFigures.h"

#include "AllGameObjectScript.h"
#include "BattlefieldMgr.h"
#include "BattlefieldWG.h"
#include "GameObject.h"
#include "Journal.h"
#include "JournalAccount.h"
#include "JournalTofuGoals.h"
#include "ObjectAccessor.h"
#include "Player.h"
#include "WorldScript.h"
#include <array>
#include <atomic>

namespace
{
    using namespace Journal;

    constexpr uint32 READ_INTERVAL = 1000;   // milliseconds; the core moves a capture bar once a second

    // The banner of each workshop that can change hands, in the order of WorkshopsData.
    constexpr uint32 BANNERS[WG_CAPTURE_WORKSHOP_COUNT] = { GO_WINTERGRASP_FACTORY_BANNER_NE, GO_WINTERGRASP_FACTORY_BANNER_NW, GO_WINTERGRASP_FACTORY_BANNER_SE, GO_WINTERGRASP_FACTORY_BANNER_SW };
    std::array<std::atomic<uint64>, WG_CAPTURE_WORKSHOP_COUNT> sBanners{};   // the banners in the world, by BANNERS index: raw GUIDs, 0 without one

    using Holders = std::array<TeamId, WG_CAPTURE_WORKSHOP_COUNT>;

    Battlefield* Battle()
    {
        Battlefield* wg = sBattlefieldMgr->GetBattlefieldByBattleId(BATTLEFIELD_BATTLEID_WG);
        return wg && wg->IsEnabled() && wg->IsWarTime() ? wg : nullptr;
    }

    Holders ReadHolders(Battlefield* wg)
    {
        Holders out;
        out.fill(TEAM_NEUTRAL);
        WorldPackets::WorldState::InitWorldStates states;
        wg->FillInitialWorldStates(states);
        for (auto const& state : states.Worldstates)
            for (std::size_t i = 0; i < out.size(); ++i)
                if (uint32(state.VariableID) == WorkshopsData[i].worldstate)
                    out[i] = state.Value >= BATTLEFIELD_WG_OBJECTSTATE_ALLIANCE_INTACT ? TEAM_ALLIANCE : state.Value >= BATTLEFIELD_WG_OBJECTSTATE_HORDE_INTACT ? TEAM_HORDE : TEAM_NEUTRAL;
        return out;
    }

    void Count(Player* player, PvpFigures::Figure figure)
    {
        if (Account::Record(player, Account::KIND_PVP_FIGURE, figure))
            Goals::OnFigure(player, figure);
    }

    void CreditWorkshop(Battlefield* wg, std::size_t workshop, TeamId team)
    {
        for (ObjectGuid const& guid : wg->GetPlayersInWarSet(team))
            if (Player* player = ObjectAccessor::FindPlayer(guid))
                if (player->IsOutdoorPvPActive())
                    if (GameObject* banner = ObjectAccessor::GetGameObject(*player, ObjectGuid(sBanners[workshop].load())))
                        if (banner->GetGoType() == GAMEOBJECT_TYPE_CAPTURE_POINT && banner->IsWithinDistInMap(player, float(banner->GetGOInfo()->capturePoint.radius)))
                            Count(player, PvpFigures::WORKSHOPS);
    }

    class JournalTofuPvpWintergraspWorld : public WorldScript
    {
    public:
        JournalTofuPvpWintergraspWorld() : WorldScript("JournalTofuPvpWintergraspWorld", { WORLDHOOK_ON_UPDATE }) { }

        // World thread, once the maps and the battlefield have updated, so no map thread is running.
        void OnUpdate(uint32 diff) override
        {
            _elapsed += diff;
            if (_elapsed < READ_INTERVAL)
                return;
            _elapsed = 0;
            Battlefield* wg = Journal::GetConfig().enabled ? Battle() : nullptr;
            if (!wg)
            {
                _known = false;
                return;
            }
            Holders const now = ReadHolders(wg);
            if (_known)
                for (std::size_t i = 0; i < now.size(); ++i)
                    if (now[i] != _holders[i] && now[i] != TEAM_NEUTRAL)
                        CreditWorkshop(wg, i, now[i]);
            _holders = now;
            _known = true;
        }

    private:
        uint32 _elapsed = 0;
        bool _known = false;   // _holders were read in this battle
        Holders _holders{};
    };

    class JournalTofuPvpWintergraspGameObject : public AllGameObjectScript
    {
    public:
        JournalTofuPvpWintergraspGameObject() : AllGameObjectScript("JournalTofuPvpWintergraspGameObject") { }

        void OnGameObjectAddWorld(GameObject* go) override
        {
            if (go)
                for (std::size_t i = 0; i < std::size(BANNERS); ++i)
                    if (go->GetEntry() == BANNERS[i])
                        sBanners[i] = go->GetGUID().GetRawValue();
        }

        // Map threads. player: whoever is behind the last hit, null when it was nobody's.
        void OnGameObjectDestroyed(GameObject* go, Player* player) override
        {
            if (!go || !Journal::GetConfig().enabled)
                return;
            bool fortress = false;
            switch (go->GetEntry())
            {
                case GO_WINTERGRASP_FORTRESS_TOWER_1:
                case GO_WINTERGRASP_FORTRESS_TOWER_2:
                case GO_WINTERGRASP_FORTRESS_TOWER_3:
                case GO_WINTERGRASP_FORTRESS_TOWER_4:
                    fortress = true;
                    break;
                case GO_WINTERGRASP_SHADOWSIGHT_TOWER:
                case GO_WINTERGRASP_WINTER_S_EDGE_TOWER:
                case GO_WINTERGRASP_FLAMEWATCH_TOWER:
                    break;
                default:
                    return;
            }
            Battlefield* wg = Battle();
            if (!wg)
                return;
            TeamId const winners = fortress ? wg->GetAttackerTeam() : wg->GetDefenderTeam();
            if (player && player->GetTeamId() == winners)
                Count(player, PvpFigures::TOWERS);
            // Leaning Tower for the attackers, as the core gives it to the defenders.
            if (fortress)
                for (ObjectGuid const& guid : wg->GetPlayersInWarSet(winners))
                    if (Player* attacker = ObjectAccessor::FindPlayer(guid))
                        attacker->UpdateAchievementCriteria(ACHIEVEMENT_CRITERIA_TYPE_BE_SPELL_TARGET, SPELL_LEANING_TOWER_ACHIEVEMENT, 0, 0);
        }
    };
}

namespace Journal::PvpFigures
{
    void AddWintergraspScripts()
    {
        new JournalTofuPvpWintergraspWorld();
        new JournalTofuPvpWintergraspGameObject();
    }
}
