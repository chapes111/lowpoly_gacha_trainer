class_name MapManager
extends Node
## Holds the current map: the shell's "Map" node (a scenes/maps/<id>.tscn) and its MapData. Game code asks
## `MapManager.current()` for the map's rules (safe zones, town name, areas) instead of hard-coding Route 1, and
## `MapManager.is_safe()` for the safe zones. With no MapManager in the tree (unit tests), Route 1 is current.
##
## Travel (a Gate asks through request_travel): blocked in combat, by a closed or locked gate; else "Travel to X?".
## Yes: the input lock is taken, the next map loads on a thread while the screen fades to black, the old map is
## freed (its mobs go back to the pool, its camp timers are kept), the new one is added as "Map", the trainer
## stands at the target gate's arrival point (2-tick hold) with the creature beside it, two frames render behind
## the black (the new map's materials compile there, not in front of the player), then it fades back in.

signal map_changed(map: MapData)
## Every finished travel: the map ids and the milliseconds from "Travel" to control again, with the parts.
signal travelled(report: Dictionary)

const DEFAULT_MAP: StringName = &"route1"
const MAP_NODE: String = "Map"
const FADE_SECONDS: float = 0.25
## Frames rendered behind the black before fading in (shader compiles of the new map happen there).
const WARM_FRAMES: int = 2
## The desktop target from "Travel" to control again (the bench reports against it).
const TARGET_MS: int = 2000
## The trainer steps this far back out of a gate's trigger after "Stay" or a refusal.
const STEP_BACK: float = 3.0
## Prefetch: within this distance of an open gate, the gate's target map (its scene and ground scene) starts loading
## on a thread, so confirming the travel mostly swaps maps. Walking past PREFETCH_DROP drops it again.
const PREFETCH_RANGE: float = 100.0
const PREFETCH_DROP: float = 130.0
const PREFETCH_CHECK: float = 0.5

static var _current: MapData = null
## F1 "Open all gates": locked gates open (closed ones stay closed). Session only.
static var gates_forced_open: bool = false

var map_node: MapRoot = null
var is_travelling: bool = false
## Seconds of each fade (tests shorten it).
var fade_seconds: float = FADE_SECONDS
var last_report: Dictionary = {}
var _confirm: TravelConfirm = null
var _fade: ColorRect = null
var _pending: Gate = null
## The map being prefetched (null: none), the paths it loads, and what has finished loading (held so it stays cached).
var prefetch_map: MapData = null
var _prefetch_paths: PackedStringArray = PackedStringArray()
var _prefetched: Dictionary = {}
var _prefetch_check: float = 0.0
## Every threaded load asked for and not yet collected (one at most per file: each request needs exactly one get).
var _loading: PackedStringArray = PackedStringArray()


func _enter_tree() -> void:
	add_to_group(&"map_manager")


