#!/usr/bin/env python3
"""The building kit the world generator and the map configs share: the .tscn SceneBuilder, transforms, colours,
the ground height of the current map (--map, tools/maps/<id>.py), props (torch, banner, barrel, crate, fence, rock),
buildings (house, windmill, fountain), the mountain backdrop, area signs and dressing, and the hub props.
"""
import array
import json
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import generate_camps as camps  # noqa: E402

import maplib  # noqa: E402

M = maplib.load()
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
        folder = os.path.join(ROOT, M.TERRAIN_DIR)
        self.raw = None
        if not os.path.exists(os.path.join(folder, "heightmap.r16")):  # a map without terrain yet: flat ground
            return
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
        if self.raw is None:
            return 0.0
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


def xform_e(x, y, z, yaw=0.0, pitch=0.0, roll=0.0, scale=(1.0, 1.0, 1.0)):
    """Transform turned by yaw (about +Y), then pitch (about +X), then roll (about +Z), all in degrees, then scaled
    per axis (rows of the basis, as xform_rys)."""
    def rot(axis, deg):
        c, n = math.cos(math.radians(deg)), math.sin(math.radians(deg))
        return {"y": [[c, 0, n], [0, 1, 0], [-n, 0, c]], "x": [[1, 0, 0], [0, c, -n], [0, n, c]],
                "z": [[c, -n, 0], [n, c, 0], [0, 0, 1]]}[axis]

    def mul(a, b):
        return [[sum(a[i][k] * b[k][j] for k in range(3)) for j in range(3)] for i in range(3)]
    m = mul(mul(rot("y", yaw), rot("x", pitch)), rot("z", roll))
    m = [[m[i][j] * scale[j] for j in range(3)] for i in range(3)]
    return "Transform3D(%s, %s, %s, %s)" % (", ".join(f(round(v, 6)) for row in m for v in row), f(x), f(y), f(z))


def turn(x, z, yaw_deg, lx, lz):
    """World x, z of the point (lx, lz) in a frame at (x, z) turned yaw_deg (xform_rys): local +Z at yaw 90 is +X."""
    c, n = math.cos(math.radians(yaw_deg)), math.sin(math.radians(yaw_deg))
    return x + c * lx + n * lz, z - n * lx + c * lz


def xform_rz(x, y, z, roll_deg):
    """Transform rolled roll_deg about +Z (rows of the basis)."""
    c, n = math.cos(math.radians(roll_deg)), math.sin(math.radians(roll_deg))
    return "Transform3D(%s, %s, 0, %s, %s, 0, 0, 0, 1, %s, %s, %s)" % (
        f(round(c, 6)), f(round(-n, 6)), f(round(n, 6)), f(round(c, 6)), f(x), f(y), f(z))


# --- wild areas: places, species and grass tints come from tools/generate_camps.py ------------
# What stands around in each kind of area: trees, rocks, dead trees, small props (asset id, count).
DRESSING = {
    "Grass": (8, 3, 0, [("flower_yellow", 6), ("flower_red", 4), ("flower_purple", 4), ("bush", 4)]),
    "Normal": (3, 12, 0, [("flower_yellow", 6), ("bush", 3)]),
    "Water": (4, 4, 0, [("mushrooms", 6), ("bush", 8)]),
    "Electric": (2, 8, 0, [("flower_yellow", 12)]),
    "Fire": (0, 14, 12, []),
    "Fanged beasts": (0, 18, 8, []),
}
DRESSING_BY_ID = {"whisperwood": (26, 5, 0, [("mushrooms", 10), ("bush", 6)]),
                  "old_greenwood": (22, 5, 0, [("mushrooms", 10), ("bush", 6)])}
GRASS_PATCHES = 5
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

    def omni(self, name, parent, pos, col, energy, rng, attenuation=1.0):
        props = {"transform": xform(*pos), "light_color": color(col), "light_energy": f(energy), "omni_range": f(rng)}
        if attenuation != 1.0:
            props["omni_attenuation"] = f(attenuation)
        self.node(name, "OmniLight3D", parent, props)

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

def torch(s, name, parent, x, z, y=0.0, glow=(1.1, 6.5, 1.0), warm=(1.0, 0.6, 0.25)):
    s.group(name, parent, (x, y, z))
    p = join(parent, name)
    s.cyl("Pole", p, (0, 1.1, 0), 0.07, 0.09, 2.2, TIMBER, 6)
    s.cyl("Bowl", p, (0, 2.3, 0), 0.2, 0.12, 0.25, STONE_DARK, 6)
    s.sphere("Flame", p, (0, 2.6, 0), 0.18, FLAME, True, 6, 3, 1.4)
    s.omni("Glow", p, (0, 2.9, 0), warm, *glow)


