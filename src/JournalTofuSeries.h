/*
 * mod-forever-journal, Tofu Worldview fork: achievement series, the steps toward one last achievement in order (Level 10 to 80, 100 to 1,500 battlegrounds won). This is their one home: the addon asks for them (ACHN) and the completion counts use FinalSteps. Core file (claude/cj/core.md).
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_SERIES_H
#define MOD_JOURNAL_TOFU_SERIES_H

#include "Define.h"
#include <string>
#include <vector>

class Player;

namespace Journal::Series
{
    // Every series of two or more steps, in order. A step only one faction can earn sits between the shared ones, both factions' versions side by side: a faction's series is the steps it can earn.
    std::vector<std::vector<uint32>> const& All();

    // The achievements of ids that stand for themselves: those in no series, and of each series only the last step in ids. ids: what one faction can earn.
    std::vector<uint32> FinalSteps(std::vector<uint32> const& ids);

    // ACHN:<req> -> ACHNR:<req>:<rows>, ACHND rows <id>,<id>,..., ACHNE
    void SendAll(Player* player, std::string const& req);
}

#endif
