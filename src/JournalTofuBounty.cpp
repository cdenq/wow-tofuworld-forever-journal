/*
 * mod-forever-journal, Tofu Worldview fork: World's Rares, Critters, and World Bosses tabs (keys rares, critters, and bosses; one tab, Bounty and then Rares and Critters, until 2026-12-26), server side (batch dec18-journal, T6). Addon side: addon/Journal/TofuBounty.lua.
 *
 * Three lists, each a checklist for the character:
 *
 *   Rares            every rare and rare elite (creature_template.rank 4 and 2) players can reach: a spawn on an open map or in an instance the journal lists, or a summon by something they can reach (SmartAI, a summon group, an item, a boss or script the journal knows of)
 *   World bosses     every boss-rank creature (creature_template.rank 3) with a reachable open-world spawn whose faction is hostile to every player (so the faction leaders and friendly city NPCs are not in it)
 *   Critters         every critter (creature_template.type 8) players can reach, by spawn or by a SmartAI or summon group summon (companion pets have neither, so they stay out); one row per creature entry
 *
 * The faction bosses (JournalTofuPvpBosses.h) are recorded and placed here too, but listed only by PvP's Cities (Chris, 2026-12-24): they are in no group, total, or search answer of this tab.
 *
 * Grouped by where they are: open world by continent and zone, dungeons and raids by instance. A creature that lives in several zones is in each of their groups and counted once in the totals. Difficulty versions count as their normal creature.
 *
 * Kills are recorded from install in mod_forever_journal_tofu_bounty_kill (characters database) by OnPlayerCreatureKillCredit, for the credited player and every group member that gets the kill credit the way KillRewarder gives it (on the map, at group reward distance, alive or without a corpse). /love on a listed critter is recorded there too (first_love). Earlier kills and loves come from the achievement criteria that name the creature (Bloody Rare, Frostbitten, For the Horde, For the Alliance, the two squirrel /love achievements, and any other), read live from the character's achievements, never stored. Random and addclass bots are never recorded.
 *
 * View: C the character (also when it is left out), A and H the account's characters of that faction, E the whole account (Journal::Account::View). Rares and critters count once for the account, a world boss once for each faction, so twice on E; a creature a faction can't attack is not in that faction's views (Chris, 2026-12-26).
 *
 *   BTY:<req>[:<view>]               -> BTYR:<req>:<groups>:<rares>:<rares killed>:0:0:<critters>:<critters loved>:<critters killed>:<world bosses>:<world bosses killed>, BTYD rows, BTYE (the two zeros were the faction leaders' counts; kept, so an addon of another version reads the rest right)
 *       row  G,<group>,<section>,<where>,<instance or zone>,<era>,<total>,<killed>,<loved>,<label>,<parent>
 *            section  R rares, W world bosses, C critters
 *            where    O open world (label: zone, parent: continent), I instance (its journal instance id), S summoned with no known place
 *   BTYG:<req>:<group>[:<view>]      -> BTYGR:<req>:<group>:<rows>, BTYGD rows, BTYGE        the group's creatures
 *   BTYF:<req>:<text>[:<view>[:<section>]] -> BTYFR:<req>:<rows>, BTYFD rows, BTYFE          search by name or entry, at most 100, in one section or in all
 *       row  <group>,<entry>,<rank>,<min level>,<max level>,<era>,<state>,<kills>,<last kill>,<first love>,<spawns here>,<spawns>,<summoned>,<name>,<areas>,<killed first by>,<when>,<loved first by>,<when>
 *            state    0x1 killed (recorded), 0x2 killed (achievement), 0x4 loved (recorded), 0x8 loved (achievement), 0x10 an Alliance character killed it, 0x20 a Horde one did
 *            kills, last kill, first love: the player's own character's; who was first ("-", 0 when unknown) is not sent for the view C
 *            summoned 1 when it has no spawn of its own in this group (it is summoned there)
 *            areas    the subzones it spawns in here, most spawns first, or how it is summoned
 *   BTYW:<req>:<entry>:<group>       -> BTYWR:<req>:<entry>:<rows>:<how it is summoned>, BTYWD rows, BTYWE    its spots in the group (0: all), at most 60
 *       row  <index>,<map>,<x x10>,<y x10>,<zone>,<area>    (x, y: zone map coordinates, -1 when unknown)
 *   BTYM:<req>:<entry>:<group>:<index> -> BTYMR:<req>:<ok|none>:<where>, BTYME              flags that spot on the map (group 0 for a faction boss)
 *
 * Released under the MIT License.
 */

#include "Journal.h"
#include "JournalAccount.h"
#include "JournalSources.h"
#include "JournalTofu.h"
#include "JournalTofuPvpBosses.h"
#include "AchievementMgr.h"
#include "Creature.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "DisableMgr.h"
#include "GameTime.h"
#include "Group.h"
#include "Log.h"
#include "MapMgr.h"
#include "ObjectAccessor.h"
#include "ObjectMgr.h"
#include "Player.h"
#include "ScriptMgr.h"
#include "SpellInfo.h"
#include "SpellMgr.h"
#include "StringFormat.h"
#include "World.h"
#include <algorithm>
#include <cmath>
#include <functional>
#include <map>
#include <mutex>
#include <set>
#include <tuple>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#if __has_include("RandomPlayerbotMgr.h")
#include "RandomPlayerbotMgr.h"
#define TOFU_BOUNTY_HAS_PLAYERBOTS 1
#endif

namespace
{
    using namespace Journal;

    constexpr char SECTION_RARE = 'R';
    constexpr char SECTION_LEADER = 'L'; // PvP's faction bosses: recorded and placed, never listed here
    constexpr char SECTION_CRITTER = 'C';
    constexpr char SECTION_WORLD_BOSS = 'W';

    constexpr char WHERE_OPEN = 'O';
    constexpr char WHERE_INSTANCE = 'I';
    constexpr char WHERE_SUMMONED = 'S';

    constexpr uint8 STATE_KILLED = 0x1;
    constexpr uint8 STATE_KILLED_ACH = 0x2;
    constexpr uint8 STATE_LOVED = 0x4;
    constexpr uint8 STATE_LOVED_ACH = 0x8;
    constexpr uint8 STATE_KILLED_ALLIANCE = 0x10; // a character of that faction killed it, by its record or its achievements
    constexpr uint8 STATE_KILLED_HORDE = 0x20;

    constexpr uint32 GM_ISLAND_ZONE = 876;
    constexpr std::size_t MAX_SPOTS_SENT = 60;
    constexpr std::size_t MAX_SEARCH = 100;
    constexpr std::size_t SUMMONER_SPOTS = 16; // spots kept per summoner

    bool IsOpenMap(uint32 map)
    {
        return map == 0 || map == 1 || map == 530 || map == 571 || map == 609;
    }

    struct Spot
    {
        uint32 map = 0;
        uint32 zone = 0;
        uint32 area = 0;
        float x = 0.0f;
        float y = 0.0f;
    };

    // Who summons a creature that has no spawn of its own.
    struct Summoner
    {
        char kind = 'U';    // U creature, O game object, M map (a summon group of the map itself)
        uint32 id = 0;
    };

    // ---- filled at startup (OnStartup, while the map files may be read for zones) ---------------

    struct Candidate
    {
        char section = SECTION_RARE;
        std::vector<Spot> spots;
        std::vector<Summoner> summoners;
    };

    std::unordered_map<uint32, uint32> sBaseOf;             // difficulty entry -> its normal entry
    std::unordered_map<uint32, Candidate> sCandidates;      // normal entry -> what it is and where it spawns
    std::unordered_map<uint32, std::vector<Spot>> sSummonerSpots; // 'U' entries and ('O' entries | 0x80000000)
    std::unordered_set<uint32> sDisabledMaps;

