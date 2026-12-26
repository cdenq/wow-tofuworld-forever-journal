/*
 * mod-forever-journal, Tofu Worldview fork: World's Exploration tab (key explore), server side. Addon side: addon/Journal/TofuExplore.lua and its map data, WorldMapData.lua.
 *
 * The places of each zone (table mod_forever_journal_tofu_place, made by tools/build_world_map.py) and which of them the characters have explored, by the core's own explored bits: characters.exploredZones, and the live character's from memory.
 *
 * In step with the stock exploration achievements: a zone is explored once ONE character has every place of the zone and every point its achievement asks for, by the core's own test (a point names a WorldMapOverlay row with up to four areas; any one of them before the first gap completes it). So a zone shown as explored never leaves its achievement open. Characters that only have it all between them leave it in progress (Chris, 2026-12-26).
 *
 *   EXP:<req>:<view>          -> EXPR:<req>:<zones>:<zones explored>:<the zone the player is in>, EXPD rows, EXPE
 *       <zone>,<places>,<most one character has>,<all the view's characters have together>,<points>,<most points one character has>,<achievement, 0 for none>,<state 0 unexplored, 1 in progress, 2 explored>,<era>,<that character>
 *   EXPZ:<req>:<zone>:<view>  -> EXPZR:<req>:<zone>:<rows>, EXPZD rows, EXPZE
 *       P,<area>,<1 the view found it>,<1 this character found it>,<1 the achievement asks for it>,<name>
 *       N,<Q quest giver, I inn, F flight master>,<entry>,<x x10>,<y x10>,<quests left>,<quests>,<name>        x, y: on the zone's map
 *   view: C the character, A and H the account's characters of that faction, E the whole account
 *
 * Released under the MIT License.
 */

