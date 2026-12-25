/*
 * mod-forever-journal, Tofu Worldview fork: the Character Stats tab, server side. Addon side: addon/Journal/TofuStats.lua.
 *
 * A snapshot of a character from the core's own numbers: every stat with its hidden parts, what they come to against a target, what one ability does, and the gear and talents of the player targeted. Nothing is stored and nothing is measured in a fight.
 *
 *   CSTS:<req>[:T]          -> CSTSR:<req>:<rows>:<name>:<level>:<class>:<race>:<P or C>, CSTSD rows, CSTSE
 *       <key>,<total>[,<rating>,<percent from rating>,<percent from everything else>]    every stat of the character, or with T of its target (a player or a creature)
 *   CSTH:<req>:<key>[:T]    -> CSTHD rows <spell>,<amount>,<p for a percent that multiplies, else f>    the talents and buffs behind a stat
 *   CSTD:<req>:<target>:<behind 0 or 1>:<armor>:<resilience> -> CSTDD rows <key>,<value>[,<value>...]    caps, swings, and effective health against a target
 *   CSTL:<req>              -> CSTLD rows <spell>,<W or S>,<D, H, or U>    the abilities for the slots: W with a weapon, S a spell; D damage, H healing, U one that can't be worked out
 *   CSTB:<req>:<spell>:<D or H>:<target>:<behind>:<armor>:<resilience> -> CSTBD rows <key>,<value>    one ability against a target
 *   CSTI:<req>              -> CSTIR:<req>:<rows>:<name>:<level>:<class>:<race>, CSTID rows, CSTIE: the player targeted
 *       I,<slot 1 to 19>,<item>,<enchant>,<gem>,<gem>,<gem>,<random property>,<suffix factor>
 *       P,<tree 1 to 3>,<points>    T,<tree>,<row>,<column>,<spell>,<rank>,<ranks>    G,<1 major, 0 minor>,<spell>
 *
 * <target>: S a creature of the same level, D a dungeon boss (2 levels up), R a raid boss (3 levels up), P a player of the same level with the armor and resilience sent, T the character's target.
 *
 * What it rests on (core 020e207): the attack table and hit rules of Unit.cpp and Object.cpp (JournalTofuStatsMath.h), and for abilities the core's own SpellDamageBonusDone, SpellHealingBonusDone, SpellDoneCritChance, and CalcCastTime, with the extra rules of Spell::EffectSchoolDMG, Spell::EffectWeaponDmg, and the class scripts repeated in ExtraDamage, WeaponPercent, and Follow. Check those three after a core update that changes class spells.
 *
 * Released under the MIT License.
 */

#include "DBCStores.h"
#include "Item.h"
#include "Journal.h"
#include "JournalTofu.h"
#include "JournalTofuStatsMath.h"
#include "ObjectAccessor.h"
#include "ObjectMgr.h"
#include "Player.h"
#include "SpellAuraEffects.h"
#include "SpellInfo.h"
#include "SpellMgr.h"
#include "World.h"
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdio>
#include <initializer_list>
#include <map>
#include <string>
#include <vector>

namespace
{
    using namespace Journal;
    using namespace Journal::StatsMath;

    constexpr uint32 WEAPON_COMBO = 5;       // finishers are worked out with 5 combo points
    constexpr uint32 MAX_ARMOR_ASKED = 60000;
    constexpr uint32 MAX_RESILIENCE_ASKED = 3000;

    std::string Num(double value)
    {
        if (!std::isfinite(value))
            value = 0.0;
        char text[32];
        std::snprintf(text, sizeof(text), "%.2f", value);
        std::string out = text;
        while (out.back() == '0')
            out.pop_back();
        if (out.back() == '.')
            out.pop_back();
        return out == "-0" ? "0" : out;
    }

    void Answer(Player* player, std::string const& command, std::string const& req, std::string const& meta, std::vector<std::string> const& rows)
    {
        Send(player, command + "R:" + req + ":" + std::to_string(rows.size()) + (meta.empty() ? "" : ":" + meta));
        if (!rows.empty())
            SendRows(player, command + "D:" + req, rows);
        Send(player, command + "E:" + req);
    }

    // The unit the character has targeted, when it can see it.
    Unit* TargetOf(Player* player)
    {
        ObjectGuid const guid = player->GetTarget();
        Unit* unit = guid ? ObjectAccessor::GetUnit(*player, guid) : nullptr;
        return unit && unit->IsInWorld() && player->CanSeeOrDetect(unit) ? unit : nullptr;
    }

    std::string Who(Unit* unit)
    {
        return Escape(unit->GetName()) + ":" + std::to_string(unit->GetLevel()) + ":" + std::to_string(unit->getClass()) + ":" + std::to_string(unit->getRace());
    }

    // ---- every stat ----------------------------------------------------------------------------

    enum class Misc : uint8
    {
        ANY,    // every aura of the type
        MASK,   // its misc value shares a bit with the row's
        VALUE,  // its misc value is the row's
        STAT,   // its misc value is the row's attribute, or -1 for all of them
    };

    struct AuraStat
    {
        std::string key;
        AuraType type;
        bool multiplies = false; // the auras multiply (percent), else they add up
        Misc misc = Misc::ANY;
        int32 value = 0;
    };

    bool Counts(AuraStat const& stat, AuraEffect const* effect)
    {
        switch (stat.misc)
        {
            case Misc::MASK: return (effect->GetMiscValue() & stat.value) != 0;
            case Misc::VALUE: return effect->GetMiscValue() == stat.value;
            case Misc::STAT: return effect->GetMiscValue() == stat.value || effect->GetMiscValue() == -1;
            default: return true;
        }
    }

    char const* const SCHOOL_KEY[MAX_SPELL_SCHOOL] = { "phys", "holy", "fire", "nature", "frost", "shadow", "arcane" };
    char const* const STAT_KEY[MAX_STATS] = { "str", "agi", "sta", "int", "spi" };

    // Stats that are nothing but the sum (or product) of their auras: the total is worked out here.
    std::vector<AuraStat> const& PureStats()
    {
        static std::vector<AuraStat> const list = []
        {
            std::vector<AuraStat> l =
            {
                { "hpPct", SPELL_AURA_MOD_INCREASE_HEALTH_PERCENT, true },
                { "apVs", SPELL_AURA_MOD_MELEE_ATTACK_POWER_VERSUS },
                { "rapVs", SPELL_AURA_MOD_RANGED_ATTACK_POWER_VERSUS },
                { "apPct", SPELL_AURA_MOD_ATTACK_POWER_PCT, true },
                { "rapPct", SPELL_AURA_MOD_RANGED_ATTACK_POWER_PCT, true },
                { "critDmg", SPELL_AURA_MOD_CRIT_DAMAGE_BONUS, true, Misc::MASK, SPELL_SCHOOL_MASK_NORMAL },
                { "critDmgSpell", SPELL_AURA_MOD_CRIT_DAMAGE_BONUS, true, Misc::MASK, SPELL_SCHOOL_MASK_MAGIC },
                { "critVs", SPELL_AURA_MOD_CRIT_PERCENT_VERSUS },
                { "dmgVs", SPELL_AURA_MOD_DAMAGE_DONE_VERSUS, true },
                { "dmgVsFlat", SPELL_AURA_MOD_DAMAGE_DONE_CREATURE },
                { "spVs", SPELL_AURA_MOD_FLAT_SPELL_DAMAGE_VERSUS },
                { "enemyDodge", SPELL_AURA_MOD_ENEMY_DODGE, true },
                { "critHeal", SPELL_AURA_MOD_CRITICAL_HEALING_AMOUNT, true },
                { "healPct", SPELL_AURA_MOD_HEALING_DONE_PERCENT, true },
                { "costPct", SPELL_AURA_MOD_POWER_COST_SCHOOL_PCT },
                { "blockPct", SPELL_AURA_MOD_SHIELD_BLOCKVALUE_PCT },
                { "blockCrit", SPELL_AURA_MOD_BLOCK_CRIT_CHANCE },
                { "reflect", SPELL_AURA_REFLECT_SPELLS },
                { "deflect", SPELL_AURA_DEFLECT_SPELLS },
                { "aoeAvoid", SPELL_AURA_MOD_AOE_DAMAGE_AVOIDANCE, true, Misc::MASK, SPELL_SCHOOL_MASK_ALL },
                { "healTaken", SPELL_AURA_MOD_HEALING_PCT, true },
                { "takenMelee", SPELL_AURA_MOD_MELEE_DAMAGE_TAKEN_PCT, true },
                { "takenRanged", SPELL_AURA_MOD_RANGED_DAMAGE_TAKEN_PCT, true },
                { "takenMeleeFlat", SPELL_AURA_MOD_MELEE_DAMAGE_TAKEN },
                { "takenRangedFlat", SPELL_AURA_MOD_RANGED_DAMAGE_TAKEN },
                { "takenBleed", SPELL_AURA_MOD_MECHANIC_DAMAGE_TAKEN_PERCENT, true, Misc::VALUE, MECHANIC_BLEED },
                { "breath", SPELL_AURA_MOD_WATER_BREATHING, true },
                { "threatCrit", SPELL_AURA_MOD_CRITICAL_THREAT, true },
                { "stealth", SPELL_AURA_MOD_STEALTH_LEVEL },
                { "stealthDet", SPELL_AURA_MOD_STEALTH_DETECT },
                { "invisDet", SPELL_AURA_MOD_INVISIBILITY_DETECT },
                { "notice", SPELL_AURA_MOD_DETECTED_RANGE },
                { "safeFall", SPELL_AURA_SAFE_FALL },
                { "minSpeed", SPELL_AURA_MOD_MINIMUM_SPEED },
                { "petDmg", SPELL_AURA_PET_DAMAGE_MULTI, true },
                { "water", SPELL_AURA_WATER_BREATHING },
                { "xp", SPELL_AURA_MOD_XP_PCT, true },
                { "xpQuest", SPELL_AURA_MOD_XP_QUEST_PCT, true },
                { "rep", SPELL_AURA_MOD_REPUTATION_GAIN },
                { "honor", SPELL_AURA_MOD_HONOR_GAIN_PCT },
                { "rage", SPELL_AURA_MOD_RAGE_FROM_DAMAGE_DEALT, true },
                { "regenCast", SPELL_AURA_MOD_MANA_REGEN_INTERRUPT },
                { "regenCombat", SPELL_AURA_MOD_REGEN_DURING_COMBAT },
                { "resStun", SPELL_AURA_MOD_MECHANIC_RESISTANCE, false, Misc::VALUE, MECHANIC_STUN },
                { "resFear", SPELL_AURA_MOD_MECHANIC_RESISTANCE, false, Misc::VALUE, MECHANIC_FEAR },
                { "resRoot", SPELL_AURA_MOD_MECHANIC_RESISTANCE, false, Misc::VALUE, MECHANIC_ROOT },
                { "resSnare", SPELL_AURA_MOD_MECHANIC_RESISTANCE, false, Misc::VALUE, MECHANIC_SNARE },
                { "resCharm", SPELL_AURA_MOD_MECHANIC_RESISTANCE, false, Misc::VALUE, MECHANIC_CHARM },
                { "resPoly", SPELL_AURA_MOD_MECHANIC_RESISTANCE, false, Misc::VALUE, MECHANIC_POLYMORPH },
                { "resSilence", SPELL_AURA_MOD_MECHANIC_RESISTANCE, false, Misc::VALUE, MECHANIC_SILENCE },
                { "resInterrupt", SPELL_AURA_MOD_MECHANIC_RESISTANCE, false, Misc::VALUE, MECHANIC_INTERRUPT },
                { "resDisarm", SPELL_AURA_MOD_MECHANIC_RESISTANCE, false, Misc::VALUE, MECHANIC_DISARM },
                { "resBleed", SPELL_AURA_MOD_MECHANIC_RESISTANCE, false, Misc::VALUE, MECHANIC_BLEED },
                { "resMagic", SPELL_AURA_MOD_DEBUFF_RESISTANCE, false, Misc::VALUE, DISPEL_MAGIC },
                { "resCurse", SPELL_AURA_MOD_DEBUFF_RESISTANCE, false, Misc::VALUE, DISPEL_CURSE },
                { "resDisease", SPELL_AURA_MOD_DEBUFF_RESISTANCE, false, Misc::VALUE, DISPEL_DISEASE },
                { "resPoison", SPELL_AURA_MOD_DEBUFF_RESISTANCE, false, Misc::VALUE, DISPEL_POISON },
                { "dispel", SPELL_AURA_MOD_DISPEL_RESIST },
            };
            for (uint8 i = 0; i < MAX_SPELL_SCHOOL; ++i)
            {
                l.push_back({ std::string("done_") + SCHOOL_KEY[i], SPELL_AURA_MOD_DAMAGE_PERCENT_DONE, true, Misc::MASK, 1 << i });
                l.push_back({ std::string("taken_") + SCHOOL_KEY[i], SPELL_AURA_MOD_DAMAGE_PERCENT_TAKEN, true, Misc::MASK, 1 << i });
                l.push_back({ std::string("takenFlat_") + SCHOOL_KEY[i], SPELL_AURA_MOD_DAMAGE_TAKEN, false, Misc::MASK, 1 << i });
                l.push_back({ std::string("threat_") + SCHOOL_KEY[i], SPELL_AURA_MOD_THREAT, true, Misc::MASK, 1 << i });
            }
            return l;
        }();
        return list;
    }

