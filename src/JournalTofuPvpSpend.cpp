/*
 * mod-forever-journal, Tofu Worldview fork: where to spend honor and arena points, server side (Chris, 2026-12-25). Addon side: pg:PointsCard and P.LoadVendors (addon/Journal/TofuPvp.lua), used by World (honor) and Arena (arena points).
 *
 *   PVPV:<req>:<H|P>          -> PVPVR:<req>:<rows>, PVPVD rows, PVPVE: the vendors whose goods cost honor (H) or arena points (P)
 *       V,<vendor>,<goods that cost it>,<stage locked 0/1>,<stage>,<zone>,<name>,<title>       sorted by zone, then name; one row for vendors of one zone with the same name and title, the goods those of all of them
 *   PVPV:<req>:<H|P>:<vendor> -> PVPVR:<req>:<ok|none>:<where>, PVPVE: flags the vendor on the world map, the nearest one when it, or another of its row, stands in several places
 *
 * Listed: vendors spawned in the world now (a game event's only while it runs: the arena seasons have their own), not of the enemy faction or hostile to the character. The core's vendor lists are read, so the database decides, not this file.
 * A spawn mod-individual-progression hides is left out when the character is past its stages or its arena season is not the live one, and is listed as locked when its stage is still to come: the arena seasons' vendors all stand on one spot, and only the season of IndividualProgression.WotLK.ArenaSeason (or TBC.ArenaSeason) shows.
 * GM Island's two twink vendors that take honor (mod-tofu-buff-vendor) keep their goods in vendor lists of their own numbers, which only that module opens; those are read as theirs (TWINK_VENDORS).
 *
 * Released under the MIT License.
 */

#include "JournalTofuPvpSpend.h"

#include "Config.h"
#include "Creature.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "GameEventMgr.h"
#include "Journal.h"
#include "JournalSources.h"
#include "JournalTofuPvpWire.h"
#include "JournalTofuSpawnEras.h"
#include "MapMgr.h"
#include "ObjectMgr.h"
#include "Player.h"
#include <algorithm>
#include <cmath>
#include <map>
#include <optional>
#include <set>
#include <tuple>
#include <unordered_map>

namespace
{
    using namespace Journal;

    // A vendor of mod-tofu-buff-vendor and the vendor lists it opens, first to last.
    struct TwinkVendor { uint32 entry; uint32 firstList; uint32 lastList; };
    constexpr TwinkVendor TWINK_VENDORS[] =
    {
        { 900044, 900045, 900053 }, // Perrin Gravecamp: Slot1 to Slot9
        { 900091, 900054, 900057 }, // Victor Flagg: Slot10 to Slot13
    };

    struct Spot
    {
        uint32 entry;
        uint32 map;
        uint32 phaseMask;
        uint32 zone;
        float x;
        float y;
        uint32 script;  // the spawn's script, else its template's
        int32 event;    // the game event that spawns it, negative when the event takes it away, 0 for none
    };

    // Adds the goods of a vendor list that cost honor, or arena points.
    void AddGoods(uint32 list, bool arena, std::set<uint32>& out)
    {
        if (VendorItemData const* goods = sObjectMgr->GetNpcVendorItemList(list))
            for (VendorItem const* item : goods->m_items)
                if (ItemExtendedCostEntry const* cost = item && item->ExtendedCost ? sItemExtendedCostStore.LookupEntry(item->ExtendedCost) : nullptr)
                    if (arena ? cost->reqarenapoints : cost->reqhonorpoints)
                        out.insert(item->item);
    }

    std::set<uint32> Goods(uint32 entry, bool arena)
    {
        std::set<uint32> out;
        for (TwinkVendor const& v : TWINK_VENDORS)
            if (v.entry == entry)
            {
                for (uint32 list = v.firstList; list <= v.lastList; ++list)
                    AddGoods(list, arena, out);
                return out;
            }
        AddGoods(entry, arena, out);
        return out;
    }

