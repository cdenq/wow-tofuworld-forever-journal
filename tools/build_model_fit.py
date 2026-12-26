#!/usr/bin/env python3
"""Tofu Worldview fork: writes the numbers the Journal's model viewer frames each creature by: everything in addon/Journal/ModelView.lua below its MARK line.

    python tools/build_model_fit.py --display <CreatureDisplayInfo.dbc> --model <CreatureModelData.dbc> --race <CreatureModelData.dbc of the server> --sql <file with creature_template_model rows> [--sql ...] [--cameras <model_cameras.tsv>] [--out addon/Journal/ModelView.lua]

--display and --model are the client's (wow-tofuworld-internal, client-patches/work/CreatureDisplayInfo.dbc and work/retail/lib-work/CreatureModelData.dbc after a publish). --sql: AzerothCore's base creature_template_model.sql, then mod-retail-collection's, mod-retail-pets', and mod-forever-journal's own; a later file wins. --cameras is what wow-tofuworld-internal's client-patches/tools/model_cameras.py wrote.

How the 3.3.5a client frames a creature (read in Wow.exe 12340, 2026-12-26): it looks through the model file's own full-body camera (camera type 1), or, for a model without one, from a fixed point 5.56 yards in front of it and 2.42 up, at the middle of its bounding box. The display's and the creature's scale play no part. The camera's angle is a diagonal one: what a frame of width / height = a shows from top to bottom shrinks with 1 / sqrt(1 + a * a).

For every creature: the height of its middle in yards, and, when --cameras knows the model, the height the camera looks at (measured over the model's feet) and how tall and how wide it stands at the start angle as a share of what a square frame shows. Without --cameras the middle is taken as 0.47 of the box's top, which is where the cameras of 20 retail models look on average (0.32 to 0.60).
"""
import argparse
import csv
import math
import os
import re
import struct

FACING = 0.5  # VIEW_FACING in Widgets.lua
AIM = 0.47
DEFAULT_MIDDLE = 1.0  # what ModelView.lua uses for a creature not listed
MARK = "-- Generated from here on by tools/build_model_fit.py; don't edit by hand.\n"
STEP = 1.08  # numbers this close together share a row
RACES = {1: "Human", 2: "Orc", 3: "Dwarf", 4: "NightElf", 5: "Scourge", 6: "Tauren", 7: "Gnome", 8: "Troll", 10: "BloodElf", 11: "Draenei"}


def dbc(path):
    b = open(path, "rb").read()
    n, fields, size, _ = struct.unpack("<4I", b[4:20])
    text = b[20 + n * size:]
    rows = {}
    for i in range(n):
        r = struct.unpack_from("<%dI" % fields, b, 20 + i * size)
        rows[r[0]] = r
    return rows, lambda o: text[o:text.index(b"\0", o)].decode("latin-1")


def real(u):
    return struct.unpack("<f", struct.pack("<I", u))[0]


def key(path):
    return re.sub(r"\.(mdx|mdl|m2)$", "", path.lower().replace("/", "\\"))


def displays(path):
    """creature -> its first display, from the INSERTs into creature_template_model."""
    out, inside = {}, False
    for line in open(path, encoding="utf-8", errors="replace"):
        s = line.strip()
        if s.upper().startswith(("INSERT", "REPLACE")):
            inside = "creature_template_model`" in s.split("(")[0]
            s = s[s.upper().find("VALUES") + 6:].strip() if "VALUES" in s.upper() else ""
        if inside:
            for m in re.finditer(r"\((\d+),\s*(\d+),\s*(\d+),", s):
                entry, idx, display = map(int, m.groups())
                if idx == 0:
                    out[entry] = display
            if s.endswith(";"):
                inside = False
    return out


def cameras(path):
    out = {}
    if path:
        for r in csv.DictReader(open(path, encoding="utf-8"), delimiter="\t"):
            out[key(r["model"])] = {k: float(v) for k, v in r.items() if k not in ("model", "archive")}
    return out