def banner(s, name, parent, x, z, cloth=CRIMSON, y=0.0):
    s.group(name, parent, (x, y, z))
    p = join(parent, name)
    s.cyl("Pole", p, (0, 2.1, 0), 0.06, 0.08, 4.2, TIMBER, 6)
    s.box("Crossbar", p, (0, 3.95, 0), (1.2, 0.08, 0.08), GOLD)
    s.box("Cloth", p, (0, 3.0, 0.04), (0.95, 1.8, 0.04), cloth)
    s.box("Trim", p, (0, 3.85, 0.06), (0.95, 0.12, 0.05), GOLD)
    s.prism("Tip", p, (0, 2.0, 0.04), (0.95, 0.5, 0.04), cloth)
    s.model_slot(p, "banner", ("Crossbar", "Cloth", "Trim", "Tip"), (0, 3.36, 0.04))


def barrel(s, name, parent, x, z, y=0.0):
    s.solid_cyl(name, parent, (x, 0.45 + y, z), 0.36, 0.4, 0.9, TIMBER, 8)
    s.model_slot(join(parent, name), "barrel", ("Mesh",), (0, -0.45, 0))


def crate(s, name, parent, x, z, y=0.0):
    s.solid_box(name, parent, (x, 0.45 + y, z), (0.9, 0.9, 0.9), (0.55, 0.4, 0.22))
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


def solid_prop(s, name, parent, x, z, yaw, asset_id, size, col, y=0.0):
    """Box collider + box placeholder, replaced visually by a manifest model."""
    s.node(name, "StaticBody3D", parent, {"transform": xform_rys(x, size[1] / 2.0 + y, z, yaw)})
    path = join(parent, name)
    s._mesh_node("Mesh", path, (0, 0, 0), s.sub("BoxMesh", {"size": vec3(*size)}), col)
    s.node("CollisionShape3D", "CollisionShape3D", path, {
        "shape": 'SubResource("%s")' % s.sub("BoxShape3D", {"size": vec3(*size)})})
    s.model_slot(path, asset_id, ("Mesh",), (0, -size[1] / 2.0, 0))


def decor(s, name, parent, x, z, asset_id, yaw=0.0, scale=1.0):
    """Purely decorative model (no collider, no placeholder): absent file = nothing drawn."""
    s.model_slot(parent, asset_id, (), (x, ground(x, z), z), yaw, scale, name=name)


def tree_variant(s, tree_path, index):
    """Every third tree uses the alternative tree model (overrides the instanced ModelSlot)."""
    if index % 3 == 2:
        s.node("ModelSlot", None, tree_path, {"asset_id": '&"tree_alt"'})
        s.nodes[-1] = s.nodes[-1].replace("]\n", ' index="1"]\n', 1)


def house(s, name, parent, x, z, w, h, d, wall, roof, yaw=0.0):
    """A half-timbered house; its door faces local +Z, turned by `yaw` degrees."""
    if yaw:
        s.node(name, "Node3D", parent, {"transform": xform_rys(x, 0, z, yaw)})
    else:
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


HAY = (0.86, 0.72, 0.36)
DOOR_WOOD = (0.3, 0.18, 0.1)
WINDOW_LIT = (1.0, 0.8, 0.45)
WINDOW_DAY = (0.72, 0.84, 0.95)
LEAF = (0.32, 0.52, 0.2)
LEAF_LIGHT = (0.47, 0.64, 0.26)


def box_e(s, name, parent, pos, size, col, yaw=0.0, pitch=0.0, roll=0.0, emissive=False, energy=1.5):
    """A visual box turned by yaw, pitch and roll (xform_e)."""
    s.node(name, "MeshInstance3D", parent, {
        "transform": xform_e(pos[0], pos[1], pos[2], yaw, pitch, roll),
        "mesh": 'SubResource("%s")' % s.sub("BoxMesh", {"size": vec3(*size)}),
        "material_override": 'SubResource("%s")' % s.material(col, emissive, energy)})


def window(s, name, parent, x, y, z, w=0.8, h=0.8, lit=WINDOW_LIT, frame=TIMBER, shutters=None, face=1.0):
    """A window on a wall facing local +Z (face 1) or -Z (face -1): a pane (emissive), a cross frame, optional shutters."""
    dz = 0.04 * face
    box_e(s, name, parent, (x, y, z + dz), (w, h, 0.06), lit, emissive=True, energy=1.1)
    s.box(name + "Bar", parent, (x, y, z + 2 * dz), (w + 0.1, 0.08, 0.05), frame)
    s.box(name + "Mullion", parent, (x, y, z + 2 * dz), (0.08, h + 0.1, 0.05), frame)
    s.box(name + "Sill", parent, (x, y - h / 2 - 0.06, z + 2 * dz), (w + 0.25, 0.1, 0.12), frame)
    if shutters:
        for side in (-1, 1):
            s.box("%sShutter%d" % (name, side + 1), parent, (x + side * (w / 2 + 0.2), y, z + 2 * dz), (0.36, h + 0.05, 0.05), shutters)