    // ---- built on the first request (the journal index and the era helpers are ready then) ------

    struct Placement
    {
        uint32 group = 0;
        std::vector<uint32> spots;      // indexes into Entry::spots (its own spots in this group)
        bool summoned = false;          // in this group through its summoner, not a spawn of its own
        std::string areas;              // subzones here, most spawns first, or how it is summoned
    };

    struct Entry
    {
        uint32 entry = 0;
        char section = SECTION_RARE;
        uint8 rank = 0;
        uint8 minLevel = 0;
        uint8 maxLevel = 0;
        bool alliance = true;           // each faction can attack it
        bool horde = true;
        std::string name;
        std::vector<Spot> spots;        // its own spots on reachable maps
        std::vector<Spot> summonSpots;  // where its summoners are, when it has no spot of its own
        std::string how;                // how it is summoned, when it has no spot of its own
        std::vector<Placement> placements;
    };

    struct GroupData
    {
        uint32 id = 0;
        char section = SECTION_RARE;
        char where = WHERE_OPEN;
        uint32 map = 0;
        uint32 zone = 0;
        uint32 instance = 0;
        uint8 era = 0;
        std::string label;
        std::string parent;
        std::vector<uint32> members;    // indexes into sEntries
    };

    bool sBuilt = false;
    std::vector<Entry> sEntries;
    std::unordered_map<uint32, uint32> sEntryIndex;         // creature entry -> index into sEntries
    std::vector<GroupData> sGroups;                         // sGroups[id - 1]
    std::unordered_map<uint32, std::vector<AchievementCriteriaEntry const*>> sKillCriteria;
    std::unordered_map<uint32, std::vector<AchievementCriteriaEntry const*>> sLoveCriteria;

    // ---- the characters' records -----------------------------------------------------------------

    struct Record
    {
        uint32 kills = 0;
        uint32 firstKill = 0;
        uint32 lastKill = 0;
        uint32 firstLove = 0;
    };

    struct First
    {
        std::string name;
        uint32 date = 0;
    };

    std::mutex sRecordLock; // kill credit runs on map threads
    std::unordered_map<uint32, std::unordered_map<uint32, Record>> sRecords; // character guid -> entry -> record

    // ---- helpers ---------------------------------------------------------------------------------

    uint32 BaseOf(uint32 entry)
    {
        auto itr = sBaseOf.find(entry);
        return itr == sBaseOf.end() ? entry : itr->second;
    }

    bool Tracked(Player* player)
    {
        if (!player)
            return false;
#ifdef TOFU_BOUNTY_HAS_PLAYERBOTS
        if (sRandomPlayerbotMgr.IsRandomBot(player) || sRandomPlayerbotMgr.IsAddclassBot(player))
            return false;
#endif
        return true;
    }

    bool Unlisted(std::string const& name)
    {
        std::string lower = Lower(name);
        for (char const* mark : { "unused", "[ph]", "(ph)", "zzold", "(dnd)", "[dnd]", " test ", "(test)", "[test]" })
            if (lower.find(mark) != std::string::npos)
                return true;
        for (char const* start : { "zz", "test ", "dnd " })
            if (lower.rfind(start, 0) == 0)
                return true;
        return name.empty() || name[0] == '[';
    }

    std::string ContinentName(uint32 map, uint32 zone)
    {
        switch (zone)
        {
            case 3430: case 3433: case 3487: case 4080: // Eversong Woods, Ghostlands, Silvermoon, Isle of Quel'Danas
                return "Eastern Kingdoms";
            case 3524: case 3525: case 3557:            // Azuremyst Isle, Bloodmyst Isle, the Exodar
                return "Kalimdor";
            default:
                break;
        }
        switch (map)
        {
            case 0: case 609: return "Eastern Kingdoms";
            case 1: return "Kalimdor";
            case 530: return "Outland";
            case 571: return "Northrend";
            default: return Index::MapName(map);
        }
    }

    uint8 ContinentOrder(std::string const& name)
    {
        if (name == "Eastern Kingdoms") return 0;
        if (name == "Kalimdor") return 1;
        if (name == "Outland") return 2;
        if (name == "Northrend") return 3;
        return 4;
    }

    void BumpLoop()
    {
        static uint32 computed = 0;
        if (++computed % 50 == 0)
            ++World::m_worldLoopCounter;
    }

    // ---- startup -----------------------------------------------------------------------------------

    void LoadDisabledMaps()
    {
        sDisabledMaps.clear();
        if (QueryResult result = WorldDatabase.Query("SELECT CAST(entry AS UNSIGNED) FROM disables WHERE sourceType = {}", uint32(DISABLE_TYPE_MAP)))
        {
            do
                sDisabledMaps.insert(result->Fetch()[0].Get<uint32>());
            while (result->NextRow());
        }
    }

    // Who summons each creature through SmartAI (action 12) or a summon group.
    std::unordered_map<uint32, std::vector<Summoner>> LoadSummoners()
    {
        std::unordered_map<uint32, std::vector<Summoner>> out;
        std::unordered_map<uint32, uint32> spawnEntry; // creature spawn guid -> entry, for per-spawn SmartAI
        for (auto const& [spawnId, data] : sObjectMgr->GetAllCreatureData())
            spawnEntry[uint32(spawnId)] = data.id;
        std::unordered_map<uint32, uint32> objectSpawnEntry;
        for (auto const& [spawnId, data] : sObjectMgr->GetAllGOData())
            objectSpawnEntry[uint32(spawnId)] = data.id;

        if (QueryResult result = WorldDatabase.Query("SELECT CAST(entryorguid AS SIGNED), CAST(source_type AS UNSIGNED), CAST(action_param1 AS UNSIGNED) "
            "FROM smart_scripts WHERE action_type = 12"))
        {
            do
            {
                Field* f = result->Fetch();
                int64 source = f[0].Get<int64>();
                uint32 type = f[1].Get<uint32>();
                uint32 summoned = BaseOf(f[2].Get<uint32>());
                Summoner s;
                if (type == 0)          // creature: an entry, or minus a spawn
                {
                    s.kind = 'U';
                    if (source < 0)
                    {
                        auto itr = spawnEntry.find(uint32(-source));
                        if (itr == spawnEntry.end())
                            continue;
                        s.id = itr->second;
                    }
                    else
                        s.id = uint32(source);
                }
                else if (type == 1)     // game object
                {
                    s.kind = 'O';
                    if (source < 0)
                    {
                        auto itr = objectSpawnEntry.find(uint32(-source));
                        if (itr == objectSpawnEntry.end())
                            continue;
                        s.id = itr->second;
                    }
                    else
                        s.id = uint32(source);
                }
                else if (type == 9 && source > 0) // timed action list: AzerothCore names them <creature entry> x 100 + n
                {
                    s.kind = 'U';
                    s.id = uint32(source / 100);
                }
                else
                    continue;
                if (s.id && summoned)
                    out[summoned].push_back(s);
            } while (result->NextRow());
        }

        if (QueryResult result = WorldDatabase.Query("SELECT CAST(summonerId AS UNSIGNED), CAST(summonerType AS UNSIGNED), CAST(entry AS UNSIGNED) FROM creature_summon_groups"))
        {
            do
            {
                Field* f = result->Fetch();
                uint32 type = f[1].Get<uint32>();
                Summoner s;
                s.kind = type == 0 ? 'U' : type == 1 ? 'O' : 'M';
                s.id = f[0].Get<uint32>();
                if (uint32 summoned = BaseOf(f[2].Get<uint32>()))
                    out[summoned].push_back(s);
            } while (result->NextRow());
        }
        return out;
    }