    // How long effects last on the character: the auras that add up or the strongest of those that don't, whichever is stronger (WorldObject::ModSpellDuration).
    struct Lasting
    {
        char const* key;
        AuraType adds;
        AuraType alone;
        int32 value;
    };

    Lasting const LASTING[] =
    {
        { "durStun", SPELL_AURA_MECHANIC_DURATION_MOD, SPELL_AURA_MECHANIC_DURATION_MOD_NOT_STACK, MECHANIC_STUN },
        { "durFear", SPELL_AURA_MECHANIC_DURATION_MOD, SPELL_AURA_MECHANIC_DURATION_MOD_NOT_STACK, MECHANIC_FEAR },
        { "durRoot", SPELL_AURA_MECHANIC_DURATION_MOD, SPELL_AURA_MECHANIC_DURATION_MOD_NOT_STACK, MECHANIC_ROOT },
        { "durSnare", SPELL_AURA_MECHANIC_DURATION_MOD, SPELL_AURA_MECHANIC_DURATION_MOD_NOT_STACK, MECHANIC_SNARE },
        { "durSilence", SPELL_AURA_MECHANIC_DURATION_MOD, SPELL_AURA_MECHANIC_DURATION_MOD_NOT_STACK, MECHANIC_SILENCE },
        { "durInterrupt", SPELL_AURA_MECHANIC_DURATION_MOD, SPELL_AURA_MECHANIC_DURATION_MOD_NOT_STACK, MECHANIC_INTERRUPT },
        { "durDisarm", SPELL_AURA_MECHANIC_DURATION_MOD, SPELL_AURA_MECHANIC_DURATION_MOD_NOT_STACK, MECHANIC_DISARM },
        { "durMagic", SPELL_AURA_MOD_AURA_DURATION_BY_DISPEL, SPELL_AURA_MOD_AURA_DURATION_BY_DISPEL_NOT_STACK, DISPEL_MAGIC },
        { "durCurse", SPELL_AURA_MOD_AURA_DURATION_BY_DISPEL, SPELL_AURA_MOD_AURA_DURATION_BY_DISPEL_NOT_STACK, DISPEL_CURSE },
        { "durDisease", SPELL_AURA_MOD_AURA_DURATION_BY_DISPEL, SPELL_AURA_MOD_AURA_DURATION_BY_DISPEL_NOT_STACK, DISPEL_DISEASE },
        { "durPoison", SPELL_AURA_MOD_AURA_DURATION_BY_DISPEL, SPELL_AURA_MOD_AURA_DURATION_BY_DISPEL_NOT_STACK, DISPEL_POISON },
    };

    // Auras that are a part of a stat worked out in Collect: only for the hover's list.
    std::vector<AuraStat> const& PartStats()
    {
        static std::vector<AuraStat> const list = []
        {
            std::vector<AuraStat> l =
            {
                { "hp", SPELL_AURA_MOD_INCREASE_HEALTH }, { "hp", SPELL_AURA_MOD_BASE_HEALTH_PCT, true }, { "hp", SPELL_AURA_MOD_INCREASE_HEALTH_2 }, { "hp", SPELL_AURA_MOD_INCREASE_HEALTH_PERCENT, true },
                { "ap", SPELL_AURA_MOD_ATTACK_POWER }, { "ap", SPELL_AURA_MOD_ATTACK_POWER_OF_STAT_PERCENT }, { "ap", SPELL_AURA_MOD_ATTACK_POWER_OF_ARMOR }, { "ap", SPELL_AURA_MOD_ATTACK_POWER_PCT, true },
                { "rap", SPELL_AURA_MOD_RANGED_ATTACK_POWER }, { "rap", SPELL_AURA_MOD_RANGED_ATTACK_POWER_PCT, true },
                { "mhDmg", SPELL_AURA_MOD_DAMAGE_DONE, false, Misc::MASK, SPELL_SCHOOL_MASK_NORMAL }, { "mhDmg", SPELL_AURA_MOD_DAMAGE_PERCENT_DONE, true, Misc::MASK, SPELL_SCHOOL_MASK_NORMAL },
                { "ohDmg", SPELL_AURA_MOD_OFFHAND_DAMAGE_PCT, true },
                { "mhit", SPELL_AURA_MOD_HIT_CHANCE }, { "rhit", SPELL_AURA_MOD_HIT_CHANCE }, { "shit", SPELL_AURA_MOD_SPELL_HIT_CHANCE },
                { "mcrit", SPELL_AURA_MOD_WEAPON_CRIT_PERCENT }, { "mcrit", SPELL_AURA_MOD_CRIT_PCT }, { "rcrit", SPELL_AURA_MOD_WEAPON_CRIT_PERCENT }, { "rcrit", SPELL_AURA_MOD_CRIT_PCT },
                { "mhaste", SPELL_AURA_MOD_MELEE_HASTE, true }, { "mhaste", SPELL_AURA_MOD_MELEE_RANGED_HASTE, true }, { "mhaste", SPELL_AURA_MOD_ATTACKSPEED, true },
                { "rhaste", SPELL_AURA_MOD_RANGED_HASTE, true }, { "rhaste", SPELL_AURA_HASTE_RANGED, true }, { "rhaste", SPELL_AURA_MOD_MELEE_RANGED_HASTE, true },
                { "shaste", SPELL_AURA_HASTE_SPELLS, true }, { "shaste", SPELL_AURA_MOD_CASTING_SPEED_NOT_STACK, true },
                { "expMh", SPELL_AURA_MOD_EXPERTISE }, { "expOh", SPELL_AURA_MOD_EXPERTISE },
                { "arp", SPELL_AURA_MOD_ARMOR_PENETRATION_PCT },
                { "spen", SPELL_AURA_MOD_TARGET_RESISTANCE, false, Misc::MASK, SPELL_SCHOOL_MASK_MAGIC },
                { "missMelee", SPELL_AURA_MOD_ATTACKER_MELEE_HIT_CHANCE }, { "missRanged", SPELL_AURA_MOD_ATTACKER_RANGED_HIT_CHANCE }, { "missSpell", SPELL_AURA_MOD_ATTACKER_SPELL_HIT_CHANCE },
                { "dodge", SPELL_AURA_MOD_DODGE_PERCENT }, { "parry", SPELL_AURA_MOD_PARRY_PERCENT }, { "block", SPELL_AURA_MOD_BLOCK_PERCENT }, { "blockValue", SPELL_AURA_MOD_SHIELD_BLOCKVALUE },
                { "critTakenMelee", SPELL_AURA_MOD_ATTACKER_MELEE_CRIT_CHANCE }, { "critTakenRanged", SPELL_AURA_MOD_ATTACKER_RANGED_CRIT_CHANCE }, { "critTakenSpell", SPELL_AURA_MOD_ATTACKER_SPELL_CRIT_CHANCE },
                { "critTakenMelee", SPELL_AURA_MOD_ATTACKER_SPELL_AND_WEAPON_CRIT_CHANCE }, { "critTakenRanged", SPELL_AURA_MOD_ATTACKER_SPELL_AND_WEAPON_CRIT_CHANCE }, { "critTakenSpell", SPELL_AURA_MOD_ATTACKER_SPELL_AND_WEAPON_CRIT_CHANCE },
                { "absorb", SPELL_AURA_SCHOOL_ABSORB }, { "thorns", SPELL_AURA_DAMAGE_SHIELD },
                { "heal", SPELL_AURA_MOD_HEALING_DONE }, { "heal", SPELL_AURA_MOD_SPELL_HEALING_OF_ATTACK_POWER }, { "heal", SPELL_AURA_MOD_SPELL_HEALING_OF_STAT_PERCENT },
                { "hpRegen", SPELL_AURA_MOD_REGEN }, { "hpRegen", SPELL_AURA_MOD_HEALTH_REGEN_PERCENT, true }, { "hpRegen", SPELL_AURA_MOD_HEALTH_REGEN_IN_COMBAT },
                { "hpRegenCombat", SPELL_AURA_MOD_HEALTH_REGEN_IN_COMBAT }, { "hpRegenCombat", SPELL_AURA_MOD_REGEN_DURING_COMBAT },
                { "mana5", SPELL_AURA_MOD_POWER_REGEN, false, Misc::VALUE, POWER_MANA }, { "mana5", SPELL_AURA_MOD_POWER_REGEN_PERCENT, true, Misc::VALUE, POWER_MANA }, { "mana5", SPELL_AURA_MOD_MANA_REGEN_FROM_STAT },
                { "mana5c", SPELL_AURA_MOD_POWER_REGEN, false, Misc::VALUE, POWER_MANA }, { "mana5c", SPELL_AURA_MOD_MANA_REGEN_INTERRUPT }, { "mana5c", SPELL_AURA_MOD_MANA_REGEN_FROM_STAT },
                { "energy", SPELL_AURA_MOD_POWER_REGEN_PERCENT, true, Misc::VALUE, POWER_ENERGY },
                { "run", SPELL_AURA_MOD_INCREASE_SPEED }, { "run", SPELL_AURA_MOD_SPEED_ALWAYS }, { "run", SPELL_AURA_MOD_SPEED_NOT_STACK }, { "run", SPELL_AURA_MOD_INCREASE_MOUNTED_SPEED }, { "run", SPELL_AURA_MOD_MOUNTED_SPEED_ALWAYS }, { "run", SPELL_AURA_MOD_MOUNTED_SPEED_NOT_STACK }, { "run", SPELL_AURA_MOD_DECREASE_SPEED },
                { "swim", SPELL_AURA_MOD_INCREASE_SWIM_SPEED },
                { "fly", SPELL_AURA_MOD_INCREASE_FLIGHT_SPEED }, { "fly", SPELL_AURA_MOD_INCREASE_MOUNTED_FLIGHT_SPEED }, { "fly", SPELL_AURA_MOD_MOUNTED_FLIGHT_SPEED_ALWAYS }, { "fly", SPELL_AURA_MOD_FLIGHT_SPEED_NOT_STACKING },
                { "slow", SPELL_AURA_MOD_DECREASE_SPEED },
                { "size", SPELL_AURA_MOD_SCALE }, { "size", SPELL_AURA_MOD_SCALE_2 },
            };
            for (Lasting const& lasting : LASTING)
            {
                l.push_back({ lasting.key, lasting.adds, true, Misc::VALUE, lasting.value });
                l.push_back({ lasting.key, lasting.alone, true, Misc::VALUE, lasting.value });
            }
            for (uint8 i = 0; i < MAX_STATS; ++i)
            {
                l.push_back({ STAT_KEY[i], SPELL_AURA_MOD_STAT, false, Misc::STAT, i });
                l.push_back({ STAT_KEY[i], SPELL_AURA_MOD_PERCENT_STAT, true, Misc::STAT, i });
                l.push_back({ STAT_KEY[i], SPELL_AURA_MOD_TOTAL_STAT_PERCENTAGE, true, Misc::STAT, i });
                l.push_back({ std::string(STAT_KEY[i]) + "Pct", SPELL_AURA_MOD_TOTAL_STAT_PERCENTAGE, true, Misc::STAT, i });
            }
            for (uint8 i = 0; i < MAX_SPELL_SCHOOL; ++i)
            {
                std::string const res = i ? std::string("res_") + SCHOOL_KEY[i] : "armor";
                l.push_back({ res, SPELL_AURA_MOD_RESISTANCE, false, Misc::MASK, 1 << i });
                l.push_back({ res, SPELL_AURA_MOD_RESISTANCE_EXCLUSIVE, false, Misc::MASK, 1 << i });
                l.push_back({ res, SPELL_AURA_MOD_RESISTANCE_PCT, true, Misc::MASK, 1 << i });
                l.push_back({ std::string("sp_") + SCHOOL_KEY[i], SPELL_AURA_MOD_DAMAGE_DONE, false, Misc::MASK, 1 << i });
                l.push_back({ std::string("sp_") + SCHOOL_KEY[i], SPELL_AURA_MOD_SPELL_DAMAGE_OF_STAT_PERCENT, false, Misc::MASK, 1 << i });
                l.push_back({ std::string("sp_") + SCHOOL_KEY[i], SPELL_AURA_MOD_SPELL_DAMAGE_OF_ATTACK_POWER });
                l.push_back({ std::string("scrit_") + SCHOOL_KEY[i], SPELL_AURA_MOD_SPELL_CRIT_CHANCE });
                l.push_back({ std::string("scrit_") + SCHOOL_KEY[i], SPELL_AURA_MOD_CRIT_PCT });
                l.push_back({ std::string("scrit_") + SCHOOL_KEY[i], SPELL_AURA_MOD_SPELL_CRIT_CHANCE_SCHOOL, false, Misc::MASK, 1 << i });
            }
            return l;
        }();
        return list;
    }

