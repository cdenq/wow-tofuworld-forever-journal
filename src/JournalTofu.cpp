/*
 * mod-forever-journal, Tofu Worldview fork: the command registry (JournalTofu.h).
 *
 * Released under the MIT License.
 */

#include "JournalTofu.h"
#include "Log.h"
#include <array>
#include <memory>

namespace Journal::Tofu
{
    namespace
    {
        // Every command Journal.cpp answers itself.
        constexpr std::array<std::string_view, 31> UPSTREAM_COMMANDS = { "HELLO", "OPENED", "E", "D", "B", "S", "A", "L", "K",
            "Q", "QD", "H", "M", "F", "C", "W", "O", "T", "G", "Z", "X", "I", "N", "Y", "U", "V", "J", "P", "R", "UQ", "OPEN" };

        // Filled at script load, read on the world thread: never changed once the world runs.
        std::vector<std::unique_ptr<Command>>& Registry()
        {
            static std::vector<std::unique_ptr<Command>> registry;
            return registry;
        }

        bool StartsWith(std::string_view text, std::string_view prefix)
        {
            return text.size() >= prefix.size() && text.compare(0, prefix.size(), prefix) == 0;
        }
    }

    Command const* FindCommand(std::string_view command)
    {
        for (auto const& c : Registry())
            if (StartsWith(command, c->prefix))
                return c.get();
        return nullptr;
    }
}

namespace Journal
{
    bool RegisterCommand(std::string_view prefix, CommandHandler handler, float cost)
    {
        using namespace Tofu;
        bool valid = prefix.size() >= 2 && prefix.size() <= 8 && handler;
        for (char ch : prefix)
            if (!((ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9')))
                valid = false;
        for (std::string_view upstream : UPSTREAM_COMMANDS)
            if (prefix == upstream)
                valid = false;
        for (auto const& c : Registry())
            if (StartsWith(c->prefix, prefix) || StartsWith(prefix, c->prefix))
                valid = false;
        if (!valid)
        {
            LOG_ERROR("module", "mod-forever-journal: command prefix '{}' refused (bad, taken or overlapping)", prefix);
            return false;
        }
        auto command = std::make_unique<Command>();
        command->prefix = std::string(prefix);
        command->handler = std::move(handler);
        command->cost = cost > 0.0f ? cost : 1.0f;
        Registry().push_back(std::move(command));
        return true;
    }
}
