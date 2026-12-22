"""Larkhaven: the town east of Route 1 (stage 2 stub: flat ground, a plaza and its two gates).

Every generator reads this module with --map larkhaven. All ids are prefixed "larkhaven.".
"""
ID = "larkhaven"
NAME = "Larkhaven"
KIND = "town"
TOWN_NAME = "Larkhaven"
SIZE = 512                       # metres across; the map runs -SIZE/2..SIZE/2 on x and z
TERRAIN_DIR = "assets/terrain/larkhaven"  # no terrain yet: flat placeholder ground
GROUND_SCENE = ""                # no Terrain3D data yet
SCENE = "res://scenes/maps/larkhaven.tscn"
SPAWN = (0.0, 0.5, 8.0)          # the inn's door, later; the plaza for now
SAFE_ZONES = [(0.0, 0.0, 80.0, 1.0e6)]
SCATTER_HALF = 240.0
SCATTER_CLEAR_CIRCLES = [(0.0, 0.0, 85.0)]
SCATTER_CLEAR_BOXES = [(-260.0, -12.0, 260.0, 12.0)]  # the road from gate to gate

# --- Areas and camps (none in the stub) ---------------------------------------------------------------------------
CAMP_SEED = 3109
SPACING, SPACING_MAX, PAIRS, WANDER, RESPAWN, MAX_SLOPE = 24.0, 42.0, 0.3, 10.0, 30.0, 25.0
PATH_CLEAR, VILLAGE_CLEAR, EDGE, MIN_CAMPS = 20.0, 95.0, 230.0, 5
GATE = (-246.0, 0.0)             # camps' levels rise away from the west gate
AREAS = []


def off_path(x, z):
    return abs(z)


def path_distance(x, z):
    return abs(z)


def near_path(x, z, clear):
    return abs(z) < clear


# --- Quests, NPCs, hubs (none in the stub) --------------------------------------------------------------------------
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
PLAZA = (0.0, 0.0, 36.0, 36.0)
FOUNTAIN = (0.0, 0.0, 2.5)
BUILDINGS = []
WINDMILL = None


def build_town(s, rng, refs):
    """Stub: a paved plaza with a well, torches and a sign; the real town comes in stage 3."""
    from worldkit import STONE, torch, banner, label_sign
    s.group("Town")
    s.cyl("Plaza", "Town", (0, 0.03, 0), 18.0, 18.0, 0.06, (0.62, 0.56, 0.46), 24)
    s.solid_cyl("Well", "Town", (0, 0.5, 0), 1.4, 1.6, 1.0, STONE, 12)
    for i, (x, z) in enumerate([(-8, -8), (8, -8), (-8, 8), (8, 8)]):
        torch(s, "Torch%d" % i, "Town", x, z)
    banner(s, "BannerW", "Town", -16, 4)
    banner(s, "BannerE", "Town", 16, 4)
    label_sign(s, "Sign", "Town", 4, 6, "LARKHAVEN\\n(under construction)")
