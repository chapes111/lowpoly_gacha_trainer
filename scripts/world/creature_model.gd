class_name CreatureModel
extends RefCounted
## Shared helpers for showing a creature's model_scene (battle CreatureView, shrine SummonCinematic):
## instance it scaled to fit, standing on y = 0 and centred, and pick animation clips by name.
## Quaternius Ultimate Monsters clip names: every model has Idle or Flying_Idle; most have Yes/Dance/Jump.

const IDLE_CLIPS: Array[StringName] = [&"Idle", &"Flying_Idle"]
const CHEER_CLIPS: Array[StringName] = [&"Yes", &"Dance", &"Jump"]
## World combat (wild mobs and the controlled creature).
const MOVE_CLIPS: Array[StringName] = [&"Walk", &"Fast_Flying", &"Flying_Idle", &"Idle"]
const ATTACK_CLIPS: Array[StringName] = [&"Bite_Front", &"Headbutt", &"Punch"]
const HIT_CLIPS: Array[StringName] = [&"HitRecieve", &"HitReact"]
const DEATH_CLIPS: Array[StringName] = [&"Death"]


## A new instance of `scene` whose largest dimension is `fit_size`, centred on x/z, standing on y = 0 and
## turned `yaw` radians (models face +Z), with the painted look (PaintedLook, detail `preset`).
## Returns null if the scene is missing or not a Node3D.
static func instance_fitted(scene: PackedScene, fit_size: float, yaw: float = 0.0, preset: StringName = &"fur") -> Node3D:
	if scene == null:
		return null
	var model := scene.instantiate() as Node3D
	if model == null:
		return null
	ModelSlot.bind_skins(model)
	var box := local_aabb(model)
	var largest: float = maxf(box.size.y, maxf(box.size.x, box.size.z))
	model.scale = Vector3.ONE * (fit_size / maxf(largest, 0.001))
	model.rotation.y = yaw
	var centre := box.get_center()
	model.position = model.basis * Vector3(-centre.x, -box.position.y, -centre.z)
	PaintedLook.apply(model, preset)
	return model


## A species in the world: fitted to `base_fit` x its model_scale, painted with its preset.
static func instance_species(data: CreatureData, base_fit: float, yaw: float = 0.0) -> Node3D:
	if data == null:
		return null
	return instance_fitted(data.model_scene, base_fit * data.model_scale, yaw, data.paint_preset)


## The model's AnimationPlayer (first one found), or null.
static func find_animation_player(model: Node) -> AnimationPlayer:
	return model.find_child("AnimationPlayer", true, false) as AnimationPlayer if model != null else null


## The first of `clips` that `anim` has, or &"" when none (or no player).
static func first_clip(anim: AnimationPlayer, clips: Array[StringName]) -> StringName:
	if anim == null:
		return &""
	for clip: StringName in clips:
		if anim.has_animation(clip):
			return clip
	return &""


## Bounds of every mesh under `root`, in root's own (unscaled) space, rest pose.
## Walks parent transforms by hand so it works before the model is inside the tree.
static func local_aabb(root: Node3D) -> AABB:
	var acc := AABB()
	var has := false
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		var xf := Transform3D.IDENTITY
		var n: Node = mi
		while n != root and n != null:
			if n is Node3D:
				xf = (n as Node3D).transform * xf
			n = n.get_parent()
		var b := xf * mi.get_aabb()
		acc = acc.merge(b) if has else b
		has = true
	return acc
