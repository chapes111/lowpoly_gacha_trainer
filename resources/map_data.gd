class_name MapData
extends Resource
## One map of the world: its scene, terrain, bounds, rules (safe zones, scatter), baked textures (world map and
## minimap), areas and points of interest. Written by tools/generate_quests.py from the map's config
## (tools/maps/<id>.py) into resources/maps/<id>.tres and found through CreatureDB.get_map. The shell's MapManager
## loads the map's scene; the minimap and the world map draw whatever MapData they are given.

enum Kind { ROUTE, TOWN, DUNGEON }

@export var id: StringName
@export var display_name: String = ""
@export var kind: Kind = Kind.ROUTE
## The banner's name inside the map's safe zone ("Goldmeadow Village").
@export var town_name: String = ""
## scenes/maps/<id>.tscn (tools/generate_world.py).
@export_file("*.tscn") var scene_path: String = ""
## Folder of the terrain data (tools/generate_heightmap.py, tools/bake_terrain3d.tscn) and the Terrain3D ground scene.
@export_dir var terrain_dir: String = ""
@export_file("*.tscn") var ground_scene: String = ""
## Where a whiteout, a fall or a new game puts the trainer.
@export var spawn: Vector3 = Vector3(0.0, 0.5, 10.0)
## Safe zones, each (centre x, centre z, radius, east edge x): no aggro, no engaging; chasing mobs evade at the edge.
@export var safe_zones: PackedVector4Array = PackedVector4Array()
## WorldScatter: trees and rocks within scatter_half of the centre, clear of these circles (x, z, radius) and
## boxes (x0, z0, x1, z1).
@export var scatter_half: float = 500.0
@export var scatter_clear_circles: PackedVector3Array = PackedVector3Array()
@export var scatter_clear_boxes: PackedVector4Array = PackedVector4Array()
## World x/z of the texture's top-left (north-west) and bottom-right corners. The image top is north (-Z).
@export var world_min: Vector2 = Vector2(-512.0, -512.0)
@export var world_max: Vector2 = Vector2(512.0, 512.0)
## The world map's texture: the painted map (tools/bake_map.py). Missing file = a plain parchment colour.
@export_file("*.png", "*.webp") var texture_path: String = ""
## The minimap's texture: an orthographic render of the world (tools/bake_map.py --render). Empty or missing = the
## world map's texture.
@export_file("*.png", "*.webp") var minimap_texture_path: String = ""
## AreaData ids on this map; empty = every area whose map_id is this map's id.
@export var area_ids: Array[StringName] = []
@export var pois: Array[MapPoi] = []
## Ways to other maps (Route 1's east gate to Larkhaven, ...).
@export var gates: Array[GateData] = []
## Named places without wild creatures (the zone banner shows them): circles (x, z, radius) and their names.
@export var place_circles: PackedVector3Array = PackedVector3Array()
@export var place_names: PackedStringArray = PackedStringArray()
## Terrain3D collision: built only within this many metres of the camera (DYNAMIC_GAME, the default for every map); 0
## builds it for the whole map at once (FULL_GAME, Route 1 only). tools/bake_terrain3d.gd writes it into the ground
## scene. Keep it above CombatConfig.CAMP_SLEEP_RADIUS. Why: docs/spikes/terrain.md, "Problems found", item 5.
@export var terrain_collision_radius: int = 192
## The map's level range (lowest, highest) for a map without wild areas (a dungeon); zero = read from the areas.
@export var band: Vector2i = Vector2i.ZERO
## The square the world map shows, in world x/z; empty = the whole map. Game bounds stay world_min/max.
@export var view: Rect2 = Rect2()

var _texture: Texture2D = null
var _texture_loaded: bool = false
var _minimap_texture: Texture2D = null
var _minimap_loaded: bool = false


func size() -> Vector2:
	return world_max - world_min


## What the world map shows: `view`, else the whole map.
func view_rect() -> Rect2:
	return view if view.has_area() else Rect2(world_min, size())


func get_gate(gate_id: StringName) -> GateData:
	for gate: GateData in gates:
		if gate.id == gate_id:
			return gate
	return null


## "Lv 18–20": the lowest and highest level of the map's areas ("" for a map without wild areas).
## The named place (no wild creatures, e.g. "Eastwatch Post") around `pos`, or "".
func place_at(pos: Vector3) -> String:
	for i: int in mini(place_circles.size(), place_names.size()):
		var c: Vector3 = place_circles[i]
		if Vector2(pos.x - c.x, pos.z - c.y).length() < c.z:
			return place_names[i]
	return ""


func level_band() -> String:
	var lo: int = band.x
	var hi: int = band.y
	for area: AreaData in get_areas():
		lo = area.min_level if lo == 0 else mini(lo, area.min_level)
		hi = maxi(hi, area.max_level)
	return "" if hi == 0 else "Lv %d–%d" % [lo, hi]


## The map's name with its level band: "Larkhaven, Lv 18–20" (the gate confirm and tooltips).
func title_with_band() -> String:
	var band := level_band()
	return display_name if band.is_empty() else "%s, %s" % [display_name, band]


func is_safe(pos: Vector3) -> bool:
	for zone: Vector4 in safe_zones:
		if pos.x < zone.w and Vector2(pos.x - zone.x, pos.z - zone.y).length() < zone.z:
			return true
	return false


## WorldScatter may put a tree or rock here: inside scatter_half and clear of the town, the gate field and the path.
func is_scatter_clear(x: float, z: float) -> bool:
	if absf(x) >= scatter_half or absf(z) >= scatter_half:
		return false
	for c: Vector3 in scatter_clear_circles:
		if Vector2(x - c.x, z - c.y).length() <= c.z:
			return false
	for b: Vector4 in scatter_clear_boxes:
		if x > b.x and x < b.z and z > b.y and z < b.w:
			return false
	return true


## The baked texture, or null when its file is missing (callers draw a plain background).
func get_texture() -> Texture2D:
	if not _texture_loaded:
		_texture_loaded = true
		if not texture_path.is_empty() and ResourceLoader.exists(texture_path):
			_texture = load(texture_path) as Texture2D
	return _texture


## The minimap's texture; the world map's when it has none of its own (null when neither file exists).
func get_minimap_texture() -> Texture2D:
	if not _minimap_loaded:
		_minimap_loaded = true
		if not minimap_texture_path.is_empty() and ResourceLoader.exists(minimap_texture_path):
			_minimap_texture = load(minimap_texture_path) as Texture2D
	return _minimap_texture if _minimap_texture != null else get_texture()


func get_areas() -> Array[AreaData]:
	var out: Array[AreaData] = []
	for area: AreaData in CreatureDB.get_areas(id):
		if area_ids.is_empty() or area_ids.has(area.id):
			out.append(area)
	return out


func get_poi(poi_id: StringName) -> MapPoi:
	for poi: MapPoi in pois:
		if poi.id == poi_id:
			return poi
	return null
