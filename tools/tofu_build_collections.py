#!/usr/bin/env python3
"""Tofu Worldview: builds the Toys and Consumables lists of the Collections tabs.

Writes data/sql/db-world/updates/mod_forever_journal_tofu_collections_2026_12_18_00.sql (or --out):
the Tofu toys added to mod_forever_journal_toy (Comment "Tofu: ...") on top of the retail seed, the
seed toys this server cannot give taken out, and mod_forever_journal_tofu_collections_consumable.

Inputs (read-only exports from the live server, plus two of its DBC files):
  --candidates  CSV of the on-use query below (HeidiSQL: Export grid rows, Excel CSV, column names)
  --procs       CSV of the equip, chance-on-hit, and consumable query below
  --spell-dbc   Data/dbc/Spell.dbc of the server (3.3.5a layout, 234 fields)
  --summon-dbc  Data/dbc/SummonProperties.dbc of the server
  --seed        the upstream seed SQL (data/sql/db-world/updates/mod_forever_journal_2026_10_14_00.sql)

The toy rules (Chris, 2026-12-18):
  In:  items whose on-use, equip, or chance-on-hit effect does something you see: a summon (pets,
       guardians, objects), a transform, a scale or shapeshift, a teleport (hearthstone-type items),
       a visible ability or control effect, or a cosmetic or scripted effect; equipment included;
       holiday items, timed or used up included; fun consumables (fireworks, flares, throwables,
       limited-charge fun items, Dalaran picnic food); the retail seed.
  Out: plain stat, damage-increase, heal, mana, or utility effects; chance-on-hit damage and heal
       procs; old mount items; test, QA, and deprecated items; items with no source on this server;
       items a quest turns in or destroys (required, source, and start items); module script items
       (a ScriptName); items locked to a zone or map.
Consumables: every obtainable class 0 item of subclass Consumable, Potion, Elixir, Flask, Scroll,
Food & Drink, or Bandage that is not a quest item, a test item, or a toy.

The two export queries (SQL, acore_world; run each, export to CSV):

-- candidates.csv: every item with an on-use spell, plus the seed
WITH qrw AS (SELECT ID, RewardItem1 AS i FROM acore_world.quest_template UNION ALL SELECT ID, RewardItem2 FROM acore_world.quest_template UNION ALL SELECT ID, RewardItem3 FROM acore_world.quest_template UNION ALL SELECT ID, RewardItem4 FROM acore_world.quest_template UNION ALL SELECT ID, RewardChoiceItemID1 FROM acore_world.quest_template UNION ALL SELECT ID, RewardChoiceItemID2 FROM acore_world.quest_template UNION ALL SELECT ID, RewardChoiceItemID3 FROM acore_world.quest_template UNION ALL SELECT ID, RewardChoiceItemID4 FROM acore_world.quest_template UNION ALL SELECT ID, RewardChoiceItemID5 FROM acore_world.quest_template UNION ALL SELECT ID, RewardChoiceItemID6 FROM acore_world.quest_template), qneed AS (SELECT StartItem AS i FROM acore_world.quest_template UNION SELECT RequiredItemId1 FROM acore_world.quest_template UNION SELECT RequiredItemId2 FROM acore_world.quest_template UNION SELECT RequiredItemId3 FROM acore_world.quest_template UNION SELECT RequiredItemId4 FROM acore_world.quest_template UNION SELECT RequiredItemId5 FROM acore_world.quest_template UNION SELECT RequiredItemId6 FROM acore_world.quest_template UNION SELECT ItemDrop1 FROM acore_world.quest_template UNION SELECT ItemDrop2 FROM acore_world.quest_template UNION SELECT ItemDrop3 FROM acore_world.quest_template UNION SELECT ItemDrop4 FROM acore_world.quest_template), hq AS (SELECT questId AS q FROM acore_world.game_event_seasonal_questrelation UNION SELECT quest FROM acore_world.game_event_creature_quest), hv AS (SELECT v.item FROM acore_world.npc_vendor v JOIN acore_world.creature c ON c.id = v.entry JOIN acore_world.game_event_creature g ON g.guid = c.guid WHERE g.eventEntry > 0 UNION SELECT item FROM acore_world.game_event_npc_vendor), hc AS (SELECT l.Item AS i FROM acore_world.item_loot_template l JOIN acore_world.item_template b ON b.entry = l.Entry WHERE b.HolidayId > 0), cand AS (SELECT entry FROM acore_world.item_template WHERE class NOT IN (9, 12, 13) AND NOT (class = 15 AND subclass IN (2, 5)) AND ((spellid_1 > 0 AND spelltrigger_1 = 0) OR (spellid_2 > 0 AND spelltrigger_2 = 0)) AND spellid_1 NOT IN (483, 55884) AND (spellcharges_1 = 0 OR stackable = 1) UNION SELECT ItemID FROM acore_world.mod_forever_journal_toy) SELECT it.entry, REPLACE(it.name, ',', ';') AS name, it.class, it.subclass, it.Quality, it.InventoryType, it.Flags, it.bonding, it.stackable, it.spellid_1, it.spelltrigger_1, it.spellcharges_1, it.spellid_2, it.spelltrigger_2, it.spellcharges_2, it.HolidayId, it.ScriptName, it.startquest, it.Map, it.area, it.duration, it.RequiredSkill, it.entry IN (SELECT ItemID FROM acore_world.mod_forever_journal_toy) AS seed, it.entry IN (SELECT i FROM qneed) AS quest_item, it.entry IN (SELECT item FROM acore_world.npc_vendor) AS src_vendor, it.entry IN (SELECT item FROM hv) AS src_holiday_vendor, it.entry IN (SELECT Item FROM acore_world.creature_loot_template) AS src_creature, it.entry IN (SELECT Item FROM acore_world.gameobject_loot_template) AS src_object, it.entry IN (SELECT Item FROM acore_world.item_loot_template) AS src_container, it.entry IN (SELECT i FROM hc) AS src_holiday_container, it.entry IN (SELECT Item FROM acore_world.reference_loot_template) AS src_reference, it.entry IN (SELECT Item FROM acore_world.mail_loot_template) AS src_mail, it.entry IN (SELECT i FROM qrw) AS src_quest, it.entry IN (SELECT i FROM qrw WHERE ID IN (SELECT q FROM hq)) AS src_holiday_quest, it.entry IN (SELECT ItemID FROM acore_world.achievement_reward) AS src_achievement FROM acore_world.item_template it WHERE it.entry IN (SELECT entry FROM cand) ORDER BY it.entry;

-- procs.csv: every class 0 item, and every item with an equip or chance-on-hit spell
WITH qneed AS (SELECT StartItem AS i FROM acore_world.quest_template UNION SELECT RequiredItemId1 FROM acore_world.quest_template UNION SELECT RequiredItemId2 FROM acore_world.quest_template UNION SELECT RequiredItemId3 FROM acore_world.quest_template UNION SELECT RequiredItemId4 FROM acore_world.quest_template UNION SELECT RequiredItemId5 FROM acore_world.quest_template UNION SELECT RequiredItemId6 FROM acore_world.quest_template UNION SELECT ItemDrop1 FROM acore_world.quest_template UNION SELECT ItemDrop2 FROM acore_world.quest_template UNION SELECT ItemDrop3 FROM acore_world.quest_template UNION SELECT ItemDrop4 FROM acore_world.quest_template), qrw AS (SELECT RewardItem1 AS i FROM acore_world.quest_template UNION SELECT RewardItem2 FROM acore_world.quest_template UNION SELECT RewardItem3 FROM acore_world.quest_template UNION SELECT RewardItem4 FROM acore_world.quest_template UNION SELECT RewardChoiceItemID1 FROM acore_world.quest_template UNION SELECT RewardChoiceItemID2 FROM acore_world.quest_template UNION SELECT RewardChoiceItemID3 FROM acore_world.quest_template UNION SELECT RewardChoiceItemID4 FROM acore_world.quest_template UNION SELECT RewardChoiceItemID5 FROM acore_world.quest_template UNION SELECT RewardChoiceItemID6 FROM acore_world.quest_template), src AS (SELECT item AS i FROM acore_world.npc_vendor UNION SELECT item FROM acore_world.game_event_npc_vendor UNION SELECT Item FROM acore_world.creature_loot_template UNION SELECT Item FROM acore_world.gameobject_loot_template UNION SELECT Item FROM acore_world.item_loot_template UNION SELECT Item FROM acore_world.reference_loot_template UNION SELECT Item FROM acore_world.mail_loot_template UNION SELECT Item FROM acore_world.fishing_loot_template UNION SELECT Item FROM acore_world.skinning_loot_template UNION SELECT Item FROM acore_world.pickpocketing_loot_template UNION SELECT Item FROM acore_world.disenchant_loot_template UNION SELECT Item FROM acore_world.prospecting_loot_template UNION SELECT Item FROM acore_world.milling_loot_template UNION SELECT i FROM qrw UNION SELECT ItemID FROM acore_world.achievement_reward) SELECT it.entry, REPLACE(it.name, ',', ';') AS name, it.class, it.subclass, it.Quality, it.InventoryType, it.Flags, it.HolidayId, it.duration, it.stackable, it.spellid_1, it.spelltrigger_1, it.spellcharges_1, it.spellid_2, it.spelltrigger_2, it.spellid_3, it.spelltrigger_3, it.spellid_4, it.spelltrigger_4, it.spellid_5, it.spelltrigger_5, it.ScriptName, it.entry IN (SELECT i FROM qneed) AS quest_item, it.entry IN (SELECT i FROM src) AS has_db_source FROM acore_world.item_template it WHERE it.class = 0 OR ((it.spellid_1 > 0 AND it.spelltrigger_1 IN (1, 2)) OR (it.spellid_2 > 0 AND it.spelltrigger_2 IN (1, 2)) OR (it.spellid_3 > 0 AND it.spelltrigger_3 IN (1, 2)) OR (it.spellid_4 > 0 AND it.spelltrigger_4 IN (1, 2)) OR (it.spellid_5 > 0 AND it.spelltrigger_5 IN (1, 2))) ORDER BY it.entry;
"""

