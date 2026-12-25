extends Node
## World benchmark: boots through the start menu like a player, then runs one scripted route, the same on
## desktop and web; prints and shows JSON.
##   desktop: godot res://tests/world_bench.tscn -- [soak] [novsync] [nowarm] [only=<phases>] [area=<id>] [shots=<dir>]
## drop=<node>,<node>: frees those world nodes after loading (A/B a system's cost, e.g. drop=Quests,QuestManager).
## only=hud (asked for by name): a still of the HUD with a tutorial goal, five tracked quests and a fight, for layout checks.
## only=map (asked for by name): the world map with half the areas discovered, a focused quest and a waypoint.
## only=gates (asked for by name): Route 1's east gate locked (toast), its "Travel to Larkhaven?" confirm, Larkhaven on
## arrival and at its plaza (shots), and the real travel time both ways against MapManager.TARGET_MS.
## only=larkhaven (asked for by name): the look of Larkhaven (arrival, square, inn, shop, outskirts, east gate,
## Route 1's Eastwatch Post and tavern, the F1 panel at this resolution, the travel card) and travel times both ways.
## only=ortho (asked for by name): a top-down orthographic render of the whole map (ortho.png) for tools/bake_map.py;
## map=<id> renders another map (Larkhaven: map=larkhaven).
##   web:     index.html?soak=1&nowarm&only=engage   (export preset WebBench, tools/serve_bench.py)
## Phases: engage, areas, village, path, hills, fight, hilltop (the default), and on request: party, firstuse, load, look.
## areas = a run through the area with the most mobs and a fight there, all its camps awake.
## party = tank, healer and damage (companions playing) against 8 mobs; run it alone.
## look = still shots of fixed views (gate, vista, plaza, tavern, shrine, hills) with the HUD hidden; on the desktop
## looks=<json file> repeats them per named light setup: {"name": {"env": {property: value}, "sun": {..}, "sky": {..}}}.
## engage = Goldmeadow's real mobs from first sight to the first kill; firstuse = each effect alone (use nowarm).
## Asked for by name: paint_ab (painted look A/B), crowd (40 mobs), lookfix (painted review shots with model masks for
## tools/look_check.py, and every species' fitted height), model_check (stage 3's candidate models from build/).
## On the web the result is shown on the page with a Copy button and also POSTed to result (serve_bench.py).
## "BENCH SHOT <name>" marks a still moment for a screenshot. Uses its own save file.

const WORLD: String = "res://scenes/main.tscn"
## Frames longer than this are listed one by one in the engage phase.
const LONG_FRAME_MS: float = 34.0
const WALK_YAW_EAST: float = -PI * 0.5

var result: Dictionary = {}
var world: Node3D
var player: PlayerController
var rig: CameraRig
var arm: SpringArm3D
var cam: Camera3D

var _web: bool = OS.has_feature("web")
var _soak: bool = false
var _nowarm: bool = false
var _long: Array = []
var _mark: String = ""
var _begin_usec: int = 0
var _novsync: bool = false
var _shots: String = ""
var _drop: PackedStringArray = PackedStringArray()
var _looks: String = ""
## The areas phase runs here instead of in the area with the most mobs.
var _area_id: StringName = &""
## map=<id>: the map only=ortho renders (default: the map the shell starts on, Route 1).
var _map_id: StringName = &""
## Phases to run (the default set when empty).
var _only: PackedStringArray = PackedStringArray()
var _nan_reported: bool = false
var _recording: bool = false
var _frames: PackedFloat32Array = PackedFloat32Array()
var _cpu: PackedFloat32Array = PackedFloat32Array()
var _last_usec: int = 0
## Ground metrics while a body is being tracked.
var _body: CharacterBody3D = null
var _ground: Dictionary = {}
var _was_dy: float = 0.0
var _cam_clear: float = INF
var _cam_low_frames: int = 0
var _hidden_frames: int = 0


func _ready() -> void:
	GameManager.save_path = "user://world_bench_save.tres"
	AudioManager.settings_path = "user://world_bench_settings.cfg"
	FxSettings.settings_path = "user://world_bench_settings.cfg"
	StartMenu.show_on_boot = true
	Onboarding.enabled = false
	GameManager.new_game()
	GameManager.set_tutorial_step(SaveData.TUTORIAL_DONE)
	GameManager.save_data.tips_enabled = false
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if _web:
		args = String(JavaScriptBridge.eval("location.search.slice(1)")).replace("soak=1", "soak").split("&")
	for a: String in args:
		_soak = _soak or a == "soak"
		_novsync = _novsync or a == "novsync"
		_nowarm = _nowarm or a == "nowarm"
		if a.begins_with("only="):
			_only = a.trim_prefix("only=").split(",")
		if a.begins_with("area="):
			_area_id = a.trim_prefix("area=")
		if a.begins_with("map="):
			_map_id = a.trim_prefix("map=")
		if a.begins_with("looks="):
			_looks = a.trim_prefix("looks=")
		if a.begins_with("shots="):
			_shots = a.trim_prefix("shots=")
		if a.begins_with("drop="):
			_drop = a.trim_prefix("drop=").split(",")
	if _only.has("hud"):
		Onboarding.enabled = true
		GameManager.set_tutorial_step(3)
	if _only.has("party"):
		WorldCombat.party_size = CombatConfig.MAX_ACTIVE_CREATURES
		for id: StringName in [&"pebblepup", &"leafkit"]:
			GameManager.add_creature(CreatureDB.get_creature(id), 5)
	get_viewport().gui_disable_input = true  # a stray key or click must not open a menu mid-run
	if _novsync:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_run.call_deferred()


