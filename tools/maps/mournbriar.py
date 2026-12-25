"""The Mournbriar: the first dungeon, a Lv 20-22 forest maze north of Larkhaven (512 m map, the maze in the middle
280 m). Design: docs/plans/dungeon-1.md. Stage 2: the maze itself, no creatures yet.

walkable() is the one source of the layout: the banks, the trees, the path grid (terrain.json "walk") and the
checks all come from it. Every generator reads this module with --map mournbriar.
"""
import math
import random

import maplib
from maplib import smooth

ID = "mournbriar"
NAME = "The Mournbriar"
KIND = "dungeon"
TOWN_NAME = "Briar Camp"         # the banner's name in the entrance's safe zone
SIZE = 512
TERRAIN_DIR = "assets/terrain/mournbriar"
GROUND_SCENE = "res://assets/terrain/mournbriar/ground.tscn"
SCENE = "res://scenes/maps/mournbriar.tscn"
SPAWN = (0.0, 0.5, 110.0)        # the entrance camp: where a wipe, a load and a new arrival put you
LEVEL_BAND = (20, 22)            # shown at the gate (the map has no areas yet)

# --- The layout ------------------------------------------------------------------------------------------------------
LANE_HALF = 6.0
BANK_HEIGHT = 5.0
BANK_RUN = 1.2                   # metres from the foot of a bank to its top: steep even along a narrow wedge
MAZE_HALF = 140.0                # trees, the walk grid and the world map cover this square
BAY_OUT, BAY_RADIUS = 1.0, 9.0   # a bay's centre lies BAY_OUT beyond the fighting circle
LANDMARK_OUT = 3.5               # a landmark stands this far beyond the fighting circle, in its bay
# name, x, z, fighting radius, direction of the landmark's bay (None = no bay), landmark
CLEARINGS = [
    ("entrance", 0.0, 108.0, 14.0, None, "camp"),
    ("pack_1", -70.0, 82.0, 13.0, (-1.0, 0.0), "fallen_tree"),
    ("pack_2", 42.0, 48.0, 13.0, (1.0, 0.0), "pond"),
    ("bramble", -52.0, 6.0, 16.0, (-1.0, 0.0), "standing_stones"),
    ("pack_3", 64.0, -30.0, 13.0, (1.0, 0.0), "broken_cart"),
    ("pack_4", -52.0, -64.0, 14.0, (-1.0, 0.0), "hollow_stump"),
    ("queen", 10.0, -106.0, 20.0, (0.0, -1.0), "dead_tree"),
    ("chest", 6.0, 8.0, 8.0, None, "chest"),
]
# The main path, entrance to the Queen.
MAIN = [
    [(0.0, 108.0), (-30.0, 100.0), (-70.0, 82.0)],
    [(-70.0, 82.0), (-45.0, 66.0), (-10.0, 64.0), (18.0, 52.0), (42.0, 48.0)],
    [(42.0, 48.0), (10.0, 33.0), (-28.0, 24.0), (-52.0, 6.0)],
    [(-52.0, 6.0), (-20.0, -12.0), (20.0, -30.0), (64.0, -30.0)],
    [(64.0, -30.0), (40.0, -56.0), (0.0, -52.0), (-24.0, -66.0), (-52.0, -64.0)],
    [(-52.0, -64.0), (-42.0, -92.0), (-16.0, -106.0), (10.0, -106.0)],
]
# The chest loop (leaves pack 2, rejoins before Old Bramble), the way back out, and two short dead ends.
SIDE = [
    [(42.0, 48.0), (32.0, 22.0), (6.0, 8.0), (-17.0, 10.0), (-28.0, 24.0)],
    [(0.0, 108.0), (0.0, 128.0)],
    [(-45.0, 66.0), (-72.0, 50.0), (-100.0, 50.0)],
    [(40.0, -56.0), (66.0, -74.0), (94.0, -76.0)],
]
LANES = MAIN + SIDE