    float PureTotal(Unit const* unit, AuraStat const& stat)
    {
        float product = 1.0f;
        int32 sum = 0;
        for (AuraEffect const* effect : unit->GetAuraEffectsByType(stat.type))
            if (Counts(stat, effect))
            {
                sum += effect->GetAmount();
                product *= 1.0f + effect->GetAmount() / 100.0f;
            }
        return stat.multiplies ? (product - 1.0f) * 100.0f : float(sum);
    }

    // Armor penetration of the player's auras for a swing (spell null) or an ability, as Unit::CalcArmorReducedDamage picks them.
    float PenetrationAuras(Player* player, SpellInfo const* spell)
    {
        return float(player->GetTotalAuraModifier(SPELL_AURA_MOD_ARMOR_PENETRATION_PCT, [player, spell](AuraEffect const* effect)
        {
            if (effect->GetSpellInfo()->EquippedItemClass != -1)
                return player->HasItemFitToSpellRequirements(effect->GetSpellInfo());
            return !spell || effect->IsAffectedOnSpell(spell) || (effect->GetMiscValue() & spell->GetSchoolMask()) || (!effect->GetMiscValue() && !effect->HasSpellClassMask());
        }));
    }

    bool HasWeapon(Player* player, WeaponAttackType type)
    {
        return player->GetWeaponForAttack(type, true) != nullptr;
    }

    // The damage range of a weapon, every part of it together.
    void WeaponRange(Player* player, WeaponAttackType type, bool normalized, bool withPercent, float& least, float& most)
    {
        least = most = 0.0f;
        for (uint8 i = 0; i < MAX_ITEM_PROTO_DAMAGES; ++i)
        {
            float a = 0.0f, b = 0.0f;
            player->CalculateMinMaxDamage(type, normalized, withPercent, a, b, i);
            least += a;
            most += b;
        }
    }

    float SwingSeconds(Unit const* unit, WeaponAttackType type)
    {
        return std::max(0.1f, unit->GetFloatValue(static_cast<uint16>(UNIT_FIELD_BASEATTACKTIME) + type) / 1000.0f);
    }

    std::vector<std::string> Collect(Unit* unit)
    {
        std::vector<std::string> rows;
        Player* player = unit->ToPlayer();
        auto add = [&rows](std::string const& key, double total) { rows.push_back(key + "," + Num(total)); };
        // A stat with a rating: the rating, what it is worth, and the rest.
        auto rated = [&](std::string const& key, double total, CombatRating rating)
        {
            double const points = player ? player->GetUInt32Value(static_cast<uint16>(PLAYER_FIELD_COMBAT_RATING_1) + rating) : 0;
            double const worth = player ? player->GetRatingBonusValue(rating) : 0;
            rows.push_back(key + "," + Num(total) + "," + Num(points) + "," + Num(worth) + "," + Num(total - worth));
        };

        for (uint8 i = 0; i < MAX_STATS; ++i)
        {
            add(STAT_KEY[i], unit->GetStat(Stats(i)));
            add(std::string(STAT_KEY[i]) + "Pct", (unit->GetPctModifierValue(UnitMods(UNIT_MOD_STAT_START + i), BASE_PCT) * unit->GetPctModifierValue(UnitMods(UNIT_MOD_STAT_START + i), TOTAL_PCT) - 1.0f) * 100.0f);
        }
        add("hp", unit->GetMaxHealth());
        add("power", unit->GetMaxPower(unit->getPowerType()) / (unit->getPowerType() == POWER_RAGE || unit->getPowerType() == POWER_RUNIC_POWER ? 10.0 : 1.0));
        add("powerType", unit->getPowerType());
        add("ap", unit->GetTotalAttackPowerValue(BASE_ATTACK));
        add("rap", unit->GetTotalAttackPowerValue(RANGED_ATTACK));

        // Weapons.
        struct Hand { WeaponAttackType type; char const* key; };
        for (Hand const& hand : { Hand{ BASE_ATTACK, "mh" }, Hand{ OFF_ATTACK, "oh" }, Hand{ RANGED_ATTACK, "rw" } })
        {
            bool const has = hand.type == BASE_ATTACK || (player ? HasWeapon(player, hand.type) : unit->HasWeaponForAttack(hand.type));
            float least = 0.0f, most = 0.0f;
            if (has && player)
                WeaponRange(player, hand.type, false, true, least, most);
            else if (has)
            {
                least = unit->GetWeaponDamageRange(hand.type, MINDAMAGE);
                most = unit->GetWeaponDamageRange(hand.type, MAXDAMAGE);
            }
            rows.push_back(std::string(hand.key) + "Dmg," + Num(least) + "," + Num(most));
            add(std::string(hand.key) + "Speed", has ? SwingSeconds(unit, hand.type) : 0);
            if (player)
                add(std::string(hand.key) + "Skill", has ? unit->GetWeaponSkillValue(hand.type) : 0);
        }
        if (player)
            add("ammo", player->GetAmmoDPS());
        add("ohPenalty", player && HasWeapon(player, OFF_ATTACK) ? (0.5 * unit->GetTotalAuraMultiplier(SPELL_AURA_MOD_OFFHAND_DAMAGE_PCT) - 1.0) * 100.0 : 0);

        rated("mhit", unit->m_modMeleeHitChance, CR_HIT_MELEE);
        rated("rhit", unit->m_modRangedHitChance, CR_HIT_RANGED);
        rated("shit", unit->m_modSpellHitChance, CR_HIT_SPELL);
        rated("mcrit", player ? player->GetFloatValue(PLAYER_CRIT_PERCENTAGE) : 5.0f, CR_CRIT_MELEE);
        rated("rcrit", player ? player->GetFloatValue(PLAYER_RANGED_CRIT_PERCENTAGE) : 5.0f, CR_CRIT_RANGED);
        rated("mhaste", (1.0f / std::max(0.01f, unit->m_modAttackSpeedPct[BASE_ATTACK]) - 1.0f) * 100.0f, CR_HASTE_MELEE);
        rated("rhaste", (1.0f / std::max(0.01f, unit->m_modAttackSpeedPct[RANGED_ATTACK]) - 1.0f) * 100.0f, CR_HASTE_RANGED);
        rated("shaste", (1.0f / std::max(0.01f, unit->GetFloatValue(UNIT_MOD_CAST_SPEED)) - 1.0f) * 100.0f, CR_HASTE_SPELL);
        if (player)
        {
            rated("expMh", player->GetExpertiseDodgeOrParryReduction(BASE_ATTACK) * 4.0f, CR_EXPERTISE);
            rated("expOh", HasWeapon(player, OFF_ATTACK) ? player->GetExpertiseDodgeOrParryReduction(OFF_ATTACK) * 4.0f : 0.0f, CR_EXPERTISE);
            float const auras = PenetrationAuras(player, nullptr);
            rated("arp", auras + player->GetRatingBonusValue(CR_ARMOR_PENETRATION), CR_ARMOR_PENETRATION);
            add("spen", player->GetSpellPenetrationItemMod() - player->GetTotalAuraModifierByMiscMask(SPELL_AURA_MOD_TARGET_RESISTANCE, SPELL_SCHOOL_MASK_MAGIC));
            add("heal", player->SpellBaseHealingBonusDone(SPELL_SCHOOL_MASK_ALL));
        }
        for (uint8 i = SPELL_SCHOOL_HOLY; i < MAX_SPELL_SCHOOL; ++i)
        {
            add(std::string("sp_") + SCHOOL_KEY[i], unit->SpellBaseDamageBonusDone(SpellSchoolMask(1 << i)));
            if (player)
                rated(std::string("scrit_") + SCHOOL_KEY[i], player->GetFloatValue(static_cast<uint16>(PLAYER_SPELL_CRIT_PERCENTAGE1) + i), CR_CRIT_SPELL);
            add(std::string("res_") + SCHOOL_KEY[i], unit->GetResistance(SpellSchools(i)));
        }

        // Not being hit. The base 5% every target has is left out of the miss chances.
        rated("dodge", unit->GetUnitDodgeChance(), CR_DODGE);
        rated("parry", player ? player->GetRealParry() : unit->GetUnitParryChance(), CR_PARRY);
        rated("block", unit->GetUnitBlockChance(), CR_BLOCK);
        add("blockValue", unit->GetShieldBlockValue());
        add("missMelee", unit->GetUnitMissChance(BASE_ATTACK) - 5.0f);
        add("missRanged", unit->GetUnitMissChance(RANGED_ATTACK) - 5.0f);
        add("missSpell", -unit->GetTotalAuraModifier(SPELL_AURA_MOD_ATTACKER_SPELL_HIT_CHANCE));
        rated("defense", unit->GetDefenseSkillValue(), CR_DEFENSE_SKILL);

        // Being hit.
        add("armor", unit->GetArmor());
        if (player)
        {
            add("resilience", player->GetUInt32Value(static_cast<uint16>(PLAYER_FIELD_COMBAT_RATING_1) + CR_CRIT_TAKEN_MELEE));
            double const cut = player->GetRatingBonusValue(CR_CRIT_TAKEN_MELEE);
            add("resilCut", std::min(cut * 2.0, 100.0));
            add("resilCritCut", std::min(cut * 2.2, 33.0));
        }
        float const both = float(unit->GetTotalAuraModifier(SPELL_AURA_MOD_ATTACKER_SPELL_AND_WEAPON_CRIT_CHANCE));
        add("critTakenMelee", both + unit->GetTotalAuraModifier(SPELL_AURA_MOD_ATTACKER_MELEE_CRIT_CHANCE) - unit->GetMeleeCritChanceReduction());
        add("critTakenRanged", both + unit->GetTotalAuraModifier(SPELL_AURA_MOD_ATTACKER_RANGED_CRIT_CHANCE) - unit->GetMeleeCritChanceReduction());
        add("critTakenSpell", both + unit->GetMaxNegativeAuraModifierByMiscMask(SPELL_AURA_MOD_ATTACKER_SPELL_CRIT_CHANCE, SPELL_SCHOOL_MASK_MAGIC) + unit->GetMaxPositiveAuraModifierByMiscMask(SPELL_AURA_MOD_ATTACKER_SPELL_CRIT_CHANCE, SPELL_SCHOOL_MASK_MAGIC) - unit->GetSpellCritChanceReduction());
        double absorb = 0.0;
        for (AuraEffect const* effect : unit->GetAuraEffectsByType(SPELL_AURA_SCHOOL_ABSORB))
            absorb += std::max(0, effect->GetAmount());
        add("absorb", absorb);
        double thorns = 0.0;
        for (AuraEffect const* effect : unit->GetAuraEffectsByType(SPELL_AURA_DAMAGE_SHIELD))
            thorns += std::max(0, effect->GetAmount());
        add("thorns", thorns);

        // Regeneration, per second (Player::RegenerateHealth runs every 2 seconds).
        if (player)
        {
            double const boost = sWorld->getBoolConfig(CONFIG_LOW_LEVEL_REGEN_BOOST) && player->GetLevel() < 15 ? 2.066 - player->GetLevel() * 0.066 : 1.0;
            double const spirit = player->OCTRegenHPPerSpirit() * sWorld->getRate(RATE_HEALTH) * boost * player->GetTotalAuraMultiplier(SPELL_AURA_MOD_HEALTH_REGEN_PERCENT);
            // The core keeps the gear's health regeneration to itself, so it is read from the items (an enchant's is not counted).
            int32 gear = 0;
            for (uint8 slot = EQUIPMENT_SLOT_START; slot < EQUIPMENT_SLOT_END; ++slot)
                if (Item const* item = player->GetItemByPos(INVENTORY_SLOT_BAG_0, slot))
                    for (uint32 i = 0; i < item->GetTemplate()->StatsCount && i < MAX_ITEM_PROTO_STATS; ++i)
                        if (item->GetTemplate()->ItemStat[i].ItemStatType == ITEM_MOD_HEALTH_REGEN)
                            gear += item->GetTemplate()->ItemStat[i].ItemStatValue;
            double const always = player->GetTotalAuraModifier(SPELL_AURA_MOD_HEALTH_REGEN_IN_COMBAT) + gear / 2.5;
            add("hpRegen", (spirit + player->GetTotalAuraModifier(SPELL_AURA_MOD_REGEN) * 0.4 + always) / 2.0);
            add("hpRegenCombat", ((player->HasRegenDuringCombatAura() ? spirit * player->GetTotalAuraModifier(SPELL_AURA_MOD_REGEN_DURING_COMBAT) / 100.0 : 0.0) + always) / 2.0);
            bool const mana = player->GetMaxPower(POWER_MANA) > 0;
            add("mana5", mana ? player->GetFloatValue(static_cast<uint16>(UNIT_FIELD_POWER_REGEN_FLAT_MODIFIER) + POWER_MANA) * 5.0 : 0);
            add("mana5c", mana ? player->GetFloatValue(static_cast<uint16>(UNIT_FIELD_POWER_REGEN_INTERRUPTED_FLAT_MODIFIER) + POWER_MANA) * 5.0 : 0);
            add("energy", player->getPowerType() == POWER_ENERGY ? 10.0 + player->GetFloatValue(static_cast<uint16>(UNIT_FIELD_POWER_REGEN_FLAT_MODIFIER) + POWER_ENERGY) : 0);
        }

        // Movement in yards a second, and how much of the game's stock speed that is.
        struct Move { UnitMoveType type; char const* key; double stock; };
        for (Move const& move : { Move{ MOVE_RUN, "run", 7.0 }, Move{ MOVE_SWIM, "swim", 4.722222 }, Move{ MOVE_FLIGHT, "fly", 7.0 } })
            rows.push_back(std::string(move.key) + "," + Num(unit->GetSpeed(move.type)) + "," + Num(unit->GetSpeed(move.type) / move.stock * 100.0));
        add("slow", unit->GetMaxNegativeAuraModifier(SPELL_AURA_MOD_DECREASE_SPEED));
        add("size", unit->GetObjectScale() * 100.0);
        add("reach", unit->GetCombatReach());

        for (AuraStat const& stat : PureStats())
            add(stat.key, PureTotal(unit, stat));
        for (Lasting const& lasting : LASTING)
            add(lasting.key, std::min(unit->GetTotalAuraModifierByMiscValue(lasting.adds, lasting.value), unit->GetMaxNegativeAuraModifierByMiscValue(lasting.alone, lasting.value)));
        return rows;
    }

