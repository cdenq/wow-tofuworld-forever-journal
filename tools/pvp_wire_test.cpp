// mod-forever-journal, Tofu Worldview fork: checks that the server reads the PvP tab's request fields where the addon puts them (src/JournalTofuPvpWire.h).
//
// The addon smoke test's server is a Lua stand-in, so it can't see a C++ handler that reads the wrong field. This test takes the messages the addon really sends (the smoke test prints each one as "  -> <message>"), splits them as Dispatch in src/Journal.cpp does, and reads them with the header the handlers use. It also fails when a PvP source file indexes args itself.
//
// From the repo, with the smoke test's output in smoke.log:
//   g++ -std=gnu++20 -Wall -Wextra tools/pvp_wire_test.cpp -o /tmp/pvp_wire_test
//   /tmp/pvp_wire_test src < smoke.log

#include "../src/JournalTofuPvpWire.h"
#include <filesystem>
#include <fstream>
#include <iostream>
#include <map>
#include <string>

using namespace Journal;

namespace
{
    int sErrors = 0;

    void Check(bool ok, std::string const& what)
    {
        if (ok)
            return;
        ++sErrors;
        std::cout << "FAIL: " << what << "\n";
    }

    // As Split in src/Journal.cpp: every field, empty ones included.
    PvpWire::Args Split(std::string_view text)
    {
        PvpWire::Args parts;
        std::size_t start = 0;
        for (std::size_t pos = text.find(':'); pos != std::string_view::npos; pos = text.find(':', start))
        {
            parts.push_back(text.substr(start, pos - start));
            start = pos + 1;
        }
        parts.push_back(text.substr(start));
        return parts;
    }

    // Every message the addon sent must read as complete: no field missing or out of place.
    void CheckSent(std::string const& message, std::map<std::string, int>& seen)
    {
        PvpWire::Args args = Split(message);
        std::string const command(args[0]);
        ++seen[command];
        if (command == "PVPK")
            Check(PvpWire::View(args) != 0, message + ": no view read");
        else if (command == "PVPA" || command == "PVPM" || command == "PVPB" || command == "PVPL")
            Check(PvpWire::Team(args) != 0, message + ": no team read");
        else if (command == "PVPV")
            Check(PvpWire::Points(args) != 0 && (args.size() < 4 || !PvpWire::Vendor(args).empty()), message + ": no points or vendor read");
        else if (command == "PVPS")
            Check(PvpWire::ReadRankSync(args).autoSync != 0, message + ": no Auto-sync field read");
        else if (command == "PVPU")
        {
            PvpWire::AutoSet const set = PvpWire::ReadAutoSet(args);
            Check(set.tab.empty() || ((set.tab == "rank" || set.tab == "bg" || set.tab == "arena" || set.tab == "world" || set.tab == "bounty" || set.tab == "combat" || set.tab == "bosses") && set.value), message + ": no sub-tab or setting read");
        }
        else if (command == "PVPY")
        {
            std::string_view const tab = PvpWire::Tab(args);
            Check(tab == "bg" || tab == "arena" || tab == "world" || tab == "combat" || tab == "bosses", message + ": no sub-tab read");
        }
        else if (command == "PVPQ")
        {
            PvpWire::ArenaJoin const join = PvpWire::ReadArenaJoin(args);
            Check(join.size && join.mode, message + ": no team size or mode read");
        }
        else if (command == "PVPW")
            Check(PvpWire::WintergraspJoin(args) != 0, message + ": no way to join read");
        else
            Check(command == "PVP" || command == "PVPC" || command == "PVPF" || command == "PVPG" || command == "PVPT", message + ": a PvP command this test doesn't know");
    }
}

int main(int argc, char** argv)
{
    // The values, for messages written out by hand.
    Check(PvpWire::Team(Split("PVPK:12:H")) == 'H' && PvpWire::Team(Split("PVPK:12:A")) == 'A' && PvpWire::Team(Split("PVPK:12")) == 0, "team");
    Check(PvpWire::Team(Split("PVPK:A")) == 0, "the request id read as the team");
    Check(PvpWire::View(Split("PVPK:12:E")) == 'E' && PvpWire::View(Split("PVPK:12:H")) == 'H' && PvpWire::View(Split("PVPK:12:C")) == 0 && PvpWire::View(Split("PVPK:12")) == 0, "view");
    Check(PvpWire::Team(Split("PVPA:12:E")) == 0, "the account view read as a team");
    PvpWire::RankSync sync = PvpWire::ReadRankSync(Split("PVPS:7:1:-"));
    Check(sync.grant && sync.autoSync == '-', "Sync now");
    sync = PvpWire::ReadRankSync(Split("PVPS:1:0:0"));
    Check(!sync.grant && sync.autoSync == '0', "Auto-sync off");
    sync = PvpWire::ReadRankSync(Split("PVPS:0:0:1"));
    Check(!sync.grant && sync.autoSync == '1', "Auto-sync on");
    Check(PvpWire::Tab(Split("PVPY:3:bg")) == "bg", "sub-tab");
    PvpWire::AutoSet set = PvpWire::ReadAutoSet(Split("PVPU:4:arena:0"));
    Check(set.tab == "arena" && set.value == '0', "Auto-sync set");
    set = PvpWire::ReadAutoSet(Split("PVPU:4"));
    Check(set.tab.empty() && !set.value, "Auto-sync read");
    set = PvpWire::ReadAutoSet(Split("PVPU:4:bg:x"));
    Check(!set.value, "a bad Auto-sync value read");
    PvpWire::ArenaJoin join = PvpWire::ReadArenaJoin(Split("PVPQ:2:5:R"));
    Check(join.size == 5 && join.mode == 'R', "arena join");
    join = PvpWire::ReadArenaJoin(Split("PVPQ:5:R"));
    Check(!join.size && !join.mode, "the request id read as the team size");

    Check(PvpWire::WintergraspJoin(Split("PVPW:8:G")) == 'G' && PvpWire::WintergraspJoin(Split("PVPW:8:S")) == 'S' && PvpWire::WintergraspJoin(Split("PVPW:8")) == 0, "Wintergrasp join");

    // The messages the addon sent.
    std::map<std::string, int> seen;
    std::string line;
    while (std::getline(std::cin, line))
        if (line.rfind("  -> PVP", 0) == 0)
            CheckSent(line.substr(5), seen);
    for (char const* command : { "PVP", "PVPA", "PVPB", "PVPC", "PVPF", "PVPG", "PVPK", "PVPL", "PVPM", "PVPQ", "PVPS", "PVPT", "PVPU", "PVPW", "PVPY" })
        Check(seen[command] > 0, std::string("the smoke test never sent ") + command);

    // No PvP file reads args on its own.
    int files = 0;
    for (auto const& entry : std::filesystem::directory_iterator(argc > 1 ? argv[1] : "src"))
    {
        std::string const name = entry.path().filename().string();
        if (name.rfind("JournalTofuPvp", 0) != 0 || name == "JournalTofuPvpWire.h")
            continue;
        ++files;
        std::ifstream file(entry.path());
        for (int number = 1; std::getline(file, line); ++number)
            Check(line.find("args[") == std::string::npos, name + ":" + std::to_string(number) + " reads args itself; use JournalTofuPvpWire.h");
    }
    Check(files > 0, "no PvP source files found");

    std::cout << (sErrors ? std::to_string(sErrors) + " error(s)" : std::string("OK")) << "\n";
    return sErrors ? 1 : 0;
}
