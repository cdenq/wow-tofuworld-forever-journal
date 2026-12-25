/*
 * mod-forever-journal, Tofu Worldview fork: the reader of the Wiki's files, one per category (configs/modules/mod_forever_journal_wiki/). Only standard headers, so tools/wiki_test.cpp builds it without the core.
 *
 * The files are valid YAML, but they are read line by line, so a mistake is named with its line number:
 *
 *   category: Collections
 *   icon: Ability_Mount_WhiteTiger      (an icon file name, without path; optional everywhere)
 *   text: |                             (optional; a single line may follow "text:" instead)
 *     Page text. Its lines are indented deeper than "text:".
 *   sections:
 *     - section: Landro and Codes
 *       icon: INV_Misc_Gift_02
 *       text: |
 *         ...
 *       pages:
 *         - page: "Landro's Gift Box"
 *           text: |
 *             ...
 *
 * A name may stand in quotes. Lines that start with # are comments, except inside a text. The markup of the texts is the addon's business (addon/Journal/TofuServer.lua).
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_WIKI_H
#define MOD_JOURNAL_TOFU_WIKI_H

#include <cstddef>
#include <istream>
#include <string>
#include <vector>

namespace Journal::Wiki
{
    struct Entry
    {
        std::string name;
        std::string icon;
        std::string text;
        int parent = -1;    // index in the category's list; the category itself is entry 0
    };

    // A category file's entries, depth first in file order.
    using Category = std::vector<Entry>;

    inline std::size_t Indent(std::string const& line)
    {
        std::size_t const at = line.find_first_not_of(' ');
        return at == std::string::npos ? line.size() : at;
    }

    inline std::string Trim(std::string const& text)
    {
        std::size_t const first = text.find_first_not_of(" \t");
        if (first == std::string::npos)
            return "";
        return text.substr(first, text.find_last_not_of(" \t") - first + 1);
    }

    // Takes the quotes off a YAML string: "..." with \" and \\, or '...' with ''.
    inline std::string Unquote(std::string const& value)
    {
        if (value.size() < 2 || value.front() != value.back() || (value.front() != '"' && value.front() != '\''))
            return value;
        char const quote = value.front();
        std::string out;
        for (std::size_t i = 1; i + 1 < value.size(); ++i)
        {
            if (i + 2 < value.size() && ((quote == '"' && value[i] == '\\') || (quote == '\'' && value[i] == '\'' && value[i + 1] == '\'')))
                ++i;
            out += value[i];
        }
        return out;
    }

    // Reads one category file. On a mistake it returns false and error says which line and what.
    inline bool Parse(std::istream& in, Category& out, std::string& error)
    {
        out.clear();
        std::vector<std::string> lines;
        for (std::string line; std::getline(in, line);)
        {
            if (!line.empty() && line.back() == '\r')
                line.pop_back();
            lines.push_back(line);
        }
        if (!lines.empty() && lines[0].compare(0, 3, "\xEF\xBB\xBF") == 0)
            lines[0].erase(0, 3);

        int section = -1;
        auto const fail = [&error](std::size_t index, std::string const& what)
        {
            error = "line " + std::to_string(index + 1) + ": " + what;
            return false;
        };

        for (std::size_t i = 0; i < lines.size(); ++i)
        {
            std::string body = Trim(lines[i]);
            if (body.empty() || body[0] == '#')
                continue;
            if (lines[i].find('\t') < lines[i].find_first_not_of(" \t"))
                return fail(i, "indent with spaces, not tabs");

            std::size_t indent = Indent(lines[i]);
            bool const item = body.compare(0, 2, "- ") == 0;
            if (item)
            {
                body = Trim(body.substr(2));
                indent += 2;
            }
            std::size_t const colon = body.find(':');
            if (colon == std::string::npos)
                return fail(i, "expected \"key: value\"; a line of text must be indented deeper than its \"text:\"");
            std::string const key = body.substr(0, colon);
            std::string const value = Trim(body.substr(colon + 1));

            if (key == "category" || key == "section" || key == "page")
            {
                bool const category = key == "category";
                if (category == item)
                    return fail(i, category ? "\"category:\" takes no dash" : "\"" + key + ":\" needs a dash before it");
                if (category != out.empty())
                    return fail(i, category ? "a second category in one file" : "the file must start with \"category:\"");
                if (key == "page" && section < 0)
                    return fail(i, "a page outside a section");
                Entry entry;
                entry.name = Unquote(value);
                if (entry.name.empty())
                    return fail(i, "the " + key + " has no name");
                entry.parent = category ? -1 : key == "section" ? 0 : section;
                if (key == "section")
                    section = int(out.size());
                out.push_back(entry);
                continue;
            }

            if (item)
                return fail(i, "unknown entry \"" + key + "\"; expected section or page");
            if (out.empty())
                return fail(i, "the file must start with \"category:\"");
            Entry& entry = out.back();

            if (key == "sections" || key == "pages")
            {
                if (!value.empty())
                    return fail(i, "nothing may follow \"" + key + ":\" on its line");
            }
            else if (key == "icon")
                entry.icon = Unquote(value);
            else if (key == "text")
            {
                if (value != "|" && value != "|-")
                {
                    entry.text = Unquote(value);
                    continue;
                }
                // The block: blank lines and lines indented deeper than the key. The first one with text sets the indent taken off.
                std::size_t cut = 0;
                std::size_t blanks = 0;
                while (i + 1 < lines.size())
                {
                    std::string const& next = lines[i + 1];
                    bool const blank = next.find_first_not_of(" \t") == std::string::npos;
                    if (!blank && Indent(next) <= indent)
                        break;
                    ++i;
                    if (blank)
                    {
                        ++blanks;
                        continue;
                    }
                    if (!cut)
                        cut = Indent(next);
                    if (Indent(next) < cut)
                        return fail(i, "this line of text is indented less than the first one");
                    if (!entry.text.empty())
                        entry.text.append(blanks + 1, '\n');
                    blanks = 0;
                    entry.text += next.substr(cut, next.find_last_not_of(" \t") - cut + 1);
                }
            }
            else
                return fail(i, "unknown key \"" + key + "\"; expected icon, text, sections, or pages");
        }

        if (out.empty())
            return fail(0, "the file has no \"category:\"");
        return true;
    }
}

#endif
