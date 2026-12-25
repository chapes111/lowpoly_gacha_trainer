#!/usr/bin/env python3
"""Writes a map's quest content and its MapData from its config, tools/maps/<id>.py (standard library only):

    resources/items/<map>.<item>.tres     quest items (ItemData kind QUEST)
    resources/npcs/<map>.<npc>.tres       quest givers (NpcData), placed at their hub
    resources/quests/<map>.<quest>.tres   quests (QuestData with ObjectiveData)
    resources/maps/<map>.tres             the map (MapData): bounds, scene, terrain, safe zones, scatter rules,
                                          textures and the hubs as points of interest

    python3 tools/generate_quests.py [--map route1]          # write; then tools/generate_world.py places the givers
    python3 tools/generate_quests.py [--map route1] --check  # write nothing; exit 1 if the files on disk differ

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

# Terrain3D collision radius around the camera for maps that don't set TERRAIN_COLLISION_RADIUS (resources/map_data.gd).
DEFAULT_COLLISION_RADIUS = 192

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import maplib  # noqa: E402

M = maplib.load()
MAP = M.ID
KIND_QUEST = 3  # ItemData.Kind.QUEST
QUEST_ITEMS, NPCS, HUBS, QUESTS = M.QUEST_ITEMS, M.NPCS, M.HUBS, M.QUESTS
HUB_SEARCH, HUB_CAMP_CLEAR, HUB_PATH_CLEAR = M.HUB_SEARCH, M.HUB_CAMP_CLEAR, M.HUB_PATH_CLEAR
HUB_BESIDE_PATH, HUB_MAP_EDGE = M.HUB_BESIDE_PATH, M.HUB_MAP_EDGE


# --- Reward formulas (Economy / Leveling) --------------------------------------------------------------------------

WIN_BASE, WIN_PER_LEVEL, WIN_VARIANCE = 8.0, 1.25, 4
WIN_TIER_MULT = {0: 1.0, 1: 1.25, 2: 1.6, 3: 2.0}
XP_PER_LEVEL, XP_TIER_MULT = 3.5, {0: 1.0, 1: 1.5, 2: 2.2, 3: 3.0}
QUEST_TOKEN_SHARE, QUEST_XP_KILLS, CATCH_KILLS, TRAVEL_KILLS = 0.25, 1, 2.0, 2.0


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
    """Every spawn camp of this map (Route 1's area files are unprefixed, every other map's start with "<map>.")."""
    pts = []
    for path in glob.glob(os.path.join(ROOT, "resources", "areas", "*.tres")):
        stem = os.path.basename(path)[:-len(".tres")]
        if (stem.split(".")[0] if "." in stem else "route1") != MAP:
            continue
        for m in re.finditer(r"^position = Vector3\(([-\d.e]+), [-\d.e]+, ([-\d.e]+)\)", open(path).read(), re.M):
            pts.append((float(m.group(1)), float(m.group(2))))
    return pts


def hub_spots():
    """{hub name: (x, y, z)}: each hub's centre on flat, clear ground."""
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from worldkit import ground  # noqa: E402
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
                off = M.path_distance(x, z)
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
    from worldkit import ground  # noqa: E402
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
        "skin_tone = %s" % color(maplib.skin_tone(npc_id)),
        "",
    ])


MAP_KIND = {"route": 0, "town": 1, "dungeon": 2}  # MapData.Kind


def poi_id(hub_name):
    if hub_name in M.POI_IDS:
        return "%s.%s" % (MAP, M.POI_IDS[hub_name])
    return "%s.hub_%s" % (MAP, re.sub(r"[^a-z0-9]+", "_", hub_name.lower()).strip("_"))


def gate_subs():
    """GateData sub-resources: the trigger on the ground, the arrival point beside the road."""
    from worldkit import ground  # noqa: E402
    lines = []
    for i, (gid, name, (x, z), radius, _, tmap, tgate, (ax, az), ayaw, unlock, closed) in enumerate(M.GATES):
        lines += ['[sub_resource type="Resource" id="Gate_%d"]' % i, 'script = ExtResource("3_gate")',
                  'id = &"%s.%s"' % (MAP, gid), "display_name = %s" % q(name),
                  "position = Vector3(%g, %g, %g)" % (x, ground(x, z), z), "radius = %g" % radius,
                  'target_map = &"%s"' % tmap, 'target_gate = &"%s.%s"' % (tmap, tgate),
                  "arrival_position = Vector3(%g, %g, %g)" % (ax, round(ground(ax, az) + 0.5, 3), az),
                  "arrival_yaw = %g" % round(math.radians(ayaw), 6),
                  'unlock_quest = &"%s"' % ("%s.%s" % (MAP, unlock) if unlock else ""), "closed_text = %s" % q(closed), ""]
    return lines