func _process(_delta: float) -> void:
	var now: int = Time.get_ticks_usec()
	if _recording and _last_usec > 0:
		var ms: float = (now - _last_usec) / 1000.0
		_frames.append(ms)
		if ms > LONG_FRAME_MS:
			_long.append({"ms": snappedf(ms, 0.1), "at_s": snappedf((now - _begin_usec) / 1000000.0, 0.01), "after": _mark})
		# A hidden window gets about one frame a second: such a phase measured the compositor, not the game.
		_hidden_frames += 1 if ms > 900.0 else 0
		_cpu.append((Performance.get_monitor(Performance.TIME_PROCESS) + Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0)
	_last_usec = now
	if _recording and cam != null and WorldTerrain.has_terrain():
		var c: Vector3 = cam.global_position
		var clear: float = c.y - WorldTerrain.height_at(c.x, c.z)
		_cam_clear = minf(_cam_clear, clear)
		if clear < cam.near:
			_cam_low_frames += 1


func _physics_process(_delta: float) -> void:
	if _body == null:
		return
	var p: Vector3 = _body.global_position
	if not _nan_reported:
		for n: Node3D in [_body, rig, arm, cam, player, (world.get_node("WorldCombat") as WorldCombat).avatar]:
			if not n.global_transform.is_finite():
				_nan_reported = true
				print("BENCH NAN in ", n.name, " ", n.global_transform, " body ", p, " vel ", _body.velocity)
	var gap: float = p.y - WorldTerrain.height_at(p.x, p.z)
	_ground.ticks += 1
	_ground.airborne += 0 if _body.is_on_floor() else 1
	_ground.gap_max = maxf(_ground.gap_max, gap)
	_ground.gap_min = minf(_ground.gap_min, gap)
	var speed: float = Vector2(_body.get_real_velocity().x, _body.get_real_velocity().z).length()
	_ground.speed_sum += speed
	_ground.stalled += 1 if speed < 1.0 else 0
	# Jitter: the height above ground flips direction by more than 1 cm from one tick to the next.
	var dy: float = gap - float(_ground.last_gap)
	if dy * _was_dy < 0.0 and minf(absf(dy), absf(_was_dy)) > 0.01:
		_ground.jitter += 1
	_was_dy = dy
	_ground.last_gap = gap
	_ground.slope_max = maxf(_ground.slope_max, WorldTerrain.slope_deg_at(p.x, p.z))


## A menu freezes the world; then the numbers mean nothing.
func _on_lock(locked: bool) -> void:
	if locked:
		var open: Array = world.find_children("*", "CanvasLayer", true, false).filter(func(n: Node) -> bool: return n is ModalUI and (n as ModalUI).visible).map(func(n: Node) -> String: return String(n.name))
		print("BENCH INPUT LOCKED by ", open)
		result["INVALID_input_locked"] = str(open)


func _run() -> void:
	result = {"platform": OS.get_name(), "engine": Engine.get_version_info()["string"], "vsync": not _novsync,
		"gpu": RenderingServer.get_video_adapter_name(), "refresh_hz": DisplayServer.screen_get_refresh_rate(),
		"window": [get_window().size.x, get_window().size.y], "phases": {}}
	if _web:
		result["engine_ready_ms"] = roundi(JavaScriptBridge.eval("performance.now()"))
		result["user_agent"] = JavaScriptBridge.eval("navigator.userAgent")
		result["gpu"] = JavaScriptBridge.eval("(()=>{const g=document.createElement('canvas').getContext('webgl2');const e=g&&g.getExtension('WEBGL_debug_renderer_info');return e?g.getParameter(e.UNMASKED_RENDERER_WEBGL):'hidden'})()")
	if _only.has("load"):
		await _load_breakdown()
		_finish()
		return
	_status("loading the world")
	var t0: int = Time.get_ticks_msec()
	CombatWarmup.enabled = not _nowarm
	await _load_world(WORLD)
	result["world_load_ms"] = Time.get_ticks_msec() - t0
	if _web:
		result["first_world_frame_ms"] = roundi(JavaScriptBridge.eval("performance.now()"))
	result["scattered"] = (world.get_node("Map/Scatter") as WorldScatter).instance_total
	await _boot_menu()
	GameManager.input_lock_changed.connect(_on_lock)
	WildMob.aggro_enabled = false  # nobody interrupts the route; the fight phase pulls by hand
	await _wait(3.0)

	if _only.has("hud"):
		await _phase_hud()
	if _only.has("map"):
		await _phase_map()
	if _only.has("ortho"):
		await _phase_ortho()
	if _only.has("dungeon"):
		await _phase_dungeon()
		_finish()
		return
	if _only.has("gates"):
		await _phase_gates()
	if _only.has("larkhaven"):
		await _phase_larkhaven()
	if _only.has("look"):
		await _phase_look()
	if _only.has("paint_ab"):
		await _phase_paint_ab()
	if _only.has("crowd"):
		await _phase_crowd()
	if _only.has("lookfix"):
		_print_species_heights()
		await _phase_lookfix()
	if _only.has("model_check"):
		await _phase_model_check()
	if _only.has("crowd_diag"):
		await _phase_crowd_diag()
	if _only.has("firstuse"):
		await _phase_first_use()
	if _wants("engage"):
		await _phase_engage()
	if _wants("areas"):
		await _phase_areas()
	if _wants("village"):
		_place(Vector3(15.0, 0.5, 0.0), PI * 0.5, -10.0, 7.0)
		await _wait(1.5)
		await _shot("gate")
		_place(Vector3(0.0, 0.5, 10.0), WALK_YAW_EAST, -12.0, 7.0)
		await _measure("village", 10.0)
	if _wants("path"):
		await _phase_path_run()
	if _wants("hills"):
		await _phase_hill_run()
	if _wants("fight"):
		await _phase_fight()
	if _only.has("party"):
		await _phase_party()
	if _wants("hilltop"):
		await _phase_hilltop()
	if _soak:
		await _phase_soak()
	_finish()


func _wants(phase: String) -> bool:
	return _only.is_empty() or _only.has(phase)


## Where the loading time goes (run in a fresh page): each part alone, files then nodes then first frames.
func _load_breakdown() -> void:
	var out: Dictionary = {}
	for part: Array in [["ground_only", "res://scenes/world/terrain3d_ground.tscn"], ["world", WORLD]]:
		var t: int = Time.get_ticks_msec()
		var packed := load(part[1]) as PackedScene
		var t_files: int = Time.get_ticks_msec()
		var node: Node3D = packed.instantiate()
		var eye: Camera3D = null
		if part[0] == "ground_only":
			eye = Camera3D.new()
			eye.position = Vector3(0.0, 30.0, 0.0)
			add_child(eye)
		add_child(node)
		var t_nodes: int = Time.get_ticks_msec()
		for i: int in 3:
			await get_tree().process_frame
		out[part[0]] = {"files_ms": t_files - t, "nodes_ms": t_nodes - t_files, "first_frames_ms": Time.get_ticks_msec() - t_nodes}
		print("BENCH load ", part[0], " ", out[part[0]])
		node.queue_free()
		if eye != null:
			eye.queue_free()
		await _wait(0.5)
	result["load"] = out


## Highest ground east of the village.
func _hilltop_point() -> Vector3:
	var best := Vector3(0, -INF, 0)
	for x: int in range(100, 480, 4):
		for z: int in range(-480, 480, 4):
			var h: float = WorldTerrain.height_at(x, z)
			if h > best.y:
				best = Vector3(x, h, z)
	return best


func _phase_look() -> void:
	var setups: Dictionary = {"": {}}
	if _looks != "":
		setups = JSON.parse_string(FileAccess.get_file_as_string(_looks))
	for hud: Node in get_tree().get_nodes_in_group(&"hud"):
		(hud as CanvasLayer).visible = false
	var top: Vector3 = _hilltop_point()
	var views: Dictionary = {
		"gate": [Vector3(15.0, 0.5, 0.0), PI * 0.5, -10.0, 7.0],
		"vista": [top + Vector3.UP * 0.3, atan2(top.x, top.z), -10.0, 5.0],
		"plaza": [Vector3(0.0, 0.5, 12.0), 0.0, -18.0, 9.0],
		"tavern": [Vector3(-10.0, 0.5, -9.0), 0.0, -12.0, 5.0],
		"shrine": [Vector3(11.0, 0.5, 4.0), 0.0, -8.0, 6.0],
		"hills": [_on_ground(150.0, 120.0), WALK_YAW_EAST, -14.0, 8.0],
	}
	var env: Environment = (world.get_node("Map/WorldEnvironment") as WorldEnvironment).environment
	var sun := world.get_node("Map/Sun") as DirectionalLight3D
	for view: String in views:
		_place(views[view][0], views[view][1], views[view][2], views[view][3])
		await _wait(1.2)
		for setup: String in setups:
			for pair: Array in [[env, "env"], [sun, "sun"], [env.sky.sky_material, "sky"]]:
				var values: Dictionary = (setups[setup] as Dictionary).get(pair[1], {})
				for property: String in values:
					var v: Variant = values[property]
					(pair[0] as Object).set(property, Color(v[0], v[1], v[2]) if v is Array else v)
			await get_tree().process_frame
			await _shot(view if setup == "" else view + "_" + setup)


## Waits behind the start menu until it lets the player in, then continues like a click on Start.
func _boot_menu() -> void:
	var menu := world.get_node("StartMenu") as StartMenu
	var t0: int = Time.get_ticks_msec()
	while not menu.is_open or menu.preparing:
		await get_tree().process_frame
	result["menu_preparing_ms"] = Time.get_ticks_msec() - t0
	result["warm_up"] = CombatWarmup.last_report
	menu._on_continue()


## Worst of the next 10 frame gaps after `action`: what its first use costs.
func _first_use(what: String, action: Callable) -> void:
	for i: int in 20:
		await get_tree().process_frame
	var last: int = Time.get_ticks_usec()
	action.call()
	var worst: int = 0
	for i: int in 10:
		await get_tree().process_frame
		var now: int = Time.get_ticks_usec()
		worst = maxi(worst, now - last)
		last = now
	(result["first_use_ms"] as Dictionary)[what] = snappedf(worst / 1000.0, 0.1)
	print("BENCH first use ", what, " ", worst / 1000.0)


func _phase_first_use() -> void:
	_status("first use of each combat effect")
	result["first_use_ms"] = {}
	var wc := world.get_node("WorldCombat") as WorldCombat
	var spawner := world.get_node("MobSpawner") as MobSpawner
	spawner.set_physics_process(false)
	for m: WildMob in spawner.mobs:
		spawner.release(m)
	_place(_on_ground(45.0, 0.0), 0.0, -15.0, 8.0)
	await _wait(2.0)
	await _first_use("nothing", func() -> void: pass)
	# The parts one by one, standing in the world where a mob would be.
	var spot := Node3D.new()
	world.add_child(spot)
	spot.global_position = _on_ground(45.0, -5.0)
	var leaf: CreatureData = CreatureDB.get_creature(&"leafkit")
	await _first_use("part: model", func() -> void: spot.add_child(CreatureModel.instance_fitted(leaf.model_scene, 1.3)))
	await _first_use("part: nameplate", func() -> void:
		var label: Label3D = WildMob.make_nameplate()
		label.text = "Leafkit Lv5"
		spot.add_child(label))
	await _first_use("part: hp bar", func() -> void:
		var bar := OverheadBar.new()
		spot.add_child(bar)
		bar.position.y = 1.9
		bar.visible = true)
	for part: String in ["disc", "rim"]:
		var ring := TargetRing.new()
		spot.add_child(ring)
		ring.global_position = spot.global_position + Vector3.UP * 0.1
		ring.disc.visible = part == "disc"
		ring.rim.visible = part == "rim"
		await _first_use("part: ring " + part, func() -> void: ring.visible = true)
	spot.queue_free()
	var i: int = 0
	for id: StringName in [&"leafkit", &"pebblepup", &"splashling"]:
		var m: WildMob = spawner.mobs[i]
		var at_mob: Vector3 = _on_ground(41.0 + 2.0 * i, -5.0)
		await _first_use("mob " + String(id), func() -> void:
			m.spawn(CreatureInstance.create(CreatureDB.get_creature(id), 5), at_mob, 0.0, at_mob, 0.0))
		i += 1
	var mob: WildMob = spawner.mobs[0]
	var at: Vector3 = mob.global_position + Vector3.UP * 1.6
	await _first_use("target ring", func() -> void: wc.ring.set_target(mob))
	await _first_use("combat text", func() -> void: wc.combat_text.show_text(at, "12", WorldCombat.Kind.DAMAGE_OUT, false))
	await _first_use("combat text crit", func() -> void: wc.combat_text.show_text(at, "34", WorldCombat.Kind.DAMAGE_OUT, true))
	await _first_use("combat text words", func() -> void: wc.combat_text.show_text(at, "+25 tokens", WorldCombat.Kind.REWARD, false))
	await _first_use("target frame and hotbar", func() -> void: wc.set_target(mob))
	await _first_use("notice", func() -> void: wc.notice.emit("Out of range"))
	await _first_use("possession", func() -> void: wc.begin_possession())
	await _first_use("attack animation", func() -> void: wc.avatar.play_attack())
	await _first_use("cast bar", func() -> void: wc.orb_cast_changed.emit(CreatureDB.get_item(&"basic_orb")))
	wc.avatar.global_position = _on_ground(41.0, -2.5)
	wc.avatar.face_towards(mob.global_position)
	await _first_use("first hit", func() -> void: wc._resolve_hit(wc.unit.moves[0]))
	await _first_use("kill and rewards", func() -> void:
		mob.unit.hp = 0.1
		for n: int in 20:
			if wc.target != null:
				wc._resolve_hit(wc.unit.moves[0]))
	await _first_use("toast", func() -> void: GameManager.toast("A toast"))


## Six mobs in the field outside the gate: first sight, all at once, the first hits and the first kill.
func _phase_engage() -> void:
	_status("first fight in Goldmeadow")
	var wc := world.get_node("WorldCombat") as WorldCombat
	var spawner := world.get_node("MobSpawner") as MobSpawner
	_place(Vector3(15.0, 0.5, 0.0), WALK_YAW_EAST, -12.0, 7.0)
	spawner.set_physics_process(false)
	for m: WildMob in spawner.mobs:
		spawner.release(m)
	var pack: Array[WildMob] = spawner.mobs.slice(0, 6)
	for i: int in 6:
		var spot: Vector3 = _on_ground(42.0 + 3.0 * (i % 3), -12.0 if i < 3 else 12.0, 0.5)
		pack[i].spawn(CreatureInstance.create(CreatureDB.get_creature([&"leafkit", &"pebblepup", &"splashling"][i % 3]), 5), spot, 0.1 * i / 6.0, spot, 5.0)
	await _wait(1.5)
	_begin()
	_mark = "walk from the gate"
	var missed: int = await _run_through([Vector2(27, 0), Vector2(45, -2)] as Array[Vector2], 10.0)
	var seen := _end("first_sight")
	seen["long_frames"] = _long.duplicate()
	var mob: WildMob = null
	for m: WildMob in pack:
		if m.is_alive() and (mob == null or m.global_position.distance_to(player.global_position) < mob.global_position.distance_to(player.global_position)):
			mob = m
	_begin()
	_mark = "target"
	wc.set_target(mob)
	await _wait(0.5)
	_mark = "possession"
	wc.begin_possession()
	await _wait(0.6)
	_mark = "six mobs pulled"
	for m: WildMob in pack:
		m.pull(wc.avatar)
	var t: float = 0.0
	var kills: Array[int] = [0]
	var on_died := func(_m: WildMob) -> void: kills[0] += 1
	mob.died.connect(on_died)
	var crit_shown: bool = false
	while t < 25.0 and kills[0] == 0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		if wc.unit != null:
			wc.unit.heal_full()
		if wc.target != null:
			wc.avatar.face_towards(wc.target.global_position)
		if t > 2.0 and int(t * 60.0) % 100 == 0:
			_mark = "ability"
			wc.use_ability(randi() % maxi(wc.unit.moves.size(), 1))
		if t > 4.0 and not crit_shown:
			crit_shown = true
			_mark = "crit text"
			wc.floating_text.emit(mob.global_position + Vector3.UP * 1.6, "57", WorldCombat.Kind.DAMAGE_OUT, true)
		if t > 8.0 and mob.unit != null and mob.is_alive():
			_mark = "kill"
			mob.unit.hp = minf(mob.unit.hp, 1.0)
	await _wait(1.5)
	var out := _end("engage_to_first_kill")
	out["long_frames"] = _long.duplicate()
	out["killed"] = kills[0] > 0
	out["missed_points"] = missed
	print("BENCH engage ", JSON.stringify(out))
	mob.died.disconnect(on_died)
	for m: WildMob in pack:
		spawner.release(m)
	wc.set_target(null)
	wc.engaged.clear()
	wc.end_possession()
	spawner.set_physics_process(true)


## The area with the most mobs in reach: a run through the middle, then a fight with a pair while the rest live on.
func _phase_areas() -> void:
	var wc := world.get_node("WorldCombat") as WorldCombat
	var spawner := world.get_node("MobSpawner") as MobSpawner
	var best: AreaData = null
	var most: int = 0
	for area: AreaData in CreatureDB.get_areas():
		var n: int = 0
		for camp: MobSpawner.Camp in spawner.camps:
			if Vector2(camp.data.position.x, camp.data.position.z).distance_to(area.center) <= CombatConfig.CAMP_WAKE_RADIUS:
				n += camp.data.count
		if n > most and _area_id == &"" or area.id == _area_id:
			most = n
			best = area
	_status("areas: %s, %d mobs" % [best.display_name, most])
	var c: Vector2 = best.center
	var r: float = best.radius
	_place(_on_ground(c.x - r, c.y, 0.5), WALK_YAW_EAST, -14.0, 8.0)
	_begin()  # the spawning of a whole area counts too
	_mark = "area wakes"
	var spawns: Array[int] = [0]
	var on_spawn := func(m: WildMob) -> void:
		spawns[0] += 1
		_mark = "spawn %d %s" % [spawns[0], m.get_instance().data.id]
	spawner.mob_spawned.connect(on_spawn)
	await _wait(2.0)
	var woke: int = spawns[0]
	_mark = "run"
	var missed: int = await _run_through([c + Vector2(-r * 0.4, r * 0.2), c, c + Vector2(r * 0.4, -r * 0.2), c + Vector2(r * 0.2, r * 0.5), c] as Array[Vector2], 25.0)
	var live: int = spawner.alive_count()
	var run := _end("areas_run")
	run["area"] = best.display_name
	spawner.mob_spawned.disconnect(on_spawn)
	run["mobs"] = live
	run["spawns"] = [woke, spawns[0]]
	run["missed_points"] = missed
	run["long_frames"] = _long.duplicate()
	await _shot("area")
	var foes: Array[WildMob] = []
	for m: WildMob in spawner.mobs:
		if m.is_alive():
			foes.append(m)
	foes.sort_custom(func(a: WildMob, b: WildMob) -> bool: return a.global_position.distance_to(player.global_position) < b.global_position.distance_to(player.global_position))
	foes = foes.slice(0, 2)
	_begin()
	wc.set_target(foes[0])
	wc.begin_possession()
	for m: WildMob in foes:
		m.pull(wc.avatar)
	var t: float = 0.0
	while t < 20.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		if wc.unit != null:
			wc.unit.heal_full()
		for m: WildMob in foes:
			if m.unit != null:
				m.unit.heal_full()
		if wc.target != null:
			wc.avatar.face_towards(wc.target.global_position)
			if int(t * 60.0) % 90 == 0:
				wc.use_ability(randi() % wc.unit.moves.size())
	var out := _end("areas_fight")
	out["mobs"] = spawner.alive_count()
	out["long_frames"] = _long.duplicate()
	print("BENCH areas ", JSON.stringify(run), " ", JSON.stringify(out))
	for m: WildMob in foes:
		spawner.release(m)
	wc.set_target(null)
	wc.engaged.clear()
	wc.end_possession()


func _load_world(path: String) -> void:
	world = (load(path) as PackedScene).instantiate()
	add_child(world)
	await get_tree().process_frame
	await get_tree().process_frame
	player = world.get_node("Player") as PlayerController
	rig = player.get_node("CameraRig") as CameraRig
	arm = rig.get_node("SpringArm3D") as SpringArm3D
	cam = rig.camera
	# The route crosses Thornreach, whose grass still rolls turn-based encounters.
	for patch: Node in get_tree().get_nodes_in_group(&"tall_grass"):
		patch.set_physics_process(false)
	for node_path: String in _drop:
		var dropped := world.get_node_or_null(node_path)
		if dropped == null:  # map nodes (Quests, Scatter...) sit under the shell's Map
			dropped = world.get_node_or_null("Map/" + node_path)
		if dropped != null:
			print("BENCH dropped ", node_path)
			dropped.free()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _place(pos: Vector3, yaw: float, pitch_deg: float, zoom: float) -> void:
	player.teleport(pos)
	_aim(yaw, pitch_deg, zoom)


func _aim(yaw: float, pitch_deg: float, zoom: float) -> void:
	rig.rotation.y = yaw
	rig._pitch = deg_to_rad(pitch_deg)
	arm.rotation.x = rig._pitch
	rig._target_zoom = zoom


func _on_ground(x: float, z: float, up: float = 0.3) -> Vector3:
	return Vector3(x, WorldTerrain.height_at(x, z) + up, z)


func _begin() -> void:
	_frames.clear()
	_long.clear()
	_mark = ""
	_begin_usec = Time.get_ticks_usec()
	_cpu.clear()
	_cam_clear = INF
	_cam_low_frames = 0
	_hidden_frames = 0
	_last_usec = 0
	_recording = true


func _end(phase: String) -> Dictionary:
	_recording = false
	var sorted: PackedFloat32Array = _frames.duplicate()
	sorted.sort()
	var total: float = 0.0
	for f: float in sorted:
		total += f
	var cpu: float = 0.0
	for c: float in _cpu:
		cpu += c
	var n: int = maxi(sorted.size(), 1)
	var out: Dictionary = {
		"fps": snappedf(1000.0 * n / maxf(total, 0.001), 0.1),
		"p95_ms": snappedf(sorted[int((n - 1) * 0.95)], 0.1), "worst_ms": snappedf(sorted[n - 1], 0.1),
		"cpu_ms": snappedf(cpu / n, 0.01),
		"draws": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		"prims": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		"vram_mb": snappedf(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0, 0.1),
	}
	if _hidden_frames > 0:
		out["INVALID_hidden_frames"] = _hidden_frames
	if WorldTerrain.has_terrain():
		out["camera_min_clearance_m"] = snappedf(_cam_clear, 0.01)
		out["camera_below_ground_frames"] = _cam_low_frames
	result["phases"][phase] = out
	print("BENCH ", phase, " ", JSON.stringify(out))
	return out


func _measure(phase: String, seconds: float) -> void:
	_status(phase)
	await _wait(1.0)
	_begin()
	await _wait(seconds)
	_end(phase)


func _track(body: CharacterBody3D) -> void:
	_ground = {"ticks": 0, "airborne": 0, "gap_max": -INF, "gap_min": INF, "jitter": 0, "stalled": 0,
		"speed_sum": 0.0, "slope_max": 0.0, "last_gap": body.global_position.y - WorldTerrain.height_at(body.global_position.x, body.global_position.z)}
	_was_dy = 0.0
	_body = body


func _untrack(out: Dictionary) -> void:
	_body = null
	var n: float = maxf(float(_ground.ticks), 1.0)
	out["ground"] = {"avg_speed": snappedf(_ground.speed_sum / n, 0.01), "airborne_pct": snappedf(100.0 * _ground.airborne / n, 0.1),
		"stalled_ticks": _ground.stalled, "jitter_ticks": _ground.jitter, "ticks": _ground.ticks,
		"gap_min_m": snappedf(_ground.gap_min, 0.001), "gap_max_m": snappedf(_ground.gap_max, 0.001),
		"slope_max_deg": snappedf(_ground.slope_max, 0.1)}
	print("BENCH ground ", JSON.stringify(out["ground"]))


## Runs (real input, real physics) through the points; gives up on a leg after `timeout` seconds.
func _run_through(points: Array[Vector2], timeout: float) -> int:
	var missed: int = 0
	Input.action_press(&"move_forward")
	for p: Vector2 in points:
		var left: float = timeout
		while left > 0.0:
			var to := p - Vector2(player.global_position.x, player.global_position.z)
			if to.length() < 1.5:
				break
			Input.action_press(&"move_forward")  # Godot lets go of held keys when the window loses focus
			rig.rotation.y = lerp_angle(rig.rotation.y, atan2(-to.x, -to.y), 0.08)
			await get_tree().physics_frame
			left -= get_physics_process_delta_time()
		if left <= 0.0:
			missed += 1
	Input.action_release(&"move_forward")
	return missed


func _path_points(from_x: float, to_x: float, step: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var x: float = from_x
	while x <= to_x:
		out.append(Vector2(x, smoothstep(60.0, 150.0, x) * 16.0 * sin((x - 60.0) / 60.0)))
		x += step
	return out


func _phase_path_run() -> void:
	_status("run: the path east")
	_place(Vector3(20.0, 0.5, 0.0), WALK_YAW_EAST, -16.0, 8.0)
	await _wait(0.5)
	_begin()
	_track(player)
	var missed: int = await _run_through(_path_points(40.0, 400.0, 20.0), 8.0)
	var out := _end("run_path")
	_untrack(out)
	out["missed_points"] = missed


## Off the path, across the hills and over one steep patch each way.
func _phase_hill_run() -> void:
	_status("run: across the hills")
	_place(_on_ground(150.0, 120.0), WALK_YAW_EAST, -16.0, 8.0)
	await _wait(0.5)
	_begin()
	_track(player)
	var pts: Array[Vector2] = [Vector2(200, 100), Vector2(240, 150), Vector2(180, 180), Vector2(240, 60), Vector2(300, 80)]
	var missed: int = await _run_through(pts, 25.0)
	var out := _end("run_hills")
	_untrack(out)
	out["missed_points"] = missed
	await _steep_climb()


## Straight up the steepest patch from 14 m below it, then back down. CharacterBody3D climbs up to 45 degrees.
func _steep_climb() -> void:
	var best := Vector2.ZERO
	var steepest: float = 0.0
	for x: int in range(-480, 480, 3):
		for z: int in range(-480, 480, 3):
			var s: float = WorldTerrain.slope_deg_at(x, z)
			if s > steepest:
				steepest = s
				best = Vector2(x, z)
	var n: Vector3 = WorldTerrain.normal_at(best.x, best.y)
	var up := -Vector2(n.x, n.z).normalized()
	var low: Vector2 = best - up * 14.0
	var high: Vector2 = best + up * 14.0
	_place(_on_ground(low.x, low.y), atan2(-up.x, -up.y), -16.0, 8.0)
	await _wait(0.5)
	_begin()
	_track(player)
	var climb: int = await _run_through([high] as Array[Vector2], 8.0)
	var top: float = player.global_position.y
	var descent: int = await _run_through([low] as Array[Vector2], 8.0)
	var out := _end("steep_patch")
	_untrack(out)
	out["steepest_deg"] = snappedf(steepest, 0.1)
	out["climbed"] = climb == 0
	out["descended"] = descent == 0
	out["height_gained_m"] = snappedf(top - _on_ground(low.x, low.y, 0.0).y, 0.1)
	print("BENCH steep ", JSON.stringify(out))


## A steady 14-20 degree hillside east of the safe zone.
func _find_slope() -> Vector2:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i: int in 20000:
		var c := Vector2(rng.randf_range(140.0, 420.0), rng.randf_range(-380.0, 380.0))
		var ok: bool = true
		for dx: int in [-12, 0, 12]:
			for dz: int in [-12, 0, 12]:
				var s: float = WorldTerrain.slope_deg_at(c.x + dx, c.y + dz)
				ok = ok and s > 13.0 and s < 21.0
		if ok:
			return c
	return Vector2(200, 100)


## The busiest HUD: a tutorial goal, five tracked quests with long names, and a fight with a target.
func _phase_hud() -> void:
	_status("hud")
	var qm := world.get_node("QuestManager") as QuestManager
	var names: Array[String] = ["Trouble in the Leafkit Rows", "A Basket of Sweet Clover", "The Pup on Pebble Rise",
		"Static over Sparkwind Hill", "The Long Survey of Rockfall Downs"]
	for i: int in names.size():
		var q := QuestData.new()
		q.id = StringName("bench.hud%d" % i)
		q.title = names[i]
		q.giver_npc_id = &"bench.npc"
		q.turn_in_npc_id = &"bench.npc"
		q.recommended_level = 4 + 2 * i
		for t: int in 1 + i % 3:
			var obj := ObjectiveData.new()
			obj.type = ObjectiveData.Type.KILL if t < 2 else ObjectiveData.Type.VISIT
			obj.species = [&"leafkit", &"sparkmouse"][t % 2]
			obj.area_id = &"rockfall_downs"
			obj.count = 6 if t < 2 else 1
			q.objectives.append(obj)
		qm.register(q)
		qm.accept(q.id)
	var wc := world.get_node("WorldCombat") as WorldCombat
	var spawner := world.get_node("MobSpawner") as MobSpawner
	var area := CreatureDB.get_area(&"goldmeadow_grass")
	_place(_on_ground(area.center.x, area.center.y + 30.0), PI, -18.0, 9.0)
	await _wait(2.0)
	spawner.set_physics_process(false)
	var mob: WildMob = null
	for m: WildMob in spawner.mobs:
		if m.is_alive() and (mob == null or m.global_position.distance_to(player.global_position) < mob.global_position.distance_to(player.global_position)):
			mob = m
	if mob != null:
		wc.set_target(mob)
		mob.pull(wc.avatar)
	await _wait(2.5)
	if wc.unit != null:
		wc.unit.heal_full()
	await _shot("hud_%dx%d" % [get_window().size.x, get_window().size.y])


func _phase_gates() -> void:
	_status("gates")
	GameManager.input_lock_changed.disconnect(_on_lock)  # the confirm and the travel take the lock on purpose
	var maps := world.get_node("MapManager") as MapManager
	var gate := world.get_node("Map/Gates/Gate_east_gate") as Gate
	var g: Vector3 = gate.global_position
	var back: Vector3 = _on_ground(g.x - 12.0, g.z, 0.5)
	GameManager.save_data.completed_quests.erase("route1.road_east")
	GameManager.emit_event(&"gates_changed")
	_place(back, WALK_YAW_EAST, -10.0, 7.0)
	await _wait(1.0)
	player.teleport(g + Vector3.UP * 0.5)
	await _wait(0.7)
	await _shot("gate_locked")
	GameManager.save_data.completed_quests.append("route1.road_east")
	GameManager.emit_event(&"gates_changed")
	_place(back, WALK_YAW_EAST, -10.0, 7.0)
	await _wait(3.0)  # the toast fades
	player.teleport(g + Vector3.UP * 0.5)
	await _wait(0.7)
	await _shot("gate_confirm")
	var travels: Array = []
	maps.get_confirm().travel_button.pressed.emit()
	await maps.travelled
	travels.append(maps.last_report)
	await _wait(1.5)
	await _shot("larkhaven_arrival")
	_place(_on_ground(-22.0, 14.0, 0.5), -PI * 0.3, -12.0, 9.0)
	await _wait(1.5)
	await _shot("larkhaven_plaza")
	var closed := world.get_node("Map/Gates/Gate_east_gate") as Gate
	_place(_on_ground(closed.global_position.x - 12.0, closed.global_position.z, 0.5), WALK_YAW_EAST, -10.0, 7.0)
	await _wait(1.0)
	player.teleport(closed.global_position + Vector3.UP * 0.5)
	await _wait(0.7)
	await _shot("larkhaven_closed_gate")
	var dp := world.get_node("DebugPanel") as DebugPanel
	dp.open()
	await _wait(0.8)
	await _shot("f1_maps_and_helpers")
	dp.close()
	await _wait(0.3)
	maps.travel(CreatureDB.get_map(&"larkhaven").get_gate(&"larkhaven.west_gate"))
	await maps.travelled
	travels.append(maps.last_report)
	await _wait(3.0)
	# A fight by the gate: steering the creature into it is refused.
	var wc := world.get_node("WorldCombat") as WorldCombat
	var spawner := world.get_node("MobSpawner") as MobSpawner
	gate = world.get_node("Map/Gates/Gate_east_gate") as Gate  # Route 1 was loaded again
	g = gate.global_position
	var back_dir: Vector3 = gate.global_transform.basis.z
	_place(_on_ground(g.x + back_dir.x * 10.0, g.z + back_dir.z * 10.0, 0.5), WALK_YAW_EAST, -14.0, 9.0)
	await _wait(1.0)
	var foe := spawner.spawn_at(player.global_position + back_dir * 4.0 + Vector3(0.0, 0.0, 2.0))
	wc.avatar.snap_to_trainer()
	wc.set_target(foe)
	wc.begin_possession()
	foe.pull(wc.avatar)
	await _wait(1.0)
	wc.avatar.global_position = g + Vector3.UP * 0.5
	await _wait(0.6)
	await _shot("gate_in_combat")
	wc.end_possession()
	spawner.release(foe)
	await _wait(0.5)
	var worst: int = 0
	for r: Dictionary in travels:
		worst = maxi(worst, int(r["ms"]))
	result["phases"]["gates"] = {"travels": travels, "worst_ms": worst, "target_ms": MapManager.TARGET_MS,
		"within_target": worst <= MapManager.TARGET_MS}
	GameManager.input_lock_changed.connect(_on_lock)


func _phase_larkhaven() -> void:
	_status("larkhaven")
	GameManager.input_lock_changed.disconnect(_on_lock)
	var maps := world.get_node("MapManager") as MapManager
	MapManager.gates_forced_open = true
	var times: Dictionary = {}
	# Route 1: Eastwatch Post and the gate; inside the Gilded Goblin (its ceiling).
	var east := world.get_node("Map/Gates/Gate_east_gate") as Gate
	var g: Vector3 = east.global_position
	_place(_on_ground(g.x - 16.0, g.z, 0.5), WALK_YAW_EAST, -8.0, 8.0)
	await _wait(2.5)
	await _shot("route1_eastwatch_post")
	_place(_on_ground(-10.0, -8.0, 0.5), 0.35, -22.0, 7.0)  # the default zoom: the camera near the roof's height
	await _wait(1.5)
	await _shot("route1_tavern_inside")
	_place(_on_ground(-10.0, -9.0, 0.5), 0.35, -55.0, 9.0)  # steep: the camera rises past the wall tops
	await _wait(1.5)
	await _shot("route1_tavern_inside_high")
	maps.travel(CreatureDB.get_map(&"route1").get_gate(&"route1.east_gate"))
	await maps.travelled
	times["route1->larkhaven"] = maps.last_report
	await _wait(2.0)
	await _shot("larkhaven_arrival")
	var shots: Array = [
		["larkhaven_square_above", Vector3(0.0, 0.0, 5.0), 0.0, -50.0, 19.0],
		["larkhaven_square_ground", Vector3(-2.5, 0.0, 6.5), 0.3, -4.0, 4.5],
		["larkhaven_inn", Vector3(1.5, 0.0, -8.5), 0.1, -6.0, 7.0],
		["larkhaven_inn_inside", Vector3(1.5, 0.8, -20.6), 0.62, -14.0, 3.6],
		["larkhaven_shop", Vector3(-7.2, 0.0, 3.5), PI * 0.45, -9.0, 5.5],
		["larkhaven_houses_south", Vector3(0.0, 0.0, 4.0), PI, -14.0, 12.0],
		["larkhaven_outskirts_west", Vector3(-150.0, 0.0, 40.0), -PI * 0.55, -10.0, 9.0],
		["larkhaven_outskirts_north", Vector3(60.0, 0.0, -150.0), PI * 0.9, -12.0, 10.0],
		["larkhaven_east_gate", Vector3(232.0, 0.0, 2.0), WALK_YAW_EAST, -8.0, 8.0],
	]
	for shot: Array in shots:
		var at: Vector3 = shot[1]
		_place(_on_ground(at.x, at.z, 0.5), shot[2], shot[3], shot[4])
		await _wait(1.8)
		await _shot(shot[0])
	var dp := world.get_node("DebugPanel") as DebugPanel
	dp.open()
	await _wait(0.8)
	await _shot("f1_panel_%dx%d" % [get_window().size.x, get_window().size.y])
	dp.close()
	await _wait(0.3)
	# Back to Route 1, timed; then once more there and back for a shot of the travel card (not timed).
	var west := CreatureDB.get_map(&"larkhaven").get_gate(&"larkhaven.west_gate")
	_place(_on_ground(west.position.x + 12.0, 0.0, 0.5), PI * 0.5, -8.0, 8.0)
	await _wait(2.0)
	maps.travel(west)
	await maps.travelled
	times["larkhaven->route1"] = maps.last_report
	await _wait(2.0)
	maps.travel_to(&"larkhaven")
	await _wait(MapManager.FADE_SECONDS + 0.03)
	await _shot("travel_card")
	await maps.travelled
	await _wait(1.0)
	maps.travel_to(&"route1")
	await maps.travelled
	await _wait(1.0)
	result["phases"]["larkhaven"] = {"travels": times, "target_ms": MapManager.TARGET_MS}
	MapManager.gates_forced_open = false
	GameManager.input_lock_changed.connect(_on_lock)


func _phase_map() -> void:
	_status("map")
	var areas := CreatureDB.get_areas()
	for i: int in areas.size():
		if i % 2 == 0 and not GameManager.save_data.visited_zones.has(String(areas[i].id)):
			GameManager.save_data.visited_zones.append(String(areas[i].id))
	var map := CreatureDB.get_map(&"route1")
	for poi: MapPoi in map.pois.slice(0, 4) + [map.get_poi(&"route1.east_gate")]:
		GameManager.discover_poi(poi)
	var qm := world.get_node("QuestManager") as QuestManager
	var q := QuestData.new()
	q.id = &"bench.map"
	q.title = "Bench map quest"
	q.giver_npc_id = &"route1.scout_pell"
	q.turn_in_npc_id = &"route1.scout_pell"
	var obj := ObjectiveData.new()
	obj.type = ObjectiveData.Type.KILL
	obj.species = &"voltlynx"
	obj.area_id = &"galewatch"
	obj.count = 4
	q.objectives.append(obj)
	qm.register(q)
	qm.accept(q.id)
	qm.set_focus(q.id)
	(qm.get_node("QuestTracker") as QuestTracker).set_waypoint(Vector2(300.0, 250.0))
	_place(_on_ground(150.0, 20.0), PI * 0.75, -18.0, 9.0)
	await _wait(1.5)
	var wm := world.get_node("WorldMap") as WorldMap
	wm.open()
	await _wait(1.0)
	var hover := InputEventMouseMotion.new()
	hover.position = wm.world_to_overlay(CreatureDB.get_area(&"goldmeadow_grass").center)
	wm._on_overlay_input(hover)
	await _wait(0.5)
	await _shot("map_%dx%d" % [get_window().size.x, get_window().size.y])
	wm.close()
	await _wait(1.0)  # let the close sound finish before the bench quits


## only=dungeon (asked for by name): a dungeon map (map=<id>, default mournbriar) with the test trio. Shots of every
## clearing and three lanes in both light settings, then the fps of every view down a way and four ways round each
## clearing, and a long measure of the worst. Run with --resolution 1920x1080 and novsync.
func _phase_dungeon() -> void:
	_status("dungeon")
	get_window().always_on_top = true  # a covered window stops drawing: false fps, and screenshots never finish
	var id: StringName = _map_id if _map_id != &"" else &"mournbriar"
	GameManager.use_test_trio()
	(world.get_node("MapManager") as MapManager).load_initial(id)
	await _wait(3.0)
	var map: MapData = MapManager.current()
	var layout: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(map.terrain_dir.path_join("terrain.json")))["layout"]
	var views: Array = []  # [name, position, yaw]
	var looks: Array = []
	for c: Array in layout["clearings"]:
		var centre := Vector2(c[1], c[2])
		var target := centre + Vector2(0.0, -1.0)
		for mark: Array in layout["landmarks"]:
			if mark[0] == c[0]:
				target = Vector2(mark[1], mark[2])
		var to := (target - centre).normalized()
		var at := centre - to * float(c[3]) * 0.55
		looks.append([String(c[0]), _on_ground(at.x, at.y, 0.3), atan2(-to.x, -to.y)])
		if target != centre + Vector2(0.0, -1.0):  # its landmark from close by, the trainer off to one side
			var near := target - to * 9.0 + to.orthogonal() * 3.0
			var face := (target - near).normalized()
			looks.append(["%s_mark" % c[0], _on_ground(near.x, near.y, 0.3), atan2(-face.x, -face.y)])
		for k: int in 4:
			views.append(["%s_%d" % [c[0], k], _on_ground(c[1], c[2], 0.3), k * PI * 0.5])
	for i: int in (layout["lanes"] as Array).size():
		var lane: Array = layout["lanes"][i]
		for k: int in lane.size() - 1:
			var a := Vector2(lane[k][0], lane[k][1])
			var b := Vector2(lane[k + 1][0], lane[k + 1][1])
			var mid := a.lerp(b, 0.35)
			var dir := (b - a).normalized()
			views.append(["lane%d_%d" % [i, k], _on_ground(mid.x, mid.y, 0.3), atan2(-dir.x, -dir.y)])
			views.append(["lane%d_%d_back" % [i, k], _on_ground(mid.x, mid.y, 0.3), atan2(dir.x, dir.y)])
			if i < 3 and k == 1:
				looks.append(["lane%d" % i, _on_ground(mid.x, mid.y, 0.3), atan2(-dir.x, -dir.y)])
	var wc := world.get_node("WorldCombat") as WorldCombat
	# The camp from its fire and sign, a bank from across a lane, the Hollow Court from its way in.
	looks.append(["camp", _on_ground(0.0, 113.0, 0.3), 0.0])
	looks.append(["sign", _on_ground(-3.5, 106.0, 0.3), atan2(1.5, 6.0)])
	looks.append(["bank", _on_ground(-13.0, -12.0, 0.3), atan2(-1.0, -0.2)])
	looks.append(["court", _on_ground(-6.0, -101.0, 0.3), atan2(-16.0, 28.0)])
	for look: Array in looks:
		_place(look[1], look[2], -14.0, 8.0)
		wc.avatar.snap_to_trainer()
		await _wait(2.2)
		await _shot(String(look[0]))
	if _only.has("looks"):  # screenshots only
		GameManager.end_test()
		return
	var worst: Array = []
	var worst_fps: float = INF
	for view: Array in views:
		_place(view[1], view[2], -10.0, 9.0)
		await _wait(0.35)
		_begin()
		await _wait(0.6)
		var fps: float = _end("sweep")["fps"]
		if fps < worst_fps:
			worst_fps = fps
			worst = view
	_place(worst[1], worst[2], -10.0, 9.0)
	await _measure("dungeon_worst_%s" % worst[0], 6.0)
	await _shot("worst")
	GameManager.end_test()


## A top-down orthographic render of the whole map in ORTHO_TILE m tiles, saved as <shots>/ortho.png (2 px per
## metre) for tools/bake_map.py --render. Run with --resolution 512x512; the player, mobs, beam, 3D labels, the
## mountain backdrop and the HUD are hidden and the fog is off.
const ORTHO_TILE: float = 128.0
const ORTHO_PX: int = 256


func _phase_ortho() -> void:
	_status("orthographic map render")
	if _map_id != &"" and _map_id != MapManager.current_id():
		(world.get_node("MapManager") as MapManager).load_initial(_map_id)
		for i: int in 10:
			await get_tree().process_frame
	for hud: Node in get_tree().get_nodes_in_group(&"hud"):
		(hud as CanvasLayer).visible = false
	for n: Node in world.find_children("*", "Node3D", true, false):
		if n is WildMob or n is GoalMarker or n is Label3D or n == player:
			(n as Node3D).visible = false
	var backdrop := world.get_node_or_null("Map/Backdrop") as Node3D
	if backdrop != null:
		backdrop.visible = false  # the mountain ring reaches inside the map's edge
	get_tree().call_group(WorldScatter.OVERHANG, &"hide")  # crowns over a way would hide it on the minimap
	(world.get_node("WorldCombat") as WorldCombat).avatar.visible = false
	var env: Environment = (world.get_node("Map/WorldEnvironment") as WorldEnvironment).environment
	env.fog_enabled = false
	env.volumetric_fog_enabled = false
	var sun := world.get_node("Map/Sun") as DirectionalLight3D
	sun.directional_shadow_max_distance = 300.0
	rig.process_mode = Node.PROCESS_MODE_DISABLED
	arm.process_mode = Node.PROCESS_MODE_DISABLED
	cam.top_level = true
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.size = ORTHO_TILE
	cam.near = 1.0
	cam.far = 400.0
	var lo: Vector2 = MapManager.current().world_min
	var tiles: int = int((MapManager.current().world_max.x - lo.x) / ORTHO_TILE)
	var big := Image.create(tiles * ORTHO_PX, tiles * ORTHO_PX, false, Image.FORMAT_RGB8)
	for ty: int in tiles:
		for tx: int in tiles:
			var c := Vector2(lo.x + (tx + 0.5) * ORTHO_TILE, lo.y + (ty + 0.5) * ORTHO_TILE)
			cam.global_transform = Transform3D(Basis.from_euler(Vector3(-PI * 0.5, 0.0, 0.0)), Vector3(c.x, 120.0, c.y))
			for i: int in 4:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			img.convert(Image.FORMAT_RGB8)
			img.resize(ORTHO_PX, ORTHO_PX, Image.INTERPOLATE_LANCZOS)
			big.blit_rect(img, Rect2i(0, 0, ORTHO_PX, ORTHO_PX), Vector2i(tx * ORTHO_PX, ty * ORTHO_PX))
	if _shots != "":
		big.save_png(_shots + "/ortho.png")
	print("BENCH ortho saved ", big.get_size())


## The painted look A/B (asked for by name): the same shots with the stock look, painted, and painted with outlines:
## the trainer (chase view, close back and front), Elder Maren, Emberpup, Leafkit, Pebblepup and a targeted
## Cinderfox with its nameplate and HP bar. <shot>_<off|painted|outlines>_desktop.png.
const LOOKS: Array[String] = ["off", "painted", "outlines"]


func _set_look(look: String) -> void:
	FxSettings.set_outlines(look == "outlines")  # the bench's own settings file
	PaintedLook.set_enabled(look != "off", get_tree())
	await _wait(0.3)


func _phase_paint_ab() -> void:
	_status("painted look A/B")
	var spawner := world.get_node("MobSpawner") as MobSpawner
	var wc := world.get_node("WorldCombat") as WorldCombat
	spawner.set_physics_process(false)
	for m: WildMob in spawner.mobs:
		spawner.release(m)
	var row: Array = [[&"emberpup", 5], [&"leafkit", 4], [&"pebblepup", 5], [&"cinderfox", 16]]
	var base := _on_ground(60.0, -60.0, 0.0)
	var mobs: Array[WildMob] = []
	for i: int in row.size():
		var pos := _on_ground(base.x + i * 3.2, base.z, 0.0)
		var mob: WildMob = spawner.mobs[i]
		mob.spawn(CreatureInstance.create(CreatureDB.get_creature(row[i][0]), row[i][1]), pos, 0.0, pos, 0.0)
		mobs.append(mob)
	await _wait(0.5)
	for m: WildMob in mobs:
		m.set_physics_process(false)
		m.rotation.y = 0.0
	var free := Camera3D.new()
	free.fov = 40.0
	world.add_child(free)
	var huds: Array[Node] = get_tree().get_nodes_in_group(&"hud")
	var show_hud := func(on: bool) -> void:
		for hud: Node in huds:
			(hud as CanvasLayer).visible = on
	var maren := (world.get_node("QuestManager/QuestTracker") as QuestTracker).giver_node(&"route1.elder_maren")
	var trainer_at := _on_ground(30.0, 2.0)
	for look: String in LOOKS:
		await _set_look(look)
		# The trainer in the chase view (4 m, with the HUD), then close from behind and the front.
		show_hud.call(true)
		cam.make_current()
		_place(trainer_at, PI * 0.5, -14.0, 4.0)
		await _wait(1.2)
		await _shot("ab_trainer_chase_" + look)
		show_hud.call(false)
		var p: Vector3 = player.global_position
		var fwd: Vector3 = -rig.global_transform.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized()
		free.make_current()
		free.look_at_from_position(p - fwd * 3.0 + Vector3(0, 1.4, 0), p + Vector3(0, 0.8, 0))
		await _shot("ab_trainer_back_" + look)
		free.look_at_from_position(p + fwd * 3.0 + Vector3(0, 1.2, 0), p + Vector3(0, 0.75, 0))
		await _shot("ab_trainer_front_" + look)
		if maren != null:
			var mp: Vector3 = maren.global_position
			var mf: Vector3 = maren.global_transform.basis.z.normalized()
			free.look_at_from_position(mp + mf * 2.8 + Vector3(0, 1.3, 0), mp + Vector3(0, 0.8, 0))
			await _shot("ab_npc_maren_" + look)
		player.teleport(_on_ground(base.x + 4.8, base.z + 10.0))
		await _wait(0.4)
		for i: int in 3:
			var cp: Vector3 = mobs[i].global_position
			free.look_at_from_position(cp + Vector3(0.9, 1.0, 2.4), cp + Vector3(0, 0.5, 0))
			await _shot("ab_creature_%s_%s" % [row[i][0], look])
	# The mob last (targeted: its nameplate and HP bar draw over everything), from the chase distance, HUD on.
	show_hud.call(true)
	wc.set_target(mobs[3])
	mobs[3].update_bar_visibility()
	var tp: Vector3 = mobs[3].global_position
	for look: String in LOOKS:
		await _set_look(look)
		free.look_at_from_position(tp + Vector3(1.6, 2.3, 4.2), tp + Vector3(0, 0.9, 0))
		await _shot("ab_mob_cinderfox_" + look)
	wc.set_target(null)
	cam.make_current()
	free.queue_free()
	await _set_look("painted")
	FxSettings.set_outlines(false)
	for m: WildMob in mobs:
		spawner.release(m)
	spawner.set_physics_process(true)


## 40 mobs of mixed species in an arc 5-26 m in front of the chase camera, 8 s per look (asked for by name).
func _phase_crowd() -> void:
	_status("crowd: 40 mobs")
	var spawner := world.get_node("MobSpawner") as MobSpawner
	spawner.set_physics_process(false)
	for m: WildMob in spawner.mobs:
		spawner.release(m)
	var species: Array[CreatureData] = CreatureDB.get_all_creatures()
	var centre := Vector2(60.0, -60.0)
	_place(_on_ground(centre.x, centre.y), 0.0, -16.0, 6.0)  # looking north (-Z)
	await _wait(0.8)
	for i: int in 40:
		var ring: int = i / 10
		var a: float = deg_to_rad(-55.0 + 110.0 * float(i % 10) / 9.0)
		var r: float = 6.0 + ring * 6.5
		var p := Vector2(centre.x + sin(a) * r, centre.y - cos(a) * r)
		var pos := _on_ground(p.x, p.y, 0.5)
		spawner.mobs[i].spawn(CreatureInstance.create(species[i % species.size()], 10), pos, 0.0, pos, 0.0)
	await _wait(2.0)
	var counts: Dictionary = {}
	for look: String in LOOKS:
		await _set_look(look)
		await _measure("crowd_" + look, 8.0)
		counts[look] = result["phases"]["crowd_" + look]["fps"]
	await _shot("crowd_outlines")
	print("BENCH crowd fps ", JSON.stringify(counts))
	await _set_look("painted")
	FxSettings.set_outlines(false)
	for i: int in 40:
		spawner.release(spawner.mobs[i])
	spawner.set_physics_process(true)


## The look-fix review (asked for by name), painted look, outlines off: the trainer (chase view with the HUD, close
## back and front), Elder Maren with the quest beam hidden, Emberpup, Leafkit and Pebblepup close, and Cinderfox in a
## fight. Every close shot also saves <shot>_bg_desktop.png with the model drawn as a shadow only, so
## tools/look_check.py can tell the model's pixels from the background and count the clipped ones.
func _phase_lookfix() -> void:
	_status("look fixes")
	var spawner := world.get_node("MobSpawner") as MobSpawner
	var wc := world.get_node("WorldCombat") as WorldCombat
	spawner.set_physics_process(false)
	for m: WildMob in spawner.mobs:
		spawner.release(m)
	FxSettings.set_outlines(false)
	PaintedLook.set_enabled(true, get_tree())
	var row: Array = [[&"emberpup", 5], [&"leafkit", 4], [&"pebblepup", 5]]
	var base := _on_ground(60.0, -60.0, 0.0)
	var mobs: Array[WildMob] = []
	for i: int in row.size():
		var pos := _on_ground(base.x + i * 3.2, base.z, 0.0)
		var mob: WildMob = spawner.mobs[i]
		mob.spawn(CreatureInstance.create(CreatureDB.get_creature(row[i][0]), row[i][1]), pos, 0.0, pos, 0.0)
		mobs.append(mob)
	await _wait(0.5)
	for m: WildMob in mobs:
		m.set_physics_process(false)
		m.rotation.y = 0.0
	var free := Camera3D.new()
	free.fov = 40.0
	world.add_child(free)
	var huds: Array[Node] = get_tree().get_nodes_in_group(&"hud")
	var show_hud := func(on: bool) -> void:
		for hud: Node in huds:
			(hud as CanvasLayer).visible = on
	var trainer_at := _on_ground(30.0, 2.0)
	show_hud.call(true)
	cam.make_current()
	_place(trainer_at, PI * 0.5, -14.0, 4.0)
	await _wait(1.2)
	await _shot("look_trainer_chase")
	show_hud.call(false)
	player.teleport(_on_ground(base.x - 10.0, base.z + 8.0))  # open grass, no fence in the way
	await _wait(0.6)
	var p: Vector3 = player.global_position
	var trainer_model := player.get_node_or_null("ModelPivot/ModelSlot") as Node3D
	# The way the trainer's model faces (-Z of the slot: the slot turns the glTF 180 degrees).
	var fwd: Vector3 = -trainer_model.global_transform.basis.z if trainer_model != null else Vector3.FORWARD
	fwd.y = 0.0
	fwd = fwd.normalized()
	for body: Node3D in wc.avatars:
		body.process_mode = Node.PROCESS_MODE_DISABLED  # the companions stand beside the trainer
		body.visible = false
	free.make_current()
	free.look_at_from_position(p - fwd * 3.4 + Vector3(0, 1.3, 0), p + Vector3(0, 0.65, 0))
	await _masked_shot("look_trainer_back", trainer_model)
	free.look_at_from_position(p + fwd * 3.4 + Vector3(0, 1.2, 0), p + Vector3(0, 0.65, 0))
	await _masked_shot("look_trainer_front", trainer_model)
	for body: Node3D in wc.avatars:
		body.process_mode = Node.PROCESS_MODE_INHERIT
		body.visible = true
	var tracker := world.get_node("QuestManager/QuestTracker") as QuestTracker
	var maren := tracker.giver_node(&"route1.elder_maren")
	if maren != null:
		var markers: Array[GoalMarker] = []
		for node: Node in get_tree().root.find_children("*", "Node3D", true, false):
			if node is GoalMarker:
				markers.append(node as GoalMarker)
		for marker: GoalMarker in markers:
			marker.process_mode = Node.PROCESS_MODE_DISABLED  # the quest tracker re-shows it every refresh
			marker.visible = false
		var mp: Vector3 = maren.global_position
		var mf: Vector3 = maren.global_transform.basis.z.normalized()
		free.look_at_from_position(mp + mf * 2.8 + Vector3(0, 1.3, 0), mp + Vector3(0, 0.8, 0))
		await _wait(0.3)
		await _masked_shot("look_npc_maren", maren.get_node_or_null("ModelSlot") as Node3D)
		for marker: GoalMarker in markers:
			marker.process_mode = Node.PROCESS_MODE_INHERIT
	player.teleport(_on_ground(base.x + 4.8, base.z + 10.0))
	await _wait(0.4)
	for i: int in row.size():
		var cp: Vector3 = mobs[i].global_position
		free.look_at_from_position(cp + Vector3(0.9, 1.0, 2.4), cp + Vector3(0, 0.5, 0))
		await _masked_shot("look_creature_%s" % row[i][0], mobs[i].model())
	for m: WildMob in mobs:
		spawner.release(m)
	# Cinderfox in a fight: pulled onto the companion, targeted, the chase camera behind the trainer.
	free.queue_free()
	cam.make_current()
	show_hud.call(true)
	var fight_at := _on_ground(base.x, base.z + 30.0)
	player.teleport(fight_at)
	await _wait(0.5)
	var foe_pos := _on_ground(fight_at.x, fight_at.z - 5.0, 0.0)
	var foe: WildMob = spawner.mobs[0]
	foe.spawn(CreatureInstance.create(CreatureDB.get_creature(&"cinderfox"), 6), foe_pos, 0.0, foe_pos, 0.0)
	await _wait(0.3)
	wc.set_target(foe)
	foe.pull(wc.avatar)
	var t: float = 0.0
	while t < 4.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		for u: CombatUnit in wc.units:
			u.heal_full()
		if foe.unit != null:
			foe.unit.heal_full()
	# From the side, at the chase distance: the companion, the ring, the nameplate and the HP bar in one frame.
	var fight_cam := Camera3D.new()
	world.add_child(fight_cam)
	# Beyond the foe, looking back past it at the companion and the trainer.
	var fp: Vector3 = foe.global_position
	var away: Vector3 = fp - player.global_position
	away.y = 0.0
	away = away.normalized().rotated(Vector3.UP, 0.5) if away.length() > 0.1 else Vector3.BACK
	fight_cam.look_at_from_position(fp + away * 3.4 + Vector3(0, 1.5, 0), fp + Vector3(0, 0.45, 0))
	fight_cam.make_current()
	await _wait(0.6)
	await _shot("look_mob_cinderfox_fight")
	fight_cam.queue_free()
	cam.make_current()
	print("BENCH plate cinderfox bar_y=%.2f plate_height=%.2f" % [foe.bar.position.y, foe.unit.inst.data.plate_height])
	wc.set_target(null)
	foe.force_evade()
	spawner.release(foe)
	spawner.set_physics_process(true)


## A shot, then the same frame with `model` drawn as a shadow only (<shot>_bg): their difference is the model.
func _masked_shot(shot_name: String, model: Node3D) -> void:
	await _shot(shot_name)
	if model == null or _shots == "":
		return
	var meshes: Array[GeometryInstance3D] = []
	for node: Node in model.find_children("*", "GeometryInstance3D", true, false):
		var gi := node as GeometryInstance3D
		if gi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			meshes.append(gi)
	var before: Array = meshes.map(func(gi: GeometryInstance3D) -> int: return gi.cast_shadow)
	for gi: GeometryInstance3D in meshes:
		gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	await get_tree().process_frame
	await _shot(shot_name + "_bg")
	for i: int in meshes.size():
		meshes[i].cast_shadow = before[i]


## Stage 3's model check (asked for by name; no game changes): today's Emberpup, Pebblepup, Cinderfox and Leafkit
## beside the Quaternius Ultimate Animated Animals Shiba Inu, Husky, Fox and a green Fox, painted, in the same light.
## The animals are read from build/model_check/ (git-ignored, never exported); a missing file is skipped.
const CHECK_ANIMALS: Array = [
	["shiba_inu", "res://build/model_check/ShibaInu.glb", &"fur", {}],
	["husky", "res://build/model_check/Husky.glb", &"fur", {}],
	["fox", "res://build/model_check/Fox.glb", &"fur", {}],
	["fox_green", "res://build/model_check/Fox.glb", &"fur", {"Main": Color(0.42, 0.62, 0.25), "Main_Light": Color(0.80, 0.88, 0.62)}],
]


func _phase_model_check() -> void:
	_status("model check")
	var spawner := world.get_node("MobSpawner") as MobSpawner
	spawner.set_physics_process(false)
	for m: WildMob in spawner.mobs:
		spawner.release(m)
	var huds: Array[Node] = get_tree().get_nodes_in_group(&"hud")
	for hud: Node in huds:
		(hud as CanvasLayer).visible = false
	FxSettings.set_outlines(false)
	PaintedLook.set_enabled(true, get_tree())
	var base := _on_ground(60.0, -60.0, 0.0)
	player.teleport(_on_ground(base.x + 6.0, base.z + 12.0))
	var free := Camera3D.new()
	free.fov = 40.0
	world.add_child(free)
	free.make_current()
	await _wait(0.5)
	var holder := Node3D.new()
	world.add_child(holder)
	var subjects: Array = []
	for id: StringName in [&"emberpup", &"pebblepup", &"cinderfox", &"leafkit"]:
		var data: CreatureData = CreatureDB.get_creature(id)
		subjects.append([String(id), CreatureModel.instance_species(data, WildMob.FIT_SIZE)])
	for a: Array in CHECK_ANIMALS:
		if not ResourceLoader.exists(a[1]):
			print("BENCH model_check: %s missing, skipped" % a[1])
			continue
		var model := CreatureModel.instance_fitted(load(a[1]) as PackedScene, WildMob.FIT_SIZE, 0.0, a[2])
		if model == null:
			continue
		for node: Node in model.find_children("*", "MeshInstance3D", true, false):
			var mi := node as MeshInstance3D
			for s: int in mi.mesh.get_surface_count():
				var mat := mi.get_surface_override_material(s) as ShaderMaterial
				var src := mi.mesh.surface_get_material(s)
				if mat != null and src != null and (a[3] as Dictionary).has(src.resource_name):
					var copy := mat.duplicate() as ShaderMaterial
					copy.set_shader_parameter(&"albedo_color", a[3][src.resource_name])
					mi.set_surface_override_material(s, copy)
		subjects.append([a[0], model])
	for s: Array in subjects:
		var model: Node3D = s[1]
		if model == null:
			continue
		holder.add_child(model)
		model.global_position = base
		model.rotation.y = deg_to_rad(-25.0)
		var anim := CreatureModel.find_animation_player(model)
		var idle: StringName = CreatureModel.first_clip(anim, [&"Idle", &"AnimalArmature|Idle", &"Flying_Idle"])
		if idle != &"":
			anim.play(idle)
		await _wait(0.4)
		free.look_at_from_position(base + Vector3(0.9, 1.0, 2.6), base + Vector3(0, 0.5, 0))
		await _shot("model_%s" % s[0])
		model.visible = false
	holder.queue_free()
	free.queue_free()
	cam.make_current()
	for hud: Node in huds:
		(hud as CanvasLayer).visible = true
	spawner.set_physics_process(true)


## Every species' fitted height (a wild mob's model, rest pose, at model_scale 1): tools/generate_content.py's
## HEIGHT_AT_FIT, from which the HP bar heights (CreatureData.plate_height) are written.
func _print_species_heights() -> void:
	var out: Dictionary = {}
	for data: CreatureData in CreatureDB.get_all_creatures():
		var model := CreatureModel.instance_species(data, WildMob.FIT_SIZE)
		if model == null:
			continue
		var top: float = CreatureModel.local_aabb(model).size.y * model.scale.x
		out[String(data.id)] = snappedf(top / data.model_scale, 0.01)
		model.free()
	print("BENCH heights ", JSON.stringify(out))


## Where the 40-mob crowd's frame time goes (asked for by name; no game changes): the same crowd as `crowd`, painted,
## measured with everything on, then with one thing switched off at a time: animation, mob AI (physics process),
## overhead plates, and the models themselves. Prints fps, script process ms, physics ms and draw calls per step.
func _phase_crowd_diag() -> void:
	_status("crowd diagnosis")
	var spawner := world.get_node("MobSpawner") as MobSpawner
	spawner.set_physics_process(false)
	for m: WildMob in spawner.mobs:
		spawner.release(m)
	var species: Array[CreatureData] = CreatureDB.get_all_creatures()
	var centre := Vector2(60.0, -60.0)
	_place(_on_ground(centre.x, centre.y), 0.0, -16.0, 6.0)
	await _wait(0.8)
	var mobs: Array[WildMob] = []
	for i: int in 40:
		var ring: int = i / 10
		var a: float = deg_to_rad(-55.0 + 110.0 * float(i % 10) / 9.0)
		var r: float = 6.0 + ring * 6.5
		var p := Vector2(centre.x + sin(a) * r, centre.y - cos(a) * r)
		var pos := _on_ground(p.x, p.y, 0.5)
		spawner.mobs[i].spawn(CreatureInstance.create(species[i % species.size()], 10), pos, 0.0, pos, 0.0)
		mobs.append(spawner.mobs[i])
	PaintedLook.set_enabled(true, get_tree())
	await _wait(2.0)
	var steps: Array[String] = ["all_on", "no_animation", "no_mob_ai", "no_plates", "no_models", "no_mobs"]
	var table: Dictionary = {}
	for step: String in steps:
		for m: WildMob in mobs:
			var anim := CreatureModel.find_animation_player(m.model()) if m.model() != null else null
			if anim != null:
				anim.active = step != "no_animation"
			m.set_physics_process(step != "no_mob_ai")
			m.bar.visible = step != "no_plates"
			m._nameplate.visible = step != "no_plates"
			if m.model() != null:
				m.model().visible = step != "no_models"
			m.visible = step != "no_mobs"
		await _wait(1.0)
		var proc: float = 0.0
		var phys: float = 0.0
		var n: int = 0
		var t: float = 0.0
		while t < 5.0:
			await get_tree().process_frame
			t += get_process_delta_time()
			proc += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
			phys += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
			n += 1
		table[step] = {"fps": snappedf(n / t, 0.1), "process_ms": snappedf(proc / n, 0.01),
			"physics_ms": snappedf(phys / n, 0.01),
			"draws": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
			"objects": int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))}
		print("BENCH crowd_diag %s %s" % [step, JSON.stringify(table[step])])
	result["crowd_diag"] = table
	for m: WildMob in mobs:
		m.visible = true
		if m.model() != null:
			m.model().visible = true
		spawner.release(m)
	spawner.set_physics_process(true)

