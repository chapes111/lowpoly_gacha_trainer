#!/usr/bin/env python3
"""Tileable hand-painted detail maps for the painted character shader (scripts/fx/painted_character.gdshader).

    python3 tools/gen_painted_textures.py           # writes assets/textures/painted/<preset>_<size>.png
    python3 tools/gen_painted_textures.py --check   # writes nothing; exit 1 if a file is missing or differs

Presets: skin, cloth, leather, metal, fur, scale, crystal, at 256 and 512 px. Each map is greyscale around 0.5
(the shader multiplies albedo by 2 x detail, faded by a strength): soft colour blotches, directional brush strokes
and soft cel edges, like a hand-painted texture seen from a few metres. Everything is built in frequency space or
with wrapped distances, so every map tiles seamlessly, and every preset has its own fixed seed, so the output is the
same on every machine. Needs numpy and Pillow.
"""

import io
import os
import sys

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "assets", "textures", "painted")
SIZES = (256, 512)
PRESETS = ("skin", "cloth", "leather", "metal", "fur", "scale", "crystal")


def freq(n):
    f = np.fft.fftfreq(n) * n
    return np.meshgrid(f, f, indexing="xy")


def filtered(rng, n, cutoff, aniso=1.0, angle=0.0, power=0.0):
    """Tileable noise: white noise low-passed in frequency space (cutoff in cycles per tile). aniso > 1 stretches it
    along `angle` (radians), which reads as brush strokes."""
    fx, fy = freq(n)
    c, s = np.cos(angle), np.sin(angle)
    u = fx * c + fy * s          # along the stroke
    v = -fx * s + fy * c         # across it
    r = np.sqrt((u * aniso) ** 2 + (v / aniso) ** 2)
    filt = np.exp(-(r / cutoff) ** 2)
    if power:
        filt *= 1.0 / np.maximum(r, 1.0) ** power
    out = np.real(np.fft.ifft2(np.fft.fft2(rng.standard_normal((n, n))) * filt))
    return (out - out.mean()) / (out.std() + 1e-9)


def soft_cel(x, levels, softness):
    """Posterises x (around 0) into `levels` soft steps: painted flats with soft edges."""
    t = (np.clip(x, -2.5, 2.5) + 2.5) / 5.0 * levels
    base = np.floor(t)
    frac = t - base
    edge = np.clip((frac - 0.5) / max(softness, 1e-3) + 0.5, 0.0, 1.0)
    return (base + edge) / levels * 5.0 - 2.5


def wrapped_cells(rng, n, count):
    """Distances to the nearest and second-nearest of `count` random points, wrapped (tileable Voronoi)."""
    pts = rng.random((count, 2)) * n
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float32)
    d1 = np.full((n, n), np.inf, np.float32)
    d2 = np.full((n, n), np.inf, np.float32)
    for px, py in pts:
        dx = np.abs(xx - px)
        dy = np.abs(yy - py)
        dx = np.minimum(dx, n - dx)
        dy = np.minimum(dy, n - dy)
        d = np.sqrt(dx * dx + dy * dy)
        nd2 = np.where(d < d1, d1, np.minimum(d2, d))
        d1 = np.minimum(d1, d)
        d2 = nd2
    return d1 / n, d2 / n


def preset(name, n):
    seed = 1000 + PRESETS.index(name)
    rng = np.random.default_rng(seed)
    k = n / 256.0  # the same pattern per tile at both sizes, only finer
    if name == "skin":
        x = 0.9 * soft_cel(filtered(rng, n, 4), 5, 0.6) + 0.15 * filtered(rng, n, 8 * k, 1.6, 0.6)
        amp = 0.06
    elif name == "cloth":
        weave = np.cos(np.arange(n) / n * 2 * np.pi * 48)[None, :] * np.cos(np.arange(n) / n * 2 * np.pi * 48)[:, None]
        x = 0.8 * soft_cel(filtered(rng, n, 4), 4, 0.55) + 0.25 * filtered(rng, n, 7 * k, 3.0, 0.2) + 0.06 * weave
        amp = 0.07
    elif name == "leather":
        d1, d2 = wrapped_cells(rng, n, 90)
        creases = np.clip((d2 - d1) * n / (3.0 * k), 0, 1)
        x = 0.8 * soft_cel(filtered(rng, n, 4), 4, 0.55) + 0.25 * (creases - 0.7) * 2 + 0.1 * filtered(rng, n, 10 * k, 2.0, 1.1)
        amp = 0.07
    elif name == "metal":
        streak = filtered(rng, n, 24 * k, 12.0, 0.0)
        x = 0.9 * soft_cel(filtered(rng, n, 3, 1.5, 0.8), 3, 0.25) + 0.3 * streak
        amp = 0.10
    elif name == "fur":
        # Broad, soft strokes (a few per tile), not fine strands: fine ones read as wood grain from the chase view.
        strokes = filtered(rng, n, 8 * k, 3.0, np.pi / 2) + 0.5 * filtered(rng, n, 6 * k, 2.5, np.pi / 2 + 0.3)
        x = 0.8 * soft_cel(filtered(rng, n, 4), 4, 0.6) + 0.3 * strokes
        amp = 0.08
    elif name == "scale":
        yy, xx = np.mgrid[0:n, 0:n].astype(np.float32) / n
        rows = 16
        offs = (np.floor(yy * rows) % 2) * 0.5
        cx = (xx * rows + offs) % 1.0 - 0.5
        cy = (yy * rows) % 1.0
        scale_shape = np.clip(1.0 - np.sqrt(cx * cx * 1.6 + (cy - 0.15) ** 2) * 1.5, 0, 1)  # bright top, dark rim
        x = 1.2 * (scale_shape - 0.45) + 0.5 * soft_cel(filtered(rng, n, 4), 3, 0.3)
        amp = 0.10
    elif name == "crystal":
        d1, d2 = wrapped_cells(rng, n, 26)
        facet = np.clip((d2 - d1) * 10.0, 0, 1)
        cell_id = np.floor(filtered(rng, n, 3) * 3.0)
        x = 1.1 * (facet - 0.5) + 0.4 * np.tanh(cell_id) + 0.1 * filtered(rng, n, 24 * k, 6.0, 0.9)
        amp = 0.11
    else:
        raise ValueError(name)
    x = (x - x.mean()) / (x.std() + 1e-9)
    v = np.clip(0.5 + x * amp, 0.0, 1.0)
    return Image.fromarray((v * 255.0 + 0.5).astype(np.uint8), "L")


def encoded(img):
    buf = io.BytesIO()
    img.save(buf, format="PNG", optimize=True)
    return buf.getvalue()


def main():
    check = "--check" in sys.argv[1:]
    bad = []
    os.makedirs(OUT_DIR, exist_ok=True) if not check else None
    for name in PRESETS:
        for n in SIZES:
            data = encoded(preset(name, n))
            path = os.path.join(OUT_DIR, "%s_%d.png" % (name, n))
            if check:
                if not os.path.exists(path) or open(path, "rb").read() != data:
                    bad.append(os.path.relpath(path, ROOT))
            else:
                with open(path, "wb") as fh:
                    fh.write(data)
    if check:
        print("painted textures up to date" if not bad else "stale or missing: " + ", ".join(bad))
        sys.exit(1 if bad else 0)
    print("wrote %d painted textures to %s" % (len(PRESETS) * len(SIZES), os.path.relpath(OUT_DIR, ROOT)))


if __name__ == "__main__":
    main()
