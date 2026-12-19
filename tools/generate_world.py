#!/usr/bin/env python3
"""Generates scenes/main.tscn: a warm, high-fantasy village + wilds built from primitive meshes.

Run from the project root:  python3 tools/generate_world.py
The result is a normal .tscn: open it in Godot and edit freely, or keep regenerating here.
Art direction: golden-hour light, saturated painterly palette, timber-and-stone buildings with
steep roofs, torches, banners, a windmill and misty mountains (classic-MMO fantasy mood).
"""
import array
import json
import math
import os
import random
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# --- palette -------------------------------------------------------------
GRASS = (0.38, 0.58, 0.24)
GRASS_FAR = (0.31, 0.43, 0.18)
COBBLE = (0.66, 0.58, 0.45)
DIRT = (0.56, 0.44, 0.28)
TIMBER = (0.43, 0.26, 0.14)
FLOOR = (0.50, 0.33, 0.19)
PLASTER = (0.84, 0.75, 0.56)
STONE = (0.60, 0.56, 0.49)
STONE_DARK = (0.41, 0.38, 0.35)
ROOF_RED = (0.60, 0.20, 0.13)
ROOF_BLUE = (0.24, 0.36, 0.52)
ROOF_THATCH = (0.72, 0.54, 0.24)
GOLD = (0.9, 0.7, 0.2)
CRIMSON = (0.65, 0.1, 0.12)
MOUNTAIN = (0.36, 0.41, 0.46)
SNOW = (0.80, 0.84, 0.88)
FLAME = (1.0, 0.55, 0.12)
WATER = (0.25, 0.55, 0.85)


def f(v):
    return "%g" % v


class Ground:
    """Terrain height at any x/z, from the files tools/generate_heightmap.py writes (as WorldTerrain.height_at)."""
    def __init__(self):
        folder = os.path.join(ROOT, "assets", "terrain", "hills")
        with open(os.path.join(folder, "terrain.json")) as fh:
            meta = json.load(fh)
        self.size, self.lo = meta["size"], meta["min_height"]
        self.span = meta["max_height"] - self.lo
        self.raw = array.array("H")
        with open(os.path.join(folder, "heightmap.r16"), "rb") as fh:
            self.raw.frombytes(fh.read())
        if sys.byteorder == "big":
            self.raw.byteswap()

    def __call__(self, x, z):
        gx, gz = x + self.size // 2, z + self.size // 2
        x0, z0 = math.floor(gx), math.floor(gz)
        u, v = gx - x0, gz - z0

        def at(i, j):
            return self.raw[j * self.size + i] / 65535 * self.span + self.lo
        near = at(x0, z0) + u * (at(x0 + 1, z0) - at(x0, z0))
        far = at(x0, z0 + 1) + u * (at(x0 + 1, z0 + 1) - at(x0, z0 + 1))
        return round(near + v * (far - near), 3)


ground = Ground()


def vec3(x, y, z):
    return "Vector3(%s, %s, %s)" % (f(x), f(y), f(z))


def color(c, a=1):
    return "Color(%s, %s, %s, %s)" % (f(c[0]), f(c[1]), f(c[2]), f(a))


def xform(x, y, z):
    return "Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, %s, %s, %s)" % (f(x), f(y), f(z))


def xform_s(x, y, z, s):
    return "Transform3D(%s, 0, 0, 0, %s, 0, 0, 0, %s, %s, %s, %s)" % (f(s), f(s), f(s), f(x), f(y), f(z))


def xform_rys(x, y, z, yaw_deg=0.0, s=1.0):
    """Transform rotated yaw_deg about +Y and uniformly scaled (rows of the basis)."""
    c, n = math.cos(math.radians(yaw_deg)) * s, math.sin(math.radians(yaw_deg)) * s
    return "Transform3D(%s, 0, %s, 0, %s, 0, %s, 0, %s, %s, %s, %s)" % (
        f(round(c, 6)), f(round(n, 6)), f(s), f(round(-n, 6)), f(round(c, 6)), f(x), f(y), f(z))


def xform_rz(x, y, z, roll_deg):
    """Transform rolled roll_deg about +Z (rows of the basis)."""
    c, n = math.cos(math.radians(roll_deg)), math.sin(math.radians(roll_deg))
    return "Transform3D(%s, %s, 0, %s, %s, 0, 0, 0, 1, %s, %s, %s)" % (
        f(round(c, 6)), f(round(-n, 6)), f(round(n, 6)), f(round(c, 6)), f(x), f(y), f(z))


# --- wild areas (east of the town gate at x = 24) ----------------------------
# Each area: its WildZoneData, x range, grass tint and grass patches (name, pos, size).
ZONES = [
    {"id": "goldmeadow_grass", "name": "Goldmeadow Grass", "levels": "Lv 3-7", "x": (26, 58),
     "tuft": (0.66, 0.62, 0.22), "patch": (0.44, 0.42, 0.16),
     "patches": [("TallGrassNorth", (45, 0, -13), (16, 3, 14)), ("TallGrassSouth", (45, 0, 13), (16, 3, 14))]},
    {"id": "whisperwood", "name": "Whisperwood", "levels": "Lv 8-14", "x": (58, 88),
     "tuft": (0.24, 0.45, 0.24), "patch": (0.15, 0.30, 0.16),
     "patches": [("WhisperwoodNorth", (73, 0, -13), (16, 3, 14)), ("WhisperwoodSouth", (73, 0, 13), (16, 3, 14))]},
    {"id": "thornreach", "name": "Thornreach", "levels": "Lv 12-20", "x": (88, 120),
     "tuft": (0.6, 0.38, 0.2), "patch": (0.38, 0.26, 0.17),
     "patches": [("TallGrassFar", (104, 0, 0), (22, 3, 24))]},
]
DEAD_WOOD = (0.26, 0.22, 0.2)
SIGN_WOOD = (0.5, 0.34, 0.18)


