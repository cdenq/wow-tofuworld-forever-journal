/*
 * mod-forever-journal, Tofu Worldview fork: achievement series (JournalTofuSeries.h).
 *
 * Most come from the achievements themselves: the parent field of Achievement.dbc and of the achievement_dbc table names the step before. The core doesn't load that field (DBCStructure.h, AchievementEntry), so it is read here, once, at the first request. EXTRA lists those the data leaves unlinked; the honor ranks are found by their criterion.
 *
 * Released under the MIT License.
 */

#include "JournalTofuSeries.h"
#include "Journal.h"
#include "AchievementMgr.h"
#include "DBCFileLoader.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "Field.h"
#include "Log.h"
#include "QueryResult.h"
#include "World.h"
#include <algorithm>
#include <map>
#include <mutex>
#include <set>
#include <unordered_map>
#include <utility>

namespace
{
    // Whole series, first step to last. A series here replaces every linked one it shares a step with, so it names all of that one's steps. 9300 to 9799: mod-retail-achievements; 60018 and up: JournalTofuGoals.h (the progression steps are no series: each is an achievement of its own); an id the server doesn't have is left out.
    std::vector<std::vector<uint32>> const EXTRA =
    {
        // Battlegrounds won, each battleground: Victory 1, Combatant 50 (Alliance, Horde), Veteran 100, Combatant 150 (Alliance, Horde)
        { 166, 9360, 9361, 167, 9372, 9373 },      // Warsong Gulch
        { 154, 9362, 9363, 155, 9374, 9375 },      // Arathi Basin
        { 218, 9364, 9365, 219, 9376, 9377 },      // Alterac Valley
        { 208, 9366, 9367, 209, 9378, 9379 },      // Eye of the Storm
        { 1308, 9368, 9369, 1309, 9380, 9381 },    // Strand of the Ancients
        { 3776, 9370, 9371, 3777, 9382, 9383 },    // Isle of Conquest
        // PvP kills: the stock and the retail steps, 1 to 100,000 (the internal repo's tools/tofu-achievements/kill_steps.tsv)
        { 238, 513, 9330, 515, 516, 9331, 512, 9332, 509, 9333, 9334, 239, 9335, 869, 9336, 870 },
        { 408, 1162 },                             // Hot Streak, Hotter Streak
        { 2090, 2093, 2092, 2091 },                // Challenger, Rival, Duelist, Gladiator
        { 389, 396 },                              // Gurubashi Arena Master, Grand Master
        { 60342, 60024, 60343, 60025 },            // map gankers: 1, 12, 30, and all
        { 60344, 60345, 60346, 60026 },            // assassins: 1, 6, 12, and all
        { 60347, 60348, 60349, 60481, 60482, 60027 },   // elites: 1, 5, 10, 25, 50, and all
        { 60350, 60351, 60352, 60353, 60354 },     // the same map ganker 5 to 100 times
        { 60355, 60356, 60357, 60358, 60359 },     // the same assassin
        { 60360, 60361, 60362, 60363, 60364 },     // the same solo elite
        { 60483, 60484, 60485, 60486 },            // elite squads: 1, 5, 10, and all
        { 60487, 60488, 60489, 60490, 60491 },     // the same squad 5 to 100 times
        { 60322, 60323, 60324, 60325, 60326 },     // health at level 19
        { 60327, 60328 },                          // The Bigger They Are, The Harder They Fall
        { 60039, 60040 },                          // Ten Paces, Turn, and Ten Paces, Draw
        { 116, 731, 732, 733, 734, 735 },          // Professional Journeyman to Grand Master, Working Day and Night
    };

    std::once_flag sBuildOnce;
    std::vector<std::vector<uint32>> sSeries;
    std::unordered_map<uint32, std::pair<std::size_t, std::size_t>> sPlace;    // achievement: its series and its step

    AchievementEntry const* Listed(uint32 id)
    {
        AchievementEntry const* a = sAchievementStore.LookupEntry(id);
        return a && !(a->flags & (ACHIEVEMENT_FLAG_HIDDEN | ACHIEVEMENT_FLAG_COUNTER)) ? a : nullptr;
    }

    // Adds the steps the server has and no earlier series holds.
    void Add(std::vector<uint32> const& ids)
    {
        std::vector<uint32> steps;
        for (uint32 id : ids)
            if (Listed(id) && !sPlace.count(id))
                steps.push_back(id);
        if (steps.size() < 2)
            return;
        for (std::size_t i = 0; i < steps.size(); ++i)
            sPlace[steps[i]] = { sSeries.size(), i };
        sSeries.push_back(std::move(steps));
    }