import argparse
import csv
import re
import struct
import sys

# ---- hand lists (Chris, 2026-12-18) ---------------------------------------------------------------

# Kept by the rules, left out by hand: utility, battleground standards, a hidden stat flask, a gathering tool.
HAND_OUT = {
    6948: "Hearthstone (added back below as a teleport)",
    18606: "Alliance Battle Standard", 18607: "Horde Battle Standard",
    19045: "Stormpike Battle Standard", 19046: "Frostwolf Battle Standard",
    47499: "Flask of the North", 23821: "Zapthrottle Mote Extractor",
}
# Combat or visual effects, but not toys: a GM item and an alchemy test.
INTERESTING_OUT = {17: "Martin Fury", 37925: "Experimental Mixture"}
# Hearthstone-type items (teleports) that the rules leave out.
TELEPORTS = {6948: "Hearthstone", 24335: "Orb of Returning"}
# Fun items used up on use, from the on-use export.
FUN = {
    20397: "Hallowed Wand - Pirate", 20398: "Hallowed Wand - Ninja", 20399: "Hallowed Wand - Leper Gnome",
    20409: "Hallowed Wand - Ghost", 20411: "Hallowed Wand - Skeleton", 20413: "Hallowed Wand - Random", 20414: "Hallowed Wand - Wisp",
    46725: "Red Rider Air Rifle", 31337: "Orb of the Blackwhelp", 21039: "Narain's Turban", 27388: "Mr. Pinchy",
    23831: "Goblin Tonk Controller", 23832: "Gnomish Tonk Controller", 21569: "Firework Launcher",
    47541: "Argent Pony Bridle", 37198: "Prototype Neural Needler", 24429: "Expedition Flare", 46029: "Magnetic Core",
    42436: "Chocolate Celebration Cake", 42438: "Lovely Cake", 42439: "Big Berry Pie", 43088: "Dalaran Apple Bowl",
    44610: "Fresh Dalaran Bread", 44612: "Dalaran Swiss Wheel", 44613: "Aged Dalaran Sharp Wheel",
    44621: "Bottle of Dalaran White", 44622: "Cask of Dalaran White", 44623: "Bottle of Dalaran Red",
    44625: "Bottle of Aged Dalaran Red", 44626: "Cask of Aged Dalaran Red", 44632: "Cask of Dalaran Red",
    44698: "Intravenous Healing Potion",
}
# Fireworks, smoke flares, and throwables (consumable subclass Other), from the second export.
FUN_OTHER = {
    5740: "Red Fireworks Rocket", 9312: "Blue Firework", 9314: "Red Streaks Firework", 9315: "Yellow Rose Firework",
    9317: "Red, White and Blue Firework", 9318: "Red Firework", 19026: "Snake Burst Firework",
    41427: "Dalaran Firework", 23768: "White Smoke Flare", 23769: "Red Smoke Flare", 23770: "Blue Smoke Flare",
    23771: "Green Smoke Flare", 25886: "Purple Smoke Flare", 21038: "Hardpacked Snowball", 34258: "Love Rocket",
    18640: "Happy Fun Rock", 18662: "Heavy Leather Ball", 33083: "Orcish Grog", 38266: "Rotund Relic",
}
# Seed toys with no source on this server, left out until one is given (todo in the project docs).
SEED_OUT = {37710: "Crashin' Thrashin' Racer Controller", 40727: "Gnomish Gravity Well", 46709: "MiniZep Controller"}

