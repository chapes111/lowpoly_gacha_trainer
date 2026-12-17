class_name SlotSymbols
extends RefCounted
## Builds the 3D reel symbols from primitive meshes (no asset files): cherries, bell, clover, orb, gem, 7.
## Each shape fits a reel face (about 0.5 x 0.5 units, centred, facing +Z). Materials are cached and
## shared by every machine. SlotReels3D falls back to the text label when build() returns null.

## Tests flip this to exercise the text fallback.
static var force_text: bool = false
static var _mats: Dictionary = {}


## Lower-case id per symbol, used for ModelSlot asset ids ("slot_symbol_<id>").
static func symbol_id(symbol: int) -> String:
	return String(SlotMachineLogic.LABELS.get(symbol, "")).to_lower()


## A new Node3D holding the symbol's meshes, or null (text fallback) for unknown symbols or force_text.
static func build(symbol: int) -> Node3D:
	if force_text:
		return null
	var root := Node3D.new()
	root.name = "Symbol"
	match symbol:
		SlotMachineLogic.Symbol.CHERRY:
			_cherry(root)
		SlotMachineLogic.Symbol.BELL:
			_bell(root)
		SlotMachineLogic.Symbol.CLOVER:
			_clover(root)
		SlotMachineLogic.Symbol.ORB:
			_orb(root)
		SlotMachineLogic.Symbol.GEM:
			_gem(root)
		SlotMachineLogic.Symbol.SEVEN:
			_seven(root)
		_:
			root.free()
			return null
	return root


# --- Shapes -------------------------------------------------------------------

static func _cherry(root: Node3D) -> void:
	var red := _mat(&"cherry", Color(0.86, 0.08, 0.12), 0.25, 0.0, 0.25)
	var stem := _mat(&"stem", Color(0.3, 0.55, 0.15))
	var leaf := _mat(&"leaf", Color(0.25, 0.7, 0.2))
	var top := Vector3(0.04, 0.2, 0.05)
	for spec: Array in [[Vector3(-0.1, -0.1, 0.08), 0.1], [Vector3(0.1, -0.13, 0.08), 0.095]]:
		var pos: Vector3 = spec[0]
		_add(root, _sphere(spec[1]), red, pos)
		_add(root, _sphere(0.025), _mat(&"shine", Color(1, 0.85, 0.85), 0.6), pos + Vector3(-0.035, 0.04, 0.08))
		_beam(root, pos + Vector3(0, 0.08, -0.02), top, 0.022, 0.022, stem)
	_add(root, _sphere(1.0), leaf, Vector3(0.12, 0.2, 0.04), Vector3(0, 0, -25), Vector3(0.09, 0.04, 0.025))


static func _bell(root: Node3D) -> void:
	var gold := _mat(&"gold", Color(1.0, 0.76, 0.18), 0.12, 0.7, 0.3)
	var dark := _mat(&"bell_dark", Color(0.45, 0.28, 0.05))
	var body := CylinderMesh.new()
	body.top_radius = 0.075
	body.bottom_radius = 0.18
	body.height = 0.26
	body.radial_segments = 14
	_add(root, body, gold, Vector3(0, 0.0, 0.06))
	_add(root, _sphere(0.078), gold, Vector3(0, 0.13, 0.06))
	var rim := TorusMesh.new()
	rim.inner_radius = 0.15
	rim.outer_radius = 0.2
	rim.rings = 16
	rim.ring_segments = 6
	_add(root, rim, gold, Vector3(0, -0.13, 0.06))
	_add(root, _sphere(0.045), dark, Vector3(0, -0.18, 0.1))
	var loop := TorusMesh.new()
	loop.inner_radius = 0.025
	loop.outer_radius = 0.045
	loop.rings = 10
	loop.ring_segments = 5
	_add(root, loop, gold, Vector3(0, 0.23, 0.06), Vector3(90, 0, 0))


static func _clover(root: Node3D) -> void:
	var green := _mat(&"clover", Color(0.2, 0.72, 0.28), 0.15)
	var dark := _mat(&"clover_dark", Color(0.1, 0.42, 0.15))
	for angle: float in [45.0, 135.0, 225.0, 315.0]:
		var dir := Vector3(cos(deg_to_rad(angle)), sin(deg_to_rad(angle)), 0.0)
		var side := Vector3(-dir.y, dir.x, 0.0) * 0.035
		for s: float in [-1.0, 1.0]:  # two lobes per leaf make a heart shape
			_add(root, _sphere(1.0), green, Vector3(0, 0.05, 0.08) + dir * 0.085 + side * s,
				Vector3.ZERO, Vector3(0.062, 0.062, 0.03))
	_add(root, _sphere(0.035), dark, Vector3(0, 0.05, 0.11))
	_beam(root, Vector3(0, 0.0, 0.07), Vector3(0.06, -0.22, 0.07), 0.026, 0.026, dark)


