"""Larkhaven: the market town east of Route 1, in a low basin with the road running west gate -> square -> east gate
(512 m across). Stage 3: terrain and town; camps, quests and map art come next.

Every generator reads this module with --map larkhaven. All ids are prefixed "larkhaven.".
"""
import math

import maplib
from maplib import smooth

ID = "larkhaven"
NAME = "Larkhaven"
KIND = "town"
TOWN_NAME = "Larkhaven"
SIZE = 512                       # metres across; the map runs -SIZE/2..SIZE/2 on x and z
TERRAIN_DIR = "assets/terrain/larkhaven"
GROUND_SCENE = "res://assets/terrain/larkhaven/ground.tscn"  # tools/bake_terrain3d.tscn -- map=larkhaven
# Terrain3D collision: the default, built within 192 m of the camera (docs/spikes/terrain.md, "Problems found", item 5).
SCENE = "res://scenes/maps/larkhaven.tscn"
SPAWN = (0.0, 0.5, -10.0)        # the respawn point: the square, at the foot of the inn's steps
SAFE_ZONES = [(0.0, 0.0, 72.0, 1.0e6)]
SCATTER_HALF = 244.0
SCATTER_CLEAR_CIRCLES = [(0.0, 0.0, 82.0), (-246.0, 0.0, 18.0), (246.0, 0.0, 18.0), (-40.0, -246.0, 18.0)]
SCATTER_CLEAR_BOXES = []         # the road: WorldScatter keeps off the dirt by itself (layers.rgb)
PLACES = [("West Road", -215.0, 0.0, 34.0), ("East Road", 215.0, 0.0, 34.0)]

# --- Terrain (tools/generate_heightmap.py) --------------------------------------------------------------------------
HEIGHT_SEED = 5120
HALF = SIZE // 2
PLATEAU, BLEND = 66.0, 128.0      # the town is flat (y = 0) out to PLATEAU
MIN_H = -32.0                     # same encoding as Route 1
MAX_H = MIN_H + 32.0 * 65535 / 32768
FLOOR, CEIL = -10.0, 28.0
OCTAVES = [(160.0, 22.0), (70.0, 7.0), (30.0, 1.4)]  # wavelength m, amplitude m
CLIFFS = 3
ROAD_HALF, ROAD_SOFT = 2.6, 1.6
BRIAR_X = -40.0                   # the Briar Gate, on the north edge past the North Moor (to the Mournbriar)
BRIAR_Y = 14.5
GROVES = 16
TINT_LUSH, TINT_MID, TINT_GOLD = (0.76, 0.92, 0.72), (0.90, 0.93, 0.78), (1.0, 0.92, 0.64)
TINT_SHADE = (0.72, 0.80, 0.72)
TINT_PLAIN = 0.94
CLIFF_RANGE = 200.0
GROVE_RANGE = 222.0
HEIGHT_TARGETS = ((-10.0, 0.0), (10.0, 28.0))


def path_z(x):
    """The road: straight through the town and at both gates, winding gently between."""
    return 9.0 * math.sin(x / 38.0) * smooth(70.0, 120.0, abs(x)) * (1.0 - smooth(200.0, 232.0, abs(x)))


def shape(x, z, y):
    """A basin: the land rises towards the map's rim; the road sinks into a lane, and both gates stand on level ground."""
    r = math.hypot(x, z)
    y += 8.0 * smooth(90.0, 210.0, r)
    lane = smooth(4.0, 28.0, abs(z - path_z(x)))
    gate = 1.0 - (1.0 - smooth(10.0, 40.0, math.hypot(abs(x) - 246.0, z))) * 0.85
    y *= (0.2 + 0.8 * lane) * gate
    briar = 1.0 - smooth(7.0, 26.0, math.hypot(x - BRIAR_X, z + 246.0))  # level ground at the Briar Gate,
    return y + (BRIAR_Y - y) * briar                                     # at the height of the land around it


def cliff_ok(x, z):
    """Steep patches stay out of the basin and away from the road."""
    return math.hypot(x, z) > 150 and abs(z - path_z(x)) > 50


def grove_blocked(x, z, r):
    """No grove in the town, on the road or around the gates."""
    return (math.hypot(x, z) < 95 + r or abs(z - path_z(x)) < 16 + r
            or math.hypot(abs(x) - 246.0, z) < 30 + r)


def path_dirt(x, z):
    """How much the road (0..1) covers the ground at x, z: from gate to gate, wider where it runs into the square (whose
    cobbles break up over it), and a trodden lane from the square's south steps."""
    if abs(x) > 250:
        return 0.0
    slant = math.hypot(1.0, (path_z(x + 1) - path_z(x - 1)) / 2.0)
    half = ROAD_HALF + 1.4 * (1.0 - smooth(16.0, 26.0, abs(x)))
    road = 1.0 - smooth(half, half + ROAD_SOFT, abs(z - path_z(x)) / slant)
    lane = (1.0 - smooth(0.9, 1.9, abs(x))) * smooth(8.0, 10.0, z) * (1.0 - smooth(14.0, 17.0, z))
    trail = (1.0 - smooth(1.2, 2.6, abs(x - BRIAR_X))) * smooth(-252.0, -249.0, z) * (1.0 - smooth(-222.0, -214.0, z))
    return max(road, lane, trail)


# --- Areas and camps (tools/generate_camps.py --map larkhaven) -----------------------------------------------------
CAMP_SEED = 3109
SPACING, SPACING_MAX, PAIRS, WANDER, RESPAWN, MAX_SLOPE = 24.0, 42.0, 0.3, 10.0, 30.0, 25.0
PATH_CLEAR, VILLAGE_CLEAR, EDGE, MIN_CAMPS = 20.0, 95.0, 228.0, 5
GATE = (-246.0, 0.0)             # camps' levels rise away from the west gate
EPIC = 2.0
# The outskirts: a ring round the town, all Lv 18-20, Route 1's strongest species (new ones come with later maps).
# id, name, theme, x, z, radius, levels, [(species, weight)], grass tint
AREAS = [
    ("larkhaven.north_moor", "North Moor", "Grass", -40, -165, 52, (18, 20), [("thornstag", 65), ("voltlynx", 35)],
     (0.40, 0.48, 0.28)),
    ("larkhaven.south_fen", "South Fen", "Water", -55, 165, 52, (18, 20),
     [("reefclaw", 100 - EPIC), ("tideserpent", EPIC)], (0.27, 0.45, 0.36)),
    ("larkhaven.east_scrub", "East Scrub", "Fire", 160, -8, 50, (19, 20),
     [("cinderfox", 70 - EPIC), ("voltlynx", 30), ("magmadrake", EPIC)], (0.62, 0.48, 0.26)),
]


