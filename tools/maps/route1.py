"""Route 1: Goldmeadow Village and the 14 themed areas east, north and south of it (1 km across).

Every generator reads this module with --map route1 (the default): tools/generate_heightmap.py (terrain),
tools/generate_camps.py (areas and camps), tools/generate_quests.py (items, NPCs, quests and the MapData),
tools/generate_world.py (scenes/maps/route1.tscn) and tools/bake_map.py (the map textures).
Ids: Route 1's quests, NPCs, items and POIs are prefixed "route1."; its area and camp ids are not (they predate the
map prefix, and an unprefixed id means route1). Every other map prefixes all of its ids with "<map>.".
"""
import math
import random

from maplib import smooth

ID = "route1"
NAME = "Route 1"
KIND = "route"                   # MapData.Kind: route, town or dungeon
TOWN_NAME = "Goldmeadow Village"
SIZE = 1024                      # metres across; the map runs -SIZE/2..SIZE/2 on x and z
TERRAIN_DIR = "assets/terrain/hills"
GROUND_SCENE = "res://scenes/world/terrain3d_ground.tscn"  # tools/bake_terrain3d.tscn
# Terrain3D collision for the whole map at once (FULL_GAME), as it was before maps; every other map builds it around the
# camera (docs/spikes/terrain.md, "Problems found", item 5).
TERRAIN_COLLISION_RADIUS = 0
SCENE = "res://scenes/maps/route1.tscn"                    # tools/generate_world.py
SPAWN = (0.0, 0.5, 10.0)         # the respawn point (a whiteout, a fall, a new game): the village plaza
# Safe zones (no aggro, chasers evade at the edge): centre x, z, radius, and the x the zone stops at.
SAFE_ZONES = [(0.0, 0.0, 70.0, 24.0)]
# WorldScatter (trees and rocks): half extent, and where nothing grows: circles (x, z, r) and boxes
# (x0, z0, x1, z1): the village, the field outside the gate and the path out of it.
SCATTER_HALF = 500.0
SCATTER_CLEAR_CIRCLES = [(0.0, 0.0, 75.0)]
SCATTER_CLEAR_BOXES = [(20.0, -36.0, 60.0, 36.0), (20.0, -22.0, 1.0e6, 22.0)]
# Named places without camps (the zone banner and minimap show them): name, centre x, z, radius.
PLACES = [("Eastwatch Post", 484.0, 8.0, 24.0)]

# --- Terrain (tools/generate_heightmap.py) --------------------------------------------------------------------------
HEIGHT_SEED = 4711
HALF = SIZE // 2
PLATEAU, BLEND = 70.0, 120.0
MIN_H = -32.0                     # encoding range; MAX_H makes 0 m exactly 32768
MAX_H = MIN_H + 32.0 * 65535 / 32768
FLOOR, CEIL = -18.0, 25.0         # PlayerController respawns below -25
OCTAVES = [(230.0, 44.0), (95.0, 13.0), (38.0, 1.8)]  # wavelength m, amplitude m
CLIFFS = 5                        # steeper patches
PATH_X0, PATH_HALF, PATH_SOFT = 24.0, 2.2, 1.6
GROVES = 46
TINT_LUSH, TINT_MID, TINT_GOLD = (0.74, 0.92, 0.74), (0.88, 0.93, 0.80), (1.0, 0.93, 0.66)
TINT_SHADE = (0.72, 0.80, 0.72)   # times the above under trees
TINT_PLAIN = 0.94                 # paths and rock keep their own colour

CLIFF_RANGE = 420.0
GROVE_RANGE = 455.0
HEIGHT_TARGETS = ((-25.0, -12.0), (12.0, 25.0))  # lowest and highest point must fall in these


def path_z(x):
    """The dirt path leaves the gate straight, then winds."""
    return smooth(60.0, 150.0, x) * 16.0 * math.sin((x - 60.0) / 60.0)



def cliff_ok(x, z):
    """Steep patches stay out of the middle and away from the path."""
    return math.hypot(x, z) > 210 and abs(z - path_z(x)) > 70


def grove_blocked(x, z, r):
    """No grove in the village, on the path or in the field outside the gate."""
    return math.hypot(x, z) < 88 + r or (x > 20 and abs(z) < 24 + r) or (10 < x < 130 and abs(z) < 40 + r)


