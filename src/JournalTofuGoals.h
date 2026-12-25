/*
 * mod-forever-journal, Tofu Worldview fork: the server's own achievements, 60018 to 60321: PvP, fishing, and Challenges and Progression by class. This header is the ID table and its arithmetic, nothing else, so any file can include it; the rules, counters, and grants are in JournalTofuGoals.cpp.
 *
 * IDs:
 *   60000 to 60006   the challenge runs, one achievement each (mod-challenge-modes grants them): Hardcore, Self-Made, Threadbare, The Long Road, Wayfarer, Master of Challenges for all six, and Exiled
 *   60018 to 60046   PvP
 *   60047 to 60056   fishing: 2,500 to 100,000 fish, after the stock 1000 Fish (1561), and Master of Every Tide for all of them and Accomplished Angler (1516)
 *   60100 to 60298   Challenges and Progression: 60100 + 100 for the Horde + 11 x goal + slot. Slots 0 to 9 are the classes in the order of CLASSES, slot 10 is the goal finished with every class (ALL_CLASSES). A death knight starts past Classic, so 60171 and 60271 do not exist and the all-classes one of Classic asks for nine
 *   60299            Making the Impossible Possible: all six challenges and Progression on one character, held until the final raid; mod-challenge-modes advances it
 *   60300 to 60321   Exiled, which came later: 60300 + 11 for the Horde + slot
 *
 * Criteria: 60018 to 60131 for PvP, 60132 to 60150 for fishing, and 60300 to 60696 for the rest, in the order of the achievements. A count that the game has no criterion for is a kill criterion (type 0) on a creature that does not exist, MADE_UP_ASSET + the criterion's ID, which only module code advances: Player::UpdateAchievementCriteria(ACHIEVEMENT_CRITERIA_TYPE_KILL_CREATURE, MadeUpAsset(criterion), amount).
 *
 * The rows are made from the same table in the internal repo; the startup check (JournalTofuGoals.cpp) logs every ID below that the server's data lacks or files differently, and tools/goals_test.cpp checks the arithmetic.
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_GOALS_H
#define MOD_JOURNAL_TOFU_GOALS_H

#include "Define.h"
#include "SharedDefines.h"
#include <vector>

class Player;

namespace Journal::Goals
{
    // The goals a class finishes, in the order of the IDs. Never renumber. The names are the first ones the challenges had.
    enum Goal : uint8
    {
        GOAL_HARDCORE       = 0, // the six challenges (these and GOAL_EXILED): has the challenge's own achievement
        GOAL_SELF_CRAFTED   = 1, // Self-Made
        GOAL_GREEN_QUALITY  = 2, // Threadbare
        GOAL_ONE_RATE       = 3, // The Long Road
        GOAL_QUEST_ONLY     = 4, // Wayfarer
        GOAL_ALL_CHALLENGES = 5, // Lord of Azeroth: all six on one character
        GOAL_CLASSIC        = 6, // progression, by the stage reached in Progression mode
        GOAL_OUTLAND        = 7,
        GOAL_NORTHREND      = 8,
        GOAL_EXILED         = 9, // its IDs are apart: the block of the others was full
        GOAL_COUNT
    };

    // The slots 0 to 9, as class IDs (ChrClasses.dbc).
    constexpr uint8 CLASSES[] = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 11 };
    constexpr uint8 CLASS_SLOTS = 10;
    constexpr uint8 ALL_CLASSES = 0;    // in place of a class: the achievement for every class
    constexpr uint8 DEATH_KNIGHT = 6;

    constexpr uint32 FIRST_CHALLENGE = 60000;
    constexpr uint32 LAST_CHALLENGE = 60006;
    constexpr uint32 FIRST_PVP = 60018;
    constexpr uint32 LAST_PVP = 60046;
    constexpr uint32 FIRST_FISHING = 60047;
    constexpr uint32 LAST_FISHING = 60056;
    constexpr uint32 FIRST_CLASS_GOAL = 60100;
    constexpr uint32 LAST_CLASS_GOAL = 60298;
    constexpr uint32 TEAM_STEP = 100;
    constexpr uint32 GOAL_STEP = 11;
    constexpr uint32 FIRST_EXILED = 60300;
    constexpr uint32 LAST_EXILED = 60321;
    constexpr uint32 FIRST_EXILED_CRITERION = 60657;

    // Making the Impossible Possible, for mod-challenge-modes: one step of its made-up asset finishes it.
    constexpr uint32 FULL_RUN = 60299;
    constexpr uint32 FULL_RUN_CRITERION = 60656;

    constexpr uint32 MADE_UP_ASSET = 16000000;
    constexpr uint32 MadeUpAsset(uint32 criterion) { return MADE_UP_ASSET + criterion; }
    constexpr bool IsMadeUpAsset(uint32 creature) { return creature > MADE_UP_ASSET && creature <= MADE_UP_ASSET + 65535; }
    constexpr uint32 FULL_RUN_ASSET = MadeUpAsset(FULL_RUN_CRITERION);

    // The slot of a class, or CLASS_SLOTS for ALL_CLASSES and anything else.
    constexpr uint8 SlotOf(uint8 classId)
    {
        for (uint8 slot = 0; slot < CLASS_SLOTS; ++slot)
            if (CLASSES[slot] == classId)
                return slot;
        return CLASS_SLOTS;
    }

    // Whether a class can finish a goal (ALL_CLASSES: every goal has one).
    constexpr bool Exists(Goal goal, uint8 classId)
    {
        return goal < GOAL_COUNT && (classId == ALL_CLASSES || SlotOf(classId) < CLASS_SLOTS) && !(goal == GOAL_CLASSIC && classId == DEATH_KNIGHT);
    }

    // The achievement of a goal for a class, or for ALL_CLASSES; 0 where none exists.
    constexpr uint32 Id(Goal goal, uint8 classId, TeamId team)
    {
        if (!Exists(goal, classId) || (team != TEAM_ALLIANCE && team != TEAM_HORDE))
            return 0;
        if (goal == GOAL_EXILED)
            return FIRST_EXILED + (team == TEAM_HORDE ? GOAL_STEP : 0) + SlotOf(classId);
        return FIRST_CLASS_GOAL + (team == TEAM_HORDE ? TEAM_STEP : 0) + GOAL_STEP * goal + SlotOf(classId);
    }

    struct Place
    {
        Goal goal = GOAL_COUNT;         // GOAL_COUNT: not one of these achievements
        uint8 classId = ALL_CLASSES;
        TeamId team = TEAM_NEUTRAL;
        constexpr explicit operator bool() const { return goal != GOAL_COUNT; }
        constexpr bool IsAllClasses() const { return goal != GOAL_COUNT && classId == ALL_CLASSES; }
    };

    // What an achievement ID stands for: the reverse of Id.
    constexpr Place PlaceOf(uint32 achievement)
    {
        if (achievement >= FIRST_EXILED && achievement <= LAST_EXILED)
        {
            uint32 const slot = (achievement - FIRST_EXILED) % GOAL_STEP;
            return { GOAL_EXILED, slot < CLASS_SLOTS ? CLASSES[slot] : ALL_CLASSES, achievement - FIRST_EXILED >= GOAL_STEP ? TEAM_HORDE : TEAM_ALLIANCE };
        }
        if (achievement < FIRST_CLASS_GOAL || achievement > LAST_CLASS_GOAL)
            return {};
        uint32 const offset = achievement - FIRST_CLASS_GOAL;
        uint32 const rest = offset % TEAM_STEP;
        if (rest >= GOAL_EXILED * GOAL_STEP)
            return {};
        Goal const goal = Goal(rest / GOAL_STEP);
        uint8 const slot = uint8(rest % GOAL_STEP);
        uint8 const classId = slot < CLASS_SLOTS ? CLASSES[slot] : ALL_CLASSES;
        if (!Exists(goal, classId))
            return {};
        return { goal, classId, offset >= TEAM_STEP ? TEAM_HORDE : TEAM_ALLIANCE };
    }

    // The challenge achievement a goal asks for (goals 0 to 5 and 9), or 0.
    constexpr uint32 ChallengeOf(Goal goal)
    {
        return goal == GOAL_EXILED ? LAST_CHALLENGE : goal <= GOAL_ALL_CHALLENGES ? FIRST_CHALLENGE + goal : 0;
    }

    // The progression stage a goal asks for (mod-individual-progression's state, 1 to 18), or 0.
    constexpr uint8 StageOf(Goal goal)
    {
        return goal == GOAL_CLASSIC ? 7 : goal == GOAL_OUTLAND ? 13 : goal == GOAL_NORTHREND ? 18 : 0;
    }

    // The one criterion of a class's achievement, or the first of the all-classes one's (one for each class that can, in slot order); 0 where the achievement does not exist.
    constexpr uint32 CriterionOf(Goal goal, uint8 classId, TeamId team)
    {
        if (!Id(goal, classId, team))
            return 0;
        if (goal == GOAL_EXILED)
            return FIRST_EXILED_CRITERION + (team == TEAM_HORDE ? 2 * CLASS_SLOTS : 0) + SlotOf(classId);
        uint32 id = 60300;
        for (uint8 t = 0; t < 2; ++t)
            for (uint8 g = 0; g < GOAL_EXILED; ++g)
            {
                bool const here = t == uint8(team) && g == uint8(goal);
                uint32 classes = 0;
                for (uint8 cls : CLASSES)
                {
                    if (here && cls == classId)
                        return id + classes;
                    if (Exists(Goal(g), cls))
                        ++classes;
                }
                if (here)
                    return id + classes;
                id += 2 * classes;
            }
        return 0;
    }

    constexpr bool IsPvp(uint32 achievement) { return achievement >= FIRST_PVP && achievement <= LAST_PVP; }
    constexpr bool IsFishing(uint32 achievement) { return achievement >= FIRST_FISHING && achievement <= LAST_FISHING; }
    // Challenges and Progression by class, and Making the Impossible Possible.
    constexpr bool IsClassGoal(uint32 achievement) { return achievement == FULL_RUN || bool(PlaceOf(achievement)); }
    // Everything that says what one character did in a challenge or in Progression mode: never copied to another character.
    constexpr bool IsChallenge(uint32 achievement) { return (achievement >= FIRST_CHALLENGE && achievement <= LAST_CHALLENGE) || (achievement >= FIRST_CLASS_GOAL && achievement <= LAST_EXILED); }
    // The achievements this module looks after.
    constexpr bool IsOurs(uint32 achievement) { return IsPvp(achievement) || IsFishing(achievement) || (achievement >= FIRST_CLASS_GOAL && achievement <= LAST_EXILED); }

    // What an achievement's letter carries besides achievement_reward's item, from the world table tofu_achievement_letter_items (read at startup).
    struct LetterItem { uint32 item; uint32 count; };
    std::vector<LetterItem> const& LetterItems(uint32 achievement);

    // ---- PvP ----

    enum Pvp : uint32
    {
        NINETEEN_WINS        = 60018,
        NINETEEN_FLAGS_A     = 60019,
        NINETEEN_FLAGS_H     = 60020,
        BIG_FISH_A           = 60021,
        BIG_FISH_H           = 60022,
        FULL_FLAGG           = 60023,
        CLANKERS_DOZEN       = 60024,
        OUT_OF_ORDER         = 60025,
        BROTHERHOOD          = 60026,
        METHOD               = 60027,
        BOUNTY_BOARD         = 60028,
        ALL_FRONTS_A         = 60029,
        ALL_FRONTS_H         = 60030,
        EVERY_BANNER_A       = 60031,
        EVERY_BANNER_H       = 60032,
        SHORT_CIRCUITED      = 60033,
        SHADOW_HUNTER        = 60034,
        HOLD_THE_GATES_A     = 60035,
        HOLD_THE_GATES_H     = 60036,
        SIEGE_ENGINEER_A     = 60037,
        SIEGE_ENGINEER_H     = 60038,
        TEN_PACES_TURN       = 60039,
        TEN_PACES_DRAW       = 60040,
        NO_CROWN_A           = 60041,
        NO_CROWN_H           = 60042,
        KING_OF_NINETEENS_A  = 60043,
        KING_OF_NINETEENS_H  = 60044,
        TOTAL_WAR_A          = 60045,
        TOTAL_WAR_H          = 60046,
    };

    // Counts only what a character does at MAX_LEVEL_19 or lower.
    constexpr bool IsLevel19(uint32 achievement) { return achievement >= NINETEEN_WINS && achievement <= BIG_FISH_H; }
    constexpr uint8 MAX_LEVEL_19 = 19;

    // Vendor lists 1 to 13 of The Full Flagg: criteria FIRST_VENDOR_LIST_CRITERION + list - 1.
    constexpr uint8 VENDOR_LISTS = 13;
    constexpr uint32 FIRST_VENDOR_LIST_CRITERION = 60023;

    // The kinds of bounty targets, in the order of BOUNTIES' second field.
    enum Bounty : uint8 { BOUNTY_MAP = 0, BOUNTY_ASSASSIN, BOUNTY_ELITE, BOUNTY_KINDS };
    struct BountyGoal { uint32 achievement; Bounty kind; uint32 criterion; };
    constexpr BountyGoal BOUNTIES[] =
    {
        { CLANKERS_DOZEN, BOUNTY_MAP, 60036 },
        { OUT_OF_ORDER, BOUNTY_MAP, 60037 },
        { BROTHERHOOD, BOUNTY_ASSASSIN, 60038 },
        { METHOD, BOUNTY_ELITE, 60039 },
    };

    // World objectives of Every Banner on the Map, in criterion order, as mod_forever_journal_tofu_pvp_objectives names them; 0 stands for the Silithyst turn-in, whose area trigger is each faction's own.
    constexpr uint32 OBJECTIVES[] = { 182175, 182174, 182173, 182523, 182522, 183104, 183411, 183412, 183413, 183414, 182210, 182097, 181899, 182098, 182096, 0, 189310, 179697 };
    constexpr uint32 OBJECTIVE_COUNT = 18;
    constexpr uint32 SILITHYST_A = 4162;
    constexpr uint32 SILITHYST_H = 4168;
    constexpr uint32 FIRST_OBJECTIVE_CRITERION_A = 60060;
    constexpr uint32 FIRST_OBJECTIVE_CRITERION_H = 60078;

    // What the player reads for an objective, by its place: the game's own names are its designers' (Doodad_BattlefieldBanner_State_Base_Plaguelands03) or shared by a zone's banners (Terokkar Banner). The places are those of the core's OutdoorPvP scripts. A new objective gets its name here (tools/goals_test.cpp checks).
    constexpr char const* ObjectiveName(uint32 objective)
    {
        switch (objective)
        {
            case 182175: return "Broken Hill Banner";
            case 182174: return "The Overlook Banner";
            case 182173: return "The Stadium Banner";
            case 182523: return "East Beacon Banner";
            case 182522: return "West Beacon Banner";
            case 183104: return "Northwest Spirit Tower Banner";
            case 183411: return "North Spirit Tower Banner";
            case 183412: return "Northeast Spirit Tower Banner";
            case 183413: return "Southeast Spirit Tower Banner";
            case 183414: return "South Spirit Tower Banner";
            case 182210: return "Halaa Banner";
            case 182097: return "Eastwall Tower Banner";
            case 181899: return "Northpass Tower Banner";
            case 182098: return "Plaguewood Tower Banner";
            case 182096: return "Crown Guard Tower Banner";
            case 0:
            case SILITHYST_A:
            case SILITHYST_H: return "Silithyst turned in";
            case 189310: return "Venture Bay Lighthouse Banner";
            case 179697: return "Arena Treasure Chest";
            default: return "World objective";
        }
    }

    // The criterion of an objective for a team, or 0.
    constexpr uint32 ObjectiveCriterion(uint32 objective, TeamId team)
    {
        for (uint32 i = 0; i < OBJECTIVE_COUNT; ++i)
            if ((OBJECTIVES[i] ? OBJECTIVES[i] : team == TEAM_HORDE ? SILITHYST_H : SILITHYST_A) == objective)
                return (team == TEAM_HORDE ? FIRST_OBJECTIVE_CRITERION_H : FIRST_OBJECTIVE_CRITERION_A) + i;
        return 0;
    }

    // Siege Engineer's two counts, by Journal::PvpFigures::Figure (3 workshops, 4 towers); 0 for another figure.
    constexpr uint32 FigureCriterion(uint32 figure, TeamId team)
    {
        return figure == 3 || figure == 4 ? (team == TEAM_HORDE ? 60106 : 60104) + (figure - 3) : 0;
    }

    // ---- the PvP kill series ----

    // The 16 steps of PvP kills, by criterion (the internal repo's tools/tofu-achievements/kill_steps.tsv): stock and retail achievements whose criteria the achievement SQL made into made-up ones. They follow PvpFigures::PvpKills.
    struct KillStep { uint32 achievement; uint32 criterion; };
    constexpr KillStep KILL_STEPS[] =
    {
        { 238, 6798 }, { 513, 6797 }, { 9330, 20025 }, { 515, 6796 }, { 516, 6795 }, { 9331, 20026 }, { 512, 6794 }, { 9332, 20027 },
        { 509, 6793 }, { 9333, 20028 }, { 9334, 20029 }, { 239, 6792 }, { 9335, 20030 }, { 869, 6791 }, { 9336, 20031 }, { 870, 6790 },
    };

    // ---- fishing ----

    // The criterion of the statistic Fish caught (1518), which counts only fish (JournalTofuFishing.cpp). The fish achievements follow it, so a character's earlier catches count at its next login.
    constexpr uint32 FISH_CAUGHT_CRITERION = 5695;
    constexpr uint32 FIRST_FISH_CRITERION = 60132;
    constexpr uint32 FISH_STEPS[] = { 2500, 5000, 10000, 15000, 25000, 35000, 50000, 75000, 100000 };
    constexpr uint32 FISH_STEP_COUNT = 9;

    // ---- what other files of the module report, right after they record it (JournalTofuGoals.cpp) ----

    // A character killed a player that may be a bounty target. Map threads.
    void OnBountyKill(Player* killer, Player* victim);
    // A character took part in a world objective. Map threads.
    void OnObjective(Player* player, uint32 objective);
    // A character got a PvP kill: figure is the one that rose by 1 for it (PvpFigures::PLAYER_KILLS or NPC_KILLS), 0 when it was an honorable kill. Map threads.
    void OnPvpKill(Player* player, uint32 figure);
    // A character's PvP figure rose by amount. Map threads.
    void OnFigure(Player* player, uint32 figure, uint32 amount = 1);
}

// Registers the rules, counters, and grants; the loader calls it.
void AddJournalTofuGoals();

#endif