def off_path(x, z):
    return abs(z - path_z(x))


def path_distance(x, z):
    return abs(z - path_z(x))


def near_path(x, z, clear):
    return abs(z - path_z(x)) < clear


# --- Quests, NPCs, hubs (tools/generate_quests.py --map larkhaven) ------------------------------------------------
QUEST_ITEMS = []
# id, name, model (asset_manifest id), placeholder colour
NPCS = [
    ("gatewarden_ilse", "Gatewarden Ilse", "npc_knight", (0.42, 0.40, 0.55)),
    ("reeve_corvin", "Reeve Corvin", "npc_elder", (0.45, 0.32, 0.22)),
    ("scout_tamsin", "Scout Tamsin", "npc_ranger", (0.35, 0.50, 0.32)),
]
HUB_SEARCH, HUB_CAMP_CLEAR, HUB_PATH_CLEAR, HUB_BESIDE_PATH, HUB_MAP_EDGE = 15.0, 30.0, 20.0, (7.0, 12.0), 236.0
# name, listed point (x, z), on the path?, [(npc id, dx, dz)], props. "Village" (the square) is fixed: Reeve Corvin by
# the notice board; the gate hubs stand beside the road.
HUBS = [
    ("Village", (-8.6, -10.9), None, [("reeve_corvin", 0.0, 0.0)], "none"),
    ("West Gate", (-226.0, 8.0), True, [("gatewarden_ilse", 0.0, 0.0)], "post"),
    ("East Gate", (226.0, 8.0), True, [("scout_tamsin", 0.0, 0.0)], "camp"),
]
POI_KIND = {"Village": 0, "West Gate": 2, "East Gate": 2}   # MapPoi.Kind; the gate hubs are the gates' places
POI_IDS = {"Village": "town", "West Gate": "west_gate", "East Gate": "east_gate"}
GIVERS_FACE = (-246.0, 0.0)  # Ilse faces arrivals from the west gate, Tamsin faces the town

# Objectives as Route 1's. A prerequisite from another map carries its map: "route1.road_east".
QUESTS = [
    ("mended_bridge", "Across the Mended Bridge", "gatewarden_ilse", "reeve_corvin", "", 16, 17, ["route1.road_east"],
     [("talk", "reeve_corvin")], {"great_orb": 2},
     "Through the gate and over the bridge, are you? Welcome to Larkhaven's road. Reeve Corvin keeps the town; "
     "he'll want to meet anyone who walks in from the west. Follow the road east to the square.",
     "The square is east along the road, past the fences. Reeve Corvin stands by the notice board.",
     "Ilse sent you on? Good. We've had no one from the west since the bridge fell. Rest at the Sleeping Lark "
     "whenever you need it; Mabry looks after travellers."),
    ("thinning_moor", "Thinning the Moor", "reeve_corvin", "reeve_corvin", "larkhaven.north_moor", 17, 19,
     ["mended_bridge"], [("kill", "thornstag", "larkhaven.north_moor", 6)], {"super_potion": 2},
     "Thornstags have come down onto the North Moor and they charge anyone on the peat paths. Drive six of them off "
     "so the cutters can get back to work.",
     "The North Moor is north of town, up out of the basin. Thornstags hit hard; mind the Voltlynx too.",
     "The cutters are already back on the moor. Scout Tamsin at the east gate asked for someone capable; go and see "
     "her."),
    ("closed_road", "The Closed Road", "scout_tamsin", "scout_tamsin", "larkhaven.east_scrub", 18, 20,
     ["thinning_moor"], [("visit", "larkhaven.east_scrub"), ("visit", "larkhaven.south_fen")], {"ultra_orb": 1},
     "The road east is shut. Rockslides past the gate, and worse beyond. Before we clear it I need eyes on the land "
     "around us: walk the East Scrub and the South Fen, and come back to tell me what's moving out there.",
     "The East Scrub lies along the road between the town and this gate; the South Fen is south of town.",
     "Cinderfoxes, and something bigger in the smoke. Thank you. When the road opens, and it will, you'll be the "
     "first one through it."),
]

# --- Gates ----------------------------------------------------------------------------------------------------------
# id, name, trigger (x, z), radius, yaw through it, target map, target gate, arrival (x, z), arrival yaw, unlock, closed
GATES = [
    ("west_gate", "West Gate", (-246.0, 0.0), 3.5, 180.0, "route1", "east_gate", (-236.0, 0.0), -90.0, "", ""),
    ("east_gate", "East Gate", (246.0, 0.0), 3.5, 0.0, "route2", "west_gate", (236.0, 0.0), 90.0, "",
     "Road closed, coming soon"),
    ("briar_gate", "Briar Gate", (-40.0, -246.0), 3.5, 90.0, "mournbriar", "exit", (-40.0, -236.0), 180.0,
     "thinning_moor", ""),
]

