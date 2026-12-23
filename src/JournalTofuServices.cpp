/*
 * mod-forever-journal, Tofu Worldview fork: the Character Services page, server side. Addon side: addon/Journal/TofuServices.lua.
 *
 * The services themselves are mod-tofu-character-services' own (tofu_character_services_api.h, included behind __has_include): this file only carries its rows to the addon and the addon's buttons to it. Built without that module, SVCS answers 0 for available and the page says so. Every value is escaped (Journal::Escape), so an empty one arrives as "-".
 *
 *   SVCS:<req>                    -> SVCSR:<req>:<rows>:<available 0/1>, SVCSD rows <key>,<value>, SVCSE          the state of every service (keys: that header's Overview)
 *   SVCC:<req>                    -> SVCCR:<req>:<rows>, SVCCD rows, SVCCE    <guid>,<name>,<level>,<race>,<gender>,<class>,<shelved>,<being played>,<autonomous>
 *   SVCT:<req>                    -> SVCTR:<req>:<rows>, SVCTD rows, SVCTE    <set id>,<name>,<points>,<points>,<points>,<active>
 *   SVCD:<req>:<set id>           -> SVCDR:<req>:<rows>:<set id>, SVCDD rows, SVCDE    T,<talent>,<rank> and G,<major>,<spell>
 *   SVCA:<req>                    -> SVCAR:<req>:<rows>, SVCAD rows, SVCAE    every autonomous alt on the realm: <name>,<level>,<class>,<in the world>
 *   SVCX:<req>:<action>[:<a>[:<b>]] -> SVCXR:<req>:0, SVCXE    runs a button (actions: that header's Act); its answer comes as a yellow line on screen and in chat, and the addon asks for the state again
 *
 * Released under the MIT License.
 */

#include "Journal.h"
#include "JournalTofu.h"
#include "Player.h"
#include <string>
#include <string_view>
#include <vector>

#if __has_include("tofu_character_services_api.h")
#include "tofu_character_services_api.h"
#define TOFU_JOURNAL_HAS_SERVICES 1
#endif

namespace
{
    using namespace Journal;

    using Rows = std::vector<std::vector<std::string>>;

    void Answer(Player* player, std::string const& command, std::string const& req, Rows const& rows, std::string const& meta = "")
    {
        std::vector<std::string> lines;
        lines.reserve(rows.size());
        for (std::vector<std::string> const& row : rows)
        {
            std::string line;
            for (std::string const& value : row)
            {
                if (!line.empty())
                    line += ',';
                line += Escape(value);
            }
            lines.push_back(std::move(line));
        }
        Send(player, command + "R:" + req + ":" + std::to_string(lines.size()) + meta);
        SendRows(player, command + "D:" + req, lines);
        Send(player, command + "E:" + req);
    }

    void HandleServices(Player* player, std::string_view command, std::string const& req, [[maybe_unused]] std::vector<std::string_view> const& args)
    {
#ifdef TOFU_JOURNAL_HAS_SERVICES
        auto field = [&args](std::size_t index) { return args.size() > index ? std::string(args[index]) : std::string(); };

        if (command == "SVCS")
        {
            Rows const rows = TofuCharServices::Overview(player);
            Answer(player, "SVCS", req, rows, rows.empty() ? ":0" : ":1");
        }
        else if (command == "SVCC")
            Answer(player, "SVCC", req, TofuCharServices::Roster(player));
        else if (command == "SVCT")
            Answer(player, "SVCT", req, TofuCharServices::TalentSets(player));
        else if (command == "SVCD")
        {
            uint32 id = 0;
            if (args.size() > 2)
                ParseUInt(args[2], id);
            Answer(player, "SVCD", req, TofuCharServices::TalentSet(player, id), ":" + std::to_string(id));
        }
        else if (command == "SVCA")
            Answer(player, "SVCA", req, TofuCharServices::Realm(player));
        else if (command == "SVCX")
        {
            if (TofuCharServices::Act(player, field(2), field(3), field(4)))
                Answer(player, "SVCX", req, {});
            else
                SendError(player, req, "unknown");
        }
        else
            SendError(player, req, "unknown");
#else
        if (command == "SVCS")
            Answer(player, "SVCS", req, {}, ":0");
        else
            SendError(player, req, "unavailable");
#endif
    }
}

// Called by AddJournalTofuServer (JournalTofuServer.cpp): both pages are the Server tab's.
void AddJournalTofuServices()
{
    Journal::RegisterCommand("SVC", HandleServices, 1.0f);
}