CONSUMABLE_SUBCLASSES = {0: "Consumable", 1: "Potion", 2: "Elixir", 3: "Flask", 4: "Scroll", 5: "Food & Drink", 7: "Bandage"}

# ---- spell effects (3.3.5a SpellEffects and AuraType numbers) ------------------------------------

AURA_EFFECTS = {6, 27, 35, 119, 128, 129, 143}   # APPLY_AURA, PERSISTENT_AREA_AURA, the area auras
TRIGGER_EFFECTS = {64, 32, 140, 142}           # TRIGGER_SPELL, TRIGGER_MISSILE, FORCE_CAST, TRIGGER_SPELL_WITH_VALUE
TRIGGER_AURAS = {23, 227, 42}                  # PERIODIC_TRIGGER_SPELL(_WITH_VALUE), PROC_TRIGGER_SPELL
# Cosmetic: DUMMY, TELEPORT_UNITS, SEND_EVENT, SCRIPT_EFFECT, TRANS_DOOR, SUMMON_OBJECT_WILD, PLAY_SOUND,
# PLAY_MUSIC, SUMMON (unless a combat or utility summon), ACTIVATE_OBJECT.
COSMETIC_EFFECTS = {3, 5, 61, 77, 50, 76, 131, 132, 28, 86}
COSMETIC_AURAS = {0, 4, 56, 61, 226}            # DUMMY, TRANSFORM, MOD_SCALE, PERIODIC_DUMMY
SELF_RESTRAINT = {"A25", "A26", "A37", "A60"}  # MOD_PACIFY, MOD_ROOT, EFFECT_IMMUNITY, MOD_PACIFY_SILENCE while you steer a toy
MOUNT_AURAS = {"A78", "A32", "A207"}           # MOUNTED, MOD_INCREASE_MOUNTED(_FLIGHT)_SPEED
# Plain stat, heal, mana, or utility effects: an item whose every non-cosmetic effect is one of these is out.
BORING_EFFECTS = {10, 16, 18, 24, 30, 33, 34, 38, 53, 54, 63, 65, 75, 100, 108}
BORING_AURAS = {8, 10, 13, 14, 15, 19, 22, 24, 28, 29, 31, 34, 39, 44, 54, 58, 69, 72, 73, 74, 77, 79, 82, 84, 85,
                99, 105, 107, 108, 115, 123, 124, 125, 129, 135, 138, 158, 189, 250}