    void HandleStats(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        Unit* unit = args.size() > 2 && args[2] == "T" ? TargetOf(player) : player;
        if (!unit)
            return SendError(player, req, "none");
        Answer(player, "CSTS", req, Who(unit) + (unit->IsPlayer() ? ":P" : ":C"), Collect(unit));
    }

    void HandleSources(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        Unit* unit = args.size() > 3 && args[3] == "T" ? TargetOf(player) : player;
        if (!unit || args.size() < 3)
            return SendError(player, req, "none");
        std::map<std::pair<uint32, bool>, int32> amounts;
        for (std::vector<AuraStat> const* list : { &PureStats(), &PartStats() })
            for (AuraStat const& stat : *list)
                if (args[2] == stat.key)
                    for (AuraEffect const* effect : unit->GetAuraEffectsByType(stat.type))
                        if (Counts(stat, effect) && effect->GetAmount())
                            amounts[{ effect->GetId(), stat.multiplies }] += effect->GetAmount();
        std::vector<std::string> rows;
        for (auto const& [what, amount] : amounts)
            rows.push_back(std::to_string(what.first) + "," + std::to_string(amount) + (what.second ? ",p" : ",f"));
        Answer(player, "CSTH", req, "", rows);
    }

    // ---- a target ------------------------------------------------------------------------------

    struct Target
    {
        Unit* unit = nullptr; // the real one, for T
        char kind = 'S';
        int32 level = 1;
        bool player = false;
        bool pet = false;
        bool behind = true;
        float missMelee = 5.0f;
        float missRanged = 5.0f;
        float spellHit = 0.0f;   // added to the hit chance of spells
        float dodge = 5.0f;
        float parry = 0.0f;
        float block = 0.0f;
        float blockValue = 0.0f;
        float armor = 0.0f;
        std::array<float, MAX_SPELL_SCHOOL> resist = { };
        int32 defense = 5;
        float critMelee = 0.0f;  // added to a melee crit chance: auras and resilience
        float critRanged = 0.0f;
        float critSpell = 0.0f;
        float cut = 0.0f;        // resilience: the share off everything, and off a crit first
        float critCut = 0.0f;
    };

    // Reads <target>, <behind>, <armor>, <resilience> from args. False when T has no target.
    bool ReadTarget(Player* player, std::vector<std::string_view> const& args, std::size_t at, Target& t)
    {
        t.kind = args.size() > at && !args[at].empty() ? args[at][0] : 'S';
        t.behind = !(args.size() > at + 1 && args[at + 1] == "0");
        int32 const own = player->GetLevel();
        if (t.kind == 'T')
        {
            Unit* unit = TargetOf(player);
            if (!unit || unit == player)
                return false;
            t.unit = unit;
            t.level = unit->getLevelForTarget(player);
            t.player = unit->IsPlayer();
            t.pet = unit->IsPet();
            t.missMelee = unit->GetUnitMissChance(BASE_ATTACK);
            t.missRanged = unit->GetUnitMissChance(RANGED_ATTACK);
            t.spellHit = float(unit->GetTotalAuraModifierByMiscMask(SPELL_AURA_MOD_ATTACKER_SPELL_HIT_CHANCE, SPELL_SCHOOL_MASK_MAGIC));
            t.dodge = unit->GetUnitDodgeChance();
            t.parry = unit->GetUnitParryChance();
            t.block = unit->GetUnitBlockChance();
            if (Creature* creature = unit->ToCreature())
            {
                if (creature->HasFlagsExtra(CREATURE_FLAG_EXTRA_NO_DODGE))
                    t.dodge = 0.0f;
                if (creature->HasFlagsExtra(CREATURE_FLAG_EXTRA_NO_PARRY))
                    t.parry = 0.0f;
                if (creature->HasFlagsExtra(CREATURE_FLAG_EXTRA_NO_BLOCK))
                    t.block = 0.0f;
            }
            t.blockValue = float(unit->GetShieldBlockValue());
            t.armor = float(unit->GetArmor());
            for (uint8 i = SPELL_SCHOOL_HOLY; i < MAX_SPELL_SCHOOL; ++i)
                t.resist[i] = float(unit->GetResistance(SpellSchools(i)));
            t.defense = unit->GetDefenseSkillValue(player);
            float const both = float(unit->GetTotalAuraModifier(SPELL_AURA_MOD_ATTACKER_SPELL_AND_WEAPON_CRIT_CHANCE));
            t.critMelee = both + unit->GetTotalAuraModifier(SPELL_AURA_MOD_ATTACKER_MELEE_CRIT_CHANCE) - unit->GetMeleeCritChanceReduction();
            t.critRanged = both + unit->GetTotalAuraModifier(SPELL_AURA_MOD_ATTACKER_RANGED_CRIT_CHANCE) - unit->GetMeleeCritChanceReduction();
            t.critSpell = both + unit->GetMaxNegativeAuraModifierByMiscMask(SPELL_AURA_MOD_ATTACKER_SPELL_CRIT_CHANCE, SPELL_SCHOOL_MASK_MAGIC) + unit->GetMaxPositiveAuraModifierByMiscMask(SPELL_AURA_MOD_ATTACKER_SPELL_CRIT_CHANCE, SPELL_SCHOOL_MASK_MAGIC) - unit->GetSpellCritChanceReduction();
            float const reduction = unit->GetMeleeCritChanceReduction();
            t.cut = std::min(reduction * 2.0f, 100.0f) / 100.0f;
            t.critCut = std::min(reduction * 2.2f, 33.0f) / 100.0f;
            return true;
        }
        if (t.kind == 'P')
        {
            uint32 armor = 0, resilience = 0;
            if (args.size() > at + 2)
                ParseUInt(args[at + 2], armor);
            if (args.size() > at + 3)
                ParseUInt(args[at + 3], resilience);
            t.level = own;
            t.player = true;
            t.parry = 5.0f;
            t.armor = float(std::min(armor, MAX_ARMOR_ASKED));
            float const reduction = std::min(resilience, MAX_RESILIENCE_ASKED) * player->GetRatingMultiplier(CR_CRIT_TAKEN_MELEE);
            t.cut = std::min(reduction * 2.0f, 100.0f) / 100.0f;
            t.critCut = std::min(reduction * 2.2f, 33.0f) / 100.0f;
            t.critMelee = t.critRanged = t.critSpell = -reduction;
        }
        else
        {
            if (t.kind != 'D' && t.kind != 'R')
                t.kind = 'S';
            t.level = own + (t.kind == 'R' ? 3 : t.kind == 'D' ? 2 : 0);
            t.dodge = t.kind == 'R' ? 5.85f : 5.0f;
            t.parry = t.kind == 'R' ? 13.4f : 5.0f;
            t.block = 5.0f;
            t.blockValue = t.level / 2.0f;
            if (CreatureBaseStats const* base = sObjectMgr->GetCreatureBaseStats(uint8(std::min(t.level, 83)), CLASS_WARRIOR))
                t.armor = base->BaseArmor;
        }
        t.defense = t.level * 5;
        return true;
    }

    // A swing's miss, dodge, parry, and block before they share one roll.
    struct Odds
    {
        float miss = 0.0f;
        float dodge = 0.0f;
        float parry = 0.0f;
        float block = 0.0f;
        float crit = 0.0f;
    };

    Odds PhysicalOdds(Player* player, Target const& t, WeaponAttackType type, bool swing, SpellInfo const* spell)
    {
        Odds o;
        bool const ranged = type == RANGED_ATTACK;
        int32 const skill = player->GetWeaponSkillValue(type, t.unit);
        int32 const diff = skill - t.level * 5;
        float hit = ranged ? player->m_modRangedHitChance : player->m_modMeleeHitChance;
        if (spell)
        {
            float chance = 100.0f;
            player->ApplySpellMod(spell->Id, SPELLMOD_RESIST_MISS_CHANCE, chance);
            hit += chance - 100.0f;
        }
        o.miss = spell && spell->HasAttribute(SPELL_ATTR7_NO_ATTACK_MISS) ? 0.0f : PhysicalMiss(ranged ? t.missRanged : t.missMelee, swing && !ranged && player->HasOffhandWeaponForAttack(), diff, t.player, hit);
        if (!ranged && !(spell && spell->HasAttribute(SPELL_ATTR0_NO_ACTIVE_DEFENSE)))
        {
            float const expertise = player->GetExpertiseDodgeOrParryReduction(type);
            float const bonus = diff * 0.04f;
            if (t.dodge > 0.0f && !(t.behind && t.player) && !(spell && spell->HasAttribute(SPELL_ATTR7_NO_ATTACK_DODGE)))
                o.dodge = std::max(0.0f, (t.dodge - expertise + player->GetTotalAuraModifierByMiscValue(SPELL_AURA_MOD_COMBAT_RESULT_CHANCE, VICTIMSTATE_DODGE)) * player->GetTotalAuraMultiplier(SPELL_AURA_MOD_ENEMY_DODGE) - bonus);
            if (t.parry > 0.0f && !t.behind && !(spell && spell->HasAttribute(SPELL_ATTR7_NO_ATTACK_PARRY)))
                o.parry = std::max(0.0f, t.parry - expertise - bonus);
            if (swing && t.block > 0.0f && !t.behind)
                o.block = std::max(0.0f, t.block - bonus);
        }
        return o;
    }

    float PhysicalCrit(Player* player, Target const& t, WeaponAttackType type, float own)
    {
        return std::max(0.0f, own + (type == RANGED_ATTACK ? t.critRanged : t.critMelee) + SkillCrit(t.defense - int32(player->GetLevel()) * 5, t.player));
    }

    // The share of physical damage that gets through the target's armor.
    float ThroughArmor(Player* player, Target const& t, SpellInfo const* spell)
    {
        float armor = t.armor + player->GetTotalAuraModifierByMiscMask(SPELL_AURA_MOD_TARGET_RESISTANCE, SPELL_SCHOOL_MASK_NORMAL);
        if (spell)
            player->ApplySpellMod(spell->Id, SPELLMOD_IGNORE_ARMOR, armor);
        for (AuraEffect const* effect : player->GetAuraEffectsByType(SPELL_AURA_MOD_ABILITY_IGNORE_TARGET_RESIST))
            if ((effect->GetMiscValue() & SPELL_SCHOOL_MASK_NORMAL) && effect->IsAffectedOnSpell(spell))
                armor = std::floor(AddPct(armor, -effect->GetAmount()));
        return 1.0f - ArmorStops(ArmorAfterPenetration(armor, float(t.level), PenetrationAuras(player, spell) + player->GetRatingBonusValue(CR_ARMOR_PENETRATION)), player->GetLevel());
    }