func _phase_fight() -> void:
	_status("fight: 6 mobs on a hillside")
	var wc := world.get_node("WorldCombat") as WorldCombat
	var spawner := world.get_node("MobSpawner") as MobSpawner
	spawner.set_physics_process(false)
	for m: WildMob in spawner.mobs:
		spawner.release(m)
	var at: Vector2 = _find_slope()
	var normal: Vector3 = WorldTerrain.normal_at(at.x, at.y)
	var down := Vector2(normal.x, normal.z).normalized()
	_place(_on_ground(at.x, at.y), atan2(-down.x, -down.y), -20.0, 9.0)  # looking downhill at the mobs
	await _wait(1.0)
	var species: Array[StringName] = [&"leafkit", &"pebblepup", &"sparkmouse", &"splashling", &"emberpup", &"leafkit"]
	var start_d: PackedFloat32Array = []
	for i: int in 6:
		var dir: Vector2 = down.rotated(deg_to_rad(-50.0 + 20.0 * i))
		if i == 5:
			dir = -down  # one comes from above
		var p: Vector2 = at + dir * 18.0
		var pos := _on_ground(p.x, p.y, 0.5)
		spawner.mobs[i].spawn(CreatureInstance.create(CreatureDB.get_creature(species[i]), 5), pos,
			0.1 * i / 6.0, pos, 8.0)
		start_d.append(18.0)
	await _wait(0.5)
	var pack: Array[WildMob] = spawner.mobs.slice(0, 6)
	_begin()
	for m: WildMob in pack:
		m.pull(wc.avatar)
	var reached: Array[float] = [-1.0, -1.0, -1.0, -1.0, -1.0, -1.0]
	var t: float = 0.0
	var ring_gap: float = 0.0
	var mob_gap: float = 0.0
	var evades: int = 0
	var shot: bool = false
	while t < 25.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		if wc.unit != null:
			wc.unit.heal_full()
		for i: int in 6:
			var m: WildMob = spawner.mobs[i]
			if m.unit != null:
				m.unit.heal_full()
			if reached[i] < 0.0 and m.state == WildMob.State.ATTACK:
				reached[i] = snappedf(t, 0.1)
			if m.state == WildMob.State.EVADE:
				evades += 1
			var g: Vector3 = m.global_position
			mob_gap = maxf(mob_gap, absf(g.y - WorldTerrain.height_at(g.x, g.z)))
		if wc.ring.visible:
			for a: int in 8:  # rim points against the real ground
				var rim: Vector3 = wc.ring.global_transform * Vector3(cos(a * TAU / 8.0), 0.0, sin(a * TAU / 8.0))
				ring_gap = maxf(ring_gap, absf(rim.y - TargetRing.HEIGHT - WorldTerrain.height_at(rim.x, rim.z)))
		if not shot and t > 10.0:
			shot = true
			_recording = false
			await _shot("fight")
			_last_usec = 0
			_recording = true
	var out := _end("fight_6_mobs")
	out["slope_deg"] = snappedf(WorldTerrain.slope_deg_at(at.x, at.y), 0.1)
	out["mobs_reached_after_s"] = reached
	out["evade_ticks"] = evades
	out["mob_ground_gap_max_m"] = snappedf(mob_gap, 0.001)
	out["ring_ground_gap_max_m"] = snappedf(ring_gap, 0.001)
	out["bars_visible"] = pack.filter(func(m: WildMob) -> bool: return m.bar.visible).size()
	print("BENCH fight ", JSON.stringify(out))
	for m: WildMob in pack:
		spawner.release(m)
	wc.set_target(null)
	wc.engaged.clear()
	wc.end_possession()


