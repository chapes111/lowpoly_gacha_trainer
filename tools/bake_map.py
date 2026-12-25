#!/usr/bin/env python3
"""Bakes Route 1's two map textures (needs numpy and Pillow: pip3 install numpy pillow).

    python3 tools/bake_map.py                    # the world map: assets/map/route1.webp (2048 x 2048) and route1.json
    python3 tools/bake_map.py --render ORTHO.png # also the minimap, assets/map/route1_minimap.webp, from a render
    python3 tools/bake_map.py --check            # write nothing; exit 1 if a texture is missing or the terrain changed
    python3 tools/bake_map.py --out DIR          # write somewhere else (to compare)

The render comes from the game: godot --resolution 512x512 res://tests/world_bench.tscn -- only=ortho shots=DIR
writes DIR/ortho.png. Rerun both after the ground, the scatter or the village changes.

Rerun it whenever tools/generate_heightmap.py or the village layout changes. It reads
assets/terrain/hills/{heightmap.r16,layers.rgb,terrain.json}: one sample per metre, world x/z -512..511.
The PNG has SCALE texels per metre, so texel (i, j) is world (x = i / SCALE - 512, z = j / SCALE - 512) and the
image top is north (-Z).

The painted look: crisp relief lit from the north-west, saturated grass from lush valleys to golden hilltops, grey
rock on steep ground, inked ridgelines, small hand-drawn hill glyphs on the summits and tree glyphs in the groves,
the path as an inked dirt road, the village as little houses, faint contours and a parchment edge with a double
border. Names, icons, the compass rose and the title cartouche are drawn by the game, not baked, so the texture is
reused by the minimap and stays right as areas change.

The minimap (--render) is the orthographic top-down render of the real world, a little brighter and more
saturated, with the relief, contours, parchment edge and border added. Both are written as lossless WebP masters;
Godot's import makes the one lossy copy that ships (route1.webp.import quality 0.9, so the inks stay crisp;
route1_minimap.webp.import 0.85).
"""
import hashlib
import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import maplib  # noqa: E402

M = maplib.load()
SRC = os.path.join(ROOT, M.TERRAIN_DIR)
OUT_DIR = os.path.join(ROOT, "assets", "map")
MAP_ID = M.ID
SIZE = M.SIZE        # metres across (= samples in the heightmap)
HALF = SIZE // 2
SCALE = getattr(M, "MAP_SCALE", 2)  # texels per metre
N = SIZE * SCALE
SOURCES = ["heightmap.r16", "layers.rgb", "terrain.json"]
SEED = 1024

# Palette (sRGB 0-1)
VALLEY = (0.30, 0.55, 0.24)
MEADOW = (0.50, 0.66, 0.27)
UPLAND = (0.72, 0.70, 0.33)
HILLTOP = (0.86, 0.72, 0.38)
ROCK = (0.60, 0.56, 0.50)
PATH = (0.86, 0.70, 0.45)
INK = (0.24, 0.16, 0.09)
STONE = (0.83, 0.79, 0.70)
WALL = (0.90, 0.85, 0.72)
ROOFS = [(0.62, 0.30, 0.22), (0.36, 0.44, 0.62), (0.74, 0.60, 0.34)]
CANOPY_BROAD = [(0.24, 0.48, 0.20), (0.30, 0.54, 0.22), (0.20, 0.42, 0.18)]
CANOPY_PINE = [(0.14, 0.36, 0.22), (0.18, 0.40, 0.24)]
PARCHMENT = (0.88, 0.79, 0.60)
PARCHMENT_DARK = (0.62, 0.48, 0.30)

LIGHT = (-1.0, -1.0, 1.15)  # x (east), z (south), up: from the north-west
RELIEF = 3.0
CONTOUR = 8.0
CONTOUR_OFFSET = 4.0        # flat ground at 0 m sits mid-band, so the village plateau has no lines
RENDER_SATURATION = 1.3     # the render's colour lift (minimap)
RENDER_BRIGHTNESS = 1.04
EDGE = 44                   # texels of parchment fade at the edge
BORDER = (16, 22)           # inset of the outer and inner border lines (texels)

# The town (world x, z, width x, depth z, roof), from the map's config
PLAZA, FOUNTAIN, BUILDINGS, WINDMILL = M.PLAZA, M.FOUNTAIN, M.BUILDINGS, M.WINDMILL


