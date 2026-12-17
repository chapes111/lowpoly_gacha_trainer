class_name GachaShrine
extends Interactable
## Town shrine that opens the summoning UI. Owns its GachaUI child and the SummonCinematic it plays.

@onready var _ui: GachaUI = $GachaUI
@onready var _crystal: Node3D = $Crystal

var _time: float = 0.0
var _cinematic: SummonCinematic


func _ready() -> void:
	super._ready()
	add_to_group(&"gacha_shrine")
	_cinematic = SummonCinematic.new()
	_cinematic.name = "SummonCinematic"
	add_child(_cinematic)
	_cinematic.setup(self, _ui)
	_ui.cinematic = _cinematic


func get_cinematic() -> SummonCinematic:
	return _cinematic


func _process(delta: float) -> void:
	if _cinematic != null and _cinematic.is_playing():
		return  # the cinematic animates the crystal and restores it afterwards
	_time += delta
	_crystal.rotation.y += delta * 1.2
	_crystal.position.y = 2.3 + sin(_time * 1.6) * 0.15


func _on_interact(_player: PlayerController) -> void:
	_ui.open()