def join(parent, name):
    return name if parent == "." else "%s/%s" % (parent, name)


class SceneBuilder:
    def __init__(self):
        self.ext = []
        self.subs = []
        self.nodes = []
        self._sub_cache = {}
        self._paths = set()
        self._counter = 0

    def ext_resource(self, rtype, path):
        rid = "ext_%d" % (len(self.ext) + 1)
        self.ext.append((rtype, path, rid))
        return rid

    def sub(self, stype, props):
        key = (stype, tuple(sorted(props.items())))
        if key in self._sub_cache:
            return self._sub_cache[key]
        self._counter += 1
        sid = "%s_%d" % (stype, self._counter)
        self.subs.append((stype, sid, props))
        self._sub_cache[key] = sid
        return sid

    def material(self, col, emissive=False, energy=1.5):
        props = {"albedo_color": color(col), "roughness": "1.0"}
        if emissive:
            props["emission_enabled"] = "true"
            props["emission"] = color(col)
            props["emission_energy_multiplier"] = f(energy)
        return self.sub("StandardMaterial3D", props)

    def node(self, name, ntype, parent=None, props=None, instance=None):
        if ntype or instance:  # (neither = changes to a node inside an instance)
            path = (parent, name)
            if path in self._paths:  # Godot loads such a scene with one of the two outside the tree
                raise ValueError("two nodes called %s under %s" % (name, parent))
            self._paths.add(path)
        head = '[node name="%s"' % name
        if ntype:
            head += ' type="%s"' % ntype
        if parent is not None:
            head += ' parent="%s"' % parent
        if instance:
            head += ' instance=ExtResource("%s")' % instance
        head += "]"
        lines = [head]
        for k, v in (props or {}).items():
            lines.append("%s = %s" % (k, v))
        self.nodes.append("\n".join(lines))

    def group(self, name, parent=".", pos=None):
        props = {"transform": xform(*pos)} if pos else None
        self.node(name, "Node3D", parent, props)

    def _mesh_node(self, name, parent, pos, mesh_id, col, emissive=False):
        self.node(name, "MeshInstance3D", parent, {
            "transform": xform(*pos),
            "mesh": 'SubResource("%s")' % mesh_id,
            "material_override": 'SubResource("%s")' % self.material(col, emissive),
        })

    # --- visual-only primitives ---
    def box(self, name, parent, pos, size, col, emissive=False):
        self._mesh_node(name, parent, pos, self.sub("BoxMesh", {"size": vec3(*size)}), col, emissive)

    def cyl(self, name, parent, pos, top, bottom, height, col, segs=8, emissive=False):
        mesh = self.sub("CylinderMesh", {
            "top_radius": f(top), "bottom_radius": f(bottom), "height": f(height),
            "radial_segments": str(segs), "rings": "1"})
        self._mesh_node(name, parent, pos, mesh, col, emissive)

    def sphere(self, name, parent, pos, radius, col, emissive=False, segs=8, rings=4, squash=1.0):
        mesh = self.sub("SphereMesh", {
            "radius": f(radius), "height": f(radius * 2 * squash),
            "radial_segments": str(segs), "rings": str(rings)})
        self._mesh_node(name, parent, pos, mesh, col, emissive)

    def prism(self, name, parent, pos, size, col):
        self._mesh_node(name, parent, pos, self.sub("PrismMesh", {"size": vec3(*size)}), col)

    # --- solid (visual + collision) primitives ---
    def solid_box(self, name, parent, pos, size, col):
        self.node(name, "StaticBody3D", parent, {"transform": xform(*pos)})
        path = join(parent, name)
        self._mesh_node("Mesh", path, (0, 0, 0), self.sub("BoxMesh", {"size": vec3(*size)}), col)
        self.node("CollisionShape3D", "CollisionShape3D", path, {
            "shape": 'SubResource("%s")' % self.sub("BoxShape3D", {"size": vec3(*size)})})

    def solid_cyl(self, name, parent, pos, top, bottom, height, col, segs=10):
        self.node(name, "StaticBody3D", parent, {"transform": xform(*pos)})
        path = join(parent, name)
        mesh = self.sub("CylinderMesh", {
            "top_radius": f(top), "bottom_radius": f(bottom), "height": f(height),
            "radial_segments": str(segs), "rings": "1"})
        self._mesh_node("Mesh", path, (0, 0, 0), mesh, col)
        shape = self.sub("CylinderShape3D", {"radius": f(max(top, bottom)), "height": f(height)})
        self.node("CollisionShape3D", "CollisionShape3D", path, {"shape": 'SubResource("%s")' % shape})

    def omni(self, name, parent, pos, col, energy, rng):
        self.node(name, "OmniLight3D", parent, {
            "transform": xform(*pos), "light_color": color(col),
            "light_energy": f(energy), "omni_range": f(rng)})

    def label3d(self, name, parent, pos, text, size_px, col, pixel_size=0.01):
        self.node(name, "Label3D", parent, {
            "transform": xform(*pos),
            "pixel_size": f(pixel_size),
            "modulate": color(col),
            "outline_modulate": color((0.05, 0.02, 0.0)),
            "text": '"%s"' % text,
            "font_size": str(size_px),
            "outline_size": "12"})

    # --- model slots (assets/asset_manifest.json) ---
    def model_slot(self, parent, asset_id, placeholders=(), pos=(0, 0, 0), yaw=0.0, scale=1.0, name="ModelSlot"):
        props = {
            "transform": xform_rys(pos[0], pos[1], pos[2], yaw, scale),
            "script": 'ExtResource("%s")' % self.slot_res,
            "asset_id": '&"%s"' % asset_id,
        }
        if placeholders:
            props["placeholder_names"] = "PackedStringArray(%s)" % ", ".join('"%s"' % n for n in placeholders)
        self.node(name, "Node3D", parent, props)

    def render(self):
        total = len(self.ext) + len(self.subs) + 1
        out = ["[gd_scene load_steps=%d format=3]\n" % total]
        for rtype, path, rid in self.ext:
            out.append('[ext_resource type="%s" path="%s" id="%s"]' % (rtype, path, rid))
        out.append("")
        for stype, sid, props in self.subs:
            out.append('[sub_resource type="%s" id="%s"]' % (stype, sid))
            for k, v in props.items():
                out.append("%s = %s" % (k, v))
            out.append("")
        out.append("\n\n".join(self.nodes))
        out.append("")
        return "\n".join(out)


