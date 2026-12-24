#!/usr/bin/env python3
"""Regenerates the creature, move and role .tres files.

Each creature's model_scene link is read from its existing .tres and kept (models are linked in the editor).

Run from the project root:  python3 tools/generate_content.py
You can also just copy any generated .tres and edit it in Godot's inspector.
"""
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

TIER = {"common": 0, "rare": 1, "epic": 2, "legendary": 3}
ELEM = {"normal": 0, "fire": 1, "water": 2, "grass": 3, "electric": 4, "shadow": 5}

# id, name, element, power, accuracy
MOVES = [
    ("tackle", "Tackle", "normal", 40, 1.0),
    ("headbutt", "Headbutt", "normal", 60, 0.9),
    ("mega_slam", "Mega Slam", "normal", 85, 0.85),
    ("ember", "Ember", "fire", 45, 1.0),
    ("flame_burst", "Flame Burst", "fire", 65, 0.95),
    ("inferno", "Inferno", "fire", 90, 0.8),
    ("water_gun", "Water Gun", "water", 45, 1.0),
    ("aqua_jet", "Aqua Jet", "water", 65, 0.95),
    ("tidal_crash", "Tidal Crash", "water", 90, 0.8),
    ("vine_whip", "Vine Whip", "grass", 45, 1.0),
    ("leaf_blade", "Leaf Blade", "grass", 65, 0.95),
    ("verdant_storm", "Verdant Storm", "grass", 90, 0.8),
    ("spark", "Spark", "electric", 45, 1.0),
    ("volt_dash", "Volt Dash", "electric", 65, 0.95),
    ("thunder_roar", "Thunder Roar", "electric", 90, 0.8),
    ("shadow_claw", "Shadow Claw", "shadow", 55, 0.95),
    ("void_rend", "Void Rend", "shadow", 90, 0.8),
]

KIND = {"damage": 0, "heal": 1, "hot": 2, "taunt": 3, "mitigate": 4, "buff_damage": 5}
TARGET = {"enemy": 0, "ally": 1, "self": 2}
ROLE = {"damage": 0, "tank": 1, "healer": 2}

# Role abilities: id, name, kind, target, magnitude, duration, threat_bonus, cast, cooldown, focus, range (-1 = role's)
ABILITIES = [
    ("taunt", "Taunt", "taunt", "enemy", 0.0, 4.0, 50.0, 0.0, 8.0, 10.0, 15.0),
    ("guard", "Guard", "mitigate", "self", 0.3, 6.0, 0.0, 0.0, 18.0, 15.0, -1.0),
    ("heal", "Heal", "heal", "ally", 0.22, 0.0, 0.0, 1.5, 0.0, 20.0, 18.0),
    ("renew", "Renew", "hot", "ally", 0.2, 9.0, 0.0, 0.0, 0.0, 15.0, 18.0),
    ("burst", "Burst", "buff_damage", "self", 0.3, 8.0, 0.0, 0.0, 30.0, 15.0, -1.0),
]

# id, name, letter, hp, defense, ability damage, basic attack damage, heal, threat, range
ROLES = [
    ("tank", "Tank", "T", 1.35, 1.25, 0.85, 0.85, 1.0, 4.0, 3.5),
    ("healer", "Healer", "H", 1.0, 1.0, 1.0, 1.05, 1.0, 1.0, 18.0),
    ("damage", "Damage", "D", 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 3.5),
]

# id: (role, kit in unlock order (Lv 1, 1, 3, 6, 10, 15), own reach or None for the role's)
KITS = {
    "pebblepup": ("tank", ["tackle", "taunt", "guard", "headbutt"], None),
    "leafkit": ("healer", ["vine_whip", "heal", "renew", "tackle"], None),
    "emberpup": ("damage", ["tackle", "ember", "burst", "flame_burst"], None),
    "sparkmouse": ("damage", ["tackle", "spark", "burst", "volt_dash"], 15.0),
    "splashling": ("damage", ["tackle", "water_gun", "burst", "aqua_jet"], 15.0),
    "reefclaw": ("tank", ["tackle", "taunt", "guard", "water_gun", "aqua_jet"], None),
    "thornstag": ("healer", ["vine_whip", "heal", "renew", "leaf_blade", "headbutt"], None),
    "cinderfox": ("damage", ["ember", "shadow_claw", "burst", "flame_burst", "inferno"], 15.0),
    "voltlynx": ("damage", ["spark", "shadow_claw", "burst", "volt_dash", "thunder_roar"], None),
    "magmadrake": ("tank", ["headbutt", "taunt", "guard", "shadow_claw", "flame_burst", "inferno"], None),
    "tideserpent": ("healer", ["headbutt", "heal", "renew", "aqua_jet", "leaf_blade", "tidal_crash"], None),
    "duskwolf": ("damage", ["shadow_claw", "headbutt", "burst", "volt_dash", "void_rend", "mega_slam"], None),
    "aurelion": ("tank", ["flame_burst", "taunt", "guard", "aqua_jet", "volt_dash", "mega_slam"], None),
    "nyxara": ("healer", ["shadow_claw", "heal", "renew", "mega_slam", "thunder_roar", "void_rend"], None),
    "stormgeist": ("damage", ["spark", "volt_dash", "burst", "mega_slam", "tidal_crash", "thunder_roar"], 15.0),
}

