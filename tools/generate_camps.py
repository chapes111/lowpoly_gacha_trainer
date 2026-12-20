#!/usr/bin/env python3
"""Writes resources/areas/<id>.tres: the themed areas and their spawn camps (seeded, standard library only).

    python3 tools/generate_camps.py            # then tools/generate_world.py (signs, grass, teleport points)

Camps fill each area at random, at least SPACING apart (about 30 m to the nearest one on average, like WoW Classic's
open fields), on ground under MAX_SLOPE degrees, off the main path and out of the village. The same seed gives the same
layout. A camp with `locked = true` in its .tres is kept exactly as it is; the others are placed around it.
Exits 1 if an area can't hold MIN_CAMPS camps. `--check` writes nothing: it exits 1 if the files on disk differ from
what this script would write, or if a locked camp would not survive.
"""
import math
import os
import random
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from generate_heightmap import path_z  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "resources", "areas")
SEED = 2004
SPACING = 24.0        # metres between camps at least
SPACING_MAX = 42.0    # each camp asks for a gap between the two, so the spread looks natural
PAIRS = 0.3           # share of camps with two mobs
WANDER = 10.0         # less where the next camp is close
RESPAWN = 30.0
MAX_SLOPE = 25.0
PATH_CLEAR = 20.0     # wander + aggro radius: walking the path pulls nobody
VILLAGE_CLEAR = 88.0  # from the fountain
EDGE = 480.0
MIN_CAMPS = 14
GATE = (24.0, 0.0)
EPIC = 2.0            # weight out of 100

# id, name, theme, x, z, radius, levels, [(species, weight)], grass tint
AREAS = [
    ("goldmeadow_grass", "Goldmeadow", "Grass", 115, -100, 75, (3, 5), [("leafkit", 100)], (0.66, 0.62, 0.22)),
    ("pebble_rise", "Pebble Rise", "Normal", 115, 100, 75, (4, 6), [("pebblepup", 100)], (0.60, 0.60, 0.32)),
    ("millbrook", "Millbrook", "Water", -190, -60, 80, (5, 7), [("splashling", 100)], (0.30, 0.56, 0.34)),
    ("sparkwind_hill", "Sparkwind Hill", "Electric", 260, 105, 75, (7, 9), [("sparkmouse", 100)], (0.74, 0.66, 0.24)),
    ("whisperwood", "Whisperwood", "Grass", 275, -165, 95, (8, 10), [("leafkit", 65), ("thornstag", 35)], (0.24, 0.45, 0.24)),
    ("ashen_hollow", "Ashen Hollow", "Fire", 40, -310, 95, (8, 10), [("emberpup", 100)], (0.58, 0.42, 0.24)),
    ("rockfall_downs", "Rockfall Downs", "Normal", -230, 190, 90, (9, 11), [("pebblepup", 100)], (0.55, 0.55, 0.36)),
    ("duskmere", "Duskmere", "Water", 130, 330, 95, (10, 12), [("splashling", 60), ("reefclaw", 40)], (0.28, 0.48, 0.42)),
    ("galewatch", "Galewatch", "Electric", -230, -260, 95, (11, 13), [("sparkmouse", 60), ("voltlynx", 40)], (0.64, 0.64, 0.30)),
    ("emberfall_ridge", "Emberfall Ridge", "Fire", 420, 115, 80, (11, 13), [("emberpup", 60), ("cinderfox", 40)], (0.66, 0.40, 0.20)),
    ("mirefen", "Mirefen", "Water", 425, -80, 75, (12, 14), [("reefclaw", 100 - EPIC), ("tideserpent", EPIC)], (0.26, 0.42, 0.30)),
    ("old_greenwood", "Old Greenwood", "Grass", -400, -30, 85, (13, 15), [("thornstag", 100)], (0.20, 0.42, 0.20)),
    ("stormcrag", "Stormcrag", "Fanged beasts", 400, -330, 95, (15, 17), [("voltlynx", 100 - EPIC), ("duskwolf", EPIC)], (0.48, 0.48, 0.44)),
    ("thornreach", "Thornreach", "Fire", 400, 330, 95, (16, 18), [("cinderfox", 100 - EPIC), ("magmadrake", EPIC)], (0.60, 0.38, 0.20)),
]


