/*
 * mod-forever-journal, Tofu Worldview fork: the PvP tab's Cities, server side (Chris, 2026-12-24). Addon side: addon/Journal/TofuPvpBosses.lua. The list of bosses: JournalTofuPvpBosses.h.
 *
 *   PVPL:<req>:<team>  -> PVPLR:<req>:<rows>:<team>, PVPLD rows, PVPLE: the bosses a team hunts (dispatched by JournalTofuPvp.cpp)
 *       L,<creature>,<killed 0/1>,<first kill>,<first by>,<kills>,<kills by>,<stage>,<zone>,<name>
 *           first kill: the earliest recorded kill or achievement that proves one, 0 when no date is known
 *           kills, kills by: the most kills one character of the team has, and who. Never a sum: every group member near a kill is credited with it, so adding characters up would count one kill several times. 0 and - when the only proof is an achievement from before recording began
 *           stage: the progression stage the boss's zone opens at
 *       M,<creature>,<level>,<health>,<min damage>,<max damage>,<attack time ms>
 *           one melee swing as the core works it out for a creature with no auras, before the target's armor and other reductions
 *       S,<creature>,<spell>
 *           a spell the boss casts in combat (CASTS), in the order the card shows them; none for a boss that only swings
 *
 * Kills are the ones Bounty records from install in mod_forever_journal_tofu_bounty_kill (JournalTofuBounty.cpp); nothing is stored here. Horde and Alliance never mix: a request reads only the account's characters of one team.
 *
 * Released under the MIT License.
 */

#include "JournalTofuPvpBosses.h"

#include "AchievementMgr.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "Journal.h"
#include "JournalAccount.h"
#include "JournalSources.h"
#include "JournalTofuPvpProgress.h"
#include "ObjectMgr.h"
#include "Player.h"
#include "SpellMgr.h"
#include "World.h"
#include "WorldSession.h"
#include <algorithm>
#include <memory>
#include <unordered_map>

namespace
{
    using namespace Journal;

    // What a boss casts in combat, read in its script's UpdateAI and JustEngagedWith (AzerothCore, src/server/scripts, zone_*.cpp; 2026-12-25). Only a script makes these bosses cast: the core never uses the spells creature_template_spell lists for them, so those are not shown. Varian, Tyrande, Velen, and Lor'themar have scripts that only swing, Mekkatorque and Vol'jin have none. A boss that gets new combat casts needs its rows here.
    struct Cast
    {
        uint32 boss;
        uint32 spell;
    };

    constexpr Cast CASTS[] =
    {
        { 2784, 19135 },   // Magni: Avatar
        { 2784, 20686 },   // Knock Away
        { 2784, 20685 },   // Storm Bolt
        { 4949, 16033 },   // Thrall: Chain Lightning
        { 4949, 16034 },   // Shock
        { 3057, 16636 },   // Cairne: Berserker Charge
        { 3057, 22916 },   // Uppercut
        { 3057, 23931 },   // Thunderclap
        { 3057, 16856 },   // Mortal Strike
        { 3057, 16044 },   // Cleave
        { 10181, 59710 },  // Sylvanas: Shoot
        { 10181, 59713 },  // Multi-Shot
        { 10181, 59712 },  // Black Arrow
        { 10181, 59711 },  // Summon Skeleton
        { 10181, 20672 },  // Fade
        { 10181, 29211 },  // Blink, cast with Fade
    };

