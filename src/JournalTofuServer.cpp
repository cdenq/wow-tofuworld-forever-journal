/*
 * mod-forever-journal, Tofu Worldview fork: the Server tab, server side (batch dec18-journal, T9). Addon side: addon/Journal/TofuServer.lua.
 *
 * Shows Kreemo's "What's new in Azeroth?" pages (mod-tofu-innkeeper) in the Journal. The tab reads the menu Kreemo has loaded (tofu_innkeeper_api.h), never the file itself, so an edit to tofu_innkeeper_menu.yml plus .reload config changes Kreemo and the tab together. Only pages are sent: Kreemo's teleport and vendor buttons are left out. Built without mod-tofu-innkeeper, SRVT answers that the pages are not available.
 *
 * Node ids are the menu's node index + 1; they change when the file changes, so every answer carries the menu generation and the addon starts over when it changes.
 *
 *   SRVT:<req>                    -> SRVTR:<req>:<rows>:<available 0/1>:<generation>:<root id>, SRVTD rows, SRVTE
 *       N,<id>,<parent id>,<label>    every page under the root, depth first in file order; the root's own row has parent 0
 *   SRVP:<req>:<id>               -> SRVPR:<req>:<rows>:<generation>:<id>, SRVPD rows, SRVPE
 *       <n>,<piece>                   the page text, escaped (Journal::Escape) and then cut into pieces: join the pieces in order, then unescape. $B is a line break; $n, $c, and $r are the character's name, class, and race. A page with no text of its own shows its label (as Kreemo does). An unknown id gives no rows
 *   SRVS:<req>:<text>             -> SRVSR:<req>:<rows>:<generation>, SRVSD rows, SRVSE
 *       <id>                          the pages whose label or text contains the text (ASCII case-insensitive), in tree order
 *
 * Released under the MIT License.
 */

#include "Journal.h"
#include "JournalTofu.h"
#include "DBCStores.h"
#include "Player.h"
#include <cstdint>
#include <memory>
#include <string>
#include <vector>

#if __has_include("tofu_innkeeper_api.h")
#include "tofu_innkeeper_api.h"
#define TOFU_JOURNAL_HAS_INNKEEPER 1
#endif

namespace
{
    using namespace Journal;

    // The top-level button of Kreemo's menu whose pages the tab shows. When it is renamed or removed, the tab shows every top-level page instead.
    constexpr char const* ROOT_LABEL = "What's new in Azeroth?";

    // Escaped characters per text row: SRVPD:<req>:<n>, plus the piece stays well inside Journal::MAX_PAYLOAD.
    constexpr std::size_t PIECE_SIZE = 200;

    // Long enough for any page (Kreemo's limit is the client's gossip text, far below this).
    constexpr std::size_t TEXT_MAX = 16000;

    // Kreemo's gossip tokens as the client fills them: $B (line break), $N (name), $C (class), $R (race), either case.
    std::string Fill(Player* player, std::string const& text, bool forSearch)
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
                case 'B': case 'b':
                    out += forSearch ? ' ' : '\n';
                    break;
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

#ifdef TOFU_JOURNAL_HAS_INNKEEPER
    using TofuInnkeeperMenu::Kind;
    using TofuInnkeeperMenu::Node;
    using TofuInnkeeperMenu::Tree;

    // The pages the tab shows, depth first in file order, as node indexes; root is the "What's new" page, or -1 when it is missing (then every top-level page is shown).
    struct Pages
    {
        int32 root = -1;
        std::vector<uint32> order;
        std::vector<bool> shown;
    };

    void Walk(Tree const& tree, uint32 index, Pages& pages)
    {
        Node const& node = tree.nodes[index];
        if (node.kind != Kind::Page)
            return;
        pages.order.push_back(index);
        pages.shown[index] = true;
        for (uint32 child : node.children)
            if (child < tree.nodes.size())
                Walk(tree, child, pages);
    }

    Pages Collect(Tree const& tree)
    {
        Pages pages;
        pages.shown.assign(tree.nodes.size(), false);
        for (uint32 child : tree.rootChildren)
            if (child < tree.nodes.size() && tree.nodes[child].kind == Kind::Page && tree.nodes[child].label == ROOT_LABEL)
            {
                pages.root = int32(child);
                break;
            }
        if (pages.root >= 0)
            Walk(tree, uint32(pages.root), pages);
        else
            for (uint32 child : tree.rootChildren)
                if (child < tree.nodes.size())
                    Walk(tree, child, pages);
        return pages;
    }

