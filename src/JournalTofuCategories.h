/*
 * mod-forever-journal, Tofu Worldview fork: the Achievements page's own category tree, and which achievements it lists elsewhere than the client does. The data is the world tables tofu_achievement_category and tofu_achievement_place, written by the internal repo's tools/tofu-achievements/generate.py from categories.tsv, places.tsv, and the category of each achievement of ours; a category or a place is changed there, never here.
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_CATEGORIES_H
#define MOD_JOURNAL_TOFU_CATEGORIES_H

#include <string>

class Player;

namespace Journal::Categories
{
    // ACHG:<req> -> ACHGR:<req>:<rows>, ACHGD rows, ACHGE. No rows when the tables are missing or empty: the addon then shows the client's own categories.
    void SendAll(Player* player, std::string const& req);
}

#endif
