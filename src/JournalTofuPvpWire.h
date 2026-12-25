/*
 * mod-forever-journal, Tofu Worldview fork: the fields of the PvP tab's requests, read in one place.
 *
 * A handler gets the whole split message: args[0] is the command, args[1] the request id, and the first field args[2] (JournalTofu.h). Every PvP handler reads its fields through these functions, never from args itself.
 * Standard library only, so tools/pvp_wire_test.cpp compiles it alone and checks it against the messages the addon really sends.
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_PVP_WIRE_H
#define MOD_JOURNAL_TOFU_PVP_WIRE_H

#include <cstddef>
#include <string_view>
#include <vector>

namespace Journal::PvpWire
{
    using Args = std::vector<std::string_view>;

    constexpr std::size_t FIRST_FIELD = 2;

    // The nth field after the request id, counted from 0; empty when the message has none.
    inline std::string_view Field(Args const& args, std::size_t n)
    {
        return args.size() > FIRST_FIELD + n ? args[FIRST_FIELD + n] : std::string_view();
    }

    // A one-letter field when it is one of the allowed letters, else 0.
    inline char Letter(Args const& args, std::size_t n, std::string_view allowed)
    {
        std::string_view field = Field(args, n);
        return field.size() == 1 && allowed.find(field[0]) != std::string_view::npos ? field[0] : '\0';
    }

    // PVPA, PVPM, PVPB, PVPL: A or H; 0 when left out (the player's own team).
    inline char Team(Args const& args)
    {
        return Letter(args, 0, "AH");
    }

    // PVPK: the master view, E (the account), A, or H; 0 when left out (the player's own team).
    inline char View(Args const& args)
    {
        return Letter(args, 0, "EAH");
    }

    // PVPS: grant the rank titles now, and the Auto-sync setting: 1, 0, or - to leave it (0 when missing).
    struct RankSync
    {
        bool grant = false;
        char autoSync = '\0';
    };

    inline RankSync ReadRankSync(Args const& args)
    {
        return { Letter(args, 0, "01") == '1', Letter(args, 1, "01-") };
    }

    // PVPY: the sub-tab to sync.
    inline std::string_view Tab(Args const& args)
    {
        return Field(args, 0);
    }

    // PVPU: the sub-tab whose Auto-sync to set (rank, bg, arena, world, bounty, combat, or bosses) and 1 or 0; an empty tab reads the settings only. value is 0 (the null character) when missing or wrong.
    struct AutoSet
    {
        std::string_view tab;
        char value = '\0';
    };

    inline AutoSet ReadAutoSet(Args const& args)
    {
        return { Field(args, 0), Letter(args, 1, "01") };
    }

    // PVPQ: the team size (2, 3, or 5) and the mode: S a skirmish alone, G a skirmish with the group, R a rated game. 0 for a field that is missing or wrong.
    struct ArenaJoin
    {
        unsigned char size = 0;
        char mode = '\0';
    };

    inline ArenaJoin ReadArenaJoin(Args const& args)
    {
        char const size = Letter(args, 0, "235");
        return { static_cast<unsigned char>(size ? size - '0' : 0), Letter(args, 1, "SGR") };
    }

    // PVPV: H the vendors that take honor, P arena points; 0 when missing or wrong. Then the vendor to flag on the map, empty for the list.
    inline char Points(Args const& args)
    {
        return Letter(args, 0, "HP");
    }

    inline std::string_view Vendor(Args const& args)
    {
        return Field(args, 1);
    }

    // PVPW: S to join Wintergrasp alone, G with the group; 0 when missing or wrong.
    inline char WintergraspJoin(Args const& args)
    {
        return Letter(args, 0, "SG");
    }
}

#endif