def path_dirt(x, z):
    """How much the path (0..1) covers the ground at x, z."""
    if x < PATH_X0 - 2:
        return 0.0
    slant = math.hypot(1.0, (path_z(x + 1) - path_z(x - 1)) / 2.0)
    return 1.0 - smooth(PATH_HALF, PATH_HALF + PATH_SOFT, abs(z - path_z(x)) / slant)


# --- Areas and camps (tools/generate_camps.py) ----------------------------------------------------------------------
CAMP_SEED = 2004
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



def off_path(x, z):
    return min(math.hypot(x - px, z - path_z(px)) for px in range(max(24, int(x) - 30), max(25, min(508, int(x) + 31))))


def path_distance(x, z):
    """Metres from the path for placing hubs (99 where there is no path: in and west of the village)."""
    return off_path(x, z) if x > 24 else 99.0


def near_path(x, z, clear):
    """Within `clear` metres of the path (camps and hubs keep away from it)."""
    return x > 0 and off_path(x, z) < clear


# --- Quests, NPCs, hubs and the map (tools/generate_quests.py) ------------------------------------------------------
# id, name, description, colour
QUEST_ITEMS = [
    ("sweet_clover", "Sweet Clover", "A fragrant clover from Goldmeadow. Wren wants a basketful.", (0.55, 0.85, 0.45)),
    ("warm_ember", "Warm Ember", "Still glowing. Scout Pell is studying them.", (0.95, 0.55, 0.25)),
    ("smooth_pebble", "Smooth Pebble", "A round, polished stone from Rockfall Downs.", (0.75, 0.72, 0.65)),
    ("shed_antler", "Shed Antler", "A mossy antler shed by a Thornstag in the Old Greenwood.", (0.70, 0.58, 0.40)),
]


# --- NPCs and hubs ------------------------------------------------------------------------------------------------

# id, name, model (asset_manifest id), placeholder colour
NPCS = [
    ("elder_maren", "Elder Maren", "npc_elder", (0.55, 0.35, 0.6)),
    ("farmer_tobin", "Farmer Tobin", "npc_worker_male", (0.55, 0.45, 0.25)),
    ("wren", "Wren", "npc_worker_female", (0.45, 0.6, 0.3)),
    ("miller_ada", "Miller Ada", "npc_worker_female", (0.7, 0.62, 0.45)),
    ("ranger_holt", "Ranger Holt", "npc_ranger", (0.3, 0.45, 0.25)),
    ("scout_pell", "Scout Pell", "npc_ranger", (0.6, 0.4, 0.25)),
    ("fisher_nell", "Fisher Nell", "npc_worker_male", (0.3, 0.45, 0.6)),
    ("captain_brann", "Captain Brann", "npc_knight", (0.5, 0.5, 0.58)),
    ("warden_sol", "Warden Sol", "npc_knight", (0.35, 0.35, 0.45)),
]

HUB_SEARCH = 15.0      # metres around the listed point
HUB_CAMP_CLEAR = 30.0  # from every spawn camp
HUB_PATH_CLEAR = 20.0  # off-path hubs stay this far from the path
HUB_BESIDE_PATH = (7.0, 12.0)  # path hubs stand this far from its centre line
HUB_MAP_EDGE = 492.0   # the world wall is at 506

# name, listed point (x, z), on the path?, [(npc id, dx, dz)] around the hub centre, props
# The village hub is fixed (the fountain at (0, 3)); the others search for flat ground.
HUBS = [
    ("Village", (2.8, 7.4), None, [("elder_maren", 0.0, 0.0)], "none"),
    ("Brightfield Farmstead", (165.0, 4.0), True, [("farmer_tobin", -1.6, 0.0), ("wren", 1.6, 0.6)], "farm"),
    ("Millbrook Mill", (-200.0, 55.0), False, [("miller_ada", 0.0, 0.0)], "mill"),
    ("Greenwood Lodge", (-330.0, -150.0), False, [("ranger_holt", 0.0, 0.0)], "camp"),
    ("Northwatch Camp", (170.0, -260.0), False, [("scout_pell", 0.0, 0.0)], "camp"),
    ("Saltmarsh Landing", (265.0, 300.0), False, [("fisher_nell", 0.0, 0.0)], "dock"),
    ("Eastwatch Post", (465.0, 4.0), True, [("captain_brann", 0.0, 0.0)], "post"),
    ("East Gate", (488.0, 4.0), True, [("warden_sol", 0.0, 0.0)], "barricade"),
]