# --- composite props -----------------------------------------------------

def torch(s, name, parent, x, z):
    s.group(name, parent, (x, 0, z))
    p = join(parent, name)
    s.cyl("Pole", p, (0, 1.1, 0), 0.07, 0.09, 2.2, TIMBER, 6)
    s.cyl("Bowl", p, (0, 2.3, 0), 0.2, 0.12, 0.25, STONE_DARK, 6)
    s.sphere("Flame", p, (0, 2.6, 0), 0.18, FLAME, True, 6, 3, 1.4)
    s.omni("Glow", p, (0, 2.9, 0), (1.0, 0.6, 0.25), 1.1, 6.5)


def banner(s, name, parent, x, z, cloth=CRIMSON):
    s.group(name, parent, (x, 0, z))
    p = join(parent, name)
    s.cyl("Pole", p, (0, 2.1, 0), 0.06, 0.08, 4.2, TIMBER, 6)
    s.box("Crossbar", p, (0, 3.95, 0), (1.2, 0.08, 0.08), GOLD)
    s.box("Cloth", p, (0, 3.0, 0.04), (0.95, 1.8, 0.04), cloth)
    s.box("Trim", p, (0, 3.85, 0.06), (0.95, 0.12, 0.05), GOLD)
    s.prism("Tip", p, (0, 2.0, 0.04), (0.95, 0.5, 0.04), cloth)
    s.model_slot(p, "banner", ("Crossbar", "Cloth", "Trim", "Tip"), (0, 3.36, 0.04))


def barrel(s, name, parent, x, z):
    s.solid_cyl(name, parent, (x, 0.45, z), 0.36, 0.4, 0.9, TIMBER, 8)
    s.model_slot(join(parent, name), "barrel", ("Mesh",), (0, -0.45, 0))


def crate(s, name, parent, x, z):
    s.solid_box(name, parent, (x, 0.45, z), (0.9, 0.9, 0.9), (0.55, 0.4, 0.22))
    s.model_slot(join(parent, name), "crate", ("Mesh",), (0, -0.45, 0))


def fence(s, prefix, parent, x0, x1, z, step=2.0):
    n = int(round((x1 - x0) / step))
    for i in range(n + 1):
        s.cyl("%sPost%d" % (prefix, i), parent, (x0 + i * step, 0.55, z), 0.07, 0.09, 1.1, TIMBER, 6)
    s.box("%sRailLow" % prefix, parent, ((x0 + x1) / 2, 0.45, z), (x1 - x0, 0.1, 0.08), TIMBER)
    s.box("%sRailHigh" % prefix, parent, ((x0 + x1) / 2, 0.85, z), (x1 - x0, 0.1, 0.08), TIMBER)
    parts = ["%sPost%d" % (prefix, i) for i in range(n + 1)] + ["%sRailLow" % prefix, "%sRailHigh" % prefix]
    for i in range(n):
        s.model_slot(parent, "fence", parts, (x0 + (i + 0.5) * step, 0, z), name="%sSeg%d" % (prefix, i))


def rock(s, name, parent, x, z, r):
    s.node(name, "StaticBody3D", parent, {"transform": xform(x, ground(x, z) + r * 0.35, z)})
    path = join(parent, name)
    mesh = s.sub("SphereMesh", {"radius": f(r), "height": f(r * 1.4), "radial_segments": "5", "rings": "3"})
    s._mesh_node("Mesh", path, (0, 0, 0), mesh, STONE)
    shape = s.sub("SphereShape3D", {"radius": f(r * 0.85)})
    s.node("CollisionShape3D", "CollisionShape3D", path, {"shape": 'SubResource("%s")' % shape})
    s.model_slot(path, "rock", ("Mesh",), (0, -r * 0.35, 0), yaw=(x * 37 + z * 53) % 360, scale=r)


def solid_prop(s, name, parent, x, z, yaw, asset_id, size, col):
    """Box collider + box placeholder, replaced visually by a manifest model."""
    s.node(name, "StaticBody3D", parent, {"transform": xform_rys(x, size[1] / 2.0, z, yaw)})
    path = join(parent, name)
    s._mesh_node("Mesh", path, (0, 0, 0), s.sub("BoxMesh", {"size": vec3(*size)}), col)
    s.node("CollisionShape3D", "CollisionShape3D", path, {
        "shape": 'SubResource("%s")' % s.sub("BoxShape3D", {"size": vec3(*size)})})
    s.model_slot(path, asset_id, ("Mesh",), (0, -size[1] / 2.0, 0))


