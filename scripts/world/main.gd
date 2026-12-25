extends Node3D
## Shell root (scenes/main.tscn): places the player at the current map's spawn point, wires the HUD prompt and shows
## WoW-style zone banners for the area the player is actually in: an AreaData's name inside its circle, the map's
## town name (MapData.town_name) inside its safe zone, a named place (MapData.place_at) inside its circle, "Wilds"
## elsewhere (in a dungeon: the map's own name).

const WILDS_NAME: String = "Wilds"
## Seconds outside every area before the banner switches to "Wilds" (no flicker on the path).
const WILDS_DELAY: float = 1.5

var _area: String = ""
var _outside_time: float = 0.0
var _last_place: String = ""
## Zone ids entered this session (for the one-time "Entered ..." toast; SaveData is unchanged).
var _visited_zones: Dictionary = {}

@onready var _player: PlayerController = $Player
@onready var _hud: GameHUD = $HUD
@onready var _maps: MapManager = $MapManager


func _ready() -> void:
	_maps.boot_from_save(_player)  # the saved map and spot (old saves, new games: Route 1's spawn)
	_player.prompt_changed.connect(_hud.set_prompt)
	_maps.map_changed.connect(_on_map_changed)
	_player.teleported.connect(_on_teleported)
	_player.respawned.connect(_on_teleported)
	# The welcome toast comes from StartMenu once the boot menu closes (and not during the tutorial).
	print("Slot machine theoretical RTP: %.1f%%" % (SlotMachineLogic.theoretical_rtp() * 100.0))


func _process(delta: float) -> void:
	var area := CreatureDB.area_at(_player.global_position)
	var town: String = MapManager.current().town_name
	var place: String = MapManager.current().place_at(_player.global_position) if area == null else ""
	if area != null:
		_outside_time = 0.0
		_set_area(area.display_name, area.level_text(), area)
	elif not place.is_empty():
		_outside_time = 0.0
		_last_place = place
		_set_area(place, "", null)
	elif CombatConfig.is_safe(_player.global_position):
		_outside_time = 0.0
		_set_area(town, "", null)
	else:
		_outside_time += delta
		if _outside_time >= WILDS_DELAY or _area == town or _area.is_empty() or _area == _last_place:
			var map := MapManager.current()
			_set_area(map.display_name if map.kind == MapData.Kind.DUNGEON else WILDS_NAME, "", null)


## A new map: the banner shows wherever the trainer arrives.
func _on_map_changed(_map: MapData) -> void:
	_area = ""
	_outside_time = 0.0


## A teleport or a whiteout: the old area's name must not linger (it waited WILDS_DELAY before turning to "Wilds").
func _on_teleported() -> void:
	_area = ""
	_outside_time = 0.0


func get_current_area() -> String:
	return _area


func _set_area(area_name: String, subtitle: String, area: AreaData) -> void:
	if area_name == _area:
		return
	_area = area_name
	_hud.show_zone_banner(area_name, subtitle)
	if area == null:
		return
	GameManager.emit_event(&"area_entered", {"area_id": area.id})
	var bonus: int = GameManager.visit_zone(area.id)  # once per save
	if bonus > 0 or not _visited_zones.has(area.id):
		_visited_zones[area.id] = true
		var text: String = "Entered %s: wild creatures %s" % [area.display_name, area.level_text()]
		if bonus > 0:
			text += "  (+%d tokens, first visit!)" % bonus
		GameManager.toast(text)
