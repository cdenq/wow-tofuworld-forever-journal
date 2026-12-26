// The ID table of the server's own achievements (src/JournalTofuGoals.h). Only the core's headers are needed. Run, with CORE the core's folder: g++ -std=c++20 -Wall -Wextra -Isrc -I$CORE/src/common -I$CORE/src/common/Utilities -I$CORE/src/server/shared -I$CORE/src/server/shared/DataStores tools/goals_test.cpp -o /tmp/goals_test && /tmp/goals_test
// With the generated tables as arguments (achievements.tsv, criteria.tsv: id, achievement, type, asset, quantity, description, flags, data, goal), it also checks every ID against them.
#include "JournalTofuDungeons.h"
#include "JournalTofuGoals.h"
#include "JournalTofuGoalsProfessions.h"
#include "JournalTofuGoalsQuests.h"
#include <cstdio>
#include <fstream>
#include <map>
#include <set>
#include <sstream>
#include <string>
#include <vector>

using namespace Journal::Goals;

static int failed = 0;
#define CHECK(x) do { if (!(x)) { std::printf("FAILED line %d: %s\n", __LINE__, #x); ++failed; } } while (0)

static_assert(Id(GOAL_HARDCORE, 1, TEAM_ALLIANCE) == 60100 && Id(GOAL_NORTHREND, ALL_CLASSES, TEAM_HORDE) == LAST_CLASS_GOAL);
static_assert(Id(GOAL_CLASSIC, DEATH_KNIGHT, TEAM_ALLIANCE) == 0 && Id(GOAL_CLASSIC, DEATH_KNIGHT, TEAM_HORDE) == 0);
static_assert(Id(GOAL_EXILED, 1, TEAM_ALLIANCE) == FIRST_EXILED && Id(GOAL_EXILED, ALL_CLASSES, TEAM_HORDE) == LAST_EXILED && CriterionOf(GOAL_EXILED, 1, TEAM_ALLIANCE) == FIRST_EXILED_CRITERION && ChallengeOf(GOAL_EXILED) == 60006);
static_assert(CriterionOf(GOAL_HARDCORE, 1, TEAM_ALLIANCE) == 60300 && FULL_RUN_ASSET == 16060656);

using Row = std::vector<std::string>;

static std::vector<Row> Read(char const* path)
{
    std::vector<Row> rows;
    std::ifstream in(path);
    CHECK(in.good());
    std::string line;
    std::getline(in, line);
    while (std::getline(in, line))
    {
        Row row;
        std::istringstream fields(line);
        for (std::string field; std::getline(fields, field, '\t');)
            row.push_back(field);
        row.resize(14);
        rows.push_back(row);
    }
    return rows;
}