def decor(s, name, parent, x, z, asset_id, yaw=0.0, scale=1.0):
    """Purely decorative model (no collider, no placeholder): absent file = nothing drawn."""
    s.model_slot(parent, asset_id, (), (x, ground(x, z), z), yaw, scale, name=name)


def village_dressing(s):
    """Extra props that only exist as manifest models (warm village look)."""
    rng = random.Random(77)  # separate stream so the original layout never shifts
    t = "Town/Tavern"
    # Tavern: long tables with stools instead of the round placeholder tables.
    for i, (x, z) in enumerate([(-12.5, -8.5), (-12.5, -12.5), (-8.5, -8)]):
        solid_prop(s, "Table%d" % i, t, x, z, 0, "table", (2.8, 0.8, 1.1), TIMBER)
        for j, (dx, dz) in enumerate([(-0.7, -0.85), (0.7, -0.85), (-0.7, 0.85), (0.7, 0.85)]):
            decor(s, "Stool%d_%d" % (i, j), t, x + dx, z + dz, "stool", rng.uniform(0, 90))
    # Market stalls on the south edge of the plaza, facing north into it.
    solid_prop(s, "MarketStallW", "Town", -9.5, 18, 180, "stall_cart", (3.0, 2.6, 1.05), TIMBER)
    solid_prop(s, "MarketStallE", "Town", 9.5, 18, 180, "stall", (1.85, 2.6, 0.95), TIMBER)
    # Benches around the fountain, a wagon by the tavern, firewood by two houses.
    solid_prop(s, "BenchW", "Town", -5, 3, 90, "bench", (2.7, 0.5, 0.5), TIMBER)
    solid_prop(s, "BenchE", "Town", 5, 3, 90, "bench", (2.7, 0.5, 0.5), TIMBER)
    solid_prop(s, "Wagon", "Town", -2.5, -11, 0, "wagon", (1.9, 1.5, 4.0), TIMBER)
    solid_prop(s, "LogStackA", "Town", 10.9, -17, 0, "log_stack", (1.25, 1.05, 2.1), TIMBER)
    solid_prop(s, "LogStackC", "Town", -25.9, 9, 0, "log_stack", (1.25, 1.05, 2.1), TIMBER)
    # Flower beds and bushes along the house fronts.
    fronts = [  # (x centre, front z, half width, door half width)
        (7, -14, 3, 0.6), (17, -10, 2.5, 0.6), (-22, 11.5, 3, 0.6), (-20, 20.5, 2.5, 0.6)]
    k = 0
    for cx, fz, hw, door in fronts:
        for side in (-1, 1):
            decor(s, "Bush%d" % k, "Town", cx + side * (hw + 0.5), fz + 0.5, "bush", rng.uniform(0, 360))
            k += 1
            x = cx + side * (door + 0.4)
            while abs(x - cx) < hw - 0.2:
                kind = rng.choice(("flower_red", "flower_yellow", "flower_purple"))
                decor(s, "Flower%d" % k, "Town", x, fz + 0.45 + rng.uniform(-0.1, 0.1), kind, rng.uniform(0, 360))
                k += 1
                x += side * rng.uniform(0.45, 0.7)


def tree_variant(s, tree_path, index):
    """Every third tree uses the alternative tree model (overrides the instanced ModelSlot)."""
    if index % 3 == 2:
        s.node("ModelSlot", None, tree_path, {"asset_id": '&"tree_alt"'})
        s.nodes[-1] = s.nodes[-1].replace("]\n", ' index="1"]\n', 1)


def house(s, name, parent, x, z, w, h, d, wall, roof):
    s.group(name, parent, (x, 0, z))
    p = join(parent, name)
    s.solid_box("Walls", p, (0, h / 2.0, 0), (w, h, d), wall)
    # timber frame stripes for that half-timbered look
    s.box("BeamL", p, (-w / 2 + 0.05, h / 2.0, d / 2 + 0.03), (0.2, h, 0.08), TIMBER)
    s.box("BeamR", p, (w / 2 - 0.05, h / 2.0, d / 2 + 0.03), (0.2, h, 0.08), TIMBER)
    s.box("BeamMid", p, (0, h * 0.5, d / 2 + 0.03), (w, 0.18, 0.08), TIMBER)
    s.box("Door", p, (0, 0.9, d / 2 + 0.04), (1.0, 1.8, 0.08), (0.3, 0.18, 0.1))
    s.box("Window", p, (w / 3.0, h * 0.62, d / 2 + 0.04), (0.8, 0.8, 0.08), (0.95, 0.85, 0.5), True)
    s.prism("Roof", p, (0, h + 1.2, 0), (w + 1.4, 2.4, d + 1.4), roof)
    s.box("Chimney", p, (w / 3.0, h + 2.0, -d / 4.0), (0.8, 2.2, 0.8), STONE)


def windmill(s, parent, x, z, spinner_res):
    s.group("Windmill", parent, (x, 0, z))
    p = join(parent, "Windmill")
    s.solid_cyl("Tower", p, (0, 3.5, 0), 1.6, 2.4, 7.0, PLASTER, 8)
    s.cyl("Roof", p, (0, 8.2, 0), 0.0, 2.3, 2.6, ROOF_RED, 8)
    s.box("Door", p, (0, 0.9, 2.2), (1.0, 1.8, 0.15), (0.3, 0.18, 0.1))
    s.node("Blades", "Node3D", p, {
        "transform": xform(0, 6.0, 2.3), "script": 'ExtResource("%s")' % spinner_res,
        "degrees_per_second": "25.0"})
    bp = join(p, "Blades")
    s.box("Hub", bp, (0, 0, 0), (0.6, 0.6, 0.5), TIMBER)
    s.box("BladeV", bp, (0, 0, 0.2), (0.45, 7.0, 0.1), TIMBER)
    s.box("BladeH", bp, (0, 0, 0.2), (7.0, 0.45, 0.1), TIMBER)
    for i, (bx, by) in enumerate([(0.0, 2.2), (0.0, -2.2), (2.2, 0.0), (-2.2, 0.0)]):
        sx, sy = (1.0, 2.6) if bx == 0 else (2.6, 1.0)
        s.box("Sail%d" % i, bp, (bx, by, 0.28), (sx, sy, 0.05), (0.92, 0.9, 0.8))


