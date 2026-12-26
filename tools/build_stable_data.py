#!/usr/bin/env python3
"""Writes the two data files of the Journal's Stable tab (JournalTofuCollectStable.cpp, TofuCollectStable.lua):

  data/sql/db-world/updates/mod_forever_journal_tofu_stable_2026_12_26_00.sql   which look each display of a tameable beast is, with the look's name
  addon/Journal/PetTalentData.lua                                               the hunter pet families and their three talent trees

A look is one model with one set of textures in one family, so displays that differ only in size are the same look. The server lists a look when a creature that has it stands somewhere (JournalTofuCollectStable.cpp); the rest of the rows only name what a player may already own.

Run it from the repo's root after a core update that adds beasts:
  python3 -I tools/build_stable_data.py --dbc <folder with CreatureDisplayInfo.dbc, CreatureModelData.dbc, CreatureFamily.dbc, Talent.dbc, TalentTab.dbc> --core <AzerothCore's data/sql/base/db_world>

It stops when a look has no name of its own: add its model to KINDS or its texture to SKINS.
"""

import argparse
import collections
import re
import struct
import sys
from pathlib import Path

SQL = Path("data/sql/db-world/updates/mod_forever_journal_tofu_stable_2026_12_26_00.sql")
LUA = Path("addon/Journal/PetTalentData.lua")

BEAST = 1
TAMEABLE = 0x1

# What each model is called.
KINDS = {
    "felbat": "Bat", "bear": "Bear", "spectralbear": "Spectral bear", "carrionbirdoutland": "Outland buzzard", "eagle": "Eagle", "owl": "Owl", "parrot": "Parrot", "stormcrowdruid": "Hawk", "stormcrow": "Raven",
    "boar": "Boar", "arcticcondor": "Arctic condor", "carrionbird": "Buzzard", "druidcat_legacy": "Lynx", "frostsabre": "Saber", "lion": "Lion", "tiger": "Tiger", "tigergem": "Spirit tiger",
    "chimera": "Chimaera", "chimeraoutland": "Outland chimaera", "felbeast": "Core hound", "felbeastshadowmoon": "Two-headed hound", "nian": "Kurken", "crab": "Crab", "crocodile": "Crocolisk", "trex": "Devilsaur",
    "dragonhawk": "Dragonhawk", "gorilla": "Gorilla", "hyena": "Hyena", "moth": "Moth", "netherray": "Nether ray", "raptor": "Raptor", "raptor_outland": "Feathered raptor", "crawler": "Ravager", "crawlerelite": "Armored ravager",
    "woolyrhino": "Rhino", "scorpion": "Scorpid", "serpent": "Serpent", "silithidtank": "Silithid", "bonespider": "Bone spider", "giantspider": "Giant spider", "minespider": "Spider", "minespiderboss": "Spiked spider", "tarantula": "Tarantula",
    "harkoa": "Spirit leopard", "spectralsaberworg": "Spectral worg", "spectraltigerferal": "Spectral tiger", "sporebat": "Sporebat", "tallstrider": "Tallstrider", "seaturtle": "Turtle", "warpstalker": "Warp stalker",
    "fireflygreen": "Firefly", "silithid": "Silithid", "silithidwasp": "Wasp", "silithidwaspboss": "Great wasp", "windserpent": "Wind serpent", "windserpentoutland": "Outland wind serpent",
    "direwolf": "Dire wolf", "dragonwhelp": "Whelp", "magehunter": "Blighthound", "pvpridingdirewolf": "Warhound", "saberworg": "Worg", "wolf": "Wolf", "wolf_ghost": "Ghost wolf", "jormungarlarva": "Jormungar", "worm": "Worm",
}

