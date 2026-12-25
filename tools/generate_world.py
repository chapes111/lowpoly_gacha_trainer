#!/usr/bin/env python3
"""Generates the game's scenes from the map configs (tools/maps/<id>.py) and the building kit (tools/worldkit.py):

    python3 tools/generate_world.py [--map route1]   # scenes/maps/<id>.tscn and scenes/main.tscn

scenes/maps/<id>.tscn is one map: light and sky, terrain, town, wild areas, quest givers, teleport points and
scatter. scenes/main.tscn is the shell that stays loaded: the player, the HUD and menus, quest manager, world combat,
the mob spawner and the MapManager, which holds the current map (Route 1 at start) as its "Map" node.
Don't hand-edit either: rerun this script (after tools/generate_heightmap.py, tools/bake_terrain3d.tscn,
tools/generate_camps.py and tools/generate_quests.py if those changed).
Art direction: golden-hour light, saturated painterly palette, timber-and-stone buildings with
steep roofs, torches, banners, a windmill and misty mountains (classic-MMO fantasy mood).
"""
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import maplib  # noqa: E402
import generate_camps as camps  # noqa: E402
from worldkit import (  # noqa: E402
    GRASS_FAR, ROOF_BLUE, TIMBER, SceneBuilder, area_edge, banner, barrel, color, crate, ground, join, math, mountains,
    solid_prop, torch, vec3, wild_areas, xform, xform_rys, HUB_PROPS, gate)

M = maplib.load()
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_MAP = maplib.DEFAULT_MAP


def quest_hubs(s):
    """Quest givers (QuestGiver + NpcData from tools/generate_quests.py) and a few props at each hub."""
    import generate_quests as quests  # noqa: E402
    r_giver = s.ext_resource("Script", "res://scripts/quests/quest_giver.gd")
    spots = quests.hub_spots()
    npcs = quests.npc_positions(spots)
    s.group("Quests")
    for name, _, on_path, members, kind in quests.HUBS:
        hx, hy, hz = spots[name]
        node = "Hub_" + name.replace(" ", "")
        # Givers face the town gate (the village's face the player's start).
        tx, tz = (M.SPAWN[0], M.SPAWN[2]) if on_path is None else M.GIVERS_FACE
        yaw = math.degrees(math.atan2(tx - hx, tz - hz))
        s.node(node, "Node3D", "Quests", {"transform": xform_rys(hx, hy, hz, yaw)})
        hub = join("Quests", node)
        for npc_id, dx, dz in members:
            x, y, z, _ = npcs[npc_id]
            s.node("Giver_" + npc_id, "Area3D", hub, {
                "transform": xform(dx, y - hy, dz), "script": 'ExtResource("%s")' % r_giver,
                "npc": 'ExtResource("%s")' % s.ext_resource("Resource", "res://resources/npcs/%s.%s.tres" % (quests.MAP, npc_id))})
        c, sn = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))
        for i, (helper, dx, dz) in enumerate(HUB_PROPS[kind]):
            wx, wz = hx + dx * c + dz * sn, hz - dx * sn + dz * c  # local -> world, for the ground height
            s.group("Prop%d" % i, hub, (dx, ground(wx, wz) - hy if on_path is not None else 0.0, dz))
            p = join(hub, "Prop%d" % i)
            if helper == "crate":
                crate(s, "Crate", p, 0, 0)
            elif helper == "barrel":
                barrel(s, "Barrel", p, 0, 0)
            elif helper == "torch":
                torch(s, "Torch", p, 0, 0)
            elif helper == "banner":
                banner(s, "Banner", p, 0, 0, ROOF_BLUE)
            elif helper == "log_stack":
                solid_prop(s, "Logs", p, 0, 0, 0, "log_stack", (1.25, 1.05, 2.1), TIMBER)


def light_settings(s, lights):
    """The map's own light and fog settings (tools/maps/<id>.py LIGHTS): a MapLight node holds one Environment per
    setting and applies the chosen one to WorldEnvironment, the sun and the characters' fill light."""
    props = {"script": 'ExtResource("%s")' % s.ext_resource("Script", "res://scripts/world/map_light.gd")}
    for name, l in lights.items():
        sky_mat = s.sub("ProceduralSkyMaterial", {
            "sky_top_color": color(l["sky_top"]), "sky_horizon_color": color(l["sky_horizon"]), "sky_curve": "0.2",
            "ground_horizon_color": color(l["sky_horizon"]), "ground_bottom_color": color(l["fog"])})
        env = s.sub("Environment", {
            "background_mode": "2", "sky": 'SubResource("%s")' % s.sub("Sky", {"sky_material": 'SubResource("%s")' % sky_mat}),
            "ambient_light_source": "2", "ambient_light_color": color(l["ambient"]),
            "ambient_light_energy": "%g" % l["ambient_energy"], "tonemap_mode": "2",
            "tonemap_exposure": "%g" % l["exposure"], "tonemap_white": "6.0", "fog_enabled": "true",
            "fog_light_color": color(l["fog"]), "fog_density": "%g" % l["fog_density"], "fog_sky_affect": "0.6"})
        props["%s_environment" % name] = 'SubResource("%s")' % env
        props["%s_sun_color" % name] = color(l["sun"])
        props["%s_sun_energy" % name] = "%g" % l["sun_energy"]
        props["%s_character_energy" % name] = "%g" % l["character_energy"]
    s.node("MapLight", "Node", ".", props)