def fountain(s, parent, x, z):
    s.group("Fountain", parent, (x, 0, z))
    p = join(parent, "Fountain")
    s.solid_cyl("Basin", p, (0, 0.4, 0), 2.5, 2.7, 0.8, STONE, 12)
    s.cyl("Water", p, (0, 0.78, 0), 2.2, 2.2, 0.06, WATER, 12, True)
    s.cyl("Column", p, (0, 1.5, 0), 0.3, 0.4, 1.6, STONE, 8)
    s.cyl("UpperBowl", p, (0, 2.3, 0), 1.0, 0.5, 0.3, STONE, 10)
    s.sphere("Orb", p, (0, 2.85, 0), 0.4, (0.5, 0.8, 1.0), True, 8, 4)
    s.omni("Glow", p, (0, 3.2, 0), (0.5, 0.8, 1.0), 0.8, 7.0)


def mountains(s):
    """Two staggered rows of peaks outside the world's edge, hiding it."""
    rng = random.Random(23)
    s.group("Backdrop", ".")
    spots = []
    for row, (dist, step) in enumerate([(590, 95), (730, 130)]):
        for k in range(-dist, dist + 1, step):
            for x, z in ((k, -dist), (k, dist), (-dist, k), (dist, k)):
                spots.append((row, x + rng.uniform(-25, 25), z + rng.uniform(-25, 25)))
    for i, (row, x, z) in enumerate(spots):
        r = rng.uniform(70, 105) * (1 + 0.3 * row)
        h = rng.uniform(80, 140) * (1 + 0.5 * row)
        s.cyl("Peak%d" % i, "Backdrop", (x, h / 2 - 20, z), 0.0, r, h, MOUNTAIN, 5)
        s.cyl("Snow%d" % i, "Backdrop", (x, 0.825 * h - 20, z), 0.0, r * 0.37, h * 0.35, SNOW, 5)


def zone_sign(s, name, parent, x, z, title, levels):
    """Wooden post with a board and a camera-facing label: area name and wild level range."""
    s.node(name, "Node3D", parent, {"transform": xform_rys(x, ground(x, z), z, 90)})  # board faces travellers from town
    path = join(parent, name)
    s.cyl("Post", path, (0, 1.1, 0), 0.09, 0.11, 2.2, SIGN_WOOD, 6)
    s.box("Board", path, (0, 2.0, 0), (1.9, 0.75, 0.1), SIGN_WOOD)
    s.label3d("Label", path, (0, 2.75, 0), "%s\\n%s" % (title, levels), 48, (1.0, 0.9, 0.62), 0.012)
    s.nodes[-1] += "\nbillboard = 1"


def dead_tree(s, name, parent, x, z, yaw, sc):
    """Leafless primitive tree for Thornreach: trunk plus two angled branches (no model, no collider)."""
    s.node(name, "Node3D", parent, {"transform": xform_rys(x, ground(x, z), z, yaw, sc)})
    path = join(parent, name)
    s.cyl("Trunk", path, (0, 1.3, 0), 0.12, 0.24, 2.6, DEAD_WOOD, 6)
    for i, (roll, h, side) in enumerate([(-38, 2.0, 1), (44, 2.4, -1)]):
        s.node("Branch%d" % i, "MeshInstance3D", path, {
            "transform": xform_rz(side * 0.42, h + 0.35, 0, roll),
            "mesh": 'SubResource("%s")' % s.sub("CylinderMesh", {
                "top_radius": f(0.03), "bottom_radius": f(0.09), "height": f(1.3),
                "radial_segments": "5", "rings": "1"}),
            "material_override": 'SubResource("%s")' % s.material(DEAD_WOOD),
        })


