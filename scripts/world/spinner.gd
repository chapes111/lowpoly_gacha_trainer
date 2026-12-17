class_name Spinner
extends Node3D
## Rotates its node continuously (windmill blades, floating props...).

@export var axis: Vector3 = Vector3.BACK
@export var degrees_per_second: float = 30.0


func _process(delta: float) -> void:
	rotate(axis.normalized(), deg_to_rad(degrees_per_second) * delta)