    // A spawn players can reach, with its zone and area. False for spawns on test and unused maps,
    // maps turned off in `disables`, GM Island, and spawns that never appear (spawnMask 0).
    bool ReachableSpot(SpawnData const& data, std::unordered_map<uint32, std::pair<uint32, uint32>> const& savedZones, Spot& out)
    {
        if (!data.spawnMask || sDisabledMaps.count(data.mapid))
            return false;
        MapEntry const* map = sMapStore.LookupEntry(data.mapid);
        if (!map)
            return false;
        bool open = IsOpenMap(data.mapid);
        if (!open && !map->Instanceable())
            return false;
        out.map = data.mapid;
        out.x = data.posX;
        out.y = data.posY;
        out.zone = 0;
        out.area = 0;
        auto saved = savedZones.find(uint32(data.spawnId));
        if (saved != savedZones.end())
        {
            out.zone = saved->second.first;
            out.area = saved->second.second;
        }
        else if (open)
        {
            sMapMgr->GetZoneAndAreaId(PHASEMASK_NORMAL, out.zone, out.area, data.mapid, data.posX, data.posY, data.posZ);
            BumpLoop();
        }
        return !(open && out.zone == GM_ISLAND_ZONE);
    }

    // A faction that attacks players of both teams (world bosses), not one team's leaders or a city's own NPCs.
    bool HostileToAllPlayers(uint32 factionTemplate)
    {
        FactionTemplateEntry const* ft = sFactionTemplateStore.LookupEntry(factionTemplate);
        return ft && (ft->IsHostileToPlayers() || (ft->IsHostileToAlliancePlayers() && ft->IsHostileToHordePlayers()));
    }

    void LoadCandidates()
    {
        sBaseOf.clear();
        sCandidates.clear();
        sSummonerSpots.clear();
        LoadDisabledMaps();

        CreatureTemplateContainer const* templates = sObjectMgr->GetCreatureTemplates();
        for (auto const& [entry, t] : *templates)
            for (uint32 variant : t.DifficultyEntry)
                if (variant && variant != entry)
                    sBaseOf[variant] = entry;

        for (auto const& [entry, t] : *templates)
        {
            if (sBaseOf.count(entry) || Unlisted(t.Name))
                continue;
            if (t.rank == CREATURE_ELITE_RARE || t.rank == CREATURE_ELITE_RAREELITE)
                sCandidates[entry].section = SECTION_RARE;
            else if (t.rank == CREATURE_ELITE_WORLDBOSS && HostileToAllPlayers(t.faction))
                sCandidates[entry].section = SECTION_WORLD_BOSS;
            else if (t.type == CREATURE_TYPE_CRITTER && !(t.unit_flags & UNIT_FLAG_NOT_SELECTABLE) && !(t.flags_extra & CREATURE_FLAG_EXTRA_TRIGGER))
                sCandidates[entry].section = SECTION_CRITTER;
        }
        for (uint32 entry : PvpBosses::Entries())
        {
            if (sObjectMgr->GetCreatureTemplate(entry))
                sCandidates[entry].section = SECTION_LEADER;
            else
                LOG_ERROR("module", "mod-forever-journal: Bounty: faction boss {} has no creature_template row", entry);
        }

        // Zones the world database already knows (the Directory saves them), so fewer spots read the map files.
        std::unordered_map<uint32, std::pair<uint32, uint32>> savedZones;
        if (QueryResult result = WorldDatabase.Query("SELECT CAST(guid AS UNSIGNED), CAST(zoneId AS UNSIGNED), CAST(areaId AS UNSIGNED) FROM creature WHERE zoneId <> 0"))
        {
            do
            {
                Field* f = result->Fetch();
                savedZones[f[0].Get<uint32>()] = { f[1].Get<uint32>(), f[2].Get<uint32>() };
            } while (result->NextRow());
        }

        // Summoners of candidates that may have no spawn of their own.
        std::unordered_map<uint32, std::vector<Summoner>> summoners = LoadSummoners();
        std::unordered_set<uint32> summonerCreatures;
        std::unordered_set<uint32> summonerObjects;
        for (auto& [entry, c] : sCandidates)
        {
            auto itr = summoners.find(entry);
            if (itr == summoners.end())
                continue;
            c.summoners = itr->second;
            for (Summoner const& s : c.summoners)
            {
                if (s.kind == 'U')
                    summonerCreatures.insert(s.id);
                else if (s.kind == 'O')
                    summonerObjects.insert(s.id);
            }
        }

        for (auto const& [spawnId, data] : sObjectMgr->GetAllCreatureData())
        {
            for (uint32 id : { data.id, data.id2, data.id3 })
            {
                if (!id)
                    continue;
                uint32 base = BaseOf(id);
                auto c = sCandidates.find(base);
                bool summoner = summonerCreatures.count(id) > 0;
                if (c == sCandidates.end() && !summoner)
                    continue;
                Spot spot;
                if (!ReachableSpot(data, savedZones, spot))
                    continue;
                if (c != sCandidates.end())
                    c->second.spots.push_back(spot);
                if (summoner)
                {
                    std::vector<Spot>& list = sSummonerSpots[id];
                    if (list.size() < SUMMONER_SPOTS)
                        list.push_back(spot);
                }
            }
        }
        for (auto const& [spawnId, data] : sObjectMgr->GetAllGOData())
        {
            if (!summonerObjects.count(data.id))
                continue;
            std::vector<Spot>& list = sSummonerSpots[data.id | 0x80000000u];
            if (list.size() >= SUMMONER_SPOTS)
                continue;
            Spot spot;
            if (ReachableSpot(data, savedZones, spot))
                list.push_back(spot);
        }
        LOG_INFO("module", "mod-forever-journal: Bounty: {} candidate rares, world bosses, faction bosses and critters", sCandidates.size());
    }

    // ---- the first request -------------------------------------------------------------------------

    // A spot on an open map, or in an instance the journal lists (battlegrounds and unused instances are not).
    bool Reachable(Spot const& s)
    {
        Index::Place place;
        return IsOpenMap(s.map) || Index::FindInstanceOnMap(s.map, place);
    }

    // Items whose use summons the creature: "Use <item>".
    std::unordered_map<uint32, std::string> ItemSummons(std::unordered_set<uint32> const& wanted)
    {
        std::unordered_map<uint32, uint32> bySpell; // summon spell -> creature
        for (uint32 i = 0; i < sSpellMgr->GetSpellInfoStoreSize(); ++i)
            if (SpellInfo const* spell = sSpellMgr->GetSpellInfo(i))
                for (SpellEffectInfo const& eff : spell->Effects)
                    if (eff.Effect == SPELL_EFFECT_SUMMON && eff.MiscValue > 0 && wanted.count(BaseOf(uint32(eff.MiscValue))))
                        bySpell[i] = BaseOf(uint32(eff.MiscValue));
        std::unordered_map<uint32, std::string> out;
        if (bySpell.empty())
            return out;
        for (auto const& [itemId, item] : *sObjectMgr->GetItemTemplateStore())
            for (auto const& s : item.Spells)
                if (s.SpellId > 0)
                {
                    auto itr = bySpell.find(uint32(s.SpellId));
                    if (itr != bySpell.end() && !out.count(itr->second))
                        out[itr->second] = "Use " + item.Name1;
                }
        return out;
    }

