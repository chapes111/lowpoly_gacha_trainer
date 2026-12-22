class_name MapMath
extends RefCounted
## Pure coordinate helpers for MapData (tested in the smoke test). UV (0,0) is the texture's top-left
## (world_min, north-west); (1,1) is world_max. World positions are x/z on the ground plane.


static func world_to_uv(map: MapData, world: Vector2) -> Vector2:
	return (world - map.world_min) / map.size()


static func uv_to_world(map: MapData, uv: Vector2) -> Vector2:
	return map.world_min + uv * map.size()


static func contains(map: MapData, world: Vector2) -> bool:
	return world.x >= map.world_min.x and world.y >= map.world_min.y \
		and world.x <= map.world_max.x and world.y <= map.world_max.y


static func flat(pos: Vector3) -> Vector2:
	return Vector2(pos.x, pos.z)


## Where `world` appears on a round minimap centred on `center`, in pixels from the minimap's centre.
## `metres_per_px` is the zoom; `angle` turns the map (0 = north up; the camera's yaw to rotate with it).
static func to_minimap(world: Vector2, center: Vector2, metres_per_px: float, angle: float) -> Vector2:
	return ((world - center) / metres_per_px).rotated(-angle)


## The inverse of to_minimap.
static func from_minimap(px: Vector2, center: Vector2, metres_per_px: float, angle: float) -> Vector2:
	return center + px.rotated(angle) * metres_per_px


## A minimap offset clamped onto a circle of `radius` px (for edge arrows). Returns the offset unchanged inside it.
static func clamp_to_rim(px: Vector2, radius: float) -> Vector2:
	var len := px.length()
	return px if len <= radius or len == 0.0 else px * (radius / len)


## Yaw (radians, about +Y) of a Node3D's -Z forward as a map angle: 0 when facing north (-Z), positive turning east.
static func heading(basis: Basis) -> float:
	var f := -basis.z
	return atan2(f.x, -f.z)