    // Every spawn of a vendor that takes honor or arena points. World thread only; built once, as spawns and prices change only with the database.
    std::vector<Spot> const& Spots()
    {
        static std::vector<Spot> const spots = []()
        {
            std::unordered_map<uint32, int32> events;
            if (QueryResult result = WorldDatabase.Query("SELECT CAST(`guid` AS UNSIGNED), CAST(`eventEntry` AS SIGNED) FROM `game_event_creature`"))
                do
                {
                    Field* f = result->Fetch();
                    events[uint32(f[0].Get<uint64>())] = int32(f[1].Get<int64>());
                } while (result->NextRow());
            std::unordered_map<uint32, bool> takes;
            std::vector<Spot> out;
            for (auto const& [spawn, data] : sObjectMgr->GetAllCreatureData())
            {
                auto const [itr, added] = takes.try_emplace(data.id, false);
                if (added)
                    itr->second = std::any_of(std::begin(TWINK_VENDORS), std::end(TWINK_VENDORS), [&](TwinkVendor const& v) { return v.entry == data.id; }) || !Goods(data.id, false).empty() || !Goods(data.id, true).empty();
                if (!itr->second)
                    continue;
                CreatureTemplate const* t = sObjectMgr->GetCreatureTemplate(data.id);
                if (!t)
                    continue;
                auto const event = events.find(uint32(spawn));
                out.push_back({ data.id, data.mapid, data.phaseMask, sMapMgr->GetZoneId(data.phaseMask, data.mapid, data.posX, data.posY, data.posZ), data.posX, data.posY, data.ScriptId ? data.ScriptId : t->ScriptID, event == events.end() ? 0 : event->second });
            }
            return out;
        }();
        return spots;
    }

    // Whether a spot is there now and its vendor deals with the character. Vendors that belong to the other side turn it away even where they don't attack.
    bool Open(Player* player, Spot const& s)
    {
        if (s.event && sGameEventMgr->IsActiveEvent(uint16(std::abs(s.event))) != (s.event > 0))
            return false;
        CreatureTemplate const* t = sObjectMgr->GetCreatureTemplate(s.entry);
        FactionTemplateEntry const* faction = t ? sFactionTemplateStore.LookupEntry(t->faction) : nullptr;
        FactionTemplateEntry const* own = player->GetFactionTemplateEntry();
        if (!t || (faction && own && faction->IsHostileTo(*own)))
            return false;
        uint32 const enemy = player->GetTeamId(true) == TEAM_HORDE ? FACTION_MASK_ALLIANCE : FACTION_MASK_HORDE;
        return !faction || (faction->ourMask & (FACTION_MASK_ALLIANCE | FACTION_MASK_HORDE)) != enemy;
    }

    // mod-individual-progression's era phases (IndividualProgressionEras.cpp): one bit each for vanilla, TBC, and Wrath. A spawn of some eras only has just their bits, and every player has one.
    constexpr uint32 ERA_BIT_TBC = 1u << 23;
    constexpr uint32 ERA_BIT_WRATH = 1u << 24;
    constexpr uint32 ERA_BITS = (1u << 22) | ERA_BIT_TBC | ERA_BIT_WRATH;

    // The arena season a spawn's script belongs to is the live one; true for every other script.
    bool InSeason(uint32 script)
    {
        std::string const& name = sObjectMgr->GetScriptName(script);
        for (auto const& [prefix, key, standard] : { std::tuple{ "npc_ipp_tbc_S", "IndividualProgression.TBC.ArenaSeason", 1u }, std::tuple{ "npc_ipp_wotlk_S", "IndividualProgression.WotLK.ArenaSeason", 5u } })
            if (name.starts_with(prefix))
                return name == prefix + std::to_string(sConfigMgr->GetOption<uint32>(key, standard, false));
        return true;
    }

    // The stage the character sees a spot from, its zone's and its script's: past the character's own when it is still to come. None when the character never sees it, now or later.
    std::optional<uint8> StageOf(Player* player, Spot const& s)
    {
        if (!Open(player, s) || !InSeason(s.script))
            return std::nullopt;
        auto const [from, until] = Quests::SpawnEras(s.script);
        if (until != 255 && Era::State(player) >= until)
            return std::nullopt;
        uint8 stage = std::max(Era::Zone(s.map, s.zone), from);
        uint32 const own = player->GetPhaseMask() & ERA_BITS;
        if (own && !(s.phaseMask & ~ERA_BITS) && !(s.phaseMask & own))
        {
            // of other eras only: gone when they are all before the character's
            if (s.phaseMask < own)
                return std::nullopt;
            stage = std::max(stage, own < ERA_BIT_TBC && (s.phaseMask & ERA_BIT_TBC) ? Era::TBC : Era::WOTLK);
        }
        return stage;
    }