# --- Quests --------------------------------------------------------------------------------------------------------
# Objectives: ("kill", species, area, n) / ("collect", item, species, area, n, chance) / ("catch", species, area, n)
#             ("visit", area) / ("talk", npc)
# id, title, giver, turn-in, log area ("" = Journeys), level min, recommended, prerequisites, objectives,
# reward items {id: n}, offer, progress, complete
QUESTS = [
    ("welcome_wilds", "Welcome to the Wilds", "elder_maren", "farmer_tobin", "", 1, 4, [],
     [("talk", "farmer_tobin")], {"basic_orb": 2},
     "Welcome, young trainer! Farmer Tobin at Brightfield Farmstead could use a hand. Follow the road east past "
     "the gate and say hello for me.",
     "Brightfield Farmstead is east along the road, just past Goldmeadow.",
     "Elder Maren sent you? Wonderful. Here, a couple of orbs to get you started."),
    ("leafkit_trouble", "Trouble in the Rows", "farmer_tobin", "farmer_tobin", "goldmeadow_grass", 3, 4, ["welcome_wilds"],
     [("kill", "leafkit", "goldmeadow_grass", 6)], {"potion": 1},
     "Those Leafkits are nibbling my seedlings to stubs. Could you thin them out in Goldmeadow, just north of here?",
     "Still Leafkits in the rows? Goldmeadow is just north of the farm.",
     "My rows are already perking up. Take this for the road."),
    ("clover_basket", "A Basket of Clover", "wren", "wren", "goldmeadow_grass", 3, 5, ["leafkit_trouble"],
     [("collect", "sweet_clover", "leafkit", "goldmeadow_grass", 4, 0.6)], {},
     "Leafkits stash sweet clover in their fur, the little thieves. Bring me four sprigs and I'll bake you something nice.",
     "Leafkits in Goldmeadow carry the clover. Four sprigs, please!",
     "Oh, they smell lovely! The pie will be ready by supper. Here's something for your trouble."),
    ("pebble_pup", "The Pup on Pebble Rise", "farmer_tobin", "farmer_tobin", "pebble_rise", 4, 5, ["leafkit_trouble"],
     [("catch", "pebblepup", "pebble_rise", 1), ("kill", "pebblepup", "pebble_rise", 4)], {"basic_orb": 2},
     "Pebblepups keep rolling down from Pebble Rise and denting my cart. Catch one for the farm, it'd make a fine "
     "guard, and chase a few more back up the hill.",
     "Pebble Rise is just south of the road. Weaken a pup before you throw an orb.",
     "A proper guard pup! It's already sniffing round the cart. Thank you, friend."),
    ("millbrook_letter", "A Letter for the Mill", "elder_maren", "miller_ada", "", 4, 5, ["welcome_wilds"],
     [("talk", "miller_ada")], {},
     "Would you carry this letter to Miller Ada? Her mill sits by the brook, west of the village.",
     "The mill is west of the village, past Millbrook.",
     "A letter from Maren! She worries too much. Thank you for coming all this way."),
    ("splash_wheel", "Jammed Waterwheel", "miller_ada", "miller_ada", "millbrook", 5, 6, ["millbrook_letter"],
     [("kill", "splashling", "millbrook", 6)], {"potion": 1},
     "Splashlings keep playing in my waterwheel and jamming it. Shoo some away from the brook, would you?",
     "Millbrook is right by the mill. The splashlings love the shallows.",
     "Listen to that wheel turn! The flour will be fine this week."),
    ("sparkwind_static", "Static on the Hill", "wren", "scout_pell", "sparkwind_hill", 7, 8, ["clover_basket"],
     [("kill", "sparkmouse", "sparkwind_hill", 6)], {"great_orb": 1},
     "Sparkmice on Sparkwind Hill zap everything that passes. Clear a few, then tell Scout Pell at Northwatch Camp "
     "the hill is safer.",
     "Sparkwind Hill is east of the farm. Then report to Scout Pell, far to the north.",
     "Wren sent you? Good work on the hill. Northwatch could use someone like you."),
    ("whisperwood_watch", "Antlers in the Dark", "scout_pell", "scout_pell", "whisperwood", 8, 9, [],
     [("kill", "thornstag", "whisperwood", 4)], {"super_potion": 1},
     "Thornstags have taken over the Whisperwood paths. Drive a few back so our scouts can pass.",
     "Whisperwood lies east of the camp. Thornstags hit hard; bring potions.",
     "The paths are open again. You've earned this."),
    ("ashen_embers", "Embers for Study", "scout_pell", "scout_pell", "ashen_hollow", 8, 9, [],
     [("collect", "warm_ember", "emberpup", "ashen_hollow", 5, 0.6)], {},
     "Emberpups in Ashen Hollow shed embers that stay warm for days. Bring me five; I want to know why.",
     "Ashen Hollow is west of the camp. The emberpups drop the embers.",
     "Still warm! Fascinating. Thank you, trainer."),
    ("rockfall_survey", "Rockfall Survey", "miller_ada", "ranger_holt", "rockfall_downs", 9, 10, ["splash_wheel"],
     [("visit", "rockfall_downs"), ("collect", "smooth_pebble", "pebblepup", "rockfall_downs", 4, 0.6)], {"great_orb": 1},
     "I need good millstones. Walk Rockfall Downs to the south and gather smooth pebbles from the pups there, then show "
     "them to Ranger Holt at Greenwood Lodge. Holt knows stone.",
     "Rockfall Downs is south of the mill. Then take the pebbles to Greenwood Lodge in the north-west.",
     "Ada's millstones, is it? These will do nicely. Stay a while; the lodge has work too."),
    ("duskmere_claws", "Claws at the Landing", "fisher_nell", "fisher_nell", "duskmere", 10, 11, [],
     [("kill", "reefclaw", "duskmere", 5)], {"super_potion": 1},
     "Reefclaws keep cutting my nets in Duskmere. Teach a few of them some manners?",
     "Duskmere is west of the landing. Reefclaws are tough; let them come to you.",
     "Not a single torn net this morning. Here, with my thanks."),
    ("galewatch_storm", "Storm over Galewatch", "ranger_holt", "ranger_holt", "galewatch", 11, 12, ["rockfall_survey"],
     [("kill", "voltlynx", "galewatch", 4), ("kill", "sparkmouse", "galewatch", 4)], {"revive_herb": 1},
     "Something has the creatures of Galewatch all charged up. Calm the Voltlynx and Sparkmice there before the storm spreads.",
     "Galewatch is east of the lodge. Voltlynx first, if you can manage it.",
     "The air feels lighter already. Well done."),
    ("emberfall_patrol", "Emberfall Patrol", "captain_brann", "captain_brann", "emberfall_ridge", 11, 12, [],
     [("kill", "cinderfox", "emberfall_ridge", 4)], {"super_potion": 1},
     "Cinderfoxes on Emberfall Ridge are setting the grass alight. Patrol the ridge and drive some off.",
     "Emberfall Ridge is south-west of the post.",
     "Smoke's clearing. Good patrol, trainer."),
    ("mirefen_survey", "Into the Mirefen", "captain_brann", "captain_brann", "mirefen", 12, 13, ["emberfall_patrol"],
     [("visit", "mirefen"), ("kill", "reefclaw", "mirefen", 5)], {"ultra_orb": 1},
     "We've lost track of what lives in the Mirefen. Scout the marsh and clear out the Reefclaws by the water.",
     "The Mirefen is north of the post.",
     "A clear report and a safer marsh. Exactly what I needed."),
    ("antler_trail", "The Antler Trail", "ranger_holt", "ranger_holt", "old_greenwood", 13, 14, ["galewatch_storm"],
     [("collect", "shed_antler", "thornstag", "old_greenwood", 4, 0.5)], {"revive_herb": 1},
     "The old Thornstags of the Greenwood shed their antlers each season. Four would mend the lodge's roof beams.",
     "The Old Greenwood is south of the lodge.",
     "Mossy and strong. The lodge will stand another hundred years."),
    ("stormcrag_howl", "The Howl of Stormcrag", "scout_pell", "scout_pell", "stormcrag", 15, 16, ["whisperwood_watch"],
     [("kill", "voltlynx", "stormcrag", 6)], {"ultra_orb": 1},
     "Voltlynx packs howl on Stormcrag every night. Thin the packs; some say something darker runs with them.",
     "Stormcrag is the high ground east of the camp.",
     "Quiet nights at last. Did you see anything else up there?"),
    ("thornreach_cinders", "Cinders of Thornreach", "fisher_nell", "fisher_nell", "thornreach", 16, 17, ["duskmere_claws"],
     [("kill", "cinderfox", "thornreach", 6)], {"ultra_orb": 1},
     "Ash from Thornreach is falling on my boats. The Cinderfoxes there are fierce. Are you up for it?",
     "Thornreach is east of the landing, past the rocks.",
     "Clean decks again! You're the bravest trainer I've met."),
    ("road_east", "The Road East", "captain_brann", "warden_sol", "", 13, 14, ["mirefen_survey"],
     [("talk", "warden_sol")], {},
     "The road east leads to the next town. Warden Sol keeps the gate; go and hear what news there is.",
     "Warden Sol stands at the end of the road east.",
     "You came from Brann? Then you're just in time: the bridge is mended, and the gate is yours. Larkhaven lies "
     "beyond; mind the moors."),
]