    float ThroughResist(Player* player, Target const& t, SpellSchoolMask mask)
    {
        if (mask & SPELL_SCHOOL_MASK_NORMAL)
            return 1.0f;
        // Holy resistance exists for creatures only.
        if ((mask & SPELL_SCHOOL_MASK_HOLY) && t.player)
            return 1.0f;
        float const base = t.resist[GetFirstSchoolInMask(mask)] + player->GetTotalAuraModifierByMiscMask(SPELL_AURA_MOD_TARGET_RESISTANCE, mask) - player->GetSpellPenetrationItemMod();
        return 1.0f - AverageResist(std::max(base, 0.0f) + std::max(t.level - int32(player->GetLevel()), 0) * 5.0f, player->GetLevel());
    }

    float SpellMiss(Player* player, Target const& t, SpellInfo const* spell)
    {
        if (spell && (spell->HasAttribute(SPELL_ATTR3_ALWAYS_HIT) || spell->HasAttribute(SPELL_ATTR7_NO_ATTACK_MISS)))
            return 0.0f;
        float hit = 100.0f - SpellBaseMiss(t.level - int32(player->GetLevel()), sWorld->getRate(t.player ? RATE_MISS_CHANCE_MULTIPLIER_TARGET_PLAYER : RATE_MISS_CHANCE_MULTIPLIER_TARGET_CREATURE));
        if (spell)
        {
            int32 chance = int32(hit);
            player->ApplySpellMod(spell->Id, SPELLMOD_RESIST_MISS_CHANCE, chance);
            hit = float(chance) + player->GetTotalAuraModifierByMiscMask(SPELL_AURA_MOD_INCREASES_SPELL_PCT_TO_HIT, spell->GetSchoolMask());
        }
        return 100.0f - std::clamp(hit + t.spellHit + player->m_modSpellHitChance, 1.0f, 100.0f);
    }

    // What a swing's damage becomes with bonuses against this target, before armor and crits.
    float AgainstTarget(Player* player, Target const& t, float damage, WeaponAttackType type, SpellInfo const* spell, SpellSchoolMask mask)
    {
        if (damage <= 0.0f)
            return 0.0f;
        Unit* victim = t.unit ? t.unit : player;
        uint32 done = uint32(damage);
        // With no real target the player stands in for one, so that an ability's own modifiers count; a plain swing has none.
        if (t.unit || spell)
            done = player->MeleeDamageBonusDone(victim, done, type, spell, mask);
        if (t.unit)
            done = t.unit->MeleeDamageBonusTaken(player, done, type, spell, mask);
        return float(done);
    }

    float SwingCritFactor(Player* player, Target const& t, WeaponAttackType type)
    {
        float extra = 0.0f;
        if (type != RANGED_ATTACK)
            extra = (player->GetTotalAuraMultiplierByMiscMask(SPELL_AURA_MOD_CRIT_DAMAGE_BONUS, SPELL_SCHOOL_MASK_NORMAL) - 1.0f) * 100.0f;
        if (t.unit)
        {
            extra += t.unit->GetTotalAuraModifier(type == RANGED_ATTACK ? SPELL_AURA_MOD_ATTACKER_RANGED_CRIT_DAMAGE : SPELL_AURA_MOD_ATTACKER_MELEE_CRIT_DAMAGE);
            extra += player->GetTotalAuraModifierByMiscMask(SPELL_AURA_MOD_CRIT_PERCENT_VERSUS, t.unit->GetCreatureTypeMask());
        }
        return 2.0f * (1.0f + extra / 100.0f);
    }

    void HandleTarget(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        Target t;
        if (!ReadTarget(player, args, 2, t))
            return SendError(player, req, "none");
        std::vector<std::string> rows;
        auto add = [&rows](std::string const& key, std::initializer_list<double> values)
        {
            std::string row = key;
            for (double value : values)
                row += "," + Num(value);
            rows.push_back(row);
        };
        add("target", { double(t.level), t.armor, t.player ? 1.0 : 0.0, t.cut * 100.0 });

        // White swings: miss, dodge, parry, block, glancing, crit, hit, the average hit, seconds, on paper per second, per second.
        float const through = ThroughArmor(player, t, nullptr);
        struct Hand { WeaponAttackType type; char const* key; };
        for (Hand const& hand : { Hand{ BASE_ATTACK, "mh" }, Hand{ OFF_ATTACK, "oh" }, Hand{ RANGED_ATTACK, "rw" } })
        {
            if (hand.type != BASE_ATTACK && !HasWeapon(player, hand.type))
                continue;
            float least = 0.0f, most = 0.0f;
            WeaponRange(player, hand.type, false, true, least, most);
            float const paper = (least + most) / 2.0f;
            float const seconds = SwingSeconds(player, hand.type);
            Odds const o = PhysicalOdds(player, t, hand.type, true, nullptr);
            float const own = player->GetFloatValue(hand.type == BASE_ATTACK ? PLAYER_CRIT_PERCENTAGE : hand.type == OFF_ATTACK ? PLAYER_OFFHAND_CRIT_PERCENTAGE : PLAYER_RANGED_CRIT_PERCENTAGE);
            float const crit = PhysicalCrit(player, t, hand.type, own);
            float const factor = SwingCritFactor(player, t, hand.type);
            // Wands do magic damage: armor does not stop it.
            Item* weapon = player->GetWeaponForAttack(hand.type, true);
            uint32 const school = weapon ? weapon->GetTemplate()->Damage[0].DamageType : uint32(SPELL_SCHOOL_NORMAL);
            float const passes = school == SPELL_SCHOOL_NORMAL ? through : ThroughResist(player, t, SpellSchoolMask(1 << school));
            float const lands = AgainstTarget(player, t, paper, hand.type, nullptr, SPELL_SCHOOL_MASK_NORMAL) * passes;
            Swing s;
            double average = 0.0;
            if (hand.type == RANGED_ATTACK)
            {
                // A shot is an ability to the core: it lands or not first, then it crits or not, and it never glances.
                s.miss = o.miss;
                s.crit = (100.0f - o.miss) * std::min(crit, 100.0f) / 100.0f;
                s.hit = 100.0f - s.miss - s.crit;
            }
            else
            {
                float const glance = !t.player && !t.pet && int32(player->GetLevel()) <= t.level ? Glancing(t.defense - std::min<int32>(player->GetWeaponSkillValue(hand.type, t.unit), player->GetLevel() * 5)) : 0.0f;
                s = RollSwing(o.miss, o.dodge, o.parry, o.block, glance, crit);
            }
            average = s.hit / 100.0 * lands + s.crit / 100.0 * lands * factor * (1.0f - t.critCut) + s.glance / 100.0 * lands * GlancingKept(t.level - int32(player->GetLevel())) + s.block / 100.0 * std::max(0.0f, lands - t.blockValue);
            average *= 1.0f - t.cut;
            add(hand.key, { s.miss, s.dodge, s.parry, s.block, s.glance, s.crit, s.hit, paper, seconds, paper / seconds, average / seconds, (1.0f - passes) * 100.0f });
        }

        // Caps: have, need, and what is missing in rating (an estimate against the character's own rating worth).
        auto rating = [player](CombatRating cr, double percent) { double const worth = player->GetRatingMultiplier(cr); return worth > 0.0 ? percent / worth : 0.0; };
        auto cap = [&](char const* key, double have, double need, CombatRating cr, double perPoint) { add(key, { have, need, rating(cr, (need - have) / perPoint) }); };
        int32 const skill = player->GetWeaponSkillValue(BASE_ATTACK, t.unit);
        float const baseMiss = t.missMelee + SkillMiss(skill - t.level * 5, t.player);
        cap("capMelee", player->m_modMeleeHitChance, baseMiss, CR_HIT_MELEE, 1.0);
        if (player->HasOffhandWeaponForAttack())
            cap("capDual", player->m_modMeleeHitChance, baseMiss + 19.0f, CR_HIT_MELEE, 1.0);
        if (HasWeapon(player, RANGED_ATTACK))
            cap("capRanged", player->m_modRangedHitChance, t.missRanged + SkillMiss(player->GetWeaponSkillValue(RANGED_ATTACK, t.unit) - t.level * 5, t.player), CR_HIT_RANGED, 1.0);
        cap("capSpell", player->m_modSpellHitChance, std::max(0.0f, SpellBaseMiss(t.level - int32(player->GetLevel()), sWorld->getRate(t.player ? RATE_MISS_CHANCE_MULTIPLIER_TARGET_PLAYER : RATE_MISS_CHANCE_MULTIPLIER_TARGET_CREATURE)) - t.spellHit), CR_HIT_SPELL, 1.0);
        float const skillBonus = (skill - t.level * 5) * 0.04f;
        float const expertise = player->GetExpertiseDodgeOrParryReduction(BASE_ATTACK) * 4.0f;
        // Expertise counts in whole points.
        if (!(t.behind && t.player))
            cap("capDodge", expertise, std::ceil(std::max(0.0f, t.dodge - skillBonus) * 4.0f - 0.001f), CR_EXPERTISE, 1.0);
        if (!t.behind)
            cap("capParry", expertise, std::ceil(std::max(0.0f, t.parry - skillBonus) * 4.0f - 0.001f), CR_EXPERTISE, 1.0);
        cap("capArp", PenetrationAuras(player, nullptr) + player->GetRatingBonusValue(CR_ARMOR_PENETRATION), 100.0, CR_ARMOR_PENETRATION, 1.0);
        if (!t.player)
        {
            // The defense at which a creature of this level (5% to crit) cannot crit the character, its other protection counted.
            float const taken = player->GetTotalAuraModifier(SPELL_AURA_MOD_ATTACKER_MELEE_CRIT_CHANCE) + player->GetTotalAuraModifier(SPELL_AURA_MOD_ATTACKER_SPELL_AND_WEAPON_CRIT_CHANCE) - player->GetMeleeCritChanceReduction();
            double const need = t.level * 5 + std::max(0.0f, 5.0f + taken) / 0.04;
            cap("capDefense", player->GetDefenseSkillValue(), std::ceil(need - 0.001), CR_DEFENSE_SKILL, 1.0);
        }

        // Spells of no school in particular: the miss, the best school's crit, what resistance stops, and what 100 damage comes to.
        uint8 best = SPELL_SCHOOL_HOLY;
        for (uint8 i = SPELL_SCHOOL_HOLY; i < MAX_SPELL_SCHOOL; ++i)
            if (player->GetFloatValue(static_cast<uint16>(PLAYER_SPELL_CRIT_PERCENTAGE1) + i) > player->GetFloatValue(static_cast<uint16>(PLAYER_SPELL_CRIT_PERCENTAGE1) + best))
                best = i;
        float const spellMiss = SpellMiss(player, t, nullptr);
        float const spellCrit = std::max(0.0f, player->GetFloatValue(static_cast<uint16>(PLAYER_SPELL_CRIT_PERCENTAGE1) + best) + t.critSpell + (t.player ? 0.0f : LevelSpellCrit(t.level - int32(player->GetLevel()))));
        float worst = 1.0f;
        for (uint8 i = SPELL_SCHOOL_FIRE; i < MAX_SPELL_SCHOOL; ++i)
            worst = std::min(worst, ThroughResist(player, t, SpellSchoolMask(1 << i)));
        float const spellFactor = 1.5f * player->GetTotalAuraMultiplierByMiscMask(SPELL_AURA_MOD_CRIT_DAMAGE_BONUS, 1 << best);
        add("spell", { spellMiss, spellCrit, (1.0f - worst) * 100.0f, (1.0f - spellMiss / 100.0f) * worst * WithCrit(100.0f, spellCrit, spellFactor, t.critCut, t.cut), spellFactor });

        // Effective health: how much damage of a school it takes to kill the character. Resilience counts against players.
        double const health = player->GetMaxHealth();
        float const own = t.player ? 1.0f - std::min(player->GetMeleeCritChanceReduction() * 2.0f, 100.0f) / 100.0f : 1.0f;
        for (uint8 i = 0; i < MAX_SPELL_SCHOOL; ++i)
        {
            double takes = player->GetTotalAuraMultiplierByMiscMask(SPELL_AURA_MOD_DAMAGE_PERCENT_TAKEN, 1 << i) * own;
            float const stopped = i ? AverageResist(float(player->GetResistance(SpellSchools(i))), float(t.level)) : ArmorStops(float(player->GetArmor()), float(t.level));
            if (i == 0)
                takes *= player->GetTotalAuraMultiplier(SPELL_AURA_MOD_MELEE_DAMAGE_TAKEN_PCT);
            takes *= 1.0f - stopped;
            add(std::string("ehp_") + SCHOOL_KEY[i], { takes > 0.0001 ? health / takes : 0.0, stopped * 100.0f });
        }
        // Avoiding an attack from the front: the miss, dodge, parry, and block of an attacker of this level.
        int32 const worse = t.level * 5 - int32(player->GetLevel()) * 5;
        float const slip = worse * 0.04f;
        add("avoid", { std::max(0.0f, player->GetUnitMissChance(BASE_ATTACK) - slip), std::max(0.0f, player->GetUnitDodgeChance() - slip), std::max(0.0f, player->GetUnitParryChance() - slip), std::max(0.0f, player->GetUnitBlockChance() - slip) });
        Answer(player, "CSTD", req, "", rows);
    }