def make_ground():
    from generate_world import ground
    return ground


def slope(ground, x, z):
    return math.degrees(math.atan(math.hypot(ground(x + 1, z) - ground(x - 1, z), ground(x, z + 1) - ground(x, z - 1)) / 2.0))


def off_path(x, z):
    return min(math.hypot(x - px, z - path_z(px)) for px in range(max(24, int(x) - 30), max(25, min(508, int(x) + 31))))


def is_free(ground, x, z):
    if abs(x) > EDGE or abs(z) > EDGE or math.hypot(x, z) < VILLAGE_CLEAR or (x > 0 and off_path(x, z) < PATH_CLEAR):
        return False
    around = [(x, z)] + [(x + 5 * math.cos(a * math.pi / 4), z + 5 * math.sin(a * math.pi / 4)) for a in range(8)]
    return all(slope(ground, *p) < MAX_SLOPE for p in around)


def read_locked(path):
    """[{id, x, z, count, text}] of the camps marked locked in an existing file."""
    if not os.path.exists(path):
        return []
    with open(path) as fh:
        blocks = re.split(r"(?=^\[)", fh.read(), flags=re.M)
    out = []
    for b in blocks:
        if b.startswith("[sub_resource") and re.search(r"^locked = true", b, re.M):
            x, _, z = [float(v) for v in re.search(r"position = Vector3\((.*)\)", b).group(1).split(",")]
            count = re.search(r"^count = (\d+)", b, re.M)
            out.append({"id": re.search(r'^id = &"(.*)"', b, re.M).group(1), "x": x, "z": z,
                        "count": int(count.group(1)) if count else 1, "body": b.split("\n", 1)[1].strip()})
    return out


def check(ground, files):
    """The files are up to date, and a hand-edited camp with `locked = true` stays."""
    for name, text in files.items():
        with open(os.path.join(OUT, name + ".tres")) as fh:
            if fh.read() != text:
                print("DIFFERS", name)
                return False
    global read_locked
    keep, area = read_locked, AREAS[0]
    mine = {"id": area[0] + "_03", "x": float(area[3]), "z": float(area[4]), "count": 1, "body": "locked = true"}
    read_locked = lambda path: [dict(mine)]  # noqa: E731
    camps = place(ground, area, [])
    read_locked = keep
    near = min(math.hypot(c["x"] - mine["x"], c["z"] - mine["z"]) for c in camps if c != mine)
    return mine in camps and near >= SPACING and len({c["id"] for c in camps}) == len(camps)


def place(ground, area, others):
    aid, _, _, cx, cz, radius, _, _, _ = area
    rng = random.Random("%d %s" % (SEED, aid))
    camps = read_locked(os.path.join(OUT, aid + ".tres"))
    for _ in range(1200):
        gap = rng.uniform(SPACING, SPACING_MAX)
        a, r = rng.uniform(0, math.tau), (radius - 6) * math.sqrt(rng.random())
        x, z = round(cx + r * math.cos(a), 1), round(cz + r * math.sin(a), 1)
        if all(math.hypot(x - c["x"], z - c["z"]) >= gap for c in camps + others) and is_free(ground, x, z):
            camps.append({"x": x, "z": z})
    fresh = [c for c in camps if "body" not in c]
    fresh.sort(key=lambda c: math.hypot(c["x"] - GATE[0], c["z"] - GATE[1]))
    taken = {c["id"] for c in camps if "id" in c}
    n = 0
    for c in fresh:
        n += 1
        while "%s_%02d" % (aid, n) in taken:
            n += 1
        c["id"] = "%s_%02d" % (aid, n)
    pairs = max(0, round(PAIRS * len(camps)) - sum(c["count"] == 2 for c in camps if "body" in c))
    for c in fresh:
        c["count"] = 1
    for c in rng.sample(fresh, min(pairs, len(fresh))):
        c["count"] = 2
    return camps