def side_window(s, name, parent, x, y, z, d=0.8, h=0.8, lit=WINDOW_LIT, face=1.0):
    """A window on a wall facing local +X (face 1) or -X (face -1)."""
    dx = 0.04 * face
    box_e(s, name, parent, (x + dx, y, z), (0.06, h, d), lit, emissive=True, energy=1.1)
    s.box(name + "Bar", parent, (x + 2 * dx, y, z), (0.05, 0.08, d + 0.1), TIMBER)
    s.box(name + "Mullion", parent, (x + 2 * dx, y, z), (0.05, h + 0.1, 0.08), TIMBER)


def chimney(s, name, parent, x, z, wall_top, roof_h, half_span):
    """A chimney rising out of a gable roof (ridge along local Z, half-width half_span) at local x, z."""
    roof_y = wall_top + roof_h * (1.0 - min(abs(x) / half_span, 1.0))
    top = roof_y + 0.9
    s.box(name, parent, (x, (wall_top + top) / 2.0, z), (0.75, top - wall_top, 0.75), STONE)
    s.box(name + "Cap", parent, (x, top + 0.06, z), (0.95, 0.12, 0.95), STONE_DARK)


def cottage(s, name, parent, x, y, z, yaw, w, h, d, wall, roof, kind="plain", chimneys=1, shutters=None, flowers=()):
    """A house of the kit's style in one of four kinds: plain, two_story (stone ground floor, jettied timber upper),
    porch (a roofed deck by the door) or lean_to (a shed on its +X side). Door on local +Z, turned by yaw; a stone
    plinth below hides uneven ground. `flowers`: asset ids for the window box."""
    s.node(name, "Node3D", parent, {"transform": xform_rys(x, y, z, yaw)})
    p = join(parent, name)
    s.box("Plinth", p, (0, -0.25, 0), (w + 0.3, 0.9, d + 0.3), STONE_DARK)
    if kind == "two_story":
        s.solid_box("Walls", p, (0, h / 2.0, 0), (w, h, d), STONE)
        h2 = h * 0.9
        fw, fd = w + 0.5, d + 0.5
        s.box("Jetty", p, (0, h + 0.09, 0), (fw + 0.2, 0.18, fd + 0.2), TIMBER)
        s.box("Upper", p, (0, h + 0.18 + h2 / 2.0, 0), (fw, h2, fd), wall)
        for i, bx in enumerate((-fw / 2 + 0.06, -fw / 6, fw / 6, fw / 2 - 0.06)):
            s.box("UpBeam%d" % i, p, (bx, h + 0.18 + h2 / 2.0, fd / 2 + 0.03), (0.18, h2, 0.08), TIMBER)
        s.box("UpRail", p, (0, h + 0.18 + h2 * 0.25, fd / 2 + 0.03), (fw, 0.14, 0.08), TIMBER)
        for i, wx in enumerate((-fw / 3, fw / 3)):
            window(s, "UpWindow%d" % i, p, wx, h + 0.18 + h2 * 0.6, fd / 2, 0.7, 0.75, shutters=shutters)
        top = h + 0.18 + h2
        window(s, "Window0", p, -w / 3.2, h * 0.58, d / 2, 0.7, 0.7)
        window(s, "Window1", p, w / 3.2, h * 0.58, d / 2, 0.7, 0.7)
    else:
        s.solid_box("Walls", p, (0, h / 2.0, 0), (w, h, d), wall)
        fw, fd = w, d
        s.box("BeamL", p, (-w / 2 + 0.05, h / 2.0, d / 2 + 0.03), (0.2, h, 0.08), TIMBER)
        s.box("BeamR", p, (w / 2 - 0.05, h / 2.0, d / 2 + 0.03), (0.2, h, 0.08), TIMBER)
        s.box("BeamMid", p, (0, h * 0.72, d / 2 + 0.03), (w, 0.16, 0.08), TIMBER)
        s.box("BeamTop", p, (0, h - 0.08, d / 2 + 0.03), (w, 0.16, 0.08), TIMBER)
        top = h
        window(s, "Window0", p, w / 3.2, h * 0.5, d / 2, 0.75, 0.75, shutters=shutters)
        if w >= 5.5:
            window(s, "Window1", p, -w / 3.2, h * 0.5, d / 2, 0.75, 0.75, shutters=shutters)
    for side in (-1, 1):  # a window on each gable side
        side_window(s, "SideWindow%d" % (side + 1), p, side * fw / 2, top * 0.55 if kind != "two_story" else h * 0.6,
                    0.0, 0.7, 0.7, face=side)
    s.box("Door", p, (0, 0.95, d / 2 + 0.04), (1.0, 1.9, 0.08), DOOR_WOOD)
    s.box("DoorFrame", p, (0, 1.95, d / 2 + 0.06), (1.3, 0.14, 0.1), TIMBER)
    s.box("Step", p, (0, 0.06, d / 2 + 0.35), (1.4, 0.3, 0.6), STONE)
    rh = 0.42 * fw + 0.2
    span = (fw + 1.2) / 2.0
    s.prism("Roof", p, (0, top + rh / 2.0, 0), (fw + 1.2, rh, fd + 1.2), roof)
    s.box("RoofRidge", p, (0, top + rh + 0.04, 0), (0.22, 0.14, fd + 1.3), TIMBER)
    spots = [(fw / 3.2, -fd / 4.0), (-fw / 3.2, fd / 5.0)]
    for i in range(chimneys):
        chimney(s, "Chimney%d" % i, p, spots[i][0], spots[i][1], top, rh, span)
    if kind == "porch":
        s.box("Deck", p, (0, 0.1, d / 2 + 1.0), (w + 0.4, 0.2, 2.0), TIMBER)
        for i, px in enumerate((-w / 2 + 0.15, w / 2 - 0.15)):
            s.cyl("PorchPost%d" % i, p, (px, 1.25, d / 2 + 1.85), 0.09, 0.1, 2.3, TIMBER, 6)
        drop = h * 0.78 - 2.4
        box_e(s, "PorchRoof", p, (0, 2.4 + drop / 2.0, d / 2 + 1.0), (w + 0.6, 0.12, 2.3), roof,
              pitch=math.degrees(math.atan2(drop, 2.0)))
        s.box("PorchRail", p, (-w / 2 + 0.15, 0.7, d / 2 + 1.0), (0.08, 0.08, 1.8), TIMBER)
    elif kind == "lean_to":
        lh = h * 0.62
        s.solid_box("ShedWalls", p, (w / 2 + 1.1, lh / 2.0, -0.2), (2.2, lh, d * 0.75), (0.5, 0.36, 0.22))
        drop = h * 0.85 - lh
        box_e(s, "ShedRoof", p, (w / 2 + 1.25, lh + drop / 2.0 + 0.05, -0.2), (2.7, 0.12, d * 0.75 + 0.4), roof,
              roll=-math.degrees(math.atan2(drop, 2.4)))
        s.box("ShedDoor", p, (w / 2 + 2.22, 0.85, -0.2), (0.06, 1.6, 0.9), DOOR_WOOD)
        solid_prop(s, "ShedLogs", p, w / 2 + 1.1, d * 0.375 + 0.55, 90, "log_stack", (1.25, 1.05, 2.1), TIMBER)
    if flowers:  # a window box under the first window
        wx = w / 3.2 if kind != "two_story" else -w / 3.2
        wy = (h * 0.5 if kind != "two_story" else h * 0.58) - 0.6
        s.box("FlowerBox", p, (wx, wy, d / 2 + 0.2), (0.9, 0.22, 0.28), TIMBER)
        for i, fid in enumerate(flowers[:3]):
            s.model_slot(p, fid, (), (wx - 0.3 + 0.3 * i, wy + 0.1, d / 2 + 0.2), 40.0 * i, 0.7, name="WindowFlower%d" % i)


