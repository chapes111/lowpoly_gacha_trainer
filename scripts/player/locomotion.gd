class_name Locomotion
extends RefCounted
## Camera-relative ground movement shared by the trainer (PlayerController) and the creature it
## controls in world combat (CreatureAvatar): gravity, acceleration towards the input direction,
## and turning a model pivot to face where it walks (or the camera while steering).


## World-space direction (unit length, or zero) for a move input relative to the camera's yaw.
static func move_dir(input_dir: Vector2, yaw: float) -> Vector3:
	return (Basis(Vector3.UP, yaw) * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()


## Applies gravity and eases the horizontal velocity towards `dir * speed`. Call move_and_slide() after.
static func accelerate(body: CharacterBody3D, dir: Vector3, speed: float, acceleration: float,
		gravity: float, delta: float) -> void:
	if not body.is_on_floor():
		body.velocity.y -= gravity * delta
	body.velocity.x = move_toward(body.velocity.x, dir.x * speed, acceleration * delta)
	body.velocity.z = move_toward(body.velocity.z, dir.z * speed, acceleration * delta)


## Turns `pivot` towards the camera yaw while steering, else towards the walk direction.
## Models face -Z at rotation 0.
static func face(pivot: Node3D, dir: Vector3, steering: bool, yaw: float, turn_speed: float, delta: float) -> void:
	var target_angle: float = pivot.rotation.y
	if steering:
		target_angle = yaw
	elif dir.length_squared() > 0.001:
		target_angle = atan2(-dir.x, -dir.z)
	pivot.rotation.y = lerp_angle(pivot.rotation.y, target_angle, clampf(turn_speed * delta, 0.0, 1.0))


## How far `at` should drift away from `other` when closer than `reach`: 1 at the same spot, 0 at `reach`, flat.
## On the same point `index` picks a direction, so a stacked group fans out. Shared by mobs and companions.
static func push_away(at: Vector3, other: Vector3, reach: float, index: int) -> Vector3:
	var away := Vector3(at.x - other.x, 0.0, at.z - other.z)
	var d: float = away.length()
	if d >= reach:
		return Vector3.ZERO
	if d < 0.05:
		away = Vector3.RIGHT.rotated(Vector3.UP, float(index) * 2.4)
		d = 0.05
	return away.normalized() * (1.0 - d / reach)