def render(ground, area, camps, all_camps):
    aid, name, theme, cx, cz, radius, (lo, hi), species, _ = area
    far = [math.hypot(c["x"] - GATE[0], c["z"] - GATE[1]) for c in camps]
    near, far = min(far), max(far)
    out = ['[gd_resource type="Resource" script_class="AreaData" format=3]', "",
           '[ext_resource type="Script" path="res://resources/area_data.gd" id="1"]',
           '[ext_resource type="Script" path="res://resources/spawn_camp.gd" id="2"]',
           '[ext_resource type="Script" path="res://resources/creature_data.gd" id="3"]']
    for sid, _ in species:
        out.append('[ext_resource type="Resource" path="res://resources/creatures/%s.tres" id="c_%s"]' % (sid, sid))
    out.append("")
    camps = sorted(camps, key=lambda c: c["id"])
    for c in camps:
        out.append('[sub_resource type="Resource" id="%s"]' % c["id"])
        if "body" in c:
            out += [c["body"], ""]
            continue
        t = (math.hypot(c["x"] - GATE[0], c["z"] - GATE[1]) - near) / max(far - near, 1.0)
        level = min(hi - 1, lo + int(t * (hi - lo)))
        gap = min(math.hypot(c["x"] - o["x"], c["z"] - o["z"]) for o in all_camps if o is not c)
        out += ['script = ExtResource("2")', 'id = &"%s"' % c["id"],
                "position = Vector3(%g, %g, %g)" % (c["x"], ground(c["x"], c["z"]), c["z"]),
                'species = Array[ExtResource("3")]([%s])' % ", ".join('ExtResource("c_%s")' % s for s, _ in species),
                "weights = PackedFloat32Array(%s)" % ", ".join("%g" % w for _, w in species),
                "min_level = %d" % level, "max_level = %d" % (level + 1), "count = %d" % c["count"],
                "wander_radius = %g" % round(min(WANDER, gap / 2.0 - 4.0), 1), "respawn_delay = %g" % RESPAWN, ""]
    out += ["[resource]", 'script = ExtResource("1")', 'id = &"%s"' % aid, 'display_name = "%s"' % name,
            "center = Vector2(%g, %g)" % (cx, cz), "radius = %g" % radius, "min_level = %d" % lo, "max_level = %d" % hi,
            'theme = "%s"' % theme, "camps = Array[ExtResource(\"2\")]([%s])" % ", ".join('SubResource("%s")' % c["id"] for c in camps)]
    return "\n".join(out) + "\n"


def main():
    ground = make_ground()
    os.makedirs(OUT, exist_ok=True)
    placed = []
    by_area = []
    for area in AREAS:
        camps = place(ground, area, placed)
        placed += camps
        by_area.append((area, camps))
    files = {area[0]: render(ground, area, camps, placed) for area, camps in by_area}
    if "--check" in sys.argv:
        sys.exit(0 if check(ground, files) else 1)
    ok = True
    for area, camps in by_area:
        with open(os.path.join(OUT, area[0] + ".tres"), "w", newline="\n") as fh:
            fh.write(files[area[0]])
        gaps = [min(math.hypot(c["x"] - o["x"], c["z"] - o["z"]) for o in placed if o is not c) for c in camps]
        mobs = sum(c["count"] for c in camps)
        ok = ok and len(camps) >= MIN_CAMPS
        print("%-16s Lv %2d-%-2d camps %2d  mobs %2d  nearest camp %.0f m on average" % (area[1], *area[6], len(camps), mobs, sum(gaps) / len(gaps)))
    print("TARGETS", "OK" if ok else "MISSED", "camps", len(placed))
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
