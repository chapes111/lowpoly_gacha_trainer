class_name NameplateLabel
extends Label3D
## A world-space name label whose size on screen stays within limits: never bigger than it looks from `near_distance`
## metres (the camera pulled in close, say in a room), never smaller than from `far_distance`. In between it keeps its
## authored pixel_size, so it still shrinks a little with distance like the world around it.

@export var near_distance: float = 7.0
@export var far_distance: float = 30.0

var base_pixel_size: float = 0.0


func _ready() -> void:
	base_pixel_size = pixel_size


func _process(_delta: float) -> void:
	if not visible:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	pixel_size = base_pixel_size * clamp_factor(cam.global_position.distance_to(global_position))


## The pixel_size multiplier at `distance`: distance / near inside near (constant size on screen), distance / far past
## far, else 1.
func clamp_factor(distance: float) -> float:
	if distance < near_distance:
		return maxf(distance, 0.05) / near_distance
	if distance > far_distance:
		return distance / far_distance
	return 1.0
