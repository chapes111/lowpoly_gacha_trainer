class_name WorldTerrain
extends RefCounted
## Ground height and slope at any x/z, whatever draws the ground. Game code asks this and never the terrain
## addon. A terrain node registers itself as the provider while it is in the tree; with none (the flat
## world) the ground is y = 0. Provider duck type: terrain_height(x, z) -> float (NAN = no ground there).

const NORMAL_STEP: float = 0.5

static var _provider: Node = null


static func register(provider: Node) -> void:
	_provider = provider


static func unregister(provider: Node) -> void:
	if _provider == provider:
		_provider = null


static func has_terrain() -> bool:
	return _provider != null


static func height_at(x: float, z: float) -> float:
	if _provider == null:
		return 0.0
	var h: float = _provider.call(&"terrain_height", x, z)
	return 0.0 if is_nan(h) else h


static func normal_at(x: float, z: float) -> Vector3:
	if _provider == null:
		return Vector3.UP
	var dx: float = height_at(x + NORMAL_STEP, z) - height_at(x - NORMAL_STEP, z)
	var dz: float = height_at(x, z + NORMAL_STEP) - height_at(x, z - NORMAL_STEP)
	return Vector3(-dx, 2.0 * NORMAL_STEP, -dz).normalized()


static func slope_deg_at(x: float, z: float) -> float:
	return rad_to_deg(normal_at(x, z).angle_to(Vector3.UP))
