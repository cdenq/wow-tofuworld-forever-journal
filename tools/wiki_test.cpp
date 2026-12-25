// Test of the Wiki's file reader, and a check of real files. Build and run: g++ -std=c++20 -Wall -Wextra tools/wiki_test.cpp -o /tmp/wiki_test && /tmp/wiki_test [file.yml ...]

#include "../src/JournalTofuWiki.h"
#include <cstdio>
#include <fstream>
#include <sstream>

using namespace Journal::Wiki;

static int failures = 0;

static void Check(bool ok, char const* what)
{
    if (ok)
        return;
    ++failures;
    std::printf("FAILED: %s\n", what);
}

static std::string ErrorOf(std::string const& text)
{
    std::istringstream in(text);
    Category out;
    std::string error;
    return Parse(in, out, error) ? "" : error;
}

int main(int argc, char** argv)
{
    std::istringstream in("\xEF\xBB\xBF# comment\r\ncategory: \"Landro's: \\\"Boxes\\\"\"\r\nicon: INV_Misc_Gift_02\r\ntext: |\r\n  Gold line.\r\n\r\n  # not a comment: kept\r\n    - deeper  \r\n\r\nsections:\r\n  - section: 'It''s one'\r\n    pages:\r\n      # comment\r\n      - page: First: page\r\n        text: one line\r\n      - page: Empty\r\n  - section: Two\r\n    text: |\r\n      x\r\n");
    Category c;
    std::string error;
    Check(Parse(in, c, error), "a good file");
    Check(c.size() == 5, "five entries");
    if (c.size() == 5)
    {
        Check(c[0].name == "Landro's: \"Boxes\"" && c[0].icon == "INV_Misc_Gift_02" && c[0].parent == -1, "the category");
        Check(c[0].text == "Gold line.\n\n# not a comment: kept\n  - deeper", "the block text");
        Check(c[1].name == "It's one" && c[1].parent == 0, "the section");
        Check(c[2].name == "First: page" && c[2].text == "one line" && c[2].parent == 1, "the page");
        Check(c[3].text.empty() && c[4].parent == 0 && c[4].text == "x", "the empty page and the last section");
    }
    Check(ErrorOf("category: A\nsections:\n  - section: B\n    colour: red\n") == "line 4: unknown key \"colour\"; expected icon, text, sections, or pages", "an unknown key");
    Check(ErrorOf("category: A\nsections:\n  - page: B\n") == "line 3: a page outside a section", "a page outside a section");
    Check(ErrorOf("category: A\ntext: |\n  one\nloose words\n").compare(0, 7, "line 4:") == 0, "a loose line");
    Check(ErrorOf("category: A\n\ticon: x\n") == "line 2: indent with spaces, not tabs", "a tab");
    Check(!ErrorOf("").empty() && !ErrorOf("icon: x\n").empty(), "a file without a category");

    for (int i = 1; i < argc; ++i)
    {
        std::ifstream file(argv[i], std::ios::binary);
        if (!file || !Parse(file, c, error))
        {
            ++failures;
            std::printf("%s: %s\n", argv[i], file ? error.c_str() : "cannot be opened");
            continue;
        }
        std::printf("%s: %zu entries\n", argv[i], c.size());
    }
    std::printf(failures ? "%d failure(s)\n" : "wiki test OK\n", failures);
    return failures ? 1 : 0;
}