# --- The town (tools/generate_world.py; tools/bake_map.py reads the layout) -----------------------------------------
# The square: a rounded rectangle (superellipse) with a wobbling rim, paved by scripts/world/plaza.gdshader; plaza_d()
# is the same shape in Python (relief, curb, tufts, the painted map).
PLAZA = (0.0, -2.0, 30.0, 24.0)  # centre x, z and the box around it (width, depth); the road crosses it at z = 0
PLAZA_EXP = 3.0
PLAZA_WOBBLE = ((0.045, 3.0, 0.7), (0.03, 5.0, 2.1))
RING_RISE = 0.35                 # the ground climbs this much in the 2 m outside the curb: the square sits a little low
TERRACE_Y = 0.8                  # the inn stands on a terrace, up four steps from the square
TERRACE_HALF_X = 9.5
STEP_RUN, STEPS = 2.2, 4
FOUNTAIN = (-8.4, -6.8, 1.6)     # the well
INN = (0.0, -23.5, 14.0, 12.0)   # centre x, z, width, depth; door on the square side (+Z)
SHUTTER_BLUE, SHUTTER_GREEN, SHUTTER_RED = (0.25, 0.38, 0.55), (0.3, 0.46, 0.3), (0.58, 0.24, 0.18)
WALL_CREAM, WALL_OCHRE = (0.9, 0.84, 0.7), (0.86, 0.72, 0.5)
ROOF_SLATE, ROOF_MOSS = (0.38, 0.4, 0.44), (0.4, 0.47, 0.3)
# Houses: x, z, width, wall height, depth, roof (0 red, 1 blue, 2 thatch, 3 slate, 4 moss), yaw (door direction: 0 = +Z,
# 90 = +X, 180 = -Z; jittered a few degrees), kind (worldkit.cottage), chimneys, wall colour, shutters.
HOUSES = [(-17.5, -21.0, 6.0, 3.0, 5.0, 3, 4, "two_story", 1, "plaster", SHUTTER_BLUE),
          (17.5, -21.5, 6.0, 3.4, 6.0, 2, -5, "porch", 2, "cream", None),
          (-27.5, -10.5, 5.0, 3.2, 6.0, 0, 96, "lean_to", 1, "ochre", SHUTTER_GREEN),
          (27.5, -10.0, 5.0, 3.0, 5.5, 1, -94, "plain", 2, "plaster", SHUTTER_RED),
          (-21.5, 17.5, 6.0, 3.0, 5.0, 0, 185, "two_story", 1, "cream", SHUTTER_GREEN),
          (-8.0, 19.5, 5.0, 3.2, 5.0, 4, 174, "porch", 1, "ochre", None),
          (8.5, 20.0, 6.0, 3.4, 5.0, 3, 183, "lean_to", 1, "plaster", SHUTTER_BLUE),
          (22.5, 16.5, 5.0, 3.0, 6.0, 2, 173, "plain", 2, "cream", SHUTTER_RED)]
# Fenced gardens behind four houses: centre x, z, width, depth, the side the gap faces (n, s, e, w).
GARDENS = [(-21.5, 24.5, 7.0, 4.5, "n"), (17.5, -29.5, 7.0, 4.5, "s"), (-35.0, -10.5, 4.5, 6.5, "e"),
           (22.5, 23.5, 6.0, 4.5, "n")]


def _footprint(h):
    x, z, w, _, d, _, yaw = h[:7]
    return (x, z, d, w) if abs(math.sin(math.radians(yaw))) > 0.7 else (x, z, w, d)


BUILDINGS = [(INN[0], INN[1], INN[2], INN[3], 1)] + [_footprint(h) + (h[5] % 3,) for h in HOUSES]
WINDMILL = None
INNKEEPER = ("innkeeper_mabry", "Innkeeper Mabry", "npc_worker_female", (0.62, 0.36, 0.30))


def _rim_e(a):
    (a1, f1, p1), (a2, f2, p2) = PLAZA_WOBBLE
    return 1.0 - a1 * (0.5 + 0.5 * math.sin(f1 * a + p1)) - a2 * (0.5 + 0.5 * math.sin(f2 * a + p2))


def plaza_d(x, z):
    """Metres inside the square's rim at x, z (negative outside): the shape scripts/world/plaza.gdshader draws."""
    hx, hz = PLAZA[2] / 2.0, PLAZA[3] / 2.0
    qx, qz = (x - PLAZA[0]) / hx, (z - PLAZA[1]) / hz
    a = math.atan2(qz, qx)
    r = (abs(qx) ** PLAZA_EXP + abs(qz) ** PLAZA_EXP) ** (1.0 / PLAZA_EXP)
    return (_rim_e(a) - r) * math.hypot(hx * math.cos(a), hz * math.sin(a))


def rim_point(a):
    """The point of the rim in direction a (radians, in the square's normalised space)."""
    hx, hz = PLAZA[2] / 2.0, PLAZA[3] / 2.0
    c, n = math.cos(a), math.sin(a)
    t = _rim_e(a) / (abs(c) ** PLAZA_EXP + abs(n) ** PLAZA_EXP) ** (1.0 / PLAZA_EXP)
    return PLAZA[0] + hx * t * c, PLAZA[1] + hz * t * n


RIM_N = rim_point(-math.pi / 2)[1]  # the rim straight north and south of the centre
RIM_S = rim_point(math.pi / 2)[1]
STEP_Z0 = RIM_N - 0.15              # the foot of the inn's steps


def relief(x, z):
    """The town's small landforms (added to the flat plateau): the square stays level, the ground climbs RING_RISE out
    of it, rolls gently between the houses (smooth along the road), and the inn stands on a terrace."""
    d = plaza_d(x, z)
    if d >= 0.0:
        return 0.0
    out = -d
    ring = RING_RISE * min(out / 2.0, 1.0)
    roll = 0.5 + 0.35 * math.sin(x / 9.5 + 1.3) * math.sin(z / 8.3 + 0.4) + 0.2 * math.sin((x - z) / 6.1 + 0.9)
    roll = max(roll, 0.0) * 0.9 * smooth(3.0, 12.0, out) * smooth(4.0, 9.0, abs(z))
    y = (ring + roll) * (1.0 - smooth(48.0, 62.0, math.hypot(x, z)))
    terrace = TERRACE_Y * (1.0 - smooth(TERRACE_HALF_X, TERRACE_HALF_X + 2.5, abs(x)))
    terrace *= min(max((STEP_Z0 - z) / STEP_RUN, 0.0), 1.0) * (1.0 - smooth(31.5, 34.0, -z))
    return max(y, terrace)


