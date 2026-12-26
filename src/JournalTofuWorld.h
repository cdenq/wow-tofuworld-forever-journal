/*
 * mod-forever-journal, Tofu Worldview fork: what the open world tabs share with each other (Quests, the Exploration map, the Library, and Rares, Critters, and World Bosses).
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_WORLD_H
#define MOD_JOURNAL_TOFU_WORLD_H

#include "JournalAccount.h"
#include <string>
#include <vector>

class Player;
struct GameObjectTemplate;

namespace Journal::Quests
{
    // Someone (or something) that gives quests in a zone: kind C creature, G object. total: the quests of theirs a view lists there, left: those it has not done.
    struct GiverPin
    {
        char kind = 'C';
        uint32 entry = 0;
        std::string name;
        uint32 map = 0;
        float x = 0.0f;
        float y = 0.0f;
        uint32 total = 0;
        uint32 left = 0;
    };

    // The givers standing in a zone, of the quests Quests lists there by zone. The snapshot needs KIND_QUEST for every view but the character's own.
    std::vector<GiverPin> GiversIn(Player* player, Account::View view, Account::Snapshot const& snapshot, uint32 zoneId);

    // The zone a quest is listed under (0: none), and the TeamId that alone can do it (-1: both). False for a quest that is not listed.
    bool PlaceOf(uint32 questId, uint32& zone, int8& team);
}

namespace Journal::Lore
{
    // The first page a readable object shows (a book, plaque, or gravestone), 0 for any other object.
    uint32 PageOf(GameObjectTemplate const* info);
}

// Exploration (JournalTofuExplore.cpp) and the Library (JournalTofuLibrary.cpp); the loader calls them.
void AddJournalTofuExplore();
// Quests' sources for the page's right side, command QST (JournalQuests.cpp).
void AddJournalTofuQuests();
void AddJournalTofuLibrary();

#endif