def bay(c):
    """(x, z, radius) of a clearing's landmark bay, or None."""
    _, x, z, r, to, _ = c
    return None if to is None else (x + to[0] * (r + BAY_OUT), z + to[1] * (r + BAY_OUT), BAY_RADIUS)


CIRCLES = [(c[1], c[2], c[3]) for c in CLEARINGS] + [bay(c) for c in CLEARINGS if c[4] is not None]
SEGMENTS = [(a, b) for lane in LANES for a, b in zip(lane, lane[1:])]


def _segment_distance(x, z, a, b):
    ax, az = a
    dx, dz = b[0] - ax, b[1] - az
    t = max(0.0, min(1.0, ((x - ax) * dx + (z - az) * dz) / (dx * dx + dz * dz)))
    return math.hypot(x - ax - dx * t, z - az - dz * t)


_near = {}


def outside(x, z):
    """Metres outside the walkable ground (<= 0 inside). Capped at 40."""
    key = (x, z)
    if key in _near:
        return _near[key]
    if abs(x) > MAZE_HALF + 20.0 or abs(z) > MAZE_HALF + 20.0:
        return 40.0
    d = 40.0
    for cx, cz, r in CIRCLES:
        d = min(d, math.hypot(x - cx, z - cz) - r)
    for a, b in SEGMENTS:
        d = min(d, _segment_distance(x, z, a, b) - LANE_HALF)
    _near[key] = d
    return d


def walkable(x, z):
    return outside(x, z) <= 0.0


# --- Terrain (tools/generate_heightmap.py) ---------------------------------------------------------------------------
HEIGHT_SEED = 7741
HALF = SIZE // 2
PLATEAU, BLEND = 190.0, 250.0    # flat under the maze and well past it
MIN_H = -32.0
MAX_H = MIN_H + 32.0 * 65535 / 32768
FLOOR, CEIL = -10.0, 28.0
OCTAVES = [(160.0, 10.0), (70.0, 4.0), (30.0, 1.0)]
CLIFFS = 0
GROVES = 0                       # the maze's trees are explicit (TREES); lone trees and rocks grow outside it
TINT_LUSH, TINT_MID, TINT_GOLD = (0.58, 0.72, 0.60), (0.66, 0.76, 0.62), (0.72, 0.78, 0.62)
TINT_SHADE = (0.72, 0.80, 0.72)
TINT_PLAIN = 0.80
CLIFF_RANGE = 200.0
GROVE_RANGE = 200.0
HEIGHT_TARGETS = ((-6.0, 0.0), (4.0, 20.0))


def path_z(x):
    return 0.0


def cliff_ok(x, z):
    return False


def grove_blocked(x, z, r):
    return True


def relief(x, z):
    """Banks everywhere you can't walk; the lanes roll gently and the clearings stay level."""
    d = outside(x, z)
    if d > 0.0:
        rise = smooth(0.0, BANK_RUN, d)
        return BANK_HEIGHT * rise + _roll(x, z) * (1.0 - rise)
    return _roll(x, z)


def _roll(x, z):
    calm = 1.0
    for cx, cz, r in CIRCLES:
        calm = min(calm, smooth(r, r + 10.0, math.hypot(x - cx, z - cz)))
    return 0.8 * math.sin(x / 8.7 + 0.6) * math.sin(z / 7.9 + 1.9) * calm


def main_distance(x, z):
    return min(_segment_distance(x, z, a, b) for lane in MAIN for a, b in zip(lane, lane[1:]))


def path_dirt(x, z):
    """A trodden trail down the main path, fainter on the side ways."""
    if outside(x, z) > 0.0:
        return 0.0
    side = min(_segment_distance(x, z, a, b) for lane in SIDE for a, b in zip(lane, lane[1:]))
    return max(1.0 - smooth(1.2, 2.8, main_distance(x, z)), 0.6 * (1.0 - smooth(0.8, 2.0, side)))