## Three creatures, the two companions playing themselves, against MAX_MOBS mobs that never run out of HP.
func _phase_party() -> void:
	_status("party fight: 3 creatures, 8 mobs")
	var wc := world.get_node("WorldCombat") as WorldCombat
	var spawner := world.get_node("MobSpawner") as MobSpawner
	spawner.set_physics_process(false)
	for m: WildMob in spawner.mobs:
		spawner.release(m)
	_place(_on_ground(45.0, 2.0), 0.0, -18.0, 9.0)
	await _wait(1.5)
	var pack: Array[WildMob] = spawner.mobs.slice(0, 8)
	for i: int in pack.size():
		var spot: Vector3 = _on_ground(38.0 + 2.0 * i, -12.0, 0.5)
		pack[i].spawn(CreatureInstance.create(CreatureDB.get_creature(&"leafkit"), 5), spot, 0.1 * i / 8.0, spot, 4.0)
	await _wait(0.5)
	_begin()
	for m: WildMob in pack:
		m.pull(wc.avatar)
	var t: float = 0.0
	var engaged_max: int = 0
	var on_tank: int = 0
	var shot: bool = false
	while t < 25.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		for u: CombatUnit in wc.units:
			if u != null:
				u.hp = maxf(u.hp, u.max_hp * 0.5)  # hurt enough to keep the healer busy, never down
		for m: WildMob in pack:
			if m.unit != null:
				m.unit.heal_full()
		engaged_max = maxi(engaged_max, wc.engaged.size())
		if wc.target != null:
			wc.avatar.face_towards(wc.target.global_position)
			if int(t * 60.0) % 90 == 0:
				wc.use_ability(randi() % wc.unit.moves.size())
		if not shot and t > 10.0:
			shot = true
			_recording = false
			await _shot("party")
			_last_usec = 0
			_recording = true
	for m: WildMob in pack:
		on_tank += 1 if m.target_slot() == 1 else 0
	var out := _end("party_3_vs_8")
	out["creatures"] = wc.living_count()
	out["engaged_max"] = engaged_max
	out["mobs_on_tank_at_end"] = on_tank
	out["long_frames"] = _long.duplicate()
	print("BENCH party ", JSON.stringify(out))
	for m: WildMob in pack:
		spawner.release(m)
	wc.set_target(null)
	wc.engaged.clear()
	wc.end_possession()