# id, name, tier, element, hp, atk, def, spd, moves, color, catch_rate, wild_weight
# Looks in the world: (model_scale, painted preset). The HP bar height is measured from the models: the species'
# height when fitted to 1.3 m on its longest side (rest pose; Quaternius flyers hover in it), times the scale, plus
# PLATE_MARGIN. Re-measure HEIGHT_AT_FIT if a model changes.
VISUALS = {
    "emberpup": (1.0, "fur"), "leafkit": (0.95, "fur"), "pebblepup": (1.0, "skin"), "sparkmouse": (1.0, "fur"),
    "splashling": (0.9, "scale"), "cinderfox": (1.15, "scale"), "reefclaw": (1.15, "skin"),
    "thornstag": (1.05, "leather"), "voltlynx": (1.2, "fur"), "duskwolf": (1.4, "leather"),
    "magmadrake": (1.5, "scale"), "tideserpent": (1.25, "scale"), "aurelion": (1.6, "fur"),
    "nyxara": (1.4, "crystal"), "stormgeist": (1.4, "crystal"),
}
HEIGHT_AT_FIT = {
    "aurelion": 0.96, "cinderfox": 0.46, "duskwolf": 0.40, "emberpup": 1.11, "leafkit": 1.20, "magmadrake": 0.68,
    "nyxara": 0.73, "pebblepup": 0.46, "reefclaw": 0.47, "sparkmouse": 0.57, "splashling": 1.26, "stormgeist": 0.73,
    "thornstag": 1.14, "tideserpent": 1.12, "voltlynx": 0.64,
}
PLATE_MARGIN = 0.22

CREATURES = [
    # Commons
    ("emberpup", "Emberpup", "common", "fire", 45, 52, 43, 55, ["tackle", "ember"], (0.95, 0.42, 0.2), 0.55, 6.0),
    ("splashling", "Splashling", "common", "water", 50, 48, 50, 45, ["tackle", "water_gun"], (0.3, 0.6, 0.95), 0.55, 10.0),
    ("leafkit", "Leafkit", "common", "grass", 48, 46, 50, 48, ["tackle", "vine_whip"], (0.4, 0.8, 0.35), 0.55, 10.0),
    ("sparkmouse", "Sparkmouse", "common", "electric", 40, 50, 38, 70, ["tackle", "spark"], (0.98, 0.85, 0.25), 0.55, 10.0),
    ("pebblepup", "Pebblepup", "common", "normal", 55, 45, 55, 35, ["tackle", "headbutt"], (0.62, 0.58, 0.52), 0.6, 10.0),
    # Rares
    ("cinderfox", "Cinderfox", "rare", "fire", 60, 72, 55, 78, ["ember", "flame_burst", "shadow_claw"], (0.92, 0.3, 0.12), 0.35, 2.5),
    ("reefclaw", "Reefclaw", "rare", "water", 65, 88, 62, 55, ["water_gun", "aqua_jet", "headbutt"], (0.2, 0.5, 0.85), 0.35, 2.5),
    ("thornstag", "Thornstag", "rare", "grass", 70, 70, 65, 60, ["vine_whip", "leaf_blade", "headbutt"], (0.25, 0.65, 0.3), 0.35, 2.5),
    ("voltlynx", "Voltlynx", "rare", "electric", 58, 74, 52, 88, ["spark", "volt_dash", "shadow_claw"], (0.95, 0.78, 0.1), 0.35, 2.5),
    # Epics (gacha only)
    ("duskwolf", "Duskwolf", "epic", "shadow", 80, 92, 70, 95, ["shadow_claw", "void_rend", "headbutt", "volt_dash"], (0.35, 0.2, 0.55), 0.2, 0.0),
    ("magmadrake", "Magmadrake", "epic", "fire", 90, 95, 85, 70, ["flame_burst", "inferno", "headbutt", "shadow_claw"], (0.85, 0.15, 0.1), 0.2, 0.0),
    ("tideserpent", "Tideserpent", "epic", "water", 95, 85, 88, 75, ["aqua_jet", "tidal_crash", "headbutt", "leaf_blade"], (0.1, 0.4, 0.75), 0.2, 0.0),
    # Legendaries (gacha only)
    ("aurelion", "Aurelion", "legendary", "normal", 110, 115, 105, 100, ["mega_slam", "flame_burst", "aqua_jet", "volt_dash"], (1.0, 0.85, 0.35), 0.08, 0.0),
    ("nyxara", "Nyxara", "legendary", "shadow", 100, 125, 90, 115, ["void_rend", "shadow_claw", "thunder_roar", "mega_slam"], (0.25, 0.1, 0.4), 0.08, 0.0),
    ("stormgeist", "Stormgeist", "legendary", "electric", 95, 120, 95, 125, ["thunder_roar", "volt_dash", "tidal_crash", "mega_slam"], (0.5, 0.8, 1.0), 0.08, 0.0),
]


