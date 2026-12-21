#!/usr/bin/env python3
"""Bakes the top-down map texture of Route 1 from the terrain data (standard library only).

    python3 tools/bake_map.py           # writes assets/map/route1.png (1024 x 1024) and assets/map/route1.json
    python3 tools/bake_map.py --check   # write nothing; exit 1 if the PNG is missing or the terrain changed since

Rerun it whenever tools/generate_heightmap.py or the village layout changes. It reads
assets/terrain/hills/{heightmap.r16,layers.rgb,terrain.json}: one texel per metre, world x/z -512..511,
so texel (i, j) is world (x = i - 512, z = j - 512) and the image top is north (-Z).

The look is a painted fantasy map: soft relief lit from the north-west, muted grass/dirt/rock from the
layer weights (blurred, so no texel noise survives), lush valleys and golden hilltops, darker groves,
the path as a warm line with a thin edge, the village in pale stone, faint contours every CONTOUR m and
a parchment vignette. Names and icons are drawn by the game, not baked. Water is drawn where a map's
heights dip below WATER_LEVEL (Route 1 has none).
"""
import array
import hashlib
import json
import math
import os
import struct
import sys
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "assets", "terrain", "hills")
OUT_DIR = os.path.join(ROOT, "assets", "map")
MAP_ID = "route1"
SIZE = 1024
HALF = SIZE // 2
SOURCES = ["heightmap.r16", "layers.rgb", "terrain.json"]

# Palette (linear 0-1 sRGB values, soft and slightly desaturated)
GRASS_LOW = (0.47, 0.62, 0.38)
GRASS_MID = (0.60, 0.68, 0.40)
GRASS_HIGH = (0.76, 0.72, 0.46)
DIRT = (0.74, 0.60, 0.40)
ROCK = (0.62, 0.59, 0.54)
GROVE_BROAD = (0.33, 0.48, 0.28)
GROVE_PINE = (0.26, 0.40, 0.29)
PATH = (0.82, 0.66, 0.42)
PATH_EDGE = (0.45, 0.34, 0.22)
STONE = (0.80, 0.77, 0.70)
ROOF = (0.56, 0.38, 0.28)
WATER = (0.42, 0.62, 0.72)
PARCHMENT = (0.85, 0.77, 0.58)
WATER_LEVEL = -100.0  # no water on Route 1

LIGHT = (-0.55, 0.62, -0.55)  # from the north-west (x-, z-), normalised below
RELIEF = 2.6                 # height exaggeration for the shading
SHADE_STRENGTH = 0.55
SHADE_MIN, SHADE_MAX = 0.72, 1.18  # keeps the cliffs from turning into black streaks
CONTOUR = 8.0
CONTOUR_OFFSET = 4.0         # flat ground at 0 m sits mid-band, so the village plateau has no lines
CONTOUR_DARK = 0.07
VIGNETTE = 30                # texels of parchment fade at the edge
BLUR = 2                     # box blur radius (texels) for heights and layer weights

# Village (world x, z, width x, depth z), from tools/generate_world.py
PLAZA = (0.0, 4.0, 40.0, 32.0)
BUILDINGS = [(-10.0, -12.0, 10.0, 14.0), (7.0, -17.0, 6.0, 6.0), (17.0, -13.0, 5.0, 6.0),
             (-22.0, 9.0, 6.0, 5.0), (-20.0, 18.0, 5.0, 5.0), (11.0, -3.0, 5.0, 5.0)]


def source_hash():
    h = hashlib.sha1()
    for name in SOURCES:
        with open(os.path.join(SRC, name), "rb") as fh:
            h.update(fh.read())
    with open(os.path.abspath(__file__), "rb") as fh:
        h.update(fh.read())
    return h.hexdigest()


def box_blur(data, radius):
    """Separable box blur of a SIZE x SIZE float list (clamped edges)."""
    n = SIZE
    win = 2 * radius + 1
    tmp = [0.0] * (n * n)
    for j in range(n):
        row = data[j * n:(j + 1) * n]
        acc = row[0] * (radius + 1) + sum(row[1:radius + 1])
        base = j * n
        for i in range(n):
            tmp[base + i] = acc / win
            acc += row[min(i + radius + 1, n - 1)] - row[max(i - radius, 0)]
    out = [0.0] * (n * n)
    for i in range(n):
        col = tmp[i::n]
        acc = col[0] * (radius + 1) + sum(col[1:radius + 1])
        for j in range(n):
            out[j * n + i] = acc / win
            acc += col[min(j + radius + 1, n - 1)] - col[max(j - radius, 0)]
    return out


def mix(a, b, t):
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t)


def smooth(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3.0 - 2.0 * t)


def write_png(path, width, height, rgb):
    raw = bytearray()
    stride = width * 3
    for y in range(height):
        raw.append(0)
        raw += rgb[y * stride:(y + 1) * stride]

    def chunk(kind, body):
        c = struct.pack(">I", len(body)) + kind + body
        return c + struct.pack(">I", zlib.crc32(kind + body) & 0xFFFFFFFF)

    with open(path, "wb") as fh:
        fh.write(b"\x89PNG\r\n\x1a\n")
        fh.write(chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)))
        fh.write(chunk(b"IDAT", zlib.compress(bytes(raw), 9)))
        fh.write(chunk(b"IEND", b""))


