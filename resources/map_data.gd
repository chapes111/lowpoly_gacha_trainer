class_name MapData
extends Resource
## One map of the world (Route 1 today): its bounds, baked textures (world map and minimap), areas and points of interest. The minimap and the
## world map draw whatever MapData they are given, so a new map is a new .tres plus its baked textures
## (resources/maps/<id>.tres, found through CreatureDB.get_map).

@export var id: StringName
@export var display_name: String = ""
## World x/z of the texture's top-left (north-west) and bottom-right corners. The image top is north (-Z).
@export var world_min: Vector2 = Vector2(-512.0, -512.0)
@export var world_max: Vector2 = Vector2(512.0, 512.0)
## The world map's texture: the painted map (tools/bake_map.py). Missing file = a plain parchment colour.
@export_file("*.png", "*.webp") var texture_path: String = ""
## The minimap's texture: an orthographic render of the world (tools/bake_map.py --render). Empty or missing = the
## world map's texture.
@export_file("*.png", "*.webp") var minimap_texture_path: String = ""
## AreaData ids on this map; empty = every area in CreatureDB.
@export var area_ids: Array[StringName] = []
@export var pois: Array[MapPoi] = []

var _texture: Texture2D = null
var _texture_loaded: bool = false
var _minimap_texture: Texture2D = null
var _minimap_loaded: bool = false


func size() -> Vector2:
	return world_max - world_min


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
	for area: AreaData in CreatureDB.get_areas():
		if area_ids.is_empty() or area_ids.has(area.id):
			out.append(area)
	return out


func get_poi(poi_id: StringName) -> MapPoi:
	for poi: MapPoi in pois:
		if poi.id == poi_id:
			return poi
	return null
