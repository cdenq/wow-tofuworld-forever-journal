/*
 * mod-forever-journal, Tofu Worldview fork: World's Library tab (key library), server side. Addon side: addon/Journal/TofuLibrary.lua.
 *
 * Everything in the game that can be read: objects that show a page (books, plaques, gravestones) with a spawn players can reach, and items with page text that something gives (the source lookup, JournalSources.h) or that a listed quest hands out when it is taken. A book is its first page, so the same book in several places, or as an object and an item, is one. The texts and what a character has read are Lore's (JournalLore.cpp: commands P and J, table mod_forever_journal_book_read).
 *
 * A book counts once for the account, whoever reads it. One that only the quests of one faction give counts for that faction alone (Chris, 2026-12-26).
 *
 * Built at startup, while the map files may be read for zones; what is left out, and why, is in journal_library_audit.tsv in the server's logs folder.
 *
 *   LIB:<req>                -> LIBR:<req>:<rows>, LIBD rows, LIBE        the shelves: the same for everyone, so the addon asks once
 *       Z,<place>,<group>,<name>      a place books are in: a zone, or 200000 + the map of an instance; group as Quests::GroupOfZone
 *       B,<book>,<O object, I item>,<item, 0 for an object>,<pages>,<team 0 both, 1 Alliance, 2 Horde>,<era>,<title>,<p and its places, by dots, or ->
 *   LIBS:<req>:<view>        -> LIBSR:<req>:<rows>, LIBSD rows, LIBSE     the books a view has read (view: C, A, H, or E)
 *       <book>,<when>,<who read it first>
 *   LIBM:<req>:<book>        -> LIBMR:<req>:<ok or none>:<where>, LIBME   flags the nearest copy of an object on the map (an item: the source command M:<req>:S:I)
 *
 * Released under the MIT License.
 */