POI_KIND = {"Village": 0, "East Gate": 2}  # MapPoi.Kind; everything else is a hub (1)
POI_IDS = {"Village": "village", "East Gate": "east_gate"}  # the rest: hub_<name>
GIVERS_FACE = (24.0, 0.0)        # path and off-path hubs' givers face the town gate; the village's face SPAWN


# --- Gates (tools/generate_world.py builds them, tools/generate_quests.py writes them into the MapData) --------------
EAST_GATE_UNLOCK_QUEST = "road_east"  # the one constant that opens the way east (Warden Sol's "The Road East")
# id, name, trigger (x, z), radius, the way travellers go through it (yaw, degrees: 0 = +X), target map, target gate,
# arrival (x, z) and the way arrivals face (yaw, degrees: 0 = -Z, 90 = -X), unlock quest ("" = open), closed text
GATES = [
    ("east_gate", "East Gate", (502.0, round(path_z(502.0), 1)), 3.5, 0.0, "larkhaven", "west_gate",
     (494.0, round(path_z(494.0), 1)), 90.0, EAST_GATE_UNLOCK_QUEST, ""),
]


# --- The village (tools/generate_world.py) --------------------------------------------------------------------------
# For tools/bake_map.py: (world x, z, width x, depth z, roof) of each building, the plaza and the fountain.
PLAZA = (0.0, 4.0, 40.0, 32.0)
FOUNTAIN = (0.0, 3.0, 3.0)
BUILDINGS = [(-10.0, -12.0, 10.0, 14.0, 0), (7.0, -17.0, 6.0, 6.0, 1), (17.0, -13.0, 5.0, 6.0, 2),
             (-22.0, 9.0, 6.0, 5.0, 0), (-20.0, 18.0, 5.0, 5.0, 2), (11.0, -3.0, 5.0, 5.0, 1)]
