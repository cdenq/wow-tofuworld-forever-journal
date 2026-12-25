/*
 * mod-forever-journal, Tofu Worldview fork: the Server top tab's Wiki sub-tab, server side. Addon side: addon/Journal/TofuServer.lua.
 *
 * The Wiki says how this server differs from the original game. Its text is in configs/modules/mod_forever_journal_wiki/, one .yml file per category in file name order, read at startup and at .reload config (format: JournalTofuWiki.h). A file with a mistake keeps the version of it that was loaded before.
 *
 * Entry ids are places in the whole list, from 1; they change when a file changes, so every answer carries a generation, which goes up at every load, and the addon starts over when it changes.
 *
 *   SRVT:<req>[:<generation>]     -> SRVTR:<req>:<rows>:<available 0/1>:<generation>:0, SRVTD rows, SRVTE
 *       N,<id>,<parent id>,<name>,<icon>    every entry, depth first; a category has parent 0, an entry without an icon "-". No rows when the addon already holds that generation
 *   SRVP:<req>:<id>               -> SRVPR:<req>:<rows>:<generation>:<id>, SRVPD rows, SRVPE
 *       <n>,<piece>                   the entry's text, escaped (Journal::Escape) and then cut into pieces: join the pieces in order, then unescape. $N, $C, and $R are the character's name, class, and race. An unknown id gives no rows
 *   SRVS:<req>:<text>             -> SRVSR:<req>:<rows>:<generation>, SRVSD rows, SRVSE
 *       <id>                          the entries whose name (first) or text (after them) contains the text, any case
 *
 * Released under the MIT License.
 */

#include "Config.h"
#include "DBCStores.h"
#include "Journal.h"
#include "JournalTofu.h"
#include "JournalTofuWiki.h"
#include "Log.h"
#include "Player.h"
#include "WorldScript.h"
#include <algorithm>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <utility>
#include <vector>

namespace
{
    using namespace Journal;

    constexpr char const* WIKI_FOLDER = "modules/mod_forever_journal_wiki";

    // Escaped characters per text row: SRVPD:<req>:<n>, plus the piece stays well inside Journal::MAX_PAYLOAD.
    constexpr std::size_t PIECE_SIZE = 200;

    // Long enough for any page.
    constexpr std::size_t TEXT_MAX = 16000;

    // The tokens $N (name), $C (class), and $R (race), either case.
    std::string Fill(Player* player, std::string const& text)
    {
        std::string out;
        out.reserve(text.size() + 32);
        for (std::size_t i = 0; i < text.size(); ++i)
        {
            char c = text[i];
            if (c != '$' || i + 1 >= text.size())
            {
                out += c;
                continue;
            }
            switch (text[i + 1])
            {
                case 'N': case 'n':
                    out += player->GetName();
                    break;
                case 'C': case 'c':
                    if (ChrClassesEntry const* cls = sChrClassesStore.LookupEntry(player->getClass()))
                        out += DbcString(cls->name);
                    break;
                case 'R': case 'r':
                    if (ChrRacesEntry const* race = sChrRacesStore.LookupEntry(player->getRace()))
                        out += DbcString(race->name);
                    break;
                default:
                    out += c;
                    continue;
            }
            ++i;
        }
        return out;
    }

    // Cuts escaped text into pieces of at most size characters, never inside a %XX escape.
    std::vector<std::string> Cut(std::string const& escaped, std::size_t size)
    {
        std::vector<std::string> out;
        std::size_t start = 0;
        while (start < escaped.size())
        {
            std::size_t end = std::min(escaped.size(), start + size);
            if (end < escaped.size())
            {
                if (end >= 1 && escaped[end - 1] == '%')
                    end -= 1;
                else if (end >= 2 && escaped[end - 2] == '%')
                    end -= 2;
            }
            out.push_back(escaped.substr(start, end - start));
            start = end;
        }
        return out;
    }

    struct Snapshot
    {
        uint32 generation = 0;                                  // 0 before the first load
        std::shared_ptr<std::vector<Wiki::Entry> const> list;   // immutable: a reload replaces it. Parents are places in this list
    };

    std::mutex sWikiLock;
    Snapshot sWiki;
    std::map<std::string, Wiki::Category> sFiles;               // the last good version of each file, by file name; only LoadWiki uses it

    Snapshot GetWiki()
    {
        std::lock_guard<std::mutex> guard(sWikiLock);
        return sWiki;
    }