func _phase_hilltop() -> void:
	var best: Vector3 = _hilltop_point()
	result["hilltop"] = [best.x, snappedf(best.y, 0.1), best.z]
	var to_village: float = atan2(best.x, best.z)  # yaw whose forward points at the origin
	_place(best + Vector3.UP * 0.3, to_village, -10.0, 5.0)
	await _wait(1.5)
	await _shot("vista")
	await _measure("hilltop", 10.0)


func _phase_soak() -> void:
	_status("5-minute run")
	_place(Vector3(40.0, 0.5, 0.0), WALK_YAW_EAST, -16.0, 8.0)
	await _wait(1.0)
	print("BENCH MEM start")
	result["memory_start_mb"] = _memory_mb()
	var loop: Array[Vector2] = _path_points(60.0, 300.0, 20.0)
	var back: Array[Vector2] = loop.duplicate()
	back.reverse()
	var t0: int = Time.get_ticks_msec()
	_begin()
	var missed: int = 0
	while Time.get_ticks_msec() - t0 < 300000:
		missed += await _run_through(loop, 8.0)
		missed += await _run_through(back, 8.0)
	var out := _end("soak_5_min")
	out["missed_points"] = missed
	result["memory_end_mb"] = _memory_mb()
	print("BENCH MEM end")
	await _wait(1.0)