static void CheckTables(char const* achievements, char const* criteria)
{
    std::map<uint32, Row> ach;
    std::size_t dungeons = 0;
    for (Row const& r : Read(achievements))
    {
        uint32 const id = uint32(std::stoul(r[0]));
        if (id == 61600 || id == 61601) // Grandfathered In: the core counts it, and the module has no table of it
            continue;
        if (Journal::Dungeons::Is(id))
        {
            CHECK(r[2] == "-");
            ++dungeons;
            continue;
        }
        ach[id] = r;
    }
    CHECK(dungeons > 0);
    std::set<uint32> ours;
    for (uint32 id = 60000; id <= 61599; ++id)
        if (IsPvp(id) || IsFishing(id) || IsSecond(id) || IsClassGoal(id) || Journal::Island::Is(id) || IsMoreBounties(id) || Journal::ZoneQuests::Is(id) || Journal::ProfessionGoals::Is(id))
            ours.insert(id);
    CHECK(ours.size() == ach.size());
    for (uint32 id : ours)
        CHECK(ach.count(id));
    for (auto const& [id, r] : ach)
        if (Place const p = PlaceOf(id))
        {
            CHECK(r[2] == (p.team == TEAM_HORDE ? "H" : "A"));
            CHECK(r[3] == std::to_string(p.goal == GOAL_EXILED ? 15208 : p.goal <= GOAL_ALL_CHALLENGES ? 15201 + p.goal : 15207));
        }

    std::map<uint32, uint32> next;   // the next criterion of an all-classes achievement
    std::size_t seen = 0, credits = 0;
    for (Row const& r : Read(criteria))
    {
        uint32 const id = uint32(std::stoul(r[0])), of = uint32(std::stoul(r[1])), type = uint32(std::stoul(r[2])), asset = uint32(std::stoul(r[3]));
        std::string const& goal = r[8];
        auto starts = [&goal](char const* text) { return goal.rfind(text, 0) == 0; };
        auto number = [&goal] { return uint32(std::stoul(goal.substr(goal.find(':') + 1))); };
        Place const p = PlaceOf(of);
        if (IsMadeUpAsset(asset))
            CHECK(asset == MadeUpAsset(id));
        ++seen;
        if (Journal::Dungeons::Is(of))
        {
            // A made-up creature needs its line in JournalTofuDungeons.h, or nothing ever counts it.
            CHECK(IsMadeUpAsset(asset) == starts("CREDIT:") && (type == 8 || (type == 0 && r[7] == "0" && r[4] == "1")));
            if (!starts("CREDIT:"))
                continue;
            bool found = false;
            for (Journal::Dungeons::Encounter const& e : Journal::Dungeons::SCRIPTED)
                found |= e.criterion == id && e.creature == number();
            for (Journal::Dungeons::Encounter const& e : Journal::Dungeons::EITHER)
                found |= e.criterion == id && e.creature == number();
            CHECK(found);
            credits += found;
            continue;
        }
        if (goal == "ALLCLASS")
        {
            CHECK(p.IsAllClasses() && type == 8);
            auto [itr, added] = next.try_emplace(of, CriterionOf(p.goal, ALL_CLASSES, p.team));
            CHECK(itr->second++ == id);
            Place const part = PlaceOf(asset);
            CHECK(part.goal == p.goal && part.team == p.team && !part.IsAllClasses());
        }
        else if (starts("CLASS:"))
            CHECK(p.classId == number() && type == 8 && asset == ChallengeOf(p.goal) && id == CriterionOf(p.goal, p.classId, p.team));
        else if (starts("STAGE:"))
            CHECK(p.classId == std::stoul(goal.substr(goal.rfind(':') + 1)) && StageOf(p.goal) == number() && asset == MadeUpAsset(id) && id == CriterionOf(p.goal, p.classId, p.team));
        else if (goal == "FULLRUN")
            CHECK(id == FULL_RUN_CRITERION && of == FULL_RUN && asset == FULL_RUN_ASSET);
        else if (starts("VENDOR_LIST:"))
            CHECK(of == FULL_FLAGG && number() <= VENDOR_LISTS && id == FIRST_VENDOR_LIST_CRITERION + number() - 1);
        else if (starts("OBJECTIVE:"))
            CHECK((of == EVERY_BANNER_A || of == EVERY_BANNER_H) && id == ObjectiveCriterion(number(), of == EVERY_BANNER_H ? TEAM_HORDE : TEAM_ALLIANCE));
        else if (starts("FIGURE:"))
            CHECK((of == SIEGE_ENGINEER_A || of == SIEGE_ENGINEER_H) && id == FigureCriterion(number(), of == SIEGE_ENGINEER_H ? TEAM_HORDE : TEAM_ALLIANCE));
        else if (starts("BOUNTY:"))
        {
            bool found = false;
            for (BountyGoal const& b : BOUNTIES)
                found |= b.criterion == id && b.achievement == of && "MAE"[b.kind] == goal.back();
            CHECK(found);
        }
        else if (starts("ALL:"))
        {
            bool found = false;
            for (BountyGoal const& b : ALL_BOUNTIES)
                found |= b.criterion == id && b.achievement == of && "MAE"[b.kind] == goal.back();
            CHECK(found && IsEveryBounty(of) && std::stoul(r[4]) == 1);
        }
        else if (Journal::ZoneQuests::Is(of))
        {
            using namespace Journal::ZoneQuests;
            CHECK(ach[of][2] == (of % 2 ? "H" : "A"));
            if (IsEvery(of))
                CHECK(type == 0 && id == CriterionOfEvery(of) && asset == MadeUpAsset(id) && std::stoul(r[4]) == 1);
            else if (IsSome(of))
                CHECK(type == 11 && asset && std::stoul(r[4]) > 0);
            else
            {
                std::vector<uint32> const parts = PartsOf(of);
                uint32& n = next[of];
                CHECK(type == 8 && n < parts.size() && parts[n] == asset);
                ++n;
            }
        }
        else if (Journal::ProfessionGoals::Is(of))
        {
            using namespace Journal::ProfessionGoals;
            Journal::ProfessionGoals::Goal const& g = Of(of);
            uint32 const quantity = uint32(std::stoul(r[4])), n = id - Journal::ProfessionGoals::FIRST_FISH_CRITERION;
            CHECK(ach[of][2] == "-");
            if (g.what == Journal::ProfessionGoals::FISH)
                CHECK(type == 42 && n < FISH_COUNT && asset && next[of]++ == n);
            else if (g.what == FLYING)
                CHECK(type == 34 && asset == 54197 && id == Journal::ProfessionGoals::CriterionOf(of));
            else
                CHECK(goal == "PROF" && type == 0 && id == Journal::ProfessionGoals::CriterionOf(of) && asset == MadeUpAsset(id) && r[7] == "0" && quantity == (IsRecipes(g.what) ? 1 : g.count));
        }
        else if (of == Journal::Island::LICENSES)
        {
            uint32 const n = id - Journal::Island::FIRST_LICENSE_PART_CRITERION;
            CHECK(type == 8 && n < Journal::Island::LICENSE_COUNT && asset == Journal::Island::FIRST_LICENSE_BOUGHT + n);
        }
        else if (goal == "ISLAND")
        {
            using namespace Journal::Island;
            uint32 const first = of == FOUR_TOMES ? FIRST_TOME_CRITERION : Journal::Island::CriterionOf(of);
            uint32 const count = of == FOUR_TOMES ? TOME_SKILL_COUNT : 1;
            CHECK(Is(of) && type == 0 && asset == MadeUpAsset(id) && id >= first && id < first + count);
        }
        else if (Journal::Island::Is(of))
            CHECK(type == 34 && id == Journal::Island::CriterionOf(of) && of - Journal::Island::FIRST_SPECIALTY < Journal::Island::SPECIALTY_COUNT && asset == Journal::Island::SPECIALTIES[of - Journal::Island::FIRST_SPECIALTY]);
        else if (goal == "ROBE")
            CHECK((of == STITCHED_FOR_OUTLAND_A || of == STITCHED_FOR_OUTLAND_H) && id == RobeCriterion(of == STITCHED_FOR_OUTLAND_H ? TEAM_HORDE : TEAM_ALLIANCE) && IsLevel19(of));
        else if (goal == "POLE")
            CHECK(id == POLE_CRITERION && of == GOT_AWAY && IsLevel19(of));
        else if (starts("BUY:"))
            CHECK((of == TEA_AND_TEMPER_A || of == TEA_AND_TEMPER_H) && id == BoughtCriterion(goal == "BUY:TEA", of == TEA_AND_TEMPER_H ? TEAM_HORDE : TEAM_ALLIANCE) && IsLevel19(of));
        else if (starts("SAME:"))
        {
            uint32 const n = id - FIRST_SAME_CRITERION;
            CHECK(n < SAME_STEPS * BOUNTY_KINDS && of == FIRST_SAME + n && "MAE"[n / SAME_STEPS] == goal.back());
        }
        else if (starts("SQUAD"))
        {
            uint32 const n = goal == "SQUADS" ? id - FIRST_SQUAD_CRITERION : goal == "SQUAD_EVERY" ? id - EVERY_SQUAD_CRITERION : id - FIRST_SAME_SQUAD_CRITERION;
            CHECK(IsMoreBounties(of) && asset == MadeUpAsset(id) && IsEveryBounty(of) == (goal == "SQUAD_EVERY") && (goal != "SQUAD_EVERY" || std::stoul(r[4]) == 1) && n < (goal == "SQUADS" ? SQUAD_STEPS : goal == "SQUAD_EVERY" ? 1 : SAME_STEPS) && of == (goal == "SQUADS" ? FIRST_SQUAD : goal == "SQUAD_EVERY" ? EVERY_SQUAD : FIRST_SAME_SQUAD) + n);
        }
        else if (goal == "HEALTH")
        {
            uint32 const step = id - FIRST_HEALTH_CRITERION;
            CHECK(step < HEALTH_STEP_COUNT && of == FIRST_HEALTH + step && std::stoul(r[4]) == HEALTH_STEPS[step] && IsLevel19(of));
        }
        else if (goal == "BIGGER" || goal == "ONESHOT" || goal == "ENCHANTS" || goal == "BUFFS" || goal == "PAUSE" || goal == "GOLD" || goal == "HONOR" || goal == "REROLL19" || goal == "REROLL" || starts("WSG10:"))
            CHECK(SecondCriterion(of) == id && IsLevel19(of) == (of != HOUSE_ALWAYS_WINS));
        else if (goal == "FISH")
        {
            uint32 const step = id - FIRST_FISH_CRITERION;
            CHECK(step < FISH_STEP_COUNT && of == FIRST_FISHING + step && asset == MadeUpAsset(id) && std::stoul(r[4]) == FISH_STEPS[step]);
        }
        else if (goal == "LEVEL19")
            CHECK(IsLevel19(of));
        else
            CHECK(goal.empty() && !IsMadeUpAsset(asset) && !p);
        if (goal.empty())
            CHECK(!IsLevel19(of));
    }
    for (uint32 id = Journal::ZoneQuests::FIRST_META; id <= Journal::ZoneQuests::LAST_META; ++id)
        CHECK(next[id] == Journal::ZoneQuests::PartsOf(id).size());
    // A fixed number of recipes stands in the text; the ones worked out at each start name none.
    for (uint32 id = Journal::ProfessionGoals::FIRST; id <= Journal::ProfessionGoals::LAST; ++id)
    {
        Journal::ProfessionGoals::Goal const& g = Journal::ProfessionGoals::Of(id);
        std::string const& text = ach[id][10];
        if (g.what == Journal::ProfessionGoals::STEP || g.what == Journal::ProfessionGoals::BOOK)
            CHECK(text.find(std::to_string(g.count)) != std::string::npos);
        else if (Journal::ProfessionGoals::IsRecipes(g.what) && !g.count)
            CHECK(text.find_first_of("0123456789") == std::string::npos);
    }
    std::set<uint32> credited;
    for (Journal::Dungeons::Encounter const& e : Journal::Dungeons::SCRIPTED)
        credited.insert(e.criterion);
    for (Journal::Dungeons::Encounter const& e : Journal::Dungeons::EITHER)
        credited.insert(e.criterion);
    CHECK(credits == credited.size());
    std::printf("%zu achievements and %zu criteria checked\n", ach.size(), seen);
}