    std::string SummonerName(Summoner const& s)
    {
        if (s.kind == 'U')
            if (CreatureTemplate const* t = sObjectMgr->GetCreatureTemplate(s.id))
                return t->Name;
        if (s.kind == 'O')
            if (GameObjectTemplate const* t = sObjectMgr->GetGameObjectTemplate(s.id))
                return t->name;
        if (s.kind == 'M')
            return Index::MapName(s.id);
        return "";
    }

    // The subzones of a set of spots, most spots first: "Goldshire, Crystal Lake (+3 more)".
    std::string AreaList(std::vector<Spot> const& spots, std::vector<uint32> const& indexes)
    {
        std::map<uint32, uint32> counts;
        for (uint32 i : indexes)
        {
            Spot const& s = spots[i];
            uint32 area = s.area && s.area != s.zone ? s.area : 0;
            ++counts[area];
        }
        std::vector<std::pair<uint32, uint32>> ordered(counts.begin(), counts.end());
        std::stable_sort(ordered.begin(), ordered.end(), [](auto const& a, auto const& b) { return a.second > b.second; });
        std::string out;
        uint32 shown = 0;
        for (auto const& [area, n] : ordered)
        {
            if (!area)
                continue;
            if (shown == 2)
            {
                out += Acore::StringFormat(" (+{} more)", ordered.size() - shown - (counts.count(0) ? 1 : 0));
                break;
            }
            std::string name = Index::AreaName(area);
            if (name.empty())
                continue;
            if (!out.empty())
                out += ", ";
            out += name;
            ++shown;
        }
        return out;
    }

    uint32 GroupFor(std::map<std::tuple<char, char, uint32>, uint32>& keys, char section, Spot const& spot)
    {
        char where = WHERE_OPEN;
        uint32 key = spot.zone;
        Index::Place place;
        if (!IsOpenMap(spot.map))
        {
            if (!Index::FindInstanceOnMap(spot.map, place))
                return 0;
            where = WHERE_INSTANCE;
            key = place.instance;
        }
        auto itr = keys.find({ section, where, key });
        if (itr != keys.end())
            return itr->second;

        GroupData g;
        g.id = uint32(sGroups.size() + 1);
        g.section = section;
        g.where = where;
        g.map = spot.map;
        if (where == WHERE_INSTANCE)
        {
            g.instance = place.instance;
            g.era = Era::Map(spot.map);
            g.label = place.name;
            g.parent = "Dungeons and raids";
        }
        else
        {
            g.zone = spot.zone;
            g.era = Era::Zone(spot.map, spot.zone);
            g.parent = ContinentName(spot.map, spot.zone);
            g.label = spot.zone ? Index::AreaName(spot.zone) : "";
            if (g.label.empty())
                g.label = g.parent + ", zone unknown";
        }
        sGroups.push_back(g);
        keys[{ section, where, key }] = g.id;
        return g.id;
    }

    uint32 SummonedGroup(std::map<std::tuple<char, char, uint32>, uint32>& keys, char section)
    {
        auto itr = keys.find({ section, WHERE_SUMMONED, 0 });
        if (itr != keys.end())
            return itr->second;
        GroupData g;
        g.id = uint32(sGroups.size() + 1);
        g.section = section;
        g.where = WHERE_SUMMONED;
        g.label = "Summoned, place unknown";
        g.parent = "Summoned";
        sGroups.push_back(g);
        keys[{ section, WHERE_SUMMONED, 0 }] = g.id;
        return g.id;
    }

    void Place(Entry& e, uint32 index, std::map<std::tuple<char, char, uint32>, uint32>& keys)
    {
        if (e.section == SECTION_LEADER)
        {
            // In no group: one placement that only the map flag (BTYM with group 0) reads.
            Placement p;
            for (uint32 i = 0; i < e.spots.size(); ++i)
                p.spots.push_back(i);
            e.placements.push_back(std::move(p));
            return;
        }
        std::map<uint32, Placement> byGroup;
        for (uint32 i = 0; i < e.spots.size(); ++i)
            if (uint32 group = GroupFor(keys, e.section, e.spots[i]))
            {
                Placement& p = byGroup[group];
                p.group = group;
                p.spots.push_back(i);
            }
        for (auto& [group, p] : byGroup)
            p.areas = AreaList(e.spots, p.spots);

        if (byGroup.empty())
        {
            // No spot of its own: where its summoners are, else the summoned list.
            for (Spot const& s : e.summonSpots)
                if (uint32 group = GroupFor(keys, e.section, s))
                {
                    Placement& p = byGroup[group];
                    p.group = group;
                    p.summoned = true;
                    p.areas = e.how;
                }
            if (byGroup.empty())
            {
                Index::Place boss;
                uint32 group = 0;
                if (Index::FindBossOf(e.entry, boss))
                {
                    // A boss's own add or summon: under its instance.
                    for (GroupData const& g : sGroups)
                        if (g.section == e.section && g.where == WHERE_INSTANCE && g.instance == boss.instance)
                            group = g.id;
                    if (!group)
                    {
                        GroupData g;
                        g.id = uint32(sGroups.size() + 1);
                        g.section = e.section;
                        g.where = WHERE_INSTANCE;
                        g.instance = boss.instance;
                        g.label = boss.name;
                        g.parent = "Dungeons and raids";
                        sGroups.push_back(g);
                        keys[{ e.section, WHERE_INSTANCE, boss.instance }] = g.id;
                        group = g.id;
                    }
                }
                else
                    group = SummonedGroup(keys, e.section);
                Placement& p = byGroup[group];
                p.group = group;
                p.summoned = true;
                p.areas = e.how;
            }
        }

        for (auto& [group, p] : byGroup)
        {
            sGroups[group - 1].members.push_back(index);
            e.placements.push_back(std::move(p));
        }
    }

    void LoadLoveCriteria()
    {
        std::unordered_map<uint32, std::vector<uint32>> creaturesOf; // criterion -> creatures it asks for
        if (QueryResult result = WorldDatabase.Query("SELECT CAST(criteria_id AS UNSIGNED), CAST(value1 AS UNSIGNED) FROM achievement_criteria_data WHERE type = {}",
            uint32(ACHIEVEMENT_CRITERIA_DATA_TYPE_T_CREATURE)))
        {
            do
            {
                Field* f = result->Fetch();
                creaturesOf[f[0].Get<uint32>()].push_back(f[1].Get<uint32>());
            } while (result->NextRow());
        }
        for (uint32 i = 0; i < sAchievementCriteriaStore.GetNumRows(); ++i)
        {
            AchievementCriteriaEntry const* c = sAchievementCriteriaStore.LookupEntry(i);
            if (!c)
                continue;
            if (c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_KILL_CREATURE)
            {
                uint32 base = BaseOf(c->kill_creature.creatureID);
                if (sEntryIndex.count(base))
                    sKillCriteria[base].push_back(c);
            }
            else if (c->requiredType == ACHIEVEMENT_CRITERIA_TYPE_DO_EMOTE && c->do_emote.emoteID == TEXT_EMOTE_LOVE)
            {
                auto itr = creaturesOf.find(c->ID);
                if (itr == creaturesOf.end())
                    continue;
                for (uint32 creature : itr->second)
                {
                    uint32 base = BaseOf(creature);
                    if (sEntryIndex.count(base))
                        sLoveCriteria[base].push_back(c);
                }
            }
        }
    }