# --- Sources and helpers --------------------------------------------------------------------------------------------

def source_hash():
    h = hashlib.sha1()
    for name in SOURCES:
        with open(os.path.join(SRC, name), "rb") as fh:
            h.update(fh.read())
    with open(os.path.abspath(__file__), "rb") as fh:
        h.update(fh.read())
    with open(os.path.abspath(M.__file__), "rb") as fh:  # the map's config (the town layout)
        h.update(fh.read())
    return h.hexdigest()


def load_sources():
    meta = json.load(open(os.path.join(SRC, "terrain.json")))
    raw = np.fromfile(os.path.join(SRC, "heightmap.r16"), dtype="<u2").reshape(SIZE, SIZE).astype(np.float32)
    heights = meta["min_height"] + raw / 65535.0 * (meta["max_height"] - meta["min_height"])
    layers = np.fromfile(os.path.join(SRC, "layers.rgb"), dtype=np.uint8).reshape(SIZE, SIZE, 3).astype(np.float32) / 255.0
    return meta, heights, layers


def blur(a, sigma):
    """Separable Gaussian blur with clamped edges."""
    if sigma <= 0.0:
        return a
    r = max(1, int(math.ceil(sigma * 3.0)))
    k = np.exp(-0.5 * (np.arange(-r, r + 1) / sigma) ** 2)
    k /= k.sum()
    for axis in (0, 1):
        p = np.pad(a, [(r, r) if ax == axis else (0, 0) for ax in range(a.ndim)], mode="edge")
        out = np.zeros_like(a)
        n = a.shape[axis]
        for t, w in enumerate(k):
            out += w * np.take(p, np.arange(t, t + n), axis=axis)
        a = out
    return a


def upsample(a):
    """Bilinear resample of a SIZE x SIZE (x C) grid to N x N, texel centres aligned to the world metres."""
    c = (np.arange(N) + 0.5) / SCALE - 0.5
    i0 = np.clip(np.floor(c).astype(int), 0, SIZE - 1)
    i1 = np.clip(i0 + 1, 0, SIZE - 1)
    f = np.clip(c - np.floor(c), 0.0, 1.0).astype(np.float32)
    if a.ndim == 3:
        rows = a[i0] * (1 - f)[:, None, None] + a[i1] * f[:, None, None]
        return rows[:, i0] * (1 - f)[None, :, None] + rows[:, i1] * f[None, :, None]
    rows = a[i0] * (1 - f)[:, None] + a[i1] * f[:, None]
    return rows[:, i0] * (1 - f)[None, :] + rows[:, i1] * f[None, :]


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def mix(a, b, t):
    """a, b: (..., 3) arrays or 3-tuples; t: a weight per texel or a scalar."""
    a = np.asarray(a, dtype=np.float32)
    b = np.asarray(b, dtype=np.float32)
    t = np.asarray(t, dtype=np.float32)
    if t.ndim:
        t = t[..., None]
    return a + (b - a) * t


def tex(x, z):
    """World x/z (metres) to texel coordinates."""
    return ((x + HALF) * SCALE, (z + HALF) * SCALE)


def hillshade(h, spacing):
    """Lambert light from LIGHT minus flat ground: 0 on the flat, + facing the light, - away."""
    gz, gx = np.gradient(h * RELIEF, spacing)
    lx, lz, ly = LIGHT
    ll = math.sqrt(lx * lx + ly * ly + lz * lz)
    n = np.sqrt(gx * gx + gz * gz + 1.0)
    # surface normal (-gx, 1, -gz) / n; light direction points from the ground to the light: (-lx, ly, -lz)
    lit = (gx * lx + gz * lz + ly) / (n * ll)
    return lit - ly / ll


def contour_alpha(h, spacing):
    """Anti-aliased contour lines every CONTOUR m: alpha 0-1."""
    gz, gx = np.gradient(h, spacing)
    grad = np.sqrt(gx * gx + gz * gz) + 1e-4       # metres of height per metre
    c = (h + CONTOUR_OFFSET) / CONTOUR
    dist_m = np.abs(c - np.round(c)) * CONTOUR      # height distance to the nearest line
    dist_px = dist_m / grad * SCALE                  # in texels
    return np.clip(1.0 - dist_px / 0.9, 0.0, 1.0) * smooth(0.02, 0.12, grad)


