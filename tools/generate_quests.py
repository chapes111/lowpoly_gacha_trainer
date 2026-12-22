#!/usr/bin/env python3
"""Writes the Route 1 quest content from the tables below (standard library only):

    resources/items/<map>.<item>.tres     quest items (ItemData kind QUEST)
    resources/npcs/<map>.<npc>.tres       quest givers (NpcData), placed at their hub
    resources/quests/<map>.<quest>.tres   quests (QuestData with ObjectiveData)
    resources/maps/<map>.tres             the map (MapData): bounds, baked texture, the hubs as points of interest

    python3 tools/generate_quests.py          # write; then tools/generate_world.py places the hubs and givers
    python3 tools/generate_quests.py --check  # write nothing; exit 1 if the files on disk differ

Ids carry the map id ("route1.leafkit_trouble"), so later maps can reuse names. Rewards come from the same formulas
as Economy.quest_tokens and Leveling.quest_xp (the smoke test checks they match). Each hub moves to the flattest
spot within HUB_SEARCH m of its listed point that is HUB_CAMP_CLEAR m from every camp and, unless it is a path hub,
off the path; path hubs stand beside it.
"""
import glob
import math
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MAP = "route1"
KIND_QUEST = 3  # ItemData.Kind.QUEST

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
     "You came from Brann? The road beyond is closed until the bridge to the next town is rebuilt. When it opens, "
     "you'll be the first through."),
]

# --- Reward formulas (Economy / Leveling) --------------------------------------------------------------------------

WIN_BASE, WIN_PER_LEVEL, WIN_VARIANCE = 8.0, 1.25, 4
WIN_TIER_MULT = {0: 1.0, 1: 1.25, 2: 1.6, 3: 2.0}
XP_PER_LEVEL, XP_TIER_MULT = 3.5, {0: 1.0, 1: 1.5, 2: 2.2, 3: 3.0}
QUEST_TOKEN_SHARE, QUEST_XP_KILLS, CATCH_KILLS, TRAVEL_KILLS = 0.25, 5, 2.0, 2.0


def gd_round(x):
    """Godot's roundi: halves away from zero."""
    return int(math.floor(x + 0.5)) if x >= 0 else -int(math.floor(-x + 0.5))


def species_tiers():
    tiers = {}
    for path in glob.glob(os.path.join(ROOT, "resources", "creatures", "*.tres")):
        text = open(path).read()
        sid = re.search(r'^id = &"([^"]+)"', text, re.M)
        tier = re.search(r"^tier = (\d+)", text, re.M)
        if sid:
            tiers[sid.group(1)] = int(tier.group(1)) if tier else 0
    return tiers


def quest_tier(objectives, tiers):
    for o in objectives:
        sp = o[2] if o[0] == "collect" else (o[1] if o[0] in ("kill", "catch") else None)
        if sp:
            return tiers[sp]
    return 0


def kill_equivalents(giver, turn_in, objectives):
    total, talks = 0.0, False
    for o in objectives:
        if o[0] == "kill":
            total += o[3]
        elif o[0] == "collect":
            total += o[4] / max(o[5], 0.05)
        elif o[0] == "catch":
            total += CATCH_KILLS * o[3]
        elif o[0] == "visit":
            total += TRAVEL_KILLS
        elif o[0] == "talk":
            total += TRAVEL_KILLS
            talks = True
    if turn_in != giver and not talks:
        total += TRAVEL_KILLS
    return total


def rewards(quest, tiers):
    _, _, giver, turn_in, _, _, rec, _, objectives = quest[:9]
    tier = quest_tier(objectives, tiers)
    per_kill = gd_round((WIN_BASE + WIN_PER_LEVEL * rec) * WIN_TIER_MULT[tier]) + WIN_VARIANCE / 2.0
    tokens = gd_round(QUEST_TOKEN_SHARE * kill_equivalents(giver, turn_in, objectives) * per_kill)
    xp = gd_round(QUEST_XP_KILLS * XP_PER_LEVEL * rec * XP_TIER_MULT[tier])
    return tokens, xp


# --- Hub placement ------------------------------------------------------------------------------------------------

def camp_points():
    pts = []
    for path in glob.glob(os.path.join(ROOT, "resources", "areas", "*.tres")):
        for m in re.finditer(r"^position = Vector3\(([-\d.e]+), [-\d.e]+, ([-\d.e]+)\)", open(path).read(), re.M):
            pts.append((float(m.group(1)), float(m.group(2))))
    return pts