# Textures whose name does not say the color, or misspells it.
SKINS = {
    "batskin01": "gray", "browneagle": "brown", "eagle": "bald", "snowyeagle": "snowy", "stormcrowskin": "black", "stormcrowdruidskin": "dark", "stormcrowdruidskin_brown": "brown",
    "carrionbirdskin": "gray", "carrionbirdskinoutland": "black", "carrionbirdskinoutlandblue": "blue", "carrionbirdskinoutlandwhite": "white", "arcticcondorblue": "blue", "arcticcondorwhite": "white",
    "owlarrokoagreen": "bright green", "owlarrokoapurple": "bright purple", "owlarrokoared": "bright red", "bearskinspectral": "", "bearskindrkbrown": "dark brown", "bearskindrkbrowndiseased": "dark brown, diseased", "bearskinblackdiseased": "black, diseased", "bearskinwhitediseased": "white, diseased",
    "boarskinbluearmored": "blue, armored", "boarskinbrownarmored": "brown, armored", "boarskinivoryarmored": "ivory, armored", "ridingtigerskinaqua": "aqua", "ridingtigerskinlavender": "lavender", "ridingtigerskinyellownosaddle": "yellow",
    "lionessskingold": "lioness", "tigerskinblackspotted": "black, spotted", "tigerskinblackstriped": "black, striped", "tigerskinnostripewhite": "white, no stripes", "tigerskinblackgem": "gem",
    "chimeraskin01": "brown", "chimeraskinblue_01": "blue", "chimeraskinoutlandgreen_01": "green", "chimeraskinoutlandpurple_01": "purple", "felbeastskinredblack": "red", "felbeastskingreenblack": "green", "nian": "",
    "crabskinsaphire": "sapphire", "crabskinvermillian": "vermilion", "dragonhawkskin": "hatchling", "dragonhawkskin01": "first pattern", "dragonhawkskin03": "second pattern", "dragonhawkskin05": "third pattern", "hyenaskin": "plain", "hyenaskinoarnge": "orange",
    "netherwyrmskin": "wyrm-colored", "raptorskinmottledbluegreen": "mottled blue-green", "raptorskinmottleddarkgreen": "mottled dark green", "ridingraptorskinobsidian": "obsidian", "crawlergreen": "green", "crawlerorange": "orange", "crawlerpurple": "purple",
    "crawlervar1": "first pattern", "crawlervar2": "second pattern", "crawlervar5": "third pattern", "crawlervar8": "fourth pattern", "giantspider": "gray", "giantspiderblack": "black", "giantspiderorange": "orange", "bonespider_grey": "gray",
    "spectralsaberworg": "", "spectraltigerpurple": "purple", "seaturtleskin": "green", "warpstalkerskinturquiose": "turquoise", "aurokkskincopper": "copper", "silithidwaspbossskin3": "blue", "silithidwaspbossskin4": "sapphire",
    "windserpentskin": "blue-green", "windserpentskinoarnge": "orange", "windserpentskinoutland": "first pattern", "windserpentskinoutland3": "second pattern", "windserpentskinoutland4": "third pattern", "windserpentskinoutland5": "fourth pattern",
    "direwolfskinbluebrown": "blue-brown", "direwolfskindarkblack": "black", "direwolfskindarkgrey": "dark gray", "direwolfskinlightblue": "light blue", "direwolfskinlightgrey": "light gray", "direwolfskinreddishbrown": "reddish brown",
    "pvpridingdirewolfskindarkblack": "black", "magehunterred": "red", "wolfskin_ghost": "", "jormungarlarvablue": "blue", "wormskinpurple": "purple",
}
# What a texture name starts with, before its color.
PREFIX = re.compile(r"^(?:.*skin_?|woolyrhino_|raptor_outland|crawlerelite_|crawler|sporebat|worg|owl|minespiderskin)")


def dbc(path):
    raw = path.read_bytes()
    count, fields, size, _ = struct.unpack("<4I", raw[4:20])
    strings = raw[20 + count * size:]
    rows = [struct.unpack("<%dI" % fields, raw[20 + i * size:20 + i * size + fields * 4]) for i in range(count)]
    return rows, lambda at: strings[at:strings.index(b"\0", at)].decode("latin1")


def sql_rows(path):
    value = re.compile(r"'((?:[^'\\]|\\.|'')*)'|([^,()']+)")
    with open(path, encoding="utf8") as f:
        for line in f:
            if line.startswith("("):
                yield [quoted if quoted or not bare else bare for quoted, bare in value.findall(line.rstrip().rstrip(",;")[1:-1])]


def skins_of(textures):
    """The textures that tell looks apart: once each, without glows, eyes, wings, transparency masks, and the one texture Loque'nahak's model brings itself."""
    out = []
    for t in textures:
        t = t.lower()
        if t and t != "harkoa" and t not in out and not re.search(r"(alpha|glow\w*|wing\w*|bluefire\d*|02|_02)$", t):
            out.append(t)
    return tuple(sorted(out))


def name_of(model, skins):
    kind = KINDS.get(model)
    if not kind:
        sys.exit(f"model {model} has no name in KINDS")
    colors = []
    for s in skins:
        color = SKINS.get(s)
        if color is None:
            color = PREFIX.sub("", re.sub(r"_?0?1$", "", s)).strip("_").replace("grey", "gray").replace("drk", "dark ")
            if not color or not color.isalpha():
                sys.exit(f"texture {s} of model {model} has no name in SKINS")
        if color:
            colors.append(color)
    return kind + (": " + " and ".join(colors) if colors else "")


