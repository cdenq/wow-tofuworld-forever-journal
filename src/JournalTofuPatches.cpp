/*
 * mod-forever-journal, Tofu Worldview fork: the Patch Notes tab and its login pop-up, server side. Addon side: addon/Journal/TofuPatches.lua.
 *
 * The patches are in configs/modules/mod_forever_journal_patches.yml, newest first, read at startup and at .reload config. The host's build script adds one after each successful build (tools/patch_notes.py in the server's own repo). The file is read line by line, not as strict YAML, so its texts need no quotes:
 *
 *   - version: 3.3.5 - 1.2.0
 *     date: 12/24/26
 *     title: Patch Notes
 *     quiet: yes              (optional: in the history only, no pop-up)
 *     files: ...              (the build script's own, ignored here)
 *     notes:
 *       - Added: a short bullet
 *
 * A missing or broken file at a reload keeps the patches already loaded.
 *
 *   PNTL:<req>                 -> PNTLR:<req>:<rows>:<generation>, PNTLD rows, PNTLE
 *       P,<number>,<version>,<date>,<title>    every patch, newest first; the number counts from 1
 *   PNTP:<req>:<number>        -> PNTPR:<req>:<rows>:<generation>, PNTPD rows, PNTPE
 *       B,<number>,<note>      the patch's notes in order
 *   PNTN:<req>[:<client id>]   -> PNTNR:<req>:<rows>:<generation>, PNTND rows, PNTNE
 *       P and B rows of the patches this client has not seen, for the pop-up; none when there is nothing new
 *   PNTS:<req>:<number>[:<client id>] -> PNTSR:<req>:0:0, PNTSE
 *       the pop-up was shown with that patch as its newest: the client has now seen it
 *
 * Seen is kept per client in mod_forever_journal_tofu_patches_seen, whatever the account or character. The client id is a hash the launcher writes into the client; a client without one is counted by its account. An answer with something new is held for that client for HOLD_SECONDS, so several clients started from one folder at once show one pop-up.
 *
 * Released under the MIT License.
 */

#include "Config.h"
#include "DatabaseEnv.h"
#include "Journal.h"
#include "JournalTofu.h"
#include "Log.h"
#include "Player.h"
#include "WorldScript.h"
#include "WorldSession.h"
#include <algorithm>
#include <ctime>
#include <fstream>
#include <memory>
#include <mutex>
#include <string>
#include <unordered_map>
#include <vector>

namespace
{
    using namespace Journal;

    constexpr char const* PATCHES_FILE = "modules/mod_forever_journal_patches.yml";

    // Characters kept of a version, date, or title, and of a note: a row must fit Journal::MAX_PAYLOAD after escaping.
    constexpr std::size_t FIELD_MAX = 60;
    constexpr std::size_t NOTE_MAX = 160;
    constexpr std::size_t NOTE_ESCAPED_MAX = 200;

    // The pop-up lists at most this many missed patches; the rest are in the tab.
    constexpr std::size_t POPUP_PATCHES = 10;

    constexpr time_t HOLD_SECONDS = 120;

    struct Patch
    {
        std::string version;
        std::string date;
        std::string title;
        bool quiet = false;
        std::vector<std::string> notes;
    };

    using Patches = std::vector<Patch>;

    struct Snapshot
    {
        uint32 generation = 0;
        std::shared_ptr<Patches const> patches; // immutable: a reload replaces it
    };

    // Guards everything below: .reload config may run on a map thread.
    std::mutex sLock;
    Snapshot sPatches;
    std::unordered_map<std::string, std::string> sSeen; // client key to the newest version it has seen
    std::unordered_map<std::string, time_t> sHeld;      // client key to when its pop-up was handed out

    std::string Trim(std::string const& text)
    {
        std::size_t const first = text.find_first_not_of(" \t\r");
        if (first == std::string::npos)
            return "";
        return text.substr(first, text.find_last_not_of(" \t\r") - first + 1);
    }

    bool StartsWith(std::string const& text, char const* prefix)
    {
        return text.rfind(prefix, 0) == 0;
    }