    void Build()
    {
        sBuilt = true;
        sEntries.clear();
        sEntryIndex.clear();
        sGroups.clear();
        sKillCriteria.clear();
        sLoveCriteria.clear();

        std::unordered_set<uint32> noSpot;
        for (auto const& [entry, c] : sCandidates)
            if (std::none_of(c.spots.begin(), c.spots.end(), Reachable))
                noSpot.insert(entry);
        std::unordered_map<uint32, std::string> items = ItemSummons(noSpot);

        std::vector<uint32> order;
        for (auto const& [entry, c] : sCandidates)
            order.push_back(entry);
        std::sort(order.begin(), order.end());

        for (uint32 entry : order)
        {
            Candidate const& c = sCandidates[entry];
            CreatureTemplate const* t = sObjectMgr->GetCreatureTemplate(entry);
            if (!t)
                continue;
            Entry e;
            e.entry = entry;
            e.section = c.section;
            e.rank = uint8(t->rank);
            e.minLevel = t->minlevel;
            e.maxLevel = t->maxlevel;
            e.name = t->Name;
            if (FactionTemplateEntry const* ft = sFactionTemplateStore.LookupEntry(t->faction))
            {
                e.alliance = !(ft->friendlyMask & FACTION_MASK_ALLIANCE);
                e.horde = !(ft->friendlyMask & FACTION_MASK_HORDE);
            }
            for (Spot const& s : c.spots)
                if (Reachable(s) && (c.section != SECTION_WORLD_BOSS || IsOpenMap(s.map)))
                    e.spots.push_back(s);
            if (e.spots.empty() && c.section == SECTION_WORLD_BOSS)
                continue; // a raid boss, or one no player can reach

            if (e.spots.empty())
            {
                // Reachable only through a summoner players can reach.
                std::vector<std::string> names;
                for (Summoner const& s : c.summoners)
                {
                    std::vector<Spot> const* spots = nullptr;
                    if (s.kind == 'U' || s.kind == 'O')
                    {
                        auto itr = sSummonerSpots.find(s.kind == 'O' ? (s.id | 0x80000000u) : s.id);
                        if (itr != sSummonerSpots.end())
                            spots = &itr->second;
                    }
                    Index::Place summonPlace;
                    if (s.kind == 'M' && Index::FindInstanceOnMap(s.id, summonPlace))
                    {
                        Spot spot;
                        spot.map = s.id;
                        e.summonSpots.push_back(spot);
                        names.push_back(Index::MapName(s.id));
                        continue;
                    }
                    if (!spots)
                        continue;
                    std::size_t before = e.summonSpots.size();
                    for (Spot const& sp : *spots)
                        if (Reachable(sp))
                            e.summonSpots.push_back(sp);
                    if (e.summonSpots.size() == before)
                        continue;
                    std::string name = SummonerName(s);
                    if (!name.empty() && std::find(names.begin(), names.end(), name) == names.end())
                        names.push_back(name);
                }
                if (!names.empty())
                    e.how = "Summoned by " + names.front() + (names.size() > 1 ? Acore::StringFormat(" (+{} more)", names.size() - 1) : "");
                else if (e.section == SECTION_RARE && items.count(entry))
                    e.how = "Summoned: " + items[entry];
                else if (e.section == SECTION_RARE && Index::IsSummonable(entry))
                    e.how = "Summoned by a boss or a script";
                else
                    continue; // nothing players can reach summons it: not in the game
            }

            uint32 index = uint32(sEntries.size());
            sEntryIndex[entry] = index;
            sEntries.push_back(std::move(e));
        }

        std::map<std::tuple<char, char, uint32>, uint32> keys;
        for (uint32 i = 0; i < sEntries.size(); ++i)
            Place(sEntries[i], i, keys);

        // Members of each group by level, then name.
        for (GroupData& g : sGroups)
            std::sort(g.members.begin(), g.members.end(), [](uint32 a, uint32 b)
            {
                Entry const& ea = sEntries[a];
                Entry const& eb = sEntries[b];
                if (ea.minLevel != eb.minLevel)
                    return ea.minLevel < eb.minLevel;
                if (ea.name != eb.name)
                    return ea.name < eb.name;
                return ea.entry < eb.entry;
            });

        LoadLoveCriteria();

        std::size_t rares = 0, bosses = 0, leaders = 0, critters = 0;
        for (Entry const& e : sEntries)
            (e.section == SECTION_CRITTER ? critters : e.section == SECTION_WORLD_BOSS ? bosses : e.section == SECTION_LEADER ? leaders : rares) += 1;
        LOG_INFO("module", "mod-forever-journal: Bounty: {} rares, {} world bosses, {} critters in {} groups, and {} faction bosses for PvP", rares, bosses, critters, sGroups.size(), leaders);
    }

    // ---- the character's state -----------------------------------------------------------------------

    // Whether completing its achievement means that a criterion was done: not when the achievement asks for only some of its criteria (Medium Rare and Northern Exposure want one rare of about twenty).
    bool Proves(AchievementCriteriaEntry const* c)
    {
        AchievementEntry const* ach = sAchievementStore.LookupEntry(c->referredAchievement);
        if (!ach || (ach->flags & ACHIEVEMENT_FLAG_SUMM))
            return false;
        AchievementCriteriaEntryList const* all = sAchievementMgr->GetAchievementCriteriaByAchievement(ach->ID);
        return !ach->count || (all && ach->count >= all->size());
    }

    // copies: the achievements Sync gave this character, which it never earned.
    bool AnyDone(Player* player, std::vector<AchievementCriteriaEntry const*> const* criteria, std::unordered_set<uint32> const& copies)
    {
        if (!criteria)
            return false;
        AchievementMgr* mgr = player->GetAchievementMgr();
        if (!mgr)
            return false;
        for (AchievementCriteriaEntry const* c : *criteria)
        {
            if (Proves(c) && mgr->HasAchieved(c->referredAchievement) && !copies.count(c->referredAchievement))
                return true;
            if (CriteriaProgress* progress = mgr->GetCriteriaProgress(c))
                if (progress->counter > 0)
                    return true;
        }
        return false;
    }

    // What a view (Account::View) says about every listed creature.
    struct View
    {
        Account::View view = Account::View::CHARACTER;
        std::vector<uint8> state;                    // by entry index
        std::unordered_map<uint32, Record> records;  // by creature entry: the viewer's own
        std::unordered_map<uint32, First> kills;     // who of the view killed it first, when that is known
        std::unordered_map<uint32, First> loves;
    };

    bool AnyAchieved(Account::Snapshot const& snapshot, std::vector<AchievementCriteriaEntry const*> const* criteria, Account::View view)
    {
        if (criteria)
            for (AchievementCriteriaEntry const* c : *criteria)
                if (Proves(c))
                    for (Account::Done const& d : snapshot.Who(Account::KIND_ACHIEVEMENT, c->referredAchievement, view))
                        if (!d.copied)
                            return true;
        return false;
    }

    std::vector<AchievementCriteriaEntry const*> const* CriteriaOf(std::unordered_map<uint32, std::vector<AchievementCriteriaEntry const*>> const& all, uint32 entry)
    {
        auto itr = all.find(entry);
        return itr == all.end() ? nullptr : &itr->second;
    }