def fence_line(s, prefix, parent, pts, y_at, step=2.0, closed=False):
    """A fence along the polyline `pts` [(x, z), ...] on the ground (y_at(x, z)): posts every `step` metres, two rails
    sloped to follow the ground, one manifest "fence" model per span."""
    pts = list(pts) + ([pts[0]] if closed else [])
    k = 0
    for (ax, az), (bx, bz) in zip(pts, pts[1:]):
        length = math.hypot(bx - ax, bz - az)
        n = max(1, int(round(length / step)))
        yaw = math.degrees(math.atan2(-(bz - az), bx - ax))
        for i in range(n):
            x0, z0 = ax + (bx - ax) * i / n, az + (bz - az) * i / n
            x1, z1 = ax + (bx - ax) * (i + 1) / n, az + (bz - az) * (i + 1) / n
            y0, y1 = y_at(x0, z0), y_at(x1, z1)
            seg = length / n
            roll = math.degrees(math.atan2(y1 - y0, seg))
            post, low, high = "%sPost%d" % (prefix, k), "%sRailLow%d" % (prefix, k), "%sRailHigh%d" % (prefix, k)
            s.cyl(post, parent, (x0, y0 + 0.55, z0), 0.07, 0.09, 1.1, TIMBER, 6)
            mx, mz, my = (x0 + x1) / 2, (z0 + z1) / 2, (y0 + y1) / 2
            box_e(s, low, parent, (mx, my + 0.45, mz), (seg, 0.1, 0.08), TIMBER, yaw=yaw, roll=roll)
            box_e(s, high, parent, (mx, my + 0.85, mz), (seg, 0.1, 0.08), TIMBER, yaw=yaw, roll=roll)
            s.model_slot(parent, "fence", (post, low, high), (mx, my, mz), yaw, name="%sSeg%d" % (prefix, k))
            k += 1
    if not closed:
        x, z = pts[-1]
        s.cyl("%sPost%d" % (prefix, k), parent, (x, y_at(x, z) + 0.55, z), 0.07, 0.09, 1.1, TIMBER, 6)