    // Reads the file the way tools/patch_notes.py does. Returns the first line that makes no sense, or 0.
    uint32 Parse(std::istream& in, Patches& out)
    {
        std::string raw;
        uint32 number = 0;
        bool notes = false;
        while (std::getline(in, raw))
        {
            ++number;
            if (number == 1 && StartsWith(raw, "\xEF\xBB\xBF"))
                raw.erase(0, 3);
            std::string const line = Trim(raw);
            if (line.empty() || line[0] == '#')
                continue;
            if (StartsWith(line, "- version:"))
            {
                out.emplace_back();
                out.back().version = Trim(line.substr(10));
                notes = false;
                continue;
            }
            if (out.empty())
                return number;
            Patch& patch = out.back();
            if (notes && StartsWith(line, "- "))
            {
                patch.notes.push_back(Trim(line.substr(2)));
                continue;
            }
            std::size_t const colon = line.find(':');
            if (colon == std::string::npos)
                return number;
            std::string const key = line.substr(0, colon);
            std::string const value = Trim(line.substr(colon + 1));
            if (key == "notes")
                notes = true;
            else if (key == "date")
                patch.date = value;
            else if (key == "title")
                patch.title = value;
            else if (key == "quiet")
                patch.quiet = Lower(value) == "yes";
            else if (key != "files" && key != "edited")
                return number;
        }
        return 0;
    }

    Snapshot GetPatches()
    {
        std::lock_guard<std::mutex> guard(sLock);
        return sPatches;
    }

    void LoadPatches(bool reload)
    {
        std::string const path = sConfigMgr->GetConfigPath() + PATCHES_FILE;
        char const* fallback = GetPatches().patches ? "Keeping the previous patches." : "The Patch Notes tab is empty.";
        std::ifstream in(path, std::ios::binary);
        if (!in)
        {
            LOG_WARN("module", "mod-forever-journal: Patch Notes: cannot open {}. {}", path, fallback);
            return;
        }
        auto patches = std::make_shared<Patches>();
        if (uint32 const line = Parse(in, *patches))
        {
            LOG_ERROR("module", "mod-forever-journal: Patch Notes: {}: line {} is not understood. {}", path, line, fallback);
            return;
        }
        std::size_t const count = patches->size();
        std::string const newest = count ? patches->front().version : "none";
        {
            std::lock_guard<std::mutex> guard(sLock);
            ++sPatches.generation;
            sPatches.patches = std::move(patches);
        }
        LOG_INFO("module", "mod-forever-journal: Patch Notes: {} {} patches from {}, newest {}.", reload ? "reloaded" : "loaded", count, path, newest);
    }

    void LoadSeen()
    {
        QueryResult result = CharacterDatabase.Query("SELECT `client`, `version` FROM `mod_forever_journal_tofu_patches_seen`");
        if (!result)
            return;
        std::lock_guard<std::mutex> guard(sLock);
        do
        {
            Field* fields = result->Fetch();
            sSeen[fields[0].Get<std::string>()] = fields[1].Get<std::string>();
        } while (result->NextRow());
    }

    // "c:<id>" for a client with a launcher id (16 to 40 hex digits), else "a:<account>".
    std::string ClientKey(Player* player, std::vector<std::string_view> const& args, std::size_t field)
    {
        if (args.size() > field)
        {
            std::string const id = Lower(args[field]);
            if (id.size() >= 16 && id.size() <= 40 && id.find_first_not_of("0123456789abcdef") == std::string::npos)
                return "c:" + id;
        }
        return "a:" + std::to_string(player->GetSession()->GetAccountId());
    }

    std::string PatchRow(Patch const& patch, std::size_t index)
    {
        return "P," + std::to_string(index + 1) + "," + Escape(patch.version, FIELD_MAX) + "," + Escape(patch.date, FIELD_MAX) + "," + Escape(patch.title, FIELD_MAX);
    }

    void AddNotes(Patch const& patch, std::size_t index, std::vector<std::string>& rows)
    {
        for (std::string const& note : patch.notes)
        {
            std::size_t keep = NOTE_MAX;
            std::string text = Escape(note, keep);
            while (text.size() > NOTE_ESCAPED_MAX && keep > 20)
                text = Escape(note, keep -= 10);
            rows.push_back("B," + std::to_string(index + 1) + "," + text);
        }
    }