    // A page's text as Kreemo shows it: its own text, else its label.
    std::string const& RawText(Node const& node)
    {
        return node.text.empty() ? node.label : node.text;
    }

    void HandleTree(Player* player, std::string const& req)
    {
        TofuInnkeeper::MenuSnapshot snap = TofuInnkeeper::GetMenuSnapshot();
        std::vector<std::string> rows;
        int32 root = -1;
        if (snap.tree)
        {
            Tree const& tree = *snap.tree;
            Pages pages = Collect(tree);
            root = pages.root;
            for (uint32 index : pages.order)
            {
                Node const& node = tree.nodes[index];
                // The parent as the tab sees it: 0 for the root (or, without one, for the top-level pages).
                uint32 parent = 0;
                if (int32(index) != pages.root && node.parent >= 0 && uint32(node.parent) < tree.nodes.size() && pages.shown[node.parent])
                    parent = uint32(node.parent) + 1;
                rows.push_back("N," + std::to_string(index + 1) + "," + std::to_string(parent) + "," + Escape(node.label, 120));
            }
        }
        Send(player, "SRVTR:" + req + ":" + std::to_string(rows.size()) + ":" + (snap.tree ? "1" : "0") + ":" + std::to_string(snap.generation) + ":" + std::to_string(root + 1));
        SendRows(player, "SRVTD:" + req, rows);
        Send(player, "SRVTE:" + req);
    }

    void HandlePage(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        TofuInnkeeper::MenuSnapshot snap = TofuInnkeeper::GetMenuSnapshot();
        uint32 id = 0;
        std::vector<std::string> rows;
        if (snap.tree && args.size() > 2 && ParseUInt(args[2], id) && id > 0 && id <= snap.tree->nodes.size())
        {
            Tree const& tree = *snap.tree;
            Pages pages = Collect(tree);
            if (pages.shown[id - 1])
            {
                std::vector<std::string> pieces = Cut(Escape(Fill(player, RawText(tree.nodes[id - 1]), false), TEXT_MAX), PIECE_SIZE);
                for (std::size_t i = 0; i < pieces.size(); ++i)
                    rows.push_back(std::to_string(i + 1) + "," + pieces[i]);
            }
        }
        Send(player, "SRVPR:" + req + ":" + std::to_string(rows.size()) + ":" + std::to_string(snap.generation) + ":" + std::to_string(id));
        SendRows(player, "SRVPD:" + req, rows);
        Send(player, "SRVPE:" + req);
    }

    void HandleSearch(Player* player, std::string const& req, std::vector<std::string_view> const& args)
    {
        TofuInnkeeper::MenuSnapshot snap = TofuInnkeeper::GetMenuSnapshot();
        std::vector<std::string> rows;
        std::string needle = args.size() > 2 ? Lower(args[2]) : std::string();
        if (snap.tree && needle.size() >= 2)
        {
            Tree const& tree = *snap.tree;
            Pages pages = Collect(tree);
            for (uint32 index : pages.order)
            {
                Node const& node = tree.nodes[index];
                if (Lower(node.label).find(needle) != std::string::npos || Lower(Fill(player, RawText(node), true)).find(needle) != std::string::npos)
                    rows.push_back(std::to_string(index + 1));
            }
        }
        Send(player, "SRVSR:" + req + ":" + std::to_string(rows.size()) + ":" + std::to_string(snap.generation));
        SendRows(player, "SRVSD:" + req, rows);
        Send(player, "SRVSE:" + req);
    }
#else
    void HandleTree(Player* player, std::string const& req)
    {
        Send(player, "SRVTR:" + req + ":0:0:0:0");
        Send(player, "SRVTE:" + req);
    }

    void HandlePage(Player* player, std::string const& req, std::vector<std::string_view> const& /*args*/)
    {
        Send(player, "SRVPR:" + req + ":0:0:0");
        Send(player, "SRVPE:" + req);
    }

    void HandleSearch(Player* player, std::string const& req, std::vector<std::string_view> const& /*args*/)
    {
        Send(player, "SRVSR:" + req + ":0:0");
        Send(player, "SRVSE:" + req);
    }
#endif

    void HandleServer(Player* player, std::string_view command, std::string const& req, std::vector<std::string_view> const& args)
    {
        if (command == "SRVT")
            HandleTree(player, req);
        else if (command == "SRVP")
            HandlePage(player, req, args);
        else if (command == "SRVS")
            HandleSearch(player, req, args);
        else
            SendError(player, req, "unknown");
    }
}

void AddJournalTofuServer()
{
    Journal::RegisterCommand("SRV", HandleServer, 1.0f);
}