def hub_spots():
    """{hub name: (x, y, z)}: each hub's centre on flat, clear ground."""
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from generate_world import ground  # noqa: E402
    import generate_camps as camps  # noqa: E402
    pts = camp_points()
    out = {}
    for name, (px, pz), on_path, _, _ in HUBS:
        if on_path is None:
            out[name] = (px, 0.0, pz)
            continue
        best, best_score = None, None
        steps = int(HUB_SEARCH / 1.5)
        for i in range(-steps, steps + 1):
            for j in range(-steps, steps + 1):
                x, z = round(px + i * 1.5, 1), round(pz + j * 1.5, 1)
                if math.hypot(x - px, z - pz) > HUB_SEARCH or abs(x) > HUB_MAP_EDGE or abs(z) > HUB_MAP_EDGE:
                    continue
                if any(math.hypot(x - cx, z - cz) < HUB_CAMP_CLEAR for cx, cz in pts):
                    continue
                off = camps.off_path(x, z) if x > 24 else 99.0
                if on_path and not (HUB_BESIDE_PATH[0] <= off <= HUB_BESIDE_PATH[1]):
                    continue
                if not on_path and off < HUB_PATH_CLEAR:
                    continue
                ring = [(x + 6 * math.cos(a * math.pi / 4), z + 6 * math.sin(a * math.pi / 4)) for a in range(8)]
                score = max(camps.slope(ground, *p) for p in [(x, z)] + ring) + 0.02 * math.hypot(x - px, z - pz)
                if best_score is None or score < best_score:
                    best, best_score = (x, z), score
        if best is None:
            sys.exit("no clear flat spot for hub %s near %s" % (name, (px, pz)))
        out[name] = (best[0], round(ground(*best), 2), best[1])
    return out


def npc_positions(spots):
    """{npc id: (x, y, z, hub name)}."""
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from generate_world import ground  # noqa: E402
    out = {}
    for name, _, on_path, members, _ in HUBS:
        hx, _, hz = spots[name]
        for npc_id, dx, dz in members:
            x, z = round(hx + dx, 2), round(hz + dz, 2)
            out[npc_id] = (x, 0.0 if on_path is None else round(ground(x, z), 2), z, name)
    return out


# --- Writing ------------------------------------------------------------------------------------------------------

def q(text):
    return '"%s"' % text.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def color(c):
    return "Color(%g, %g, %g, 1)" % c


def item_tres(item_id, name, desc, col):
    return "\n".join([
        '[gd_resource type="Resource" script_class="ItemData" format=3]',
        "",
        '[ext_resource type="Script" path="res://resources/item_data.gd" id="1_item"]',
        "",
        "[resource]",
        'script = ExtResource("1_item")',
        'id = &"%s.%s"' % (MAP, item_id),
        "display_name = %s" % q(name),
        "description = %s" % q(desc),
        "price = 0",
        "kind = %d" % KIND_QUEST,
        "power = 0.0",
        "tier_color = %s" % color(col),
        "",
    ])


def npc_tres(npc, pos):
    npc_id, name, model, col = npc
    return "\n".join([
        '[gd_resource type="Resource" script_class="NpcData" format=3]',
        "",
        '[ext_resource type="Script" path="res://resources/npc_data.gd" id="1_npc"]',
        "",
        "[resource]",
        'script = ExtResource("1_npc")',
        'npc_id = &"%s.%s"' % (MAP, npc_id),
        "display_name = %s" % q(name),
        'model_id = &"%s"' % model,
        "hub = %s" % q(pos[3]),
        "position = Vector3(%g, %g, %g)" % pos[:3],
        "placeholder_color = %s" % color(col),
        "",
    ])


MAP_NAME = "Route 1"
MAP_BOUNDS = ((-512, -512), (512, 512))  # the baked texture covers the whole heightmap (tools/bake_map.py)
MAP_TEXTURE = "res://assets/map/%s.webp" % MAP              # the painted world map (tools/bake_map.py)
MAP_MINIMAP_TEXTURE = "res://assets/map/%s_minimap.webp" % MAP  # the orthographic render (bake_map.py --render)
POI_KIND = {"Village": 0, "East Gate": 2}  # MapPoi.Kind; everything else is a hub (1)


def poi_id(hub_name):
    if hub_name == "Village":
        return "%s.village" % MAP
    if hub_name == "East Gate":
        return "%s.east_gate" % MAP
    return "%s.hub_%s" % (MAP, re.sub(r"[^a-z0-9]+", "_", hub_name.lower()).strip("_"))


def map_tres(spots):
    """MapData with one MapPoi per hub (the village is always known)."""
    lines = ['[gd_resource type="Resource" script_class="MapData" format=3]', "",
             '[ext_resource type="Script" path="res://resources/map_data.gd" id="1_map"]',
             '[ext_resource type="Script" path="res://resources/map_poi.gd" id="2_poi"]', ""]
    for i, (name, _, _, _, _) in enumerate(HUBS):
        x, _, z = spots[name]
        lines += ['[sub_resource type="Resource" id="Poi_%d"]' % i, 'script = ExtResource("2_poi")',
                  'id = &"%s"' % poi_id(name), "display_name = %s" % q("Goldmeadow Village" if name == "Village" else name),
                  "kind = %d" % POI_KIND.get(name, 1), "position = Vector2(%g, %g)" % (x, z), "hub = %s" % q(name),
                  "always_known = %s" % ("true" if name == "Village" else "false"), ""]
    (x0, z0), (x1, z1) = MAP_BOUNDS
    lines += ["[resource]", 'script = ExtResource("1_map")', 'id = &"%s"' % MAP, "display_name = %s" % q(MAP_NAME),
              "world_min = Vector2(%g, %g)" % (x0, z0), "world_max = Vector2(%g, %g)" % (x1, z1),
              "texture_path = %s" % q(MAP_TEXTURE),
              "minimap_texture_path = %s" % q(MAP_MINIMAP_TEXTURE),
              'pois = Array[ExtResource("2_poi")]([%s])' % ", ".join('SubResource("Poi_%d")' % i for i in range(len(HUBS))), ""]
    return "\n".join(lines)