int main(int argc, char** argv)
{
    for (uint32 objective : OBJECTIVES)
        CHECK(std::string(ObjectiveName(objective)) != ObjectiveName(1));
    // Id and PlaceOf undo each other, no two places share an ID, and nothing else in the range has a place.
    std::set<uint32> ids;
    std::set<uint32> criteria;
    for (TeamId team : { TEAM_ALLIANCE, TEAM_HORDE })
        for (uint8 g = 0; g < GOAL_COUNT; ++g)
        {
            Goal const goal = Goal(g);
            for (uint8 cls = 0; cls <= 12; ++cls)
            {
                uint32 const id = Id(goal, cls, team);
                bool const real = cls == ALL_CLASSES || (cls <= 11 && cls != 10 && !(goal == GOAL_CLASSIC && cls == DEATH_KNIGHT));
                CHECK((id != 0) == real);
                CHECK((CriterionOf(goal, cls, team) != 0) == real);
                if (!id)
                    continue;
                CHECK(ids.insert(id).second);
                CHECK(criteria.insert(CriterionOf(goal, cls, team)).second);
                Place const place = PlaceOf(id);
                CHECK(place && place.goal == goal && place.classId == cls && place.team == team && place.IsAllClasses() == (cls == ALL_CLASSES));
                CHECK(IsOurs(id) && IsClassGoal(id) && IsChallenge(id) && !IsPvp(id) && !IsLevel19(id));
            }
            CHECK((ChallengeOf(goal) != 0) != (StageOf(goal) != 0));
        }
    CHECK(ids.size() == 2 * (10 * 11 - 1));
    for (uint32 id = 0; id <= 65535; ++id)
        CHECK(bool(PlaceOf(id)) == (ids.count(id) != 0));
    CHECK(!PlaceOf(60171) && !PlaceOf(60271) && !PlaceOf(60199) && !PlaceOf(FULL_RUN));
    CHECK(Id(GOAL_COUNT, 1, TEAM_ALLIANCE) == 0 && Id(GOAL_HARDCORE, 10, TEAM_ALLIANCE) == 0 && Id(GOAL_HARDCORE, 1, TEAM_NEUTRAL) == 0);

    // The range tests.
    CHECK(IsChallenge(60000) && IsChallenge(60006) && !IsChallenge(60007) && !IsChallenge(60010) && !IsChallenge(60046) && IsChallenge(FULL_RUN) && IsChallenge(60300) && IsChallenge(60321) && !IsChallenge(60322) && !IsChallenge(9300));
    CHECK(!IsOurs(60005) && !IsOurs(60017) && IsOurs(60018) && IsOurs(60046) && IsOurs(60047) && IsOurs(60056) && !IsOurs(60057) && !IsOurs(60099) && !IsChallenge(60047) && IsOurs(FULL_RUN) && IsOurs(60321) && IsOurs(60322) && IsOurs(60398) && IsOurs(60399) && IsOurs(60480) && IsOurs(60481) && IsOurs(60491) && IsOurs(60492) && IsOurs(60502) && !IsOurs(60503) && IsOurs(60550) && !IsOurs(60551) && !IsChallenge(60399));
    CHECK(!IsMadeUpAsset(7937) && !IsMadeUpAsset(900044) && IsMadeUpAsset(FULL_RUN_ASSET));
    CHECK(ObjectiveCriterion(SILITHYST_A, TEAM_ALLIANCE) == 60075 && ObjectiveCriterion(SILITHYST_H, TEAM_HORDE) == 60093 && ObjectiveCriterion(SILITHYST_H, TEAM_ALLIANCE) == 0 && ObjectiveCriterion(0, TEAM_HORDE) == 0);
    CHECK(FigureCriterion(2, TEAM_ALLIANCE) == 0 && FigureCriterion(5, TEAM_HORDE) == 0);

    if (argc > 2)
        CheckTables(argv[1], argv[2]);
    std::printf(failed ? "%d checks FAILED\n" : "goals_test: all checks passed\n", failed);
    return failed ? 1 : 0;
}