PLACES = getattr(M, "PLACES", [])  # named places without camps: (name, x, z, radius)


def packed4(rows):
    return "PackedVector4Array(%s)" % ", ".join("%g, %g, %g, %g" % r for r in rows)


def map_tres(spots):
    """MapData: bounds, places (one MapPoi per hub; the village is always known), scene, terrain and rules."""
    lines = ['[gd_resource type="Resource" script_class="MapData" format=3]', "",
             '[ext_resource type="Script" path="res://resources/map_data.gd" id="1_map"]',
             '[ext_resource type="Script" path="res://resources/map_poi.gd" id="2_poi"]',
             '[ext_resource type="Script" path="res://resources/gate_data.gd" id="3_gate"]', ""]
    pois = []
    for name, _, _, _, _ in HUBS:
        x, _, z = spots[name]
        pois.append((poi_id(name), M.TOWN_NAME if name == "Village" else name, M.POI_KIND.get(name, 1), x, z, name,
                     name == "Village"))
    for gid, name, (x, z), *_ in M.GATES:  # every gate is a place on the map (Route 1's east gate is already a hub)
        if not any(p[0] == "%s.%s" % (MAP, gid) for p in pois):
            pois.append(("%s.%s" % (MAP, gid), name, 2, x, z, "", False))
    for i, (pid, name, kind, x, z, hub, known) in enumerate(pois):
        lines += ['[sub_resource type="Resource" id="Poi_%d"]' % i, 'script = ExtResource("2_poi")',
                  'id = &"%s"' % pid, "display_name = %s" % q(name), "kind = %d" % kind,
                  "position = Vector2(%g, %g)" % (x, z), "hub = %s" % q(hub), "always_known = %s" % ("true" if known else "false"), ""]
    lines += gate_subs()
    half = M.SIZE // 2  # the baked textures cover the whole heightmap (tools/bake_map.py)
    circles = ", ".join("%g, %g, %g" % c for c in M.SCATTER_CLEAR_CIRCLES)
    extra = []  # only for maps that set them
    if hasattr(M, "LEVEL_BAND"):
        extra.append("band = Vector2i(%d, %d)" % M.LEVEL_BAND)
    if hasattr(M, "MAP_VIEW"):
        x0, z0, x1, z1 = M.MAP_VIEW
        extra.append("view = Rect2(%g, %g, %g, %g)" % (x0, z0, x1 - x0, z1 - z0))
    lines += ["[resource]", 'script = ExtResource("1_map")', 'id = &"%s"' % MAP, "display_name = %s" % q(M.NAME),
              "kind = %d" % MAP_KIND[M.KIND], "town_name = %s" % q(M.TOWN_NAME),
              "world_min = Vector2(%g, %g)" % (-half, -half), "world_max = Vector2(%g, %g)" % (half, half),
              "scene_path = %s" % q(M.SCENE), "terrain_dir = %s" % q("res://" + M.TERRAIN_DIR),
              "ground_scene = %s" % q(M.GROUND_SCENE), "spawn = Vector3(%g, %g, %g)" % M.SPAWN,
              "safe_zones = %s" % packed4(M.SAFE_ZONES),
              "scatter_half = %g" % M.SCATTER_HALF, "scatter_clear_circles = PackedVector3Array(%s)" % circles,
              "scatter_clear_boxes = %s" % packed4(M.SCATTER_CLEAR_BOXES),
              "place_circles = PackedVector3Array(%s)" % ", ".join("%g, %g, %g" % (x, z, r) for _, x, z, r in PLACES),
              "place_names = PackedStringArray(%s)" % ", ".join(q(n) for n, _, _, _ in PLACES),
              *extra,
              "terrain_collision_radius = %d" % getattr(M, "TERRAIN_COLLISION_RADIUS", DEFAULT_COLLISION_RADIUS),
              "texture_path = %s" % q("res://assets/map/%s.webp" % MAP),
              "minimap_texture_path = %s" % q("res://assets/map/%s_minimap.webp" % MAP),
              'pois = Array[ExtResource("2_poi")]([%s])' % ", ".join('SubResource("Poi_%d")' % i for i in range(len(pois))),
              'gates = Array[ExtResource("3_gate")]([%s])' % ", ".join('SubResource("Gate_%d")' % i for i in range(len(M.GATES))), ""]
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
              "prerequisites = Array[StringName]([%s])" % ", ".join('&"%s"' % (p if "." in p else "%s.%s" % (MAP, p)) for p in pre),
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
