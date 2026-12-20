#!/usr/bin/env python3
"""Writes the Route 1 quest content from the tables below (standard library only):

    resources/items/<map>.<item>.tres     quest items (ItemData kind QUEST)

    python3 tools/generate_quests.py          # write
    python3 tools/generate_quests.py --check  # write nothing; exit 1 if the files on disk differ

Ids carry the map id ("route1.sweet_clover"), so later maps can reuse names.
"""
import os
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


def outputs():
    out = {}
    for item_id, name, desc, col in QUEST_ITEMS:
        out[os.path.join(ROOT, "resources", "items", "%s.%s.tres" % (MAP, item_id))] = item_tres(item_id, name, desc, col)
    return out


def main():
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
