/*
 * mod-forever-journal, Tofu Worldview fork: the achievements 60399 to 60480 and 60492 to 60502: GM Island, Gizzlo Coinwhistle's services, Asmongold, and the Everlook tomes and profession specializations. This header holds their IDs and what other modules report; the rules are in JournalTofuIsland.cpp.
 *
 * Other modules include it behind __has_include("JournalTofuIsland.h") and call the On... functions on the character's map thread, right after the thing happened. Each is safe for bots and while the Journal is off.
 *
 * Criteria: an achievement with one criterion has CriterionOf(achievement); Four Degrees, No Classes and License to Do Nothing have one per part. All are made-up kill criteria (JournalTofuGoals.h) but those of the 16 specializations (learn spell) and of License to Do Nothing (complete achievement), which the core counts. The internal repo's tools/tofu-achievements holds the same table; tools/goals_test.cpp compares.
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_ISLAND_H
#define MOD_JOURNAL_TOFU_ISLAND_H

#include "Define.h"

class Player;

namespace Journal::Island
{
    enum Achievement : uint32
    {
        DIMENSION_ONE      = 60399,
        DIMENSION_BAGS     = 60400,
        DIMENSION_ALL      = 60401,
        ROOF_STALKER       = 60402,
        BASE_ATTRIBUTES    = 60403,
        RACIAL_TRAITS      = 60404,
        NEW_NAME           = 60405,
        NEW_RACE           = 60406,
        NEW_FACTION        = 60407,
        DINNER_AND_DRINK   = 60408,
        HEARTHSTONE        = 60409,
        FIRST_CLUB_WEEKS   = 60410,   // WEEK_STEPS steps
        FIRST_GHOST_WEEKS  = 60415,   // WEEK_STEPS steps
        LOAN_TAKEN         = 60420,
        FIRST_BOND_HELD    = 60427,   // + term: 0 Kirin Tor, 1 Steamwheedle, 2 Venture Co.
        FIRST_BOND_FULL    = 60430,   // + term, at 50,000 gold
        FIRST_BOND_LOST    = 60433,   // + term
        TEN_BONDS_LOST     = 60436,
        VENTURE_CAPITALIST = 60437,
        RPS_WIN            = 60447,
        RPS_STREAK         = 60448,
        GAMBA_JACKPOT      = 60449,
        DEATHROLL_WIN      = 60450,
        DEATHROLL_STREAK   = 60451,
        SUDDEN_DEATH       = 60452,
        FIRST_GOLD_LOST    = 60453,   // LOST_STEPS steps
        LICENSES           = 60457,   // all three of FIRST_LICENSE_BOUGHT
        TOME               = 60458,
        FOUR_TOMES         = 60459,
        FIRST_SPECIALTY    = 60460,   // + index in SPECIALTIES
        FIRST_SPECIALTIES  = 60476,   // + index in SPECIALTY_SETS
        FIRST_LICENSE_BOUGHT = 60500, // + license: 0 Swimming, 1 Climbing, 2 Dancing
    };

    constexpr uint32 FIRST = 60399;
    constexpr uint32 LAST = 60480;
    constexpr uint32 FIRST_LATER = 60492;
    constexpr uint32 LAST_LATER = 60502;
    constexpr bool Is(uint32 achievement) { return (achievement >= FIRST && achievement <= LAST) || (achievement >= FIRST_LATER && achievement <= LAST_LATER); }

    // The series whose steps are not in a row, first to last. How much each asks for is in the data.
    constexpr uint32 LOAN_STEPS[] = { 60421, 60422, 60423, 60424, 60425, 60426, 60495 };                // gold paid back to Blackwater Lending in total: 1 to 5,000
    constexpr uint32 FACE_STEPS[] = { 60438, 60439, 60440, 60441, 60496, 60497, 60498, 60499 };         // face value of the bonds held at once: 10,000 to 5,000,000 gold
    constexpr uint32 DOUBLOON_STEPS[] = { 60442, 60443, 60444, 60445, 60446, 60492, 60493, 60494 };     // doubloons held at once: 1,000 to 1,000,000 gold

    constexpr uint32 FIRST_DOUBLOON_CRITERION = 61028;
    constexpr uint32 FIRST_LOAN_CRITERION = 61036;
    constexpr uint32 FIRST_LATER_FACE_CRITERION = 61043;    // of 60496 to 60499
    constexpr uint32 FIRST_LICENSE_PART_CRITERION = 61047;  // License to Do Nothing: one per license achievement
    constexpr uint32 FIRST_LICENSE_CRITERION = 61014;       // of 60500 to 60502
    constexpr uint32 LICENSE_COUNT = 3;

    // The criterion of an achievement that has one; 0 for the two that have several.
    constexpr uint32 CriterionOf(uint32 achievement)
    {
        if (!Is(achievement) || achievement == LICENSES || achievement == FOUR_TOMES)
            return 0;
        for (uint32 n = 0; n < sizeof(DOUBLOON_STEPS) / sizeof(uint32); ++n)
            if (DOUBLOON_STEPS[n] == achievement)
                return FIRST_DOUBLOON_CRITERION + n;
        for (uint32 n = 0; n < sizeof(LOAN_STEPS) / sizeof(uint32); ++n)
            if (LOAN_STEPS[n] == achievement)
                return FIRST_LOAN_CRITERION + n;
        if (achievement >= FIRST_LICENSE_BOUGHT)
            return FIRST_LICENSE_CRITERION + (achievement - FIRST_LICENSE_BOUGHT);
        if (achievement >= FIRST_LATER)
            return FIRST_LATER_FACE_CRITERION + (achievement - 60496);
        return achievement + 522;
    }

    constexpr uint32 WEEK_STEPS = 5;
    constexpr uint32 LOST_STEPS = 4;
    constexpr uint32 STREAK = 3;

    // Four Degrees, No Classes: a criterion per primary profession, by skill line.
    constexpr uint32 FIRST_TOME_CRITERION = 61003;
    constexpr uint32 TOME_SKILLS[] = { 171, 164, 333, 202, 773, 755, 165, 197, 182, 186, 393 };
    constexpr uint32 TOME_SKILL_COUNT = 11;
    // Asmongold's licenses, by item: 900294 Swimming, 900295 Climbing, and 900296 Dancing.
    constexpr uint32 FIRST_LICENSE = 900294;

    // The specializations by spell, in the order of the achievements, and the ones that make up each profession's set.
    constexpr uint32 SPECIALTIES[] = { 28672, 28677, 28675, 9788, 9787, 17041, 17040, 17039, 20219, 20222, 10656, 10658, 10660, 26798, 26801, 26797 };
    constexpr uint32 SPECIALTY_COUNT = 16;
    struct SpecialtySet { uint32 first; uint32 count; };
    constexpr SpecialtySet SPECIALTY_SETS[] = { { 0, 3 }, { 3, 5 }, { 8, 2 }, { 10, 3 }, { 13, 3 } };
    constexpr uint32 SPECIALTY_SET_COUNT = 5;

    // ---- what other modules report ----

    enum class BondResult : uint8 { FULL, DEFAULTED, WORTHLESS };
    enum class Identity : uint8 { NAME, RACE, FACTION };

    // mod-tofu-exchange. amount: the bond's size, 0 to 5 (5 is 50,000 gold).
    void OnLoanTaken(Player* player);
    void OnLoanPayment(Player* player, uint32 copper);      // every payment, from income or at Gizzlo, the fee included; safe inside Player::ModifyMoney
    void OnBondEnded(Player* player, uint32 term, uint32 amount, BondResult result);
    // mod-npc-gambler. A tie is not a win. Walking away from a deathroll is a loss.
    void OnRockPaperScissors(Player* player, bool won);
    void OnGamba(Player* player, uint32 betCopper, bool won, bool jackpot);
    void OnDeathroll(Player* player, uint32 betGold, bool suddenDeath, bool won);
    // mod-tofu-profession-tomes: a Tome of the Grand Master was used up.
    void OnTomeUsed(Player* player, uint32 skill);
    // mod-racial-trait-swap: the character now follows another race's base attributes or racial traits than before.
    void OnRacialSwap(Player* player, bool baseAttributes);
    // mod-tofu-character-services: at the first login after a paid change was finished.
    void OnIdentityChanged(Player* player, Identity what);
}

// Registers the checks; the loader calls it.
void AddJournalTofuIsland();

#endif