def wild_areas(s, rng, r_grass, r_tree):
    """Three wild areas east of the gate, each with its own WildZoneData, grass tint, sign and props."""
    s.group("WildZone")
    all_patches = [p for zone in ZONES for p in zone["patches"]]

    def blocked(x, z, margin):
        for _, pos, size in all_patches:
            if abs(x - pos[0]) < size[0] / 2 + margin and abs(z - pos[2]) < size[2] / 2 + margin:
                return True
        return abs(z) < 4

    def spot(zone, margin):
        lo, hi = zone["x"]
        for _ in range(400):
            x, z = rng.uniform(lo + 1, hi - 1), rng.uniform(-32, 32)
            if not blocked(x, z, margin):
                return x, z
        return None

    counter = {"tree": 0, "rock": 0, "decor": 0, "dead": 0}

    def tree(x, z, sc):
        i = counter["tree"]
        s.node("WildTree%d" % i, None, "WildZone", {"transform": xform_s(x, ground(x, z), z, sc)}, instance=r_tree)
        tree_variant(s, "WildZone/WildTree%d" % i, i)
        counter["tree"] += 1

    def boulder(x, z, r):
        rock(s, "Rock%d" % counter["rock"], "WildZone", x, z, r)
        counter["rock"] += 1

    def prop(x, z, asset_id, scale=1.0):
        decor(s, "Decor%d" % counter["decor"], "WildZone", x, z, asset_id, (x * 31 + z * 17) % 360, scale)
        counter["decor"] += 1

    # trees, rocks, (asset_id, count), dead trees per area
    dressing = {
        "goldmeadow_grass": (10, 5, [("flower_yellow", 6), ("flower_red", 4), ("flower_purple", 4), ("bush", 5)], 0),
        "whisperwood": (26, 5, [("mushrooms", 10), ("bush", 6)], 0),
        "thornreach": (4, 18, [], 12),
    }
    for zone in ZONES:
        zid = zone["id"]
        r_zone = s.ext_resource("Resource", "res://resources/zones/%s.tres" % zid)
        lo, hi = zone["x"]
        for name, pos, size in zone["patches"]:
            s.node(name, None, "WildZone", {
                "transform": xform(pos[0], ground(pos[0], pos[2]), pos[2]), "zone_data": 'ExtResource("%s")' % r_zone, "zone_size": vec3(*size),
                "tuft_color": color(zone["tuft"]), "patch_color": color(zone["patch"]),
            }, instance=r_grass)
        zone_sign(s, "Sign_%s" % zid, "WildZone", lo + 2.5, -3.3, zone["name"], zone["levels"])
        trees, rocks, props, dead = dressing[zid]
        for _ in range(trees):
            p = spot(zone, 2)
            if p:
                tree(p[0], p[1], rng.uniform(0.85, 1.6))
        for _ in range(rocks):
            p = spot(zone, 1)
            if p:
                boulder(p[0], p[1], rng.uniform(0.6, 1.8))
        for asset_id, count in props:
            for _ in range(count):
                p = spot(zone, 0.5)
                if p:
                    prop(p[0], p[1], asset_id)
        for _ in range(dead):
            p = spot(zone, 1.5)
            if p:
                dead_tree(s, "DeadTree%d" % counter["dead"], "WildZone", p[0], p[1], rng.uniform(0, 360), rng.uniform(0.9, 1.5))
                counter["dead"] += 1


