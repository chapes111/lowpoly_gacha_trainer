#!/usr/bin/env python3
"""Writes a map's terrain (seeded, standard library only), from its config in tools/maps/<id>.py.

    python3 tools/generate_heightmap.py [--map route1]   # writes <TERRAIN_DIR>/{heightmap.r16,layers.rgb,tint.rgb,terrain.json}

heightmap.r16: SIZE x SIZE little-endian uint16, one sample per metre, world x/z -SIZE/2..SIZE/2-1.
               metres = value / 65535 * (max_height - min_height) + min_height (both in terrain.json).
layers.rgb:    SIZE x SIZE x 3 bytes: grass, dirt, rock weights (sum 255).
tint.rgb:      SIZE x SIZE x 3 bytes: sRGB colour the ground is multiplied by (lush valleys, golden hilltops, groves).
terrain.json:  heights, statistics and "groves": [x, z, radius, "broad" or "pine"], where WorldScatter puts trees.
Flat at y = 0 within PLATEAU of the village, blended out to BLEND. Exits 1 if a target is missed.
"""
import array
import json
import math
import os
import random
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import maplib  # noqa: E402
from maplib import smooth  # noqa: E402,F401

M = maplib.load()
OUT = os.path.join(ROOT, M.TERRAIN_DIR)
SEED = M.HEIGHT_SEED
SIZE = M.SIZE
HALF = SIZE // 2
PLATEAU, BLEND = M.PLATEAU, M.BLEND
MIN_H, MAX_H = M.MIN_H, M.MAX_H
FLOOR, CEIL = M.FLOOR, M.CEIL
OCTAVES = M.OCTAVES
CLIFFS = M.CLIFFS
GROVES = M.GROVES
TINT_LUSH, TINT_MID, TINT_GOLD = M.TINT_LUSH, M.TINT_MID, M.TINT_GOLD
TINT_SHADE = M.TINT_SHADE
TINT_PLAIN = M.TINT_PLAIN
path_z = M.path_z
SHAPE = getattr(M, "shape", None)
RELIEF = getattr(M, "relief", None)
LAYERS = getattr(M, "ground_layers", None)

def mix(a, b, t):
    return [p + (q - p) * t for p, q in zip(a, b)]


def make_groves(h):
    """Where M.grove_blocked allows (clear of the village and the path); broadleaf low, pine high."""
    rng = random.Random(SEED + 1)
    out = []
    for _ in range(20000):
        if len(out) == GROVES:
            break
        x, z, r = rng.uniform(-M.GROVE_RANGE, M.GROVE_RANGE), rng.uniform(-M.GROVE_RANGE, M.GROVE_RANGE), rng.uniform(16, 36)
        if M.grove_blocked(x, z, r):
            continue
        if any(math.hypot(x - a, z - b) < (r + c) * 1.15 for a, b, c, _ in out):
            continue
        y = h[int(z) + HALF][int(x) + HALF]
        out.append([round(x, 1), round(z, 1), round(r, 1), "pine" if y + rng.uniform(-5, 5) > 8 else "broad"])
    return out


class Noise:
    """2D gradient noise, about -0.7..0.7."""
    def __init__(self, rng):
        self.p = list(range(256))
        rng.shuffle(self.p)
        self.p += self.p
        self.g = [(math.cos(a), math.sin(a)) for a in (rng.uniform(0, math.tau) for _ in range(256))]

    def row(self, y, wavelength):
        p, g = self.p, self.g
        fy = y / wavelength
        iy = math.floor(fy)
        ty = fy - iy
        v = ty * ty * ty * (ty * (ty * 6 - 15) + 10)
        a, b = p[iy & 255], p[(iy + 1) & 255]
        out = []
        for i in range(SIZE):
            fx = (i - HALF) / wavelength
            ix = math.floor(fx)
            tx = fx - ix
            u = tx * tx * tx * (tx * (tx * 6 - 15) + 10)
            x0, x1 = ix & 255, (ix + 1) & 255
            g00, g10, g01, g11 = g[p[x0 + a]], g[p[x1 + a]], g[p[x0 + b]], g[p[x1 + b]]
            n00 = g00[0] * tx + g00[1] * ty
            n10 = g10[0] * (tx - 1) + g10[1] * ty
            n01 = g01[0] * tx + g01[1] * (ty - 1)
            n11 = g11[0] * (tx - 1) + g11[1] * (ty - 1)
            top = n00 + u * (n10 - n00)
            out.append(top + v * (n01 + u * (n11 - n01) - top))
        return out


