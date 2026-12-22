"""Larkhaven: the market town east of Route 1, in a low basin with the road running west gate -> square -> east gate
(512 m across). Stage 3: terrain and town; camps, quests and map art come next.

Every generator reads this module with --map larkhaven. All ids are prefixed "larkhaven.".
"""
import math

from maplib import smooth

ID = "larkhaven"
NAME = "Larkhaven"
KIND = "town"
TOWN_NAME = "Larkhaven"
SIZE = 512                       # metres across; the map runs -SIZE/2..SIZE/2 on x and z
TERRAIN_DIR = "assets/terrain/larkhaven"
GROUND_SCENE = "res://assets/terrain/larkhaven/ground.tscn"  # tools/bake_terrain3d.tscn -- map=larkhaven
# Terrain3D collision built within this radius of the camera, not for the whole map: with whole-map collision here the
# physics engine printed "Vector3 cannot be normalized" every tick (Terrain3D 1.1.0, cause inside the addon or engine).
# Above CombatConfig.CAMP_SLEEP_RADIUS (150 m), so every awake mob stands on collision.
TERRAIN_COLLISION_RADIUS = 192
SCENE = "res://scenes/maps/larkhaven.tscn"
SPAWN = (0.0, 0.5, -20.0)        # the respawn point: the inn's door on the square
SAFE_ZONES = [(0.0, 0.0, 72.0, 1.0e6)]
SCATTER_HALF = 244.0
SCATTER_CLEAR_CIRCLES = [(0.0, 0.0, 82.0), (-246.0, 0.0, 18.0), (246.0, 0.0, 18.0)]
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
    return y * (0.2 + 0.8 * lane) * gate


def cliff_ok(x, z):
    """Steep patches stay out of the basin and away from the road."""
    return math.hypot(x, z) > 150 and abs(z - path_z(x)) > 50


def grove_blocked(x, z, r):
    """No grove in the town, on the road or around the gates."""
    return (math.hypot(x, z) < 95 + r or abs(z - path_z(x)) < 16 + r
            or math.hypot(abs(x) - 246.0, z) < 30 + r)


def path_dirt(x, z):
    """How much the road (0..1) covers the ground at x, z: from gate to gate (the square is paved over it)."""
    if abs(x) > 250:
        return 0.0
    slant = math.hypot(1.0, (path_z(x + 1) - path_z(x - 1)) / 2.0)
    return 1.0 - smooth(ROAD_HALF, ROAD_HALF + ROAD_SOFT, abs(z - path_z(x)) / slant)


# --- Areas and camps (none in the stub) ---------------------------------------------------------------------------
CAMP_SEED = 3109
SPACING, SPACING_MAX, PAIRS, WANDER, RESPAWN, MAX_SLOPE = 24.0, 42.0, 0.3, 10.0, 30.0, 25.0
PATH_CLEAR, VILLAGE_CLEAR, EDGE, MIN_CAMPS = 20.0, 95.0, 230.0, 5
GATE = (-246.0, 0.0)             # camps' levels rise away from the west gate
AREAS = []


def off_path(x, z):
    return abs(z - path_z(x))


def path_distance(x, z):
    return abs(z - path_z(x))


def near_path(x, z, clear):
    return abs(z - path_z(x)) < clear


# --- Quests, NPCs, hubs (none in the stub) --------------------------------------------------------------------------
QUEST_ITEMS, NPCS, HUBS, QUESTS = [], [], [], []
HUB_SEARCH, HUB_CAMP_CLEAR, HUB_PATH_CLEAR, HUB_BESIDE_PATH, HUB_MAP_EDGE = 15.0, 30.0, 20.0, (7.0, 12.0), 236.0
POI_KIND, POI_IDS = {}, {}
GIVERS_FACE = (-246.0, 0.0)

# --- Quests, NPCs, hubs (stage 3, after the look review) ---------------------------------------------------------
QUEST_ITEMS, NPCS, HUBS, QUESTS = [], [], [], []
HUB_SEARCH, HUB_CAMP_CLEAR, HUB_PATH_CLEAR, HUB_BESIDE_PATH, HUB_MAP_EDGE = 15.0, 30.0, 20.0, (7.0, 12.0), 236.0
POI_KIND, POI_IDS = {}, {}
GIVERS_FACE = (-246.0, 0.0)