    void Flag(Player* player, std::string const& req, uint32 entry, bool arena)
    {
        // The vendor's row: every one of its name and title in a zone it stands in.
        CreatureTemplate const* asked = sObjectMgr->GetCreatureTemplate(entry);
        std::set<uint32> zones;
        for (Spot const& s : Spots())
            if (asked && s.entry == entry && StageOf(player, s))
                zones.insert(s.zone);
        // One the character can see now comes before a locked one, then one on its own map before any other.
        Spot const* best = nullptr;
        float bestDistance = 0.0f;
        for (Spot const& s : Spots())
        {
            CreatureTemplate const* t = sObjectMgr->GetCreatureTemplate(s.entry);
            if (!zones.count(s.zone) || t->Name != asked->Name || t->SubName != asked->SubName || (s.entry != entry && Goods(s.entry, arena).empty()))
                continue;
            std::optional<uint8> const stage = StageOf(player, s);
            if (!stage)
                continue;
            float const distance = (s.map == player->GetMapId() ? player->GetExactDist2d(s.x, s.y) : 1000000.0f) + (Era::Locked(player, *stage) ? 10000000.0f : 0.0f);
            if (!best || distance < bestDistance)
            {
                best = &s;
                bestDistance = distance;
            }
        }
        std::string where = "-";
        if (best)
        {
            Index::SendPoi(player, best->map, best->x, best->y, sObjectMgr->GetCreatureTemplate(entry)->Name);
            where = Escape(Index::WhereText(player, best->map, best->x, best->y, best->zone), 120);
        }
        Send(player, "PVPVR:" + req + ":" + (best ? "ok" : "none") + ":" + where);
        Send(player, "PVPVE:" + req);
    }
}

namespace Journal::PvpSpend
{
    void Handle(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        char const kind = PvpWire::Points(args);
        if (!kind)
        {
            SendError(player, req, "points");
            return;
        }
        uint32 vendor = 0;
        if (std::string_view const field = PvpWire::Vendor(args); !field.empty())
        {
            if (!ParseUInt(field, vendor))
                vendor = 0;
            Flag(player, req, vendor, kind == 'P');
            return;
        }

        // By zone, name, and title, so vendors a player can't tell apart are one row.
        struct Row { uint32 vendor; uint8 stage; std::set<uint32> goods; };
        std::map<std::tuple<std::string, std::string, std::string>, Row> sorted;
        for (Spot const& s : Spots())
        {
            std::optional<uint8> const stage = StageOf(player, s);
            if (!stage)
                continue;
            std::set<uint32> goods = Goods(s.entry, kind == 'P');
            if (goods.empty())
                continue;
            CreatureTemplate const* t = sObjectMgr->GetCreatureTemplate(s.entry);
            auto const [itr, added] = sorted.try_emplace({ s.zone ? Index::AreaName(s.zone) : Index::MapName(s.map), t->Name, t->SubName }, Row{ s.entry, *stage, {} });
            Row& row = itr->second;
            // the row is open as soon as one of its vendors is
            if (*stage < row.stage)
            {
                row.vendor = s.entry;
                row.stage = *stage;
            }
            row.goods.merge(goods);
        }
        std::vector<std::string> rows;
        for (auto const& [key, row] : sorted)
        {
            auto const& [zone, name, title] = key;
            rows.push_back("V," + std::to_string(row.vendor) + "," + std::to_string(row.goods.size()) + "," + (Era::Locked(player, row.stage) ? "1" : "0") + "," + std::to_string(row.stage)
                + "," + Escape(zone, 40) + "," + Escape(name, 40) + "," + Escape(title.empty() ? std::string("-") : title, 40));
        }
        Send(player, "PVPVR:" + req + ":" + std::to_string(rows.size()));
        SendRows(player, "PVPVD:" + req, rows);
        Send(player, "PVPVE:" + req);
    }
}