def objective_props(o):
    kind = o[0]
    if kind == "kill":
        return [("type", "0"), ("species", '&"%s"' % o[1]), ("area_id", '&"%s"' % o[2]), ("count", str(o[3]))]
    if kind == "collect":
        return [("type", "1"), ("species", '&"%s"' % o[2]), ("area_id", '&"%s"' % o[3]),
                ("item_id", '&"%s.%s"' % (MAP, o[1])), ("count", str(o[4])), ("drop_chance", "%g" % o[5])]
    if kind == "catch":
        return [("type", "2"), ("species", '&"%s"' % o[1]), ("area_id", '&"%s"' % o[2]), ("count", str(o[3]))]
    if kind == "visit":
        return [("type", "3"), ("area_id", '&"%s"' % o[1]), ("count", "1")]
    return [("type", "4"), ("npc_id", '&"%s.%s"' % (MAP, o[1])), ("count", "1")]


def quest_tres(quest, tiers):
    qid, title, giver, turn_in, area, lmin, rec, pre, objectives, items, offer, progress, complete = quest
    tokens, xp = rewards(quest, tiers)
    lines = ['[gd_resource type="Resource" script_class="QuestData" format=3]', "",
             '[ext_resource type="Script" path="res://resources/quest_data.gd" id="1_quest"]',
             '[ext_resource type="Script" path="res://resources/objective_data.gd" id="2_obj"]', ""]
    for i, o in enumerate(objectives):
        lines += ['[sub_resource type="Resource" id="Obj_%d"]' % i, 'script = ExtResource("2_obj")']
        lines += ["%s = %s" % kv for kv in objective_props(o)] + [""]
    lines += ["[resource]", 'script = ExtResource("1_quest")',
              'id = &"%s.%s"' % (MAP, qid), 'map_id = &"%s"' % MAP, "title = %s" % q(title),
              'area_id = &"%s"' % area, 'giver_npc_id = &"%s.%s"' % (MAP, giver), 'turn_in_npc_id = &"%s.%s"' % (MAP, turn_in),
              "level_min = %d" % lmin, "recommended_level = %d" % rec,
              "prerequisites = Array[StringName]([%s])" % ", ".join('&"%s.%s"' % (MAP, p) for p in pre),
              'objectives = Array[ExtResource("2_obj")]([%s])' % ", ".join('SubResource("Obj_%d")' % i for i in range(len(objectives))),
              "offer_text = %s" % q(offer), "progress_text = %s" % q(progress), "complete_text = %s" % q(complete),
              "reward_xp = %d" % xp, "reward_tokens = %d" % tokens,
              "reward_items = {%s}" % ", ".join('"%s": %d' % kv for kv in items.items()), ""]
    return "\n".join(lines)


def outputs():
    out = {}
    for item_id, name, desc, col in QUEST_ITEMS:
        out[os.path.join(ROOT, "resources", "items", "%s.%s.tres" % (MAP, item_id))] = item_tres(item_id, name, desc, col)
    spots = hub_spots()
    positions = npc_positions(spots)
    out[os.path.join(ROOT, "resources", "maps", "%s.tres" % MAP)] = map_tres(spots)
    for npc in NPCS:
        out[os.path.join(ROOT, "resources", "npcs", "%s.%s.tres" % (MAP, npc[0]))] = npc_tres(npc, positions[npc[0]])
    tiers = species_tiers()
    for quest in QUESTS:
        out[os.path.join(ROOT, "resources", "quests", "%s.%s.tres" % (MAP, quest[0]))] = quest_tres(quest, tiers)
    return out


def table():
    """The quest table for review: id, giver, area, level, tokens, XP."""
    tiers = species_tiers()
    for quest in QUESTS:
        tokens, xp = rewards(quest, tiers)
        print("%-20s %-14s %-17s Lv %2d/%-2d  %3d tokens  %4d XP" % (quest[0], quest[2], quest[4] or "-", quest[5], quest[6], tokens, xp))


def main():
    if "--table" in sys.argv:
        table()
        return
    files = outputs()
    if "--check" in sys.argv:
        stale = [p for p, text in files.items() if not os.path.exists(p) or open(p).read() != text]
        for p in stale:
            print("stale:", os.path.relpath(p, ROOT))
        sys.exit(1 if stale else 0)
    for path, text in files.items():
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", newline="\n") as fh:
            fh.write(text)
    print("wrote %d files" % len(files))


if __name__ == "__main__":
    main()