def build():
    s = SceneBuilder()
    r_main = s.ext_resource("Script", "res://scripts/world/main.gd")
    r_spin = s.ext_resource("Script", "res://scripts/world/spinner.gd")
    r_player = s.ext_resource("PackedScene", "res://scenes/player/player.tscn")
    r_hud = s.ext_resource("PackedScene", "res://scenes/ui/hud.tscn")
    r_battle = s.ext_resource("PackedScene", "res://scenes/ui/battle_ui.tscn")
    r_debug = s.ext_resource("PackedScene", "res://scenes/ui/debug_panel.tscn")
    r_slot = s.ext_resource("PackedScene", "res://scenes/interactables/slot_machine_station.tscn")
    r_shrine = s.ext_resource("PackedScene", "res://scenes/interactables/gacha_shrine.tscn")
    r_grass = s.ext_resource("PackedScene", "res://scenes/world/tall_grass_zone.tscn")
    r_tree = s.ext_resource("PackedScene", "res://scenes/props/lowpoly_tree.tscn")
    s.slot_res = s.ext_resource("Script", "res://scripts/world/model_slot.gd")
    r_party = s.ext_resource("PackedScene", "res://scenes/ui/party_ui.tscn")
    r_merchant = s.ext_resource("PackedScene", "res://scenes/interactables/merchant.tscn")
    r_onboarding = s.ext_resource("PackedScene", "res://scenes/ui/onboarding.tscn")
    r_start = s.ext_resource("PackedScene", "res://scenes/ui/start_menu.tscn")
    r_settings = s.ext_resource("PackedScene", "res://scenes/ui/settings_panel.tscn")
    r_controls = s.ext_resource("PackedScene", "res://scenes/ui/controls_panel.tscn")
    rng = random.Random(11)

    # Environment: blue sky to a warm horizon, light distance fog plus low fog in the valleys, warm sun, cool fill ----------
    sky_mat = s.sub("ProceduralSkyMaterial", {
        "sky_top_color": color((0.21, 0.46, 0.80)),
        "sky_horizon_color": color((0.94, 0.87, 0.71)),
        "sky_curve": "0.2",
        "energy_multiplier": "1.3",
        "ground_horizon_color": color((0.94, 0.87, 0.71)),
        "ground_bottom_color": color((0.32, 0.38, 0.26)),
        "sun_angle_max": "40.0",
    })
    sky = s.sub("Sky", {"sky_material": 'SubResource("%s")' % sky_mat})
    env = s.sub("Environment", {
        "background_mode": "2",
        "sky": 'SubResource("%s")' % sky,
        "ambient_light_source": "2",
        # Exposure: keeps the sunlit plaza under 75% brightness (measured in docs/look-pass-1).
        "ambient_light_color": color((0.62, 0.76, 0.84)),
        "ambient_light_energy": "0.42",
        "tonemap_mode": "2",  # filmic
        "tonemap_exposure": "0.88",
        "tonemap_white": "6.0",
        "fog_enabled": "true",
        "fog_light_color": color((0.77, 0.80, 0.74)),
        "fog_density": "0.0009",
        "fog_aerial_perspective": "0.25",  # distant things take on the sky behind them
        "fog_sky_affect": "0.0",
        "fog_height": "-6.0",
        "fog_height_density": "0.03",
    })

    s.node("Main", "Node3D", None, {"script": 'ExtResource("%s")' % r_main})
    s.node("WorldEnvironment", "WorldEnvironment", ".", {"environment": 'SubResource("%s")' % env})
    s.node("Sun", "DirectionalLight3D", ".", {
        "transform": "Transform3D(-0.866025, -0.433013, 0.25, 0, 0.5, 0.866025, -0.5, 0.75, -0.433013, 0, 12, 0)",
        "light_color": color((1.0, 0.96, 0.84)),
        "light_energy": "0.7",
        "shadow_enabled": "true",
        "directional_shadow_max_distance": "110.0",
    })
    s.node("SpawnPoint", "Marker3D", ".", {"transform": xform(0, 0.5, 10)})

    # Terrain -------------------------------------------------------------
    s.group("Terrain")
    s.node("WorldTerrain", "Node3D", "Terrain", {
        "script": 'ExtResource("%s")' % s.ext_resource("Script", "res://scripts/world/terrain3d_backend.gd")})
    # Below every valley: fills the gap between the world's edge and the mountains.
    s.box("FarGround", "Terrain", (0, -19, 0), (2600, 0.1, 2600), GRASS_FAR)
    plaza_mat = s.sub("StandardMaterial3D", {
        "albedo_texture": 'ExtResource("%s")' % s.ext_resource("Texture2D", "res://assets/terrain/hills/textures/plaza.png"),
        "roughness": "1.0", "uv1_triplanar": "true", "uv1_world_triplanar": "true", "uv1_scale": vec3(0.34, 0.34, 0.34)})
    plaza_mesh = s.sub("BoxMesh", {"material": 'SubResource("%s")' % plaza_mat, "size": vec3(40, 0.06, 32)})
    s.node("TownPlaza", "MeshInstance3D", "Terrain", {
        "transform": xform(0, 0.03, 4), "mesh": 'SubResource("%s")' % plaza_mesh})
    s.node("WorldBounds", "StaticBody3D", "Terrain")
    bounds = [((-508, 20, 0), (2, 120, 1024)), ((507, 20, 0), (2, 120, 1024)),
              ((0, 20, -508), (1024, 120, 2)), ((0, 20, 507), (1024, 120, 2))]
    for i, (pos, size) in enumerate(bounds):
        shape = s.sub("BoxShape3D", {"size": vec3(*size)})
        s.node("Wall%d" % i, "CollisionShape3D", "Terrain/WorldBounds", {
            "transform": xform(*pos), "shape": 'SubResource("%s")' % shape})
    mountains(s)
    for _ in range(112):  # draws the old backdrop used: keeps every tree and rock where it was
        rng.random()

    # Town ------------------------------------------------------------------
    s.group("Town")

    # Tavern (center -10, -12; 10 wide x 14 deep). Door faces +Z.
    s.group("Tavern", "Town")
    t = "Town/Tavern"
    s.box("Floor", t, (-10, 0.04, -12), (9.6, 0.08, 13.6), FLOOR)  # just above the plaza paving
    s.solid_box("WallBack", t, (-10, 2, -19), (10.4, 4, 0.4), PLASTER)
    s.solid_box("WallLeft", t, (-15, 2, -12), (0.4, 4, 14), PLASTER)
    s.solid_box("WallRight", t, (-5, 2, -12), (0.4, 4, 14), PLASTER)
    s.solid_box("WallFrontL", t, (-13.5, 2, -5), (3, 4, 0.4), PLASTER)
    s.solid_box("WallFrontR", t, (-6.5, 2, -5), (3, 4, 0.4), PLASTER)
    s.solid_box("DoorLintel", t, (-10, 3.5, -5), (4, 1, 0.4), TIMBER)
    for i, bx in enumerate([-15, -12, -8, -5]):
        s.box("FrontBeam%d" % i, t, (bx, 2, -4.75), (0.3, 4, 0.2), TIMBER)
    s.box("FrontBeamTop", t, (-10, 3.9, -4.75), (10.6, 0.3, 0.2), TIMBER)
    s.prism("Roof", t, (-10, 5.25, -12), (11.6, 2.5, 15.2), ROOF_RED)
    s.box("Chimney", t, (-7, 6.4, -16), (1.2, 3.4, 1.2), STONE)
    s.box("SignBoard", t, (-10, 4.9, -4.55), (4.2, 1.0, 0.15), GOLD)
    s.label3d("SignText", t, (-10, 4.9, -4.42), "THE GILDED GOBLIN", 56, (0.2, 0.08, 0.02), 0.011)
    s.solid_box("BarCounter", t, (-6.6, 0.6, -13), (1, 1.2, 6), TIMBER)
    for i, pos in enumerate([(-6.2, -17.6), (-5.9, -16.7), (-13.6, -6.2)]):
        barrel(s, "Barrel%d" % i, t, pos[0], pos[1])
    s.omni("LightA", t, (-10, 3.3, -9), (1.0, 0.72, 0.42), 1.4, 9.0)
    s.omni("LightB", t, (-10, 3.3, -15), (1.0, 0.72, 0.42), 1.4, 9.0)
    for i, x in enumerate([-13, -11, -9]):
        s.node("SlotMachine%d" % i, None, t, {"transform": xform(x, 0.04, -18.2)}, instance=r_slot)
    torch(s, "TorchDoorL", "Town", -12.4, -3.6)
    torch(s, "TorchDoorR", "Town", -7.6, -3.6)
    crate(s, "CrateA", "Town", -3.6, -3.4)
    crate(s, "CrateB", "Town", -3.5, -2.3)
    barrel(s, "BarrelFront", "Town", -16.3, -3.8)

    # Plaza: fountain, shrine, banners
    fountain(s, "Town", 0, 3)
    s.node("GachaShrine", None, "Town", {"transform": xform(11, 0, -3)}, instance=r_shrine)
    # Merchant stall west of the fountain, counter facing it (+X).
    s.node("Merchant", None, "Town", {"transform": xform_rys(-10.5, 0, 4, 90)}, instance=r_merchant)
    banner(s, "BannerA", "Town", -7, 8)
    banner(s, "BannerB", "Town", 7, 8)
    banner(s, "BannerGateN", "Town", 24, -6, ROOF_BLUE)
    banner(s, "BannerGateS", "Town", 24, 6, ROOF_BLUE)

    # Houses and windmill
    house(s, "HouseA", "Town", 7, -17, 6, 3.6, 6, PLASTER, ROOF_BLUE)
    house(s, "HouseB", "Town", 17, -13, 5, 3.2, 6, PLASTER, ROOF_THATCH)
    house(s, "HouseC", "Town", -22, 9, 6, 3.4, 5, PLASTER, ROOF_RED)
    house(s, "HouseD", "Town", -20, 18, 5, 3.2, 5, PLASTER, ROOF_THATCH)
    windmill(s, "Town", -24, -26, r_spin)

    village_dressing(s)

    # Lamp posts
    for i, (x, z) in enumerate([(-6, 14), (6, 14), (-14, 6), (14, 6)]):
        torch(s, "Lamp%d" % i, "Town", x, z)

    # Gate to the wilds
    s.solid_box("GatePostN", "Town", (24, 2, -3.5), (1, 4, 1), STONE)
    s.solid_box("GatePostS", "Town", (24, 2, 3.5), (1, 4, 1), STONE)
    s.box("GateBeam", "Town", (24, 4.3, 0), (1.3, 0.6, 8.2), TIMBER)
    s.prism("GateCapN", "Town", (24, 4.6, -3.5), (1.4, 0.8, 1.4), STONE_DARK)
    s.prism("GateCapS", "Town", (24, 4.6, 3.5), (1.4, 0.8, 1.4), STONE_DARK)
    torch(s, "TorchGateN", "Town", 22.8, -2.6)
    torch(s, "TorchGateS", "Town", 22.8, 2.6)
    fence(s, "FenceN", "Town", 26, 40, -2.8)
    fence(s, "FenceS", "Town", 26, 40, 2.8)

    # Town trees
    placed = attempts = 0
    while placed < 14 and attempts < 500:
        attempts += 1
        x, z = rng.uniform(-32, 32), rng.uniform(-32, 32)
        if -18 < x < -3 and -21 < z < -3:
            continue
        if abs(x) < 15 and 0 < z < 20:
            continue
        if 3 < x < 22 and -22 < z < 2:
            continue
        if x > 20 and abs(z) < 7:
            continue
        if -28 < x < -17 and 4 < z < 22:
            continue
        if -30 < x < -18 and -32 < z < -20:
            continue
        sc = rng.uniform(0.9, 1.3)
        s.node("TownTree%d" % placed, None, "Town", {"transform": xform_s(x, 0, z, sc)}, instance=r_tree)
        tree_variant(s, "Town/TownTree%d" % placed, placed)
        placed += 1

    # Wild areas --------------------------------------------------------------
    wild_areas(s, rng, r_grass, r_tree)
    # One MobSpawner per zone; it only spawns when the zone's WildZoneData has world_combat on.
    r_spawner = s.ext_resource("Script", "res://scripts/combat/mob_spawner.gd")
    for zone in ZONES:
        s.node("MobSpawner_%s" % zone["id"], "Node3D", "WildZone",
               {"script": 'ExtResource("%s")' % r_spawner, "zone_id": '&"%s"' % zone["id"]})
    s.group("TeleportPoints")
    for name, pos in [("Town", (0, 0.5, 10)), ("Goldmeadow", (40, 0.5, 0)),
                      ("Whisperwood", (68, 0.5, 0)), ("Thornreach", (96, 0.5, 0))]:
        s.node(name, "Marker3D", "TeleportPoints", {"transform": xform(pos[0], pos[1] + ground(pos[0], pos[2]), pos[2])})

    s.node("Scatter", "Node3D", ".",
           {"script": 'ExtResource("%s")' % s.ext_resource("Script", "res://scripts/world/world_scatter.gd")})

    # Player + UI -------------------------------------------------------------
    s.node("Player", None, ".", {"transform": xform(0, 1, 10)}, instance=r_player)
    s.node("HUD", None, ".", None, instance=r_hud)
    s.node("BattleUI", None, ".", None, instance=r_battle)
    s.node("DebugPanel", None, ".", None, instance=r_debug)
    s.node("PartyUI", None, ".", None, instance=r_party)
    s.node("Onboarding", None, ".", None, instance=r_onboarding)
    # Start/pause menu, then its panels (later siblings get Esc first, so a panel closes before the menu).
    s.node("StartMenu", None, ".", None, instance=r_start)
    s.node("SettingsPanel", None, ".", None, instance=r_settings)
    s.node("ControlsPanel", None, ".", None, instance=r_controls)
    # World combat last: its input handlers run first (Esc clears a target before the pause menu sees it).
    r_combat = s.ext_resource("Script", "res://scripts/combat/world_combat.gd")
    s.node("WorldCombat", "Node", ".", {"script": 'ExtResource("%s")' % r_combat})
    r_combat_hud = s.ext_resource("Script", "res://scripts/ui/combat_hud.gd")
    s.node("CombatHUD", "CanvasLayer", ".", {"script": 'ExtResource("%s")' % r_combat_hud})
    return s.render()


if __name__ == "__main__":
    out_path = os.path.join(ROOT, "scenes", "main.tscn")
    with open(out_path, "w", newline="\n") as fh:
        fh.write(build())
    print("Wrote", out_path)
