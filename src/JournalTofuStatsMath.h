/*
 * mod-forever-journal, Tofu Worldview fork: the combat arithmetic of the Character Stats tab, as the core does it (Unit.cpp and Object.cpp, read at core 020e207). Standard headers only, so tools/stats_math_test.cpp can check it without a server.
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_STATS_MATH_H
#define MOD_JOURNAL_TOFU_STATS_MATH_H

#include <algorithm>
#include <cmath>

namespace Journal::StatsMath
{
    // Chances are in percent (8.0 is 8%), shares and factors from 0 to 1.

    // What a missing point of weapon skill adds to the miss chance (Unit::MeleeSpellMissChance). skillDiff: the attacker's weapon skill less the target's level * 5.
    inline float SkillMiss(int skillDiff, bool targetIsPlayer)
    {
        int const diff = -skillDiff;
        if (targetIsPlayer)
            return diff > 0 ? diff * 0.04f : diff * 0.02f;
        return diff > 10 ? 1.0f + (diff - 10) * 0.4f : diff * 0.1f;
    }

    // The miss chance of a swing or a melee or ranged ability, 0 to 60. base: the target's own (5, less what makes it easier to hit).
    inline float PhysicalMiss(float base, bool dualWieldSwing, int skillDiff, bool targetIsPlayer, float hit)
    {
        return std::clamp(base + (dualWieldSwing ? 19.0f : 0.0f) + SkillMiss(skillDiff, targetIsPlayer) - hit, 0.0f, 60.0f);
    }

    // The miss chance of a spell before any hit (WorldObject::MagicSpellHitResult). perLevel: Rate.MissChanceMultiplier.
    inline float SpellBaseMiss(int levelDiff, float perLevel)
    {
        return 100.0f - (levelDiff < 3 ? 96.0f - levelDiff : 94.0f - (levelDiff - 2) * perLevel);
    }

    // What the target's defense takes off a crit chance (Unit::GetCritChanceFromSkillDiff), as a number to add. skillDiff: its defense less the attacker's level * 5.
    inline float SkillCrit(int skillDiff, bool targetIsPlayer)
    {
        if (targetIsPlayer || skillDiff <= 0)
            return -skillDiff * 0.04f;
        return -(skillDiff * 0.12f + (skillDiff >= 15 ? 3.0f : 0.0f));
    }

    // What a higher level creature takes off a spell's crit chance (Unit::SpellTakenCritChance), as a number to add.
    inline float LevelSpellCrit(int levelDiff)
    {
        if (levelDiff == 2)
            return -0.3f;
        return levelDiff >= 3 ? -(2.1f + (levelDiff - 3) * 0.7f) : 0.0f;
    }

    // The chance of a glancing blow. skillDiff: the target's defense less the attacker's weapon skill (at most its level * 5).
    inline float Glancing(int skillDiff)
    {
        return std::clamp(6.0f + skillDiff * 1.2f, 0.0f, 40.0f);
    }

    // The share of damage a glancing blow keeps on average.
    inline float GlancingKept(int levelDiff)
    {
        int const most = std::clamp(levelDiff, 1, 3) * 10;
        int const least = std::max(1, most - 10);
        return 1.0f - (most + least) / 200.0f;
    }

    // One white swing: a single roll in this order, each outcome taking what is left of the 100.
    struct Swing
    {
        float miss = 0.0f;
        float dodge = 0.0f;
        float parry = 0.0f;
        float block = 0.0f;
        float glance = 0.0f;
        float crit = 0.0f;
        float hit = 0.0f;
    };

    inline Swing RollSwing(float miss, float dodge, float parry, float block, float glance, float crit)
    {
        float left = 100.0f;
        auto take = [&left](float chance)
        {
            float const got = std::clamp(chance, 0.0f, left);
            left -= got;
            return got;
        };
        Swing s;
        s.miss = take(miss);
        s.dodge = take(dodge);
        s.parry = take(parry);
        s.block = take(block);
        s.glance = take(glance);
        s.crit = take(crit);
        s.hit = left;
        return s;
    }

    inline float ArmorLevel(float level)
    {
        return level > 59.0f ? level + 4.5f * (level - 59.0f) : level;
    }

    // The share of physical damage armor stops (Unit::CalcArmorReducedDamage).
    inline float ArmorStops(float armor, float attackerLevel)
    {
        float const x = 0.1f * std::max(armor, 0.0f) / (8.5f * ArmorLevel(attackerLevel) + 40.0f);
        return std::min(x / (1.0f + x), 0.75f);
    }

    // The armor left after armor penetration (percent).
    inline float ArmorAfterPenetration(float armor, float targetLevel, float penetration)
    {
        armor = std::max(armor, 0.0f);
        float cap = 400.0f + 85.0f * targetLevel;
        if (targetLevel >= 60.0f)
            cap += 4.5f * 85.0f * (targetLevel - 59.0f);
        cap = std::min((armor + cap) / 3.0f, armor);
        return armor - std::min(cap * penetration / 100.0f, cap);
    }

    // The share of a spell's damage resistance stops on average (Unit::GetEffectiveResistChance).
    inline float AverageResist(float resistance, float casterLevel)
    {
        resistance = std::max(resistance, 0.0f);
        float constant = 50.0f;
        if (casterLevel > 60.0f)
            constant = 150.0f + (casterLevel - 60.0f) * (casterLevel - 67.5f);
        else if (casterLevel > 20.0f)
            constant = 50.0f + (casterLevel - 20.0f) * 2.5f;
        return std::min(resistance / (resistance + constant), 0.75f);
    }

    // The average damage of something that lands: critFactor is how many times normal a crit does, critCut and cut the shares resilience takes off a crit and off everything.
    inline float WithCrit(float damage, float critChance, float critFactor, float critCut, float cut)
    {
        float const crit = std::clamp(critChance, 0.0f, 100.0f) / 100.0f;
        return damage * ((1.0f - crit) + crit * critFactor * (1.0f - critCut)) * (1.0f - cut);
    }

    // How long an ability keeps its caster busy, and how often it can be used. A damage over time effect used again before it ends starts over, so it adds its whole damage once per duration at most.
    inline float PerSecond(float direct, float overTime, float every, float duration)
    {
        if (every <= 0.0f)
            return 0.0f;
        return direct / every + (overTime > 0.0f ? overTime / std::max(every, duration) : 0.0f);
    }
}

#endif