def ground_layers(x, z, dirt, rock):
    """(dirt, rock) weights: the banks are mossy earth, never grey rock. The change from grass to earth happens on
    the flat at a bank's foot: half blended on the slope itself it shows as streaks and teeth."""
    d = outside(x, z)
    if d > 0.0:
        return 1.0 - smooth(BANK_RUN + 0.5, BANK_RUN + 2.0, d), 0.0
    return max(dirt, smooth(-2.0, -0.6, d)), 0.0


def terrain_extra():
    """What terrain.json also carries: the trees (WorldScatter), the walk grid (stage 3's path finding and the
    smoke test) and the layout the smoke test checks against."""
    cell = 2.0
    n = int(MAZE_HALF * 2 / cell)
    rows = ["".join("1" if outside(-MAZE_HALF + (i + 0.5) * cell, -MAZE_HALF + (j + 0.5) * cell) <= -0.3 else "0"
                    for i in range(n)) for j in range(n)]
    return {
        "trees": TREES,
        "walk": {"origin": [-MAZE_HALF, -MAZE_HALF], "cell": cell, "rows": rows},
        "layout": {
            "lane_half": LANE_HALF, "lanes": LANES, "main_lanes": len(MAIN),
            "crowns": {kind: size[0] for kind, size in CROWNS.items()},
            "clearings": [[c[0], c[1], c[2], c[3]] for c in CLEARINGS],
            "landmarks": [[c[0]] + list(landmark_at(c)) for c in CLEARINGS if c[5] not in ("camp", "chest")],
        },
    }


# --- Trees -----------------------------------------------------------------------------------------------------------
# asset id -> crown radius and height at scale 1 (measured from the models' bounds).
CROWNS = {"tree": (1.66, 5.5), "tree_alt": (1.78, 5.6), "tree_round": (1.36, 6.2), "tree_bushy": (1.74, 5.3),
          "pine": (1.78, 6.8), "pine_tall": (0.9, 8.9)}
NEAR_GAP, FAR_GAP, NEAR_BAND = 4.2, 9.0, 16.0


def _make_trees():
    """[x, z, kind, scale, overhangs] on the bank tops: dense beside the ways, thinner behind. In stretches some
    big crowns hang 1-2 m over the lane (never more, so 5 m of a lane stays open)."""
    rng = random.Random(HEIGHT_SEED + 3)
    out = []
    wide = ["tree", "tree_alt", "tree_bushy", "pine"]
    for gap, lo, hi in ((NEAR_GAP, 0.0, NEAR_BAND), (FAR_GAP, NEAR_BAND, 1.0e9)):
        steps = int(MAZE_HALF * 2 / gap)
        for j in range(steps):
            for i in range(steps):
                x = round(-MAZE_HALF + (i + 0.5 + rng.uniform(-0.4, 0.4)) * gap, 1)
                z = round(-MAZE_HALF + (j + 0.5 + rng.uniform(-0.4, 0.4)) * gap, 1)
                d = outside(x, z)
                if not (lo <= d < hi) or d < BANK_RUN:
                    continue
                hang = d < 5.5 and math.sin(x / 11.0 + 2.0) + math.sin(z / 9.0) > -0.4 and rng.random() < 0.85
                if hang:
                    kind = rng.choice(wide)
                    over = rng.uniform(1.0, 2.0)
                    scale = (d + over) / CROWNS[kind][0]
                    if 1.4 <= scale <= 3.0:
                        out.append([x, z, kind, round(scale, 2), 1])
                        continue
                kind = rng.choice(list(CROWNS))
                scale = min(rng.uniform(1.1, 1.9), (d + 0.2) / CROWNS[kind][0])  # no crown past the bank's foot
                if scale >= 0.8:
                    out.append([x, z, kind, round(scale, 2), 0])
    return out


# --- Areas and camps (tools/generate_camps.py): none until the packs (stage 4) ---------------------------------------
CAMP_SEED = 7741
SPACING, SPACING_MAX, PAIRS, WANDER, RESPAWN, MAX_SLOPE = 24.0, 42.0, 0.0, 4.0, 30.0, 25.0
PATH_CLEAR, VILLAGE_CLEAR, EDGE, MIN_CAMPS = 0.0, 0.0, 130.0, 0
GATE = (0.0, 124.0)
AREAS = []