def awning_stall(s, name, parent, x, y, z, yaw, cloth, goods=()):
    """A market stall: a counter, four posts and a striped awning sloping towards the front (local +Z), with goods
    (asset ids or primitive kinds "apples", "cabbages", "loaves", "jars") on the counter."""
    s.node(name, "Node3D", parent, {"transform": xform_rys(x, y, z, yaw)})
    p = join(parent, name)
    s.solid_box("Counter", p, (0, 0.45, 0.1), (2.4, 0.9, 0.9), TIMBER)
    s.box("CounterCloth", p, (0, 0.92, 0.1), (2.5, 0.04, 1.0), (0.92, 0.88, 0.76))
    for i, (px, pz, ph) in enumerate(((-1.18, 0.62, 2.2), (1.18, 0.62, 2.2), (-1.18, -0.5, 2.6), (1.18, -0.5, 2.6))):
        s.box("Post%d" % i, p, (px, ph / 2.0, pz), (0.1, ph, 0.1), TIMBER)
    pitch = math.degrees(math.atan2(0.5, 1.4))
    for i in range(5):
        col = cloth if i % 2 == 0 else (0.95, 0.92, 0.82)
        box_e(s, "Awning%d" % i, p, (-1.0 + 0.5 * i, 2.42, 0.1), (0.5, 0.05, 1.6), col, pitch=pitch)
        box_e(s, "Valance%d" % i, p, (-1.0 + 0.5 * i, 2.05, 0.86), (0.5, 0.22, 0.04), col)
    spots = [(-0.75, 0.15), (0.0, 0.0), (0.75, 0.2)]
    for i, kind in enumerate(goods[:3]):
        gx, gz = spots[i]
        if kind in ("apples", "cabbages"):
            col = (0.75, 0.15, 0.1) if kind == "apples" else (0.42, 0.62, 0.25)
            s.box("Basket%d" % i, p, (gx, 1.02, gz), (0.55, 0.16, 0.4), (0.62, 0.45, 0.25))
            for j in range(4):
                s.sphere("Good%d_%d" % (i, j), p, (gx - 0.15 + 0.1 * j, 1.14, gz + (0.06 if j % 2 else -0.06)), 0.09, col)
        elif kind == "loaves":
            for j in range(3):
                s.sphere("Good%d_%d" % (i, j), p, (gx - 0.2 + 0.2 * j, 1.0, gz), 0.12, (0.72, 0.5, 0.25), squash=0.6)
        elif kind == "jars":
            for j in range(3):
                s.cyl("Good%d_%d" % (i, j), p, (gx - 0.18 + 0.18 * j, 1.06, gz), 0.07, 0.08, 0.24,
                      ((0.3, 0.5, 0.75), (0.75, 0.45, 0.2), (0.5, 0.7, 0.35))[j], 8)
        else:
            s.model_slot(p, kind, (), (gx, 0.94, gz), 30.0 * i, 0.6, name="Good%d" % i)


def lantern(s, name, parent, x, y, z, light=True, chain=0.0):
    """A small hanging lantern with its top at y (and a chain `chain` metres up from there), lit by an OmniLight."""
    if chain > 0:
        s.cyl(name + "Chain", parent, (x, y + chain / 2.0, z), 0.015, 0.015, chain, STONE_DARK, 4)
    s.box(name + "Cap", parent, (x, y - 0.04, z), (0.28, 0.08, 0.28), STONE_DARK)
    box_e(s, name + "Glass", parent, (x, y - 0.24, z), (0.2, 0.3, 0.2), (1.0, 0.78, 0.4), emissive=True, energy=2.0)
    s.box(name + "Base", parent, (x, y - 0.42, z), (0.26, 0.06, 0.26), STONE_DARK)
    if light:
        s.omni(name + "Light", parent, (x, y - 0.3, z), (1.0, 0.68, 0.36), 1.0, 7.0)