# --- Gates ----------------------------------------------------------------------------------------------------------
# id, name, trigger (x, z), radius, yaw through it, target map, target gate, arrival (x, z), arrival yaw, unlock, closed
GATES = [
    ("west_gate", "West Gate", (-246.0, 0.0), 3.5, 180.0, "route1", "east_gate", (-236.0, 0.0), -90.0, "", ""),
    ("east_gate", "East Gate", (246.0, 0.0), 3.5, 0.0, "route2", "west_gate", (236.0, 0.0), 90.0, "",
     "Road closed, coming soon"),
]

# --- The town (tools/generate_world.py; tools/bake_map.py reads the layout) -----------------------------------------
PLAZA = (0.0, -6.0, 44.0, 34.0)  # centre x, z, width, depth: the paved square, the road crossing it
FOUNTAIN = (-9.0, -9.0, 1.6)     # the well
INN = (0.0, -31.0, 14.0, 12.0)   # centre x, z, width, depth; door on the square side (+Z)
# Houses: x, z, width, wall height, depth, roof, yaw (doors face the road: 0 = +Z, 180 = -Z)
HOUSES = [(-28.0, -21.0, 6.0, 3.4, 5.0, 1, 0), (27.0, -22.0, 6.0, 3.6, 6.0, 2, 0), (-25.0, -38.0, 5.0, 3.2, 5.0, 0, 0),
          (23.0, -39.0, 5.0, 3.2, 5.0, 1, 0), (-27.0, 22.0, 6.0, 3.4, 5.0, 2, 180), (-10.0, 24.0, 5.0, 3.2, 5.0, 0, 180),
          (10.0, 24.0, 6.0, 3.6, 6.0, 1, 180), (27.0, 21.0, 5.0, 3.2, 5.0, 2, 180)]
BUILDINGS = [(INN[0], INN[1], INN[2], INN[3], 0)] + [(x, z, w, d, roof) for x, z, w, _, d, roof, _ in HOUSES]
WINDMILL = None
INNKEEPER = ("innkeeper_mabry", "Innkeeper Mabry", "npc_worker_female", (0.62, 0.36, 0.30))