    void Answer(Player* player, std::string const& command, std::string const& req, uint32 generation, std::vector<std::string> const& rows)
    {
        Send(player, command + "R:" + req + ":" + std::to_string(rows.size()) + ":" + std::to_string(generation));
        SendRows(player, command + "D:" + req, rows);
        Send(player, command + "E:" + req);
    }

    void HandleList(Player* player, std::string const& req)
    {
        Snapshot const snap = GetPatches();
        std::vector<std::string> rows;
        if (snap.patches)
            for (std::size_t i = 0; i < snap.patches->size(); ++i)
                rows.push_back(PatchRow((*snap.patches)[i], i));
        Answer(player, "PNTL", req, snap.generation, rows);
    }

    void HandlePatch(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        Snapshot const snap = GetPatches();
        std::vector<std::string> rows;
        uint32 number = 0;
        if (snap.patches && args.size() > 2 && ParseUInt(args[2], number) && number > 0 && number <= snap.patches->size())
            AddNotes((*snap.patches)[number - 1], number - 1, rows);
        Answer(player, "PNTP", req, snap.generation, rows);
    }

    void HandleNew(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        std::string const key = ClientKey(player, args, 2);
        std::vector<std::string> rows;
        std::lock_guard<std::mutex> guard(sLock);
        if (sPatches.patches)
        {
            Patches const& patches = *sPatches.patches;
            // Everything above the version this client saw last. A client seen for the first time, or whose version was edited out of the file, gets only the newest patch with something to say.
            std::size_t end = patches.size();
            bool known = false;
            auto const seen = sSeen.find(key);
            if (seen != sSeen.end())
                for (std::size_t i = 0; i < patches.size() && !known; ++i)
                    if (patches[i].version == seen->second)
                    {
                        end = i;
                        known = true;
                    }
            std::size_t const most = known ? POPUP_PATCHES : 1;
            std::size_t shown = 0;
            for (std::size_t i = 0; i < end && shown < most; ++i)
                if (!patches[i].quiet && !patches[i].notes.empty())
                {
                    rows.push_back(PatchRow(patches[i], i));
                    AddNotes(patches[i], i, rows);
                    ++shown;
                }
            if (!rows.empty())
            {
                time_t const now = std::time(nullptr);
                time_t& held = sHeld[key];
                if (now - held < HOLD_SECONDS)
                    rows.clear();
                else
                    held = now;
            }
        }
        Answer(player, "PNTN", req, sPatches.generation, rows);
    }

    void HandleSeen(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        if (args.size() > 2)
        {
            std::string const key = ClientKey(player, args, 3);
            std::lock_guard<std::mutex> guard(sLock);
            uint32 number = 0;
            // The patch by its number in the list the pop-up came from.
            if (sPatches.patches && ParseUInt(args[2], number) && number > 0 && number <= sPatches.patches->size())
            {
                std::string version = (*sPatches.patches)[number - 1].version;
                sSeen[key] = version;
                sHeld.erase(key);
                CharacterDatabase.EscapeString(version);
                CharacterDatabase.Execute("REPLACE INTO `mod_forever_journal_tofu_patches_seen` (`client`, `version`, `seen`) VALUES ('{}', '{}', UNIX_TIMESTAMP())", key, version);
            }
        }
        Answer(player, "PNTS", req, 0, {});
    }

    void HandlePatches(Player* player, std::string_view command, std::string const& req, std::vector<std::string_view> const& args)
    {
        if (command == "PNTL")
            HandleList(player, req);
        else if (command == "PNTP")
            HandlePatch(player, req, args);
        else if (command == "PNTN")
            HandleNew(player, req, args);
        else if (command == "PNTS")
            HandleSeen(player, req, args);
        else
            SendError(player, req, "unknown");
    }

    class JournalTofuPatchesWorld : public WorldScript
    {
    public:
        JournalTofuPatchesWorld() : WorldScript("JournalTofuPatchesWorld", { WORLDHOOK_ON_AFTER_CONFIG_LOAD, WORLDHOOK_ON_STARTUP }) { }

        void OnAfterConfigLoad(bool reload) override
        {
            LoadPatches(reload);
        }

        void OnStartup() override
        {
            LoadSeen();
        }
    };
}

void AddJournalTofuPatches()
{
    Journal::RegisterCommand("PNT", HandlePatches, 1.0f);
    new JournalTofuPatchesWorld();
}
