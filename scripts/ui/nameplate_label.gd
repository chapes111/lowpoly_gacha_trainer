class_name NameplateLabel
extends Label3D
## A world-space name label whose size on screen stays within limits: never bigger than it looks from `near_distance`
## metres (the camera pulled in close, say in a room), never smaller than from `far_distance`. In between it keeps its
## authored pixel_size, so it still shrinks a little with distance like the world around it.

@export var near_distance: float = 7.0
@export var far_distance: float = 30.0
## Optional limits on the text's height as a share of the viewport's height (0 = none), whatever the camera's field
## of view: a creature's name up close stays a name, not a banner.
@export var max_screen: float = 0.0
@export var min_screen: float = 0.0

var base_pixel_size: float = 0.0


func _ready() -> void:
	base_pixel_size = pixel_size


func _process(_delta: float) -> void:
	if not visible:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var d: float = cam.global_position.distance_to(global_position)
	pixel_size = screen_limited(base_pixel_size * clamp_factor(d), d, cam.fov)


## `size` (a pixel_size) kept within max_screen / min_screen at `distance` with a `fov` degree camera.
func screen_limited(size: float, distance: float, fov: float) -> float:
	if max_screen <= 0.0 and min_screen <= 0.0:
		return size
	var span: float = 2.0 * maxf(distance, 0.05) * tan(deg_to_rad(fov) * 0.5) / float(font_size)
	var share: float = size / span
	if max_screen > 0.0:
		share = minf(share, max_screen)
	if min_screen > 0.0:
		share = maxf(share, min_screen)
	return share * span


## The pixel_size multiplier at `distance`: distance / near inside near (constant size on screen), distance / far past
## far, else 1.
func clamp_factor(distance: float) -> float:
	if distance < near_distance:
		return maxf(distance, 0.05) / near_distance
	if distance > far_distance:
		return distance / far_distance
	return 1.0