# Equip and chance-on-hit effects kept: summons, appearance changes, control effects.
PROC_SUMMON = {"E28", "E56", "E76", "E50"}
PROC_LOOK = {"A56", "A61", "A36", "A18", "A16"}
PROC_CONTROL = {"A12", "A7", "A26", "E98", "A27", "A6", "A5", "A25", "E96", "E41", "E42", "A2", "E5", "E124", "A67", "A33"}

TEST_NAME = re.compile(r"\b(test|qa|qaenchant|dnd|deprecated|unused|old)\b|\[ph\]|^zz|monster -|\(old\)", re.I)
ITEM_FLAG_DEPRECATED = 0x10


def read_dbc(path, fields):
    raw = open(path, "rb").read()
    magic, count, field_count, record_size, _ = struct.unpack("<4s4I", raw[:20])
    if magic != b"WDBC" or field_count != fields:
        sys.exit(f"{path}: not a {fields}-field WDBC file")
    return [struct.unpack_from(f"<{fields}I", raw, 20 + i * record_size) for i in range(count)]


def load_spells(path):
    spells, created = {}, set()
    for r in read_dbc(path, 234):
        spells[r[0]] = (r[71:74], r[95:98], r[116:119], r[113:116])  # effect, aura, trigger spell, misc value B
        for effect, item in zip(r[71:74], r[107:110]):
            if effect == 24 and item:
                created.add(item)
    return spells, created


