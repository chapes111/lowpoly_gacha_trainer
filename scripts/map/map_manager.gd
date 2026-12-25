class_name MapManager
extends Node
## Holds the current map: the shell's "Map" node (a scenes/maps/<id>.tscn) and its MapData. Game code asks
## `MapManager.current()` for the map's rules (safe zones, town name, areas) instead of hard-coding Route 1, and
## `MapManager.is_safe()` for the safe zones. With no MapManager in the tree (unit tests), Route 1 is current.
##
## Travel (a Gate asks through request_travel): blocked in combat, by a closed or locked gate; else "Travel to X?".
## Yes: the input lock is taken, the next map loads on a thread while the screen fades to a "Travelling to X…" card, the old map is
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
## Creatures that go into a dungeon (party slots 1 to this).
const DUNGEON_TEAM: int = 3

static var _current: MapData = null
## F1 "Open all gates": locked gates open (closed ones stay closed). Session only.
static var gates_forced_open: bool = false

var map_node: MapRoot = null
var is_travelling: bool = false
## Seconds of each fade (tests shorten it).
var fade_seconds: float = FADE_SECONDS
var last_report: Dictionary = {}
var _confirm: TravelConfirm = null
## The travel card: black, "Travelling to Larkhaven…" and the destination's level band; faded in and out as one.
var _fade: Control = null
var _card_title: Label = null
var _card_band: Label = null
var _pending: Gate = null
## Every threaded load asked for and not yet collected (one at most per file: each request needs exactly one get).
var _loading: PackedStringArray = PackedStringArray()
## The trainer's last spot and facing out of combat on this map: what a save writes (never a spot mid-fight).
var _safe_pos: Vector3 = Vector3.ZERO
var _safe_yaw: float = 0.0
var _has_safe: bool = false
var _track_check: float = 0.0
## Seconds between position checks.
const TRACK_SECONDS: float = 0.25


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
	_fade = Control.new()
	_fade.name = "Card"
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.modulate.a = 0.0
	_fade.visible = false
	layer.add_child(_fade)
	var black := ColorRect.new()
	black.color = Color(0.03, 0.025, 0.02, 1.0)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	black.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.add_child(black)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	_fade.add_child(box)
	_card_title = _card_label(box, 40, Color(1.0, 0.86, 0.5))
	_card_band = _card_label(box, 22, Color(0.85, 0.8, 0.7))


func _card_label(box: Container, size: int, col: Color) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override(&"font_size", size)
	label.add_theme_color_override(&"font_color", col)
	label.add_theme_color_override(&"font_outline_color", Color(0.0, 0.0, 0.0))
	label.add_theme_constant_override(&"outline_size", 6)
	box.add_child(label)
	return label


## The travel card's two lines (the smoke test reads them while travelling).
func card_text() -> String:
	return "%s\n%s" % [_card_title.text, _card_band.text]


func _physics_process(delta: float) -> void:
	_track_check -= delta
	if _track_check > 0.0 or is_travelling:
		return
	_track_check = TRACK_SECONDS
	var player := get_tree().get_first_node_in_group(&"player") as PlayerController
	if player == null or player.is_settling() or not player.is_on_floor():
		return
	var wc := get_tree().get_first_node_in_group(&"world_combat") as WorldCombat
	if wc != null and wc.is_fighting():
		return
	remember(player.global_position, player.facing())


## The trainer stands safely at `pos` facing `yaw` on the current map (out of combat; or the respawn point).
## In a dungeon only the entrance is remembered, so loading puts you there.
func remember(pos: Vector3, yaw: float) -> void:
	if current().kind == MapData.Kind.DUNGEON:
		pos = spawn_point()
		yaw = 0.0
	_safe_pos = pos
	_safe_yaw = yaw
	_has_safe = true


## A new game: the next save writes no position, so the next boot starts at Route 1's spawn (whatever map this is).
func forget_position() -> void:
	_has_safe = false


## Writes the current map and the last spot out of combat into `save` (GameManager.save_game calls it).
func write_position(save: SaveData) -> void:
	save.current_map = String(current_id())
	save.map_position = _safe_pos
	save.map_yaw = _safe_yaw
	save.has_map_position = _has_safe


## Boot (main.gd): the save's map and spot, with the load grace; old saves and new games start at Route 1's spawn.
func boot_from_save(player: PlayerController) -> void:
	if not player.respawned.is_connected(_on_respawned):
		player.respawned.connect(_on_respawned.bind(player))  # a whiteout saves at the respawn point at once
	var save := GameManager.save_data
	var map_id: StringName = StringName(save.current_map) if save.has_map_position else DEFAULT_MAP
	var placed: bool = save.has_map_position and CreatureDB.get_map(map_id) != null
	if not placed:
		map_id = DEFAULT_MAP
	if map_id != current_id():
		load_initial(map_id)
	player.clear_interactions()
	player.spawn_position = spawn_point()
	if placed:
		player.teleport(save.map_position)
		player.face(save.map_yaw)
		remember(save.map_position, save.map_yaw)
		WildMob.start_load_grace()
	else:
		player.respawn()
		remember(spawn_point(), 0.0)
	var wc := get_tree().get_first_node_in_group(&"world_combat") as WorldCombat
	if wc != null and wc.avatar != null:
		wc.avatar.snap_to_trainer()


func _on_respawned(player: PlayerController) -> void:
	player.clear_interactions()
	remember(player.global_position, player.facing())