def lantern_post(s, name, parent, x, y, z, yaw=0.0):
    """A post with an arm (local +X) and a lantern hanging from it."""
    s.node(name, "Node3D", parent, {"transform": xform_rys(x, y, z, yaw)})
    p = join(parent, name)
    s.cyl("Post", p, (0, 1.45, 0), 0.07, 0.1, 2.9, TIMBER, 6)
    s.box("Arm", p, (0.38, 2.75, 0), (0.85, 0.08, 0.08), TIMBER)
    box_e(s, "Brace", p, (0.2, 2.55, 0), (0.5, 0.06, 0.06), TIMBER, roll=45)
    lantern(s, "Lantern", p, 0.72, 2.6, 0, chain=0.12)


def planter(s, name, parent, x, y, z, w, d, flowers, yaw=0.0, bush=True):
    """A raised wooden planter of soil with flowers (and a bush) in it."""
    s.node(name, "StaticBody3D", parent, {"transform": xform_rys(x, y, z, yaw)})
    p = join(parent, name)
    s._mesh_node("Mesh", p, (0, 0.25, 0), s.sub("BoxMesh", {"size": vec3(w, 0.5, d)}), TIMBER)
    s.node("CollisionShape3D", "CollisionShape3D", p, {"transform": xform(0, 0.25, 0),
           "shape": 'SubResource("%s")' % s.sub("BoxShape3D", {"size": vec3(w, 0.5, d)})})
    s.box("Rim", p, (0, 0.52, 0), (w + 0.1, 0.06, d + 0.1), (0.36, 0.22, 0.12))
    s.box("Soil", p, (0, 0.5, 0), (w - 0.12, 0.04, d - 0.12), (0.3, 0.2, 0.12))
    n = max(2, int(w / 0.4))
    for i in range(n):
        fx = -w / 2 + 0.3 + (w - 0.6) * i / max(n - 1, 1)
        s.model_slot(p, flowers[i % len(flowers)], (), (fx, 0.52, (0.12 if i % 2 else -0.12) * d), 47.0 * i, 0.8,
                     name="Flower%d" % i)
    if bush:
        s.model_slot(p, "bush", (), (0, 0.5, 0), 0.0, 0.55, name="Bush")


def hay_bale(s, name, parent, x, y, z, yaw=0.0):
    s.node(name, "StaticBody3D", parent, {"transform": xform_rys(x, y + 0.32, z, yaw)})
    p = join(parent, name)
    s._mesh_node("Mesh", p, (0, 0, 0), s.sub("BoxMesh", {"size": vec3(1.2, 0.64, 0.75)}), HAY)
    s.node("CollisionShape3D", "CollisionShape3D", p, {
        "shape": 'SubResource("%s")' % s.sub("BoxShape3D", {"size": vec3(1.2, 0.64, 0.75)})})
    for i, bx in enumerate((-0.3, 0.3)):
        s.box("Strap%d" % i, p, (bx, 0, 0), (0.06, 0.66, 0.77), (0.55, 0.4, 0.2))


def notice_board(s, name, parent, x, y, z, yaw=0.0):
    """Two posts, a board under a little roof, pinned notices; faces local +Z."""
    s.node(name, "StaticBody3D", parent, {"transform": xform_rys(x, y, z, yaw)})
    p = join(parent, name)
    s.node("CollisionShape3D", "CollisionShape3D", p, {"transform": xform(0, 1.2, 0),
           "shape": 'SubResource("%s")' % s.sub("BoxShape3D", {"size": vec3(2.0, 2.4, 0.3)})})
    for i, px in enumerate((-0.9, 0.9)):
        s.box("Post%d" % i, p, (px, 1.25, 0), (0.14, 2.5, 0.14), TIMBER)
    s.box("Board", p, (0, 1.55, 0), (1.9, 1.1, 0.1), SIGN_WOOD)
    s.prism("Roof", p, (0, 2.62, 0), (2.3, 0.4, 0.55), ROOF_RED)
    papers = [(-0.55, 1.75, 0.95), (-0.05, 1.6, 0.9), (0.5, 1.78, 0.88), (-0.4, 1.3, 0.92), (0.35, 1.32, 0.97)]
    for i, (px, py, shade) in enumerate(papers):
        box_e(s, "Notice%d" % i, p, (px, py, 0.06), (0.36, 0.42, 0.01), (shade, shade * 0.95, shade * 0.82),
              roll=(-6, 4, -3, 7, -5)[i])
    s.label3d("Label", p, (0, 2.22, 0.07), "NOTICES", 40, (1.0, 0.9, 0.62), 0.01)