def load_summons(path):
    return {r[0]: r for r in read_dbc(path, 6)}  # id, category, faction, type, slot, flags


class Effects:
    def __init__(self, spells, summons):
        self.spells, self.summons = spells, summons

    def bad(self, spell, seen=None):
        """The effects of a spell (and the spells it triggers) that are not cosmetic."""
        seen = seen if seen is not None else set()
        if spell in seen:
            return []
        seen.add(spell)
        s = self.spells.get(spell)
        if not s:
            return [f"missing {spell}"]
        out = []
        for effect, aura, trigger, misc_b in zip(*s):
            if effect == 0:
                continue
            if effect == 28:
                p = self.summons.get(misc_b)
                if p and (p[1] in (1, 2, 3) or p[3] in (1, 2, 3, 4, 6)):
                    out.append("combat summon")
                    continue
                if p and p[3] == 12:
                    out.append("utility summon")
                    continue
            if effect in TRIGGER_EFFECTS:
                if trigger:
                    out += self.bad(trigger, seen)
            elif effect in AURA_EFFECTS:
                if aura in TRIGGER_AURAS:
                    if trigger:
                        out += self.bad(trigger, seen)
                elif aura not in COSMETIC_AURAS:
                    out.append(f"A{aura}")
            elif effect not in COSMETIC_EFFECTS:
                out.append(f"E{effect}")
        return out

    def all(self, spell, seen=None, depth=0):
        """Every effect of a spell and the spells it triggers (equip and chance-on-hit spells)."""
        seen = seen if seen is not None else set()
        if spell in seen or depth > 4:
            return []
        seen.add(spell)
        s = self.spells.get(spell)
        if not s:
            return []
        out = []
        for effect, aura, trigger, _ in zip(*s):
            if effect == 0:
                continue
            if effect in TRIGGER_EFFECTS and trigger:
                out += self.all(trigger, seen, depth + 1)
            elif effect in AURA_EFFECTS:
                if aura in TRIGGER_AURAS and trigger:
                    out += self.all(trigger, seen, depth + 1)
                else:
                    out.append(f"A{aura}")
            else:
                out.append(f"E{effect}")
        return out


