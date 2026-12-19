#!/usr/bin/env python3
"""Writes the 1024 x 1024 m test terrain (seeded, standard library only).

    python3 tools/generate_heightmap.py            # writes assets/terrain/hills/{heightmap.r16,layers.rgb,tint.rgb,terrain.json}

heightmap.r16: 1024 x 1024 little-endian uint16, one sample per metre, world x/z -512..511.
               metres = value / 65535 * (max_height - min_height) + min_height (both in terrain.json).
layers.rgb:    1024 x 1024 x 3 bytes: grass, dirt, rock weights (sum 255).
tint.rgb:      1024 x 1024 x 3 bytes: sRGB colour the ground is multiplied by (lush valleys, golden hilltops, groves).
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
OUT = os.path.join(ROOT, "assets", "terrain", "hills")
SEED = 4711
SIZE = 1024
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


def mix(a, b, t):
    return [p + (q - p) * t for p, q in zip(a, b)]


def make_groves(h):
    """Clear of the village, the wild zones and the path; broadleaf low, pine high."""
    rng = random.Random(SEED + 1)
    out = []
    for _ in range(20000):
        if len(out) == GROVES:
            break
        x, z, r = rng.uniform(-455, 455), rng.uniform(-455, 455), rng.uniform(16, 36)
        if math.hypot(x, z) < 88 + r or (x > 20 and abs(z) < 24 + r) or (10 < x < 130 and abs(z) < 40 + r):
            continue
        if any(math.hypot(x - a, z - b) < (r + c) * 1.15 for a, b, c, _ in out):
            continue
        y = h[int(z) + HALF][int(x) + HALF]
        out.append([round(x, 1), round(z, 1), round(r, 1), "pine" if y + rng.uniform(-5, 5) > 8 else "broad"])
    return out


def smooth(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3.0 - 2.0 * t)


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


def path_z(x):
    """The dirt path leaves the gate straight, then winds."""
    return smooth(60.0, 150.0, x) * 16.0 * math.sin((x - 60.0) / 60.0)


def main():
    rng = random.Random(SEED)
    layers = [(Noise(rng), w, a) for w, a in OCTAVES]
    cliffs = []
    while len(cliffs) < CLIFFS:
        x, z, ang = rng.uniform(-420, 420), rng.uniform(-420, 420), rng.uniform(0, math.tau)
        if math.hypot(x, z) > 210 and abs(z - path_z(x)) > 70:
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
            row.append(y * smooth(PLATEAU, BLEND, math.hypot(x, z)))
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
            dirt = 0.0
            if x >= PATH_X0 - 2:
                slant = math.hypot(1.0, (path_z(x + 1) - path_z(x - 1)) / 2.0)
                dirt = 1.0 - smooth(PATH_HALF, PATH_HALF + PATH_SOFT, abs(z - path_z(x)) / slant)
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
    with open(os.path.join(OUT, "terrain.json"), "w", newline="\n") as fh:
        json.dump(stats, fh)
        fh.write("\n")
    print({k: v for k, v in stats.items() if k != "groves"}, "groves", len(groves))
    plateau = max(abs(h[j][i]) for j in range(SIZE) for i in range(SIZE)
                  if math.hypot(i - HALF, j - HALF) <= PLATEAU)
    ok = (plateau == 0.0 and -25 < min(flat) <= -12 and 12 <= max(flat) <= 25
          and len(groves) == GROVES and stats["share_under_25_deg"] > 0.9 and stats["slope_max"] > 30)
    print("TARGETS", "OK" if ok else "MISSED", "plateau max |y| =", plateau)
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