def parchment_grain(rng):
    """Soft paper mottling (multiplier around 1)."""
    low = Image.fromarray((rng.random((24, 24)) * 255).astype(np.uint8)).resize((N, N), Image.BICUBIC)
    mid = Image.fromarray((rng.random((96, 96)) * 255).astype(np.uint8)).resize((N, N), Image.BICUBIC)
    g = (np.asarray(low, np.float32) / 255.0 - 0.5) * 0.07 + (np.asarray(mid, np.float32) / 255.0 - 0.5) * 0.04
    g += (rng.random((N, N)).astype(np.float32) - 0.5) * 0.025
    return 1.0 + g


def frame(rgb, rng):
    """Parchment wash, mottling, the faded edge and the double ink border."""
    rgb = mix(rgb, PARCHMENT, 0.12)
    rgb = rgb * parchment_grain(rng)[..., None]
    i = np.arange(N, dtype=np.float32)
    e = np.minimum.outer(np.minimum(i, N - 1 - i), np.minimum(i, N - 1 - i))
    fade = smooth(0.0, EDGE, e)
    edge_col = mix(PARCHMENT_DARK, PARCHMENT, smooth(0.0, 10.0, e))
    rgb = mix(edge_col, rgb, 0.12 + 0.88 * fade)
    for inset, width, alpha in ((BORDER[0], 2.2, 0.85), (BORDER[1], 1.0, 0.6)):
        a = np.clip(1.0 - np.abs(e - inset) / (width * 0.5), 0.0, 1.0) * alpha
        rgb = mix(rgb, INK, a)
    return rgb


# --- Painted map ----------------------------------------------------------------------------------------------------

def ridge_alpha(h):
    """Inked crests: texels that are a height maximum across the ridge, on convex, prominent ground."""
    gz, gx = np.gradient(h)
    gzz, gzx = np.gradient(gz)
    _, gxx = np.gradient(gx)
    gxz = gzx
    # most negative eigenvalue of the Hessian and its direction (across the crest)
    tr = gxx + gzz
    det = gxx * gzz - gxz * gxz
    disc = np.sqrt(np.maximum(tr * tr / 4.0 - det, 0.0))
    lam = tr / 2.0 - disc
    vx, vz = gxz, lam - gxx
    norm = np.sqrt(vx * vx + vz * vz) + 1e-9
    vx, vz = vx / norm, vz / norm
    d = 3
    ox = np.round(vx * d).astype(int)
    oz = np.round(vz * d).astype(int)
    jj, ii = np.indices(h.shape)
    a = h[np.clip(jj + oz, 0, N - 1), np.clip(ii + ox, 0, N - 1)]
    b = h[np.clip(jj - oz, 0, N - 1), np.clip(ii - ox, 0, N - 1)]
    crest = (h >= a) & (h >= b)
    local = blur(h[::4, ::4], 30.0)
    local = np.repeat(np.repeat(local, 4, axis=0), 4, axis=1)
    prominence = smooth(1.0, 4.0, h - local)
    curve = smooth(0.0018, 0.0040, -lam)
    mask = crest * prominence * curve
    soft = blur(mask.astype(np.float32), 0.7) * 2.2
    return np.clip(soft, 0.0, 1.0)


HILL_GAP = 44.0      # metres between hill glyphs on the high ground
HILL_FROM = 0.66     # share of the height range above which hills are drawn


def summits(h, meta, rng):
    """Hill glyph places (texel x, y, size 0-1): a jittered grid over the high ground, clear of groves, the path and
    the village, like the hill clusters of a hand-drawn map."""
    low, high = meta.get("lowest", -16.0), meta.get("highest", 24.0)
    groves = meta.get("groves", [])
    out = []
    steps = int(SIZE / HILL_GAP)
    for b in range(steps):
        for a in range(steps):
            wx = -HALF + (a + 0.5 + (b % 2) * 0.5 + rng.uniform(-0.3, 0.3)) * HILL_GAP
            wz = -HALF + (b + 0.5 + rng.uniform(-0.3, 0.3)) * HILL_GAP * 0.85
            if abs(wx) > HALF - 30 or abs(wz) > HALF - 30 or math.hypot(wx, wz) < 100.0 or abs(wz) < 30.0 and wx > 0:
                continue
            if any(math.hypot(wx - gx, wz - gz) < r + 10.0 for gx, gz, r, _ in groves):
                continue
            x, y = tex(wx, wz)
            t = (float(h[int(y), int(x)]) - low) / max(1.0, high - low)
            if t < HILL_FROM + rng.uniform(-0.04, 0.04):
                continue
            out.append((x, y, min(1.0, (t - HILL_FROM) / (1.0 - HILL_FROM))))
    return out