def main():
    rng = random.Random(SEED)
    layers = [(Noise(rng), w, a) for w, a in OCTAVES]
    cliffs = []
    while len(cliffs) < CLIFFS:
        x, z, ang = rng.uniform(-M.CLIFF_RANGE, M.CLIFF_RANGE), rng.uniform(-M.CLIFF_RANGE, M.CLIFF_RANGE), rng.uniform(0, math.tau)
        if M.cliff_ok(x, z):
            cliffs.append((x, z, math.cos(ang), math.sin(ang)))
    h = []
    for j in range(SIZE):
        z = j - HALF
        rows = [(n.row(z, w), a) for n, w, a in layers]
        row = []
        for i in range(SIZE):
            x = i - HALF
            y = 3.0 + sum(r[i] * a for r, a in rows)
            for cx, cz, dx, dz in cliffs:
                d2 = (x - cx) ** 2 + (z - cz) ** 2
                if d2 < 3600.0:  # an 8 m step across about 12 m, fading out 60 m from its centre
                    side = (x - cx) * dx + (z - cz) * dz
                    y += 8.0 * (smooth(-6.0, 6.0, side) - 0.5) * (1.0 - smooth(20.0, 60.0, math.sqrt(d2)))
            # soft limits
            if y > CEIL - 6.0:
                y = CEIL - 6.0 * math.exp(-(y - CEIL + 6.0) / 6.0)
            elif y < FLOOR + 6.0:
                y = FLOOR + 6.0 * math.exp((y - FLOOR - 6.0) / 6.0)
            if SHAPE is not None:  # the map's own landforms (a basin, a sunken road), before the town plateau
                y = SHAPE(x, z, y)
            y *= smooth(PLATEAU, BLEND, math.hypot(x, z))
            if RELIEF is not None:  # small landforms inside the town (a terrace, a sunken square), after the plateau
                y += RELIEF(x, z)
            row.append(y)
        h.append(row)

    groves = make_groves(h)
    patches = [(Noise(rng), 170.0), (Noise(rng), 48.0)]
    tint = bytearray()
    data = array.array("H")
    q = [[round((y - MIN_H) / (MAX_H - MIN_H) * 65535) for y in row] for row in h]
    rgb = bytearray()
    slopes = []
    for j in range(SIZE):
        z = j - HALF
        up, down = h[max(j - 1, 0)], h[min(j + 1, SIZE - 1)]
        broad, small = [n.row(z, w) for n, w in patches]
        near = [g for g in groves if abs(z - g[1]) < g[2] + 12]
        for i in range(SIZE):
            x = i - HALF
            sx = h[j][min(i + 1, SIZE - 1)] - h[j][max(i - 1, 0)]
            s = math.degrees(math.atan(math.hypot(sx, down[i] - up[i]) / 2.0))
            slopes.append(s)
            rock = smooth(26.0, 34.0, s)
            dirt = M.path_dirt(x, z)
            if LAYERS is not None:  # the map's own ground (a maze's earth banks instead of rock)
                dirt, rock = LAYERS(x, z, dirt, rock)
            r8 = round(rock * (1.0 - dirt) * 255)
            d8 = round(dirt * 255)
            rgb += bytes((255 - r8 - d8, d8, r8))
            t = min(1.0, max(0.0, (h[j][i] + 12.0) / 30.0 + broad[i] * 0.9 + small[i] * 0.35))
            col = mix(TINT_LUSH, TINT_MID, t * 2) if t < 0.5 else mix(TINT_MID, TINT_GOLD, t * 2 - 1)
            shade = 0.0
            for gx, gz, r, _ in near:
                shade = max(shade, 1.0 - smooth(r * 0.6, r + 12.0, math.hypot(x - gx, z - gz)))
            col = [c * (1.0 + (s - 1.0) * shade) for c, s in zip(col, TINT_SHADE)]
            col = mix(col, (TINT_PLAIN,) * 3, (r8 + d8) / 255)
            tint += bytes(round(c * 255) for c in col)
        data.extend(q[j])
    if sys.byteorder == "big":
        data.byteswap()
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(OUT, "heightmap.r16"), "wb") as fh:
        data.tofile(fh)
    with open(os.path.join(OUT, "layers.rgb"), "wb") as fh:
        fh.write(rgb)
    with open(os.path.join(OUT, "tint.rgb"), "wb") as fh:
        fh.write(tint)
    flat = [y for row in h for y in row]
    slopes.sort()
    stats = {
        "seed": SEED, "size": SIZE, "min_height": MIN_H, "max_height": MAX_H,
        "lowest": round(min(flat), 2), "highest": round(max(flat), 2),
        "slope_p50": round(slopes[len(slopes) // 2], 1), "slope_p90": round(slopes[int(len(slopes) * 0.9)], 1),
        "slope_p99": round(slopes[int(len(slopes) * 0.99)], 1), "slope_max": round(slopes[-1], 1),
        "share_under_25_deg": round(sum(s < 25 for s in slopes) / len(slopes), 4),
        "groves": groves,
    }
    stats.update(getattr(M, "terrain_extra", dict)())
    with open(os.path.join(OUT, "terrain.json"), "w", newline="\n") as fh:
        json.dump(stats, fh)
        fh.write("\n")
    print({k: v for k, v in stats.items() if isinstance(v, (int, float))}, "groves", len(groves))
    plateau = max(abs(h[j][i] - (RELIEF(i - HALF, j - HALF) if RELIEF is not None else 0.0))  # flat but for the relief
                  for j in range(SIZE) for i in range(SIZE) if math.hypot(i - HALF, j - HALF) <= PLATEAU)
    (lo0, lo1), (hi0, hi1) = M.HEIGHT_TARGETS
    ok = (plateau == 0.0 and lo0 < min(flat) <= lo1 and hi0 <= max(flat) <= hi1
          and len(groves) == GROVES and stats["share_under_25_deg"] > 0.9 and stats["slope_max"] > 30)
    print("TARGETS", "OK" if ok else "MISSED", "plateau max |y| =", plateau)
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
