#!/usr/bin/env python3
"""Clipped-colour check for the painted look, from world_bench's look-fix shots.

    godot res://tests/world_bench.tscn -- only=lookfix shots=DIR
    python3 tools/look_check.py DIR [--limit 5]

For every <shot>_desktop.png with a <shot>_bg_desktop.png (the same frame with the model drawn as a shadow only),
the pixels that differ are the model's. Prints, per shot, the share of the model's pixels with a colour channel at
255 and exits 1 if any is over --limit percent (default 5). Needs numpy and Pillow.
"""
import glob
import os
import sys

import numpy as np
from PIL import Image

DIFF = 14       # a channel differs by more than this: the pixel is the model's
CLIPPED = 255


def check(shot_path, bg_path):
    a = np.asarray(Image.open(shot_path).convert("RGB")).astype(np.int16)
    b = np.asarray(Image.open(bg_path).convert("RGB")).astype(np.int16)
    model = np.abs(a - b).max(axis=2) > DIFF
    n = int(model.sum())
    if n == 0:
        return 0, 0.0
    clipped = (a[model] >= CLIPPED).any(axis=1).sum()
    return n, 100.0 * clipped / n


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    limit = 5.0
    if "--limit" in sys.argv:
        limit = float(sys.argv[sys.argv.index("--limit") + 1])
        args = [a for a in args if a != sys.argv[sys.argv.index("--limit") + 1]]
    if not args:
        print(__doc__)
        return 2
    bad = 0
    for bg in sorted(glob.glob(os.path.join(args[0], "*_bg_desktop.png"))):
        shot = bg.replace("_bg_desktop.png", "_desktop.png")
        if not os.path.exists(shot):
            continue
        n, pct = check(shot, bg)
        over = pct > limit
        bad += over
        print("%-34s %7d px  %5.1f%% clipped%s" % (os.path.basename(shot)[:-12], n, pct, "  OVER" if over else ""))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