def off_path(x, z):
    return main_distance(x, z)


def path_distance(x, z):
    return main_distance(x, z)


def near_path(x, z, clear):
    return main_distance(x, z) < clear


# --- Quests, NPCs, hubs (tools/generate_quests.py): the quest comes in stage 7 ---------------------------------------
QUEST_ITEMS, NPCS, HUBS, QUESTS = [], [], [], []
# The zone banner: each clearing by its landmark (the lanes show the map's name, the entrance TOWN_NAME).
PLACE_NAMES = {"fallen_tree": "Fallen Giant", "pond": "Still Pond", "standing_stones": "Standing Stones",
               "broken_cart": "Broken Cart", "hollow_stump": "Hollow Stump", "dead_tree": "The Hollow Court",
               "chest": "Hoard Nook"}
PLACES = [(PLACE_NAMES[c[5]], c[1], c[2], c[3]) for c in CLEARINGS if c[5] in PLACE_NAMES]
HUB_SEARCH, HUB_CAMP_CLEAR, HUB_PATH_CLEAR, HUB_BESIDE_PATH, HUB_MAP_EDGE = 15.0, 30.0, 20.0, (7.0, 12.0), 236.0
POI_KIND, POI_IDS = {}, {}
GIVERS_FACE = (0.0, 110.0)

# --- Map data ----------------------------------------------------------------------------------------------------------
SAFE_ZONES = [(0.0, 108.0, 16.0, 1.0e6)]
SCATTER_HALF = 244.0
SCATTER_CLEAR_CIRCLES = []
SCATTER_CLEAR_BOXES = [(-MAZE_HALF, -MAZE_HALF, MAZE_HALF, MAZE_HALF)]
MAP_VIEW = (-MAZE_HALF, -MAZE_HALF, MAZE_HALF, MAZE_HALF)   # the world map shows this square
# The minimap, as dim and cool as the forest (tools/bake_map.py): gain, lift, then walkable ground and woods.
MINIMAP_GRADE = ((0.56, 0.54, 0.75), (0.03, 0.02, 0.07), 1.22, 0.90)
MAP_SCALE = 4                                               # texels per metre of the painted map, so the crop is sharp
BACKDROP = False                                            # no mountain ring: fog and trees close the horizon
PLAZA, FOUNTAIN, BUILDINGS, WINDMILL = None, None, [], None

# id, name, trigger (x, z), radius, yaw through it, target map, target gate, arrival (x, z), arrival yaw, unlock, closed
GATES = [
    ("exit", "Way Out", (0.0, 124.0), 3.5, -90.0, "larkhaven", "briar_gate", (0.0, 116.0), 0.0, "", ""),
]

# --- Light and fog (tools/generate_world.py, scripts/world/map_light.gd) ----------------------------------------------
LIGHT = {"sky_top": (0.10, 0.17, 0.20), "sky_horizon": (0.30, 0.42, 0.38), "ambient": (0.52, 0.70, 0.66),
         "ambient_energy": 0.62, "fog": (0.28, 0.40, 0.37), "fog_density": 0.012, "sun": (0.70, 0.84, 0.90),
         "sun_energy": 0.38, "character_energy": 0.60, "exposure": 0.95}


# --- The set dressing (tools/generate_world.py) ------------------------------------------------------------------------
def landmark_at(c):
    """Where a clearing's landmark stands: in its bay, just outside the fighting circle (the chest: its nook's end)."""
    _, x, z, r, to, _ = c
    if to is None:
        return (x, z - 4.0)
    return (x + to[0] * (r + LANDMARK_OUT), z + to[1] * (r + LANDMARK_OUT))


TREES = _make_trees()

# Colliders of the props are either low (under 1.5 m, to be jumped over) or too tall to land on (over 4 m).
WOOD, WOOD_DARK = (0.34, 0.24, 0.15), (0.20, 0.15, 0.11)
STONE_MOSS = (0.42, 0.47, 0.38)
GLOW_TEAL, GLOW_STEM = (0.35, 1.0, 0.80), (0.75, 0.80, 0.68)