func _ready() -> void:
	map_node = get_parent().get_node_or_null(MAP_NODE) as MapRoot
	_current = map_node.get_data() if map_node != null else CreatureDB.get_map(DEFAULT_MAP)
	_confirm = TravelConfirm.new()
	_confirm.name = "TravelConfirm"
	add_child(_confirm)
	_confirm.answered.connect(_on_answered)
	var layer := CanvasLayer.new()
	layer.name = "Fade"
	layer.layer = 60
	add_child(layer)
	_fade = ColorRect.new()
	_fade.color = Color(0.0, 0.0, 0.0, 0.0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.visible = false
	layer.add_child(_fade)


func _exit_tree() -> void:
	_current = null
	# A load left running on its thread would outlive the game: collect it (waits for it) and let it go.
	for path: String in _loading:
		ResourceLoader.load_threaded_get(path)
	_loading = PackedStringArray()
	prefetch_map = null
	_prefetch_paths = PackedStringArray()
	_prefetched.clear()


func _process(delta: float) -> void:
	_prefetch_check -= delta
	if _prefetch_check > 0.0 or is_travelling:
		return
	_prefetch_check = PREFETCH_CHECK
	_update_prefetch()


## Starts, keeps or drops the prefetch by the trainer's distance to the open gates of this map; collects finished loads.
func _update_prefetch() -> void:
	var player := get_tree().get_first_node_in_group(&"player") as Node3D
	if player == null:
		return
	var best: GateData = null
	var best_d: float = INF
	for gate: GateData in current().gates:
		var d: float = Vector2(player.global_position.x - gate.position.x, player.global_position.z - gate.position.z).length()
		if d < best_d and gate.is_open() and CreatureDB.get_map(gate.target_map) != null:
			best_d = d
			best = gate
	var want: MapData = CreatureDB.get_map(best.target_map) if best != null else null
	if prefetch_map != null and (want != prefetch_map or best_d > PREFETCH_DROP):
		cancel_prefetch()
	if prefetch_map == null and want != null and best_d < PREFETCH_RANGE:
		_start_prefetch(want)
	_update_prefetch_collect()


func _start_prefetch(map: MapData) -> void:
	prefetch_map = map
	_prefetch_paths = PackedStringArray([map.scene_path])
	if not map.ground_scene.is_empty() and ResourceLoader.exists(map.ground_scene):
		_prefetch_paths.append(map.ground_scene)
	for path: String in _prefetch_paths:
		_request(path)
	print("MAP prefetch %s" % map.id)


## Starts a threaded load of `path` unless one is already running.
func _request(path: String) -> void:
	if not _loading.has(path) and ResourceLoader.load_threaded_request(path) == OK:
		_loading.append(path)


## Collects the load of `path` (waits for it when `wait`); null when it isn't finished or wasn't asked for.
func _collect(path: String, wait: bool) -> Resource:
	if not _loading.has(path):
		return null
	if not wait and ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return null
	_loading.remove_at(_loading.find(path))
	return ResourceLoader.load_threaded_get(path)


## Drops the prefetched map (the trainer walked away). A load still running finishes on its thread and is let go
## when collected (Godot can't stop one).
func cancel_prefetch() -> void:
	if prefetch_map == null:
		return
	print("MAP prefetch dropped %s" % prefetch_map.id)
	prefetch_map = null  # loads still running stay in _loading: collected (and let go) when they finish
	_prefetch_paths = PackedStringArray()
	_prefetched.clear()


## True when every file of `map` has finished loading in the background.
func is_prefetched(map: MapData) -> bool:
	if map != prefetch_map:
		return false
	_update_prefetch_collect()
	return _prefetched.size() == _prefetch_paths.size()


func _update_prefetch_collect() -> void:
	for path: String in _loading.duplicate():
		var res := _collect(path, false)
		if res != null and _prefetch_paths.has(path):
			_prefetched[path] = res  # held: it stays in the cache until travel uses it


## The current map (Route 1 when no MapManager has set one).
static func current() -> MapData:
	if _current == null:
		return CreatureDB.get_map(DEFAULT_MAP)
	return _current


static func current_id() -> StringName:
	var map := current()
	return map.id if map != null else DEFAULT_MAP


## Inside one of the current map's safe zones: no aggro, no engaging; chasing mobs evade at its edge.
static func is_safe(pos: Vector3) -> bool:
	var map := current()
	return map != null and map.is_safe(pos)


## A node of the current map by its path inside the map scene ("Town/Merchant"), or null.
func map_node_at(path: String) -> Node:
	return map_node.get_node_or_null(path) if map_node != null else null


## Where a whiteout, a fall or a new game puts the trainer on the current map.
func spawn_point() -> Vector3:
	var marker := map_node_at("SpawnPoint") as Marker3D
	return marker.global_position if marker != null else current().spawn


func get_confirm() -> TravelConfirm:
	return _confirm


# --- Travel -------------------------------------------------------------------------------------------------------

## What a gate says when the trainer walks in: "" = it asks to travel; else the refusal toasted.
func refusal(gate: GateData) -> String:
	var wc := get_tree().get_first_node_in_group(&"world_combat") as WorldCombat
	if wc != null and wc.is_fighting():
		return "Can't leave while in combat"
	if gate.is_closed():
		return gate.closed_text
	if not gate.is_open():
		var quest := CreatureDB.get_quest(gate.unlock_quest)
		return "The way opens after \"%s\"" % (quest.title if quest != null else String(gate.unlock_quest))
	if CreatureDB.get_map(gate.target_map) == null:
		return "The road leads nowhere yet"
	return ""


## A Gate's trigger was entered: refuse (toast, step back) or ask "Travel to X?".
func request_travel(gate: Gate, who: Node3D = null) -> void:
	if is_travelling or _confirm.is_open or GameManager.is_input_locked:
		return
	var why := refusal(gate.data)
	if who is CreatureAvatar and why.is_empty():
		why = "Can't leave while in combat"  # steering a creature means a fight is on
	if not why.is_empty():
		GameManager.toast(why)
		_step_back(gate, who)
		return
	_pending = gate
	_confirm.ask(CreatureDB.get_map(gate.data.target_map).title_with_band())


func _on_answered(go: bool) -> void:
	var gate := _pending
	_pending = null
	if gate == null or not is_instance_valid(gate):
		return
	if go:
		travel(gate.data)
	else:
		_step_back(gate)


## Moves the trainer out of the gate's trigger, back down the road (the gate's local +Z: travellers go through
## along -Z, tools/worldkit.py gate()).
func _step_back(gate: Gate, who: Node3D = null) -> void:
	var away: Vector3 = gate.global_transform.basis.z
	away.y = 0.0
	var at := gate.global_position + away.normalized() * (gate.data.radius + STEP_BACK)
	at.y = WorldTerrain.height_at(at.x, at.z) + 0.5
	if who is CreatureAvatar:
		var creature := who as CreatureAvatar
		creature.global_position = at
		creature.velocity = Vector3.ZERO
		return
	var player := get_tree().get_first_node_in_group(&"player") as PlayerController
	if player != null:
		player.teleport(at)


## Debug: travels to `map_id` through the current map's gate that leads there (any lock ignored), else to its
## spawn point.
func travel_to(map_id: StringName) -> void:
	for gate: GateData in current().gates:
		if gate.target_map == map_id:
			travel(gate)
			return
	var direct := GateData.new()
	direct.target_map = map_id
	travel(direct)


## Goes through `gate` to its target map. Returns when the trainer has control again.
func travel(gate: GateData) -> void:
	var target := CreatureDB.get_map(gate.target_map)
	if is_travelling or target == null:
		return
	var arrive := target.get_gate(gate.target_gate)
	is_travelling = true
	var from_id := current_id()
	var t0: int = Time.get_ticks_msec()
	GameManager.push_ui_lock()
	var prefetched: bool = is_prefetched(target)
	if target != prefetch_map:
		cancel_prefetch()
		_start_prefetch(target)  # starts now, under the fade
	await _fade_to(1.0)
	var t_faded: int = Time.get_ticks_msec()
	var player := get_tree().get_first_node_in_group(&"player") as PlayerController
	var wc := get_tree().get_first_node_in_group(&"world_combat") as WorldCombat
	if wc != null:
		wc.set_target(null)
		wc.end_possession()
	if player != null:
		player.clear_interactions()
	for path: String in _prefetch_paths:
		if not _prefetched.has(path):
			_prefetched[path] = _collect(path, true)  # waits for what is still loading
	var packed := _prefetched.get(target.scene_path) as PackedScene
	if packed == null:
		packed = load(target.scene_path) as PackedScene
	var t_loaded: int = Time.get_ticks_msec()
	# Out with the old map: its mobs go back to the pool first (they stand on its ground).
	var spawner := get_tree().get_first_node_in_group(&"mob_spawner") as MobSpawner
	if spawner != null:
		spawner.set_map(target.id)
	var root := get_parent()
	if map_node != null:
		root.remove_child(map_node)
		map_node.queue_free()
	map_node = null
	await get_tree().process_frame
	var t_freed: int = Time.get_ticks_msec()
	var next := packed.instantiate() as MapRoot
	next.name = MAP_NODE
	root.add_child(next)
	root.move_child(next, 0)
	map_node = next
	_current = target
	var t_added: int = Time.get_ticks_msec()
	if player != null:
		player.spawn_position = spawn_point()
		var at: Vector3 = arrive.arrival_position if arrive != null else spawn_point()
		player.teleport(at)
		player.face(arrive.arrival_yaw if arrive != null else 0.0)
	if wc != null and wc.avatar != null:
		wc.avatar.snap_to_trainer()
	map_changed.emit(target)
	var t_signal: int = Time.get_ticks_msec()
	var frames: PackedInt32Array = []
	for i: int in WARM_FRAMES:
		var tf: int = Time.get_ticks_msec()
		await get_tree().process_frame
		frames.append(Time.get_ticks_msec() - tf)
	var t_warm: int = Time.get_ticks_msec()
	prefetch_map = null  # the map is in; its files stay cached while the map holds them
	_prefetch_paths = PackedStringArray()
	_prefetched.clear()
	_prefetch_check = 0.0
	await _fade_to(0.0)
	GameManager.pop_ui_lock()
	is_travelling = false
	var t_end: int = Time.get_ticks_msec()
	last_report = {"from": String(from_id), "to": String(target.id), "ms": t_end - t0, "fade_out": t_faded - t0,
		"load": t_loaded - t_faded, "free": t_freed - t_loaded, "add": t_added - t_freed, "warm": t_warm - t_added, "signal": t_signal - t_added, "frames": frames,
		"fade_in": t_end - t_warm, "prefetched": prefetched}
	print("MAP %s->%s %d ms (fade out %d, load %d, free %d, add %d, warm %d [map screens %d, frames %s], fade in %d)%s" % [
		from_id, target.id, last_report["ms"], last_report["fade_out"], last_report["load"], last_report["free"],
		last_report["add"], last_report["warm"], last_report["signal"], frames, last_report["fade_in"],
		" prefetched" if prefetched else ""])
	travelled.emit(last_report)


func _fade_to(alpha: float) -> void:
	_fade.visible = true
	var tween := create_tween()
	tween.tween_property(_fade, "color:a", alpha, fade_seconds)
	await tween.finished
	_fade.visible = alpha > 0.0