    // ---- one ability ---------------------------------------------------------------------------

    enum Notes : uint32
    {
        NOTE_COMBO    = 0x01, // worked out with 5 combo points
        NOTE_SCRIPT   = 0x02, // the game gives it special rules that may be missing here
        NOTE_RAGE     = 0x04, // worked out with 30 rage
        NOTE_SWING    = 0x08, // takes the place of the next white swing
        NOTE_CHANNEL  = 0x10,
        NOTE_DISEASE  = 0x20, // does more on a target with the caster's diseases
        NOTE_POISON   = 0x40, // worked out with 5 doses of Deadly Poison
    };

    struct Work
    {
        double direct = 0.0;       // on the target, averaged over misses and crits
        double overTime = 0.0;
        double paperDirect = 0.0;  // before anything of the target
        double paperOverTime = 0.0;
        double miss = 0.0;         // of the ability itself: missed, dodged, or parried
        double crit = 0.0;
        double stopped = 0.0;      // the share armor or resistance stops
        bool rolled = false;       // the three above are filled in
        bool area = false;
        bool sharesDirect = false; // past 10 enemies the damage is split
        bool sharesOver = false;
        uint32 most = 1;           // enemies it can hit; 0 any number
        double chain = 1.0;        // what each further enemy of a chain takes of the one before
        uint32 duration = 0;       // of the over time part, ms
        uint32 notes = 0;
    };

    // A spell's effect value without its dice, with 5 combo points for a finisher.
    double AverageValue(Player* player, SpellInfo const* spell, uint8 index, int32 const* base = nullptr)
    {
        SpellEffectInfo const& effect = spell->Effects[index];
        double value = base ? *base : effect.BasePoints;
        if (!base)
        {
            if (effect.RealPointsPerLevel != 0.0f)
            {
                int32 level = player->GetLevel();
                if (spell->MaxLevel > 0 && level > int32(spell->MaxLevel))
                    level = spell->MaxLevel;
                else if (level < int32(spell->BaseLevel))
                    level = spell->BaseLevel;
                value += int32((level - int32(std::max(spell->BaseLevel, spell->SpellLevel))) * effect.RealPointsPerLevel);
            }
            value += effect.DieSides > 1 ? (1 + effect.DieSides) / 2.0 : effect.DieSides;
        }
        if (spell->NeedsComboPoints())
            value += effect.PointsPerComboPoint * WEAPON_COMBO;
        return player->ApplyEffectModifiers(spell, index, float(value));
    }

    // Damage the core adds to a school damage effect by class (Spell::EffectSchoolDMG and the class scripts).
    double ExtraDamage(Player* player, SpellInfo const* spell, uint8 index, double damage, uint32& notes)
    {
        flag96 const& flags = spell->SpellFamilyFlags;
        double const ap = player->GetTotalAttackPowerValue(BASE_ATTACK);
        float const level = float(player->GetLevel());
        switch (spell->SpellFamilyName)
        {
            case SPELLFAMILY_WARRIOR:
                if ((flags[1] & 0x200) && spell->GetCategory() == 1209) // Shield Slam
                {
                    float const limit = player->HasAura(2565) ? 2.0f : 1.0f;
                    return damage + player->ApplyEffectModifiers(spell, index, float(static_cast<Unit*>(player)->GetShieldBlockValue(uint32(level * 24.5f * limit), uint32(level * 34.5f * limit))));
                }
                if ((flags[1] & 0x100) || spell->GetFirstRankSpell()->Id == 23881) // Victory Rush, Bloodthirst
                    return damage * ap / 100.0;
                if (spell->Id == 46968) // Shockwave
                    return damage + ap * AverageValue(player, spell, EFFECT_2) / 100.0;
                if (spell->GetFirstRankSpell()->Id == 12809) // Concussion Blow
                    return ap * AverageValue(player, spell, EFFECT_2) / 100.0;
                break;
            case SPELLFAMILY_DRUID:
                if ((flags[0] & 0x00800000) && spell->SpellVisual[0] == 6587) // Ferocious Bite, no extra energy
                    return damage + WEAPON_COMBO * ap * 0.07;
                break;
            case SPELLFAMILY_ROGUE:
                if (flags[1] & 0x8) // Envenom
                {
                    notes |= NOTE_POISON;
                    return damage * WEAPON_COMBO + ap * 0.09 * WEAPON_COMBO + (player->HasAura(37169) ? WEAPON_COMBO * 40 : 0);
                }
                if (flags[0] & 0x20000) // Eviscerate
                    return damage + ap * 0.07 * WEAPON_COMBO + (player->HasAura(37169) ? WEAPON_COMBO * 40 : 0);
                break;
            case SPELLFAMILY_HUNTER:
                if (flags[1] & 0x1) // Steady Shot
                {
                    float least = 0.0f, most = 0.0f;
                    for (uint8 i = 0; i < MAX_ITEM_PROTO_DAMAGES; ++i)
                    {
                        least += player->GetWeaponDamageRange(RANGED_ATTACK, MINDAMAGE, i);
                        most += player->GetWeaponDamageRange(RANGED_ATTACK, MAXDAMAGE, i);
                    }
                    return damage + (least + most) / 2.0 + player->GetAmmoDPS() * player->GetAttackTime(RANGED_ATTACK) * 0.001;
                }
                break;
            case SPELLFAMILY_PALADIN:
                if (flags[1] & 0x40000) // Hammer of the Righteous
                {
                    float least = 0.0f, most = 0.0f;
                    WeaponRange(player, BASE_ATTACK, false, false, least, most);
                    return damage + AverageValue(player, spell, EFFECT_2) * (least + most) / 2.0 * 1000.0 / std::max(1u, player->GetAttackTime(BASE_ATTACK));
                }
                if (flags[1] & 0x100000) // Shield of Righteousness
                    return damage + (static_cast<Unit*>(player)->GetShieldBlockValue(uint32(level * 29.5f), uint32(level * 34.5f)) + (player->GetAuraEffect(64882, EFFECT_0) ? 225 : 0)) * AverageValue(player, spell, EFFECT_1) / 100.0;
                break;
            case SPELLFAMILY_DEATHKNIGHT:
                if (flags[0] & 0x00040000) // Blood Boil
                    notes |= NOTE_DISEASE;
                break;
            default:
                break;
        }
        return damage;
    }

    // What the class scripts add to one tick (spell_warr_rend, spell_dru_rip, spell_rog_rupture).
    double ExtraTick(Player* player, SpellInfo const* spell, uint8 index)
    {
        double const ap = player->GetTotalAttackPowerValue(BASE_ATTACK);
        switch (spell->GetFirstRankSpell()->Id)
        {
            case 772: // Rend
            {
                float least = 0.0f, most = 0.0f;
                for (uint8 i = 0; i < MAX_ITEM_PROTO_DAMAGES; ++i)
                {
                    least += player->GetWeaponDamageRange(BASE_ATTACK, MINDAMAGE, i);
                    most += player->GetWeaponDamageRange(BASE_ATTACK, MAXDAMAGE, i);
                }
                return player->ApplyEffectModifiers(spell, index, float(((least + most) / 2.0 + ap * player->GetAttackTime(BASE_ATTACK) / 14000.0) * 0.2));
            }
            case 1079: // Rip
                return ap * WEAPON_COMBO / 100.0;
            case 1943: // Rupture
                return ap * 0.0375;
            default:
                return 0.0;
        }
    }

    // The percent a weapon ability does beyond its own (Spell::EffectWeaponDmg), and its flat extra damage. unit: the real target, or nullptr.
    float WeaponPercent(Player* player, SpellInfo const* spell, WeaponAttackType type, Unit* unit, double& flat, bool& normalized, uint32& notes)
    {
        flag96 const& flags = spell->SpellFamilyFlags;
        float percent = 100.0f;
        switch (spell->SpellFamilyName)
        {
            case SPELLFAMILY_ROGUE:
                if ((flags[1] & 0x40000) || (flags[0] & 0x6000000)) // Fan of Knives, Hemorrhage, Ghostly Strike
                {
                    if (Item* weapon = player->GetWeaponForAttack(type, true))
                        if (weapon->GetTemplate()->SubClass == ITEM_SUBCLASS_WEAPON_DAGGER)
                            AddPct(percent, 50.0f);
                }
                else if (flags[1] & 0x6) // Mutilate
                {
                    if (unit && unit->HasAuraState(AURA_STATE_DEADLY_POISON, spell, player))
                        AddPct(percent, 20.0f);
                    else
                        notes |= NOTE_SCRIPT;
                }
                break;
            case SPELLFAMILY_PALADIN:
                if (spell->Id == 53385) // Divine Storm
                    normalized = true;
                break;
            case SPELLFAMILY_SHAMAN:
                if (player->GetAuraEffect(SPELL_AURA_DUMMY, SPELLFAMILY_SHAMAN, 688, EFFECT_0))
                    AddPct(percent, 25.0f);
                break;
            case SPELLFAMILY_HUNTER:
                if (flags[1] & 0x800000) // Kill Shot
                    flat += player->GetTotalAttackPowerValue(RANGED_ATTACK) * 0.4;
                break;
            case SPELLFAMILY_DEATHKNIGHT:
                if (flags[0] & 0x1) // Plague Strike
                {
                    if (AuraEffect const* glyph = player->GetAuraEffect(58657, EFFECT_0))
                        AddPct(percent, glyph->GetAmount());
                }
                else if (flags[0] & 0x10) // Death Strike
                {
                    if (AuraEffect const* glyph = player->GetAuraEffect(59336, EFFECT_0))
                        AddPct(percent, float(std::min<int32>(player->GetPower(POWER_RUNIC_POWER), glyph->GetSpellInfo()->Effects[EFFECT_1].BasePoints + 1)));
                }
                else if ((flags[0] & 0x1400000) || (flags[1] & 0x20000)) // Blood Strike, Heart Strike, Obliterate
                {
                    float each = float(AverageValue(player, spell, EFFECT_2));
                    if (AuraEffect const* set = player->GetAuraEffectDummy(64736))
                        AddPct(each, set->GetAmount());
                    if (!(flags[0] & 0x1000000))
                        each /= 2.0f;
                    if (unit)
                        AddPct(percent, each * unit->GetDiseasesByCaster(player->GetGUID()));
                    notes |= NOTE_DISEASE;
                }
                else if (flags[1] & 0x20000000) // Rune Strike
                    flat += player->GetTotalAttackPowerValue(BASE_ATTACK) * 0.15;
                break;
            default:
                break;
        }
        return percent;
    }

    bool IsWeaponEffect(uint32 effect)
    {
        return effect == SPELL_EFFECT_WEAPON_DAMAGE || effect == SPELL_EFFECT_WEAPON_DAMAGE_NOSCHOOL || effect == SPELL_EFFECT_NORMALIZED_WEAPON_DMG || effect == SPELL_EFFECT_WEAPON_PERCENT_DAMAGE;
    }

    WeaponAttackType AttackOf(SpellInfo const* spell)
    {
        if (spell->HasAttribute(SPELL_ATTR3_REQUIRES_OFF_HAND_WEAPON))
            return OFF_ATTACK;
        return spell->IsRangedWeaponSpell() ? RANGED_ATTACK : BASE_ATTACK;
    }

    // Tells the page which enemies an effect reaches.
    void Reach(SpellInfo const* spell, SpellEffectInfo const& effect, bool direct, Work& work)
    {
        bool const area = effect.IsTargetingArea() || effect.IsAreaAuraEffect() || effect.Effect == SPELL_EFFECT_PERSISTENT_AREA_AURA;
        if (area)
        {
            work.area = true;
            work.most = spell->MaxAffectedTargets;
            work.sharesDirect = work.sharesDirect || direct;
        }
        else if (effect.ChainTarget > 1 && !work.area)
        {
            work.most = std::max(work.most, effect.ChainTarget);
            work.chain = effect.DamageMultiplier > 0.0f ? effect.DamageMultiplier : 1.0;
        }
    }

    struct Hit
    {
        float lands = 100.0f; // chance
        float crit = 0.0f;
        float factor = 2.0f;
        float passes = 1.0f;  // the share armor or resistance lets through
    };