    // The M row: level, health, and one melee swing, by Creature::SelectLevel and Creature::CalculateMinMaxDamage. DamageModifier already holds the damage rate of the creature's rank (ObjectMgr, at load); the health rate is applied here.
    std::string MeleeRow(CreatureTemplate const* t)
    {
        CreatureBaseStats const* stats = sObjectMgr->GetCreatureBaseStats(t->maxlevel, uint8(t->unit_class));
        if (!stats)
            return "";
        float health = float(stats->GenerateHealth(t));
        if (t->rank == CREATURE_ELITE_WORLDBOSS)
            health *= sWorld->getRate(RATE_CREATURE_ELITE_WORLDBOSS_HP);
        float const weapon = stats->GenerateBaseDamage(t);
        float const power = float(stats->AttackPower) / 14.0f * t->BaseVariance;
        float const factor = t->DamageModifier * float(t->BaseAttackTime) / 1000.0f;
        return "M," + std::to_string(t->Entry) + "," + std::to_string(t->maxlevel) + "," + std::to_string(uint32(health)) + "," + std::to_string(uint32((weapon + power) * factor)) + "," + std::to_string(uint32((weapon * 1.5f + power) * factor)) + "," + std::to_string(t->BaseAttackTime);
    }

    // Achievement -> the bosses it asks for.
    std::unordered_map<uint32, std::vector<uint32>> sNames;

    bool IsBoss(uint32 entry)
    {
        for (PvpBosses::Boss const& b : PvpBosses::ALL)
            if (b.entry == entry)
                return true;
        return false;
    }

    // The bosses an achievement asks for; empty unless killing bosses is all it asks for and every one of them is needed.
    std::vector<uint32> BossesOf(AchievementEntry const* a)
    {
        std::vector<uint32> out;
        AchievementCriteriaEntryList const* criteria = sAchievementMgr->GetAchievementCriteriaByAchievement(a->ID);
        if (!criteria || (a->count && a->count < criteria->size()))
            return out;
        for (AchievementCriteriaEntry const* c : *criteria)
        {
            if (c->requiredType != ACHIEVEMENT_CRITERIA_TYPE_KILL_CREATURE || !IsBoss(c->kill_creature.creatureID))
                return {};
            out.push_back(c->kill_creature.creatureID);
        }
        return out;
    }

    // The most kills one character has of a boss.
    struct Most
    {
        uint32 kills = 0;
        uint32 guid = 0;
    };

    // What the answer needs of the roster once the count query is back.
    struct Pending
    {
        uint32 viewer = 0;
        std::unordered_map<uint32, std::string> names;
        std::unordered_map<uint32, Account::Done> first;   // boss -> its first kill
    };
}

namespace Journal::PvpBosses
{
    std::vector<uint32> Entries()
    {
        std::vector<uint32> out;
        for (Boss const& b : ALL)
            out.push_back(b.entry);
        return out;
    }

    std::vector<uint32> const& Achievements()
    {
        static std::vector<uint32> const list = []
        {
            for (uint32 id = 0; id < sAchievementStore.GetNumRows(); ++id)
                if (AchievementEntry const* a = sAchievementStore.LookupEntry(id))
                    if (!(a->flags & ACHIEVEMENT_FLAG_COUNTER))
                        if (std::vector<uint32> bosses = BossesOf(a); !bosses.empty())
                            sNames[id] = std::move(bosses);
            // By the first boss each names, then by id.
            std::vector<uint32> out;
            for (Boss const& b : ALL)
            {
                std::vector<uint32> here;
                for (auto const& [id, bosses] : sNames)
                    if (bosses.front() == b.entry)
                        here.push_back(id);
                std::sort(here.begin(), here.end());
                out.insert(out.end(), here.begin(), here.end());
            }
            return out;
        }();
        return list;
    }

    bool FirstKill(Account::Snapshot const& snap, uint32 entry, TeamId team, Account::Done& out)
    {
        Account::View const view = team == TEAM_HORDE ? Account::View::HORDE : Account::View::ALLIANCE;
        bool found = false;
        auto take = [&](std::vector<Account::Done> const& who)
        {
            for (Account::Done const& d : who)
                if (!found || (d.date && (!out.date || d.date < out.date)))
                {
                    out = d;
                    found = true;
                }
        };
        take(snap.Who(Account::KIND_KILL, entry, view));
        for (uint32 id : Achievements())
        {
            std::vector<uint32> const& bosses = sNames.at(id);
            if (std::find(bosses.begin(), bosses.end(), entry) != bosses.end())
                take(snap.Who(Account::KIND_ACHIEVEMENT, id, view));
        }
        return found;
    }