def grass_tuft(s, name, parent, x, y, z, rng):
    """Three blades of long grass, leaning a little."""
    s.group(name, parent, (x, y, z))
    p = join(parent, name)
    for i in range(3):
        h = rng.uniform(0.28, 0.5)
        mesh = s.sub("CylinderMesh", {"top_radius": "0", "bottom_radius": f(0.05), "height": f(round(h, 2)),
                                      "radial_segments": "4", "rings": "1"})
        a = i * 2.1 + rng.uniform(-0.4, 0.4)
        s.node("Blade%d" % i, "MeshInstance3D", p, {
            "transform": xform_e(round(math.cos(a) * 0.07, 3), round(h, 2) / 2.0, round(math.sin(a) * 0.07, 3),
                                 round(math.degrees(a), 1), 0.0, round(rng.uniform(8, 18), 1)),
            "mesh": 'SubResource("%s")' % mesh,
            "material_override": 'SubResource("%s")' % s.material(LEAF if i % 2 else LEAF_LIGHT)})


def indoor_area(s, name, parent, pos, size, script_res):
    """A room: inside it the trainer's nameplate hides (scripts/world/indoor_area.gd)."""
    s.node(name, "Area3D", parent, {"transform": xform(*pos), "script": 'ExtResource("%s")' % script_res})
    s.node("CollisionShape3D", "CollisionShape3D", join(parent, name), {
        "shape": 'SubResource("%s")' % s.sub("BoxShape3D", {"size": vec3(*size)})})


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
    """Two staggered rows of peaks outside the map's edge, hiding it."""
    rng = random.Random(23)
    s.group("Backdrop", ".")
    spots = []
    half = M.SIZE // 2
    for row, (dist, step) in enumerate([(half + 78, 95), (half + 218, 130)]):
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
    """Leafless primitive tree for burnt and stony areas: trunk plus two angled branches (no model, no collider)."""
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


def area_edge(area, out=0.0):
    """The point of an area's rim nearest the town gate (plus `out` metres towards it): where travellers arrive."""
    cx, cz, radius = area[3:6]
    dx, dz = M.GATE[0] - cx, M.GATE[1] - cz
    d = math.hypot(dx, dz)
    return round(cx + dx / d * (radius + out), 1), round(cz + dz / d * (radius + out), 1)


def wild_areas(s, rng, r_grass, r_tree):
    """The themed areas: grass to look at, a sign where you arrive, and props. The mobs come from MobSpawner."""
    s.group("WildZone")
    counter = {"tree": 0, "rock": 0, "decor": 0, "dead": 0}

    def spot(area):
        _, _, _, cx, cz, radius = area[:6]
        while True:
            a, r = rng.uniform(0, math.tau), radius * math.sqrt(rng.random())
            x, z = round(cx + r * math.cos(a), 2), round(cz + r * math.sin(a), 2)
            if camps.is_free(ground, x, z):
                return x, z

    for area in camps.AREAS:
        aid, name, theme, _, _, _, (lo, hi), _, tint = area
        for i in range(GRASS_PATCHES):
            x, z = spot(area)
            s.node("Grass_%s_%d" % (aid, i), None, "WildZone", {
                "transform": xform(x, ground(x, z), z), "encounters": "false", "zone_size": vec3(16, 3, 14),
                "tuft_color": color(tint), "patch_color": color([round(c * 0.65, 3) for c in tint]),
            }, instance=r_grass)
        x, z = area_edge(area)
        zone_sign(s, "Sign_%s" % aid, "WildZone", x, z, name, "Lv %d-%d" % (lo, hi))
        trees, rocks, dead, props = DRESSING_BY_ID.get(aid, DRESSING[theme])
        for _ in range(trees):
            x, z = spot(area)
            n = counter["tree"]
            s.node("WildTree%d" % n, None, "WildZone", {"transform": xform_s(x, ground(x, z), z, rng.uniform(0.85, 1.6))}, instance=r_tree)
            tree_variant(s, "WildZone/WildTree%d" % n, n)
            counter["tree"] += 1
        for _ in range(rocks):
            x, z = spot(area)
            rock(s, "Rock%d" % counter["rock"], "WildZone", x, z, rng.uniform(0.6, 1.8))
            counter["rock"] += 1
        for asset_id, count in props:
            for _ in range(count):
                x, z = spot(area)
                decor(s, "Decor%d" % counter["decor"], "WildZone", x, z, asset_id, (x * 31 + z * 17) % 360, 1.0)
                counter["decor"] += 1
        for _ in range(dead):
            x, z = spot(area)
            dead_tree(s, "DeadTree%d" % counter["dead"], "WildZone", x, z, rng.uniform(0, 360), rng.uniform(0.9, 1.5))
            counter["dead"] += 1


