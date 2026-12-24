class_name PaintedLook
extends RefCounted
## The painted character look: swaps a character model's materials for the painted shader
## (scripts/fx/painted_core.gdshaderinc), keeping the originals for the F1 A/B toggle.
##   apply(model, preset)   once per model instance: ModelSlot (trainer, NPCs) and CreatureModel.instance_fitted
##                          (mobs, the companion, the battle view, the shrine cinematic).
##   hit_flash(model)       a short white flash (tick_flash() fades it); set_status_tint(model, colour) for
##                          Guard / Burst / Renew.
## Materials are cached per (source material, preset, detail size, outlines), so every body of a species shares them;
## the flash and the tint are instance uniforms, so they need no copies. Every painted mesh also joins the
## "characters" render layer, which the trainer's CharacterLight (a fill light, PlayerController) lights alone.

const GROUP: StringName = &"painted_model"
const LIGHT_GROUP: StringName = &"character_light"
## Render layer 11: lit by the CharacterLight only (and the sun, like everything).
const CHAR_LAYER: int = 1 << 10
const FLASH_SECONDS: float = 0.16
const DETAIL_DIR: String = "res://assets/textures/painted/"
const SHADER_1S: Shader = preload("res://scripts/fx/painted_character.gdshader")
const SHADER_2S: Shader = preload("res://scripts/fx/painted_character_2s.gdshader")
const OUTLINE: Shader = preload("res://scripts/fx/painted_outline.gdshader")
const PRESETS: Array[StringName] = [&"skin", &"cloth", &"leather", &"metal", &"fur", &"scale", &"crystal"]
## Humanoid material names (Quaternius characters) -> preset; anything else is cloth. ("Face" is the eyes: clean.)
const MATERIAL_PRESETS: Dictionary = {
	"skin": &"skin", "hair": &"fur", "belt": &"leather", "detail": &"leather", "vest": &"leather",
	"gold": &"metal", "armor": &"metal", "armor_dark": &"metal",
}
## Status tints (rgb, a = amount).
const TINT_GUARD: Color = Color(0.55, 0.72, 1.0, 0.45)
const TINT_BURST: Color = Color(1.0, 0.5, 0.22, 0.45)
const TINT_RENEW: Color = Color(0.5, 1.0, 0.55, 0.38)

## Session only (F1 "Painted look"): off shows the stock materials and hides the CharacterLight.
static var enabled: bool = true
static var _cache: Dictionary = {}
static var _detail: Dictionary = {}
static var _outline_mat: ShaderMaterial = null


## Paints `model` (a model root). `preset` names the detail for every surface (creatures); &"" maps each
## surface from its material name (humanoids). `detail_size` 256, or 512 for the trainer.
static func apply(model: Node3D, preset: StringName = &"", detail_size: int = 256) -> void:
	if model == null:
		return
	var meshes: Array[MeshInstance3D] = []
	for node: Node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		meshes.append(mi)
		mi.layers |= CHAR_LAYER
		var orig: Array = []
		for i: int in mi.mesh.get_surface_count():
			orig.append(mi.get_surface_override_material(i))
		mi.set_meta(&"painted_orig", orig)
	model.set_meta(&"painted_meshes", meshes)
	model.set_meta(&"painted_preset", preset)
	model.set_meta(&"painted_size", detail_size)
	model.add_to_group(GROUP)
	refresh(model)


## Re-applies the current state (enabled, outlines) to one painted model.
static func refresh(model: Node3D) -> void:
	var preset: StringName = model.get_meta(&"painted_preset", &"")
	var size: int = model.get_meta(&"painted_size", 256)
	for mi: MeshInstance3D in model.get_meta(&"painted_meshes", []):
		if not is_instance_valid(mi) or mi.mesh == null:
			continue
		var orig: Array = mi.get_meta(&"painted_orig", [])
		for i: int in mi.mesh.get_surface_count():
			var base: Material = orig[i] if i < orig.size() and orig[i] != null else mi.mesh.surface_get_material(i)
			if not enabled or not base is BaseMaterial3D:
				mi.set_surface_override_material(i, orig[i] if i < orig.size() else null)
				continue
			mi.set_surface_override_material(i, material_for(base as BaseMaterial3D, preset, size))
		if not enabled:
			mi.set_instance_shader_parameter(&"flash", 0.0)
			mi.set_instance_shader_parameter(&"status_tint", Color(0, 0, 0, 0))
	model.set_meta(&"painted_on", enabled)


## Every painted model and the CharacterLight follow `enabled` and the outline setting.
static func refresh_all(tree: SceneTree) -> void:
	for node: Node in tree.get_nodes_in_group(GROUP):
		refresh(node as Node3D)
	for light: Node in tree.get_nodes_in_group(LIGHT_GROUP):
		(light as Light3D).visible = enabled