#include "Journal.h"
#include "JournalAccount.h"
#include "JournalSources.h"
#include "JournalTofu.h"
#include "JournalTofuWorld.h"
#include "CreatureData.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "Log.h"
#include "MapMgr.h"
#include "ObjectAccessor.h"
#include "ObjectMgr.h"
#include "Player.h"
#include "QueryCallback.h"
#include "QueryResult.h"
#include "ScriptMgr.h"
#include "StringConvert.h"
#include "StringFormat.h"
#include "Tokenize.h"
#include "WorldSession.h"
#include <algorithm>
#include <array>
#include <cmath>
#include <functional>
#include <map>
#include <memory>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace
{
    using namespace Journal;

    using Bits = std::array<uint32, PLAYER_EXPLORED_ZONES_SIZE>;

    struct Pin
    {
        char kind = 'I';
        uint32 entry = 0;
        uint32 faction = 0;
        float x = 0.0f;
        float y = 0.0f;
        std::string name;
    };

    struct Zone
    {
        uint32 id = 0;
        uint8 era = 0;
        uint32 achievement = 0;
        std::vector<AreaTableEntry const*> places;
        std::vector<std::vector<AreaTableEntry const*>> points; // each point's areas: any one completes it
        std::unordered_set<uint32> asked;                       // the areas in points
        std::vector<Pin> pins;                                  // inns and flight masters
    };

    // Written at startup, read on the world thread and in session callbacks.
    std::vector<Zone> sZones;
    std::unordered_map<uint32, std::size_t> sZoneOf;

    uint32 TopZone(uint32 areaId)
    {
        AreaTableEntry const* area = sAreaTableStore.LookupEntry(areaId);
        for (uint8 i = 0; area && area->zone && i < 4; ++i)
            area = sAreaTableStore.LookupEntry(area->zone);
        return area ? area->ID : 0;
    }

    // The test of AchievementMgr and Player::CheckAreaExploreAndOutdoor.
    bool Explored(Bits const& bits, AreaTableEntry const* area)
    {
        uint32 const at = area->exploreFlag / 32;
        return at < bits.size() && (bits[at] & (1u << (area->exploreFlag % 32)));
    }

    void LoadPoints()
    {
        std::map<uint32, std::vector<std::vector<AreaTableEntry const*>>> byAchievement;
        for (uint32 i = 0; i < sAchievementCriteriaStore.GetNumRows(); ++i)
        {
            AchievementCriteriaEntry const* c = sAchievementCriteriaStore.LookupEntry(i);
            if (!c || c->requiredType != ACHIEVEMENT_CRITERIA_TYPE_EXPLORE_AREA)
                continue;
            WorldMapOverlayEntry const* overlay = sWorldMapOverlayStore.LookupEntry(c->explore_area.areaReference);
            if (!overlay)
                continue;
            std::vector<AreaTableEntry const*> areas;
            for (uint32 areaId : overlay->areatableID)
            {
                AreaTableEntry const* area = sAreaTableStore.LookupEntry(areaId);
                if (!area) // as AchievementMgr: what follows a gap doesn't count
                    break;
                areas.push_back(area);
            }
            if (!areas.empty())
                byAchievement[c->referredAchievement].push_back(std::move(areas));
        }
        // Each achievement belongs to the zone most of its areas are in.
        for (auto& [achievement, points] : byAchievement)
        {
            std::map<uint32, uint32> count;
            for (auto const& areas : points)
                for (AreaTableEntry const* area : areas)
                    ++count[TopZone(area->ID)];
            auto most = std::max_element(count.begin(), count.end(), [](auto const& a, auto const& b) { return a.second < b.second; });
            auto zone = sZoneOf.find(most->first);
            if (zone == sZoneOf.end())
            {
                LOG_ERROR("module", "mod-forever-journal: Exploration: achievement {} is for zone {}, which has no places", achievement, most->first);
                continue;
            }
            Zone& z = sZones[zone->second];
            if (z.achievement)
            {
                LOG_ERROR("module", "mod-forever-journal: Exploration: zone {} has two exploration achievements, {} and {}", z.id, z.achievement, achievement);
                continue;
            }
            z.achievement = achievement;
            for (auto const& areas : points)
                for (AreaTableEntry const* area : areas)
                    z.asked.insert(area->ID);
            z.points = std::move(points);
        }
    }

    // Reads terrain for the zones of innkeepers and flight masters: only at startup.
    void LoadPins()
    {
        for (auto const& [spawnId, data] : sObjectMgr->GetAllCreatureData())
        {
            CreatureTemplate const* t = sObjectMgr->GetCreatureTemplate(data.id);
            if (!t || !(t->npcflag & (UNIT_NPC_FLAG_INNKEEPER | UNIT_NPC_FLAG_FLIGHTMASTER)) || !data.spawnMask || !(data.phaseMask & PHASEMASK_NORMAL))
                continue;
            if (data.mapid != 0 && data.mapid != 1 && data.mapid != 530 && data.mapid != 571)
                continue;
            auto zone = sZoneOf.find(TopZone(sMapMgr->GetZoneId(PHASEMASK_NORMAL, data.mapid, data.posX, data.posY, data.posZ)));
            if (zone == sZoneOf.end())
                continue;
            Pin pin;
            pin.kind = t->npcflag & UNIT_NPC_FLAG_FLIGHTMASTER ? 'F' : 'I';
            pin.entry = data.id;
            pin.faction = t->faction;
            pin.x = data.posX;
            pin.y = data.posY;
            pin.name = t->Name;
            std::vector<Pin>& pins = sZones[zone->second].pins;
            if (std::none_of(pins.begin(), pins.end(), [&pin](Pin const& p) { return p.entry == pin.entry; }))
                pins.push_back(std::move(pin));
        }
    }

    void Build()
    {
        sZones.clear();
        sZoneOf.clear();
        std::size_t places = 0;
        if (QueryResult result = WorldDatabase.Query("SELECT `Area`, `Zone` FROM `mod_forever_journal_tofu_place` ORDER BY `Zone`, `Area`"))
        {
            do
            {
                Field* f = result->Fetch();
                uint32 const areaId = f[0].Get<uint32>();
                uint32 const zoneId = f[1].Get<uint32>();
                AreaTableEntry const* area = sAreaTableStore.LookupEntry(areaId);
                AreaTableEntry const* home = sAreaTableStore.LookupEntry(zoneId);
                if (!area || !home)
                {
                    LOG_ERROR("sql.sql", "mod-forever-journal: Exploration: place {} of zone {} is not in AreaTable.dbc", areaId, zoneId);
                    continue;
                }
                auto [itr, inserted] = sZoneOf.emplace(zoneId, sZones.size());
                if (inserted)
                {
                    Zone z;
                    z.id = zoneId;
                    z.era = Era::Zone(home->mapid, zoneId);
                    sZones.push_back(std::move(z));
                }
                sZones[itr->second].places.push_back(area);
                ++places;
            } while (result->NextRow());
        }
        LoadPoints();
        LoadPins();
        LOG_INFO("server.loading", ">> mod-forever-journal: {} places in {} zones on the Exploration map", places, sZones.size());
    }

    // ---- what the characters explored ----------------------------------------------------------

    struct Explorer
    {
        std::string name;
        bool viewer = false;
        Bits bits{};
    };

    struct Look
    {
        Player* player = nullptr;
        Account::View view = Account::View::CHARACTER;
        Account::Snapshot snapshot; // the roster, and the quests when they were asked for
        std::vector<Explorer> explorers;
    };

    Bits BitsOf(Player* player)
    {
        Bits bits{};
        for (std::size_t i = 0; i < bits.size(); ++i)
            bits[i] = player->GetUInt32Value(PLAYER_EXPLORED_ZONES_1 + i);
        return bits;
    }

    Bits BitsFrom(std::string const& text)
    {
        Bits bits{};
        std::size_t i = 0;
        for (std::string_view token : Acore::Tokenize(text, ' ', false))
        {
            if (i >= bits.size())
                break;
            bits[i++] = Acore::StringTo<uint32>(token).value_or(0);
        }
        return bits;
    }

    // Reads who the view is and what each of them explored, then calls answer on the viewer's session.
    void WithLook(Player* player, char letter, bool quests, std::function<void(Look const&)> answer)
    {
        Account::View const view = Account::ViewFromLetter(letter, Account::View::CHARACTER);
        Account::Request request;
        if (quests)
            request.emplace_back(Account::KIND_QUEST, std::vector<uint32>());
        Account::Load(player, std::move(request), [view, answer = std::move(answer)](Player* viewer, Account::Snapshot const& snapshot)
        {
            if (!viewer)
                return;
            auto look = std::make_shared<Look>();
            look->player = viewer;
            look->view = view;
            look->snapshot = snapshot;
            uint32 const me = viewer->GetGUID().GetCounter();
            std::string others;
            for (Account::Character const& c : snapshot.characters)
            {
                if (!snapshot.InView(c.guid, view))
                    continue;
                // Whoever is in the world knows more than the database does; their fields are only read on their own thread, so an online altbot is read from the database as of its last save.
                if (c.guid == me)
                    look->explorers.push_back({ c.name, true, BitsOf(viewer) });
                else
                    others += (others.empty() ? "" : ",") + std::to_string(c.guid);
            }
            if (others.empty())
            {
                answer(*look);
                return;
            }
            WorldSession* session = viewer->GetSession();
            ObjectGuid const guid = viewer->GetGUID();
            session->GetQueryProcessor().AddCallback(CharacterDatabase.AsyncQuery("SELECT `name`, `exploredZones` FROM `characters` WHERE `guid` IN (" + others + ")")
                .WithCallback([session, guid, look, answer](QueryResult result)
                {
                    Player* still = session->GetPlayer();
                    if (!still || still->GetGUID() != guid)
                        return;
                    look->player = still;
                    if (result)
                    {
                        do
                        {
                            Field* f = result->Fetch();
                            look->explorers.push_back({ f[0].Get<std::string>(), false, BitsFrom(f[1].Get<std::string>()) });
                        } while (result->NextRow());
                    }
                    answer(*look);
                }));
        });
    }

    struct Standing
    {
        uint32 best = 0;       // the most places one character has
        uint32 together = 0;   // that the view's characters have between them
        uint32 bestPoints = 0; // the points of that character
        uint8 state = 0;
        std::string who;
    };

    Standing StandingOf(Look const& look, Zone const& z)
    {
        Standing s;
        for (AreaTableEntry const* area : z.places)
            if (std::any_of(look.explorers.begin(), look.explorers.end(), [area](Explorer const& e) { return Explored(e.bits, area); }))
                ++s.together;
        uint32 most = 0;
        for (Explorer const& e : look.explorers)
        {
            uint32 places = 0, points = 0;
            for (AreaTableEntry const* area : z.places)
                places += Explored(e.bits, area) ? 1 : 0;
            for (auto const& areas : z.points)
                points += std::any_of(areas.begin(), areas.end(), [&e](AreaTableEntry const* area) { return Explored(e.bits, area); }) ? 1 : 0;
            if (places + points > most)
            {
                most = places + points;
                s.best = places;
                s.bestPoints = points;
                s.who = e.name;
            }
        }
        if (most && s.best == z.places.size() && s.bestPoints == z.points.size())
            s.state = 2;
        else if (most || s.together)
            s.state = 1;
        return s;
    }

    // ---- requests --------------------------------------------------------------------------------

    char LetterAt(std::vector<std::string_view> const& args, std::size_t at)
    {
        return args.size() > at && !args[at].empty() ? args[at].front() : 'C';
    }

    void HandleWorld(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        WithLook(player, LetterAt(args, 2), false, [req](Look const& look)
        {
            std::vector<std::string> rows;
            uint32 explored = 0;
            for (Zone const& z : sZones)
            {
                Standing s = StandingOf(look, z);
                explored += s.state == 2 ? 1 : 0;
                rows.push_back(Acore::StringFormat("{},{},{},{},{},{},{},{},{},{}", z.id, z.places.size(), s.best, s.together, z.points.size(), s.bestPoints,
                    z.achievement, uint32(s.state), uint32(z.era), s.who.empty() ? std::string("-") : Escape(s.who, 20)));
            }
            Send(look.player, Acore::StringFormat("EXPR:{}:{}:{}:{}", req, sZones.size(), explored, TopZone(look.player->GetZoneId())));
            SendRows(look.player, "EXPD:" + req, rows);
            Send(look.player, "EXPE:" + req);
        });
    }

    std::string PinRow(char kind, uint32 entry, uint32 zone, float x, float y, uint32 left, uint32 total, std::string const& name)
    {
        float zx = x, zy = y;
        if (zone == 4395) // Dalaran has no box in WorldMapArea.dbc: its streets' is DungeonMap.dbc 27's
        {
            zx = (1052.51f - y) / (1052.51f - 222.495f) * 100.0f;
            zy = (6066.67f - x) / (6066.67f - 5513.33f) * 100.0f;
        }
        else
            Map2ZoneCoordinates(zx, zy, zone);
        if (!(zx >= 0.0f && zx <= 100.0f && zy >= 0.0f && zy <= 100.0f))
            return "";
        return Acore::StringFormat("N,{},{},{},{},{},{},{}", kind, entry, std::lround(zx * 10.0f), std::lround(zy * 10.0f), left, total, Escape(name, 40));
    }

    // Whether an innkeeper or flight master serves someone of the view: not hostile to its faction.
    bool Serves(Look const& look, uint32 factionTemplate)
    {
        FactionTemplateEntry const* ft = sFactionTemplateStore.LookupEntry(factionTemplate);
        if (!ft || look.view == Account::View::ACCOUNT)
            return true;
        bool const horde = look.view == Account::View::HORDE || (look.view == Account::View::CHARACTER && look.player->GetTeamId(true) == TEAM_HORDE);
        return !(horde ? ft->IsHostileToHordePlayers() : ft->IsHostileToAlliancePlayers());
    }

    void HandleZone(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        uint32 zoneId = 0;
        auto itr = args.size() > 2 && ParseUInt(args[2], zoneId) ? sZoneOf.find(zoneId) : sZoneOf.end();
        if (itr == sZoneOf.end())
        {
            SendError(player, req, "bad");
            return;
        }
        std::size_t const index = itr->second;
        WithLook(player, LetterAt(args, 3), true, [req, index](Look const& look)
        {
            Zone const& z = sZones[index];
            std::vector<std::string> rows;
            for (AreaTableEntry const* area : z.places)
            {
                bool found = false, mine = Explored(BitsOf(look.player), area);
                for (Explorer const& e : look.explorers)
                    found = found || Explored(e.bits, area);
                rows.push_back(Acore::StringFormat("P,{},{},{},{},{}", area->ID, found ? 1 : 0, mine ? 1 : 0, z.asked.count(area->ID) ? 1 : 0,
                    Escape(Index::AreaName(area->ID), 60)));
            }
            for (Quests::GiverPin const& g : Quests::GiversIn(look.player, look.view, look.snapshot, z.id))
                if (std::string row = PinRow('Q', g.entry, z.id, g.x, g.y, g.left, g.total, g.name); !row.empty())
                    rows.push_back(std::move(row));
            for (Pin const& p : z.pins)
                if (Serves(look, p.faction))
                    if (std::string row = PinRow(p.kind, p.entry, z.id, p.x, p.y, 0, 0, p.name); !row.empty())
                        rows.push_back(std::move(row));
            Send(look.player, Acore::StringFormat("EXPZR:{}:{}:{}", req, z.id, rows.size()));
            SendRows(look.player, "EXPZD:" + req, rows);
            Send(look.player, "EXPZE:" + req);
        });
    }

    void HandleCommand(Player* player, std::string_view command, std::string const& req, std::vector<std::string_view> const& args)
    {
        if (!GetConfig().enabled || sZones.empty())
        {
            SendError(player, req, "unknown");
            return;
        }
        if (command == "EXP")
            HandleWorld(player, req, args);
        else if (command == "EXPZ")
            HandleZone(player, req, args);
        else
            SendError(player, req, "unknown");
    }

    class JournalTofuExploreWorld : public WorldScript
    {
    public:
        JournalTofuExploreWorld() : WorldScript("JournalTofuExploreWorld", { WORLDHOOK_ON_STARTUP }) { }

        void OnStartup() override
        {
            if (GetConfig().enabled)
                Build();
        }
    };
}

void AddJournalTofuExplore()
{
    Journal::RegisterCommand("EXP", HandleCommand, 2.0f);
    new JournalTofuExploreWorld();
}