    // The step before each achievement that has one: the client file's, with the table's rows over it, as the core loads the rest.
    std::unordered_map<uint32, uint32> LoadParents()
    {
        constexpr uint32 COLUMNS = 62, ID = 0, PARENT = 3;
        std::unordered_map<uint32, uint32> parents;
        std::string const path = sWorld->GetDataPath() + "dbc/Achievement.dbc";
        std::string const format(COLUMNS, 'i');
        DBCFileLoader file;
        if (file.Load(path.c_str(), format.c_str()) && file.GetCols() == COLUMNS)
        {
            for (uint32 i = 0; i < file.GetNumRows(); ++i)
                parents[file.getRecord(i).getUInt(ID)] = file.getRecord(i).getUInt(PARENT);
        }
        else
            LOG_ERROR("module", "mod-forever-journal: can't read {}; the game's own achievement series are not grouped", path);
        if (QueryResult result = WorldDatabase.Query("SELECT `ID`, `Supercedes` FROM `achievement_dbc`"))
            do
            {
                Field* f = result->Fetch();
                parents[f[0].Get<uint32>()] = uint32(std::max<int32>(0, f[1].Get<int32>()));
            } while (result->NextRow());
        return parents;
    }

    void BuildNow()
    {
        for (std::vector<uint32> const& ids : EXTRA)
            Add(ids);

        // The honor ranks 1 to 14, a series per faction.
        std::map<int32, std::set<std::pair<uint32, uint32>>> ranks;
        for (uint32 id = 0; id < sAchievementCriteriaStore.GetNumRows(); ++id)
            if (AchievementCriteriaEntry const* c = sAchievementCriteriaStore.LookupEntry(id))
                if (c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_OWN_RANK)
                    if (AchievementEntry const* a = Listed(c->referredAchievement))
                        ranks[a->requiredFaction].insert({ c->own_rank.rank, a->ID });
        for (auto const& [faction, steps] : ranks)
        {
            std::vector<uint32> ids;
            for (auto const& [rank, id] : steps)
                ids.push_back(id);
            Add(ids);
        }

        // The links in the data, by how many steps come before.
        std::unordered_map<uint32, uint32> const parents = LoadParents();
        std::map<uint32, std::set<std::pair<uint32, uint32>>> linked;
        for (uint32 id = 0; id < sAchievementStore.GetNumRows(); ++id)
        {
            if (!Listed(id))
                continue;
            uint32 root = id, depth = 0;
            for (auto itr = parents.find(root); depth < 50 && itr != parents.end() && Listed(itr->second); itr = parents.find(root))
            {
                root = itr->second;
                ++depth;
            }
            linked[root].insert({ depth, id });
        }
        for (auto const& [root, steps] : linked)
        {
            std::vector<uint32> ids;
            for (auto const& [depth, id] : steps)
                ids.push_back(id);
            Add(ids);
        }
        LOG_INFO("module", "mod-forever-journal: {} achievement series", sSeries.size());
    }
}

namespace Journal::Series
{
    std::vector<std::vector<uint32>> const& All()
    {
        std::call_once(sBuildOnce, BuildNow);
        return sSeries;
    }

    std::vector<uint32> FinalSteps(std::vector<uint32> const& ids)
    {
        All();
        std::unordered_map<std::size_t, std::size_t> last;
        for (uint32 id : ids)
            if (auto itr = sPlace.find(id); itr != sPlace.end())
            {
                auto [entry, added] = last.try_emplace(itr->second.first, itr->second.second);
                if (!added)
                    entry->second = std::max(entry->second, itr->second.second);
            }
        std::vector<uint32> out;
        for (uint32 id : ids)
        {
            auto itr = sPlace.find(id);
            if (itr == sPlace.end() || last[itr->second.first] == itr->second.second)
                out.push_back(id);
        }
        return out;
    }

    void SendAll(Player* player, std::string const& req)
    {
        std::vector<std::string> rows;
        for (std::vector<uint32> const& steps : All())
        {
            std::string row;
            for (uint32 id : steps)
                row += (row.empty() ? "" : ",") + std::to_string(id);
            rows.push_back(row);
        }
        Send(player, "ACHNR:" + req + ":" + std::to_string(rows.size()));
        SendRows(player, "ACHND:" + req, rows);
        Send(player, "ACHNE:" + req);
    }
}