    // snapshot: the account's kills, loves, and achievements; null in the character's own view. copies as in AnyDone.
    View ViewOf(Player* player, Account::View view, Account::Snapshot const* snapshot, std::unordered_set<uint32> const& copies)
    {
        View v;
        v.view = view;
        v.state.assign(sEntries.size(), 0);
        {
            std::lock_guard<std::mutex> lock(sRecordLock);
            auto itr = sRecords.find(player->GetGUID().GetCounter());
            if (itr != sRecords.end())
                v.records = itr->second;
        }
        bool const own = !snapshot;
        bool const viewerCounts = own || snapshot->InView(player->GetGUID().GetCounter(), view);
        uint8 const viewerSide = player->GetTeamId(true) == TEAM_HORDE ? STATE_KILLED_HORDE : STATE_KILLED_ALLIANCE;
        for (uint32 i = 0; i < sEntries.size(); ++i)
        {
            Entry const& e = sEntries[i];
            uint8 s = 0;
            if (viewerCounts)
            {
                auto r = v.records.find(e.entry);
                if (r != v.records.end())
                {
                    if (r->second.kills)
                        s |= STATE_KILLED | viewerSide;
                    if (r->second.firstLove)
                        s |= STATE_LOVED;
                }
            }
            auto const* killCriteria = CriteriaOf(sKillCriteria, e.entry);
            auto const* loveCriteria = e.section == SECTION_CRITTER ? CriteriaOf(sLoveCriteria, e.entry) : nullptr;
            if (!own)
            {
                for (Account::Done const& d : snapshot->Who(Account::KIND_KILL, e.entry, view))
                {
                    Account::Character const* c = snapshot->Find(d.guid);
                    if (!c)
                        continue;
                    s |= STATE_KILLED | (c->team == TEAM_HORDE ? STATE_KILLED_HORDE : STATE_KILLED_ALLIANCE);
                    v.kills.try_emplace(e.entry, First{ c->name, d.date });
                }
                for (Account::Done const& d : snapshot->Who(Account::KIND_LOVE, e.entry, view))
                {
                    s |= STATE_LOVED;
                    if (Account::Character const* c = snapshot->Find(d.guid))
                        v.loves.try_emplace(e.entry, First{ c->name, d.date });
                }
                for (auto const& [side, bit] : { std::pair{ Account::View::ALLIANCE, STATE_KILLED_ALLIANCE }, std::pair{ Account::View::HORDE, STATE_KILLED_HORDE } })
                    if ((view == Account::View::ACCOUNT || view == side) && !(s & bit) && AnyAchieved(*snapshot, killCriteria, side))
                        s |= bit | (s & STATE_KILLED ? 0 : STATE_KILLED_ACH);
                if (!(s & STATE_LOVED) && AnyAchieved(*snapshot, loveCriteria, view))
                    s |= STATE_LOVED_ACH;
            }
            if (viewerCounts && !(s & viewerSide) && AnyDone(player, killCriteria, copies))
                s |= viewerSide | (s & STATE_KILLED ? 0 : STATE_KILLED_ACH);
            if (viewerCounts && !(s & (STATE_LOVED | STATE_LOVED_ACH)) && AnyDone(player, loveCriteria, copies))
                s |= STATE_LOVED_ACH;
            v.state[i] = s;
        }
        return v;
    }

    // Works out the view a request asks for (its place in args; the character's own when there is none), and calls answer with it when the account's records are read.
    void WithView(Player* player, std::vector<std::string_view> const& args, std::size_t at, std::function<void(Player*, View const&)> answer)
    {
        Account::View view = args.size() > at && !args[at].empty() ? Account::ViewFromLetter(args[at].front(), Account::View::CHARACTER) : Account::View::CHARACTER;
        std::vector<uint32> achievements;
        for (auto const* all : { &sKillCriteria, &sLoveCriteria })
            for (auto const& [entry, criteria] : *all)
                for (AchievementCriteriaEntry const* c : criteria)
                    if (Proves(c))
                        achievements.push_back(c->referredAchievement);
        std::sort(achievements.begin(), achievements.end());
        achievements.erase(std::unique(achievements.begin(), achievements.end()), achievements.end());
        Account::Request request;
        if (view != Account::View::CHARACTER)
            request = { { Account::KIND_KILL, {} }, { Account::KIND_LOVE, {} } };
        if (!achievements.empty())
            request.emplace_back(Account::KIND_ACHIEVEMENT, achievements);
        Account::Load(player, std::move(request), [view, achievements = std::move(achievements), answer = std::move(answer)](Player* viewer, Account::Snapshot const& snapshot)
        {
            if (!viewer)
                return;
            std::unordered_set<uint32> copies;
            for (uint32 achievement : achievements)
                for (Account::Done const& d : snapshot.Who(Account::KIND_ACHIEVEMENT, achievement, Account::View::ACCOUNT))
                    if (d.copied && d.guid == viewer->GetGUID().GetCounter())
                        copies.insert(achievement);
            answer(viewer, ViewOf(viewer, view, view == Account::View::CHARACTER ? nullptr : &snapshot, copies));
        });
    }

    // How often a creature counts in a view: not at all when the view's faction can't attack it, twice for a world boss on the whole account (once for each faction; Chris, 2026-12-26), else once.
    uint32 Weight(View const& v, Player* player, Entry const& e)
    {
        if (e.section == SECTION_CRITTER)
            return 1;
        bool const horde = player->GetTeamId(true) == TEAM_HORDE;
        switch (v.view)
        {
            case Account::View::ACCOUNT: return e.section == SECTION_WORLD_BOSS ? 2 : 1;
            case Account::View::ALLIANCE: return e.alliance ? 1 : 0;
            case Account::View::HORDE: return e.horde ? 1 : 0;
            default: return (horde ? e.horde : e.alliance) ? 1 : 0;
        }
    }

    uint32 KilledIn(View const& v, uint32 index)
    {
        uint8 s = v.state[index];
        if (v.view == Account::View::ACCOUNT && sEntries[index].section == SECTION_WORLD_BOSS)
            return (s & STATE_KILLED_ALLIANCE ? 1 : 0) + (s & STATE_KILLED_HORDE ? 1 : 0);
        return s & (STATE_KILLED | STATE_KILLED_ACH) ? 1 : 0;
    }

    uint32 LovedIn(View const& v, uint32 index) { return v.state[index] & (STATE_LOVED | STATE_LOVED_ACH) ? 1 : 0; }

    // ---- requests ------------------------------------------------------------------------------------

    void Ensure()
    {
        if (!sBuilt)
            Build();
    }

    std::string EntryRow(View const& v, uint32 index, Placement const& p)
    {
        Entry const& e = sEntries[index];
        Record r;
        auto itr = v.records.find(e.entry);
        if (itr != v.records.end())
            r = itr->second;
        auto first = [](std::unordered_map<uint32, First> const& all, uint32 entry) -> std::string
        {
            auto f = all.find(entry);
            return f == all.end() ? "-,0" : Escape(f->second.name, 14) + "," + std::to_string(f->second.date);
        };
        GroupData const& g = sGroups[p.group - 1];
        return Acore::StringFormat("{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{}",
            p.group, e.entry, uint32(e.rank), uint32(e.minLevel), uint32(e.maxLevel), uint32(g.era), uint32(v.state[index]),
            r.kills, r.lastKill, r.firstLove, uint32(p.summoned ? 0 : p.spots.size()), uint32(e.spots.size()), p.summoned ? 1 : 0,
            Escape(e.name, 40), Escape(p.areas, 48), first(v.kills, e.entry), first(v.loves, e.entry));
    }

