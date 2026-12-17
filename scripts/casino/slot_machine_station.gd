class_name SlotMachineStation
extends Interactable
## Tavern slot machine. Owns its own SlotMachineUI child (see slot_machine_station.tscn).
## Opening the UI gives the in-world lever a short pull (the full-screen UI then covers the machine, so
## the spin's own lever and lights live inside SlotMachineUI). While it spins, the screen pulses.
## Both effects only use the placeholder Lever/LeverKnob/Screen nodes and are skipped if a model replaced them.

const LEVER_ANGLE: float = deg_to_rad(-55.0)
const OPEN_PULL_DOWN: float = 0.12
const OPEN_PULL_BACK: float = 0.28
const SCREEN_IDLE: float = 1.5
const SCREEN_PULSE: float = 4.0

@onready var _ui: SlotMachineUI = $SlotMachineUI

var _lever_pivot: Node3D = null
var _screen_mat: StandardMaterial3D = null
var _pulse: Tween = null
var _lever_tween: Tween = null


func _ready() -> void:
	super._ready()
	add_to_group(&"slot_station")
	_ui.spin_started.connect(_on_spin_started)
	_ui.spin_finished.connect(_on_spin_finished)
	_setup_lever.call_deferred()  # after ModelSlot may have removed the placeholders
	var screen := get_node_or_null("Screen") as MeshInstance3D
	if screen != null and screen.material_override is StandardMaterial3D:
		_screen_mat = (screen.material_override as StandardMaterial3D).duplicate()
		screen.material_override = _screen_mat


func _on_interact(_player: PlayerController) -> void:
	_pull_world_lever()
	_ui.open()


## Short pull and return (about 0.4 s) as the slot UI opens.
func _pull_world_lever() -> void:
	AudioManager.play_sfx(&"lever", -6.0, 1.1)
	if _lever_pivot == null:
		return
	if _lever_tween != null and _lever_tween.is_valid():
		_lever_tween.kill()
	_lever_tween = create_tween()
	_lever_tween.tween_property(_lever_pivot, "rotation:x", LEVER_ANGLE, OPEN_PULL_DOWN).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_lever_tween.tween_property(_lever_pivot, "rotation:x", 0.0, OPEN_PULL_BACK).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func get_ui() -> SlotMachineUI:
	return _ui


func get_lever_pivot() -> Node3D:
	return _lever_pivot


func get_screen_energy() -> float:
	return _screen_mat.emission_energy_multiplier if _screen_mat != null else 0.0


## Lever and knob go under a pivot at the lever's base so they swing together.
func _setup_lever() -> void:
	var lever := get_node_or_null("Lever") as Node3D
	var knob := get_node_or_null("LeverKnob") as Node3D
	if lever == null or knob == null or not is_instance_valid(lever):
		return
	_lever_pivot = Node3D.new()
	_lever_pivot.name = "LeverPivot"
	add_child(_lever_pivot)
	_lever_pivot.position = lever.position - Vector3(0.0, 0.45, 0.0)
	for part: Node3D in [lever, knob]:
		var xf: Transform3D = part.global_transform
		part.reparent(_lever_pivot)
		part.global_transform = xf


func _on_spin_started() -> void:
	if _screen_mat != null:
		if _pulse != null and _pulse.is_valid():
			_pulse.kill()
		_pulse = create_tween().set_loops()
		_pulse.tween_property(_screen_mat, "emission_energy_multiplier", SCREEN_PULSE, 0.15)
		_pulse.tween_property(_screen_mat, "emission_energy_multiplier", SCREEN_IDLE, 0.15)


func _on_spin_finished(_result: SlotMachineLogic.SpinResult) -> void:
	if _pulse != null and _pulse.is_valid():
		_pulse.kill()
	if _screen_mat != null:
		_screen_mat.emission_energy_multiplier = SCREEN_IDLE