def crag_spots(rock, rng):
    """Texel places for rock glyphs along steep, rocky ground, about 7 m apart."""
    out = []
    step = int(7 * SCALE)
    for y in range(0, N, step):
        for x in range(0, N, step):
            jx, jy = x + int(rng.integers(step)), y + int(rng.integers(step))
            if jx < N and jy < N and rock[jy, jx] > 0.18:
                out.append((float(jx), float(jy)))
    return out


def to8(c):
    return tuple(int(round(v * 255)) for v in c)


INK8 = to8(INK)


def draw_hill(d, x, y, size, ss, double=False):
    """A small hand-drawn mound (or two): lit west side, shaded east side, inked crest and a few hatch strokes."""
    if double:
        draw_hill(d, x - size * 0.32, y - size * 0.06, size * 0.72, ss)
    w, hgt = size * ss, size * 0.55 * ss
    x, y = x * ss, y * ss
    box = [x - w / 2, y - hgt, x + w / 2, y + hgt]
    d.pieslice(box, 180, 360, fill=(214, 186, 104, 225))
    d.pieslice(box, 285, 360, fill=(168, 140, 74, 225))
    d.arc(box, 180, 360, fill=INK8 + (255,), width=max(1, int(1.4 * ss)))
    for k in range(3):
        t = 0.25 + k * 0.22
        sx = x + w * (0.08 + t * 0.34)
        sy = y - hgt * (0.80 - t * 0.85)
        d.line([sx, sy, sx + w * 0.05, sy + hgt * 0.40], fill=INK8 + (190,), width=max(1, int(1.0 * ss)))


def draw_crag(d, x, y, size, ss):
    """A small jagged rock."""
    x, y, s = x * ss, y * ss, size * ss
    pts = [(x - s * 0.5, y + s * 0.2), (x - s * 0.25, y - s * 0.35), (x, y - s * 0.15), (x + s * 0.2, y - s * 0.5),
           (x + s * 0.5, y + s * 0.2)]
    d.polygon(pts, fill=(150, 142, 128, 240), outline=INK8 + (255,), width=max(1, int(1.0 * ss)))
    d.polygon([pts[2], pts[3], pts[4], (x + s * 0.05, y + s * 0.2)], fill=(112, 104, 94, 240))


def draw_tree(d, x, y, size, kind, col, ss):
    x, y, s = x * ss, y * ss, size * ss
    shadow = (40, 52, 24, 90)
    ink = INK8 + (255,)
    lw = max(1, int(1.1 * ss))
    if kind == "pine":
        d.ellipse([x - s * 0.35, y + s * 0.10, x + s * 0.55, y + s * 0.42], fill=shadow)
        pts = [(x, y - s * 0.95), (x + s * 0.42, y + s * 0.25), (x - s * 0.42, y + s * 0.25)]
        d.polygon(pts, fill=col + (255,), outline=ink, width=lw)
        d.line([pts[0], (x - s * 0.18, y - s * 0.15)], fill=(255, 255, 255, 50), width=lw)
    else:
        r = s * 0.5
        d.ellipse([x - r * 0.6, y - r * 0.2, x + r * 1.3, y + r * 0.8], fill=shadow)
        d.line([x, y + r * 0.35, x, y + r * 0.85], fill=ink, width=lw)
        d.ellipse([x - r, y - r * 1.1, x + r, y + r * 0.6], fill=col + (255,), outline=ink, width=lw)
        hl = tuple(min(255, int(c * 1.35)) for c in col)
        d.ellipse([x - r * 0.55, y - r * 0.85, x - r * 0.05, y - r * 0.35], fill=hl + (200,))