    void SendOverview(Player* player, std::string const& req, View const& v)
    {
        uint32 rares = 0, raresKilled = 0, critters = 0, crittersLoved = 0, crittersKilled = 0, bosses = 0, bossesKilled = 0;
        for (uint32 i = 0; i < sEntries.size(); ++i)
        {
            Entry const& e = sEntries[i];
            uint32 const weight = Weight(v, player, e);
            if (!weight)
                continue;
            if (e.section == SECTION_RARE)
            {
                rares += weight;
                raresKilled += KilledIn(v, i);
            }
            else if (e.section == SECTION_WORLD_BOSS)
            {
                bosses += weight;
                bossesKilled += KilledIn(v, i);
            }
            else if (e.section == SECTION_CRITTER)
            {
                critters += weight;
                crittersLoved += LovedIn(v, i);
                crittersKilled += KilledIn(v, i);
            }
        }

        std::vector<std::string> rows;
        rows.reserve(sGroups.size());
        for (GroupData const& g : sGroups)
        {
            uint32 total = 0, killed = 0, loved = 0;
            for (uint32 m : g.members)
                if (uint32 weight = Weight(v, player, sEntries[m]))
                {
                    total += weight;
                    killed += KilledIn(v, m);
                    loved += LovedIn(v, m);
                }
            if (total)
                rows.push_back(Acore::StringFormat("G,{},{},{},{},{},{},{},{},{},{}", g.id, g.section, g.where, g.where == WHERE_OPEN ? g.zone : g.instance, uint32(g.era),
                    total, killed, loved, Escape(g.label, 40), Escape(g.parent, 30)));
        }
        Send(player, Acore::StringFormat("BTYR:{}:{}:{}:{}:0:0:{}:{}:{}:{}:{}", req, rows.size(), rares, raresKilled,
            critters, crittersLoved, crittersKilled, bosses, bossesKilled));
        SendRows(player, "BTYD:" + req, rows);
        Send(player, "BTYE:" + req);
    }

    void HandleOverview(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        WithView(player, args, 2, [req](Player* viewer, View const& v) { SendOverview(viewer, req, v); });
    }

    void HandleGroup(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        uint32 group = 0;
        if (args.size() < 3 || !ParseUInt(args[2], group) || !group || group > sGroups.size())
        {
            SendError(player, req, "bad group");
            return;
        }
        WithView(player, args, 3, [req, group](Player* viewer, View const& v)
        {
            std::vector<std::string> rows;
            for (uint32 m : sGroups[group - 1].members)
                if (Weight(v, viewer, sEntries[m]))
                    for (Placement const& p : sEntries[m].placements)
                        if (p.group == group)
                            rows.push_back(EntryRow(v, m, p));
            Send(viewer, Acore::StringFormat("BTYGR:{}:{}:{}", req, group, rows.size()));
            SendRows(viewer, "BTYGD:" + req, rows);
            Send(viewer, "BTYGE:" + req);
        });
    }

    void HandleSearch(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        std::string text = args.size() > 2 ? Lower(args[2]) : "";
        char const section = args.size() > 4 && !args[4].empty() ? args[4].front() : 0; // R, C, or W: only that page's; without it all three
        WithView(player, args, 3, [req, text, section](Player* viewer, View const& v)
        {
            std::vector<std::string> rows;
            uint32 wantedEntry = 0;
            bool byEntry = ParseUInt(text, wantedEntry);
            for (uint32 i = 0; !text.empty() && i < sEntries.size() && rows.size() < MAX_SEARCH; ++i)
            {
                Entry const& e = sEntries[i];
                if (e.section == SECTION_LEADER || (section && e.section != section) || !Weight(v, viewer, e))
                    continue;
                if (byEntry ? e.entry != wantedEntry : Lower(e.name).find(text) == std::string::npos)
                    continue;
                for (Placement const& p : e.placements)
                {
                    if (rows.size() >= MAX_SEARCH)
                        break;
                    rows.push_back(EntryRow(v, i, p));
                }
            }
            Send(viewer, Acore::StringFormat("BTYFR:{}:{}", req, rows.size()));
            SendRows(viewer, "BTYFD:" + req, rows);
            Send(viewer, "BTYFE:" + req);
        });
    }

    // The spots of an entry in a group (0: all of them), in the order BTYW lists them.
    std::vector<Spot const*> SpotsIn(Entry const& e, uint32 group)
    {
        std::vector<Spot const*> out;
        for (Placement const& p : e.placements)
        {
            if (group && p.group != group)
                continue;
            if (p.summoned)
                continue;
            for (uint32 i : p.spots)
                out.push_back(&e.spots[i]);
        }
        if (out.empty())
        {
            // Summoned: where its summoners are.
            for (Spot const& s : e.summonSpots)
            {
                if (group)
                {
                    bool here = false;
                    for (Placement const& p : e.placements)
                        here = here || (p.group == group && p.summoned);
                    if (!here)
                        continue;
                    GroupData const& g = sGroups[group - 1];
                    if (g.where == WHERE_OPEN && (s.map != g.map || s.zone != g.zone))
                        continue;
                    if (g.where == WHERE_INSTANCE && IsOpenMap(s.map))
                        continue;
                }
                out.push_back(&s);
            }
        }
        if (out.size() > MAX_SPOTS_SENT)
            out.resize(MAX_SPOTS_SENT);
        return out;
    }

    Entry const* EntryOf(std::vector<std::string_view> const& args, uint32& group)
    {
        uint32 entry = 0;
        group = 0;
        if (args.size() < 3 || !ParseUInt(args[2], entry))
            return nullptr;
        if (args.size() > 3)
            ParseUInt(args[3], group);
        if (group > sGroups.size())
            group = 0;
        auto itr = sEntryIndex.find(entry);
        return itr == sEntryIndex.end() ? nullptr : &sEntries[itr->second];
    }

    void HandleWhere(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        uint32 group = 0;
        Entry const* e = EntryOf(args, group);
        if (!e)
        {
            SendError(player, req, "bad entry");
            return;
        }
        std::vector<std::string> rows;
        uint32 index = 0;
        for (Spot const* s : SpotsIn(*e, group))
        {
            int32 x = -1, y = -1;
            if (s->zone && IsOpenMap(s->map))
            {
                float zx = s->x, zy = s->y;
                Map2ZoneCoordinates(zx, zy, s->zone);
                if (zx >= 0.0f && zx <= 100.0f && zy >= 0.0f && zy <= 100.0f)
                {
                    x = int32(std::lround(zx * 10.0f));
                    y = int32(std::lround(zy * 10.0f));
                }
            }
            std::string zone = s->zone ? Index::AreaName(s->zone) : "";
            Index::Place place;
            if (zone.empty() && !IsOpenMap(s->map) && Index::FindInstanceOnMap(s->map, place))
                zone = place.name;
            std::string area = s->area && s->area != s->zone ? Index::AreaName(s->area) : "";
            rows.push_back(Acore::StringFormat("{},{},{},{},{},{}", index++, s->map, x, y, Escape(zone, 36), Escape(area, 36)));
        }
        Send(player, Acore::StringFormat("BTYWR:{}:{}:{}:{}", req, e->entry, rows.size(), Escape(e->how, 80)));
        SendRows(player, "BTYWD:" + req, rows);
        Send(player, "BTYWE:" + req);
    }

    void HandleMapPin(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        uint32 group = 0;
        uint32 index = 0;
        Entry const* e = EntryOf(args, group);
        std::vector<Spot const*> spots = e ? SpotsIn(*e, group) : std::vector<Spot const*>();
        if (!e || args.size() < 5 || !ParseUInt(args[4], index) || index >= spots.size())
        {
            Send(player, "BTYMR:" + req + ":none:-");
            Send(player, "BTYME:" + req);
            return;
        }
        Spot const* s = spots[index];
        Index::SendPoi(player, s->map, s->x, s->y, e->name);
        Send(player, "BTYMR:" + req + ":ok:" + Escape(Index::WhereText(player, s->map, s->x, s->y, s->zone), 120));
        Send(player, "BTYME:" + req);
    }