## Desktop: resident memory. Web: JS heap where the browser tells (Chromium); wasm memory is read by web_run.
func _memory_mb() -> float:
	if _web:
		return snappedf(float(JavaScriptBridge.eval("performance.memory?performance.memory.usedJSHeapSize/1048576:-1")), 0.1)
	var out: Array = []
	OS.execute("ps", ["-o", "rss=", "-p", str(OS.get_process_id())], out)
	return snappedf(String(out[0]).strip_edges().to_float() / 1024.0, 0.1)


func _shot(shot_name: String) -> void:
	await get_tree().process_frame
	print("BENCH SHOT ", shot_name)
	if _web:
		await _wait(2.0)
	elif _shots != "":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s_desktop.png" % [_shots, shot_name])


func _status(text: String) -> void:
	print("BENCH phase: ", text)
	if _web:
		JavaScriptBridge.eval("document.title=%s" % JSON.stringify("Benchmark: " + text))


func _finish() -> void:
	var text: String = JSON.stringify(result, "  ")
	print("BENCH RESULT ", JSON.stringify(result))
	if _web:
		JavaScriptBridge.eval(RESULT_PAGE % JSON.stringify(text), true)
		print("BENCH DONE")
		return
	if _shots != "":
		var f := FileAccess.open(_shots + ("/desktop_novsync.json" if _novsync else "/desktop.json"), FileAccess.WRITE)
		f.store_string(text + "\n")
		f.close()
	print("BENCH DONE")
	get_tree().quit()