FIRELIGHT = (1.0, 0.40, 0.08)
TORCHLIGHT = (3.6, 10.0, 0.7)    # energy, range, attenuation


def camp_sign(s, x, z):
    """The maze's name painted on both faces of the board."""
    from worldkit import SIGN_WOOD, ground, xform
    s.node("Sign", "Node3D", "Town", {"transform": xform(x, ground(x, z), z)})
    s.cyl("Post", "Town/Sign", (0, 0.85, 0), 0.09, 0.11, 1.7, SIGN_WOOD, 6)
    s.box("Board", "Town/Sign", (0, 2.0, 0), (2.3, 0.75, 0.1), SIGN_WOOD)
    for name, face, turned in (("Label", 0.07, ""), ("LabelBack", -0.07, "Transform3D(-1, 0, 0, 0, 1, 0, 0, 0, -1, 0, 2, -0.07)")):
        s.label3d(name, "Town/Sign", (0, 2.0, face), "THE MOURNBRIAR", 48, (1.0, 0.9, 0.62), 0.005)
        if turned:
            s.nodes[-1] = s.nodes[-1].replace("Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 2, -0.07)", turned)


# --- The Hollow Court: the Queen's clearing -----------------------------------------------------------------------
DEAD_WOOD, DEAD_WOOD_DARK = (0.36, 0.32, 0.38), (0.30, 0.25, 0.31)
VIOLET, VIOLET_GLOW = (0.55, 0.30, 1.0), (0.62, 0.36, 1.0)
PALE_CAP, PALE_STEM = (0.84, 0.80, 0.98), (0.80, 0.78, 0.80)
RING_RADIUS = 18.6           # the mushroom ring, just inside the fighting circle's edge (no colliders)


def limb(s, parent, name, p0, p1, r0, r1, col):
    """A tapered branch or root from p0 (radius r0) to p1 (radius r1). Drawn only."""
    d = [b - a for a, b in zip(p0, p1)]
    length = math.sqrt(sum(c * c for c in d))
    y = [c / length for c in d]
    ref = (1.0, 0.0, 0.0) if abs(y[0]) < 0.9 else (0.0, 0.0, 1.0)
    z = [ref[1] * y[2] - ref[2] * y[1], ref[2] * y[0] - ref[0] * y[2], ref[0] * y[1] - ref[1] * y[0]]
    n = math.sqrt(sum(c * c for c in z))
    z = [c / n for c in z]
    x = [y[1] * z[2] - y[2] * z[1], y[2] * z[0] - y[0] * z[2], y[0] * z[1] - y[1] * z[0]]
    mid = [(a + b) / 2 for a, b in zip(p0, p1)]
    basis = [x[0], y[0], z[0], x[1], y[1], z[1], x[2], y[2], z[2]]
    mesh = s.sub("CylinderMesh", {"top_radius": "%g" % r1, "bottom_radius": "%g" % r0, "height": "%.3f" % length,
                                  "radial_segments": "7", "rings": "1"})
    s.node(name, "MeshInstance3D", parent, {
        "transform": "Transform3D(%s)" % ", ".join("%.4f" % v for v in basis + mid),
        "mesh": 'SubResource("%s")' % mesh, "material_override": 'SubResource("%s")' % s.material(col)})


def chain(s, parent, name, points, col):
    """Limbs end to end through (x, y, z, radius) points."""
    for i, (a, b) in enumerate(zip(points, points[1:])):
        limb(s, parent, "%s_%d" % (name, i), a[:3], b[:3], a[3], b[3], col)