def looks_sql(args):
    display_rows, text = dbc(args.dbc / "CreatureDisplayInfo.dbc")
    model_rows, model_text = dbc(args.dbc / "CreatureModelData.dbc")
    models = {r[0]: re.split(r"[\\/]", model_text(r[2]).lower())[-1].rsplit(".", 1)[0] for r in model_rows}
    displays = {r[0]: (models.get(r[1], "?"), skins_of([text(r[i]) for i in (6, 7, 8)])) for r in display_rows}
    family = {int(r[0]): int(r[31]) for r in sql_rows(args.core / "creature_template.sql") if int(r[32]) == BEAST and int(r[31]) and int(r[33]) & TAMEABLE}
    looks = collections.defaultdict(set)
    for r in sql_rows(args.core / "creature_template_model.sql"):
        entry, display = int(r[0]), int(r[2])
        if entry in family and display in displays:
            looks[(family[entry],) + displays[display]].add(display)
    names = collections.Counter((k[0], name_of(k[1], k[2])) for k in looks)
    twice = [n for n, c in names.items() if c > 1]
    if twice:
        sys.exit(f"names used twice: {twice}")
    rows = []
    for (fam, model, skins), ids in sorted(looks.items()):
        look = fam * 1000000 + min(ids)  # two families can share a display; stays the same while the look's oldest display does
        name = name_of(model, skins)
        rows += [f"({fam}, {display}, {look}, '{name}')" for display in sorted(ids)]
    head = f"""-- mod-forever-journal, Tofu Worldview: the looks of hunter pets, for the Journal's Stable tab (acore_world).
-- Generated by tools/build_stable_data.py; do not edit by hand, correct its KINDS or SKINS and rerun it. A look is a model with its textures, in one family; look is the family * 1000000 plus its lowest display ID.
-- Check (SQL, acore_world): SELECT COUNT(*), COUNT(DISTINCT Look) FROM mod_forever_journal_tofu_stable_look;  -- {len(rows)}, {len(looks)}

DROP TABLE IF EXISTS `mod_forever_journal_tofu_stable_look`;
CREATE TABLE `mod_forever_journal_tofu_stable_look` (
  `Family` TINYINT UNSIGNED NOT NULL COMMENT 'CreatureFamily.dbc',
  `Display` INT UNSIGNED NOT NULL COMMENT 'CreatureDisplayInfo.dbc, character_pet.modelid',
  `Look` INT UNSIGNED NOT NULL,
  `Name` VARCHAR(48) NOT NULL,
  PRIMARY KEY (`Family`, `Display`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='mod-forever-journal (Tofu): looks of hunter pets';

INSERT INTO `mod_forever_journal_tofu_stable_look` (`Family`, `Display`, `Look`, `Name`) VALUES
"""
    SQL.write_text(head + ",\n".join(rows) + ";\n", encoding="utf8", newline="\n")
    print(f"{SQL}: {len(rows)} displays, {len(looks)} looks")


def talents_lua(args):
    tabs, tab_text = dbc(args.dbc / "TalentTab.dbc")
    talents, _ = dbc(args.dbc / "Talent.dbc")
    families, family_text = dbc(args.dbc / "CreatureFamily.dbc")
    trees = {}
    for t in tabs:
        for kind in range(3):
            if t[21] & (1 << kind):
                trees[kind] = (t[0], tab_text(t[1]))
    out = ["-- Hunter pet families and talent trees of the 3.3.5a client, for the Stable tab (TofuCollectStable.lua).", "-- Generated by tools/build_stable_data.py from Talent.dbc, TalentTab.dbc, and CreatureFamily.dbc; do not edit by hand.", "-- A talent: id, row and column from 0, the spell of each rank, the talent it needs (or nil), and the families that have it by their bit (nil for every family of the tree).", "", "local J = Journal", "", "J.PET_FAMILIES = {"]
    bits = {}
    for f in sorted(families):
        if f[8] < 3:
            bits[f[0]] = f[9]
            icon = family_text(f[27]).replace("\\", "\\\\")
            out.append(f"\t[{f[0]}] = {{ name = \"{family_text(f[10])}\", tree = {f[8]}, icon = \"{icon}\" }},")
    out += ["}", "", "J.PET_TALENTS = {"]
    for kind, (tab, name) in sorted(trees.items()):
        out.append(f"\t[{kind}] = {{ name = \"{name}\", talents = {{")
        for t in sorted((t for t in talents if t[1] == tab), key=lambda t: (t[2], t[3], t[0])):
            mask = t[21] | t[22] << 32
            only = [str(f) for f, bit in sorted(bits.items()) if mask >> bit & 1] if mask else []
            ranks = ", ".join(str(s) for s in t[4:9] if s)
            line = f"\t\t{{ id = {t[0]}, row = {t[2]}, col = {t[3]}, ranks = {{ {ranks} }}"
            if t[13]:
                line += f", needs = {t[13]}"
            if only:
                line += ", families = { " + ", ".join(f"[{f}] = true" for f in only) + " }"
            out.append(line + " },")
        out.append("\t} },")
    out += ["}", ""]
    LUA.write_text("\n".join(out), encoding="utf8", newline="\n")
    print(f"{LUA}: {len(bits)} families, {len(trees)} trees")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--dbc", type=Path, required=True)
    p.add_argument("--core", type=Path, required=True)
    args = p.parse_args()
    looks_sql(args)
    talents_lua(args)


main()