def bake():
    meta = json.load(open(os.path.join(SRC, "terrain.json")))
    lo, hi = meta["min_height"], meta["max_height"]
    raw = array.array("H")
    with open(os.path.join(SRC, "heightmap.r16"), "rb") as fh:
        raw.fromfile(fh, SIZE * SIZE)
    if sys.byteorder == "big":
        raw.byteswap()
    heights = [lo + v / 65535.0 * (hi - lo) for v in raw]
    layers = open(os.path.join(SRC, "layers.rgb"), "rb").read()
    dirt = box_blur([layers[k * 3 + 1] / 255.0 for k in range(SIZE * SIZE)], BLUR)
    rock = box_blur([layers[k * 3 + 2] / 255.0 for k in range(SIZE * SIZE)], BLUR + 1)
    path_wide = box_blur(dirt, 2)
    soft = box_blur(heights, BLUR)

    groves = meta.get("groves", [])
    grove_rows = [[] for _ in range(SIZE)]
    for gx, gz, r, kind in groves:
        for j in range(max(0, int(gz - r - 8) + HALF), min(SIZE, int(gz + r + 8) + HALF + 1)):
            grove_rows[j].append((gx, gz, r, kind))

    ll = math.sqrt(sum(c * c for c in LIGHT))
    lx, ly, lz = (c / ll for c in LIGHT)
    span = max(1.0, meta.get("highest", 20.0) - meta.get("lowest", -20.0))
    low = meta.get("lowest", -16.0)
    rgb = bytearray(SIZE * SIZE * 3)
    for j in range(SIZE):
        z = j - HALF
        up = max(j - 1, 0) * SIZE
        down = min(j + 1, SIZE - 1) * SIZE
        base = j * SIZE
        near = grove_rows[j]
        for i in range(SIZE):
            x = i - HALF
            k = base + i
            h = soft[k]
            # relief: normal from the blurred heights
            dx = (soft[base + min(i + 1, SIZE - 1)] - soft[base + max(i - 1, 0)]) * 0.5 * RELIEF
            dz = (soft[down + i] - soft[up + i]) * 0.5 * RELIEF
            nl = math.sqrt(dx * dx + 1.0 + dz * dz)
            lit = (-dx * lx + ly - dz * lz) / nl
            flat_lit = ly
            shade = min(SHADE_MAX, max(SHADE_MIN, 1.0 + (lit - flat_lit) * SHADE_STRENGTH * 1.6))
            # ground colour: valleys lush, hilltops golden
            t = min(1.0, max(0.0, (h - low) / span))
            col = mix(GRASS_LOW, GRASS_MID, t * 2.0) if t < 0.5 else mix(GRASS_MID, GRASS_HIGH, t * 2.0 - 1.0)
            col = mix(col, ROCK, min(1.0, rock[k] * 1.3))
            g = 0.0
            pine = False
            for gx, gz, r, kind in near:
                d = math.hypot(x - gx, z - gz)
                w = 1.0 - smooth(r * 0.55, r + 6.0, d)
                if w > g:
                    g, pine = w, kind == "pine"
            if g > 0.0:
                col = mix(col, GROVE_PINE if pine else GROVE_BROAD, g * 0.85)
            d = dirt[k]
            if path_wide[k] > 0.08:
                edge = smooth(0.08, 0.22, path_wide[k]) * (1.0 - smooth(0.25, 0.45, d))
                col = mix(col, PATH_EDGE, edge * 0.55)
            col = mix(col, PATH, smooth(0.2, 0.55, d))
            if h < WATER_LEVEL:
                col = mix(col, WATER, 0.9)
                shade = 1.0
            # contours
            band = math.floor((h + CONTOUR_OFFSET) / CONTOUR)
            if band != math.floor((soft[base + min(i + 1, SIZE - 1)] + CONTOUR_OFFSET) / CONTOUR) or \
                    band != math.floor((soft[down + i] + CONTOUR_OFFSET) / CONTOUR):
                shade *= 1.0 - CONTOUR_DARK
            r_, g_, b_ = (c * shade for c in col)
            # village
            px, pz, pw, pd = PLAZA
            if abs(x - px) <= pw / 2 and abs(z - pz) <= pd / 2:
                r_, g_, b_ = STONE
            for bx, bz, bw, bd in BUILDINGS:
                if abs(x - bx) <= bw / 2 and abs(z - bz) <= bd / 2:
                    r_, g_, b_ = ROOF
            # parchment edge and a warm wash
            e = min(i, j, SIZE - 1 - i, SIZE - 1 - j)
            v = 0.18 + 0.82 * smooth(0.0, VIGNETTE, e)
            r_, g_, b_ = mix(PARCHMENT, (r_, g_, b_), v)
            r_, g_, b_ = mix((r_, g_, b_), PARCHMENT, 0.10)
            o = k * 3
            rgb[o] = max(0, min(255, round(r_ * 255)))
            rgb[o + 1] = max(0, min(255, round(g_ * 255)))
            rgb[o + 2] = max(0, min(255, round(b_ * 255)))
    return rgb


def main():
    png = os.path.join(OUT_DIR, MAP_ID + ".png")
    info_path = os.path.join(OUT_DIR, MAP_ID + ".json")
    digest = source_hash()
    if "--check" in sys.argv:
        try:
            info = json.load(open(info_path))
        except (OSError, ValueError):
            info = {}
        stale = not os.path.exists(png) or info.get("source_hash") != digest
        print("stale: %s" % os.path.relpath(png, ROOT) if stale else "map texture up to date")
        sys.exit(1 if stale else 0)
    rgb = bake()
    os.makedirs(OUT_DIR, exist_ok=True)
    write_png(png, SIZE, SIZE, rgb)
    info = {"map": MAP_ID, "size": SIZE, "world_min": [-HALF, -HALF], "world_max": [HALF, HALF],
            "source_hash": digest}
    with open(info_path, "w", newline="\n") as fh:
        json.dump(info, fh, indent=1)
        fh.write("\n")
    print("wrote %s (%d KB)" % (os.path.relpath(png, ROOT), os.path.getsize(png) // 1024))


if __name__ == "__main__":
    main()