    Hit HitOf(Player* player, SpellInfo const* spell, Target const& t, bool healing, Work& work)
    {
        Hit h;
        SpellSchoolMask const mask = spell->GetSchoolMask();
        WeaponAttackType const type = AttackOf(spell);
        bool const physicalRules = spell->DmgClass == SPELL_DAMAGE_CLASS_MELEE || spell->DmgClass == SPELL_DAMAGE_CLASS_RANGED;
        float const own = player->SpellDoneCritChance(nullptr, spell, mask, type, false);
        if (healing)
        {
            h.crit = std::max(0.0f, own);
            h.factor = Unit::SpellCriticalHealingBonus(player, spell, 10000, player) / 10000.0f;
        }
        else
        {
            if (physicalRules)
            {
                Odds const o = PhysicalOdds(player, t, type, false, spell);
                h.lands = std::max(0.0f, 100.0f - o.miss - o.dodge - o.parry);
            }
            else
                h.lands = 100.0f - SpellMiss(player, t, spell);
            if (t.unit)
                h.crit = std::max(0.0f, t.unit->SpellTakenCritChance(player, spell, mask, own, type, false));
            else if (own > 0.0f && physicalRules)
                h.crit = PhysicalCrit(player, t, type, own);
            else if (own > 0.0f)
                h.crit = std::max(0.0f, own + t.critSpell + (t.player ? 0.0f : LevelSpellCrit(t.level - int32(player->GetLevel()))));
            h.factor = Unit::SpellCriticalDamageBonus(player, spell, 10000, t.unit) / 10000.0f;
            h.passes = Unit::IsDamageReducedByArmor(mask, spell) ? ThroughArmor(player, t, spell) : ThroughResist(player, t, mask);
        }
        h.crit = std::min(h.crit, 100.0f);
        if (!work.rolled)
        {
            work.rolled = true;
            work.miss = 100.0f - h.lands;
            work.crit = h.crit;
            work.stopped = (1.0f - h.passes) * 100.0f;
        }
        return h;
    }

    // How long an over time effect runs, haste and combo points counted.
    int32 DurationOf(Player* player, SpellInfo const* spell)
    {
        int32 duration = spell->NeedsComboPoints() ? spell->GetMaxDuration() : spell->GetDuration();
        if (duration > 0)
            player->ApplySpellMod(spell->Id, SPELLMOD_DURATION, duration);
        return std::max(duration, 0);
    }

    void Evaluate(Player* player, SpellInfo const* spell, Target const& t, bool healing, Work& work, uint8 depth, int32 const* base = nullptr);

    // The spells the class scripts cast in place of, or on top of, this one. False: the spell has nothing of its own to work out.
    bool Follow(Player* player, SpellInfo const* spell, Target const& t, bool healing, Work& work, uint8 depth)
    {
        auto cast = [&](uint32 id, int32 const* base = nullptr)
        {
            if (SpellInfo const* other = sSpellMgr->GetSpellInfo(id))
                Evaluate(player, other, t, healing, work, depth + 1, base);
        };
        uint32 const first = spell->GetFirstRankSpell()->Id;
        uint8 const rank = spell->GetRank();
        switch (first)
        {
            case 47541: // Death Coil
            {
                double value = AverageValue(player, spell, EFFECT_0);
                if (!healing)
                    if (AuraEffect const* sigil = player->GetAuraEffect(64962, EFFECT_1))
                        value += sigil->GetBaseAmount();
                int32 const amount = int32(value * (healing ? 1.5 : 1.0));
                cast(healing ? 47633 : 47632, &amount);
                return false;
            }
            case 20473: // Holy Shock
                cast(sSpellMgr->GetSpellWithRank(healing ? 25914 : 25912, rank, true));
                return false;
            case 47540: // Penance
                cast(sSpellMgr->GetSpellWithRank(healing ? 47757 : 47758, rank, true));
                return false;
            case 1535: // Fire Nova
                if (!healing)
                    cast(sSpellMgr->GetSpellWithRank(8349, rank, true));
                return false;
            case 1464: // Slam
                if (!healing)
                {
                    int32 const amount = int32(AverageValue(player, spell, EFFECT_0));
                    cast(50783, &amount);
                }
                return false;
            case 5308: // Execute, with 30 rage in all
                if (!healing)
                {
                    work.notes |= NOTE_RAGE;
                    int32 rage = std::max(0, 300 - spell->CalcPowerCost(player, SpellSchoolMask(spell->SchoolMask)));
                    if (AuraEffect const* glyph = player->GetAuraEffect(58367, EFFECT_0))
                        rage += glyph->GetAmount() * 10;
                    int32 const amount = int32(AverageValue(player, spell, EFFECT_0) + rage * spell->Effects[EFFECT_0].DamageMultiplier + player->GetTotalAttackPowerValue(BASE_ATTACK) * 0.2f);
                    cast(20647, &amount);
                }
                return false;
            case 20271: // the three Judgements: what they do comes from the seal
            case 53407:
            case 53408:
                if (!healing)
                {
                    uint32 id = 54158;
                    for (AuraEffect const* effect : player->GetAuraEffectsByType(SPELL_AURA_DUMMY))
                        if (effect->GetSpellInfo()->GetSpellSpecific() == SPELL_SPECIFIC_SEAL && effect->GetEffIndex() == EFFECT_2 && sSpellMgr->GetSpellInfo(effect->GetAmount()))
                        {
                            id = effect->GetAmount();
                            break;
                        }
                    cast(id);
                }
                return false;
            case 47897: // Shadowflame
                if (!healing)
                    cast(spell->Id == 47897 ? 47960 : 61291);
                break;
            case 44457: // Living Bomb: the explosion at its end
                if (!healing)
                    cast(uint32(AverageValue(player, spell, EFFECT_1)));
                break;
            case 33763: // Lifebloom: the bloom at its end
                if (healing)
                {
                    int32 const amount = int32(AverageValue(player, spell, EFFECT_1));
                    cast(33778, &amount);
                }
                break;
            default:
                break;
        }
        return true;
    }

    // Adds what a spell does. base: the first effect's value when a script sets it.
    void Evaluate(Player* player, SpellInfo const* spell, Target const& t, bool healing, Work& work, uint8 depth, int32 const* base)
    {
        if (depth > 2)
            return;
        Unit* victim = t.unit && !healing ? t.unit : player;
        if (spell->NeedsComboPoints())
            work.notes |= NOTE_COMBO;

        // The channel or persistent area whose ticks cast another spell sets the reach of what it casts.
        bool weapon = false;
        for (uint8 i = 0; i < MAX_SPELL_EFFECTS; ++i)
        {
            SpellEffectInfo const& effect = spell->Effects[i];
            int32 const* value = i == EFFECT_0 ? base : nullptr;
            if (!healing && IsWeaponEffect(effect.Effect))
            {
                weapon = true;
                Reach(spell, effect, true, work);
            }
            else if (!healing && (effect.Effect == SPELL_EFFECT_SCHOOL_DAMAGE || effect.Effect == SPELL_EFFECT_HEALTH_LEECH))
            {
                double damage = ExtraDamage(player, spell, i, AverageValue(player, spell, i, value), work.notes);
                damage = player->SpellDamageBonusDone(victim, spell, uint32(std::max(0.0, damage)), SPELL_DIRECT_DAMAGE, i);
                double const paper = damage;
                if (t.unit)
                    damage = t.unit->SpellDamageBonusTaken(player, spell, uint32(damage), SPELL_DIRECT_DAMAGE);
                Hit const h = HitOf(player, spell, t, false, work);
                work.paperDirect += paper;
                work.direct += h.lands / 100.0 * h.passes * WithCrit(float(damage), h.crit, h.factor, t.critCut, t.cut);
                Reach(spell, effect, true, work);
            }
            else if (healing && effect.Effect == SPELL_EFFECT_HEAL)
            {
                double const heal = player->SpellHealingBonusDone(player, spell, uint32(std::max(0.0, AverageValue(player, spell, i, value))), HEAL, i);
                Hit const h = HitOf(player, spell, t, true, work);
                work.paperDirect += heal;
                work.direct += WithCrit(float(heal), h.crit, h.factor, 0.0f, 0.0f);
                Reach(spell, effect, false, work);
            }
            else if (effect.Effect == SPELL_EFFECT_TRIGGER_SPELL || effect.Effect == SPELL_EFFECT_TRIGGER_MISSILE)
            {
                SpellInfo const* other = sSpellMgr->GetSpellInfo(effect.TriggerSpell);
                if (other && other->Id != spell->Id)
                    Evaluate(player, other, t, healing, work, depth + 1);
            }
            else if (effect.IsAura() && effect.Amplitude > 0)
            {
                int32 const duration = DurationOf(player, spell);
                uint32 const ticks = duration > 0 ? duration / effect.Amplitude : 0;
                if (!ticks)
                    continue;
                bool const damages = effect.ApplyAuraName == SPELL_AURA_PERIODIC_DAMAGE || effect.ApplyAuraName == SPELL_AURA_PERIODIC_LEECH;
                bool const heals = effect.ApplyAuraName == SPELL_AURA_PERIODIC_HEAL;
                // Death and Decay ticks through a script that casts 52212 with the tick's own amount.
                bool const decay = spell->GetFirstRankSpell()->Id == 43265 && i == EFFECT_0;
                if (decay && !healing)
                {
                    int32 const amount = int32(AverageValue(player, spell, i));
                    if (SpellInfo const* tick = sSpellMgr->GetSpellInfo(52212))
                    {
                        Work each;
                        Evaluate(player, tick, t, false, each, depth + 1, &amount);
                        work.overTime += each.direct * ticks;
                        work.paperOverTime += each.paperDirect * ticks;
                        work.miss = each.miss;
                        work.crit = each.crit;
                        work.stopped = each.stopped;
                        work.rolled = true;
                    }
                    work.area = true;
                    work.most = 0;
                    work.sharesOver = true;
                    work.duration = std::max<uint32>(work.duration, duration);
                }
                else if (effect.ApplyAuraName == SPELL_AURA_PERIODIC_TRIGGER_SPELL)
                {
                    SpellInfo const* other = sSpellMgr->GetSpellInfo(effect.TriggerSpell);
                    if (!other || other->Id == spell->Id)
                        continue;
                    Work each;
                    Evaluate(player, other, t, healing, each, depth + 1);
                    if (each.paperDirect <= 0.0 && each.paperOverTime <= 0.0)
                        continue;
                    work.overTime += (each.direct + each.overTime) * ticks;
                    work.paperOverTime += (each.paperDirect + each.paperOverTime) * ticks;
                    if (!work.rolled)
                    {
                        work.miss = each.miss;
                        work.crit = each.crit;
                        work.stopped = each.stopped;
                        work.rolled = true;
                    }
                    if (each.area)
                    {
                        work.area = true;
                        work.most = each.most;
                        work.sharesOver = work.sharesOver || each.sharesDirect;
                    }
                    work.notes |= each.notes;
                    work.duration = std::max<uint32>(work.duration, duration);
                }
                else if ((damages && !healing) || (heals && healing))
                {
                    double tick = AverageValue(player, spell, i, value);
                    if (damages)
                        tick += ExtraTick(player, spell, i);
                    tick = damages ? player->SpellDamageBonusDone(victim, spell, uint32(std::max(0.0, tick)), DOT, i) : player->SpellHealingBonusDone(player, spell, uint32(std::max(0.0, tick)), DOT, i);
                    double const paper = tick;
                    if (damages && t.unit)
                        tick = t.unit->SpellDamageBonusTaken(player, spell, uint32(tick), DOT);
                    Hit h = HitOf(player, spell, t, healing, work);
                    // Ticks crit only when an aura says so, and Rupture.
                    bool crits = spell->SpellFamilyName == SPELLFAMILY_ROGUE && (spell->SpellFamilyFlags[0] & 0x100000);
                    for (AuraEffect const* aura : player->GetAuraEffectsByType(SPELL_AURA_ABILITY_PERIODIC_CRIT))
                        crits = crits || aura->IsAffectedOnSpell(spell);
                    float chance = 0.0f;
                    if (crits)
                    {
                        chance = player->SpellDoneCritChance(nullptr, spell, spell->GetSchoolMask(), spell->DmgClass == SPELL_DAMAGE_CLASS_RANGED ? RANGED_ATTACK : BASE_ATTACK, true);
                        if (!healing && t.unit)
                            chance = t.unit->SpellTakenCritChance(player, spell, spell->GetSchoolMask(), chance, BASE_ATTACK, true);
                        else if (!healing && (spell->DmgClass == SPELL_DAMAGE_CLASS_MELEE || spell->DmgClass == SPELL_DAMAGE_CLASS_RANGED))
                            chance = PhysicalCrit(player, t, BASE_ATTACK, chance);
                        else if (!healing)
                            chance += t.critSpell + (t.player ? 0.0f : LevelSpellCrit(t.level - int32(player->GetLevel())));
                    }
                    work.paperOverTime += paper * ticks;
                    work.overTime += (healing ? 1.0 : h.lands / 100.0 * h.passes) * WithCrit(float(tick), chance, h.factor, healing ? 0.0f : t.critCut, healing ? 0.0f : t.cut) * ticks;
                    Reach(spell, effect, false, work);
                    work.duration = std::max<uint32>(work.duration, duration);
                }
            }
        }

        if (weapon)
        {
            WeaponAttackType const type = AttackOf(spell);
            if (type == BASE_ATTACK || HasWeapon(player, type))
            {
                double fixed = 0.0, flat = 0.0;
                float weaponPercent = 100.0f;
                bool normalized = false;
                float const percent = WeaponPercent(player, spell, type, t.unit, flat, normalized, work.notes);
                for (uint8 i = 0; i < MAX_SPELL_EFFECTS; ++i)
                {
                    uint32 const effect = spell->Effects[i].Effect;
                    if (!IsWeaponEffect(effect))
                        continue;
                    double const value = AverageValue(player, spell, i, i == EFFECT_0 ? base : nullptr);
                    if (effect == SPELL_EFFECT_WEAPON_PERCENT_DAMAGE)
                        weaponPercent *= float(value / 100.0);
                    else
                        fixed += value;
                    normalized = normalized || effect == SPELL_EFFECT_NORMALIZED_WEAPON_DMG;
                }
                SpellSchoolMask const mask = spell->GetSchoolMask();
                bool const physical = (mask & SPELL_SCHOOL_MASK_NORMAL) != 0;
                float total = 1.0f;
                if (physical)
                    total = player->GetPctModifierValue(type == BASE_ATTACK ? UNIT_MOD_DAMAGE_MAINHAND : type == OFF_ATTACK ? UNIT_MOD_DAMAGE_OFFHAND : UNIT_MOD_DAMAGE_RANGED, TOTAL_PCT);
                else if (type == OFF_ATTACK)
                    total = 0.5f * player->GetTotalAuraMultiplier(SPELL_AURA_MOD_OFFHAND_DAMAGE_PCT);
                if (type == OFF_ATTACK && spell->SpellFamilyName == SPELLFAMILY_DEATHKNIGHT)
                    fixed *= 2.0;
                float least = 0.0f, most = 0.0f;
                WeaponRange(player, type, normalized, physical, least, most);
                double damage = ((least + most) / 2.0 + (fixed + flat) * total) * weaponPercent / 100.0 * percent / 100.0;
                double const paper = player->MeleeDamageBonusDone(player, uint32(std::max(0.0, damage)), type, spell, mask);
                damage = AgainstTarget(player, t, float(damage), type, spell, mask);
                Hit const h = HitOf(player, spell, t, false, work);
                work.paperDirect += paper;
                work.direct += h.lands / 100.0 * h.passes * WithCrit(float(damage), h.crit, h.factor, t.critCut, t.cut);
            }
        }
    }

