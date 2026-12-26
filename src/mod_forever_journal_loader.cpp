/*
 * mod-forever-journal loader.
 *
 * AzerothCore looks up a loader symbol derived from the module's folder name: for folder
 * "mod-forever-journal" that symbol is exactly "Addmod_forever_journalScripts".
 * If you clone the repo under a different folder name, rename this function to match.
 *
 * Released under the MIT License.
 */

#include "JournalTofu.h"
#include "JournalTofuGoals.h"
#include "JournalTofuGoalsProfessions.h"
#include "JournalTofuGoalsQuests.h"
#include "JournalTofuIsland.h"
#include "JournalTofuPvpRank.h"
#include "JournalTofuWorld.h"

void AddJournalScripts();

void Addmod_forever_journalScripts()
{
    AddJournalScripts();
    // Tofu: the account-wide progress reads first, so they exist when the tabs register.
    AddJournalTofuAccount();
    AddJournalTofuSync();
    // Tofu: one per Tofu tab (JournalTofu.h).
    AddJournalTofuAchievements();
    AddJournalTofuStatistics();
    AddJournalTofuChallenges();
    AddJournalTofuGear();
    // Tofu: the Stable. After AddJournalScripts, whose startup builds the index and the eras, and whose talk hook (lore) runs before this one takes a stable master's menu.
    AddJournalTofuCollectStable();
    AddJournalTofuProfessions();
    // Tofu: World's Exploration map, Library, and Rares, Critters, and World Bosses. After AddJournalScripts, whose startup builds the index, the sources, and the quests.
    AddJournalTofuExplore();
    AddJournalTofuQuests();
    AddJournalTofuLibrary();
    AddJournalTofuBounty();
    AddJournalTofuPvp();
    // Tofu: the vanilla PvP rank award (PvP silo V7, JournalTofuPvpRank.h).
    AddJournalTofuPvpRank();
    // Tofu: the rules, counters, and grants of the server's own achievements (JournalTofuGoals.h).
    AddJournalTofuGoals();
    // Tofu: GM Island, Gizzlo, Asmongold, and the profession tomes and specializations (JournalTofuIsland.h).
    AddJournalTofuIsland();
    // Tofu: every quest of a zone, over the account (JournalTofuGoalsQuests.h). After AddJournalScripts, whose startup builds the quest index.
    AddJournalTofuGoalsQuests();
    // Tofu: the profession achievements (JournalTofuGoalsProfessions.h). After AddJournalTofuProfessions, whose startup lists the recipes.
    AddJournalTofuGoalsProfessions();
    AddJournalTofuRedirect();
    AddJournalTofuServer();
    AddJournalTofuPatches();
    AddJournalTofuStats();
    AddJournalTofuCollections();
    // Tofu: Fish caught counts only fish.
    AddJournalTofuFishing();
}