def color(c):
    return "Color(%g, %g, %g, 1)" % c


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", newline="\n") as f:
        f.write(text)


def model_path(path):
    """The model an existing creature .tres links to, or None."""
    if not os.path.exists(path):
        return None
    with open(path) as f:
        m = re.search(r'type="PackedScene" path="([^"]+)"', f.read())
    return m.group(1) if m else None


def main():
    for aid, name, kind, target, mag, dur, threat, cast, cd, focus, reach in ABILITIES:
        text = (
            '[gd_resource type="Resource" script_class="MoveData" load_steps=2 format=3]\n\n'
            '[ext_resource type="Script" path="res://resources/move_data.gd" id="1_move"]\n\n'
            "[resource]\n"
            'script = ExtResource("1_move")\n'
            'id = &"%s"\n'
            'display_name = "%s"\n'
            "power = 0\n"
            "kind = %d\n"
            "target = %d\n"
            "magnitude = %g\n"
            "duration = %g\n"
            "threat_bonus = %g\n"
            "cooldown = %g\n"
            "focus_cost = %g\n"
            "cast_time = %g\n"
            "ability_range = %g\n"
        ) % (aid, name, KIND[kind], TARGET[target], mag, dur, threat, cd, focus, cast, reach)
        write(os.path.join(ROOT, "resources", "moves", aid + ".tres"), text)

    for rid, name, letter, hp, df, dmg, auto, heal, threat, reach in ROLES:
        text = (
            '[gd_resource type="Resource" script_class="RoleData" load_steps=2 format=3]\n\n'
            '[ext_resource type="Script" path="res://resources/role_data.gd" id="1_role"]\n\n'
            "[resource]\n"
            'script = ExtResource("1_role")\n'
            "role = %d\n"
            'display_name = "%s"\n'
            'letter = "%s"\n'
            "hp_mult = %g\n"
            "defense_mult = %g\n"
            "damage_mult = %g\n"
            "auto_damage_mult = %g\n"
            "heal_mult = %g\n"
            "threat_mult = %g\n"
            "default_range = %g\n"
        ) % (ROLE[rid], name, letter, hp, df, dmg, auto, heal, threat, reach)
        write(os.path.join(ROOT, "resources", "roles", rid + ".tres"), text)

    for mid, name, elem, power, acc in MOVES:
        text = (
            '[gd_resource type="Resource" script_class="MoveData" load_steps=2 format=3]\n\n'
            '[ext_resource type="Script" path="res://resources/move_data.gd" id="1_move"]\n\n'
            "[resource]\n"
            'script = ExtResource("1_move")\n'
            'id = &"%s"\n'
            'display_name = "%s"\n'
            "element = %d\n"
            "power = %d\n"
            "accuracy = %g\n"
        ) % (mid, name, ELEM[elem], power, acc)
        write(os.path.join(ROOT, "resources", "moves", mid + ".tres"), text)

    for cid, name, tier, elem, hp, atk, df, spd, moves, col, catch, wild in CREATURES:
        path = os.path.join(ROOT, "resources", "creatures", cid + ".tres")
        model = model_path(path)
        role, kit, reach = KITS[cid]
        move_list = ", ".join('"%s"' % m for m in moves)
        kit_list = ", ".join('"%s"' % m for m in kit)
        text = (
            '[gd_resource type="Resource" script_class="CreatureData" load_steps=%d format=3]\n\n'
            '[ext_resource type="Script" path="res://resources/creature_data.gd" id="1_cd"]\n%s\n'
            "[resource]\n"
            'script = ExtResource("1_cd")\n%s'
            'id = &"%s"\n'
            'display_name = "%s"\n'
            "tier = %d\n"
            "element = %d\n"
            "role = %d\n"
            "base_hp = %d\n"
            "base_attack = %d\n"
            "base_defense = %d\n"
            "base_speed = %d\n"
            "move_ids = PackedStringArray(%s)\n"
            "kit_ids = PackedStringArray(%s)\n"
            "catch_rate = %g\n%s"
            "wild_weight = %g\n"
            "in_gacha_pool = true\n"
            "placeholder_color = %s\n"
            "model_scale = %g\n"
            "plate_height = %g\n"
            'paint_preset = &"%s"\n'
        ) % (
            3 if model else 2,
            '[ext_resource type="PackedScene" path="%s" id="2_model"]\n' % model if model else "",
            'model_scene = ExtResource("2_model")\n' if model else "",
            cid, name, TIER[tier], ELEM[elem], ROLE[role], hp, atk, df, spd, move_list, kit_list, catch,
            "attack_range = %g\n" % reach if reach else "", wild, color(col),
            VISUALS[cid][0], round(HEIGHT_AT_FIT[cid] * VISUALS[cid][0] + PLATE_MARGIN, 2), VISUALS[cid][1])
        write(path, text)

    print("Generated %d moves, %d roles and %d creatures." % (len(MOVES) + len(ABILITIES), len(ROLES), len(CREATURES)))


if __name__ == "__main__":
    main()