def plaza(s):
    """The square's paving (generate_world.py calls it in place of the flat plane): a plane with the plaza shader."""
    from worldkit import vec3, xform
    hx, hz = PLAZA[2] / 2.0, PLAZA[3] / 2.0
    (a1, f1, p1), (a2, f2, p2) = PLAZA_WOBBLE
    mat = s.sub("ShaderMaterial", {
        "shader": 'ExtResource("%s")' % s.ext_resource("Shader", "res://scripts/world/plaza.gdshader"),
        "shader_parameter/cobbles": 'ExtResource("%s")' % s.ext_resource("Texture2D", "res://assets/terrain/hills/textures/plaza.png"),
        "shader_parameter/half_size": "Vector2(%g, %g)" % (hx, hz),
        "shader_parameter/exponent": "%g" % PLAZA_EXP,
        "shader_parameter/wobble_a": vec3(a1, f1, p1), "shader_parameter/wobble_b": vec3(a2, f2, p2),
        "shader_parameter/road_z": "%g" % (0.0 - PLAZA[1])})
    mesh = s.sub("PlaneMesh", {"material": 'SubResource("%s")' % mat, "size": "Vector2(%g, %g)" % (PLAZA[2] + 1, PLAZA[3] + 1)})
    s.node("TownPlaza", "MeshInstance3D", "Terrain", {"transform": xform(PLAZA[0], 0.05, PLAZA[1]),
                                                      "mesh": 'SubResource("%s")' % mesh})


def _opening(x, z):
    """Where the curb stops: the road (both ends) and the two flights of steps."""
    return abs(z) < 4.6 or (z < PLAZA[1] and abs(x) < 3.9) or (z > PLAZA[1] and abs(x) < 1.8)