def fit(box, cam):
    """(middle, aim, height, width) of a model with that box; the last three are None when its camera isn't known."""
    unknown = (max(box[5], 0.02) * AIM, None, None, None)
    if not cam:
        return unknown
    if cam["fov"] > 0:
        x, z, tx, tz, fov = cam["x"], cam["z"], cam["tx"], cam["tz"], cam["fov"]
    else:
        x, z, fov = 200 / 36, 87 / 36, 0.5
        tx, tz = (cam["boxminx"] + cam["boxmaxx"]) / 2, (cam["boxminz"] + cam["boxmaxz"]) / 2
    if x - tx < 0.01 or x < 0.05:
        return unknown
    aim = z + (tz - z) * x / (x - tx)  # where the line of sight passes over the feet
    seen = 2 * math.hypot(x, z - aim) * math.tan(fov / math.sqrt(2) / 2)
    turned = (box[3] - box[0]) * math.sin(FACING) + (box[4] - box[1]) * math.cos(FACING)
    if aim < 0.01 or box[5] + box[2] < 0.02:
        return unknown
    return (box[5] + box[2]) / 2, aim, (box[5] - box[2]) / seen, turned / seen


def rounded(v):
    return None if v is None else round(STEP ** round(math.log(max(v, 0.01), STEP)), 3)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--display", required=True)
    ap.add_argument("--model", required=True)
    ap.add_argument("--race", required=True)
    ap.add_argument("--sql", action="append", required=True)
    ap.add_argument("--cameras")
    ap.add_argument("--out", default="addon/Journal/ModelView.lua")
    a = ap.parse_args()
    shown, _ = dbc(a.display)
    models, text = dbc(a.model)
    cams = cameras(a.cameras)
    creatures = {}
    for path in a.sql:
        found = displays(path)
        print("%s: %d creatures" % (os.path.basename(path), len(found)))
        creatures.update(found)
    groups, none, known = {}, 0, 0
    for entry, display in creatures.items():
        d = shown.get(display)
        m = d and models.get(d[1])
        box = m and [real(v) for v in m[17:23]]
        if not box or not any(box):
            none += 1
            continue
        cam = cams.get(key(text(m[2])))
        known += cam is not None
        g = tuple(rounded(v) for v in fit(box, cam))
        # About as tall as a person, or nothing to see (triggers).
        if g[1] is None and (abs(math.log(g[0] / DEFAULT_MIDDLE)) < 0.15 or g[0] < 0.02):
            continue
        groups.setdefault(g, []).append(entry)
    race_rows, race_text = dbc(a.race)
    bodies = {key(race_text(r[2])).split("\\")[-1]: r for r in race_rows.values() if race_text(r[2]).lower().startswith("character\\")}
    players = []
    for name in RACES.values():
        for sex in ("Male", "Female"):
            r = bodies.get((name + sex).lower())
            if r:
                players.append("\t%s = %.2f," % (name + sex, real(r[22]) * AIM))
    code = open(a.out, encoding="utf-8").read()
    if MARK not in code:
        raise SystemExit("%s has no line %r" % (a.out, MARK.strip()))
    data = ["-- A row: the height of the model's middle in yards; the height the client's camera looks at, and how tall and how wide the model stands as a share of what a square frame shows (nil where its camera isn't known); the creatures. One not listed has its middle at %g." % DEFAULT_MIDDLE, "M.LoadFits({"]
    for g in sorted(groups, key=lambda g: tuple(-1 if v is None else v for v in g)):
        data.append('\t{ %s, "%s" },' % (", ".join("nil" if v is None else "%g" % v for v in g), " ".join(map(str, sorted(groups[g])))))
    data += ["}, {", "\t-- The player's own character, by race and sex: the middle only."] + players + ["})"]
    with open(a.out, "w", encoding="utf-8", newline="\n") as f:
        f.write(code[:code.index(MARK)] + MARK + "\n".join(data) + "\n")
    print("%d creatures, %d without a size, %d with a known camera, %d rows, %d listed, %d player bodies, %d KB" % (len(creatures), none, known, len(groups), sum(map(len, groups.values())), len(players), os.path.getsize(a.out) // 1024))


if __name__ == "__main__":
    main()
