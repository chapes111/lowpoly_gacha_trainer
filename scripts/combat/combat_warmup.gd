class_name CombatWarmup
extends RefCounted
## Draws everything a first fight shows once, tiny and behind the start menu, so the browser compiles the
## shaders and uploads the models before the player can move (the first use used to stall 0.3-0.45 s on WebGL).
## Every item is drawn twice: by the camera and FAR ahead of it. The renderer compiles separate shaders for things
## with and without a point light in reach, and the start view has the village torches while the wilds have none.
## One item at a time; no new item starts after CAP_SECONDS, and StartMenu opens by then whatever is left.

const CAP_SECONDS: float = 4.0
## Milliseconds this page has spent hidden (another tab in front), counted from the first call.
const HIDDEN_MS_JS: String = """(()=>{let s=window.warmupHidden;
if(!s){s=window.warmupHidden={ms:0,t:document.hidden?performance.now():0};
document.addEventListener('visibilitychange',()=>{const n=performance.now();if(document.hidden)s.t=n;else if(s.t){s.ms+=n-s.t;s.t=0}})}
return s.ms+(s.t?performance.now()-s.t:0)})()"""

## Metres ahead of the camera, out of reach of every village light (omni ranges are under 10 m).
const FAR: float = 70.0
## Frames each item stays on screen: one to draw, one for the driver to finish.
const FRAMES: int = 2
## Areas whose species are warmed up.
const NEAR_AREAS: int = 4
## Every character the world-combat labels can show.
const GLYPHS: String = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 -+!%()'./:"

## The benchmark turns this off to measure without it.
static var enabled: bool = true
## Tests: a warm-up that never finishes.
static var test_stall: bool = false
## True once a run finished or hit the cap (shaders stay compiled for the whole session).
static var done: bool = false
## {"total_ms", "capped", "items": {name: ms}} of the last run.
static var last_report: Dictionary = {}


## Clock for the cap: a hidden browser tab gets no frames, so its time doesn't count (the cap would otherwise
## skip the warm-up for everyone who looks at another tab while the game loads).
static func clock_ms() -> int:
	var hidden: int = int(JavaScriptBridge.eval(HIDDEN_MS_JS, true)) if OS.has_feature("web") else 0
	return Time.get_ticks_msec() - hidden


static func run(camera: Camera3D) -> void:
	if done or not enabled or camera == null:
		return
	var tree: SceneTree = camera.get_tree()
	while test_stall:
		await tree.process_frame
	var started: int = clock_ms()
	var items: Dictionary = {}
	var capped: bool = false
	var holder := Node3D.new()
	holder.name = "CombatWarmup"
	camera.add_child(holder)
	var spots: Array[Node3D] = []
	for ahead: float in [3.0, FAR]:
		var spot := Node3D.new()
		holder.add_child(spot)
		spot.position = Vector3(0.0, 0.0, -ahead)
		spots.append(spot)
	for item: Array in _items(tree):
		if clock_ms() - started >= CAP_SECONDS * 1000.0:
			capped = true
			break
		var t: int = Time.get_ticks_msec()
		var undo: Callable = Callable()
		for spot: Node3D in spots:
			undo = (item[1] as Callable).call(spot)
		for i: int in FRAMES:
			await tree.process_frame
		if not is_instance_valid(holder):
			return  # the world was reloaded meanwhile; the next menu starts over
		if undo.is_valid():
			undo.call()
		for spot: Node3D in spots:
			for child: Node in spot.get_children():
				child.queue_free()
		items[item[0]] = Time.get_ticks_msec() - t
	holder.queue_free()
	done = true
	OverheadBar.warmed_up = OverheadBar.warmed_up or items.has("hp bar")
	last_report = {"total_ms": clock_ms() - started, "capped": capped, "items": items}
	print("CombatWarmup ", JSON.stringify(last_report))


## [name, func(holder) -> undo Callable], most useful first.
static func _items(tree: SceneTree) -> Array:
	var out: Array = [["target ring", _ring], ["nameplate", _nameplate], ["combat text", _text], ["hp bar", _bar]]
	var hud := tree.get_first_node_in_group(&"combat_hud") as CombatHUD
	if hud != null:
		out.append(["combat hud", func(_holder: Node3D) -> Callable:
			hud.show_for_warm_up(true)
			return hud.show_for_warm_up.bind(false)])
	var seen: Dictionary = {}
	for inst: CreatureInstance in GameManager.get_party():  # anyone of them may have to step in
		seen[inst.data] = true
	# The species of the areas nearest the village, where a session starts.
	var areas := CreatureDB.get_areas()
	areas.sort_custom(func(a: AreaData, b: AreaData) -> bool: return a.center.length() - a.radius < b.center.length() - b.radius)
	for area: AreaData in areas.slice(0, NEAR_AREAS):
		for data: CreatureData in area.get_species():
			seen[data] = true
	for data: CreatureData in seen:
		out.append(["creature " + String(data.id), _creature.bind(data)])
	return out


static func _bar(holder: Node3D) -> Callable:
	var bar := OverheadBar.new()
	holder.add_child(bar)
	bar.visible = true
	return Callable()


static func _ring(holder: Node3D) -> Callable:
	var ring := TargetRing.new()
	holder.add_child(ring)
	ring.global_position = holder.global_position
	ring.scale = Vector3(0.05, 1.0, 0.05)
	ring.visible = true
	return Callable()


static func _nameplate(holder: Node3D) -> Callable:
	var label: Label3D = WildMob.make_nameplate()
	holder.add_child(label)
	label.text = GLYPHS
	_fade(label)
	return Callable()


static func _text(holder: Node3D) -> Callable:
	var text := CombatText.new()
	holder.add_child(text)
	for crit: bool in [false, true]:
		text.show_text(holder.global_position, GLYPHS, WorldCombat.Kind.INFO, crit)
	text.set_process(false)
	for label: Node in text.get_children():
		_fade(label as Label3D)
	return Callable()


## Labels keep their size at any distance, so they are made nearly invisible instead of small.
static func _fade(label: Label3D) -> void:
	label.modulate.a = 0.01
	label.outline_modulate.a = 0.01


static func _creature(holder: Node3D, data: CreatureData) -> Callable:
	var model := CreatureModel.instance_fitted(data.model_scene, 0.05, 0.0, data.paint_preset)
	if model != null:
		holder.add_child(model)
		var anim := CreatureModel.find_animation_player(model)
		var clip: StringName = CreatureModel.first_clip(anim, CreatureModel.IDLE_CLIPS)
		if clip != &"":
			anim.play(clip)
	return Callable()