def build_map():
    """scenes/maps/<id>.tscn: everything of one map."""
    s = SceneBuilder()
    r_root = s.ext_resource("Script", "res://scripts/map/map_root.gd")
    r_spin = s.ext_resource("Script", "res://scripts/world/spinner.gd")
    r_slot = s.ext_resource("PackedScene", "res://scenes/interactables/slot_machine_station.tscn")
    r_shrine = s.ext_resource("PackedScene", "res://scenes/interactables/gacha_shrine.tscn")
    r_grass = s.ext_resource("PackedScene", "res://scenes/world/tall_grass_zone.tscn")
    r_tree = s.ext_resource("PackedScene", "res://scenes/props/lowpoly_tree.tscn")
    s.slot_res = s.ext_resource("Script", "res://scripts/world/model_slot.gd")
    r_merchant = s.ext_resource("PackedScene", "res://scenes/interactables/merchant.tscn")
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

    lights = getattr(M, "LIGHTS", None)
    s.node(M.ID.capitalize(), "Node3D", None, {"script": 'ExtResource("%s")' % r_root, "map_id": '&"%s"' % M.ID})
    s.node("WorldEnvironment", "WorldEnvironment", ".", {"environment": 'SubResource("%s")' % env})
    s.node("Sun", "DirectionalLight3D", ".", {
        "transform": "Transform3D(-0.866025, -0.433013, 0.25, 0, 0.5, 0.866025, -0.5, 0.75, -0.433013, 0, 12, 0)",
        "light_color": color((1.0, 0.96, 0.84)),
        "light_energy": "0.7",
        "shadow_enabled": "true",
        "directional_shadow_max_distance": "110.0",
    })
    s.node("SpawnPoint", "Marker3D", ".", {"transform": xform(*M.SPAWN)})
    if lights:
        light_settings(s, lights)

    # Terrain -------------------------------------------------------------
    s.group("Terrain")
    s.node("WorldTerrain", "Node3D", "Terrain", {
        "script": 'ExtResource("%s")' % s.ext_resource("Script", "res://scripts/world/terrain3d_backend.gd")})
    # Below every valley: fills the gap between the world's edge and the mountains.
    s.box("FarGround", "Terrain", (0, -19, 0), (2600, 0.1, 2600), GRASS_FAR)
    if hasattr(M, "plaza"):  # the map paves its own square (a shaped one)
        M.plaza(s)
    else:
        plaza_mat = s.sub("StandardMaterial3D", {
            "albedo_texture": 'ExtResource("%s")' % s.ext_resource("Texture2D", "res://assets/terrain/hills/textures/plaza.png"),
            "roughness": "1.0", "uv1_scale": vec3(M.PLAZA[2] * 0.34, M.PLAZA[3] * 0.34, 1)})
        plaza_mesh = s.sub("PlaneMesh", {"material": 'SubResource("%s")' % plaza_mat,
                                         "size": "Vector2(%g, %g)" % (M.PLAZA[2], M.PLAZA[3])})
        s.node("TownPlaza", "MeshInstance3D", "Terrain", {
            "transform": xform(M.PLAZA[0], 0.06, M.PLAZA[1]), "mesh": 'SubResource("%s")' % plaza_mesh})
    s.node("WorldBounds", "StaticBody3D", "Terrain")
    h, n = M.SIZE // 2, M.SIZE  # walls just inside the heightmap's edge
    bounds = [((-h + 4, 20, 0), (2, 120, n)), ((h - 5, 20, 0), (2, 120, n)),
              ((0, 20, -h + 4), (n, 120, 2)), ((0, 20, h - 5), (n, 120, 2))]
    for i, (pos, size) in enumerate(bounds):
        shape = s.sub("BoxShape3D", {"size": vec3(*size)})
        s.node("Wall%d" % i, "CollisionShape3D", "Terrain/WorldBounds", {
            "transform": xform(*pos), "shape": 'SubResource("%s")' % shape})
    if getattr(M, "BACKDROP", True):
        mountains(s)
    for _ in range(112):  # draws the old backdrop used: keeps every tree and rock where it was
        rng.random()

    # Town ------------------------------------------------------------------
    M.build_town(s, rng, {"slot": r_slot, "shrine": r_shrine, "merchant": r_merchant, "tree": r_tree, "spin": r_spin})

    # Wild areas --------------------------------------------------------------
    wild_areas(s, rng, r_grass, r_tree)
    s.group("TeleportPoints")
    for name, (x, z) in [("Town", (M.SPAWN[0], M.SPAWN[2]))] + [(a[1], area_edge(a, 4.0)) for a in camps.AREAS]:
        s.node(name, "Marker3D", "TeleportPoints", {"transform": xform(x, 0.5 + ground(x, z), z)})

    quest_hubs(s)
    if M.GATES:
        s.group("Gates")
        r_gate = s.ext_resource("Script", "res://scripts/map/gate.gd")
        for gid, name, (gx, gz), _, through, _, _, _, _, _, closed in M.GATES:
            gate(s, "Gates", r_gate, gid, name, gx, gz, through, closed)
    import generate_quests as quests  # noqa: E402
    for name, (x, _, z) in quests.hub_spots().items():
        if name != "Village":  # Town is already there
            s.node(name, "Marker3D", "TeleportPoints", {"transform": xform(x - 4.0, 0.5 + ground(x - 4.0, z), z)})

    s.node("Scatter", "Node3D", ".",
           {"script": 'ExtResource("%s")' % s.ext_resource("Script", "res://scripts/world/world_scatter.gd")})

    return s.render()