#include "Journal.h"
#include "JournalAccount.h"
#include "JournalSources.h"
#include "JournalTofu.h"
#include "JournalTofuWorld.h"
#include "DBCStores.h"
#include "GameObject.h"
#include "ItemTemplate.h"
#include "Log.h"
#include "MapMgr.h"
#include "ObjectMgr.h"
#include "Player.h"
#include "QuestDef.h"
#include "ScriptMgr.h"
#include "StringFormat.h"
#include "Timer.h"
#include "World.h"
#include <algorithm>
#include <fstream>
#include <map>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace
{
    using namespace Journal;

    constexpr uint32 MAX_PAGES = 100;             // more is a loop in page_text
    constexpr std::size_t MAX_PLACES = 8;         // a book's places sent
    constexpr std::size_t MAX_COPIES = 40;        // an object's spawns kept for the map flag

    struct Copy
    {
        uint32 map = 0;
        uint32 zone = 0;
        float x = 0.0f;
        float y = 0.0f;
    };

    struct Book
    {
        uint32 page = 0;
        uint32 item = 0;                          // the item it is read from, 0 for an object
        uint32 pages = 0;
        uint8 team = 0;
        uint8 era = 0;
        std::string title;
        std::vector<uint32> places;
        std::vector<Copy> copies;
    };

    // Written at startup, read on the world thread.
    std::vector<Book> sBooks;
    std::unordered_map<uint32, std::size_t> sBookOf; // first page -> index into sBooks

    bool IsOpenMap(uint32 map)
    {
        return map == 0 || map == 1 || map == 530 || map == 571 || map == 609;
    }

    bool Unlisted(std::string const& name)
    {
        std::string lower = Lower(name);
        for (char const* mark : { "unused", "deprecated", "[ph]", "(ph)", "(dnd)", "[dnd]", " test ", "(test)", "[test]", "(old)" })
            if (lower.find(mark) != std::string::npos)
                return true;
        return name.empty() || lower.rfind("test ", 0) == 0 || lower.rfind("zz", 0) == 0;
    }

    uint32 PagesOf(uint32 page)
    {
        uint32 count = 0;
        std::unordered_set<uint32> seen;
        for (uint32 id = page; id && count < MAX_PAGES && seen.insert(id).second; ++count)
        {
            PageText const* text = sObjectMgr->GetPageText(id);
            if (!text)
                break;
            id = text->NextPage;
        }
        return count;
    }

    uint32 TopZone(uint32 areaId)
    {
        AreaTableEntry const* area = sAreaTableStore.LookupEntry(areaId);
        for (uint8 i = 0; area && area->zone && i < 4; ++i)
            area = sAreaTableStore.LookupEntry(area->zone);
        return area ? area->ID : 0;
    }

    std::string PlaceName(uint32 place)
    {
        if (place < Sources::INSTANCE_PLACE)
            return Index::AreaName(place);
        Index::Place instance;
        if (Index::FindInstanceOnMap(place - Sources::INSTANCE_PLACE, instance))
            return instance.name;
        return Index::MapName(place - Sources::INSTANCE_PLACE);
    }

    char PlaceGroup(uint32 place)
    {
        if (place < Sources::INSTANCE_PLACE)
            return Quests::GroupOfZone(place);
        MapEntry const* map = sMapStore.LookupEntry(place - Sources::INSTANCE_PLACE);
        return map && map->IsRaid() ? 'R' : map && map->IsBattlegroundOrArena() ? 'B' : 'D';
    }

    uint8 PlaceEra(uint32 place)
    {
        if (place >= Sources::INSTANCE_PLACE)
            return Era::Map(place - Sources::INSTANCE_PLACE);
        AreaTableEntry const* zone = sAreaTableStore.LookupEntry(place);
        return zone ? Era::Zone(zone->mapid, place) : 0;
    }

    // Every spawn players can reach of the objects that show a page, by first page. Reads terrain: only at startup.
    std::unordered_map<uint32, std::vector<Copy>> CopiesByPage()
    {
        std::unordered_map<uint32, std::vector<Copy>> out;
        for (auto const& [spawnId, data] : sObjectMgr->GetAllGOData())
        {
            uint32 page = Lore::PageOf(sObjectMgr->GetGameObjectTemplate(data.id));
            if (!page || !data.spawnMask)
                continue;
            Copy copy;
            copy.map = data.mapid;
            copy.x = data.posX;
            copy.y = data.posY;
            if (IsOpenMap(data.mapid))
                copy.zone = TopZone(sMapMgr->GetZoneId(PHASEMASK_NORMAL, data.mapid, data.posX, data.posY, data.posZ));
            else
            {
                Index::Place instance;
                if (!Index::FindInstanceOnMap(data.mapid, instance))
                    continue;
            }
            out[page].push_back(copy);
            if (out[page].size() % 50 == 0)
                ++World::m_worldLoopCounter;
        }
        return out;
    }

    void Build()
    {
        uint32 const start = getMSTime();
        sBooks.clear();
        sBookOf.clear();
        std::map<uint32, std::string> leftOut;

        std::unordered_map<uint32, std::vector<Copy>> copies = CopiesByPage();
        std::map<uint32, GameObjectTemplate const*> objects; // first page -> the object with the lowest entry that shows it
        for (auto const& [entry, info] : *sObjectMgr->GetGameObjectTemplates())
            if (uint32 page = Lore::PageOf(&info); page && sObjectMgr->GetPageText(page))
            {
                if (Unlisted(info.name))
                    leftOut.emplace(page, "test object: " + info.name);
                else if (!copies.count(page))
                    leftOut.emplace(page, "object nobody can reach: " + info.name);
                else if (auto [itr, inserted] = objects.emplace(page, &info); !inserted && info.entry < itr->second->entry)
                    itr->second = &info;
            }
        for (auto const& [page, info] : objects)
        {
            Book b;
            b.page = page;
            b.pages = PagesOf(page);
            b.title = info->name;
            std::map<uint32, uint32> count; // place -> copies
            for (Copy const& c : copies[page])
                ++count[IsOpenMap(c.map) ? c.zone : Sources::INSTANCE_PLACE + c.map];
            count.erase(0);
            for (auto const& [place, n] : count)
                b.places.push_back(place);
            std::stable_sort(b.places.begin(), b.places.end(), [&count](uint32 x, uint32 y) { return count[x] > count[y]; });
            b.copies = std::move(copies[page]);
            if (b.copies.size() > MAX_COPIES)
                b.copies.resize(MAX_COPIES);
            sBookOf[page] = sBooks.size();
            sBooks.push_back(std::move(b));
        }

        // Quests that hand an item out when they are taken: the source lookup knows only what they reward.
        std::unordered_map<uint32, std::vector<uint32>> handedOut;
        for (auto const& [questId, quest] : sObjectMgr->GetQuestTemplates())
            if (uint32 item = quest->GetSrcItemId())
                handedOut[item].push_back(questId);

        std::vector<ItemTemplate const*> items;
        for (auto const& [entry, item] : *sObjectMgr->GetItemTemplateStore())
            if (item.PageText && sObjectMgr->GetPageText(item.PageText))
                items.push_back(&item);
        std::sort(items.begin(), items.end(), [](ItemTemplate const* a, ItemTemplate const* b) { return a->ItemId < b->ItemId; });
        for (ItemTemplate const* item : items)
        {
            if (Unlisted(item->Name1))
            {
                leftOut.emplace(item->PageText, "test item: " + item->Name1);
                continue;
            }
            std::vector<uint32> places = Sources::Places(Sources::KIND_ITEM, item->ItemId);
            bool given = Sources::SourceBits(Sources::KIND_ITEM, item->ItemId) != 0;
            uint8 team = given ? Sources::TeamOf(Sources::KIND_ITEM, item->ItemId) : 0;
            bool first = !given;
            for (uint32 questId : handedOut[item->ItemId])
            {
                uint32 zone = 0;
                int8 side = -1;
                if (!Quests::PlaceOf(questId, zone, side))
                    continue;
                uint8 const wire = side == TEAM_ALLIANCE ? 1 : side == TEAM_HORDE ? 2 : 0;
                team = first || team == wire ? wire : 0;
                first = false;
                given = true;
                if (zone && std::find(places.begin(), places.end(), zone) == places.end())
                    places.push_back(zone);
            }
            if (!given)
            {
                leftOut.emplace(item->PageText, "nothing gives the item: " + item->Name1);
                continue;
            }
            auto known = sBookOf.find(item->PageText);
            if (known != sBookOf.end())
            {
                // The same text from another item (or already an object): one book, in the places of both.
                Book& b = sBooks[known->second];
                if (b.team != team)
                    b.team = 0;
                for (uint32 place : places)
                    if (std::find(b.places.begin(), b.places.end(), place) == b.places.end())
                        b.places.push_back(place);
                continue;
            }
            Book b;
            b.page = item->PageText;
            b.item = item->ItemId;
            b.pages = PagesOf(item->PageText);
            b.team = team;
            b.title = item->Name1;
            b.places = std::move(places);
            sBookOf[b.page] = sBooks.size();
            sBooks.push_back(std::move(b));
        }

        for (Book& b : sBooks)
        {
            uint8 era = b.places.empty() ? 0 : Era::MAX;
            for (uint32 place : b.places)
                era = std::min(era, PlaceEra(place));
            b.era = era;
            if (b.places.size() > MAX_PLACES)
                b.places.resize(MAX_PLACES);
            leftOut.erase(b.page);
        }

        std::ofstream audit(sLog->GetLogsDir() + "journal_library_audit.tsv", std::ios::trunc);
        audit << "page\tkind\titem\tpages\tteam\tera\ttitle\tplaces\n";
        for (Book const& b : sBooks)
        {
            audit << b.page << '\t' << (b.item ? "item" : "object") << '\t' << b.item << '\t' << b.pages << '\t' << uint32(b.team) << '\t' << uint32(b.era) << '\t' << b.title << '\t';
            for (std::size_t i = 0; i < b.places.size(); ++i)
                audit << (i ? ", " : "") << PlaceName(b.places[i]);
            audit << '\n';
        }
        for (auto const& [page, why] : leftOut)
            audit << page << "\tleft out\t\t\t\t\t" << why << "\t\n";

        LOG_INFO("server.loading", ">> mod-forever-journal: {} books in the Library ({} left out, see journal_library_audit.tsv) in {} ms", sBooks.size(), leftOut.size(), GetMSTimeDiffToNow(start));
    }

    // ---- requests --------------------------------------------------------------------------------

    void HandleShelves(Player* player, std::string const& req)
    {
        std::vector<std::string> rows;
        std::unordered_set<uint32> places;
        for (Book const& b : sBooks)
            for (uint32 place : b.places)
                if (places.insert(place).second)
                    rows.push_back(Acore::StringFormat("Z,{},{},{}", place, PlaceGroup(place), Escape(PlaceName(place), 48)));
        for (Book const& b : sBooks)
        {
            std::string at;
            for (std::size_t i = 0; i < b.places.size(); ++i)
                at += (i ? "." : "p") + std::to_string(b.places[i]);
            rows.push_back(Acore::StringFormat("B,{},{},{},{},{},{},{},{}", b.page, b.item ? 'I' : 'O', b.item, b.pages, uint32(b.team), uint32(b.era),
                Escape(b.title, 60), at.empty() ? "-" : at));
        }
        Send(player, Acore::StringFormat("LIBR:{}:{}", req, rows.size()));
        SendRows(player, "LIBD:" + req, rows);
        Send(player, "LIBE:" + req);
    }

    void HandleRead(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        Account::View view = args.size() > 2 && !args[2].empty() ? Account::ViewFromLetter(args[2].front(), Account::View::CHARACTER) : Account::View::CHARACTER;
        Account::Load(player, { { Account::KIND_BOOK, {} } }, [req, view](Player* viewer, Account::Snapshot const& snapshot)
        {
            if (!viewer)
                return;
            std::vector<std::string> rows;
            for (Book const& b : sBooks)
            {
                std::vector<Account::Done> who = snapshot.Who(Account::KIND_BOOK, b.page, view);
                if (who.empty())
                    continue;
                Account::Character const* c = snapshot.Find(who.front().guid);
                rows.push_back(Acore::StringFormat("{},{},{}", b.page, who.front().date, c ? Escape(c->name, 20) : std::string("-")));
            }
            Send(viewer, Acore::StringFormat("LIBSR:{}:{}", req, rows.size()));
            SendRows(viewer, "LIBSD:" + req, rows);
            Send(viewer, "LIBSE:" + req);
        });
    }

    void HandleMap(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        uint32 page = 0;
        auto itr = args.size() > 2 && ParseUInt(args[2], page) ? sBookOf.find(page) : sBookOf.end();
        Copy const* nearest = nullptr;
        if (itr != sBookOf.end())
            for (Copy const& c : sBooks[itr->second].copies)
                if (c.map == player->GetMapId() && (!nearest || player->GetDistance2d(c.x, c.y) < player->GetDistance2d(nearest->x, nearest->y)))
                    nearest = &c;
        if (!nearest)
            Send(player, "LIBMR:" + req + ":none:-");
        else
        {
            Index::SendPoi(player, nearest->map, nearest->x, nearest->y, sBooks[itr->second].title);
            Send(player, "LIBMR:" + req + ":ok:" + Escape(Index::WhereText(player, nearest->map, nearest->x, nearest->y, nearest->zone), 120));
        }
        Send(player, "LIBME:" + req);
    }

    void HandleCommand(Player* player, std::string_view command, std::string const& req, std::vector<std::string_view> const& args)
    {
        if (!GetConfig().enabled || !Lore::Ready())
        {
            SendError(player, req, "unknown");
            return;
        }
        if (command == "LIB")
            HandleShelves(player, req);
        else if (command == "LIBS")
            HandleRead(player, req, args);
        else if (command == "LIBM")
            HandleMap(player, req, args);
        else
            SendError(player, req, "unknown");
    }

    class JournalTofuLibraryWorld : public WorldScript
    {
    public:
        JournalTofuLibraryWorld() : WorldScript("JournalTofuLibraryWorld", { WORLDHOOK_ON_STARTUP }) { }

        // After the module's own startup (registered first), which builds the index, the source lookup, and the quests.
        void OnStartup() override
        {
            if (GetConfig().enabled && Lore::Ready())
                Build();
        }
    };
}

void AddJournalTofuLibrary()
{
    Journal::RegisterCommand("LIB", HandleCommand, 2.0f);
    Journal::Sources::AddProvider([](std::vector<uint32>& items, std::vector<uint32>& /*spells*/)
    {
        for (auto const& [entry, item] : *sObjectMgr->GetItemTemplateStore())
            if (item.PageText)
                items.push_back(entry);
    });
    new JournalTofuLibraryWorld();
}
