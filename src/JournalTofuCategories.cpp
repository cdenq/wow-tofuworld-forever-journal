/*
 * mod-forever-journal, Tofu Worldview fork: the Achievements page's own category tree (JournalTofuCategories.h).
 *
 *   ACHG:<req>  -> ACHGR:<req>:<rows>, ACHGD rows, ACHGE   (one of the ACH commands, dispatched by JournalTofuAchievements.cpp)
 *       row  C,<id>,<parent>,<counted>,<icon>,<name>,<tip>   a category, in the order shown, a parent before its children
 *            parent   0 at the top; counted: 1 when its achievements count toward the page's totals and points; icon: a file of Interface\Icons; tip: a line of its hover, - for none
 *       row  P,<category>,<first>,<last>                     the achievements first to last are listed in this category, whatever the client's own; one in no such row stays in its client category
 *
 * The tables are read once, at the first request, so a changed tree needs a restart.
 *
 * Released under the MIT License.
 */

#include "JournalTofuCategories.h"
#include "Journal.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "Field.h"
#include "Log.h"
#include "QueryResult.h"
#include <mutex>
#include <set>
#include <vector>

namespace
{
    std::vector<std::string> sRows;
    std::once_flag sOnce;

    // The core stops the server on a query that names a missing table, so both are looked up first.
    bool TablesExist()
    {
        return WorldDatabase.Query("SHOW TABLES LIKE 'tofu_achievement_category'") && WorldDatabase.Query("SHOW TABLES LIKE 'tofu_achievement_place'");
    }

    void Load()
    {
        if (!TablesExist())
        {
            LOG_ERROR("module", "mod-forever-journal: no achievement category tree (tables tofu_achievement_category and tofu_achievement_place of acore_world): Achievements shows the client's own categories");
            return;
        }
        std::set<uint32> categories;
        if (QueryResult result = WorldDatabase.Query("SELECT `id`, `parent`, `counted`, `icon`, `name`, `tip` FROM `tofu_achievement_category` ORDER BY `position`"))
        {
            do
            {
                Field* f = result->Fetch();
                uint32 const id = f[0].Get<uint16>();
                uint32 const parent = f[1].Get<uint16>();
                if (parent && !categories.count(parent))
                {
                    LOG_ERROR("module", "mod-forever-journal: achievement category {} is left out: its parent {} is not before it", id, parent);
                    continue;
                }
                categories.insert(id);
                sRows.push_back("C," + std::to_string(id) + "," + std::to_string(parent) + "," + (f[2].Get<uint8>() ? "1" : "0") + "," + Journal::Escape(f[3].Get<std::string>()) + "," + Journal::Escape(f[4].Get<std::string>()) + "," + Journal::Escape(f[5].Get<std::string>(), 140));
            } while (result->NextRow());
        }
        uint32 places = 0;
        std::string unknown;
        if (QueryResult result = WorldDatabase.Query("SELECT `achievement`, `category` FROM `tofu_achievement_place` ORDER BY `achievement`"))
        {
            uint32 first = 0, last = 0, category = 0;
            auto flush = [&]
            {
                if (first)
                    sRows.push_back("P," + std::to_string(category) + "," + std::to_string(first) + "," + std::to_string(last));
            };
            do
            {
                Field* f = result->Fetch();
                uint32 const id = f[0].Get<uint16>();
                uint32 const in = f[1].Get<uint16>();
                if (!sAchievementStore.LookupEntry(id) || !categories.count(in))
                {
                    unknown += (unknown.empty() ? "" : ", ") + std::to_string(id);
                    continue;
                }
                ++places;
                if (first && id == last + 1 && in == category)
                {
                    last = id;
                    continue;
                }
                flush();
                first = last = id;
                category = in;
            } while (result->NextRow());
            flush();
        }
        if (!unknown.empty())
            LOG_ERROR("module", "mod-forever-journal: achievements without a row in the achievement data or without their category, left where the client has them: {}", unknown);
        LOG_INFO("module", "mod-forever-journal: {} achievement categories, {} achievements placed", categories.size(), places);
    }
}

namespace Journal::Categories
{
    void SendAll(Player* player, std::string const& req)
    {
        std::call_once(sOnce, Load);
        Send(player, "ACHGR:" + req + ":" + std::to_string(sRows.size()));
        SendRows(player, "ACHGD:" + req, sRows);
        Send(player, "ACHGE:" + req);
    }
}