## Makes `map_id` the current map at once, without a fade (boot, behind the start menu).
func load_initial(map_id: StringName) -> void:
	var target := CreatureDB.get_map(map_id)
	if target == null or (target == _current and map_node != null):
		return
	var packed := load(target.scene_path) as PackedScene
	var spawner := get_tree().get_first_node_in_group(&"mob_spawner") as MobSpawner
	if spawner != null:
		spawner.set_map(target.id)
	var root := get_parent()
	if map_node != null:
		root.remove_child(map_node)
		map_node.free()  # now: its deferred setup calls (givers, slot levers) are dropped, not run outside the tree
	var next := packed.instantiate() as MapRoot
	next.name = MAP_NODE
	root.add_child(next)
	root.move_child(next, 0)
	map_node = next
	_current = target
	var player := get_tree().get_first_node_in_group(&"player") as PlayerController
	if player != null:
		player.clear_interactions()
	map_changed.emit(target)


## The current map's gate on the way to `map_id` (the first hop over the maps' gates), or null.
func gate_toward(map_id: StringName) -> Gate:
	var first_hop: Dictionary = {}  # map id -> the current map's gate id that leads towards it
	var queue: Array[StringName] = []
	for gate: GateData in current().gates:
		if not first_hop.has(gate.target_map) and CreatureDB.get_map(gate.target_map) != null:
			first_hop[gate.target_map] = gate.id
			queue.append(gate.target_map)
	while not queue.is_empty() and not first_hop.has(map_id):
		var at: StringName = queue.pop_front()
		for gate: GateData in CreatureDB.get_map(at).gates:
			if not first_hop.has(gate.target_map) and gate.target_map != current_id() and CreatureDB.get_map(gate.target_map) != null:
				first_hop[gate.target_map] = first_hop[at]
				queue.append(gate.target_map)
	if not first_hop.has(map_id) or map_node == null:
		return null
	for node: Node in map_node.get_node("Gates").get_children():
		if node is Gate and (node as Gate).data != null and (node as Gate).data.id == first_hop[map_id]:
			return node as Gate
	return null


func _exit_tree() -> void:
	_current = null
	# A load left running on its thread would outlive the game: collect it (waits for it) and let it go.
	for path: String in _loading:
		ResourceLoader.load_threaded_get(path)
	_loading = PackedStringArray()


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
	var target := CreatureDB.get_map(gate.data.target_map)
	_confirm.ask(target.title_with_band(), gate_details(target))


## The second part of a gate's question: the team going into a dungeon (party slots 1-3, the fainted and the empty
## places marked), or what leaving one does.
static func gate_details(target: MapData) -> String:
	if target.kind == MapData.Kind.DUNGEON:
		var lines: PackedStringArray = ["You bring:"]
		var party := GameManager.get_party()
		for i: int in DUNGEON_TEAM:
			if i >= party.size():
				lines.append("%d. (empty place)" % (i + 1))
				continue
			var inst: CreatureInstance = party[i]
			var role := CreatureDB.get_role(inst.data.role)
			lines.append("%d. %s, %s, Lv %d%s" % [i + 1, inst.get_display_name(),
				role.display_name if role != null else "?", inst.level, " (fainted)" if inst.is_fainted() else ""])
		return "\n".join(lines)
	return "Leaving resets the dungeon." if current().kind == MapData.Kind.DUNGEON else ""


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
	var paths := PackedStringArray([target.scene_path])
	if not target.ground_scene.is_empty() and ResourceLoader.exists(target.ground_scene):
		paths.append(target.ground_scene)
	for path: String in paths:
		_request(path)  # loads on a thread under the fade
	_card_title.text = "Travelling to %s…" % target.display_name
	_card_band.text = target.level_band()
	await _fade_to(1.0)
	var t_faded: int = Time.get_ticks_msec()
	var player := get_tree().get_first_node_in_group(&"player") as PlayerController
	var wc := get_tree().get_first_node_in_group(&"world_combat") as WorldCombat
	if wc != null:
		wc.set_target(null)
		wc.end_possession()
	if player != null:
		player.clear_interactions()
	var loaded: Array[Resource] = []  # held until the map is in (the ground scene stays cached for it)
	for path: String in paths:
		loaded.append(_collect(path, true))  # waits for what is still loading
	var packed := loaded[0] as PackedScene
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
		remember(at, arrive.arrival_yaw if arrive != null else 0.0)
	if wc != null and wc.avatar != null:
		wc.avatar.snap_to_trainer()
	map_changed.emit(target)
	GameManager.emit_event(&"map_entered", {"map": String(target.id)})
	var t_signal: int = Time.get_ticks_msec()
	var frames: PackedInt32Array = []
	for i: int in WARM_FRAMES:
		var tf: int = Time.get_ticks_msec()
		await get_tree().process_frame
		frames.append(Time.get_ticks_msec() - tf)
	var t_warm: int = Time.get_ticks_msec()
	loaded.clear()
	GameManager.save_game()  # saved on every transition, at the arrival point
	await _fade_to(0.0)
	GameManager.pop_ui_lock()
	is_travelling = false
	var t_end: int = Time.get_ticks_msec()
	last_report = {"from": String(from_id), "to": String(target.id), "ms": t_end - t0, "fade_out": t_faded - t0,
		"load": t_loaded - t_faded, "free": t_freed - t_loaded, "add": t_added - t_freed, "warm": t_warm - t_added, "signal": t_signal - t_added, "frames": frames,
		"fade_in": t_end - t_warm}
	print("MAP %s->%s %d ms (fade out %d, load %d, free %d, add %d, warm %d [map screens %d, frames %s], fade in %d)" % [
		from_id, target.id, last_report["ms"], last_report["fade_out"], last_report["load"], last_report["free"],
		last_report["add"], last_report["warm"], last_report["signal"], frames, last_report["fade_in"]])
	travelled.emit(last_report)


func _fade_to(alpha: float) -> void:
	_fade.visible = true
	var tween := create_tween()
	tween.tween_property(_fade, "modulate:a", alpha, fade_seconds)
	await tween.finished
	_fade.visible = alpha > 0.0