def boring(token):
    if token.startswith("missing") or token == "utility summon":
        return True
    if token[0] == "E" and token[1:].isdigit():
        return int(token[1:]) in BORING_EFFECTS
    if token[0] == "A" and token[1:].isdigit():
        return int(token[1:]) in BORING_AURAS
    return False


def rows(path):
    with open(path, encoding="utf-8-sig", newline="") as f:
        return list(csv.DictReader(f))


def name_of(r):
    return r["name"].replace(";", ",")


def toys_from_candidates(cands, fx, created):
    toys = {}
    for r in cands:
        e = int(r["entry"])
        flag = lambda k: r.get(k) == "1"
        spells = [int(r[f"spellid_{k}"]) for k in (1, 2) if int(r[f"spellid_{k}"]) > 0 and r[f"spelltrigger_{k}"] == "0"]
        bad = []
        for s in spells:
            for b in fx.bad(s):
                if b not in bad and b not in SELF_RESTRAINT:
                    bad.append(b)
        sources = any(flag(k) for k in r if k.startswith("src_")) or e in created
        holiday = int(r["HolidayId"]) > 0 or flag("src_holiday_vendor") or flag("src_holiday_container") or flag("src_holiday_quest")
        reusable = r["spellcharges_1"] == "0" or (spells and int(r["spellid_1"]) <= 0 and r["spellcharges_2"] == "0")
        reason = None
        if flag("quest_item"):
            reason = "quest"
        elif TEST_NAME.search(r["name"]) or int(r["Flags"]) & ITEM_FLAG_DEPRECATED:
            reason = "test"
        elif not sources:
            reason = "no source"
        elif r["ScriptName"]:
            reason = "script"
        elif e in HAND_OUT:
            reason = "hand"
        elif r["Map"] != "0" or r["area"] != "0":
            reason = "locked"
        elif bad:
            reason = "mount" if any(b in MOUNT_AURAS for b in bad) else "effect"
        elif not reusable and not holiday:
            reason = "used up"
        elif not reusable and r["stackable"] != "1":
            reason = "stackable"
        seed = flag("seed")
        if seed:
            if reason != "no source" and e not in SEED_OUT:
                toys[e] = ("seed", name_of(r))
            continue
        if reason is None:
            toys[e] = ("cosmetic", name_of(r))
        elif reason == "effect" and e not in INTERESTING_OUT and not all(boring(b) for b in bad):
            toys[e] = ("visible effect", name_of(r))
    for e, name in TELEPORTS.items():
        toys[e] = ("teleport", name)
    for e, name in FUN.items():
        toys[e] = ("fun, collected when held or ever used", name)
    return toys


def toys_from_procs(procs, fx, created, toys):
    for r in procs:
        e = int(r["entry"])
        if r["class"] == "0" or r["quest_item"] == "1" or TEST_NAME.search(r["name"]) or int(r["Flags"]) & ITEM_FLAG_DEPRECATED:
            continue
        if not (r["has_db_source"] == "1" or e in created):
            continue
        tokens = set()
        for k in range(1, 6):
            s = int(r[f"spellid_{k}"])
            if s > 0 and r[f"spelltrigger_{k}"] in ("1", "2"):
                tokens.update(fx.all(s))
        if tokens & PROC_SUMMON:
            toys.setdefault(e, ("equip or proc summon", name_of(r)))
        elif tokens & PROC_LOOK:
            toys.setdefault(e, ("equip or proc appearance", name_of(r)))
        elif tokens & PROC_CONTROL:
            toys.setdefault(e, ("equip or proc control effect", name_of(r)))
    for e, name in FUN_OTHER.items():
        toys[e] = ("firework, flare, or throwable, collected when held or ever used", name)


def consumables(procs, created, toys):
    out = {}
    for r in procs:
        e = int(r["entry"])
        if r["class"] != "0" or int(r["subclass"]) not in CONSUMABLE_SUBCLASSES or e in toys:
            continue
        if r["quest_item"] == "1" or TEST_NAME.search(r["name"]) or int(r["Flags"]) & ITEM_FLAG_DEPRECATED:
            continue
        if r["has_db_source"] == "1" or e in created:
            out[e] = (CONSUMABLE_SUBCLASSES[int(r["subclass"])], name_of(r))
    return out


