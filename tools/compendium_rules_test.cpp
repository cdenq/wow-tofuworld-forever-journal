// The Compendium's rules (src/JournalTofuCompendiumRules.h) on data exported from the world database: prints every page as the addon lays it out, and checks a few rows. Build and run: g++ -std=gnu++20 -Isrc -o /tmp/crt tools/compendium_rules_test.cpp && /tmp/crt <folder> [print|rows]
// <folder> holds three tab-separated files: items.tsv (id, name, class, subclass, item level, quality, gem properties; only items something gives), ways.tsv (via, skill, item made, how many, <item>*<count> joined by /), and loots.tsv (M or P, item milled or prospected, results joined by /). Expected last line: compendium rules test OK.
#include "JournalTofuCompendiumRules.h"
#include <cstdio>
#include <fstream>
#include <iostream>
#include <sstream>
#include <tuple>

using namespace Journal::Compendium;

static std::vector<std::string> Split(std::string const& text, char by)
{
    std::vector<std::string> out;
    std::stringstream stream(text);
    for (std::string part; std::getline(stream, part, by);)
        out.push_back(part);
    return out;
}

int main(int argc, char** argv)
{
    if (argc < 2)
        return 2;
    std::string const folder = argv[1];
    std::vector<Material> all;
    std::set<std::uint32_t> in;
    std::string line;
    for (std::ifstream f(folder + "/items.tsv"); std::getline(f, line);)
    {
        auto const v = Split(line, '\t');
        Material m{ std::uint32_t(std::stoul(v[0])), v[1], std::uint32_t(std::stoul(v[2])), std::uint32_t(std::stoul(v[3])), std::uint32_t(std::stoul(v[4])), std::uint32_t(std::stoul(v[5])), std::uint32_t(std::stoul(v[6])) };
        std::tie(m.page, m.group) = PageOf(m);
        if (m.page == NO_PAGE)
            continue;
        m.expansion = ExpansionOf(m);
        in.insert(m.id);
        all.push_back(m);
    }
    std::vector<Way> ways;
    for (std::ifstream f(folder + "/ways.tsv"); std::getline(f, line);)
    {
        auto const v = Split(line, '\t');
        Way w;
        w.via = Via(v[0][0]);
        w.skill = std::stoul(v[1]);
        w.out = std::stoul(v[2]);
        w.count = std::stoul(v[3]);
        bool whole = in.count(w.out);
        if (v.size() > 4)
            for (std::string const& r : Split(v[4], '/'))
            {
                w.in.emplace_back(std::stoul(r), std::stoul(r.substr(r.find('*') + 1)));
                whole = whole && in.count(w.in.back().first);
            }
        if (whole && !w.in.empty())
            ways.push_back(w);
    }
    std::vector<Yield> loots;
    for (std::ifstream f(folder + "/loots.tsv"); std::getline(f, line);)
    {
        auto const v = Split(line, '\t');
        Yield l{ Via(v[0][0]), std::uint32_t(std::stoul(v[1])), {} };
        for (std::string const& r : Split(v[2], '/'))
            l.out.push_back(std::stoul(r));
        loots.push_back(l);
    }
    Arrange(all, ways, loots);

    std::map<std::uint32_t, Material const*> byId;
    std::map<int, int> count;
    for (Material const& m : all)
    {
        byId[m.id] = &m;
        ++count[m.page];
    }
    // rows: the CMPI answer without eras and uses, for looking at the layout with tools/compendium_test.lua (its global COMPENDIUM_ROWS).
    if (argc > 2 && std::string(argv[2]) == "rows")
    {
        for (Material const& m : all)
            printf("I,%u,%d,%d,%d,%u,0,1,%u,%u,%s\n", m.id, m.page, m.expansion, m.group, m.quality, m.parent, m.set, m.name.c_str());
        for (Way const& w : ways)
        {
            printf("W,%c,%u,%u,%u,", w.via, w.skill, w.out, w.count);
            for (std::size_t i = 0; i < w.in.size(); ++i)
                printf("%s%u*%u", i ? "/" : "", w.in[i].first, w.in[i].second);
            printf("\n");
        }
        for (Yield const& l : loots)
        {
            std::string out;
            for (std::uint32_t id : l.out)
                if (in.count(id))
                    out += (out.empty() ? "" : "/") + std::to_string(id);
            if (in.count(l.in) && !out.empty())
                printf("L,%c,%u,%s\n", l.via, l.in, out.c_str());
        }
        return 0;
    }
    if (argc > 2)
        for (Material const& m : all)
        {
            std::string row;
            for (Material const* up = &m; up; up = up->parent ? byId[up->parent] : nullptr)
                row = (up->parent ? " > " : "") + up->name + row;
            printf("%d.%d.%d set %u\t%s\n", m.page, m.expansion, m.group, m.set, row.c_str());
        }
    int errors = 0;
    auto check = [&](std::uint32_t id, std::uint32_t parent)
    {
        if (!byId.count(id) || byId[id]->parent != parent)
        {
            printf("wrong: %u stands behind %u, not %u\n", id, byId.count(id) ? byId[id]->parent : 0, parent);
            ++errors;
        }
    };
    check(2841, 3576);      // Bronze Bar behind Tin Bar
    check(3859, 3575);      // Steel Bar behind Iron Bar
    check(3577, 2776);      // Gold Bar behind Gold Ore, not Iron Bar
    check(17771, 18562);    // Elementium Bar behind its ore
    check(12360, 12359);    // Arcanite Bar behind Thorium Bar
    check(35128, 23449);    // Hardened Khorium behind Khorium Bar
    check(7078, 0);         // Essence of Fire: transmutes run in circles
    check(22452, 22573);    // Primal Earth behind its mote
    check(22573, 0);
    check(35624, 37701);    // Eternal Earth behind Crystallized Earth
    check(22461, 25843);    // Runed Fel Iron Rod behind the plain one
    check(36919, 36918);    // Cardinal Ruby behind Scarlet Ruby
    for (Material const& m : all)
        if (m.parent == m.id)
            ++errors;
    for (auto const& [page, n] : count)
        printf("page %d: %d\n", page, n);
    printf("%zu items, %zu ways\n", all.size(), ways.size());
    printf(errors ? "%d errors\n" : "compendium rules test OK\n", errors);
    return errors != 0;
}