    // Everything one cast does.
    Work WorkOut(Player* player, SpellInfo const* spell, Target const& t, bool healing)
    {
        // Asking the core for modifiers while a spell is being cast would count as that spell using them up.
        struct Hold
        {
            Player* player;
            Spell* spell;
            explicit Hold(Player* p) : player(p), spell(p->m_spellModTakingSpell) { p->m_spellModTakingSpell = nullptr; }
            ~Hold() { player->m_spellModTakingSpell = spell; }
        } const hold(player);
        Work work;
        if (Follow(player, spell, t, healing, work, 0))
            Evaluate(player, spell, t, healing, work, 0);
        if (spell->IsChanneled())
            work.notes |= NOTE_CHANNEL;
        if (spell->HasAttribute(SPELL_ATTR0_ON_NEXT_SWING) || spell->HasAttribute(SPELL_ATTR0_ON_NEXT_SWING_NO_DAMAGE))
            work.notes |= NOTE_SWING;
        SpellScriptsBounds const scripts = sObjectMgr->GetSpellScriptsBounds(spell->Id);
        if (scripts.first != scripts.second)
            work.notes |= NOTE_SCRIPT;
        return work;
    }

    // The abilities whose damage the scripts work out in ways this file does not repeat: Starfall, Killing Spree, Seed of Corruption, Corpse Explosion.
    bool CannotWorkOut(SpellInfo const* spell)
    {
        switch (spell->GetFirstRankSpell()->Id)
        {
            case 48505:
            case 51690:
            case 27243:
            case 49158:
                return true;
            default:
                return false;
        }
    }

    bool Offered(Player* player, uint32 id, SpellInfo const* spell)
    {
        if (!spell || spell->IsPassive() || !player->HasActiveSpell(id) || spell->HasAttribute(SPELL_ATTR0_DO_NOT_DISPLAY) || spell->HasAttribute(SPELL_ATTR0_IS_TRADESKILL))
            return false;
        // Attack, Auto Shot, and Shoot are the white swings.
        if (id == 6603 || id == 75 || id == 5019)
            return false;
        // Only the highest rank the character knows.
        for (uint32 next = sSpellMgr->GetNextSpellInChain(id); next; next = sSpellMgr->GetNextSpellInChain(next))
            if (player->HasActiveSpell(next))
                return false;
        return true;
    }

    bool UsesWeapon(SpellInfo const* spell)
    {
        return spell->DmgClass == SPELL_DAMAGE_CLASS_MELEE || spell->DmgClass == SPELL_DAMAGE_CLASS_RANGED;
    }

    void HandleList(Player* player, std::string const& req)
    {
        Target t;
        t.level = player->GetLevel();
        t.defense = t.level * 5;
        std::vector<std::string> rows;
        for (auto const& known : player->GetSpellMap())
        {
            SpellInfo const* spell = sSpellMgr->GetSpellInfo(known.first);
            if (!Offered(player, known.first, spell))
                continue;
            if (CannotWorkOut(spell))
            {
                rows.push_back(std::to_string(spell->Id) + ",S,U");
                continue;
            }
            for (bool healing : { false, true })
            {
                Work const work = WorkOut(player, spell, t, healing);
                if (work.paperDirect + work.paperOverTime >= 1.0)
                    rows.push_back(std::to_string(spell->Id) + (UsesWeapon(spell) && !healing ? ",W," : ",S,") + (healing ? "H" : "D"));
            }
        }
        Answer(player, "CSTL", req, "", rows);
    }

    void HandleAbility(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        uint32 id = 0;
        if (args.size() < 5 || !ParseUInt(args[2], id))
            return SendError(player, req, "bad");
        SpellInfo const* spell = sSpellMgr->GetSpellInfo(id);
        if (!Offered(player, id, spell) || CannotWorkOut(spell))
            return SendError(player, req, "unknown");
        bool const healing = args[3] == "H";
        Target t;
        if (!ReadTarget(player, args, 4, t))
        {
            if (!healing)
                return SendError(player, req, "none");
            t = Target();
            t.level = player->GetLevel();
        }
        Work const work = WorkOut(player, spell, t, healing);

        // How often it can be used: the cast or channel, the global cooldown, and the cooldown, whichever is longest.
        double cast = spell->CalcCastTime(player);
        if (spell->IsChanneled())
        {
            double length = DurationOf(player, spell);
            if (spell->HasAttribute(SPELL_ATTR5_SPELL_HASTE_AFFECTS_PERIODIC))
                length *= player->GetFloatValue(UNIT_MOD_CAST_SPEED);
            cast = std::max(cast, length);
        }
        int32 global = spell->StartRecoveryTime;
        if (global >= 1000 && global <= 1500)
        {
            player->ApplySpellMod(spell->Id, SPELLMOD_GLOBAL_COOLDOWN, global);
            if (spell->StartRecoveryTime == 1500 && !UsesWeapon(spell) && !spell->HasAttribute(SPELL_ATTR0_USES_RANGED_SLOT) && !spell->HasAttribute(SPELL_ATTR0_IS_ABILITY))
                global = int32(global * player->GetFloatValue(UNIT_MOD_CAST_SPEED));
            global = std::clamp(global, 1000, 1500);
        }
        int32 cooldown = std::max(spell->RecoveryTime, spell->CategoryRecoveryTime);
        if (cooldown > 0)
            player->ApplySpellMod(spell->Id, SPELLMOD_COOLDOWN, cooldown);
        cooldown = std::max(cooldown, 0);
        if (work.notes & NOTE_SWING)
            global = int32(SwingSeconds(player, BASE_ATTACK) * 1000.0f);
        double const every = std::max({ cast, double(global), double(cooldown), 100.0 });
        double const holds = work.duration && !spell->IsChanneled() ? work.duration : 0.0;

        std::vector<std::string> rows;
        auto add = [&rows](char const* key, double value) { rows.push_back(std::string(key) + "," + Num(value)); };
        add("direct", work.direct);
        add("over", work.overTime);
        add("paperDirect", work.paperDirect);
        add("paperOver", work.paperOverTime);
        add("miss", work.miss);
        add("crit", work.crit);
        add("stopped", work.stopped);
        add("area", work.area ? 1 : 0);
        add("sharesDirect", work.sharesDirect ? 1 : 0);
        add("sharesOver", work.sharesOver ? 1 : 0);
        add("most", work.most);
        add("chain", work.chain);
        add("duration", work.duration / 1000.0);
        add("cast", cast / 1000.0);
        add("cooldown", cooldown / 1000.0);
        add("every", every / 1000.0);
        add("perSecond", PerSecond(float(work.direct), float(work.overTime), float(every / 1000.0), float(holds / 1000.0)));
        add("notes", work.notes);
        Answer(player, "CSTB", req, "", rows);
    }

    // ---- inspecting ----------------------------------------------------------------------------

    void HandleInspect(Player* player, std::string const& req)
    {
        Unit* unit = TargetOf(player);
        Player* other = unit ? unit->ToPlayer() : nullptr;
        if (!other)
            return SendError(player, req, "none");
        std::vector<std::string> rows;
        for (uint8 slot = EQUIPMENT_SLOT_START; slot < EQUIPMENT_SLOT_END; ++slot)
        {
            Item* item = other->GetItemByPos(INVENTORY_SLOT_BAG_0, slot);
            if (!item)
                continue;
            rows.push_back("I," + std::to_string(slot + 1) + "," + std::to_string(item->GetEntry()) + "," + std::to_string(item->GetEnchantmentId(PERM_ENCHANTMENT_SLOT)) + "," + std::to_string(item->GetEnchantmentId(SOCK_ENCHANTMENT_SLOT)) + "," + std::to_string(item->GetEnchantmentId(SOCK_ENCHANTMENT_SLOT_2)) + "," + std::to_string(item->GetEnchantmentId(SOCK_ENCHANTMENT_SLOT_3)) + "," + std::to_string(item->GetItemRandomPropertyId()) + "," + std::to_string(item->GetItemSuffixFactor()));
        }
        std::array<uint32, MAX_TALENT_TABS> points = { };
        for (auto const& known : other->GetTalentMap())
        {
            if (!known.second || known.second->State == PLAYERSPELL_REMOVED || !known.second->IsInSpec(other->GetActiveSpec()))
                continue;
            TalentSpellPos const* place = GetTalentSpellPos(known.first);
            TalentEntry const* talent = place ? sTalentStore.LookupEntry(place->talent_id) : nullptr;
            TalentTabEntry const* tab = talent ? sTalentTabStore.LookupEntry(talent->TalentTab) : nullptr;
            if (!tab || tab->tabpage >= MAX_TALENT_TABS)
                continue;
            uint32 ranks = 0;
            for (uint32 id : talent->RankID)
                if (id)
                    ++ranks;
            points[tab->tabpage] += place->rank + 1;
            rows.push_back("T," + std::to_string(tab->tabpage + 1) + "," + std::to_string(talent->Row + 1) + "," + std::to_string(talent->Col + 1) + "," + std::to_string(known.first) + "," + std::to_string(place->rank + 1) + "," + std::to_string(ranks));
        }
        for (uint8 i = 0; i < MAX_TALENT_TABS; ++i)
            rows.push_back("P," + std::to_string(i + 1) + "," + std::to_string(points[i]));
        for (uint8 i = 0; i < MAX_GLYPH_SLOT_INDEX; ++i)
            if (GlyphPropertiesEntry const* glyph = sGlyphPropertiesStore.LookupEntry(other->GetGlyph(i)))
                rows.push_back(std::string("G,") + (glyph->TypeFlags ? "0," : "1,") + std::to_string(glyph->SpellId));
        Answer(player, "CSTI", req, Who(other), rows);
    }

    void HandleCharacterStats(Player* player, std::string_view command, std::string const& req, std::vector<std::string_view> const& args)
    {
        if (command == "CSTS")
            HandleStats(player, req, args);
        else if (command == "CSTH")
            HandleSources(player, req, args);
        else if (command == "CSTD")
            HandleTarget(player, req, args);
        else if (command == "CSTL")
            HandleList(player, req);
        else if (command == "CSTB")
            HandleAbility(player, req, args);
        else if (command == "CSTI")
            HandleInspect(player, req);
        else
            SendError(player, req, "unknown");
    }
}

void AddJournalTofuStats()
{
    Journal::RegisterCommand("CST", HandleCharacterStats, 1.0f);
}