def sql_text(text, limit=100):
    return text[:limit].replace("\\", "\\\\").replace("'", "''")


def seed_ids(path):
    text = open(path, encoding="utf-8").read()
    block = text[text.index("INSERT INTO `mod_forever_journal_toy`"):]
    block = block[:block.index(";")]
    return {int(m) for m in re.findall(r"^\((\d+),", block, re.M)}


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--candidates", required=True)
    ap.add_argument("--procs", required=True)
    ap.add_argument("--spell-dbc", required=True)
    ap.add_argument("--summon-dbc", required=True)
    ap.add_argument("--seed", default="data/sql/db-world/updates/mod_forever_journal_2026_10_14_00.sql")
    ap.add_argument("--out", default="data/sql/db-world/updates/mod_forever_journal_tofu_collections_2026_12_18_00.sql")
    args = ap.parse_args()

    spells, created = load_spells(args.spell_dbc)
    fx = Effects(spells, load_summons(args.summon_dbc))
    toys = toys_from_candidates(rows(args.candidates), fx, created)
    procs = rows(args.procs)
    toys_from_procs(procs, fx, created, toys)
    cons = consumables(procs, created, toys)
    seed = seed_ids(args.seed)
    added = {e: v for e, v in toys.items() if e not in seed}
    kept_seed = len([e for e in toys if e in seed])

    lines = [
        "-- mod-forever-journal, Tofu Worldview: the server's toys and consumables (T2, 2026-12-18).",
        "-- Generated by tools/tofu_build_collections.py from live exports; do not edit by hand, rerun it.",
        "-- Toys: the retail seed plus the Tofu rows below (Comment \"Tofu: ...\"), minus the seed toys this",
        "-- server cannot give yet. Consumables: mod_forever_journal_tofu_collections_consumable.",
        f"-- Check (SQL, acore_world): SELECT COUNT(*) FROM mod_forever_journal_toy;  -- {len(toys)}",
        f"-- Check (SQL, acore_world): SELECT COUNT(*) FROM mod_forever_journal_tofu_collections_consumable;  -- {len(cons)}",
        "",
        "CREATE TABLE IF NOT EXISTS `mod_forever_journal_tofu_collections_consumable` (",
        "  `ItemID` INT UNSIGNED NOT NULL,",
        "  `Comment` VARCHAR(100) NOT NULL DEFAULT '',",
        "  PRIMARY KEY (`ItemID`)",
        ") ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='mod-forever-journal (Tofu): items in the Consumables tab';",
        "",
        "DELETE FROM `mod_forever_journal_toy` WHERE `Comment` LIKE 'Tofu:%';",
        "-- Seed toys with no source on this server (vendor, loot, quest, or crafting): out until one is given.",
        "DELETE FROM `mod_forever_journal_toy` WHERE `ItemID` IN (" + ", ".join(str(e) for e in sorted(SEED_OUT)) + ");",
        "INSERT INTO `mod_forever_journal_toy` (`ItemID`, `Comment`) VALUES",
    ]
    lines.append(",\n".join(f"({e}, '{sql_text('Tofu: ' + why + ': ' + name)}')" for e, (why, name) in sorted(added.items())) + ";")
    lines += [
        "",
        "DELETE FROM `mod_forever_journal_tofu_collections_consumable`;",
        "INSERT INTO `mod_forever_journal_tofu_collections_consumable` (`ItemID`, `Comment`) VALUES",
    ]
    lines.append(",\n".join(f"({e}, '{sql_text(sub + ': ' + name)}')" for e, (sub, name) in sorted(cons.items())) + ";")
    with open(args.out, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print(f"{len(toys)} toys ({kept_seed} seed, {len(added)} added), {len(cons)} consumables -> {args.out}")


if __name__ == "__main__":
    main()