def build_shell(first_map):
    """scenes/main.tscn: what stays loaded while maps come and go, with `first_map` as the starting "Map"."""
    s = SceneBuilder()
    r_main = s.ext_resource("Script", "res://scripts/world/main.gd")
    r_map = s.ext_resource("PackedScene", first_map.SCENE)
    r_player = s.ext_resource("PackedScene", "res://scenes/player/player.tscn")
    r_hud = s.ext_resource("PackedScene", "res://scenes/ui/hud.tscn")
    r_battle = s.ext_resource("PackedScene", "res://scenes/ui/battle_ui.tscn")
    r_debug = s.ext_resource("PackedScene", "res://scenes/ui/debug_panel.tscn")
    r_party = s.ext_resource("PackedScene", "res://scenes/ui/party_ui.tscn")
    r_onboarding = s.ext_resource("PackedScene", "res://scenes/ui/onboarding.tscn")
    r_start = s.ext_resource("PackedScene", "res://scenes/ui/start_menu.tscn")
    r_settings = s.ext_resource("PackedScene", "res://scenes/ui/settings_panel.tscn")
    r_controls = s.ext_resource("PackedScene", "res://scenes/ui/controls_panel.tscn")
    s.node("Main", "Node3D", None, {"script": 'ExtResource("%s")' % r_main})
    # The map first: its nodes are ready (terrain registered, scatter placed) before the shell's.
    s.node("Map", None, ".", None, instance=r_map)
    s.node("MapManager", "Node", ".",
           {"script": 'ExtResource("%s")' % s.ext_resource("Script", "res://scripts/map/map_manager.gd")})
    s.node("MobSpawner", "Node3D", ".",
           {"script": 'ExtResource("%s")' % s.ext_resource("Script", "res://scripts/combat/mob_spawner.gd")})

    # Player + UI -------------------------------------------------------------
    s.node("Player", None, ".", {"transform": xform(first_map.SPAWN[0], 1, first_map.SPAWN[2])}, instance=r_player)
    s.node("HUD", None, ".", None, instance=r_hud)
    s.node("BattleUI", None, ".", None, instance=r_battle)
    s.node("DebugPanel", None, ".", None, instance=r_debug)
    s.node("PartyUI", None, ".", None, instance=r_party)
    s.node("Onboarding", None, ".", None, instance=r_onboarding)
    # Start/pause menu, then its panels (later siblings get Esc first, so a panel closes before the menu).
    s.node("StartMenu", None, ".", None, instance=r_start)
    s.node("SettingsPanel", None, ".", None, instance=r_settings)
    s.node("ControlsPanel", None, ".", None, instance=r_controls)
    s.node("WorldMap", "CanvasLayer", ".",
           {"script": 'ExtResource("%s")' % s.ext_resource("Script", "res://scripts/map/world_map.gd")})
    s.node("QuestManager", "Node", ".",
           {"script": 'ExtResource("%s")' % s.ext_resource("Script", "res://scripts/quests/quest_manager.gd")})
    # World combat last: its input handlers run first (Esc clears a target before the pause menu sees it).
    r_combat = s.ext_resource("Script", "res://scripts/combat/world_combat.gd")
    s.node("WorldCombat", "Node", ".", {"script": 'ExtResource("%s")' % r_combat})
    r_combat_hud = s.ext_resource("Script", "res://scripts/ui/combat_hud.gd")
    s.node("CombatHUD", "CanvasLayer", ".", {"script": 'ExtResource("%s")' % r_combat_hud})
    return s.render()


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", newline="\n") as fh:
        fh.write(text)
    print("Wrote", path)


if __name__ == "__main__":
    write(os.path.join(ROOT, M.SCENE.replace("res://", "")), build_map())
    write(os.path.join(ROOT, "scenes", "main.tscn"), build_shell(maplib.load(DEFAULT_MAP)))