static func set_enabled(on: bool, tree: SceneTree) -> void:
	enabled = on
	refresh_all(tree)


static func is_painted(model: Node3D) -> bool:
	return model != null and bool(model.get_meta(&"painted_on", false))


## The painted material standing in for `base`.
static func material_for(base: BaseMaterial3D, preset: StringName, size: int) -> ShaderMaterial:
	var p: StringName = preset if preset != &"" else preset_for_material(base.resource_name)
	var outlined: bool = FxSettings.outlines()
	var key: String = "%d|%s|%d|%s" % [base.get_instance_id(), p, size, outlined]
	if _cache.has(key):
		return _cache[key]
	var mat := ShaderMaterial.new()
	mat.resource_name = "Painted_" + base.resource_name
	mat.shader = SHADER_2S if base.cull_mode == BaseMaterial3D.CULL_DISABLED else SHADER_1S
	mat.set_shader_parameter(&"albedo_color", base.albedo_color)
	if base.albedo_texture != null:
		mat.set_shader_parameter(&"albedo_tex", base.albedo_texture)
	mat.set_shader_parameter(&"detail_tex", detail_texture(p, size))
	# A creature's palette atlas marks its eyes, nose, teeth and claws by column; flat-colour models by name.
	mat.set_shader_parameter(&"atlas_cells", preset != &"" and base.albedo_texture != null)
	mat.set_shader_parameter(&"clean_kind", clean_kind(base.resource_name))
	if outlined:
		mat.next_pass = outline_material()
	_cache[key] = mat
	return mat


## 1 for eye whites (no painted detail, a clean white with a highlight), 2 for pupils and other dark details (no
## detail), 3 for a whole eye painted dark with a highlight, else 0. By material name: Quaternius characters ("Face"
## is their eyes: white on the old near-black skin, dark on a natural one) and animals ("Eyes_White" ...).
static func clean_kind(material_name: String) -> int:
	var n: String = material_name.to_lower()
	if n == "face":
		return 3
	if n == "eyes_white":
		return 1
	if n.begins_with("eye") or n == "black":
		return 2
	return 0


static func preset_for_material(material_name: String) -> StringName:
	var n: String = material_name.to_lower()
	if MATERIAL_PRESETS.has(n):
		return MATERIAL_PRESETS[n]
	if n.begins_with("armor"):
		return &"metal"
	return &"cloth"


static func detail_texture(preset: StringName, size: int) -> Texture2D:
	var key: String = "%s_%d" % [preset, size]
	if not _detail.has(key):
		var path: String = DETAIL_DIR + key + ".png"
		_detail[key] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _detail[key]


static func outline_material() -> ShaderMaterial:
	if _outline_mat == null:
		_outline_mat = ShaderMaterial.new()
		_outline_mat.resource_name = "PaintedOutline"
		_outline_mat.shader = OUTLINE
	return _outline_mat


## A short white flash (a hit): full now, faded by tick_flash() from the owner's per-frame update (WildMob,
## WorldCombat for the companions), so a hit allocates nothing. Does nothing on unpainted models.
static func hit_flash(model: Node3D) -> void:
	if not is_painted(model):
		return
	model.set_meta(&"painted_flash", 1.0)
	_set_param(1.0, model, &"flash")


## Fades a running flash; cheap when there is none.
static func tick_flash(model: Node3D, delta: float) -> void:
	if model == null or not model.has_meta(&"painted_flash"):
		return
	var f: float = maxf(0.0, float(model.get_meta(&"painted_flash")) - delta / FLASH_SECONDS)
	if f <= 0.0:
		model.remove_meta(&"painted_flash")
	else:
		model.set_meta(&"painted_flash", f)
	_set_param(f, model, &"flash")


## The status tint (rgb, a = amount; a = 0 clears it). Does nothing on unpainted models.
static func set_status_tint(model: Node3D, tint: Color) -> void:
	if not is_painted(model):
		return
	if model.get_meta(&"painted_tint", Color(0, 0, 0, 0)) == tint:
		return
	model.set_meta(&"painted_tint", tint)
	_set_param(tint, model, &"status_tint")


## The tint for a combat unit's running effects: Guard, then Burst, then Renew.
static func status_color(unit: CombatUnit) -> Color:
	if unit == null:
		return Color(0, 0, 0, 0)
	if unit.guard.is_active():
		return TINT_GUARD
	if unit.burst.is_active():
		return TINT_BURST
	if unit.renew.is_active():
		return TINT_RENEW
	return Color(0, 0, 0, 0)


static func _set_param(value: Variant, model: Node3D, param: StringName) -> void:
	if not is_instance_valid(model):
		return
	for mi: MeshInstance3D in model.get_meta(&"painted_meshes", []):
		if is_instance_valid(mi):
			mi.set_instance_shader_parameter(param, value)
