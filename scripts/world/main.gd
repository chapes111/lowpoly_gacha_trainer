extends Node3D
## World root: places the player at the spawn marker, wires the HUD prompt and shows
## WoW-style zone banners as you cross between areas.

const ZONE_LIMITS: Array[float] = [26.0, 66.0]
const ZONE_NAMES: Array[String] = ["Goldmeadow Village", "Whisperwood Trail", "The Thornreach"]

var _zone_index: int = -1

@onready var _player: PlayerController = $Player
@onready var _hud: GameHUD = $HUD
@onready var _spawn: Marker3D = $SpawnPoint


func _ready() -> void:
	_player.spawn_position = _spawn.global_position
	_player.respawn()
	_player.prompt_changed.connect(_hud.set_prompt)
	GameManager.toast("Welcome, trainer! Try the tavern slots and the summoning shrine.")
	print("Slot machine theoretical RTP: %.1f%%" % (SlotMachineLogic.theoretical_rtp() * 100.0))


func _process(_delta: float) -> void:
	var index: int = _zone_for_x(_player.global_position.x)
	if index != _zone_index:
		_zone_index = index
		_hud.show_zone_banner(ZONE_NAMES[index])


func _zone_for_x(x: float) -> int:
	for i: int in ZONE_LIMITS.size():
		if x < ZONE_LIMITS[i]:
			return i
	return ZONE_LIMITS.size()
