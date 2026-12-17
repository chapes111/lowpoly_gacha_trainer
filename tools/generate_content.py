#!/usr/bin/env python3
"""Regenerates the creature and move .tres files.

Run from the project root:  python3 tools/generate_content.py
You can also just copy any generated .tres and edit it in Godot's inspector.
"""
import os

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

# id, name, tier, element, hp, atk, def, spd, moves, color, catch_rate, wild_weight
CREATURES = [
    # Commons
    ("emberpup", "Emberpup", "common", "fire", 45, 52, 43, 55, ["tackle", "ember"], (0.95, 0.42, 0.2), 0.55, 6.0),
    ("splashling", "Splashling", "common", "water", 50, 48, 50, 45, ["tackle", "water_gun"], (0.3, 0.6, 0.95), 0.55, 10.0),
    ("leafkit", "Leafkit", "common", "grass", 48, 46, 50, 48, ["tackle", "vine_whip"], (0.4, 0.8, 0.35), 0.55, 10.0),
    ("sparkmouse", "Sparkmouse", "common", "electric", 40, 50, 38, 70, ["tackle", "spark"], (0.98, 0.85, 0.25), 0.55, 10.0),
    ("pebblepup", "Pebblepup", "common", "normal", 55, 45, 55, 35, ["tackle", "headbutt"], (0.62, 0.58, 0.52), 0.6, 10.0),
    # Rares
    ("cinderfox", "Cinderfox", "rare", "fire", 60, 72, 55, 78, ["ember", "flame_burst", "shadow_claw"], (0.92, 0.3, 0.12), 0.35, 2.5),
    ("reefclaw", "Reefclaw", "rare", "water", 65, 68, 75, 55, ["water_gun", "aqua_jet", "headbutt"], (0.2, 0.5, 0.85), 0.35, 2.5),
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


def main():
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
        move_list = ", ".join('"%s"' % m for m in moves)
        text = (
            '[gd_resource type="Resource" script_class="CreatureData" load_steps=2 format=3]\n\n'
            '[ext_resource type="Script" path="res://resources/creature_data.gd" id="1_cd"]\n\n'
            "[resource]\n"
            'script = ExtResource("1_cd")\n'
            'id = &"%s"\n'
            'display_name = "%s"\n'
            "tier = %d\n"
            "element = %d\n"
            "base_hp = %d\n"
            "base_attack = %d\n"
            "base_defense = %d\n"
            "base_speed = %d\n"
            "move_ids = PackedStringArray(%s)\n"
            "catch_rate = %g\n"
            "wild_weight = %g\n"
            "in_gacha_pool = true\n"
            "placeholder_color = %s\n"
        ) % (cid, name, TIER[tier], ELEM[elem], hp, atk, df, spd, move_list, catch, wild, color(col))
        write(os.path.join(ROOT, "resources", "creatures", cid + ".tres"), text)

    print("Generated %d moves and %d creatures." % (len(MOVES), len(CREATURES)))


if __name__ == "__main__":
    main()