def hollow_court(s, x, z, centre):
    """A huge dead tree at (x, z), its roots running up the banks behind it, a ring of pale mushrooms round the
    clearing and a violet glow. The fighting circle stays flat and clear."""
    from worldkit import ground
    r = random.Random(HEIGHT_SEED + 31)
    y = ground(x, z)
    s.group("Court", "Town")
    p = "Town/Court"
    s.node("Trunk", "StaticBody3D", p, {"transform": "Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, %g, %g, %g)" % (x, y + 5.0, z)})
    s.node("CollisionShape3D", "CollisionShape3D", p + "/Trunk", {
        "shape": 'SubResource("%s")' % s.sub("BoxShape3D", {"size": "Vector3(3, 10, 3)"})})
    chain(s, p, "Bole", [(x, y - 0.3, z, 2.6), (x, y + 1.6, z, 1.9), (x + 0.3, y + 8.0, z - 0.2, 1.55),
                         (x - 0.4, y + 14.0, z - 0.5, 1.1), (x + 0.2, y + 19.0, z - 0.4, 0.6),
                         (x + 1.2, y + 23.0, z - 0.8, 0.08)], DEAD_WOOD)
    # Bare branches: (from height, out x, out z, rise, thickness).
    for i, (h, dx, dz, rise, w) in enumerate(((9.0, -8.0, 1.5, 4.0, 0.75), (11.0, 8.5, -1.0, 4.5, 0.75),
                                              (14.0, -6.0, -3.0, 6.0, 0.6), (15.5, 6.0, 2.0, 5.0, 0.55),
                                              (18.0, -3.5, 1.0, 5.0, 0.35), (12.5, 2.0, -6.0, 3.0, 0.5))):
        a = (x, y + h, z - 0.3, w)
        b = (x + dx * 0.55, y + h + rise * 0.35, z - 0.3 + dz * 0.55, w * 0.62)
        c = (x + dx, y + h + rise, z - 0.3 + dz, 0.06)
        chain(s, p, "Branch%d" % i, [a, b, c], DEAD_WOOD)
        limb(s, p, "Twig%d" % i, b[:3], (b[0] + dx * 0.12, b[1] + 2.6, b[2] - 0.8), w * 0.35, 0.04, DEAD_WOOD)
    # Roots: out from the foot of the trunk to the sides and back, following the ground up the banks.
    for i, (angle, length) in enumerate(((100, 11.0), (133, 13.0), (162, 12.0), (197, 13.0), (226, 12.0),
                                         (260, 11.0), (62, 4.5), (298, 4.5))):
        a = math.radians(angle)        # 180 = straight back (-z)
        points = [(x + math.sin(a) * 1.0, y + 2.4, z + math.cos(a) * 1.0, 1.15)]
        steps = int(length / 1.4) + 1
        for k in range(1, steps + 1):
            t = k / steps
            a += r.uniform(-0.12, 0.12)
            px, pz = x + math.sin(a) * (1.2 + length * t), z + math.cos(a) * (1.2 + length * t)
            radius = 1.0 * (1.0 - t) + 0.12
            points.append((px, ground(px, pz) + radius * 0.55, pz, radius))
        chain(s, p, "Root%d" % i, points, DEAD_WOOD_DARK)
    # The hollow: a dark mouth facing the clearing, lit from within.
    s.sphere("Mouth", p, (x, y + 3.0, z + 1.55), 0.85, (0.03, 0.02, 0.05), False, 8, 5, 1.8)
    for i, (dx, dy) in enumerate(((-0.28, 0.35), (0.28, 0.35))):
        s.sphere("Eye%d" % i, p, (x + dx, y + 3.0 + dy, z + 2.38), 0.11, VIOLET_GLOW, True, 6, 3)
    # The ring, open where the lane comes in from the west.
    cx, cz = centre
    for i in range(44):
        a = i * math.tau / 44
        px, pz = cx + math.cos(a) * RING_RADIUS, cz + math.sin(a) * RING_RADIUS
        if px < cx and abs(pz - cz) < LANE_HALF + 0.5:
            continue
        h = r.uniform(0.4, 0.75)
        at = (round(px, 2), round(ground(px, pz), 3), round(pz, 2))
        s.cyl("Stem%d" % i, p, (at[0], at[1] + h / 2, at[2]), 0.07, 0.11, h, PALE_STEM, 5)
        s.sphere("Cap%d" % i, p, (at[0], at[1] + h, at[2]), round(h * 0.45, 3), PALE_CAP, True, 8, 4, 0.55)
    # Cold violet: wisps hanging from the branches, and three wide lamps low over the ground.
    for i, (dx, dy, dz) in enumerate(((-7.0, 8.0, 2.0), (7.5, 9.5, 0.0), (-4.5, 13.5, -2.0), (4.8, 15.0, 1.0),
                                      (-2.0, 6.5, 2.8), (3.0, 7.5, 2.6), (1.0, 17.0, -3.0))):
        s.sphere("Wisp%d" % i, p, (x + dx, y + dy, z + dz), 0.28, VIOLET_GLOW, True, 8, 4)
    s.omni("GlowTree", p, (x, y + 4.0, z + 5.0), VIOLET, 14.0, 26.0, 0.6)
    s.omni("GlowWest", p, (cx - 11.0, y + 3.0, cz - 3.0), VIOLET, 7.0, 19.0, 0.6)
    s.omni("GlowEast", p, (cx + 11.0, y + 3.0, cz - 3.0), VIOLET, 7.0, 19.0, 0.6)


