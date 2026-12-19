#!/usr/bin/env python3
"""Grades the painted CC0 sources to one palette and packs them for Terrain3D (needs ImageMagick).

    python3 tools/make_ground_textures.py <folder>

<folder> holds grass_34.png, dirt_9.png, pavement_1.png ("4 hand-painted ground textures", Drummyfish) and
rock_01.png ("handpainted rock textures", rubberduck), both from OpenGameArt (see CREDITS.md).
Writes assets/terrain/hills/textures/{grass,dirt,rock}_{alb_ht,nrm_rgh}.png, plaza.png and variation.png.
"""
import math
import os
import random
import subprocess
import sys

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "terrain", "hills", "textures")
N = 512
# source, target mean colour (sRGB), contrast kept, normal strength, roughness
TEXTURES = {
    "grass": ("grass_34.png", (0.36, 0.49, 0.21), 0.62, 1.2, 0.95),
    "dirt": ("dirt_9.png", (0.63, 0.47, 0.28), 0.60, 1.2, 0.95),
    "rock": ("rock_01.png", (0.53, 0.48, 0.41), 0.85, 2.5, 0.9),
    "plaza": ("pavement_1.png", (0.60, 0.52, 0.41), 0.60, 0.0, 1.0),
}


def read(path):
    raw = subprocess.check_output(["magick", path, "-resize", "%dx%d!" % (N, N), "-alpha", "off", "-depth", "8", "rgb:-"])
    return [[raw[i + c] / 255 for i in range(0, len(raw), 3)] for c in range(3)]


def write(name, channels):
    flat = bytearray(N * N * len(channels))
    for c, values in enumerate(channels):
        flat[c::len(channels)] = bytes(min(255, max(0, round(v * 255))) for v in values)
    fmt = "rgba" if len(channels) == 4 else "rgb"
    subprocess.run(["magick", "-size", "%dx%d" % (N, N), "-depth", "8", fmt + ":-", "-strip", "PNG%d:%s" % (
        32 if len(channels) == 4 else 24, os.path.join(OUT, name))], input=bytes(flat), check=True)


def variation():
    """Soft seamless noise for Terrain3D's large-scale colour variation."""
    rng = random.Random(7)
    total = [0.0] * (N * N)
    for cells, weight in ((4, 0.5), (9, 0.3), (21, 0.2)):
        grid = [[rng.random() for _ in range(cells)] for _ in range(cells)]
        steps = []
        for i in range(N):
            p = i / N * cells
            k = int(p)
            t = p - k
            steps.append((k % cells, (k + 1) % cells, t * t * (3 - 2 * t)))
        for y, (a, b, v) in enumerate(steps):
            for x, (c, d, u) in enumerate(steps):
                top = grid[a][c] + u * (grid[a][d] - grid[a][c])
                low = grid[b][c] + u * (grid[b][d] - grid[b][c])
                total[y * N + x] += weight * (top + v * (low - top))
    lo, hi = min(total), max(total)
    total = [(v - lo) / (hi - lo) for v in total]
    write("variation.png", [total, total, total])


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    for name, (source, target, contrast, bump, rough) in TEXTURES.items():
        rgb = read(os.path.join(sys.argv[1], source))
        light = [0.3 * r + 0.59 * g + 0.11 * b for r, g, b in zip(*rgb)]
        mean = sum(light) / len(light)
        out = []
        for c in range(3):
            own = sum(rgb[c]) / len(light)
            # mostly the painted light and dark, with a third of the source's own colour shifts
            out.append([target[c] * (1 + contrast * (l - mean) / mean) + 0.33 * contrast * ((v - own) - (l - mean))
                        for v, l in zip(rgb[c], light)])
        if not bump:
            write(name + ".png", out)
            continue
        lo, hi = min(light), max(light)
        height = [(l - lo) / (hi - lo) for l in light]
        write(name + "_alb_ht.png", out + [height])
        nx, ny, nz = [], [], []
        for y in range(N):
            up, row, down = ((y - 1) % N) * N, y * N, ((y + 1) % N) * N
            for x in range(N):
                dx = (height[row + (x + 1) % N] - height[row + x - 1 + (N if x == 0 else 0)]) * bump
                dy = (height[down + x] - height[up + x]) * bump
                k = 1 / math.sqrt(dx * dx + dy * dy + 1)
                nx.append(0.5 - 0.5 * dx * k)
                ny.append(0.5 + 0.5 * dy * k)
                nz.append(0.5 + 0.5 * k)
        write(name + "_nrm_rgh.png", [nx, ny, nz, [rough] * (N * N)])
    variation()


if __name__ == "__main__":
    main()