## Result panel over the game: always shows the JSON, with a Copy button that also works on plain http
## (navigator.clipboard is https/localhost only), and says whether sending it worked.
const RESULT_PAGE: String = """(()=>{
const text=%s;document.title='Benchmark: finished';
const box=document.createElement('div');box.id='bench-result';
box.style.cssText='position:fixed;inset:0;z-index:9999;background:#14161c;color:#eee;font:16px system-ui,sans-serif;padding:20px;display:flex;flex-direction:column;gap:12px;box-sizing:border-box';
const head=document.createElement('div');head.textContent='Benchmark finished. Sending the result...';
const btn=document.createElement('button');btn.textContent='Copy results';btn.style.cssText='font-size:18px;padding:10px 18px;align-self:flex-start;cursor:pointer';
const ta=document.createElement('textarea');ta.readOnly=true;ta.value=text;ta.style.cssText='flex:1;font:13px monospace;background:#0b0c10;color:#cfe;border:1px solid #444;padding:10px';
for(const e of ['keydown','keyup','keypress','mousedown','mouseup','pointerdown','wheel','copy'])box.addEventListener(e,ev=>ev.stopPropagation());
btn.onclick=async()=>{let ok=false;ta.focus();ta.select();try{ok=document.execCommand('copy')}catch(e){}
if(!ok&&navigator.clipboard){try{await navigator.clipboard.writeText(text);ok=true}catch(e){}}
btn.textContent=ok?'Copied':'Press Ctrl/Cmd+C to copy'};
box.append(head,btn,ta);document.body.append(box);
fetch('result',{method:'POST',body:text}).then(r=>{head.textContent=r.ok?'Benchmark finished. Result sent; nothing else to do.':'Benchmark finished, but sending failed ('+r.status+'). Please use Copy results.'},
()=>{head.textContent='Benchmark finished, but sending failed. Please use Copy results.'});
})()"""