def glyph_layer(meta, h_tex, crags, rng):
    """Hill glyphs, grove trees, a few lone trees and the village, drawn 2x supersampled on a transparent layer."""
    ss = 2
    layer = Image.new("RGBA", (N * ss, N * ss), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    items = []  # (y, draw call): things further south are drawn over the things behind them
    for x, y, k in summits(h_tex, meta, rng):
        size = (18.0 + k * 10.0 + rng.uniform(-2.0, 2.0)) * SCALE
        double = rng.random() < 0.35
        items.append((y, lambda d, x=x, y=y, size=size, double=double: draw_hill(d, x, y, size, ss, double)))
    for x, y in crags:
        size = rng.uniform(4.0, 6.5) * SCALE
        items.append((y, lambda d, x=x, y=y, size=size: draw_crag(d, x, y, size, ss)))
    for gx, gz, r, kind in meta.get("groves", []):
        cx, cy = tex(gx, gz)
        spacing = 5.2 * SCALE
        rad = r * SCALE
        steps = int(rad / spacing) + 1
        for a in range(-steps, steps + 1):
            for b in range(-steps, steps + 1):
                px = cx + (a + rng.uniform(-0.45, 0.45)) * spacing + (b % 2) * spacing * 0.5
                py = cy + (b + rng.uniform(-0.45, 0.45)) * spacing * 0.86
                if (px - cx) ** 2 + (py - cy) ** 2 > (rad * rng.uniform(0.78, 1.0)) ** 2:
                    continue
                pine = (kind == "pine") if rng.random() > 0.15 else (kind != "pine")
                cols = CANOPY_PINE if pine else CANOPY_BROAD
                col = to8(cols[rng.integers(len(cols))])
                size = rng.uniform(8.0, 10.5) * SCALE
                items.append((py, lambda d, px=px, py=py, size=size, pine=pine, col=col:
                              draw_tree(d, px, py, size, "pine" if pine else "broad", col, ss)))
    for _ in range(0 if meta.get("trees") else 140):
        wx, wz = rng.uniform(-480, 480), rng.uniform(-480, 480)
        if math.hypot(wx, wz) < 80.0 or (wx > 20.0 and abs(wz) < 30.0):
            continue
        px, py = tex(wx, wz)
        col = to8(CANOPY_BROAD[rng.integers(len(CANOPY_BROAD))])
        size = rng.uniform(7.0, 9.0) * SCALE
        items.append((py, lambda d, px=px, py=py, size=size, col=col: draw_tree(d, px, py, size, "broad", col, ss)))
    items.sort(key=lambda it: it[0])
    for _, call in items:
        call(d)
    for tx, tz, kind, scale, _ in meta.get("trees", []):  # a map's explicit trees, one glyph each
        px, py = tex(tx, tz)
        pine = kind.startswith("pine")
        cols = CANOPY_PINE if pine else CANOPY_BROAD
        col = to8(cols[rng.integers(len(cols))])
        draw_tree(d, px * 1.0, py * 1.0, (2.2 + 1.1 * scale) * SCALE, "pine" if pine else "broad", col, ss)
    if PLAZA is not None:
        draw_village(d, ss)
    return layer.resize((N, N), Image.LANCZOS)


def draw_village(d, ss):
    def rect(x, z, w, dd):
        x0, y0 = tex(x - w / 2, z - dd / 2)
        x1, y1 = tex(x + w / 2, z + dd / 2)
        return [x0 * ss, y0 * ss, x1 * ss, y1 * ss]
    ink = INK8 + (255,)
    lw = max(1, int(1.2 * ss))
    if hasattr(M, "rim_point"):   # a shaped square (Larkhaven): its rim, as the plaza shader draws it
        rim = []
        for k in range(96):
            tx, ty = tex(*M.rim_point(k / 96.0 * 2.0 * math.pi))
            rim += [tx * ss, ty * ss]
        d.polygon(rim, fill=to8(STONE) + (255,), outline=ink, width=lw)
    else:
        px, pz, pw, pd = PLAZA
        d.rounded_rectangle(rect(px, pz, pw, pd), radius=6 * SCALE * ss, fill=to8(STONE) + (255,), outline=ink, width=lw)
    fx, fz, fr = FOUNTAIN
    d.ellipse(rect(fx, fz, fr * 2, fr * 2), fill=(120, 170, 200, 255), outline=ink, width=lw)
    for bx, bz, bw, bd, roof in BUILDINGS:
        r = rect(bx, bz, bw, bd)
        d.rectangle([r[0] + 2 * ss, r[1] + 2 * ss, r[2] + 2 * ss, r[3] + 2 * ss], fill=(40, 30, 20, 110))
        d.rectangle(r, fill=to8(ROOFS[roof]) + (255,), outline=ink, width=lw)
        if bw >= bd:   # roof ridge along the long side
            ym = (r[1] + r[3]) / 2
            d.line([r[0], ym, r[2], ym], fill=ink, width=lw)
        else:
            xm = (r[0] + r[2]) / 2
            d.line([xm, r[1], xm, r[3]], fill=ink, width=lw)
    if WINDMILL is None:
        return
    wx, wy = tex(*WINDMILL)
    wx, wy = wx * ss, wy * ss
    rr = 3.0 * SCALE * ss
    d.ellipse([wx - rr, wy - rr, wx + rr, wy + rr], fill=to8(WALL) + (255,), outline=ink, width=lw)
    for k in range(4):
        a = math.radians(45 + k * 90)
        d.line([wx, wy, wx + math.cos(a) * rr * 2.2, wy + math.sin(a) * rr * 2.2], fill=ink, width=lw)


def painted(meta, heights, layers):
    rng = np.random.default_rng(SEED)
    h_detail = upsample(blur(heights, 0.8))
    h_soft = upsample(blur(heights, 2.5))
    lay = upsample(blur(layers, 0.7))
    dirt, rock = lay[..., 1], lay[..., 2]
    low, high = meta.get("lowest", -16.0), meta.get("highest", 24.0)
    t = np.clip((h_soft - low) / max(1.0, high - low), 0.0, 1.0)
    # biome ramp: valley -> meadow -> upland -> hilltop, with large soft patches so it is not a plain height map
    col = mix(VALLEY, MEADOW, smooth(0.0, 0.38, t))
    col = mix(col, UPLAND, smooth(0.38, 0.68, t))
    col = mix(col, HILLTOP, smooth(0.68, 0.95, t))
    patches = np.asarray(Image.fromarray((rng.random((20, 20)) * 255).astype(np.uint8)).resize((N, N), Image.BICUBIC), np.float32) / 255.0
    col = mix(col, MEADOW, np.clip(patches - 0.5, 0.0, 1.0) * 0.5)
    rock_soft = blur(rock, 2.0)
    rock_mask = smooth(0.10, 0.25, rock_soft)
    col = mix(col, ROCK, rock_mask)
    # groves sit on darker, cooler ground
    under = np.zeros((N, N), np.float32)
    for gx, gz, r, _ in meta.get("groves", []):
        x0, x1 = int(max(0, (gx - r - 12 + HALF) * SCALE)), int(min(N, (gx + r + 12 + HALF) * SCALE))
        y0, y1 = int(max(0, (gz - r - 12 + HALF) * SCALE)), int(min(N, (gz + r + 12 + HALF) * SCALE))
        jj, ii = np.mgrid[y0:y1, x0:x1].astype(np.float32)
        dd = np.hypot(ii / SCALE - HALF - gx, jj / SCALE - HALF - gz)
        under[y0:y1, x0:x1] = np.maximum(under[y0:y1, x0:x1], 1.0 - smooth(r * 0.7, r + 10.0, dd))
    col = mix(col, (0.22, 0.40, 0.18), under * 0.6)
    # relief: crisp light and shade, warm highlights and cool shadows
    shade = hillshade(h_detail, 1.0 / SCALE)
    bands = np.round(shade * 5.0) / 5.0                     # painted look: soft-edged bands of light and shade
    shade = bands * 0.6 + shade * 0.4
    col = col * np.clip(1.0 + shade * 1.1, 0.74, 1.28)[..., None]
    col = mix(col, (1.0, 0.92, 0.70), np.clip(shade, 0.0, 1.0) * 0.25)
    col = mix(col, (0.26, 0.34, 0.40), np.clip(-shade, 0.0, 1.0) * 0.22)
    grey = col.mean(axis=-1, keepdims=True)
    col = grey + (col - grey) * 1.18
    # path: a dirt road with an inked edge
    road = smooth(0.30, 0.55, dirt)
    col = mix(col, PATH, road)
    col = mix(col, INK, np.clip(smooth(0.12, 0.30, dirt) - road, 0.0, 1.0) * 0.7)
    col = mix(col, INK, np.clip(smooth(0.04, 0.10, rock_soft) - rock_mask, 0.0, 1.0) * 0.25)
    # contours and ridges
    col = mix(col, (0.38, 0.28, 0.16), contour_alpha(h_soft, 1.0 / SCALE) * 0.32)
    col = mix(col, INK, ridge_alpha(h_soft) * 0.55)
    # glyphs
    glyphs = np.asarray(glyph_layer(meta, h_soft, crag_spots(rock_soft, rng), rng), np.float32) / 255.0
    col = mix(col, glyphs[..., :3], glyphs[..., 3])
    return frame(col, rng)


# --- Render-based map -----------------------------------------------------------------------------------------------

def from_render(path, heights):
    rng = np.random.default_rng(SEED)
    img = Image.open(path).convert("RGB")
    if img.size != (N, N):
        img = img.resize((N, N), Image.LANCZOS)
    col = np.asarray(img, np.float32) / 255.0
    grey = col.mean(axis=-1, keepdims=True)
    col = grey + (col - grey) * RENDER_SATURATION
    col = col * RENDER_BRIGHTNESS + 0.04                  # lifted, shadows less black
    h_soft = upsample(blur(heights, 2.5))
    # straight down, the sun shows no relief: add the hillshade from the heights
    col = col * np.clip(1.0 + hillshade(upsample(blur(heights, 1.0)), 1.0 / SCALE) * 0.9, 0.72, 1.25)[..., None]
    col = mix(col, (0.30, 0.20, 0.10), contour_alpha(h_soft, 1.0 / SCALE) * 0.38)
    if getattr(M, "MINIMAP_GRADE", None):
        col = grade(col, *M.MINIMAP_GRADE)
    return frame(col, rng)


def grade(col, gain, lift, open_light, shut_light):
    """A dim map's minimap: brought down to the forest's own brightness and colour, the walkable ground (the walk
    grid in terrain.json) a little lighter than the woods so the ways still read."""
    with open(os.path.join(ROOT, M.TERRAIN_DIR, "terrain.json")) as fh:
        walk = json.load(fh)["walk"]
    cells = np.array([[255 if c == "1" else 0 for c in row] for row in walk["rows"]], np.uint8)
    px = int(round(walk["cell"] * len(walk["rows"]) * N / float(M.SIZE)))
    at = int(round((walk["origin"][0] + M.SIZE / 2.0) * N / float(M.SIZE)))
    mask = Image.new("L", (N, N), 0)
    mask.paste(Image.fromarray(cells).resize((px, px), Image.BILINEAR), (at, at))
    open_ = np.asarray(mask, np.float32)[..., None] / 255.0
    col = col * np.array(gain, np.float32) + np.array(lift, np.float32)
    return col * (shut_light + (open_light - shut_light) * open_)


# --- Main -----------------------------------------------------------------------------------------------------------

def render_hash(path):
    h = hashlib.sha1()
    for f in (path, os.path.abspath(__file__)):
        with open(f, "rb") as fh:
            h.update(fh.read())
    return h.hexdigest()


def save(col, path):
    """A lossless WebP master (the game's import compresses it once)."""
    img = Image.fromarray((np.clip(col, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8), "RGB")
    img.save(path, "WEBP", lossless=True, quality=100, method=6)
    print("wrote %s (%d KB)" % (path, os.path.getsize(path) // 1024))


def main():
    args = sys.argv[1:]
    out_dir = args[args.index("--out") + 1] if "--out" in args else OUT_DIR
    render = args[args.index("--render") + 1] if "--render" in args else None
    world = os.path.join(out_dir, MAP_ID + ".webp")
    minimap = os.path.join(out_dir, MAP_ID + "_minimap.webp")
    info_path = os.path.join(out_dir, MAP_ID + ".json")
    digest = source_hash()
    try:
        info = json.load(open(info_path))
    except (OSError, ValueError):
        info = {}
    if "--check" in args:
        stale = not os.path.exists(world) or info.get("source_hash") != digest
        print("stale: %s" % os.path.relpath(world, ROOT) if stale else "world map texture up to date")
        if not os.path.exists(minimap):
            print("missing: %s (bake it with --render)" % os.path.relpath(minimap, ROOT))
            stale = True
        sys.exit(1 if stale else 0)
    meta, heights, layers = load_sources()
    os.makedirs(out_dir, exist_ok=True)
    save(painted(meta, heights, layers), world)
    info.update({"map": MAP_ID, "size": N, "texels_per_metre": SCALE, "world_min": [-HALF, -HALF],
                 "world_max": [HALF, HALF], "source_hash": digest})
    if render:
        save(from_render(render, heights), minimap)
        info["minimap_render_hash"] = render_hash(render)
    with open(info_path, "w", newline="\n") as fh:
        json.dump(info, fh, indent=1)
        fh.write("\n")


if __name__ == "__main__":
    main()