WINDMILL = (-24.0, -26.0)


def build_town(s, rng, refs):
    """Goldmeadow Village: tavern with slot machines, plaza, shrine, merchant, houses, windmill and the gate east.
    `refs` holds the scene's ext_resource ids (slot, shrine, merchant, tree, spin)."""
    from worldkit import (FLOOR, PLASTER, TIMBER, ROOF_RED, ROOF_BLUE, ROOF_THATCH, STONE, STONE_DARK, GOLD,  # noqa
                          barrel, crate, torch, banner, fence, fountain, house, windmill, tree_variant, xform, xform_s,
                          xform_rys, indoor_area)
    r_slot, r_shrine, r_merchant, r_tree, r_spin = (refs[k] for k in ("slot", "shrine", "merchant", "tree", "spin"))
    # Town ------------------------------------------------------------------
    s.group("Town")

    # Tavern (center -10, -12; 10 wide x 14 deep). Door faces +Z.
    s.group("Tavern", "Town")
    t = "Town/Tavern"
    s.box("Floor", t, (-10, 0.04, -12), (9.6, 0.08, 13.6), FLOOR)  # just above the plaza paving
    s.solid_box("WallBack", t, (-10, 2, -19), (10.4, 4, 0.4), PLASTER)
    s.solid_box("WallLeft", t, (-15, 2, -12), (0.4, 4, 14), PLASTER)
    s.solid_box("WallRight", t, (-5, 2, -12), (0.4, 4, 14), PLASTER)
    s.solid_box("WallFrontL", t, (-13.5, 2, -5), (3, 4, 0.4), PLASTER)
    s.solid_box("WallFrontR", t, (-6.5, 2, -5), (3, 4, 0.4), PLASTER)
    s.solid_box("DoorLintel", t, (-10, 3.5, -5), (4, 1, 0.4), TIMBER)
    for i, bx in enumerate([-15, -12, -8, -5]):
        s.box("FrontBeam%d" % i, t, (bx, 2, -4.75), (0.3, 4, 0.2), TIMBER)
    s.box("FrontBeamTop", t, (-10, 3.9, -4.75), (10.6, 0.3, 0.2), TIMBER)
    s.prism("Roof", t, (-10, 5.25, -12), (11.6, 2.5, 15.2), ROOF_RED)
    # A solid ceiling under the (one-sided) roof: the camera's spring arm stops below it, so the room stays in view.
    s.solid_box("Ceiling", t, (-10, 3.85, -12), (10.6, 0.3, 14.6), TIMBER)
    indoor_area(s, "Room", t, (-10, 2.0, -12), (9.6, 3.8, 13.6), s.ext_resource("Script", "res://scripts/world/indoor_area.gd"))
    s.box("Chimney", t, (-7, 6.4, -16), (1.2, 3.4, 1.2), STONE)
    s.box("SignBoard", t, (-10, 4.9, -4.55), (4.2, 1.0, 0.15), GOLD)
    s.label3d("SignText", t, (-10, 4.9, -4.42), "THE GILDED GOBLIN", 56, (0.2, 0.08, 0.02), 0.011)
    s.solid_box("BarCounter", t, (-6.6, 0.6, -13), (1, 1.2, 6), TIMBER)
    for i, pos in enumerate([(-6.2, -17.6), (-5.9, -16.7), (-13.6, -6.2)]):
        barrel(s, "Barrel%d" % i, t, pos[0], pos[1])
    s.omni("LightA", t, (-10, 3.3, -9), (1.0, 0.72, 0.42), 1.4, 9.0)
    s.omni("LightB", t, (-10, 3.3, -15), (1.0, 0.72, 0.42), 1.4, 9.0)
    for i, x in enumerate([-13, -11, -9]):
        s.node("SlotMachine%d" % i, None, t, {"transform": xform(x, 0.04, -18.2)}, instance=r_slot)
    torch(s, "TorchDoorL", "Town", -12.4, -3.6)
    torch(s, "TorchDoorR", "Town", -7.6, -3.6)
    crate(s, "CrateA", "Town", -3.6, -3.4)
    crate(s, "CrateB", "Town", -3.5, -2.3)
    barrel(s, "BarrelFront", "Town", -16.3, -3.8)

    # Plaza: fountain, shrine, banners
    fountain(s, "Town", 0, 3)
    s.node("GachaShrine", None, "Town", {"transform": xform(11, 0, -3)}, instance=r_shrine)
    # Merchant stall west of the fountain, counter facing it (+X).
    s.node("Merchant", None, "Town", {"transform": xform_rys(-10.5, 0, 4, 90)}, instance=r_merchant)
    banner(s, "BannerA", "Town", -7, 8)
    banner(s, "BannerB", "Town", 7, 8)
    banner(s, "BannerGateN", "Town", 24, -6, ROOF_BLUE)
    banner(s, "BannerGateS", "Town", 24, 6, ROOF_BLUE)

    # Houses and windmill
    house(s, "HouseA", "Town", 7, -17, 6, 3.6, 6, PLASTER, ROOF_BLUE)
    house(s, "HouseB", "Town", 17, -13, 5, 3.2, 6, PLASTER, ROOF_THATCH)
    house(s, "HouseC", "Town", -22, 9, 6, 3.4, 5, PLASTER, ROOF_RED)
    house(s, "HouseD", "Town", -20, 18, 5, 3.2, 5, PLASTER, ROOF_THATCH)
    windmill(s, "Town", -24, -26, r_spin)

    village_dressing(s)

    # Lamp posts
    for i, (x, z) in enumerate([(-6, 14), (6, 14), (-14, 6), (14, 6)]):
        torch(s, "Lamp%d" % i, "Town", x, z)

    # Gate to the wilds
    s.solid_box("GatePostN", "Town", (24, 2, -3.5), (1, 4, 1), STONE)
    s.solid_box("GatePostS", "Town", (24, 2, 3.5), (1, 4, 1), STONE)
    s.box("GateBeam", "Town", (24, 4.3, 0), (1.3, 0.6, 8.2), TIMBER)
    s.prism("GateCapN", "Town", (24, 4.6, -3.5), (1.4, 0.8, 1.4), STONE_DARK)
    s.prism("GateCapS", "Town", (24, 4.6, 3.5), (1.4, 0.8, 1.4), STONE_DARK)
    torch(s, "TorchGateN", "Town", 22.8, -2.6)
    torch(s, "TorchGateS", "Town", 22.8, 2.6)
    fence(s, "FenceN", "Town", 26, 40, -2.8)
    fence(s, "FenceS", "Town", 26, 40, 2.8)

    # Town trees
    placed = attempts = 0
    while placed < 14 and attempts < 500:
        attempts += 1
        x, z = rng.uniform(-32, 32), rng.uniform(-32, 32)
        if -18 < x < -3 and -21 < z < -3:
            continue
        if abs(x) < 15 and 0 < z < 20:
            continue
        if 3 < x < 22 and -22 < z < 2:
            continue
        if x > 20 and abs(z) < 7:
            continue
        if -28 < x < -17 and 4 < z < 22:
            continue
        if -30 < x < -18 and -32 < z < -20:
            continue
        sc = rng.uniform(0.9, 1.3)
        s.node("TownTree%d" % placed, None, "Town", {"transform": xform_s(x, 0, z, sc)}, instance=r_tree)
        tree_variant(s, "Town/TownTree%d" % placed, placed)
        placed += 1