    void Handle(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        TeamId const team = PvpProgress::RequestedTeam(player, args);
        Account::Load(player, { { Account::KIND_KILL, Entries() }, { Account::KIND_ACHIEVEMENT, Achievements() } }, [req, team](Player* viewer, Account::Snapshot const& snap)
        {
            if (!viewer)
                return;
            auto pending = std::make_shared<Pending>();
            pending->viewer = snap.viewer;
            std::string guids, entries;
            auto join = [](std::string& list, uint32 id) { list += (list.empty() ? "" : ",") + std::to_string(id); };
            for (Account::Character const& c : snap.characters)
                if (c.team == team)
                {
                    pending->names[c.guid] = c.name;
                    join(guids, c.guid);
                }
            for (Boss const& b : ALL)
                if (b.hunters == team)
                {
                    join(entries, b.entry);
                    if (Account::Done first; FirstKill(snap, b.entry, team, first))
                        pending->first[b.entry] = first;
                }
            if (guids.empty())
                guids = "0";   // no character of that team: the query finds nothing and the bosses still list

            // This callback runs on the same session, so the session outlives it; the character may have changed.
            WorldSession* session = viewer->GetSession();
            session->GetQueryProcessor().AddCallback(CharacterDatabase.AsyncQuery("SELECT `guid`, `entry`, `kills` FROM `mod_forever_journal_tofu_bounty_kill` WHERE `kills` > 0 AND `guid` IN (" + guids + ") AND `entry` IN (" + entries + ") ORDER BY `guid`").WithCallback([session, req, team, pending](QueryResult result)
            {
                Player* asker = session->GetPlayer();
                if (!asker || asker->GetGUID().GetCounter() != pending->viewer)
                    return;
                std::unordered_map<uint32, Most> most;
                if (result)
                    do
                    {
                        Field* f = result->Fetch();
                        Most& m = most[f[1].Get<uint32>()];
                        if (uint32 const kills = f[2].Get<uint32>(); kills > m.kills)
                            m = { kills, f[0].Get<uint32>() };
                    } while (result->NextRow());
                auto name = [&](uint32 guid)
                {
                    auto itr = pending->names.find(guid);
                    return Escape(itr == pending->names.end() ? std::string("-") : itr->second, 16);
                };
                std::vector<std::string> rows;
                for (Boss const& b : ALL)
                {
                    if (b.hunters != team)
                        continue;
                    CreatureTemplate const* t = sObjectMgr->GetCreatureTemplate(b.entry);
                    auto first = pending->first.find(b.entry);
                    bool const killed = first != pending->first.end();
                    Most const m = most[b.entry];
                    uint32 map = 0, zone = 0;
                    bool const home = HomeOf(b.entry, map, zone);
                    rows.push_back("L," + std::to_string(b.entry) + "," + (killed ? "1" : "0") + "," + std::to_string(killed ? first->second.date : 0) + "," + (killed ? name(first->second.guid) : std::string("-"))
                        + "," + std::to_string(m.kills) + "," + name(m.guid) + "," + std::to_string(home ? uint32(Era::Zone(map, zone)) : 0)
                        + "," + Escape(home ? Index::AreaName(zone) : std::string(), 36) + "," + Escape(t ? t->Name : "Creature " + std::to_string(b.entry), 40));
                    if (std::string melee = t ? MeleeRow(t) : ""; !melee.empty())
                        rows.push_back(std::move(melee));
                    for (Cast const& c : CASTS)
                        if (c.boss == b.entry && sSpellMgr->GetSpellInfo(c.spell))
                            rows.push_back("S," + std::to_string(c.boss) + "," + std::to_string(c.spell));
                }
                Send(asker, "PVPLR:" + req + ":" + std::to_string(rows.size()) + ":" + (team == TEAM_HORDE ? "H" : "A"));
                SendRows(asker, "PVPLD:" + req, rows);
                Send(asker, "PVPLE:" + req);
            }));
        });
    }
}
