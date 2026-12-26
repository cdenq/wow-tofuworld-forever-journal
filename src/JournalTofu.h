/*
 * mod-forever-journal, Tofu Worldview fork: the extension points the Tofu tabs build on.
 *
 * A Tofu tab is one server file src/JournalTofu<Tab>.cpp and one addon file
 * addon/Journal/Tofu<Tab>.lua. The server file defines AddJournalTofu<Tab>(), which the loader
 * calls once at script load; from there it registers its addon commands with
 * Journal::RegisterCommand and, when it needs item or spell sources, a provider with
 * Journal::Sources::AddProvider (JournalSources.h).
 *
 * Reserved command prefixes (multi-letter, so they never shadow an upstream command):
 *   ACH, TTL  JournalTofuAchievements.cpp   achievements and titles
 *   STAT      JournalTofuStatistics.cpp     statistics of the account and each faction
 *   CHL       JournalTofuChallenges.cpp     mod-challenge-modes challenges and progression tiers
 *   GEAR      JournalTofuGear.cpp           tier sets and legendaries
 *   STB       JournalTofuCollectStable.cpp  the Stable: stored hunter pets and pet looks
 *   PROF      JournalTofuProfessions.cpp    professions and recipes
 *   BTY       JournalTofuBounty.cpp         rares, world bosses, and critters
 *   QST       JournalQuests.cpp             where a quest comes from
 *   EXP       JournalTofuExplore.cpp        the Exploration map
 *   LIB       JournalTofuLibrary.cpp        the Library
 *   PVP       JournalTofuPvp.cpp            PvP
 *   LFD       JournalTofuRedirect.cpp       Dungeon Finder
 *   SRV       JournalTofuServer.cpp         the Server tab
 *   PNT       JournalTofuPatches.cpp        patch notes and their login pop-up
 *   CST       JournalTofuStats.cpp          the Character Stats tab
 *   ACCT      JournalAccount.cpp            account-wide progress (not a tab)
 *   SYNC      JournalTofuSync.cpp           Sync, from the account to the character (not a tab)
 *   none      JournalTofuGoals.cpp          the server's own achievements, 60018 to 60321 (no commands)
 *   none      JournalTofuGoalsProfessions.cpp   the profession achievements, 60600 to 60749 (no commands)
 *   none      JournalTofuFishing.cpp        Fish caught counts only fish (no commands)
 *
 * Wire format as upstream's: "<COMMAND>:<request id>:<field>...", at most 8 fields in all
 * (Journal.cpp drops longer messages). A registered prefix owns every command that starts with
 * it, so a tab may use "ACH", "ACHL" and "ACHD" with one registration.
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_H
#define MOD_JOURNAL_TOFU_H

#include "Define.h"
#include <functional>
#include <string>
#include <string_view>
#include <vector>

class Player;

namespace Journal
{
    // A Tofu command's handler: the command as sent (it starts with the registered prefix), the
    // request id, and every field of the message (args[0] is the command, args[1] the request id).
    // Runs on the world thread, like the upstream handlers.
    using CommandHandler = std::function<void(Player* player, std::string_view command, std::string const& req,
        std::vector<std::string_view> const& args)>;

    // Registers a command prefix. Call only from an AddJournalTofu<Tab>() function (script load,
    // before the world runs). cost: the request budget it takes (upstream's long answers take 6, a
    // short one 1). Refused, with an error in the log, when the prefix is not 2 to 8 upper case
    // letters or digits, is an upstream command, or is a prefix of a registered one or the other
    // way round. Upstream commands are always matched first.
    bool RegisterCommand(std::string_view prefix, CommandHandler handler, float cost = 1.0f);

    namespace Tofu
    {
        struct Command
        {
            std::string prefix;
            CommandHandler handler;
            float cost = 1.0f;
        };

        // The registered command that owns a command name, or nullptr.
        Command const* FindCommand(std::string_view command);
    }
}

// One per Tofu tab, each defined in its own src/JournalTofu<Tab>.cpp; the loader calls them all.
void AddJournalTofuAchievements();
void AddJournalTofuStatistics();
void AddJournalTofuChallenges();
void AddJournalTofuGear();
void AddJournalTofuCollectStable();
void AddJournalTofuProfessions();
void AddJournalTofuBounty();
void AddJournalTofuPvp();
void AddJournalTofuRedirect();
void AddJournalTofuServer();
void AddJournalTofuPatches();
void AddJournalTofuStats();
// Not a tab: the account-wide progress reads every tab uses (JournalAccount.cpp, Account X1); also declared in JournalAccount.h.
void AddJournalTofuAccount();
// Not a tab: Sync now and Auto-sync, from the account to the character (JournalTofuSync.h).
void AddJournalTofuSync();
// Not a tab: records toy and consumable use for the Toys and Consumables tabs (JournalCollections.cpp, T2).
void AddJournalTofuCollections();
// Not a tab: Fish caught counts only fish (JournalTofuFishing.cpp).
void AddJournalTofuFishing();

#endif