    void LoadWiki(bool reload)
    {
        std::filesystem::path const folder = std::filesystem::path(std::string(sConfigMgr->GetConfigPath())) / WIKI_FOLDER;
        std::vector<std::filesystem::path> paths;
        std::error_code failed;
        for (std::filesystem::directory_iterator it(folder, failed), end; !failed && it != end; it.increment(failed))
            if (it->path().extension() == ".yml")
                paths.push_back(it->path());
        if (failed || paths.empty())
        {
            LOG_ERROR("module", "mod-forever-journal: Wiki: no .yml files in {}. {}", folder.string(), GetWiki().list ? "Keeping the previous pages." : "The Wiki has no pages.");
            return;
        }
        std::sort(paths.begin(), paths.end());

        std::map<std::string, Wiki::Category> files;
        std::size_t broken = 0;
        for (std::filesystem::path const& path : paths)
        {
            std::string const name = path.filename().string();
            Wiki::Category category;
            std::string error;
            std::ifstream in(path, std::ios::binary);
            if (!in)
                error = "cannot be opened";
            if (in && Wiki::Parse(in, category, error))
            {
                files[name] = std::move(category);
                continue;
            }
            ++broken;
            auto const old = sFiles.find(name);
            LOG_ERROR("module", "mod-forever-journal: Wiki: {}: {}. {}", name, error, old != sFiles.end() ? "Keeping its previous version." : "Its category is left out.");
            if (old != sFiles.end())
                files[name] = old->second;
        }

        auto list = std::make_shared<std::vector<Wiki::Entry>>();
        for (auto const& [name, category] : files)
        {
            int const offset = int(list->size());
            for (Wiki::Entry entry : category)
            {
                if (entry.parent >= 0)
                    entry.parent += offset;
                list->push_back(std::move(entry));
            }
        }
        std::size_t const entries = list->size();
        std::size_t const categories = files.size();
        sFiles = std::move(files);
        {
            std::lock_guard<std::mutex> guard(sWikiLock);
            ++sWiki.generation;
            sWiki.list = std::move(list);
        }
        LOG_INFO("module", "mod-forever-journal: Wiki: {} {} categories with {} pages from {}, {} file(s) with mistakes.", reload ? "reloaded" : "loaded", categories, entries, folder.string(), broken);
    }

    class JournalTofuServerWorld : public WorldScript
    {
    public:
        JournalTofuServerWorld() : WorldScript("JournalTofuServerWorld", { WORLDHOOK_ON_AFTER_CONFIG_LOAD }) { }

        void OnAfterConfigLoad(bool reload) override
        {
            LoadWiki(reload);
        }
    };

    void HandleTree(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        Snapshot const wiki = GetWiki();
        std::vector<std::string> rows;
        uint32 held = 0;
        bool const current = args.size() > 2 && ParseUInt(args[2], held) && held && held == wiki.generation;
        if (wiki.list && !current)
            for (std::size_t i = 0; i < wiki.list->size(); ++i)
            {
                Wiki::Entry const& entry = (*wiki.list)[i];
                rows.push_back("N," + std::to_string(i + 1) + "," + std::to_string(entry.parent + 1) + "," + Escape(entry.name, 80) + "," + Escape(entry.icon, 60));
            }
        Send(player, "SRVTR:" + req + ":" + std::to_string(rows.size()) + ":" + (wiki.list ? "1" : "0") + ":" + std::to_string(wiki.generation) + ":0");
        SendRows(player, "SRVTD:" + req, rows);
        Send(player, "SRVTE:" + req);
    }

    void HandlePage(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        Snapshot const wiki = GetWiki();
        uint32 id = 0;
        std::vector<std::string> rows;
        if (wiki.list && args.size() > 2 && ParseUInt(args[2], id) && id > 0 && id <= wiki.list->size())
        {
            std::vector<std::string> const pieces = Cut(Escape(Fill(player, (*wiki.list)[id - 1].text), TEXT_MAX), PIECE_SIZE);
            for (std::size_t i = 0; i < pieces.size(); ++i)
                rows.push_back(std::to_string(i + 1) + "," + pieces[i]);
        }
        Send(player, "SRVPR:" + req + ":" + std::to_string(rows.size()) + ":" + std::to_string(wiki.generation) + ":" + std::to_string(id));
        SendRows(player, "SRVPD:" + req, rows);
        Send(player, "SRVPE:" + req);
    }

    void HandleSearch(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        Snapshot const wiki = GetWiki();
        std::vector<std::string> rows;
        std::vector<std::string> inText;
        std::string const needle = args.size() > 2 ? Lower(args[2]) : std::string();
        if (wiki.list && needle.size() >= 2)
            for (std::size_t i = 0; i < wiki.list->size(); ++i)
            {
                Wiki::Entry const& entry = (*wiki.list)[i];
                if (Lower(entry.name).find(needle) != std::string::npos)
                    rows.push_back(std::to_string(i + 1));
                else if (Lower(entry.text).find(needle) != std::string::npos)
                    inText.push_back(std::to_string(i + 1));
            }
        rows.insert(rows.end(), inText.begin(), inText.end());
        Send(player, "SRVSR:" + req + ":" + std::to_string(rows.size()) + ":" + std::to_string(wiki.generation));
        SendRows(player, "SRVSD:" + req, rows);
        Send(player, "SRVSE:" + req);
    }

    void HandleServer(Player* player, std::string_view command, std::string const& req, std::vector<std::string_view> const& args)
    {
        if (command == "SRVT")
            HandleTree(player, req, args);
        else if (command == "SRVP")
            HandlePage(player, req, args);
        else if (command == "SRVS")
            HandleSearch(player, req, args);
        else
            SendError(player, req, "unknown");
    }
}

// The Server tab's Character Services page (JournalTofuServices.cpp).
void AddJournalTofuServices();

void AddJournalTofuServer()
{
    AddJournalTofuServices();
    Journal::RegisterCommand("SRV", HandleServer, 1.0f);
    new JournalTofuServerWorld();
}