def build_town(s, rng, refs):
    """Larkhaven: the Sleeping Lark inn up on its terrace (Innkeeper Mabry heals), the rounded square with its well,
    tree, shrine, merchant and market stalls, eight houses of four kinds with gardens, and the road out both ways."""
    from worldkit import (FLOOR as WOOD_FLOOR, PLASTER, TIMBER, ROOF_RED, ROOF_BLUE, ROOF_THATCH, STONE, STONE_DARK,
                          GOLD, WATER, WINDOW_DAY, WINDOW_LIT, CRIMSON, barrel, crate, torch, banner, tree_variant,
                          xform, xform_s, xform_rys, solid_prop, label_sign, ground, box_e, window, side_window,
                          cottage, fence_line, awning_stall, lantern, lantern_post, planter, hay_bale, notice_board,
                          grass_tuft, indoor_area, turn)
    roofs = (ROOF_RED, ROOF_BLUE, ROOF_THATCH, ROOF_SLATE, ROOF_MOSS)
    walls = {"plaster": PLASTER, "cream": WALL_CREAM, "ochre": WALL_OCHRE}
    flowers = ("flower_red", "flower_yellow", "flower_purple")
    room_script = s.ext_resource("Script", "res://scripts/world/indoor_area.gd")
    s.group("Town")
    ty = TERRACE_Y

    # --- The Sleeping Lark: up four steps on its terrace ---------------------------------------------------------------
    ix, iz, iw, idp = INN
    x0, x1, z0, z1 = ix - iw / 2, ix + iw / 2, iz - idp / 2, iz + idp / 2
    s.group("Inn", "Town", (0, ty, 0))
    t = "Town/Inn"
    s.box("Floor", t, (ix, 0.04, iz), (iw - 0.4, 0.08, idp - 0.4), WOOD_FLOOR)
    s.box("Foundation", t, (ix, -0.45, iz), (iw + 0.5, 1.0, idp + 0.5), STONE_DARK)
    s.solid_box("WallBack", t, (ix, 2.2, z0), (iw + 0.4, 4.4, 0.4), PLASTER)
    s.solid_box("WallLeft", t, (x0, 2.2, iz), (0.4, 4.4, idp), PLASTER)
    s.solid_box("WallRight", t, (x1, 2.2, iz), (0.4, 4.4, idp), PLASTER)
    s.solid_box("WallFrontL", t, (ix - (iw / 4 + 1), 2.2, z1), (iw / 2 - 2, 4.4, 0.4), PLASTER)
    s.solid_box("WallFrontR", t, (ix + (iw / 4 + 1), 2.2, z1), (iw / 2 - 2, 4.4, 0.4), PLASTER)
    s.solid_box("DoorLintel", t, (ix, 3.8, z1), (4, 1.2, 0.4), TIMBER)
    for i, bx in enumerate([x0, ix - 2.2, ix + 2.2, x1]):
        s.box("FrontBeam%d" % i, t, (bx, 2.2, z1 + 0.25), (0.3, 4.4, 0.2), TIMBER)
    s.box("FrontBeamTop", t, (ix, 4.3, z1 + 0.25), (iw + 0.6, 0.3, 0.2), TIMBER)
    s.box("FrontBeamMid", t, (ix, 1.2, z1 + 0.25), (iw + 0.6, 0.2, 0.18), TIMBER)
    s.prism("Roof", t, (ix, 5.7, iz), (iw + 1.6, 2.8, idp + 1.2), ROOF_BLUE)
    s.box("RoofRidge", t, (ix, 7.14, iz), (0.3, 0.16, idp + 1.3), TIMBER)
    # Solid: the camera's spring arm stops under it instead of rising into the (one-sided) roof.
    s.solid_box("Ceiling", t, (ix, 4.3, iz), (iw + 0.6, 0.3, idp + 0.6), TIMBER)
    for i, bz in enumerate((iz - 3.0, iz, iz + 3.0)):
        s.box("CeilingBeam%d" % i, t, (ix, 4.05, bz), (iw - 0.4, 0.22, 0.25), (0.33, 0.2, 0.1))
    s.box("Chimney", t, (x1 - 2.5, 7.0, z0 + 1.0), (1.4, 3.6, 1.4), STONE)
    s.box("ChimneyCap", t, (x1 - 2.5, 8.85, z0 + 1.0), (1.7, 0.16, 1.7), STONE_DARK)
    # Windows: lit from inside when seen from the square, daylight when seen from the room.
    for i, wx in enumerate((ix - 4.6, ix + 4.6)):
        window(s, "Window%d" % i, t, wx, 2.3, z1 + 0.2, 1.3, 1.1, WINDOW_LIT, shutters=SHUTTER_BLUE)
        window(s, "WindowIn%d" % i, t, wx, 2.3, z1 - 0.2, 1.3, 1.1, WINDOW_DAY, face=-1.0)
    for i, (wx, wz, face) in enumerate(((x0, iz - 2.5, -1.0), (x0, iz + 2.5, -1.0), (x1, iz + 2.5, 1.0))):
        side_window(s, "SideWindow%d" % i, t, wx + 0.2 * face, 2.3, wz, 1.2, 1.1, WINDOW_LIT, face=face)
        side_window(s, "SideWindowIn%d" % i, t, wx - 0.2 * face, 2.3, wz, 1.2, 1.1, WINDOW_DAY, face=-face)
    # The hanging sign over the door, readable from the square on both faces.
    for i, sx in enumerate((-1.25, 1.25)):
        s.box("SignArm%d" % i, t, (ix + sx, 4.05, z1 + 0.85), (0.1, 0.1, 1.3), STONE_DARK)
        s.cyl("SignChain%d" % i, t, (ix + sx, 3.92, z1 + 1.3), 0.015, 0.015, 0.26, STONE_DARK, 4)
    s.box("SignFrame", t, (ix, 3.42, z1 + 1.3), (2.95, 0.86, 0.08), TIMBER)
    s.box("SignBoard", t, (ix, 3.42, z1 + 1.3), (2.75, 0.68, 0.12), (0.86, 0.68, 0.3))
    for side, (dz, yaw) in (("Front", (0.07, 0.0)), ("Back", (-0.07, 180.0))):
        s.label3d("SignText" + side, t, (ix, 3.42, z1 + 1.3 + dz), "The Sleeping Lark", 52, (0.22, 0.09, 0.03), 0.0052)
        s.nodes[-1] = s.nodes[-1].replace(xform(ix, 3.42, z1 + 1.3 + dz), xform_rys(ix, 3.42, z1 + 1.3 + dz, yaw), 1)
        s.nodes[-1] = s.nodes[-1].replace('outline_size = "12"', "outline_size = 0").replace("outline_size = 12", "outline_size = 0")
    # Inside: the hearth, the counter with shelves of bottles behind it, tables, a rug and hanging lanterns.
    s.solid_box("Hearth", t, (x1 - 2.5, 0.9, z0 + 0.9), (2.6, 1.8, 1.2), STONE)
    box_e(s, "HearthFire", t, (x1 - 2.5, 0.45, z0 + 1.42), (1.4, 0.5, 0.1), (1.0, 0.5, 0.15), emissive=True, energy=2.5)
    s.box("Mantel", t, (x1 - 2.5, 1.86, z0 + 1.0), (3.0, 0.14, 1.4), TIMBER)
    s.omni("HearthGlow", t, (x1 - 2.5, 1.0, z0 + 2.0), (1.0, 0.55, 0.25), 1.3, 6.0)
    cx, cz = ix - 3.0, z0 + 2.6
    s.solid_box("Counter", t, (cx, 0.55, cz), (5.0, 1.1, 0.8), TIMBER)
    s.box("CounterTop", t, (cx, 1.13, cz), (5.2, 0.08, 0.95), (0.33, 0.2, 0.1))
    shelf_x0, shelf_x1 = ix - 5.8, ix - 0.4
    for i, sx in enumerate((shelf_x0, (shelf_x0 + shelf_x1) / 2, shelf_x1)):
        s.box("ShelfUpright%d" % i, t, (sx, 1.5, z0 + 0.42), (0.08, 2.6, 0.4), TIMBER)
    bottle_cols = ((0.25, 0.45, 0.22), (0.55, 0.32, 0.12), (0.3, 0.42, 0.62), (0.62, 0.18, 0.15), (0.78, 0.7, 0.4))
    for row, sy in enumerate((1.25, 1.85, 2.45)):
        s.box("Shelf%d" % row, t, (cx, sy, z0 + 0.42), (shelf_x1 - shelf_x0, 0.06, 0.4), TIMBER)
        for k in range(10):
            bx = shelf_x0 + 0.3 + k * (shelf_x1 - shelf_x0 - 0.6) / 9
            if abs(bx - (shelf_x0 + shelf_x1) / 2) < 0.12:
                continue
            bh = (0.24, 0.3, 0.2, 0.28, 0.26)[(k + row) % 5]
            col = bottle_cols[(k * 2 + row) % 5]
            s.cyl("Bottle%d_%d" % (row, k), t, (bx, sy + 0.03 + bh / 2, z0 + 0.42), 0.065, 0.075, bh, col, 6)
            s.cyl("Neck%d_%d" % (row, k), t, (bx, sy + 0.03 + bh + 0.05, z0 + 0.42), 0.025, 0.03, 0.1, col, 5)
    for i, (bx, bz) in enumerate([(x1 - 0.8, z1 - 1.2), (x1 - 0.8, z1 - 2.2), (x0 + 0.8, z0 + 2.4)]):
        barrel(s, "Barrel%d" % i, t, bx, bz)
    s.box("RugBorder", t, (ix, 0.09, z1 - 2.5), (3.6, 0.015, 2.6), GOLD)
    s.box("Rug", t, (ix, 0.1, z1 - 2.5), (3.3, 0.015, 2.3), CRIMSON)
    s.box("RugInner", t, (ix, 0.11, z1 - 2.5), (2.2, 0.01, 1.3), (0.4, 0.12, 0.1))
    for i, (tx, tz) in enumerate([(ix + 3.0, iz - 1.0), (ix + 3.0, iz + 2.6), (ix - 4.0, iz + 2.6)]):
        solid_prop(s, "Table%d" % i, t, tx, tz, 0, "table", (2.8, 0.8, 1.1), TIMBER)
        for j, (dx, dz) in enumerate([(-0.7, -0.85), (0.7, -0.85), (-0.7, 0.85), (0.7, 0.85)]):
            s.model_slot(t, "stool", (), (tx + dx, 0, tz + dz), rng.uniform(0, 90), name="Stool%d_%d" % (i, j))
    for i, (lx, lz) in enumerate([(ix - 3.0, z0 + 3.6), (ix + 3.0, iz + 0.8), (ix - 3.5, iz + 2.8)]):
        lantern(s, "Lantern%d" % i, t, lx, 3.6, lz, chain=0.55)
    indoor_area(s, "Room", t, (ix, 2.0, iz), (iw - 0.4, 4.0, idp - 0.4), room_script)
    # Innkeeper Mabry behind the counter, facing the door: [E] heals the team (scripts/world/healer.gd).
    nid, nname, model, col = INNKEEPER
    npc = s.sub("Resource", {"script": 'ExtResource("%s")' % s.ext_resource("Script", "res://resources/npc_data.gd"),
                             "npc_id": '&"%s.%s"' % (ID, nid), "display_name": '"%s"' % nname,
                             "model_id": '&"%s"' % model, "placeholder_color": "Color(%g, %g, %g, 1)" % col,
                             "skin_tone": "Color(%g, %g, %g, 1)" % maplib.skin_tone(nid)})
    s.node("Innkeeper", "Area3D", t, {"transform": xform(cx, 0.0, z0 + 1.45),
                                      "script": 'ExtResource("%s")' % s.ext_resource("Script", "res://scripts/world/healer.gd"),
                                      "npc": 'SubResource("%s")' % npc})

    # The terrace: steps up from the square between stone walls, a paved landing, torches and banners.
    s.group("Terrace", "Town")
    tr = "Town/Terrace"
    rise = ty / STEPS
    run = STEP_RUN / STEPS
    for i in range(STEPS):
        top = rise * (i + 1)
        za = STEP_Z0 - run * i
        s.box("Step%d" % i, tr, (0, (top - 0.5) / 2.0, za - run / 2), (7.0, top + 0.5, run + 0.02),
              STONE if i % 2 == 0 else (0.55, 0.51, 0.45))
    for side in (-1, 1):
        wx = side * (3.9 + (TERRACE_HALF_X + 0.3 - 3.9) / 2)
        ww = TERRACE_HALF_X + 0.3 - 3.9
        s.solid_box("Wall%d" % (side + 1), tr, (wx, (ty + 0.12 - 0.5) / 2.0, STEP_Z0 - STEP_RUN / 2), (ww, ty + 0.62, STEP_RUN + 0.3), STONE)
        s.box("WallCap%d" % (side + 1), tr, (wx, ty + 0.17, STEP_Z0 - STEP_RUN / 2), (ww + 0.1, 0.12, STEP_RUN + 0.45), STONE_DARK)
        s.box("Cheek%d" % (side + 1), tr, (side * 3.75, ty / 2.0 + 0.1, STEP_Z0 - STEP_RUN / 2), (0.3, ty + 0.2, STEP_RUN + 0.1), STONE_DARK)
        planter(s, "WallPlanter%d" % (side + 1), tr, side * 6.6, ty + 0.12, STEP_Z0 - STEP_RUN / 2, 2.6, 0.8, flowers, bush=False)
    s.box("Landing", tr, (0, ty + 0.03, (STEP_Z0 - STEP_RUN + z1) / 2), (8.0, 0.1, STEP_RUN * 0 + (STEP_Z0 - STEP_RUN - z1) + 0.4), STONE)
    torch(s, "TorchDoorL", "Town", ix - 3.0, z1 + 1.3, ty)
    torch(s, "TorchDoorR", "Town", ix + 3.0, z1 + 1.3, ty)
    banner(s, "BannerInnL", "Town", x0 - 1.0, z1 + 1.2, ROOF_BLUE, ground(x0 - 1.0, z1 + 1.2))
    banner(s, "BannerInnR", "Town", x1 + 1.0, z1 + 1.2, ROOF_BLUE, ground(x1 + 1.0, z1 + 1.2))

    # --- The square ---------------------------------------------------------------------------------------------------
    # The curb round the rim (stopping at the road and the steps), long grass outside it.
    s.group("Curb", "Town")
    rim = [rim_point(-math.pi + k * math.tau / 2000) for k in range(2001)]
    walked, k = 0.0, 0
    for (ax, az), (bx, bz) in zip(rim, rim[1:]):
        walked += math.hypot(bx - ax, bz - az)
        if walked < 0.62:
            continue
        walked = 0.0
        if _opening(bx, bz):
            continue
        ox, oz = bx - PLAZA[0], bz - PLAZA[1]
        n = math.hypot(ox, oz)
        px, pz = bx + ox / n * 0.12, bz + oz / n * 0.12
        box_e(s, "Stone%d" % k, "Town/Curb", (px, 0.05, pz), (0.6, 0.26, 0.32), STONE if k % 3 else (0.55, 0.51, 0.45),
              yaw=math.degrees(math.atan2(-(bz - az), bx - ax)))
        k += 1
    s.group("Tufts", "Town")
    placed = 0
    while placed < 70:
        a = rng.uniform(-math.pi, math.pi)
        rx, rz = rim_point(a)
        ox, oz = rx - PLAZA[0], rz - PLAZA[1]
        n = math.hypot(ox, oz)
        out = rng.uniform(0.35, 1.6)
        x, z = rx + ox / n * out, rz + oz / n * out
        if _opening(x, z) or (z < PLAZA[1] and abs(x) < TERRACE_HALF_X + 0.5):
            continue
        grass_tuft(s, "Tuft%d" % placed, "Town/Tufts", round(x, 2), round(ground(x, z), 3), round(z, 2), rng)
        placed += 1
    # Steps down to the south lane.
    for i in range(2):
        top = RING_RISE / 2 * (i + 1)
        s.box("SouthStep%d" % i, "Town", (0, (top - 0.4) / 2.0, RIM_S + 0.05 + 0.5 + i * 1.0), (3.2, top + 0.4, 1.02),
              STONE if i == 0 else (0.55, 0.51, 0.45))

    # The well, a tree in a stone bed, the shrine, the merchant, market stalls, a notice board, benches, planters,
    # lantern posts; a wagon and hay by the east way in.
    wx, wz, wr = FOUNTAIN
    s.group("Well", "Town", (wx, 0, wz))
    s.solid_cyl("Ring", "Town/Well", (0, 0.45, 0), wr, wr + 0.15, 0.9, STONE, 12)
    s.cyl("Water", "Town/Well", (0, 0.7, 0), wr - 0.3, wr - 0.3, 0.05, WATER, 12, True)
    s.box("PostL", "Town/Well", (-wr + 0.2, 1.6, 0), (0.2, 2.2, 0.2), TIMBER)
    s.box("PostR", "Town/Well", (wr - 0.2, 1.6, 0), (0.2, 2.2, 0.2), TIMBER)
    s.prism("Roof", "Town/Well", (0, 3.0, 0), (wr * 2 + 0.6, 0.8, 1.6), ROOF_THATCH)
    s.cyl("Crank", "Town/Well", (0, 2.2, 0), 0.06, 0.06, wr * 2 - 0.2, TIMBER, 6)
    s.nodes[-1] = s.nodes[-1].replace(xform(0, 2.2, 0), "Transform3D(0, -1, 0, 1, 0, 0, 0, 0, 1, 0, 2.2, 0)", 1)
    s.cyl("Bucket", "Town/Well", (0.2, 1.4, 0), 0.22, 0.18, 0.35, TIMBER, 8)
    tx0, tz0 = -3.6, -8.8  # off the line from the square to the inn's door
    s.solid_cyl("TreeBed", "Town", (tx0, 0.2, tz0), 1.5, 1.6, 0.4, STONE, 12)
    s.cyl("TreeSoil", "Town", (tx0, 0.41, tz0), 1.3, 1.3, 0.03, (0.3, 0.2, 0.12), 12)
    s.node("SquareTree", None, "Town", {"transform": xform_s(tx0, 0.4, tz0, 0.95)}, instance=refs["tree"])
    s.node("GachaShrine", None, "Town", {"transform": xform(8.5, 0, -7.5)}, instance=refs["shrine"])
    s.node("Merchant", None, "Town", {"transform": xform_rys(-11.0, 0, 4.5, 90)}, instance=refs["merchant"])
    awning_stall(s, "StallApples", "Town", -4.0, 0, 7.0, 180, CRIMSON, ("apples", "loaves", "jars"))
    awning_stall(s, "StallGreens", "Town", 2.5, 0, 7.2, 180, ROOF_BLUE, ("cabbages", "apples", "jars"))
    awning_stall(s, "StallBread", "Town", 9.0, 0, 5.9, 200, SHUTTER_GREEN, ("loaves", "jars", "cabbages"))
    for i, (cx2, cz2) in enumerate([(-5.6, 8.7), (-4.7, 8.95), (10.4, 7.6)]):
        crate(s, "Crate%d" % i, "Town", cx2, cz2)
    crate(s, "CrateTop", "Town", -5.15, 8.8, 0.9)
    for i, (bx, bz) in enumerate([(-12.5, 7.4), (-12.9, 6.5), (4.3, 8.7)]):
        barrel(s, "SquareBarrel%d" % i, "Town", bx, bz)
    notice_board(s, "NoticeBoard", "Town", -10.6, 0, -9.4, 50)
    solid_prop(s, "BenchTree", "Town", tx0 + 0.4, tz0 + 2.3, 0, "bench", (2.7, 0.5, 0.5), TIMBER)
    solid_prop(s, "BenchWell", "Town", -11.3, -6.6, 90, "bench", (2.7, 0.5, 0.5), TIMBER)
    solid_prop(s, "BenchShrine", "Town", 12.4, -8.8, -90, "bench", (2.7, 0.5, 0.5), TIMBER)
    for i, (px, pz) in enumerate([(-13.2, -5.6), (13.2, -5.6), (13.2, 5.6)]):
        planter(s, "Planter%d" % i, "Town", px, 0, pz, 1.8, 0.9, flowers, yaw=90)
    for i, (lx, lz, yaw) in enumerate([(-12.6, -8.8, -28), (12.6, -9.4, -150), (-12.4, 8.2, 39), (12.4, 8.4, 140)]):
        lantern_post(s, "LanternPost%d" % i, "Town", lx, 0, lz, yaw)
    solid_prop(s, "Wagon", "Town", 19.8, -5.8, 15, "wagon", (1.9, 1.5, 4.0), TIMBER, ground(19.8, -5.8))
    for i, (hx, hz, yaw, up) in enumerate([(20.2, -9.4, 10, 0.0), (21.6, -8.9, -20, 0.0), (20.9, -9.2, 4, 0.64)]):
        hay_bale(s, "HayBale%d" % i, "Town", hx, ground(hx, hz) + up, hz, yaw)
    for i, (bx, bz, cloth) in enumerate([(-15.8, -6.2, CRIMSON), (15.8, -6.2, CRIMSON), (-15.8, 6.2, ROOF_BLUE),
                                         (15.8, 6.2, ROOF_BLUE)]):
        banner(s, "Banner%d" % i, "Town", bx, bz, cloth, ground(bx, bz))
    for i, (tx, tz) in enumerate([(14.5, 11.0), (-15.5, 10.5)]):
        s.node("RimTree%d" % i, None, "Town", {"transform": xform_s(tx, ground(tx, tz), tz, 1.05)}, instance=refs["tree"])
        tree_variant(s, "Town/RimTree%d" % i, i + 1)

    # --- Houses: four kinds, jittered, with window boxes, bushes and fenced gardens -------------------------------------
    for i, (hx, hz, w, h, d, roof, yaw, kind, chimneys, wall, shutters) in enumerate(HOUSES):
        gy = min(ground(hx + dx, hz + dz) for dx in (-w / 2, w / 2) for dz in (-d / 2, d / 2))
        cottage(s, "House%d" % i, "Town", hx, round(gy, 3), hz, yaw, w, h, d, walls[wall], roofs[roof], kind, chimneys,
                shutters, flowers=(flowers[i % 3], flowers[(i + 1) % 3], flowers[(i + 2) % 3]))
        for side in (-1, 1):
            bx, bz = turn(hx, hz, yaw, side * (w / 2 + 0.5), d / 2 + 0.6 + (2.1 if kind == "porch" else 0.0))
            s.model_slot("Town", "bush", (), (bx, ground(bx, bz), bz), rng.uniform(0, 360), 1.0, name="Bush%d_%d" % (i, side + 1))
            for k2 in range(2):
                fx, fz = turn(hx, hz, yaw, side * (1.0 + 0.5 * k2), d / 2 + 1.1 + (2.1 if kind == "porch" else 0.0))
                s.model_slot("Town", rng.choice(flowers), (), (fx, ground(fx, fz), fz), rng.uniform(0, 360), 1.0,
                             name="Flower%d_%d_%d" % (i, side + 1, k2))
    for i, (gx, gz, gw, gd, gap) in enumerate(GARDENS):
        a, b = gw / 2, gd / 2
        corners = {"n": [(gx + 0.8, gz - b), (gx + a, gz - b), (gx + a, gz + b), (gx - a, gz + b), (gx - a, gz - b), (gx - 0.8, gz - b)],
                   "s": [(gx - 0.8, gz + b), (gx - a, gz + b), (gx - a, gz - b), (gx + a, gz - b), (gx + a, gz + b), (gx + 0.8, gz + b)],
                   "e": [(gx + a, gz + 0.8), (gx + a, gz + b), (gx - a, gz + b), (gx - a, gz - b), (gx + a, gz - b), (gx + a, gz - 0.8)]}[gap]
        s.group("Garden%d" % i, "Town")
        gp = "Town/Garden%d" % i
        fence_line(s, "Fence", gp, corners, ground)
        rows = 3
        for r in range(rows):
            for c in range(5):
                along = (-a + 0.8 + c * (gw - 1.6) / 4) if gap != "e" else (-b + 0.8 + c * (gd - 1.6) / 4)
                across = -b + 1.0 + r * (gd - 2.0) / (rows - 1) if gap != "e" else -a + 1.0 + r * (gw - 2.0) / (rows - 1)
                px, pz = (gx + along, gz + across) if gap != "e" else (gx + across, gz + along)
                crop = (r + i) % 3
                col = ((0.42, 0.62, 0.25), (0.85, 0.48, 0.12), (0.3, 0.5, 0.2))[crop]
                rad = (0.22, 0.26, 0.16)[crop]
                s.sphere("Crop%d_%d" % (r, c), gp, (round(px, 2), round(ground(px, pz) + rad * 0.6, 3), round(pz, 2)), rad, col,
                         squash=0.75)
        s.box("Soil", gp, (gx, ground(gx, gz) + 0.02, gz), (gw - 0.4, 0.06, gd - 0.4), (0.36, 0.25, 0.14))
    solid_prop(s, "LogStackA", "Town", -31.0, -17.5, 0, "log_stack", (1.25, 1.05, 2.1), TIMBER, ground(-31.0, -17.5))
    solid_prop(s, "LogStackB", "Town", 27.0, 21.5, 0, "log_stack", (1.25, 1.05, 2.1), TIMBER, ground(27.0, 21.5))

    # --- The road out of town: lamps, fences and a sign at both ends ------------------------------------------------------
    for i, (lx, lz) in enumerate([(-34, -4.4), (-48, 4.4), (34, 4.4), (48, -4.4)]):
        torch(s, "RoadLamp%d" % i, "Town", lx, lz, ground(lx, lz))
    for name, xa, xb, z in (("FenceWN", -60, -38, -5.5), ("FenceWS", -60, -38, 5.5), ("FenceEN", 38, 60, -5.5),
                            ("FenceES", 38, 60, 5.5)):
        s.group(name, "Town")
        fence_line(s, "Rail", "Town/" + name, [(xa, z), (xb, z)], ground)
    label_sign(s, "SignWest", "Town", -62, -7, "LARKHAVEN")
    label_sign(s, "SignEast", "Town", 62, 7, "LARKHAVEN")

    # Town trees, clear of the buildings, gardens, the square, the terrace and the road.
    blocked = [(INN[0], INN[1] - 1, TERRACE_HALF_X + 3, INN[3] / 2 + 5), (PLAZA[0], PLAZA[1], PLAZA[2] / 2 + 3, PLAZA[3] / 2 + 3)]
    blocked += [(fx, fz, fw / 2 + 3.5, fd / 2 + 3.5) for fx, fz, fw, fd, _ in BUILDINGS[1:]]
    blocked += [(gx, gz, gw / 2 + 2, gd / 2 + 2) for gx, gz, gw, gd, _ in GARDENS]
    blocked += [(-31.0, -17.5, 2, 2), (27.0, 21.5, 2, 2), (20.5, -7.5, 3, 4)]
    placed = attempts = 0
    while placed < 14 and attempts < 900:
        attempts += 1
        x, z = rng.uniform(-52, 52), rng.uniform(-52, 52)
        if abs(z) < 9 or math.hypot(x, z) > 58 or any(abs(x - bx) < hw and abs(z - bz) < hd for bx, bz, hw, hd in blocked):
            continue
        s.node("TownTree%d" % placed, None, "Town", {"transform": xform_s(x, ground(x, z), z, rng.uniform(0.9, 1.3))},
               instance=refs["tree"])
        tree_variant(s, "Town/TownTree%d" % placed, placed)
        placed += 1
