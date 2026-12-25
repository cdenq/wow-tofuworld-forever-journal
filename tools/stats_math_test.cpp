// The arithmetic of the Character Stats tab (src/JournalTofuStatsMath.h). Run: g++ -std=c++20 -Wall -Wextra -I src tools/stats_math_test.cpp -o /tmp/stats_math_test && /tmp/stats_math_test ; expected: stats math test OK.
#include "JournalTofuStatsMath.h"
#include <cstdio>
#include <cstdlib>

static void Near(char const* what, float got, float want, float by = 0.01f)
{
    if (std::fabs(got - want) <= by)
        return;
    std::printf("%s: %f, not %f\n", what, got, want);
    std::exit(1);
}

int main()
{
    using namespace Journal::StatsMath;
    // A level 80 with full skill against a level 83 boss, a level 80 creature, and a level 80 player.
    Near("boss miss", PhysicalMiss(5.0f, false, -15, false, 0.0f), 8.0f);
    Near("boss dual wield miss", PhysicalMiss(5.0f, true, -15, false, 0.0f), 27.0f);
    Near("same level miss", PhysicalMiss(5.0f, false, 0, false, 0.0f), 5.0f);
    Near("player miss", PhysicalMiss(5.0f, false, 0, true, 0.0f), 5.0f);
    Near("capped", PhysicalMiss(5.0f, false, -15, false, 9.0f), 0.0f);
    Near("boss spell miss", SpellBaseMiss(3, 11.0f), 17.0f);
    Near("same level spell miss", SpellBaseMiss(0, 11.0f), 4.0f);
    Near("+2 spell miss", SpellBaseMiss(2, 11.0f), 6.0f);
    Near("boss crit", SkillCrit(15, false), -4.8f);
    Near("+2 crit", SkillCrit(10, false), -1.2f);
    Near("player crit", SkillCrit(140, true), -5.6f);
    Near("boss spell crit", LevelSpellCrit(3), -2.1f);
    Near("boss glancing", Glancing(15), 24.0f);
    Near("same level glancing", Glancing(0), 6.0f);
    Near("boss glancing kept", GlancingKept(3), 0.75f);
    Near("same level glancing kept", GlancingKept(0), 0.945f);
    Swing const s = RollSwing(8.0f, 6.5f, 14.0f, 5.0f, 24.0f, 50.0f);
    Near("crit pushed off the table", s.crit, 42.5f);
    Near("no normal hits left", s.hit, 0.0f);
    Near("boss armor", ArmorStops(10643.0f, 80.0f), 0.4113f, 0.0005f);
    Near("armor cap", ArmorStops(1000000.0f, 80.0f), 0.75f);
    Near("full penetration", ArmorAfterPenetration(10643.0f, 83.0f, 100.0f), 10643.0f - (10643.0f + 16635.0f) / 3.0f, 1.0f);
    Near("penetration of little armor", ArmorAfterPenetration(1000.0f, 80.0f, 100.0f), 0.0f);
    Near("over 100% penetration", ArmorAfterPenetration(10643.0f, 83.0f, 150.0f), ArmorAfterPenetration(10643.0f, 83.0f, 100.0f));
    Near("level resistance", AverageResist(15.0f, 80.0f), 15.0f / 415.0f, 0.0001f);
    Near("boss against resistance", AverageResist(130.0f, 83.0f), 130.0f / 636.5f, 0.0001f);
    Near("crit average", WithCrit(100.0f, 20.0f, 2.0f, 0.0f, 0.0f), 120.0f);
    Near("resilience", WithCrit(100.0f, 0.0f, 2.0f, 0.2f, 0.1f), 90.0f);
    Near("back to back", PerSecond(300.0f, 0.0f, 1.5f, 0.0f), 200.0f);
    Near("damage over time once per duration", PerSecond(0.0f, 1800.0f, 1.5f, 18.0f), 100.0f);
    std::puts("stats math test OK");
}