def build_town(s, rng, refs):
    """The entrance camp, a landmark in every clearing and the lights along the main path."""
    from worldkit import FLAME, STONE_DARK, barrel, crate, ground, lantern_post, solid_prop, torch
    r = random.Random(HEIGHT_SEED + 9)
    s.group("Town")

    def solid_model(name, x, z, yaw, asset, size, col):
        solid_prop(s, name, "Town", round(x, 2), round(z, 2), round(yaw, 1), asset, size, col, round(ground(x, z), 3))

    # The camp: a fire, supplies, two torches and a sign; everything well clear of the banks.
    s.group("Fire", "Town", (5.0, ground(5.0, 110.0), 110.0))
    for i in range(8):
        a = i * math.tau / 8
        s.sphere("Stone%d" % i, "Town/Fire", (round(math.cos(a) * 0.8, 2), 0.1, round(math.sin(a) * 0.8, 2)), 0.22, STONE_DARK)
    s.cyl("Flame", "Town/Fire", (0, 0.4, 0), 0.0, 0.35, 0.8, FLAME, 6, True)
    s.omni("Glow", "Town/Fire", (0, 1.5, 0), FIRELIGHT, 5.0, 13.0, 0.7)
    crate(s, "Crate0", "Town", -7.0, 111.0, ground(-7.0, 111.0))
    crate(s, "Crate1", "Town", -7.9, 110.4, ground(-7.9, 110.4))
    barrel(s, "Barrel0", "Town", -6.6, 112.3, ground(-6.6, 112.3))
    torch(s, "TorchL", "Town", -4.6, 119.0, ground(-4.6, 119.0), TORCHLIGHT, FIRELIGHT)
    torch(s, "TorchR", "Town", 4.6, 119.0, ground(4.6, 119.0), TORCHLIGHT, FIRELIGHT)
    camp_sign(s, -5.0, 100.0)

    for c in CLEARINGS:
        name, _, _, _, to, kind = c
        if kind == "camp":
            continue
        x, z = landmark_at(c)
        y = ground(x, z)
        if kind not in ("chest", "dead_tree"):  # a soft glow in front of it, so it reads in the dim setting
            gx, gz = x - to[0] * 2.2, z - to[1] * 2.2
            s.omni("Glow_" + name, "Town", (round(gx, 2), round(y + 2.4, 2), round(gz, 2)), GLOW_TEAL, 1.3, 9.0)
        along = 90.0 if to is not None and abs(to[0]) > 0.5 else 0.0  # long things lie across the bay
        if kind == "fallen_tree":
            for i, off in enumerate((-2.2, 2.4)):
                solid_model("FallenLog%d" % i, x, z + off, 6.0 * i, "fallen_log", (1.8, 1.35, 5.4), WOOD)
            solid_model("FallenStump", x - to[0] * 0.2 + 1.8, z - 3.4, 30.0, "old_stump", (1.7, 1.3, 1.7), WOOD_DARK)
        elif kind == "pond":
            s.cyl("PondRim", "Town", (x, y + 0.02, z), 3.6, 3.8, 0.06, (0.24, 0.30, 0.18), 20)
            s.cyl("Pond", "Town", (x, y + 0.07, z), 3.0, 3.0, 0.02, (0.13, 0.30, 0.33), 20)
            for i in range(9):
                a = i * math.tau / 9 + r.uniform(-0.2, 0.2)
                s.sphere("PondStone%d" % i, "Town", (round(x + math.cos(a) * 3.5, 2), y + 0.1, round(z + math.sin(a) * 3.5, 2)),
                         round(r.uniform(0.22, 0.45), 2), STONE_MOSS, squash=0.6)
        elif kind == "standing_stones":
            for i, (dx, dz) in enumerate(((0.6, -3.6), (-0.7, -1.2), (-0.7, 1.2), (0.6, 3.6))):
                solid_model("Stone%d" % i, x + dx, z + dz, r.uniform(0, 360), "standing_stone", (1.6, 4.8, 1.6), STONE_MOSS)
        elif kind == "broken_cart":
            solid_model("Cart", x, z, along + 28.0, "wagon", (1.9, 1.4, 4.0), WOOD)
            crate(s, "Spill0", "Town", x - 1.4, z + 2.9, ground(x - 1.4, z + 2.9))
            barrel(s, "Spill1", "Town", x + 1.6, z - 2.8, ground(x + 1.6, z - 2.8))
        elif kind == "hollow_stump":
            solid_model("Stump", x, z, 20.0, "hollow_stump", (2.6, 4.6, 2.6), WOOD)
            s.cyl("Hollow", "Town", (round(x + 1.25, 2), y + 0.9, z), 0.0, 0.7, 1.8, (0.04, 0.03, 0.02), 6)
        elif kind == "dead_tree":
            hollow_court(s, x, z, (c[1], c[2]))
        elif kind == "chest":
            solid_model("Chest", x, z, 0.0, "chest", (1.6, 0.6, 1.0), (0.55, 0.36, 0.16))

    # Lights down the main path: glowing mushroom clusters on alternate sides (no lamps), and a few lantern posts.
    s.group("Lights")
    walked, side, count, posts = 0.0, 1.0, 0, 0
    for lane in MAIN:
        for a, b in zip(lane, lane[1:]):
            length = math.hypot(b[0] - a[0], b[1] - a[1])
            ux, uz = (b[0] - a[0]) / length, (b[1] - a[1]) / length
            t = 9.0 - walked
            while t < length:
                edge = LANE_HALF - 0.8
                px, pz = a[0] + ux * t - uz * side * edge, a[1] + uz * t + ux * side * edge
                in_clearing = any(math.hypot(px - c[1], pz - c[2]) < c[3] - 1.0 for c in CLEARINGS)
                if not in_clearing and walkable(px, pz):
                    if count % 4 == 3:
                        yaw = math.degrees(math.atan2(uz * side, -ux * side)) - 90.0
                        lantern_post(s, "Post%d" % posts, "Lights", round(px, 2), round(ground(px, pz), 3), round(pz, 2),
                                     round(yaw, 1))
                        posts += 1
                    else:
                        s.group("Shrooms%d" % count, "Lights", (round(px, 2), round(ground(px, pz), 3), round(pz, 2)))
                        p = "Lights/Shrooms%d" % count
                        for k, (dx, dz, h) in enumerate(((0.0, 0.0, 0.55), (0.32, 0.2, 0.34), (-0.2, 0.3, 0.25))):
                            s.cyl("Stem%d" % k, p, (dx, h / 2, dz), 0.05, 0.07, h, GLOW_STEM, 5)
                            s.sphere("Cap%d" % k, p, (dx, h, dz), round(h * 0.34, 3), GLOW_TEAL, True, 8, 4, 0.55)
                    count += 1
                    side = -side
                t += 11.0
            walked = (walked + length) % 11.0


def plaza(s):
    """No paved square here."""