static func _orb(root: Node3D) -> void:
	var red := _mat(&"orb_red", Color(0.9, 0.12, 0.12), 0.1, 0.0, 0.3)
	var white := _mat(&"orb_white", Color(0.95, 0.95, 0.95), 0.05, 0.0, 0.3)
	var black := _mat(&"orb_black", Color(0.06, 0.06, 0.07))
	var center := Vector3(0, 0, 0.04)
	var half := SphereMesh.new()
	half.radius = 0.2
	half.height = 0.2
	half.is_hemisphere = true
	half.radial_segments = 16
	half.rings = 6
	_add(root, half, red, center)
	_add(root, half, white, center, Vector3(0, 0, 180))
	var band := CylinderMesh.new()
	band.top_radius = 0.203
	band.bottom_radius = 0.203
	band.height = 0.035
	band.radial_segments = 16
	_add(root, band, black, center)
	var ring := CylinderMesh.new()
	ring.top_radius = 0.075
	ring.bottom_radius = 0.075
	ring.height = 0.04
	ring.radial_segments = 12
	_add(root, ring, black, center + Vector3(0, 0, 0.18), Vector3(90, 0, 0))
	var button := CylinderMesh.new()
	button.top_radius = 0.048
	button.bottom_radius = 0.048
	button.height = 0.04
	button.radial_segments = 12
	_add(root, button, white, center + Vector3(0, 0, 0.2), Vector3(90, 0, 0))


static func _gem(root: Node3D) -> void:
	var purple := _mat(&"gem", Color(0.72, 0.3, 1.0), 0.35, 0.3, 0.1)
	var pale := _mat(&"gem_top", Color(0.88, 0.65, 1.0), 0.45, 0.3, 0.1)
	var gem := Node3D.new()
	gem.position = Vector3(0, 0.0, 0.08)
	gem.rotation_degrees = Vector3(18, 30, 0)  # tilt so the table and the facets catch the light
	root.add_child(gem)
	var crown := CylinderMesh.new()
	crown.top_radius = 0.11
	crown.bottom_radius = 0.2
	crown.height = 0.09
	crown.radial_segments = 6
	crown.rings = 1
	_add(gem, crown, pale, Vector3(0, 0.08, 0))
	var pavilion := CylinderMesh.new()
	pavilion.top_radius = 0.2
	pavilion.bottom_radius = 0.0
	pavilion.height = 0.22
	pavilion.radial_segments = 6
	pavilion.rings = 1
	_add(gem, pavilion, purple, Vector3(0, -0.075, 0))


static func _seven(root: Node3D) -> void:
	var orange := _mat(&"seven", Color(1.0, 0.45, 0.08), 0.3, 0.2, 0.35)
	var outline := _mat(&"seven_outline", Color(0.35, 0.05, 0.02))
	for layer: Array in [[outline, 0.035, 0.03, 0.0], [orange, 0.0, 0.07, 0.04]]:
		var m: StandardMaterial3D = layer[0]
		var grow: float = layer[1]
		var depth: float = layer[2]
		var z: float = layer[3] + 0.04
		_beam(root, Vector3(-0.15 - grow, 0.18, z), Vector3(0.15 + grow, 0.18, z), 0.08 + grow * 2.0, depth, m)
		_beam(root, Vector3(0.12, 0.17, z), Vector3(-0.05, -0.23 - grow, z), 0.085 + grow * 2.0, depth, m)
		_beam(root, Vector3(-0.15, 0.2, z), Vector3(-0.15, 0.1 - grow, z), 0.06 + grow * 2.0, depth, m)


# --- Helpers ------------------------------------------------------------------

static func _mat(key: StringName, color: Color, emission: float = 0.0, metallic: float = 0.0,
		roughness: float = 0.6) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.metallic = metallic
	m.roughness = roughness
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	_mats[key] = m
	return m


static func _sphere(radius: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = radius
	s.height = radius * 2.0
	s.radial_segments = 12
	s.rings = 6
	return s


static func _add(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO,
		scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.scale = scl
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## A box from `a` to `b` in the XY plane (z taken from a), `width` across and `depth` deep.
static func _beam(parent: Node3D, a: Vector3, b: Vector3, width: float, depth: float, mat: Material) -> void:
	var d: Vector3 = b - a
	var box := BoxMesh.new()
	box.size = Vector3(width, maxf(d.length(), 0.001), depth)
	_add(parent, box, mat, (a + b) * 0.5, Vector3(0, 0, rad_to_deg(atan2(-d.x, d.y))))