def village_dressing(s):
    """Extra props that only exist as manifest models (warm village look)."""
    from worldkit import TIMBER, decor, solid_prop
    rng = random.Random(77)  # separate stream so the original layout never shifts
    t = "Town/Tavern"
    # Tavern: long tables with stools instead of the round placeholder tables.
    for i, (x, z) in enumerate([(-12.5, -8.5), (-12.5, -12.5), (-8.5, -8)]):
        solid_prop(s, "Table%d" % i, t, x, z, 0, "table", (2.8, 0.8, 1.1), TIMBER)
        for j, (dx, dz) in enumerate([(-0.7, -0.85), (0.7, -0.85), (-0.7, 0.85), (0.7, 0.85)]):
            decor(s, "Stool%d_%d" % (i, j), t, x + dx, z + dz, "stool", rng.uniform(0, 90))
    # Market stalls on the south edge of the plaza, facing north into it.
    solid_prop(s, "MarketStallW", "Town", -9.5, 18, 180, "stall_cart", (3.0, 2.6, 1.05), TIMBER)
    solid_prop(s, "MarketStallE", "Town", 9.5, 18, 180, "stall", (1.85, 2.6, 0.95), TIMBER)
    # Benches around the fountain, a wagon by the tavern, firewood by two houses.
    solid_prop(s, "BenchW", "Town", -5, 3, 90, "bench", (2.7, 0.5, 0.5), TIMBER)
    solid_prop(s, "BenchE", "Town", 5, 3, 90, "bench", (2.7, 0.5, 0.5), TIMBER)
    solid_prop(s, "Wagon", "Town", -2.5, -11, 0, "wagon", (1.9, 1.5, 4.0), TIMBER)
    solid_prop(s, "LogStackA", "Town", 10.9, -17, 0, "log_stack", (1.25, 1.05, 2.1), TIMBER)
    solid_prop(s, "LogStackC", "Town", -25.9, 9, 0, "log_stack", (1.25, 1.05, 2.1), TIMBER)
    # Flower beds and bushes along the house fronts.
    fronts = [  # (x centre, front z, half width, door half width)
        (7, -14, 3, 0.6), (17, -10, 2.5, 0.6), (-22, 11.5, 3, 0.6), (-20, 20.5, 2.5, 0.6)]
    k = 0
    for cx, fz, hw, door in fronts:
        for side in (-1, 1):
            decor(s, "Bush%d" % k, "Town", cx + side * (hw + 0.5), fz + 0.5, "bush", rng.uniform(0, 360))
            k += 1
            x = cx + side * (door + 0.4)
            while abs(x - cx) < hw - 0.2:
                kind = rng.choice(("flower_red", "flower_yellow", "flower_purple"))
                decor(s, "Flower%d" % k, "Town", x, fz + 0.45 + rng.uniform(-0.1, 0.1), kind, rng.uniform(0, 360))
                k += 1
                x += side * rng.uniform(0.45, 0.7)

