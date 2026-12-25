/*
 * mod-forever-journal, Tofu Worldview fork: where to spend honor and arena points, server side (Chris, 2026-12-25). Addon side: pg:PointsCard and P.LoadVendors (addon/Journal/TofuPvp.lua), used by World (honor) and Arena (arena points).
 *
 *   PVPV:<req>:<H|P>          -> PVPVR:<req>:<rows>, PVPVD rows, PVPVE: the vendors whose goods cost honor (H) or arena points (P)
 *       V,<vendor>,<goods that cost it>,<stage locked 0/1>,<stage>,<zone>,<name>,<title>       sorted by zone, then name
 *   PVPV:<req>:<H|P>:<vendor> -> PVPVR:<req>:<ok|none>:<where>, PVPVE: flags the vendor on the world map, the nearest one when it stands in several places
 *
 * Listed: vendors spawned in the world now (a game event's only while it runs: the arena seasons have their own), not of the enemy faction or hostile to the character. The core's vendor lists are read, so the database decides, not this file.
 * GM Island's two twink vendors that take honor (mod-tofu-buff-vendor) keep their goods in vendor lists of their own numbers, which only that module opens; those are read as theirs (TWINK_VENDORS).
 *
 * Released under the MIT License.
 */

#include "JournalTofuPvpSpend.h"

#include "Creature.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "GameEventMgr.h"
#include "Journal.h"
#include "JournalSources.h"
#include "JournalTofuPvpWire.h"
#include "MapMgr.h"
#include "ObjectMgr.h"
#include "Player.h"
#include <algorithm>
#include <cmath>
#include <map>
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
        int32 event;    // the game event that spawns it, negative when the event takes it away, 0 for none
    };

    // The goods of a vendor list that cost honor, or arena points.
    uint32 CountIn(uint32 list, bool arena)
    {
        uint32 count = 0;
        if (VendorItemData const* goods = sObjectMgr->GetNpcVendorItemList(list))
            for (VendorItem const* item : goods->m_items)
                if (ItemExtendedCostEntry const* cost = item && item->ExtendedCost ? sItemExtendedCostStore.LookupEntry(item->ExtendedCost) : nullptr)
                    if (arena ? cost->reqarenapoints : cost->reqhonorpoints)
                        ++count;
        return count;
    }

    uint32 Goods(uint32 entry, bool arena)
    {
        for (TwinkVendor const& v : TWINK_VENDORS)
            if (v.entry == entry)
            {
                uint32 count = 0;
                for (uint32 list = v.firstList; list <= v.lastList; ++list)
                    count += CountIn(list, arena);
                return count;
            }
        return CountIn(entry, arena);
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
                    itr->second = std::any_of(std::begin(TWINK_VENDORS), std::end(TWINK_VENDORS), [&](TwinkVendor const& v) { return v.entry == data.id; }) || Goods(data.id, false) || Goods(data.id, true);
                if (!itr->second)
                    continue;
                auto const event = events.find(uint32(spawn));
                out.push_back({ data.id, data.mapid, data.phaseMask, sMapMgr->GetZoneId(data.phaseMask, data.mapid, data.posX, data.posY, data.posZ), data.posX, data.posY, event == events.end() ? 0 : event->second });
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

    void Flag(Player* player, std::string const& req, uint32 entry)
    {
        // One on the character's own map comes before any other.
        Spot const* best = nullptr;
        float bestDistance = 0.0f;
        for (Spot const& s : Spots())
        {
            if (s.entry != entry || !Open(player, s))
                continue;
            float const distance = s.map == player->GetMapId() ? player->GetExactDist2d(s.x, s.y) : 1000000.0f;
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
            Flag(player, req, vendor);
            return;
        }

        // By zone, name, and vendor, so one that stands twice in a zone is listed once.
        std::map<std::tuple<std::string, std::string, uint32>, std::string> sorted;
        for (Spot const& s : Spots())
        {
            if (!Open(player, s))
                continue;
            uint32 const goods = Goods(s.entry, kind == 'P');
            if (!goods)
                continue;
            CreatureTemplate const* t = sObjectMgr->GetCreatureTemplate(s.entry);
            std::string const zone = s.zone ? Index::AreaName(s.zone) : Index::MapName(s.map);
            uint8 const stage = Era::Zone(s.map, s.zone);
            sorted.try_emplace({ zone, t->Name, s.entry }, "V," + std::to_string(s.entry) + "," + std::to_string(goods) + "," + (Era::Locked(player, stage) ? "1" : "0") + "," + std::to_string(stage)
                + "," + Escape(zone, 40) + "," + Escape(t->Name, 40) + "," + Escape(t->SubName.empty() ? std::string("-") : t->SubName, 40));
        }
        std::vector<std::string> rows;
        for (auto const& [key, row] : sorted)
            rows.push_back(row);
        Send(player, "PVPVR:" + req + ":" + std::to_string(rows.size()));
        SendRows(player, "PVPVD:" + req, rows);
        Send(player, "PVPVE:" + req);
    }
}
