/*
 * mod-forever-journal, Tofu Worldview fork: what other files ask the Achievements tab (JournalTofuAchievements.cpp).
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_ACHIEVEMENTS_H
#define MOD_JOURNAL_TOFU_ACHIEVEMENTS_H

#include "Define.h"

struct AchievementEntry;

namespace Journal::Achievements
{
    // Adds the classes and races an achievement asks for, as its criteria's conditions say (bit 1 << (id - 1)); both stay 0 for one everybody can earn. After startup.
    void RestrictTo(AchievementEntry const* ach, uint32& classMask, uint32& raceMask);
}

#endif