    void HandleCommand(Player* player, std::string_view command, std::string const& req, std::vector<std::string_view> const& args)
    {
        if (!GetConfig().enabled || sCandidates.empty())
        {
            SendError(player, req, "unknown");
            return;
        }
        Ensure();
        if (command == "BTY")
            HandleOverview(player, req, args);
        else if (command == "BTYG")
            HandleGroup(player, req, args);
        else if (command == "BTYF")
            HandleSearch(player, req, args);
        else if (command == "BTYW")
            HandleWhere(player, req, args);
        else if (command == "BTYM")
            HandleMapPin(player, req, args);
        else
            SendError(player, req, "unknown");
    }

    // ---- recording -----------------------------------------------------------------------------------

    void LoadRecords(Player* player)
    {
        uint32 guid = player->GetGUID().GetCounter();
        std::unordered_map<uint32, Record> records;
        if (QueryResult result = CharacterDatabase.Query("SELECT `entry`, `kills`, `first_kill`, `last_kill`, `first_love` FROM `mod_forever_journal_tofu_bounty_kill` WHERE `guid` = {}", guid))
        {
            do
            {
                Field* f = result->Fetch();
                Record& r = records[f[0].Get<uint32>()];
                r.kills = f[1].Get<uint32>();
                r.firstKill = f[2].Get<uint32>();
                r.lastKill = f[3].Get<uint32>();
                r.firstLove = f[4].Get<uint32>();
            } while (result->NextRow());
        }
        std::lock_guard<std::mutex> lock(sRecordLock);
        sRecords[guid] = std::move(records);
    }

    void RecordKill(Player* player, uint32 entry)
    {
        if (!Tracked(player))
            return;
        uint32 guid = player->GetGUID().GetCounter();
        uint32 now = uint32(GameTime::GetGameTime().count());
        {
            std::lock_guard<std::mutex> lock(sRecordLock);
            Record& r = sRecords[guid][entry];
            ++r.kills;
            if (!r.firstKill)
                r.firstKill = now;
            r.lastKill = now;
        }
        CharacterDatabase.Execute("INSERT INTO `mod_forever_journal_tofu_bounty_kill` (`guid`, `entry`, `kills`, `first_kill`, `last_kill`, `first_love`) VALUES ({}, {}, 1, {}, {}, 0) "
            "ON DUPLICATE KEY UPDATE `kills` = `kills` + 1, `first_kill` = IF(`first_kill` = 0, VALUES(`first_kill`), `first_kill`), `last_kill` = VALUES(`last_kill`)",
            guid, entry, now, now);
    }

    void RecordLove(Player* player, uint32 entry)
    {
        if (!Tracked(player))
            return;
        uint32 guid = player->GetGUID().GetCounter();
        uint32 now = uint32(GameTime::GetGameTime().count());
        {
            std::lock_guard<std::mutex> lock(sRecordLock);
            Record& r = sRecords[guid][entry];
            if (r.firstLove)
                return;
            r.firstLove = now;
        }
        CharacterDatabase.Execute("INSERT INTO `mod_forever_journal_tofu_bounty_kill` (`guid`, `entry`, `kills`, `first_kill`, `last_kill`, `first_love`) VALUES ({}, {}, 0, 0, 0, {}) "
            "ON DUPLICATE KEY UPDATE `first_love` = IF(`first_love` = 0, VALUES(`first_love`), `first_love`)",
            guid, entry, now);
    }

    // The startup candidates decide (they never change after startup, so map threads may read them);
    // a kill of a candidate the list later leaves out is recorded and simply not shown.
    bool Listed(uint32 base)
    {
        return sCandidates.count(base) > 0;
    }

    char SectionOf(uint32 base)
    {
        auto itr = sCandidates.find(base);
        return itr == sCandidates.end() ? 0 : itr->second.section;
    }

    class JournalTofuBountyPlayer : public PlayerScript
    {
    public:
        JournalTofuBountyPlayer() : PlayerScript("JournalTofuBountyPlayer",
            {
                PLAYERHOOK_ON_LOGIN,
                PLAYERHOOK_ON_LOGOUT,
                PLAYERHOOK_ON_CREATURE_KILL_CREDIT,
                PLAYERHOOK_ON_TEXT_EMOTE,
                PLAYERHOOK_ON_DELETE_FROM_DB,
            }) { }

        void OnPlayerLogin(Player* player) override
        {
            if (GetConfig().enabled && Tracked(player))
                LoadRecords(player);
        }

        void OnPlayerLogout(Player* player) override
        {
            std::lock_guard<std::mutex> lock(sRecordLock);
            sRecords.erase(player->GetGUID().GetCounter());
        }

        // The credited player and every group member that gets the kill credit, as KillRewarder gives it.
        void OnPlayerCreatureKillCredit(Player* player, Creature* killed) override
        {
            if (!player || !killed || !GetConfig().enabled)
                return;
            uint32 base = BaseOf(killed->GetEntry());
            if (!Listed(base))
                return;
            Group* group = player->GetGroup();
            if (!group)
            {
                RecordKill(player, base);
                return;
            }
            for (GroupReference* itr = group->GetFirstMember(); itr; itr = itr->next())
            {
                Player* member = itr->GetSource();
                if (!member || !member->IsInMap(killed))
                    continue;
                if (member != player && !member->IsAtGroupRewardDistance(killed))
                    continue;
                if (!member->IsAlive() && member->GetCorpse())
                    continue;
                RecordKill(member, base);
            }
        }

        // /love on a listed critter, at any distance, as the squirrel achievements count it.
        void OnPlayerTextEmote(Player* player, uint32 textEmote, uint32 /*emoteNum*/, ObjectGuid guid) override
        {
            if (textEmote != TEXT_EMOTE_LOVE || !player || !GetConfig().enabled || !guid.IsCreatureOrVehicle())
                return;
            Creature* target = ObjectAccessor::GetCreature(*player, guid);
            if (!target)
                return;
            uint32 base = BaseOf(target->GetEntry());
            if (SectionOf(base) != SECTION_CRITTER || !Listed(base))
                return;
            RecordLove(player, base);
        }

        void OnPlayerDeleteFromDB(CharacterDatabaseTransaction trans, uint32 guid) override
        {
            trans->Append("DELETE FROM `mod_forever_journal_tofu_bounty_kill` WHERE `guid` = {}", guid);
        }
    };

    class JournalTofuBountyWorld : public WorldScript
    {
    public:
        JournalTofuBountyWorld() : WorldScript("JournalTofuBountyWorld", { WORLDHOOK_ON_STARTUP }) { }

        // While the map files may still be read for zones (as the upstream index does in OnStartup).
        void OnStartup() override
        {
            if (!GetConfig().enabled)
                return;
            // Rows of characters deleted with plain SQL (random bot accounts), before their GUIDs are reused.
            CharacterDatabase.Execute("DELETE b FROM `mod_forever_journal_tofu_bounty_kill` b LEFT JOIN `characters` c ON c.`guid` = b.`guid` WHERE c.`guid` IS NULL");
            LoadCandidates();
        }
    };
}

namespace Journal::PvpBosses
{
    bool HomeOf(uint32 entry, uint32& map, uint32& zone)
    {
        auto itr = sCandidates.find(entry);
        if (itr == sCandidates.end() || itr->second.spots.empty())
            return false;
        map = itr->second.spots.front().map;
        zone = itr->second.spots.front().zone;
        return true;
    }
}

void AddJournalTofuBounty()
{
    // BTY and BTYG walk every listed creature for the character's state; the rest are short.
    Journal::RegisterCommand("BTY", HandleCommand, 2.0f);
    new JournalTofuBountyPlayer();
    new JournalTofuBountyWorld();
}
