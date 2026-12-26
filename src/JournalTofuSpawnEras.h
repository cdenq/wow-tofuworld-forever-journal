/*
 * mod-forever-journal, Tofu Worldview fork: when mod-individual-progression shows a spawn. Its npc_ipp_* and gobject_ipp_* scripts keep a spawn in the world but hide it from characters outside their stages, so a page that lists spawns asks here. The scripts' stages are ERA_SCRIPTS in JournalQuests.cpp.
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_SPAWN_ERAS_H
#define MOD_JOURNAL_TOFU_SPAWN_ERAS_H

#include "Define.h"
#include <utility>

namespace Journal::Quests
{
    // The stages a script id shows its creature or object at: from the first until the second, which is no longer one of them (255: for good). { 0, 255 } for every other script, and while era locks are off.
    std::pair<uint8, uint8> SpawnEras(uint32 scriptId);
}

#endif