def build_town(s, rng, refs):
    """Larkhaven: the Sleeping Lark inn (Innkeeper Mabry heals), the square with its well, the shrine and the
    merchant, eight houses facing the road, market dressing, and lamps and fences down the road."""
    from worldkit import (FLOOR as WOOD_FLOOR, PLASTER, TIMBER, ROOF_RED, ROOF_BLUE, ROOF_THATCH, STONE, GOLD,
                          WATER, barrel, crate, torch, banner, fence, house, tree_variant, xform, xform_s,
                          xform_rys, decor, solid_prop, label_sign)
    roofs = (ROOF_RED, ROOF_BLUE, ROOF_THATCH)
    s.group("Town")

    # The Sleeping Lark (inn): walls with a door gap on the square side, counter, tables, hearth, lights.
    ix, iz, iw, idp = INN
    x0, x1, z0, z1 = ix - iw / 2, ix + iw / 2, iz - idp / 2, iz + idp / 2
    s.group("Inn", "Town")
    t = "Town/Inn"
    s.box("Floor", t, (ix, 0.04, iz), (iw - 0.4, 0.08, idp - 0.4), WOOD_FLOOR)
    s.solid_box("WallBack", t, (ix, 2.2, z0), (iw + 0.4, 4.4, 0.4), PLASTER)
    s.solid_box("WallLeft", t, (x0, 2.2, iz), (0.4, 4.4, idp), PLASTER)
    s.solid_box("WallRight", t, (x1, 2.2, iz), (0.4, 4.4, idp), PLASTER)
    s.solid_box("WallFrontL", t, (ix - (iw / 4 + 1), 2.2, z1), (iw / 2 - 2, 4.4, 0.4), PLASTER)
    s.solid_box("WallFrontR", t, (ix + (iw / 4 + 1), 2.2, z1), (iw / 2 - 2, 4.4, 0.4), PLASTER)
    s.solid_box("DoorLintel", t, (ix, 3.8, z1), (4, 1.2, 0.4), TIMBER)
    for i, bx in enumerate([x0, ix - 2.2, ix + 2.2, x1]):
        s.box("FrontBeam%d" % i, t, (bx, 2.2, z1 + 0.25), (0.3, 4.4, 0.2), TIMBER)
    s.box("FrontBeamTop", t, (ix, 4.3, z1 + 0.25), (iw + 0.6, 0.3, 0.2), TIMBER)
    s.prism("Roof", t, (ix, 5.7, iz), (iw + 1.6, 2.8, idp + 1.2), ROOF_BLUE)
    s.box("Ceiling", t, (ix, 4.3, iz), (iw + 0.6, 0.3, idp + 0.6), TIMBER)  # the roof is one-sided: no sky from inside
    s.box("Chimney", t, (x1 - 2.5, 7.0, z0 + 2.0), (1.4, 3.6, 1.4), STONE)
    s.solid_box("Hearth", t, (x1 - 2.5, 0.9, z0 + 0.9), (2.6, 1.8, 1.2), STONE)
    s.omni("HearthGlow", t, (x1 - 2.5, 1.0, z0 + 1.8), (1.0, 0.55, 0.25), 1.2, 6.0)
    s.box("SignBoard", t, (ix, 5.0, z1 + 0.45), (4.6, 1.0, 0.15), GOLD)
    s.label3d("SignText", t, (ix, 5.0, z1 + 0.58), "THE SLEEPING LARK", 56, (0.2, 0.08, 0.02), 0.011)
    s.solid_box("Counter", t, (ix + 3.5, 0.6, z1 - 3.4), (5.0, 1.2, 0.8), TIMBER)
    for i, (bx, bz) in enumerate([(x1 - 0.8, z1 - 1.0), (x1 - 0.8, z1 - 2.0), (x1 - 1.7, z0 + 0.8)]):
        barrel(s, "Barrel%d" % i, t, bx, bz)
    s.omni("LightA", t, (ix - 3, 3.6, iz), (1.0, 0.72, 0.42), 1.4, 9.0)
    s.omni("LightB", t, (ix + 3, 3.6, iz), (1.0, 0.72, 0.42), 1.4, 9.0)
    for i, (tx, tz) in enumerate([(ix - 4.0, iz - 2.5), (ix - 4.0, iz + 1.5), (ix + 0.5, iz - 3.0)]):
        solid_prop(s, "Table%d" % i, t, tx, tz, 0, "table", (2.8, 0.8, 1.1), TIMBER)
        for j, (dx, dz) in enumerate([(-0.7, -0.85), (0.7, -0.85), (-0.7, 0.85), (0.7, 0.85)]):
            decor(s, "Stool%d_%d" % (i, j), t, tx + dx, tz + dz, "stool", rng.uniform(0, 90))
    # Innkeeper Mabry behind the counter, facing the door: [E] heals the team (scripts/world/healer.gd).
    nid, nname, model, col = INNKEEPER
    npc = s.sub("Resource", {"script": 'ExtResource("%s")' % s.ext_resource("Script", "res://resources/npc_data.gd"),
                             "npc_id": '&"%s.%s"' % (ID, nid), "display_name": '"%s"' % nname,
                             "model_id": '&"%s"' % model, "placeholder_color": "Color(%g, %g, %g, 1)" % col})
    s.node("Innkeeper", "Area3D", t, {"transform": xform(ix + 3.5, 0.0, z1 - 4.6),
                                      "script": 'ExtResource("%s")' % s.ext_resource("Script", "res://scripts/world/healer.gd"),
                                      "npc": 'SubResource("%s")' % npc})
    torch(s, "TorchDoorL", "Town", ix - 2.8, z1 + 1.2)
    torch(s, "TorchDoorR", "Town", ix + 2.8, z1 + 1.2)
    banner(s, "BannerInnL", "Town", x0 - 1.2, z1 + 1.0, ROOF_BLUE)
    banner(s, "BannerInnR", "Town", x1 + 1.2, z1 + 1.0, ROOF_BLUE)

    # The square: well, shrine, merchant, benches, market stalls, banners and lamps.
    wx, wz, wr = FOUNTAIN
    s.group("Well", "Town", (wx, 0, wz))
    s.solid_cyl("Ring", "Town/Well", (0, 0.45, 0), wr, wr + 0.15, 0.9, STONE, 12)
    s.cyl("Water", "Town/Well", (0, 0.7, 0), wr - 0.3, wr - 0.3, 0.05, WATER, 12, True)
    s.box("PostL", "Town/Well", (-wr + 0.2, 1.6, 0), (0.2, 2.2, 0.2), TIMBER)
    s.box("PostR", "Town/Well", (wr - 0.2, 1.6, 0), (0.2, 2.2, 0.2), TIMBER)
    s.prism("Roof", "Town/Well", (0, 3.0, 0), (wr * 2 + 0.6, 0.8, 1.6), ROOF_THATCH)
    s.cyl("Bucket", "Town/Well", (0.2, 1.4, 0), 0.22, 0.18, 0.35, TIMBER, 8)
    s.node("GachaShrine", None, "Town", {"transform": xform(10, 0, -10)}, instance=refs["shrine"])
    s.node("Merchant", None, "Town", {"transform": xform_rys(-16, 0, 6, 90)}, instance=refs["merchant"])
    solid_prop(s, "BenchW", "Town", -13, -9, 90, "bench", (2.7, 0.5, 0.5), TIMBER)
    solid_prop(s, "BenchS", "Town", -9, -5, 0, "bench", (2.7, 0.5, 0.5), TIMBER)
    solid_prop(s, "MarketStallA", "Town", 8, 8, 180, "stall", (1.85, 2.6, 0.95), TIMBER)
    solid_prop(s, "MarketStallB", "Town", 15, 8, 180, "stall_cart", (3.0, 2.6, 1.05), TIMBER)
    solid_prop(s, "Wagon", "Town", 19, -14, 30, "wagon", (1.9, 1.5, 4.0), TIMBER)
    for i, (cx, cz) in enumerate([(12.5, 10.2), (13.4, 10.6), (17.5, 10.0)]):
        crate(s, "Crate%d" % i, "Town", cx, cz)
    for i, (bx, bz) in enumerate([(-19, 9), (-19.8, 8.1), (20.5, -11)]):
        barrel(s, "SquareBarrel%d" % i, "Town", bx, bz)
    for i, (bx, bz) in enumerate([(-21, -22), (21, -22), (-21, 10), (21, 10)]):
        banner(s, "Banner%d" % i, "Town", bx, bz)
    for i, (lx, lz) in enumerate([(-12, -21), (12, -21), (-12, 10), (12, 10)]):
        torch(s, "Lamp%d" % i, "Town", lx, lz)

    # Houses facing the road, with flower beds and bushes by their doors.
    for i, (hx, hz, w, h, d, roof, yaw) in enumerate(HOUSES):
        house(s, "House%d" % i, "Town", hx, hz, w, h, d, PLASTER, roofs[roof], yaw)
        front = hz + (d / 2 + 0.55) * (1 if yaw == 0 else -1)
        for side in (-1, 1):
            decor(s, "Bush%d_%d" % (i, side + 1), "Town", hx + side * (w / 2 + 0.4), front, "bush", rng.uniform(0, 360))
            for k in range(3):
                kind = rng.choice(("flower_red", "flower_yellow", "flower_purple"))
                decor(s, "Flower%d_%d_%d" % (i, side + 1, k), "Town", hx + side * (0.9 + 0.55 * k), front,
                      kind, rng.uniform(0, 360))
    solid_prop(s, "LogStackA", "Town", -31.6, -21, 0, "log_stack", (1.25, 1.05, 2.1), TIMBER)
    solid_prop(s, "LogStackB", "Town", 30.6, 21, 0, "log_stack", (1.25, 1.05, 2.1), TIMBER)

    # The road out of town: lamps, fences and a sign at both ends.
    for i, lx in enumerate([-34, -48, 34, 48]):
        torch(s, "RoadLampN%d" % i, "Town", lx, -4.2)
        torch(s, "RoadLampS%d" % i, "Town", lx, 4.2)
    fence(s, "FenceWN", "Town", -60, -36, -5.5)
    fence(s, "FenceWS", "Town", -60, -36, 5.5)
    fence(s, "FenceEN", "Town", 36, 60, -5.5)
    fence(s, "FenceES", "Town", 36, 60, 5.5)
    label_sign(s, "SignWest", "Town", -62, -7, "LARKHAVEN")
    label_sign(s, "SignEast", "Town", 62, 7, "LARKHAVEN")

    # Town trees, clear of the buildings, the square and the road.
    blocked = [(INN[0], INN[1], INN[2] / 2 + 3, INN[3] / 2 + 3), (PLAZA[0], PLAZA[1], PLAZA[2] / 2 + 2, PLAZA[3] / 2 + 2)]
    blocked += [(hx, hz, w / 2 + 3, d / 2 + 3) for hx, hz, w, _, d, _, _ in HOUSES]
    placed = attempts = 0
    while placed < 16 and attempts < 800:
        attempts += 1
        x, z = rng.uniform(-50, 50), rng.uniform(-50, 50)
        if abs(z) < 9 or math.hypot(x, z) > 58 or any(abs(x - bx) < hw and abs(z - bz) < hd for bx, bz, hw, hd in blocked):
            continue
        s.node("TownTree%d" % placed, None, "Town", {"transform": xform_s(x, 0, z, rng.uniform(0.9, 1.3))},
               instance=refs["tree"])
        tree_variant(s, "Town/TownTree%d" % placed, placed)
        placed += 1