# Props per hub kind: (helper, dx, dz) behind the givers (local +Z faces the way they look). Small props only: each
# sits on the ground at its own spot (a long fence would sink into a slope).
HUB_PROPS = {
    "none": [],
    "farm": [("crate", -3.0, -2.5), ("crate", -2.2, -3.1), ("barrel", 3.2, -2.4), ("log_stack", 0.0, -3.8), ("torch", 2.6, 1.2)],
    "mill": [("crate", 2.8, -2.2), ("barrel", -2.8, -2.0), ("barrel", -3.4, -1.2), ("log_stack", 0.0, -3.5), ("torch", -2.4, 1.4)],
    "camp": [("crate", 2.6, -2.4), ("barrel", -2.6, -2.2), ("banner", 0.0, -3.4), ("torch", 2.4, 1.4)],
    "dock": [("barrel", 2.6, -2.0), ("barrel", 3.2, -2.8), ("crate", -2.8, -2.4), ("torch", -2.4, 1.4)],
    "post": [("banner", -2.2, -2.8), ("banner", 2.2, -2.8), ("crate", 3.0, -1.0), ("torch", -2.8, 1.2)],
    "barricade": [("crate", -3.0, -2.2), ("crate", -2.2, -2.8), ("barrel", 3.0, -2.2), ("crate", 3.6, -1.4), ("torch", 2.6, 1.2)],
}


def label_sign(s, name, parent, x, z, text):
    """A post with a board and a camera-facing label."""
    s.node(name, "Node3D", parent, {"transform": xform(x, ground(x, z), z)})
    path = join(parent, name)
    s.cyl("Post", path, (0, 1.1, 0), 0.09, 0.11, 2.2, SIGN_WOOD, 6)
    s.box("Board", path, (0, 2.0, 0), (1.9, 0.75, 0.1), SIGN_WOOD)
    s.label3d("Label", path, (0, 2.75, 0), text, 48, (1.0, 0.9, 0.62), 0.012)
    s.nodes[-1] += "\nbillboard = 1"


def gate(s, parent, gate_res, gid, name, x, z, through_yaw, closed_text):
    """A gate between maps: the trigger (scripts/map/gate.gd reads its GateData), a stone arch across the road and a
    Barrier of crossed logs that shows while the gate is shut. The arch spans local X; travellers go through along local
    -Z (through_yaw 0 = towards +X), and the barrier stands on the far side."""
    node = "Gate_" + gid
    s.node(node, "Area3D", parent, {"transform": xform_rys(x, ground(x, z), z, through_yaw - 90.0),
                                    "script": 'ExtResource("%s")' % gate_res, "gate_id": '&"%s.%s"' % (M.ID, gid)})
    p = join(parent, node)
    s.group("Arch", p)
    a = join(p, "Arch")
    s.solid_box("PostL", a, (-3.6, 2, 0), (1, 4, 1), STONE)
    s.solid_box("PostR", a, (3.6, 2, 0), (1, 4, 1), STONE)
    s.box("Beam", a, (0, 4.3, 0), (8.4, 0.6, 1.3), TIMBER)
    s.prism("CapL", a, (-3.6, 4.6, 0), (1.4, 0.8, 1.4), STONE_DARK)
    s.prism("CapR", a, (3.6, 4.6, 0), (1.4, 0.8, 1.4), STONE_DARK)
    # The name is carved into the beam, both faces (fixed to the arch: it never floats over the trainer's name).
    for side, (z, yaw) in (("Front", (0.67, 0.0)), ("Back", (-0.67, 180.0))):
        s.label3d("Name" + side, a, (0, 4.3, 0), name, 56, (1.0, 0.9, 0.62), 0.011)
        s.nodes[-1] = s.nodes[-1].replace(xform(0, 4.3, 0), xform_rys(0, 4.3, z, yaw), 1)
    s.group("Barrier", p, (0, 0, -1.2))
    b = join(p, "Barrier")
    s.node("LogA", "MeshInstance3D", b, {"transform": xform_rz(0, 1.0, 0, 18),
                                         "mesh": 'SubResource("%s")' % s.sub("BoxMesh", {"size": vec3(6.6, 0.35, 0.35)}),
                                         "material_override": 'SubResource("%s")' % s.material(TIMBER)})
    s.node("LogB", "MeshInstance3D", b, {"transform": xform_rz(0, 1.0, 0, -18),
                                         "mesh": 'SubResource("%s")' % s.sub("BoxMesh", {"size": vec3(6.6, 0.35, 0.35)}),
                                         "material_override": 'SubResource("%s")' % s.material(TIMBER)})
    if closed_text:  # a board on top of the beam, both faces
        s.box("ClosedBoard", p, (0, 5.55, 0), (6.2, 0.9, 0.15), SIGN_WOOD)
        for side, (z, yaw) in (("Front", (0.09, 0.0)), ("Back", (-0.09, 180.0))):
            s.label3d("Closed" + side, p, (0, 5.55, 0), closed_text, 44, (1.0, 0.8, 0.55), 0.011)
            s.nodes[-1] = s.nodes[-1].replace(xform(0, 5.55, 0), xform_rys(0, 5.55, z, yaw), 1)
