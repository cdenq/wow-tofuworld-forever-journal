/*
 * mod-forever-journal, Tofu Worldview fork: which items the Compendium of trade goods holds, on which page, and which item each one is made from (Chris, 2026-12-26; claude/cj/professions.md, Compendium). Used by JournalTofuCompendium.cpp; plain C++ without the core, so tools/compendium_rules_test.cpp can run it on exported data.
 *
 * The rule is the item's class and subclass; HAND names what the subclass files wrongly, and LEFT_OUT the finished goods, tools, and containers among the trade goods. To move an item to another page, or to leave one out, edit those two.
 *
 * Released under the MIT License.
 */

#ifndef MOD_JOURNAL_TOFU_COMPENDIUM_RULES_H
#define MOD_JOURNAL_TOFU_COMPENDIUM_RULES_H

#include <algorithm>
#include <cstdint>
#include <map>
#include <set>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace Journal::Compendium
{
    // The pages, in the order of the sidebar. The addon has the same numbers (TofuProfessions.lua, PAGES).
    enum Page : std::uint8_t { NO_PAGE = 0, ORE = 1, STONE = 2, HERBS = 3, CLOTH = 4, LEATHER = 5, GEMS = 6, FISH = 7, MEAT = 8, ELEMENTALS = 9, ENCHANTING = 10, PARTS = 11 };

    // What stands together under one heading of a page; NO_GROUP has none. The addon has the same numbers (GROUPS).
    enum Group : std::uint8_t { NO_GROUP = 0, DUSTS = 1, ESSENCES = 2, SHARDS = 3, RODS = 4, HIDES = 5, SCALES = 6, CREATURE_PARTS = 7, THREADS = 8, DYES = 9, VIALS = 10, PARCHMENT = 11, PEARLS = 12, CLAMS = 13, SPICES = 14, ORBS = 15, POWDERS = 16, SETTINGS = 17, FLUXES = 18 };

    enum Expansion : std::uint8_t { VANILLA = 1, OUTLAND = 2, NORTHREND = 3 };

    // How one material becomes another.
    enum Via : char { CRAFT = 'S', TRANSMUTE = 'T', COMBINE = 'U', MILL = 'M', PROSPECT = 'P' };

    struct Material
    {
        std::uint32_t id = 0;
        std::string name;
        std::uint32_t itemClass = 0;
        std::uint32_t subClass = 0;
        std::uint32_t itemLevel = 0;
        std::uint32_t quality = 0;
        std::uint32_t gemProperties = 0;
        // Worked out below.
        Page page = NO_PAGE;
        Group group = NO_GROUP;
        Expansion expansion = VANILLA;
        std::uint32_t parent = 0;   // the item of the same page it stands behind, 0 for the start of a row
        std::uint32_t set = 0;      // milled together: the lowest pigment those herbs give, on the herbs and the pigments; prospected: the ore, on the gems
    };

    struct Way
    {
        Via via = CRAFT;
        std::uint32_t skill = 0;
        std::uint32_t out = 0;
        std::uint32_t count = 1;
        std::vector<std::pair<std::uint32_t, std::uint32_t>> in;   // item, how many
    };

    // Milling and prospecting: one item gives any of several.
    struct Yield
    {
        Via via = MILL;
        std::uint32_t in = 0;
        std::vector<std::uint32_t> out;
    };

    struct Placed { std::uint32_t id; Page page; Group group; };
    inline constexpr Placed HAND[] =
    {
        { 3857, ORE, NO_GROUP }, { 18567, ORE, NO_GROUP },                                              // Coal, Elemental Flux
        { 22202, STONE, NO_GROUP }, { 22203, STONE, NO_GROUP }, { 2880, STONE, FLUXES }, { 3466, STONE, FLUXES }, { 4471, STONE, FLUXES }, { 24243, STONE, FLUXES }, { 46849, STONE, FLUXES }, { 9262, STONE, FLUXES },
        { 3371, HERBS, VIALS }, { 3372, HERBS, VIALS }, { 8925, HERBS, VIALS }, { 18256, HERBS, VIALS }, { 40411, HERBS, VIALS },
        { 39354, HERBS, PARCHMENT }, { 10648, HERBS, PARCHMENT }, { 39501, HERBS, PARCHMENT }, { 39502, HERBS, PARCHMENT },
        { 38682, HERBS, PARCHMENT }, { 37602, HERBS, PARCHMENT }, { 43145, HERBS, PARCHMENT }, { 39349, HERBS, PARCHMENT }, { 39350, HERBS, PARCHMENT }, { 43146, HERBS, PARCHMENT },
        { 2324, CLOTH, DYES }, { 2325, CLOTH, DYES }, { 2604, CLOTH, DYES }, { 2605, CLOTH, DYES }, { 4340, CLOTH, DYES }, { 4341, CLOTH, DYES }, { 4342, CLOTH, DYES }, { 6260, CLOTH, DYES }, { 6261, CLOTH, DYES }, { 9210, CLOTH, DYES }, { 10290, CLOTH, DYES },
        { 21882, CLOTH, NO_GROUP },                                                                     // Soul Essence
        { 1288, LEATHER, CREATURE_PARTS }, { 1475, LEATHER, CREATURE_PARTS }, { 3164, LEATHER, CREATURE_PARTS }, { 4402, LEATHER, CREATURE_PARTS }, { 4589, LEATHER, CREATURE_PARTS }, { 5635, LEATHER, CREATURE_PARTS }, { 5637, LEATHER, CREATURE_PARTS },
        { 18512, LEATHER, CREATURE_PARTS }, { 19441, LEATHER, CREATURE_PARTS }, { 8151, LEATHER, CREATURE_PARTS }, { 8152, LEATHER, CREATURE_PARTS }, { 12804, LEATHER, CREATURE_PARTS }, { 19943, LEATHER, CREATURE_PARTS }, { 878, LEATHER, CREATURE_PARTS },
        { 5116, LEATHER, CREATURE_PARTS }, { 8168, LEATHER, CREATURE_PARTS }, { 18240, LEATHER, CREATURE_PARTS }, { 7072, LEATHER, SCALES },
        { 4289, LEATHER, HIDES }, { 8150, LEATHER, HIDES }, { 15409, LEATHER, HIDES },                  // the salts that cure hides
        { 4611, GEMS, PEARLS }, { 36784, GEMS, PEARLS },                                                // Blue Pearl, Siren's Tear
        { 6358, FISH, NO_GROUP }, { 6359, FISH, NO_GROUP }, { 13422, FISH, NO_GROUP }, { 13757, FISH, NO_GROUP }, { 40199, FISH, NO_GROUP }, { 6370, FISH, NO_GROUP }, { 6371, FISH, NO_GROUP }, { 13423, FISH, NO_GROUP }, { 40195, FISH, NO_GROUP }, { 44958, FISH, NO_GROUP },
        { 27439, FISH, NO_GROUP }, { 6522, FISH, NO_GROUP }, { 13755, FISH, NO_GROUP }, { 13893, FISH, NO_GROUP },     // Furious Crawdad; Deviate Fish, Winter Squid, and Large Raw Mightfish are food
        { 5523, FISH, CLAMS }, { 5524, FISH, CLAMS }, { 7973, FISH, CLAMS }, { 15874, FISH, CLAMS }, { 24476, FISH, CLAMS }, { 36781, FISH, CLAMS }, { 44700, FISH, CLAMS }, { 45909, FISH, CLAMS },
        { 2665, MEAT, SPICES }, { 2678, MEAT, SPICES }, { 2692, MEAT, SPICES }, { 3713, MEAT, SPICES }, { 30817, MEAT, SPICES }, { 43007, MEAT, SPICES }, { 44835, MEAT, SPICES }, { 44853, MEAT, SPICES },
        { 12662, ELEMENTALS, ORBS }, { 20520, ELEMENTALS, ORBS }, { 12811, ELEMENTALS, ORBS }, { 17010, ELEMENTALS, ORBS }, { 17011, ELEMENTALS, ORBS }, { 32428, ELEMENTALS, ORBS }, { 34664, ELEMENTALS, ORBS }, { 22682, ELEMENTALS, ORBS },
        { 43102, ELEMENTALS, ORBS }, { 45087, ELEMENTALS, ORBS }, { 47556, ELEMENTALS, ORBS }, { 49908, ELEMENTALS, ORBS }, { 23572, ELEMENTALS, ORBS }, { 30183, ELEMENTALS, ORBS },
        { 34055, ENCHANTING, ESSENCES },                                                                // Greater Cosmic Essence is filed as an elemental
        { 4470, PARTS, NO_GROUP }, { 11291, PARTS, NO_GROUP }, { 7071, PARTS, NO_GROUP }, { 20816, PARTS, SETTINGS }, { 20817, PARTS, SETTINGS }, { 20963, PARTS, SETTINGS }, { 21752, PARTS, SETTINGS }, { 31079, PARTS, SETTINGS },
    };

    // Trade goods that are no material: half-eaten fish, quest pieces, tools, trinkets, containers, and Darkmoon cards. Explosives and devices are left out by their subclass.
    inline constexpr std::uint32_t LEFT_OUT[] = { 45907, 37588, 23055, 39505, 46888, 20815, 9719, 17204, 13503, 35748, 35749, 35750, 35751, 44322, 44323, 44324, 27511, 27513, 44475, 37145, 37147, 37159, 37160, 37164, 19727, 20824 };

    // The expansion where the item's ID and level say something else.
    struct Aged { std::uint32_t id; Expansion expansion; };
    inline constexpr Aged AGED[] =
    {
        { 24478, OUTLAND }, { 24479, OUTLAND },             // Jaggal and Shadow Pearl
        { 22682, VANILLA }, { 22202, VANILLA }, { 22203, VANILLA },
        { 34664, OUTLAND }, { 35128, OUTLAND }, { 35285, OUTLAND },     // Sunmote, Hardened Khorium, Giant Sunfish
        { 43107, VANILLA }, { 39341, VANILLA }, { 43108, OUTLAND }, { 39342, OUTLAND }, { 43124, OUTLAND }, { 43125, OUTLAND },
        { 43145, NORTHREND }, { 43146, NORTHREND },
    };

    // Where more than one ingredient could be the one a row continues from, and the rule in Arrange would take another.
    inline constexpr std::pair<std::uint32_t, std::uint32_t> MAIN_INPUT[] = { { 17771, 18562 }, { 21844, 21840 } };   // Elementium Bar: its ore; Bolt of Soulcloth: Bolt of Netherweave

    inline bool Has(std::string_view text, std::string_view part) { return text.find(part) != std::string_view::npos; }
    inline bool Starts(std::string_view text, std::string_view part) { return text.substr(0, part.size()) == part; }

    // The page and group of an item, before anyone asks whether something gives it; NO_PAGE for one that is no material.
    inline std::pair<Page, Group> PageOf(Material const& m)
    {
        for (std::uint32_t id : LEFT_OUT)
            if (id == m.id)
                return { NO_PAGE, NO_GROUP };
        std::string_view const n = m.name;
        if (Has(n, "NPC Equip") || Has(n, "Deprecated") || Has(n, "OLD") || Has(n, "[PH]") || Has(n, "Test "))
            return { NO_PAGE, NO_GROUP };
        for (Placed const& p : HAND)
            if (p.id == m.id)
                return { p.page, p.group };
        if (m.itemClass == 3)   // gems: one with gem properties is cut
            return m.gemProperties ? std::pair{ NO_PAGE, NO_GROUP } : std::pair{ GEMS, Has(n, "Pearl") ? PEARLS : NO_GROUP };
        if (m.itemClass != 7)
            return { NO_PAGE, NO_GROUP };
        switch (m.subClass)
        {
            case 1:     // parts, inks among them
                if (Has(n, " Ink") || Starts(n, "Ink "))
                    return { HERBS, NO_GROUP };
                return { PARTS, Has(n, "Blasting Powder") ? POWDERS : NO_GROUP };
            case 5:
                return { CLOTH, Has(n, "Thread") || Has(n, "Silk") ? (Has(n, "Silk Cloth") ? NO_GROUP : THREADS) : NO_GROUP };
            case 6:
                if (Has(n, "Hide"))
                    return { LEATHER, HIDES };
                return { LEATHER, Has(n, "cale") || Has(n, "Chitin") || Has(n, "Carapace") ? SCALES : NO_GROUP };
            case 7:
                return { Has(n, "Stone") ? STONE : ORE, NO_GROUP };
            case 8:
                if (Has(n, "Clam"))
                    return { FISH, CLAMS };
                if (Starts(n, "Raw ") || m.id == 13888 || m.id == 13890 || (m.id >= 27422 && m.id <= 27438) || m.id == 27515 || m.id == 27516 || m.id == 33823 || m.id == 33824 || m.id == 35285 || (m.id >= 41800 && m.id <= 41814) || (m.id >= 43571 && m.id <= 43572) || (m.id >= 43646 && m.id <= 43652))
                    return { FISH, NO_GROUP };
                return { MEAT, NO_GROUP };
            case 9:
                return { HERBS, NO_GROUP };
            case 10:
                return { ELEMENTALS, NO_GROUP };
            case 11:
                return { Has(n, " Pigment") ? HERBS : NO_PAGE, NO_GROUP };
            case 12:
                if (Has(n, "Rod"))
                    return { ENCHANTING, RODS };
                if (Has(n, "Dust"))
                    return { ENCHANTING, DUSTS };
                if (Has(n, "Essence"))
                    return { ENCHANTING, ESSENCES };
                return { ENCHANTING, SHARDS };
            default:
                return { NO_PAGE, NO_GROUP };
        }
    }

    inline Expansion ExpansionOf(Material const& m)
    {
        for (Aged const& a : AGED)
            if (a.id == m.id)
                return a.expansion;
        if (m.id < 21800 || m.itemLevel < 58)
            return VANILLA;
        return m.id >= 33400 && m.itemLevel >= 68 ? NORTHREND : OUTLAND;
    }

    // Sorts the materials for the pages and gives each its place in a row: behind the item of its own heading it is made from (parent), or beside what comes from the same milling or prospecting (set). Every material has its page, group, and expansion already.
    inline void Arrange(std::vector<Material>& materials, std::vector<Way> const& ways, std::vector<Yield> const& yields)
    {
        std::sort(materials.begin(), materials.end(), [](Material const& a, Material const& b)
        {
            if (a.page != b.page) return a.page < b.page;
            if (a.expansion != b.expansion) return a.expansion < b.expansion;
            if (a.group != b.group) return a.group < b.group;
            if (a.itemLevel != b.itemLevel) return a.itemLevel < b.itemLevel;
            return a.id < b.id;
        });
        std::map<std::uint32_t, Material*> byId;
        for (Material& m : materials)
            byId[m.id] = &m;

        // Transmutes run in circles (air to fire to earth ...): an item that comes back to itself that way is no step of a row.
        std::map<std::uint32_t, std::set<std::uint32_t>> turns;
        for (Way const& w : ways)
            if (w.via == TRANSMUTE)
                for (auto const& [in, count] : w.in)
                    turns[in].insert(w.out);
        auto circles = [&](std::uint32_t id)
        {
            std::set<std::uint32_t> seen;
            std::vector<std::uint32_t> open(turns[id].begin(), turns[id].end());
            while (!open.empty())
            {
                std::uint32_t const next = open.back();
                open.pop_back();
                if (next == id)
                    return true;
                if (seen.insert(next).second)
                    for (std::uint32_t to : turns[next])
                        open.push_back(to);
            }
            return false;
        };

        for (Material& m : materials)
        {
            // The ways that build up to this item: not the ones that break something into more of it, and a transmute only when nothing else makes it.
            for (bool transmutes : { false, true })
            {
                if (m.parent || (transmutes && circles(m.id)))
                    break;
                Material const* best = nullptr;
                std::uint64_t bestScore = 0;
                for (Way const& w : ways)
                {
                    if (w.out != m.id || (w.via == TRANSMUTE) != transmutes || (w.in.size() == 1 && w.count > w.in[0].second))
                        continue;
                    for (auto const& [in, count] : w.in)
                    {
                        auto const itr = byId.find(in);
                        if (itr == byId.end() || itr->second->page != m.page || itr->second->expansion != m.expansion || itr->second->group != m.group || in == m.id)
                            continue;
                        // First the hand list, then the one whose whole name is in this one's ("Runed Silver Rod"), then the most of, the highest, and the oldest.
                        bool const named = std::find(std::begin(MAIN_INPUT), std::end(MAIN_INPUT), std::pair{ m.id, in }) != std::end(MAIN_INPUT);
                        std::uint64_t const score = (named ? 1ull << 62 : 0) + (Has(m.name, itr->second->name) ? 1ull << 61 : 0) + (std::uint64_t(count) << 48) + (std::uint64_t(itr->second->itemLevel) << 32) + (0xFFFFFFFFull - in);
                        if (score > bestScore)
                        {
                            best = itr->second;
                            bestScore = score;
                        }
                    }
                }
                // Never a circle of parents.
                for (Material const* up = best; up; up = up->parent ? byId[up->parent] : nullptr)
                    if (up->id == m.id)
                    {
                        best = nullptr;
                        break;
                    }
                if (best)
                    m.parent = best->id;
            }
        }

        // Herbs that give the same pigments stand together before them; a gem stands behind the first ore that gives it.
        std::map<std::uint32_t, Material const*> oreOf;
        for (Yield const& l : yields)
        {
            std::vector<std::uint32_t> out;
            for (std::uint32_t id : l.out)
                if (byId.count(id))
                    out.push_back(id);
            auto const from = byId.find(l.in);
            if (out.empty() || from == byId.end())
                continue;
            if (l.via == MILL)
            {
                std::uint32_t const first = *std::min_element(out.begin(), out.end());
                from->second->set = first;
                for (std::uint32_t id : out)
                    byId[id]->set = first;
            }
            else
                for (std::uint32_t id : out)
                {
                    Material const*& ore = oreOf[id];
                    if (!ore || std::pair{ from->second->itemLevel, from->first } < std::pair{ ore->itemLevel, ore->id })
                        ore = from->second;
                }
        }
        for (auto const& [id, ore] : oreOf)
            if (Material& gem = *byId[id]; !gem.parent && gem.page == GEMS && gem.expansion == ore->expansion)
                gem.set = ore->id;
    }
}

#endif
