extends Node3D
## World root: places the player at the spawn marker, wires the HUD prompt and shows
## WoW-style zone banners for the area the player is actually in:
## a tall-grass zone's display_name inside its grass, the village inside the gate, "Wilds" elsewhere.

const TOWN_NAME: String = "Goldmeadow Village"
const WILDS_NAME: String = "Wilds"
## Everything west of the town gate counts as the village.
const TOWN_EDGE_X: float = 24.0
## ...as long as it is this close to the fountain (the hills west of it are wilds too).
const TOWN_RADIUS: float = 70.0
## Seconds outside every grass patch before the banner switches to "Wilds" (no flicker on the path).
const WILDS_DELAY: float = 1.5

var _area: String = ""
var _outside_time: float = 0.0
## Zone ids entered this session (for the one-time "Entered ..." toast; SaveData is unchanged).
var _visited_zones: Dictionary = {}

@onready var _player: PlayerController = $Player
@onready var _hud: GameHUD = $HUD
@onready var _spawn: Marker3D = $SpawnPoint


func _ready() -> void:
	_player.spawn_position = _spawn.global_position
	_player.respawn()
	_player.prompt_changed.connect(_hud.set_prompt)
	# The welcome toast comes from StartMenu once the boot menu closes (and not during the tutorial).
	print("Slot machine theoretical RTP: %.1f%%" % (SlotMachineLogic.theoretical_rtp() * 100.0))


func _process(delta: float) -> void:
	var zone := _zone_with_player()
	if zone != null:
		_outside_time = 0.0
		_set_area(zone.zone_data.display_name, zone.zone_data.level_text(), zone.zone_data)
	elif _in_town(_player.global_position):
		_outside_time = 0.0
		_set_area(TOWN_NAME, "", null)
	else:
		_outside_time += delta
		if _outside_time >= WILDS_DELAY or _area == TOWN_NAME or _area.is_empty():
			_set_area(WILDS_NAME, "", null)


static func _in_town(pos: Vector3) -> bool:
	return pos.x < TOWN_EDGE_X and Vector2(pos.x, pos.z).length() < TOWN_RADIUS


func get_current_area() -> String:
	return _area


func _set_area(area_name: String, subtitle: String, zone: WildZoneData) -> void:
	if area_name == _area:
		return
	_area = area_name
	_hud.show_zone_banner(area_name, subtitle)
	if zone == null:
		return
	var bonus: int = GameManager.visit_zone(zone.id)  # once per save
	if bonus > 0 or not _visited_zones.has(zone.id):
		_visited_zones[zone.id] = true
		var text: String = "Entered %s: wild creatures %s" % [zone.display_name, zone.level_text()]
		if bonus > 0:
			text += "  (+%d tokens, first visit!)" % bonus
		GameManager.toast(text)


## The tall-grass patch (with zone data) the player is standing in, if any.
func _zone_with_player() -> TallGrassZone:
	for node: Node in get_tree().get_nodes_in_group(&"tall_grass"):
		var zone := node as TallGrassZone
		if zone != null and zone.zone_data != null and zone.has_player():
			return zone
	return null
