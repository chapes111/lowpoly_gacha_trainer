extends Node
## Headless smoke test. Drives data, slots, gacha, battles, save/load and every menu.
## Run:  godot --headless res://tests/smoke_test.tscn
## Exits 0 when every check passes, 1 otherwise. Never touches the real save file.

const TEST_SAVE: String = "user://smoke_test_save.tres"
const TEST_SETTINGS: String = "user://smoke_test_settings.cfg"
const REAL_SETTINGS: String = "user://settings.cfg"
const SFX_IDS: Array[StringName] = [
	&"ui_click", &"ui_open", &"ui_close", &"reel_tick", &"reel_stop", &"coin", &"win_small", &"win_big",
	&"jackpot", &"lose", &"summon_charge", &"summon_flash_common", &"summon_flash_rare", &"summon_flash_epic",
	&"summon_flash_legendary", &"reveal_common", &"reveal_rare", &"reveal_epic", &"reveal_legendary", &"lever",
	&"goal_complete",
]

var _failures: int = 0
var _checks: int = 0
## Contents of the player's real save when the test started ("" = none), to prove it is untouched.
var _real_save_before: String = ""
var _real_settings_before: String = ""


func _ready() -> void:
	_real_save_before = _read_real_save()
	_real_settings_before = FileAccess.get_file_as_string(REAL_SETTINGS) if FileAccess.file_exists(REAL_SETTINGS) else ""
	GameManager.save_path = TEST_SAVE
	StartMenu.show_on_boot = false  # scene tests start in the world; _test_onboarding drives the menu
	Onboarding.enabled = false  # the tutorial would steer other tests; _test_onboarding turns it on
	WorldCombat.enabled = false  # mobs would attack in scene tests that visit Goldmeadow; combat tests turn it on
	AudioManager.settings_path = TEST_SETTINGS
	AudioManager.load_settings()
	FxSettings.settings_path = TEST_SETTINGS
	FxSettings.load_settings()
	MapSettings.load_settings()
	GameManager.new_game()
	_run.call_deferred()


func _run() -> void:
	seed(12345)
	# `-- --only=combat_core,mobs` runs just those while iterating; it ends "PARTIAL RUN", never "PASSED".
	var only: PackedStringArray = PackedStringArray()
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only = arg.trim_prefix("--only=").split(",")
	for test: Callable in [_test_data, _test_audio, _test_slots, _test_gacha, _test_battles, _test_combat_core,
			_test_save_load, _test_models, _test_party, _test_leveling, _test_zones, _test_shop, _test_reels,
			_test_summon_cinematic, _test_onboarding, _test_world_terrain, _test_long_teleport, _test_areas, _test_mobs, _test_world_combat,
			_test_party_combat, _test_party_mode, _test_open_world_party, _test_quests, _test_quest_rewards, _test_quest_givers, _test_quest_ui, _test_quest_content, _test_maps, _test_minimap, _test_world_map, _test_map_framework, _test_gates, _test_map_save, _test_dungeon_map, _test_painted_look, _test_world_tutorial, _test_scene_ui]:
		if only.is_empty() or only.has(String(test.get_method()).trim_prefix("_test_")):
			await test.call()
	_cleanup()
	print("\n%d checks, %d failed" % [_checks, _failures])
	if not only.is_empty():
		print("PARTIAL RUN (%s)" % ",".join(only))
	else:
		print("SMOKE TEST %s" % ("PASSED" if _failures == 0 else "FAILED"))
	get_tree().quit(0 if _failures == 0 and only.is_empty() else 1)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if ok:
		print("PASS  ", what)
	else:
		_failures += 1
		print("FAIL  ", what)


func _fresh_game(tokens: int) -> void:
	GameManager.new_game()
	GameManager.save_data.tokens = tokens


# --- Data -------------------------------------------------------------------

func _test_data() -> void:
	var creatures := CreatureDB.get_all_creatures()
	_check(creatures.size() == 15, "15 creatures loaded (got %d)" % creatures.size())
	var move_count: int = 0
	for f: String in DirAccess.get_files_at(CreatureDB.MOVE_DIR):
		if f.trim_suffix(".remap").ends_with(".tres"):
			move_count += 1
	_check(move_count == 22, "22 move files: 17 attacks and 5 role abilities (got %d)" % move_count)
	var missing: Array[String] = []
	for data: CreatureData in creatures:
		if data.move_ids.is_empty():
			missing.append("%s has no moves" % data.id)
		for id: String in data.move_ids:
			if CreatureDB.get_move(StringName(id)) == null:
				missing.append("%s -> %s" % [data.id, id])
	_check(missing.is_empty(), "every move_id resolves %s" % str(missing))
	_check(CreatureDB.get_move(&"tackle") != null, "fallback move 'tackle' exists")
	for tier: CreatureData.Tier in GachaSystem.TIER_ORDER:
		_check(not CreatureDB.get_gacha_pool(tier).is_empty(),
			"gacha pool %s non-empty" % CreatureData.tier_name(tier))
	_check(not CreatureDB.get_wild_pool().is_empty(), "wild pool non-empty")
	_check(CreatureDB.get_creature(GameManager.STARTER_ID) != null, "starter exists")
	_test_roles_and_kits()


## Roles per tier, kits that resolve and hold their role's core abilities, and unlocks by level and tier cap.
func _test_roles_and_kits() -> void:
	var core: Dictionary = {
		CreatureData.Role.TANK: ["taunt", "guard"], CreatureData.Role.HEALER: ["heal", "renew"], CreatureData.Role.DAMAGE: ["burst"]}
	var caps: Array[int] = [4, 5, 6, 6]
	var counts: Dictionary = {}  # tier -> [damage, tank, healer]
	var bad: Array[String] = []
	var no_model: Array[String] = []
	for data: CreatureData in CreatureDB.get_all_creatures():
		if not counts.has(data.tier):
			counts[data.tier] = [0, 0, 0]
		counts[data.tier][data.role] += 1
		if data.kit_ids.size() != caps[data.tier]:
			bad.append("%s has %d abilities" % [data.id, data.kit_ids.size()])
		for id: String in data.kit_ids:
			if CreatureDB.get_move(StringName(id)) == null:
				bad.append("%s -> %s" % [data.id, id])
		for id: String in core[data.role]:
			if not data.kit_ids.has(id):
				bad.append("%s lacks %s" % [data.id, id])
		for id: String in data.move_ids:
			if CreatureDB.get_move(StringName(id)).kind != MoveData.Kind.DAMAGE:
				bad.append("%s fights wild / turn-based with %s" % [data.id, id])
		if data.model_scene == null:
			no_model.append(String(data.id))
	_check(bad.is_empty(), "every kit fills its tier cap, resolves and has its role's core abilities %s" % str(bad))
	_check(no_model.is_empty(), "every species keeps its model link %s" % str(no_model))
	_check(counts[0] == [3, 1, 1] and counts[1] == [2, 1, 1] and counts[2] == [1, 1, 1] and counts[3] == [1, 1, 1],
		"roles per tier [damage, tank, healer]: %s" % str(counts))
	for role: CreatureData.Role in [CreatureData.Role.DAMAGE, CreatureData.Role.TANK, CreatureData.Role.HEALER]:
		_check(CreatureDB.get_role(role) != null, "role %d has its RoleData" % role)
	var unlocks := func(id: StringName) -> Array:
		return [1, 2, 3, 5, 6, 9, 10, 14, 15, 50].map(func(lv: int) -> int: return _make(id, lv).get_abilities().size())
	_check(unlocks.call(&"emberpup") == [2, 2, 3, 3, 4, 4, 4, 4, 4, 4], "Common unlocks: 2, then Lv 3 and 6, cap 4")
	_check(unlocks.call(&"reefclaw") == [2, 2, 3, 3, 4, 4, 5, 5, 5, 5], "Rare unlocks: cap 5 at Lv 10")
	_check(unlocks.call(&"duskwolf") == [2, 2, 3, 3, 4, 4, 5, 5, 6, 6] and unlocks.call(&"aurelion") == unlocks.call(&"duskwolf"),
		"Epic and Legendary unlocks: cap 6 at Lv 15")
	_check(CombatMath.attack_range(_make(&"emberpup", 5)) == 3.5 and CombatMath.attack_range(_make(&"leafkit", 5)) == 18.0
		and CombatMath.attack_range(_make(&"sparkmouse", 5)) == 15.0, "reach: melee 3.5 m, healer 18 m, ranged damage 15 m")


# --- Slots ------------------------------------------------------------------

func _test_slots() -> void:
	var rtp: float = SlotMachineLogic.theoretical_rtp()
	_check(rtp > 0.85 and rtp < 1.0, "theoretical RTP %.3f in (0.85, 1.0)" % rtp)
	for bet: int in [10, 20, 50, 100]:
		var wagered: int = 0
		var paid: int = 0
		for i: int in 10000:
			var r := SlotMachineLogic.spin(bet)
			wagered += bet
			paid += r.payout
		var sim: float = float(paid) / float(wagered)
		# High-variance jackpots: allow a wide band, it's a sanity check, not a stats test.
		_check(absf(sim - rtp) < 0.15, "bet %d simulated RTP %.3f near %.3f" % [bet, sim, rtp])

	# Teasing is decided from the rolled reels only and only stretches reel 3's stop time.
	var tease_ok: bool = true
	var timing_ok: bool = true
	var counts: Array[int] = [0, 0, 0]
	for a: int in SlotMachineLogic.SYMBOL_COUNT:
		for b: int in SlotMachineLogic.SYMBOL_COUNT:
			for c: int in SlotMachineLogic.SYMBOL_COUNT:
				var reels: Array[int] = [a, b, c]
				var want: int = 0 if a != b else (2 if a in SlotMachineUI.HIGH_TEASE_SYMBOLS else 1)
				var level: int = SlotMachineUI.tease_level(reels)
				tease_ok = tease_ok and level == want
				counts[level] += 1
				var times: Array[float] = SlotMachineUI.stop_times_for(reels)
				timing_ok = timing_ok and times[0] == SlotMachineUI.REEL_STOP_TIMES[0] and times[1] == SlotMachineUI.REEL_STOP_TIMES[1] \
					and is_equal_approx(times[2], SlotMachineUI.REEL_STOP_TIMES[2] + SlotMachineUI.TEASE_EXTRA[level])
	_check(tease_ok and counts == ([180, 18, 18] as Array[int]), "tease level right for all 216 reel combos (%s)" % str(counts))
	_check(timing_ok, "teasing only delays reel 3; reels 1-2 keep their stop times")
	_check(is_equal_approx(SlotMachineLogic.theoretical_rtp(), rtp), "teasing leaves the slot RTP unchanged")


# --- Gacha ------------------------------------------------------------------

func _test_gacha() -> void:
	_fresh_game(100000)
	var legendaries: int = 0
	var max_gap: int = 0
	var gap: int = 0
	var pity_ok: bool = true
	for i: int in 200:
		var before: int = GameManager.get_pity()
		var r := GachaSystem.pull_once()
		if r == null:
			_check(false, "pull %d returned null with plenty of tokens" % i)
			return
		gap += 1
		if r.data.tier == CreatureData.Tier.LEGENDARY:
			legendaries += 1
			max_gap = maxi(max_gap, gap)
			gap = 0
			pity_ok = pity_ok and GameManager.get_pity() == 0
		else:
			pity_ok = pity_ok and GameManager.get_pity() == before + 1
	max_gap = maxi(max_gap, gap)
	_check(pity_ok, "pity resets on Legendary and +1 otherwise")
	_check(max_gap <= GachaSystem.PITY_LIMIT, "never more than %d pulls without Legendary (max %d)" % [GachaSystem.PITY_LIMIT, max_gap])
	_check(GameManager.save_data.total_pulls == 200, "total_pulls counted")
	_check(GameManager.get_tokens() == 100000 - 200 * GachaSystem.PULL_COST, "tokens charged per pull")

	var ids: Dictionary = {}
	for inst: CreatureInstance in GameManager.get_roster():
		ids[inst.data.id] = true
	_check(ids.size() == GameManager.get_roster().size(), "duplicates stack instead of adding entries")

	GameManager.set_pity(GachaSystem.PITY_LIMIT - 1)
	var forced := GachaSystem.pull_once()
	_check(forced != null and forced.data.tier == CreatureData.Tier.LEGENDARY and forced.was_pity,
		"pity 49 forces a Legendary")

	_fresh_game(5)
	var roster_before: int = GameManager.get_roster().size()
	_check(GachaSystem.pull_once() == null, "pull with too few tokens returns null")
	_check(GameManager.get_tokens() == 5 and GameManager.get_roster().size() == roster_before,
		"failed pull charges nothing")

	# Duplicate bonus raises stats.
	_fresh_game(0)
	var starter := GameManager.get_roster()[0]
	var hp_before: int = starter.get_max_hp()
	var again := GameManager.add_creature(starter.data, 5)
	_check(again == starter and starter.duplicates == 1, "duplicate returns the owned instance")
	_check(starter.get_max_hp() > hp_before, "duplicate raises max HP")


# --- Battles ----------------------------------------------------------------

func _test_battles() -> void:
	var outcomes: Dictionary = {}
	var hp_ok: bool = true
	var stuck: int = 0
	for b: int in 200:
		_fresh_game(1000)
		# Party of 3 random creatures.
		for i: int in 2:
			var all := CreatureDB.get_all_creatures()
			GameManager.add_creature(all[randi() % all.size()], randi_range(3, 15))
		var wild_data := CreatureDB.pick_weighted_wild()
		var wild := CreatureInstance.create(wild_data, randi_range(3, 15))
		var state := BattleState.new(GameManager.get_party(), wild)
		var turns: int = 0
		while not state.is_over() and turns < 300:
			turns += 1
			if state.phase == BattleState.Phase.FORCED_SWITCH:
				for i: int in state.party.size():
					if not state.party[i].is_fainted():
						state.player_switch(i)
						break
				continue
			var roll: float = randf()
			if roll < 0.75:
				state.player_use_move(randi() % state.get_active_moves().size())
			elif roll < 0.85:
				state.player_throw_orb()
			elif roll < 0.93:
				state.player_switch(randi() % state.party.size())
			else:
				state.player_flee()
			for c: CreatureInstance in state.party + [state.wild]:
				if c.current_hp < 0 or c.current_hp > c.get_max_hp():
					hp_ok = false
		if not state.is_over():
			stuck += 1
		var key: String = BattleState.Phase.keys()[state.phase]
		outcomes[key] = int(outcomes.get(key, 0)) + 1
	_check(stuck == 0, "every battle ends (%d stuck)" % stuck)
	_check(hp_ok, "HP stays within [0, max]")
	print("      battle outcomes: ", outcomes)

	# Catch adds to roster; win pays tokens.
	_fresh_game(1000)
	var w := CreatureInstance.create(CreatureDB.get_creature(&"leafkit"), 3)
	w.current_hp = 1
	var s := BattleState.new(GameManager.get_party(), w)
	var tries: int = 0
	while s.phase != BattleState.Phase.CAUGHT and not s.is_over() and tries < 50:
		tries += 1
		s.player_throw_orb()
	if s.phase == BattleState.Phase.CAUGHT:
		_check(GameManager.has_species(&"leafkit"), "caught creature joins roster")
	_fresh_game(0)
	GameManager.clear_inventory()
	var s2 := BattleState.new(GameManager.get_party(), CreatureInstance.create(CreatureDB.get_creature(&"leafkit"), 3))
	_check(s2.player_throw_orb().size() == 1 and s2.phase == BattleState.Phase.PLAYER_INPUT,
		"orb with no orbs owned is refused without using the turn")


# --- Save / load ------------------------------------------------------------

func _test_save_load() -> void:
	_fresh_game(4321)
	GameManager.set_pity(17)
	GameManager.add_creature(CreatureDB.get_creature(&"voltlynx"), 12)
	GameManager.add_creature(CreatureDB.get_creature(&"voltlynx"), 12)
	GameManager.get_roster()[0].current_hp = 3
	var roster_ids: Array = GameManager.get_roster().map(func(c: CreatureInstance) -> StringName: return c.data.id)
	_check(GameManager.save_game() == OK, "save_game() returns OK")
	GameManager.new_game()
	GameManager.load_game()
	var sd := GameManager.save_data
	_check(sd.tokens == 4321, "tokens persist")
	_check(sd.pity_counter == 17, "pity persists")
	var loaded_ids: Array = sd.roster.map(func(c: CreatureInstance) -> StringName: return c.data.id)
	_check(loaded_ids == roster_ids, "roster persists %s" % str(loaded_ids))
	var lynx := GameManager.find_instance(&"voltlynx")
	_check(lynx != null and lynx.duplicates == 1 and lynx.level == 12, "duplicates/level persist")
	_check(sd.roster[0].current_hp == 3, "current HP persists")


# --- Scene / UI -------------------------------------------------------------

func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().process_frame


func _seconds(t: float) -> void:
	await get_tree().create_timer(t).timeout


func _test_scene_ui() -> void:
	_fresh_game(2000)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _frames(10)
	_check(GameManager.is_input_locked == false, "no UI lock at start")

	# Click-to-lock mouse look.
	var rig := main.get_node("Player/CameraRig") as CameraRig
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	rig._unhandled_input(click)
	var release := click.duplicate() as InputEventMouseButton
	release.pressed = false
	rig._unhandled_input(release)
	_check(rig.is_mouse_look(), "left click turns on mouse look and it stays on after release")
	var yaw_before: float = rig.yaw
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(120.0, 0.0)
	rig._unhandled_input(motion)
	_check(not is_equal_approx(rig.yaw, yaw_before), "mouse look turns the camera without holding a button")
	var esc := InputEventAction.new()
	esc.action = &"ui_cancel"
	esc.pressed = true
	rig._unhandled_input(esc)
	_check(not rig.is_mouse_look(), "Esc frees the mouse")
	rig._unhandled_input(click)
	var slot_ui := main.get_node("Map/Town/Tavern/SlotMachine0/SlotMachineUI") as SlotMachineUI
	slot_ui.open()
	_check(not rig.is_mouse_look() and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "opening a menu frees the mouse")
	slot_ui.close()
	rig._unhandled_input(click)
	_check(rig.is_mouse_look(), "click after closing a menu locks again")
	rig.set_mouse_look(false)

	# Slots: every bet, one spin each.
	var slot := main.get_node("Map/Town/Tavern/SlotMachine0/SlotMachineUI") as SlotMachineUI
	slot.open()
	_check(slot.is_open and GameManager.is_input_locked, "slot UI opens and locks input")
	for i: int in SlotMachineUI.BETS.size():
		var tokens_before: int = GameManager.get_tokens()
		slot._on_spin_pressed()
		slot.close()  # must be ignored mid-spin
		_check(slot.is_open, "slot UI can't close mid-spin (bet %d)" % SlotMachineUI.BETS[i])
		var spin_limit: int = Time.get_ticks_msec() + 5000  # a teased spin takes up to 3.3 s
		while slot._spinning and Time.get_ticks_msec() < spin_limit:
			await _frames(1)
		_check(not slot._spinning, "spin finished (bet %d)" % SlotMachineUI.BETS[i])
		slot._change_bet(1)
	slot.close()
	_check(not slot.is_open and not GameManager.is_input_locked, "slot UI closes and unlocks")

	# Gacha.
	var gacha := main.get_node("Map/Town/GachaShrine/GachaUI") as GachaUI
	gacha.cinematic_speed = 20.0
	gacha.open()
	var roster_before: int = GameManager.save_data.total_pulls
	await gacha._on_pull(1)
	await gacha._on_pull(10)
	_check(GameManager.save_data.total_pulls == roster_before + 11, "gacha UI pulled 11 times")
	gacha._show_roster()
	gacha._on_heal()
	await _frames(2)
	gacha.close()
	_check(not gacha.is_open and not GameManager.is_input_locked, "gacha UI closes and unlocks")

	# Debug panel.
	var dbg := main.get_node("DebugPanel") as DebugPanel
	dbg.open()
	await _frames(2)
	dbg._on_add_tokens()
	dbg._on_pity_49()
	dbg._on_pity_0()
	dbg._on_heal()
	dbg._picker.select(0)
	dbg._on_grant()
	dbg._on_save()
	dbg.close()
	_check(not GameManager.is_input_locked, "debug panel closes and unlocks")

	# Battle through the UI until it ends.
	var battle := main.get_node("BattleUI") as BattleUI
	GameManager.heal_all()
	GameManager.request_wild_battle(CreatureInstance.create(CreatureDB.pick_weighted_wild(), 4))
	_check(battle.is_open and not battle.can_close, "battle UI opens on request")
	await _frames(2)
	_check(battle._player_view.has_model() and battle._enemy_view.has_model(), "battle shows both creature models")
	var p_anim := battle._player_view._anim
	_check(p_anim != null and p_anim.is_playing(), "battle creature model animates (%s)" % (p_anim.current_animation if p_anim else "none"))
	await _frames(20)
	_check(_skins_bound(battle._player_view._model) and _skins_bound(battle._enemy_view._model),
		"battle creature meshes are attached to their skeletons (no T-pose)")
	_check(_bones_posed(battle._player_view._model), "battle creature animation moves the bones")
	_check(battle._player_view._model.rotation.y > 0.0 and battle._enemy_view._model.rotation.y < 0.0, "creature models turn towards each other")
	await _seconds(2.0)
	var guard: int = 0
	while battle._state.is_over() == false and guard < 60:
		guard += 1
		if battle._state.phase == BattleState.Phase.FORCED_SWITCH:
			for i: int in battle._state.party.size():
				if not battle._state.party[i].is_fainted():
					battle._on_switch_pressed(i)
					break
		else:
			battle._show_moves_menu()
			battle._on_move_pressed(0)
		while battle._busy:
			await _seconds(0.2)
	_check(battle._state.is_over(), "UI battle reached an end state (%s)" % BattleState.Phase.keys()[battle._state.phase])
	battle._finish()
	await _frames(2)
	_check(not battle.is_open and not GameManager.is_input_locked, "battle UI closes and unlocks")

	# Forced loss path: whiteout penalty + heal.
	for c: CreatureInstance in GameManager.get_roster():
		c.current_hp = 1
	var boss := CreatureInstance.create(CreatureDB.get_creature(&"aurelion"), 60)
	GameManager.request_wild_battle(boss)
	await _seconds(2.0)
	guard = 0
	while not battle._state.is_over() and guard < 60:
		guard += 1
		if battle._state.phase == BattleState.Phase.FORCED_SWITCH:
			for i: int in battle._state.party.size():
				if not battle._state.party[i].is_fainted():
					battle._on_switch_pressed(i)
					break
		else:
			battle._on_move_pressed(0)
		while battle._busy:
			await _seconds(0.2)
	_check(battle._state.phase == BattleState.Phase.LOST, "whiteout reached vs Lv60 legendary")
	var tokens_before: int = GameManager.get_tokens()
	battle._finish()
	await _frames(2)
	_check(GameManager.get_tokens() == tokens_before - mini(tokens_before, 20), "whiteout costs 20 tokens")
	_check(GameManager.has_living_party_member(), "team healed after whiteout")
	_check(not GameManager.is_input_locked, "unlocked after whiteout")

	main.queue_free()
	await _frames(2)


# --- Audio --------------------------------------------------------------------

func _test_audio() -> void:
	_check(AudioServer.get_bus_index(&"SFX") >= 0 and AudioServer.get_bus_index(&"Music") >= 0, "SFX and Music buses exist")
	# The web build (Sample playback) only knows buses from the startup layout, not ones added at runtime.
	var layout_path: String = ProjectSettings.get_setting("audio/buses/default_bus_layout", "")
	var layout := load(layout_path) as AudioBusLayout if ResourceLoader.exists(layout_path) else null
	_check(layout != null and layout.get("bus/1/name") == &"SFX" and layout.get("bus/2/name") == &"Music"
		and AudioServer.bus_count == 3, "SFX and Music come from default_bus_layout.tres (web needs them at startup)")
	var missing: Array[StringName] = SFX_IDS.filter(func(id: StringName) -> bool: return not AudioManager.has_sfx(id))
	_check(missing.is_empty(), "all %d sound ids load from assets/audio/sfx (missing: %s)" % [SFX_IDS.size(), str(missing)])
	AudioManager.play_sfx(&"no_such_sound")
	AudioManager.play_sfx(&"coin", -3.0, 1.2)
	_check(AudioManager.recent_ids.back() == &"coin", "play_sfx records and plays known ids; unknown ids are a no-op")
	_check(AudioManager.play_sfx_limited(&"reel_tick", 10.0) and not AudioManager.play_sfx_limited(&"reel_tick", 10.0),
		"rate-limited sounds skip repeats inside the interval")
	# No audio files at all: everything stays silent and error-free.
	var loaded: int = AudioManager.reload("res://assets/audio/does_not_exist/")
	for id: StringName in SFX_IDS:
		AudioManager.play_sfx(id)
	_check(loaded == 0 and not AudioManager.has_sfx(&"coin"), "with no sound files every play_sfx is a silent no-op")
	_check(AudioManager.reload(AudioManager.SFX_DIR) == SFX_IDS.size(), "sounds reload from the real folder")
	# Settings persist in the (redirected) settings file, not the save.
	AudioManager.set_volume(&"SFX", 0.35)
	AudioManager.set_volume(&"Music", 0.2)
	AudioManager.set_muted(true)
	AudioManager.load_settings()
	_check(is_equal_approx(AudioManager.get_volume(&"SFX"), 0.35) and is_equal_approx(AudioManager.get_volume(&"Music"), 0.2)
		and AudioManager.is_muted() and AudioServer.is_bus_mute(0), "volume and mute persist in settings.cfg")
	_check(is_equal_approx(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(&"SFX")), linear_to_db(0.35)), "SFX volume applies to the bus")
	var m := InputEventKey.new()
	m.physical_keycode = KEY_M
	m.pressed = true
	Input.parse_input_event(m)
	await _frames(2)
	m.pressed = false
	Input.parse_input_event(m)
	await _frames(1)
	_check(AudioManager.is_muted(), "plain M no longer mutes (it opens the world map)")
	m.shift_pressed = true
	m.pressed = true
	Input.parse_input_event(m)
	await _frames(2)
	_check(not AudioManager.is_muted(), "Shift+M toggles mute")
	m.pressed = false
	Input.parse_input_event(m)
	await _frames(1)
	var button := UIKit.make_button("x")
	AudioManager.recent_ids.clear()
	button.pressed.emit()
	_check(AudioManager.recent_ids == [&"ui_click"], "every UIKit button clicks")
	button.free()
	AudioManager.set_volume(&"SFX", 0.8)
	AudioManager.set_volume(&"Music", 0.5)


# --- 3D reels -------------------------------------------------------------------

func _test_reels() -> void:
	seed(9001)
	var rtp: float = SlotMachineLogic.theoretical_rtp()
	_check(rtp > 0.92 and rtp < 0.94, "slot RTP unchanged (%.3f)" % rtp)
	_fresh_game(5000)
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _frames(3)
	var station := main.get_node("Map/Town/Tavern/SlotMachine0") as SlotMachineStation
	var slot := station.get_ui()
	var reels := slot.get_reels_3d()
	_check(reels != null and not slot._reels_box_2d.visible, "slot UI uses the 3D reels")
	_check(reels.displayed_symbols() == ([0, 2, 4] as Array[int]), "3D reels start on the idle symbols")
	var shaped: int = 0
	for face: Node in reels.find_children("Face*", "Node3D", true, false):
		if face.get_node_or_null("Symbol") != null and face.get_node_or_null("SymbolSlot") is ModelSlot and face.get_node_or_null("Label") == null:
			shaped += 1
	_check(reels.uses_symbol_shapes() and shaped == 18, "every reel face shows a 3D symbol shape (%d/18)" % shaped)
	_check(reels.spark_capacity() <= SlotReels3D.MAX_SPARKS and SlotReels3D.MAX_SPARKS == 132,
		"spark emitters stay within the cap (%d <= %d)" % [reels.spark_capacity(), SlotReels3D.MAX_SPARKS])
	var idle_reels: Array = get_tree().get_nodes_in_group(&"slot_station").map(
		func(st: SlotMachineStation) -> bool: return st.get_ui().get_reels_3d() != null and not st.get_ui().get_reels_3d().is_active())
	_check(idle_reels.size() == 3 and not idle_reels.has(false), "closed slot UIs don't redraw their reel viewports")
	slot.open()
	_check(reels.is_active(), "open slot UI redraws its reels")
	_check(reels.is_warmed_up() and reels.live_sparks() == 0, "first open warms up the effect shaders (transparent, not counted)")
	await _frames(4)
	_check(reels.is_fx_idle(), "effect warm-up ends after a few frames")
	slot.close()
	_check(not reels.is_active(), "closing the slot UI stops the reel redraws")

	# 100 sped-up spins through the same spin_to() path (the F1 button), every landing checked.
	var dbg := main.get_node("DebugPanel") as DebugPanel
	var mismatches: Array[String] = await dbg._on_slot_landing_test()
	_check(mismatches.is_empty(), "100 spins land exactly on the rolled symbols (%d mismatches)" % mismatches.size())

	# A real spin through the UI: forced triple, payout exactly as SlotMachineLogic says.
	# Opening through the station gives the world lever its short pull.
	var pivot := station.get_lever_pivot()
	station._on_interact(null)
	var lowest: float = 0.0
	var open_end: int = Time.get_ticks_msec() + 550
	while Time.get_ticks_msec() < open_end:  # sampled, so a slow first frame can't skip the check
		lowest = minf(lowest, pivot.rotation.x if pivot != null else 0.0)
		await _frames(1)
	_check(slot.is_open and pivot != null and lowest < -0.2, "world lever pulls when the slot UI opens (%.2f rad)" % lowest)
	await _seconds(0.1)
	_check(is_equal_approx(pivot.rotation.x, 0.0), "world lever returns after the open pull")
	var forced: Array[int] = [SlotMachineLogic.Symbol.GEM, SlotMachineLogic.Symbol.GEM, SlotMachineLogic.Symbol.GEM]
	slot.forced_reels = forced.duplicate()
	var bet: int = SlotMachineUI.BETS[slot._bet_index]
	var expected := SlotMachineLogic.evaluate(forced.duplicate(), bet)
	var tokens_before: int = GameManager.get_tokens()
	slot._on_spin_pressed()
	var highest: float = 0.0
	var pull_end: int = Time.get_ticks_msec() + 250
	while Time.get_ticks_msec() < pull_end:
		highest = maxf(highest, reels.get_lever_angle())
		await _frames(1)
	_check(highest > 0.5, "menu lever swings down on SPIN (%.2f rad)" % highest)
	_check(is_equal_approx(pivot.rotation.x, 0.0), "world lever stays put during the spin")
	var esc := InputEventAction.new()
	esc.action = &"ui_cancel"
	esc.pressed = true
	slot._unhandled_input(esc)
	_check(slot.is_open and slot._close_button.disabled and slot.is_spinning(), "mid-spin: Leave disabled and Esc ignored")
	_check(station.get_screen_energy() > SlotMachineStation.SCREEN_IDLE, "world screen pulses while spinning")
	while slot.is_spinning():
		await _seconds(0.1)
	_check(reels.displayed_symbols() == forced, "UI spin lands on the pre-rolled result")
	var recent: Array[StringName] = AudioManager.recent_ids.slice(-3)
	_check(&"win_big" in recent and &"coin" in recent, "triple plays win_big and coin (%s)" % str(recent))
	_check(reels.is_glowing(), "winning reels glow after a triple")
	_check(reels.get_marquee_mode() == &"win" and reels.live_sparks() >= SlotReels3D.SPARKS_PER_REEL * 3,
		"a triple sparks all three reels and flashes the marquee (%d sparks)" % reels.live_sparks())
	_check(GameManager.get_tokens() == tokens_before - bet + expected.payout and slot.last_result.payout == expected.payout,
		"payout credited exactly as SlotMachineLogic rolled it (+%d)" % expected.payout)
	await _seconds(0.7)
	_check(is_equal_approx(pivot.rotation.x, 0.0) and is_equal_approx(station.get_screen_energy(), SlotMachineStation.SCREEN_IDLE),
		"lever and screen settle after the spin")
	await _seconds(0.8)
	_check(reels.is_fx_idle() and reels.get_marquee_mode() == &"idle", "triple effects end after the celebration")
	_check(slot.last_fx_report.begins_with("SlotFX triple"), "a triple prints a SlotFX line (%s)" % slot.last_fx_report)
	await _test_reel_fx(slot, reels, dbg)
	slot.close()
	_check(not reels.is_glowing() and reels.is_fx_idle(), "closing the slot UI clears the glow and every effect")
	main.queue_free()
	await _frames(2)

	# Text fallback on the 3D reels when the symbol shapes are unavailable.
	SlotSymbols.force_text = true
	var text_ui := (load("res://scenes/ui/slot_machine_ui.tscn") as PackedScene).instantiate() as SlotMachineUI
	add_child(text_ui)
	SlotSymbols.force_text = false
	var text_reels := text_ui.get_reels_3d()
	var labels: int = 0
	for face: Node in text_reels.find_children("Face*", "Node3D", true, false):
		if face.get_node_or_null("Label") is Label3D and face.get_node_or_null("Symbol") == null:
			labels += 1
	_check(not text_reels.uses_symbol_shapes() and labels == 18, "reel faces fall back to text labels (%d/18)" % labels)
	text_ui.open()
	text_ui.forced_reels = [SlotMachineLogic.Symbol.SEVEN, SlotMachineLogic.Symbol.BELL, SlotMachineLogic.Symbol.ORB] as Array[int]
	text_ui._on_spin_pressed()
	while text_ui.is_spinning():
		await _seconds(0.1)
	_check(text_reels.displayed_symbols() == ([5, 1, 3] as Array[int]), "text-label reels still land on the result")
	text_ui.close()
	text_ui.queue_free()
	await _frames(2)

	# 2D fallback.
	SlotMachineUI.force_2d = true
	var flat := (load("res://scenes/ui/slot_machine_ui.tscn") as PackedScene).instantiate() as SlotMachineUI
	add_child(flat)
	SlotMachineUI.force_2d = false
	flat.open()
	flat.forced_reels = [SlotMachineLogic.Symbol.BELL, SlotMachineLogic.Symbol.BELL, SlotMachineLogic.Symbol.ORB] as Array[int]
	flat._on_spin_pressed()
	while flat.is_spinning():
		await _seconds(0.1)
	var texts: Array = flat._reel_labels.map(func(l: Label) -> String: return l.text)
	_check(flat.get_reels_3d() == null and flat._reels_box_2d.visible and texts == [SlotMachineLogic.LABELS[1], SlotMachineLogic.LABELS[1], SlotMachineLogic.LABELS[3]],
		"2D reel fallback still works (%s)" % str(texts))
	_check(&"win_small" in AudioManager.recent_ids.slice(-3), "a pair plays win_small (2D reels too)")
	flat.close()
	flat.queue_free()
	await _frames(2)
	_check(GameManager._input_locks == 0, "no input lock left after reel tests")


## Teasing, jackpot effects, reduced effects and the F1 controls, on an open slot UI.
func _test_reel_fx(slot: SlotMachineUI, reels: SlotReels3D, dbg: DebugPanel) -> void:
	FxSettings.set_reduced(false)
	# Tease: a Gem pair on reels 1-2 slows reel 3 down; the result and payout are what was rolled.
	var pair: Array[int] = [SlotMachineLogic.Symbol.GEM, SlotMachineLogic.Symbol.GEM, SlotMachineLogic.Symbol.CHERRY]
	slot.forced_reels = pair.duplicate()
	var bet: int = SlotMachineUI.BETS[slot._bet_index]
	var tokens_before: int = GameManager.get_tokens()
	var started: int = Time.get_ticks_msec()
	slot._on_spin_pressed()
	await _seconds(SlotMachineUI.REEL_STOP_TIMES[1] + 0.4)
	_check(slot.is_spinning() and reels.get_marquee_mode() == &"tease" and reels.live_sparks() > 0,
		"a Gem pair teases: reel 3 still spinning, marquee chasing, sparks")
	while slot.is_spinning():
		await _frames(1)
	var took: float = (Time.get_ticks_msec() - started) / 1000.0
	_check(took > SlotMachineUI.REEL_STOP_TIMES[2] + 1.2, "teased reel 3 stops later (%.2f s)" % took)
	_check(reels.displayed_symbols() == pair and slot.last_result.reels == pair
		and slot.last_result.payout == SlotMachineLogic.evaluate(pair.duplicate(), bet).payout
		and GameManager.get_tokens() == tokens_before - bet + slot.last_result.payout,
		"teasing changes nothing about the result or the payout")

	# Jackpot through the F1 button: coin shower, win light, then everything idle again.
	_check(dbg._on_force_jackpot() == 3, "F1 'Next spin: jackpot' arms all three machines")
	tokens_before = GameManager.get_tokens()
	slot._on_spin_pressed()
	while slot.is_spinning():
		await _frames(1)
	var light_seen: float = 0.0
	for n: int in 10:
		light_seen = maxf(light_seen, reels.get_win_light_energy())
		await _frames(1)
	_check(slot.last_result.kind == &"jackpot" and GameManager.get_tokens() == tokens_before - bet + bet * 350,
		"forced jackpot pays 350x the bet")
	_check(reels.get_marquee_mode() == &"jackpot" and reels.live_sparks() == SlotReels3D.MAX_SPARKS and light_seen > 0.5,
		"jackpot: coin shower + all sparks (%d), red/gold marquee, win light flashes" % reels.live_sparks())
	await _seconds(SlotReels3D.CELEBRATION_TIME[&"jackpot"] + 0.3)
	_check(reels.is_fx_idle(), "jackpot effects end after the celebration")
	_check(slot.last_fx_report.begins_with("SlotFX jackpot") and slot.last_fx_report.contains("reduced=false"),
		"jackpot prints its SlotFX frame report (%s)" % slot.last_fx_report)

	# Reduced effects: no sparks, steady lights, same payout.
	dbg._fx_check.button_pressed = true
	_check(FxSettings.is_reduced(), "F1 'Reduced effects' checkbox turns reduced effects on")
	dbg._on_force_jackpot()
	slot._on_spin_pressed()
	var reduced_sparks: int = 0
	var reduced_light: float = 0.0
	while slot.is_spinning():
		reduced_sparks = maxi(reduced_sparks, reels.live_sparks())
		await _frames(1)
	for n: int in 30:
		reduced_sparks = maxi(reduced_sparks, reels.live_sparks())
		reduced_light = maxf(reduced_light, reels.get_win_light_energy())
		await _frames(1)
	_check(slot.last_result.kind == &"jackpot" and reduced_sparks == 0 and reduced_light <= 0.81,
		"reduced effects: jackpot with no sparks and a soft light (light %.2f)" % reduced_light)
	await _seconds(SlotReels3D.CELEBRATION_TIME[&"jackpot"])
	_check(slot.last_fx_report.contains("reduced=true") and reels.is_fx_idle(), "reduced jackpot reports and ends cleanly")
	FxSettings.load_settings()
	MapSettings.load_settings()
	var cfg := ConfigFile.new()
	cfg.load(TEST_SETTINGS)
	_check(FxSettings.is_reduced() and cfg.has_section("audio") and bool(cfg.get_value("graphics", "reduced_effects", false)),
		"reduced effects persist in settings.cfg next to the audio settings")
	dbg._fx_check.button_pressed = false
	_check(not FxSettings.is_reduced(), "F1 checkbox turns reduced effects off again")
	await _reel_snapshots(slot, reels, dbg)
	for node: Node in get_tree().get_nodes_in_group(&"slot_station"):
		(node as SlotMachineStation).get_ui().forced_reels.clear()


## Opt-in, for looking at the reels: run the smoke test windowed (not --headless) with
## `-- --reel-snapshot=<dir>` to save PNGs of the symbols, a tease and a jackpot. Does nothing otherwise.
func _reel_snapshots(slot: SlotMachineUI, reels: SlotReels3D, dbg: DebugPanel) -> void:
	var dir: String = ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--reel-snapshot="):
			dir = arg.trim_prefix("--reel-snapshot=")
	if dir == "" or DisplayServer.get_name() == "headless":
		return
	var vp := reels.get_child(0) as SubViewport
	var shots: Array = [["symbols_a", [0, 2, 4]], ["symbols_b", [1, 3, 5]]]
	for shot: Array in shots:
		reels.show_symbols(Array(shot[1], TYPE_INT, &"", null))
		await _frames(4)
		vp.get_texture().get_image().save_png(dir.path_join("%s.png" % shot[0]))
	slot.forced_reels = [SlotMachineLogic.Symbol.SEVEN, SlotMachineLogic.Symbol.SEVEN, SlotMachineLogic.Symbol.BELL] as Array[int]
	slot._on_spin_pressed()
	await _seconds(SlotMachineUI.REEL_STOP_TIMES[1] + 0.6)
	vp.get_texture().get_image().save_png(dir.path_join("tease.png"))
	while slot.is_spinning():
		await _frames(1)
	dbg._on_force_jackpot()
	slot._on_spin_pressed()
	while slot.is_spinning():
		await _frames(1)
	for n: int in 3:
		await _seconds(0.25)
		vp.get_texture().get_image().save_png(dir.path_join("jackpot_%d.png" % n))
	await _seconds(SlotReels3D.CELEBRATION_TIME[&"jackpot"])
	print("Reel snapshots saved to ", dir)


# --- Summon cinematic ----------------------------------------------------------------

const CINE_SPEED: float = 8.0


## Starts a summon of `count` (not awaited) and waits until the cinematic is playing.
func _start_summon(gacha: GachaUI, count: int) -> void:
	gacha._on_pull(count)
	await _frames(1)


func _wait_summon_done(gacha: GachaUI) -> void:
	var limit: int = Time.get_ticks_msec() + 20000
	while gacha._busy and Time.get_ticks_msec() < limit:
		await _frames(1)


## True when the rows show exactly gacha.last_results (name and NEW/Duplicate per row).
func _rows_match(gacha: GachaUI) -> bool:
	var rows: Array[Node] = gacha._results_box.get_children()
	if rows.size() != gacha.last_results.size() or rows.is_empty():
		return false
	for i: int in rows.size():
		var r: GachaSystem.PullResult = gacha.last_results[i]
		var name_label := rows[i].get_child(1) as Label
		var note := rows[i].get_child(2) as Label
		if name_label.text != r.data.display_name or note.text.begins_with("NEW!") != r.is_new:
			return false
	return true


## Everything a cinematic borrows is back: camera, Player, GachaUI, lock count, crystal.
func _cine_restored(cine: SummonCinematic, gacha: GachaUI, rig_cam: Camera3D, player: Node3D, locks: int) -> bool:
	var hud_visible: bool = get_tree().get_nodes_in_group(&"hud").all(func(h: Node) -> bool: return (h as CanvasLayer).visible)
	return not cine.is_playing() and get_viewport().get_camera_3d() == rig_cam and player.visible and hud_visible \
		and gacha.visible and GameManager._input_locks == locks and not cine.get_camera().current


## Every tier through the F1 preview: completes on time, one soft flash, within the particle and light budgets.
func _test_summon_tiers(main: Node3D, cine: SummonCinematic, rig_cam: Camera3D, player: Node3D) -> void:
	var dbg := main.get_node("DebugPanel") as DebugPanel
	var expected_durations: Array[float] = [2.0, 3.0, 4.5, 7.0]
	var roster_before: int = GameManager.get_roster().size()
	var tokens_before: int = GameManager.get_tokens()
	var pity_before: int = GameManager.get_pity()
	_check(cine.lights_on() == 0, "flash and beam lights are invisible when idle")
	for tier: CreatureData.Tier in GachaSystem.TIER_ORDER:
		var style := cine.get_style(tier)
		var tname: String = CreatureData.tier_name(tier)
		_check(is_equal_approx(style.duration, expected_durations[tier]) and style.particle_budget() <= SummonCinematic.MAX_PARTICLES,
			"%s style loads (%.1f s, %d particles <= %d)" % [tname, style.duration, style.particle_budget(), SummonCinematic.MAX_PARTICLES])
		var started: int = Time.get_ticks_msec()
		_check(dbg._on_preview_summon(tier, CINE_SPEED) and cine.is_playing(), "F1 preview plays the %s cinematic" % tname)
		var peak_lights: int = 0
		var peak_particles: int = 0
		var gap_ok: bool = true
		var limit: int = Time.get_ticks_msec() + 15000
		while cine.is_playing() and Time.get_ticks_msec() < limit:
			peak_lights = maxi(peak_lights, cine.lights_on())
			peak_particles = maxi(peak_particles, cine.live_particles())
			if cine.flash_log.size() == 1 and gap_ok:
				# A second flash inside MIN_FLASH_GAP is refused.
				cine._flash_event(cine.flash_log[0] + SummonCinematic.MIN_FLASH_GAP * 0.5, Color.WHITE, 0.5, 1.0)
				gap_ok = cine.flash_log.size() == 1
			await _frames(1)
		var took: float = (Time.get_ticks_msec() - started) / 1000.0
		var planned: float = style.duration / CINE_SPEED
		_check(not cine.is_playing() and took >= planned * 0.9 and took < planned + 1.0,
			"%s cinematic completes on its own (%.2f s, planned %.2f s)" % [tname, took, planned])
		_check(cine.flash_log.size() == 1 and gap_ok, "%s: exactly one soft flash, a second inside %.2f s is refused" % [tname, SummonCinematic.MIN_FLASH_GAP])
		_check(peak_particles > 0 and peak_particles <= mini(style.particle_budget(), SummonCinematic.MAX_PARTICLES)
			and peak_lights <= SummonCinematic.MAX_LIGHTS and (peak_lights == 2) == (style.beam_at >= 0.0),
			"%s stays in budget (particles %d, lights %d)" % [tname, peak_particles, peak_lights])
		_check(cine.last_fx_report.begins_with("SummonFX %s" % tname.to_lower()), "%s prints a SummonFX line" % tname)
		_check(get_viewport().get_camera_3d() == rig_cam and player.visible and cine.lights_on() == 0 and cine.live_particles() == 0
			and GameManager._input_locks == 0, "%s: camera, Player, lights and lock restored" % tname)
	_check(GameManager.get_roster().size() == roster_before and GameManager.get_tokens() == tokens_before
		and GameManager.get_pity() == pity_before, "previews change no roster, tokens or pity")


func _fake_pull(data: CreatureData, is_new: bool, was_pity: bool = false) -> GachaSystem.PullResult:
	var r := GachaSystem.PullResult.new()
	r.data = data
	r.instance = CreatureInstance.create(data, 5)
	r.instance.duplicates = 0 if is_new else 2
	r.is_new = is_new
	r.was_pity = was_pity
	return r


## Plays `results` and samples the reveal every frame. Returns what was seen.
func _watch_cinematic(cine: SummonCinematic, results: Array[GachaSystem.PullResult]) -> Dictionary:
	var seen: Dictionary = {"model": false, "placeholder": false, "plate": "", "clips": [], "title": false}
	cine.play(results, CINE_SPEED)
	var limit: int = Time.get_ticks_msec() + 15000
	while cine.is_playing() and Time.get_ticks_msec() < limit:
		var shown := cine.get_reveal_node()
		if shown != null:
			seen["model"] = seen["model"] or shown.get_node_or_null("Model") != null
			seen["placeholder"] = seen["placeholder"] or shown.get_node_or_null("Placeholder") != null
			var plate := shown.get_node_or_null("NamePlate") as Label3D
			if plate != null:
				seen["plate"] = plate.text
		var clip: StringName = cine.get_reveal_clip()
		if clip != &"" and not (seen["clips"] as Array).has(clip):
			(seen["clips"] as Array).append(clip)
		seen["title"] = seen["title"] or cine.is_title_visible()
		await _frames(1)
	return seen


## Stage (c): the creature model on the pedestal, its animation, name plate, title card and the no-model fallback.
func _test_summon_reveal(cine: SummonCinematic, rig_cam: Camera3D, player: Node3D) -> void:
	var bad: Array[String] = []
	for data: CreatureData in CreatureDB.get_all_creatures():
		var model := CreatureModel.instance_fitted(data.model_scene, SummonCinematic.FIT_SIZE)
		if model == null:
			bad.append("%s(no model)" % data.id)
			continue
		var size: Vector3 = CreatureModel.local_aabb(model).size * model.scale.x
		var anim := CreatureModel.find_animation_player(model)
		if maxf(size.y, maxf(size.x, size.z)) > SummonCinematic.FIT_SIZE + 0.02 or CreatureModel.first_clip(anim, CreatureModel.IDLE_CLIPS) == &"":
			bad.append("%s(size %.2f, idle %s)" % [data.id, maxf(size.y, maxf(size.x, size.z)), CreatureModel.first_clip(anim, CreatureModel.IDLE_CLIPS)])
		model.free()
	_check(bad.is_empty(), "all 15 species fit the pedestal (<= %.1f) and have an idle clip %s" % [SummonCinematic.FIT_SIZE, str(bad)])

	var legend: CreatureData = CreatureDB.get_gacha_pool(CreatureData.Tier.LEGENDARY)[0]
	var seen := await _watch_cinematic(cine, [_fake_pull(legend, true, true)] as Array[GachaSystem.PullResult])
	var clips: Array = seen["clips"]
	_check(seen["model"] and not seen["placeholder"], "Legendary reveal shows %s's model on the pedestal" % legend.display_name)
	_check(clips.size() >= 1 and (CreatureModel.IDLE_CLIPS.has(clips.back()) or CreatureModel.CHEER_CLIPS.has(clips[0])),
		"revealed creature cheers and/or idles (%s)" % str(clips))
	_check(String(seen["plate"]) == "%s\nNEW!   PITY!" % legend.display_name, "name plate shows name, NEW! and PITY! (%s)" % String(seen["plate"]).c_escape())
	_check(seen["title"], "Legendary shows the title card")
	var common: CreatureData = CreatureDB.get_gacha_pool(CreatureData.Tier.COMMON)[0]
	seen = await _watch_cinematic(cine, [_fake_pull(common, false)] as Array[GachaSystem.PullResult])
	_check(String(seen["plate"]) == "%s\nDuplicate +5%% (x2)" % common.display_name and not seen["title"],
		"Common duplicate: plate says Duplicate +5%% (x2), no title card (%s)" % String(seen["plate"]).c_escape())

	# No model: the placeholder capsule; skipping during that reveal still restores everything.
	var bare := common.duplicate() as CreatureData
	bare.model_scene = null
	cine.play([_fake_pull(bare, true)] as Array[GachaSystem.PullResult], CINE_SPEED)
	var style := cine.get_style(CreatureData.Tier.COMMON)
	await _seconds((style.reveal_at + 0.1) / CINE_SPEED)
	var shown := cine.get_reveal_node()
	_check(cine.is_playing() and shown != null and shown.get_node_or_null("Placeholder") != null and shown.get_node_or_null("Model") == null,
		"a creature without a model reveals as a placeholder capsule")
	cine.skip()
	await _frames(1)
	_check(not cine.is_playing() and cine.get_reveal_node() == null and get_viewport().get_camera_3d() == rig_cam and player.visible
		and GameManager._input_locks == 0 and cine.lights_on() == 0, "skipping the placeholder reveal restores everything")


## Stage (d): x10 = one shortened build-up, then up to 3 Epic/Legendary highlights, best last.
func _test_summon_x10(cine: SummonCinematic, rig_cam: Camera3D, player: Node3D) -> void:
	var c: CreatureData = CreatureDB.get_gacha_pool(CreatureData.Tier.COMMON)[0]
	var r: CreatureData = CreatureDB.get_gacha_pool(CreatureData.Tier.RARE)[0]
	var epics := CreatureDB.get_gacha_pool(CreatureData.Tier.EPIC)
	var legends := CreatureDB.get_gacha_pool(CreatureData.Tier.LEGENDARY)
	var batch: Array[GachaSystem.PullResult] = [
		_fake_pull(c, false), _fake_pull(epics[0], true), _fake_pull(legends[0], true), _fake_pull(c, false),
		_fake_pull(epics[1], true), _fake_pull(epics[2], false), _fake_pull(legends[1], true), _fake_pull(c, false),
		_fake_pull(r, true), _fake_pull(c, false)]
	var picks := SummonCinematic.pick_highlights(batch)
	var pick_names: Array = picks.map(func(p: GachaSystem.PullResult) -> String: return p.data.display_name)
	var want: Array = [epics[0].display_name, legends[0].display_name, legends[1].display_name]
	_check(pick_names == want, "highlights: the 3 best Epic/Legendary, shown lowest tier first (%s)" % str(pick_names))

	var legend_style := cine.get_style(CreatureData.Tier.LEGENDARY)
	var planned: float = legend_style.flash_at * SummonCinematic.X10_BUILDUP + SummonCinematic.HIGHLIGHT_LEAD + 3 * SummonCinematic.HIGHLIGHT_TIME
	cine.play(batch, CINE_SPEED)
	_check(cine.is_playing() and is_equal_approx(cine.get_duration(), planned),
		"x10 build-up runs at 60%% of the Legendary timing, then 3 highlights (%.2f s, planned %.2f s)" % [cine.get_duration(), planned])
	var shown_order: Array = []
	var title_seen: bool = false
	var limit: int = Time.get_ticks_msec() + 15000
	while cine.is_playing() and Time.get_ticks_msec() < limit:
		var node := cine.get_reveal_node()
		var plate := node.get_node_or_null("NamePlate") as Label3D if node != null else null
		if plate != null:
			var who: String = plate.text.get_slice("\n", 0)
			if shown_order.is_empty() or shown_order.back() != who:
				shown_order.append(who)
		title_seen = title_seen or cine.is_title_visible()
		await _frames(1)
	var gaps_ok: bool = true
	for i: int in range(1, cine.flash_log.size()):
		gaps_ok = gaps_ok and cine.flash_log[i] - cine.flash_log[i - 1] >= SummonCinematic.MIN_FLASH_GAP
	_check(shown_order == want and title_seen, "the reel shows %s in order, best last with its title card" % str(shown_order))
	_check(cine.flash_log.size() == 4 and gaps_ok, "x10: 4 soft flashes (build-up + 3 highlights), all >= %.2f s apart %s" % [SummonCinematic.MIN_FLASH_GAP, str(cine.flash_log)])
	_check(get_viewport().get_camera_3d() == rig_cam and player.visible and GameManager._input_locks == 0, "x10 reel restores everything")

	# No Epic/Legendary: just the shortened build-up revealing the best (here the Rare).
	var plain: Array[GachaSystem.PullResult] = [_fake_pull(c, false), _fake_pull(r, true), _fake_pull(c, false)]
	cine.play(plain, CINE_SPEED)
	var rare_style := cine.get_style(CreatureData.Tier.RARE)
	_check(cine.last_highlights.is_empty() and is_equal_approx(cine.get_duration(), rare_style.duration * SummonCinematic.X10_BUILDUP),
		"x10 without Epic+: one short build-up (%.2f s) and no highlights" % cine.get_duration())
	while cine.is_playing():
		await _frames(1)


## Stage (e): reduced effects = shorter (reduced_duration), no particles, no shake, one soft flash.
func _test_summon_reduced(cine: SummonCinematic, rig_cam: Camera3D, player: Node3D) -> void:
	FxSettings.set_reduced(true)
	for tier: CreatureData.Tier in GachaSystem.TIER_ORDER:
		var style := cine.get_style(tier)
		var data: CreatureData = CreatureDB.get_gacha_pool(tier)[0]
		cine.play([_fake_pull(data, true)] as Array[GachaSystem.PullResult], CINE_SPEED)
		var planned: float = cine.get_duration()
		var particles: int = 0
		var shake: float = 0.0
		while cine.is_playing():
			particles = maxi(particles, cine.live_particles())
			shake = maxf(shake, cine._shake)
			await _frames(1)
		_check(is_equal_approx(planned, style.reduced_duration) and particles == 0 and is_zero_approx(shake) and cine.flash_log.size() == 1,
			"reduced %s: %.1f s, no particles, no shake, one soft flash" % [CreatureData.tier_name(tier), planned])
	var c: CreatureData = CreatureDB.get_gacha_pool(CreatureData.Tier.COMMON)[0]
	var batch: Array[GachaSystem.PullResult] = [_fake_pull(c, false), _fake_pull(CreatureDB.get_gacha_pool(CreatureData.Tier.EPIC)[0], true),
		_fake_pull(CreatureDB.get_gacha_pool(CreatureData.Tier.LEGENDARY)[0], true)]
	var legend := cine.get_style(CreatureData.Tier.LEGENDARY)
	cine.play(batch, CINE_SPEED)
	var want: float = legend.flash_at * SummonCinematic.X10_BUILDUP * legend.reduced_duration / legend.duration \
		+ SummonCinematic.HIGHLIGHT_LEAD + 2 * SummonCinematic.HIGHLIGHT_TIME_REDUCED
	_check(is_equal_approx(cine.get_duration(), want), "reduced x10: shorter build-up and 1.0 s highlights (%.2f s)" % cine.get_duration())
	while cine.is_playing():
		await _frames(1)
	_check(cine.last_fx_report.contains("reduced=true") and get_viewport().get_camera_3d() == rig_cam and player.visible
		and GameManager._input_locks == 0, "reduced cinematics report it and restore everything")
	FxSettings.set_reduced(false)


## CamStart and CamClose must not sit inside or right next to world geometry, and must see the crystal.
func _check_cine_points(shrine: GachaShrine, cine: SummonCinematic, player: Node3D) -> void:
	var space := shrine.get_world_3d().direct_space_state
	var crystal := shrine.get_node("Crystal") as Node3D
	for point_name: String in ["CamStart", "CamClose"]:
		var p: Vector3 = (shrine.get_node("CinePoints/" + point_name) as Node3D).global_position
		var probe := PhysicsShapeQueryParameters3D.new()
		var ball := SphereShape3D.new()
		ball.radius = 0.35
		probe.shape = ball
		probe.transform = Transform3D(Basis.IDENTITY, p)
		probe.collide_with_areas = false
		var near: Array[Dictionary] = space.intersect_shape(probe, 8)
		var ray := PhysicsRayQueryParameters3D.create(p, crystal.global_position)
		var hit: Dictionary = space.intersect_ray(ray)
		var inside: Array[String] = []
		for node: Node in get_tree().root.find_children("*", "MeshInstance3D", true, false):
			var mi := node as MeshInstance3D
			if mi.mesh == null or not mi.is_visible_in_tree() or cine.is_ancestor_of(mi) or player.is_ancestor_of(mi):
				continue
			if (mi.global_transform * mi.get_aabb()).grow(0.1).has_point(p):
				inside.append(String(mi.get_path()).get_file())
		_check(near.is_empty() and hit.is_empty() and inside.is_empty(),
			"%s is clear of world geometry and sees the crystal (colliders %d, ray %s, inside %s)"
			% [point_name, near.size(), "blocked" if not hit.is_empty() else "clear", str(inside)])


## Opt-in: run the smoke test windowed with `-- --summon-snapshot=<dir>` to save what the cinematic camera
## sees from CamStart and CamClose (and, from stage (b) on, each tier's reveal shot).
## Opt-in desktop benchmark (`-- --summon-bench`, windowed): fps standing at the shrine vs a Legendary
## cinematic, and which parts of it cost the most. Prints "SummonBench ..." lines; checks nothing.
func _summon_bench(main: Node3D, shrine: GachaShrine, cine: SummonCinematic, player: Node3D, rig_cam: Camera3D) -> void:
	if not OS.get_cmdline_user_args().has("--summon-bench") or DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	player.global_position = shrine.global_position + Vector3(0, 0.2, 5.5)
	rig_cam.make_current()
	await _frames(30)
	print("SummonBench baseline at the shrine: %.0f fps" % await _bench_fps(2.0))
	cine.warm_up()
	await _frames(10)
	var legend: CreatureData = CreatureDB.get_gacha_pool(CreatureData.Tier.LEGENDARY)[0]
	var cases: Array[String] = ["full", "reduced", "reduced, far 400", "reduced, no fx lights", "reduced, no crystal light",
		"reduced, no shadows"]
	var sun := main.find_child("*Sun*", true, false) as DirectionalLight3D
	if sun == null:
		for n: Node in main.find_children("*", "DirectionalLight3D", true, false):
			sun = n as DirectionalLight3D
	var crystal_light := shrine.get_node("Crystal/CrystalLight") as OmniLight3D
	for case: String in cases:
		FxSettings.set_reduced(case != "full")
		cine.get_camera().far = 400.0 if case.contains("far 400") else 4000.0
		var range_fx: float = 0.0 if case.contains("no fx lights") else 7.0
		cine._flash_light.omni_range = range_fx
		cine._beam_light.omni_range = range_fx
		crystal_light.visible = not case.contains("no crystal light")
		if sun != null:
			sun.shadow_enabled = not case.contains("no shadows")
		cine.play([_fake_pull(legend, false)] as Array[GachaSystem.PullResult], 1.0)
		while cine.is_playing():
			await _frames(1)
		print("SummonBench %s: %s" % [case, cine.last_fx_report])
		await _frames(10)
	crystal_light.visible = true
	if sun != null:
		sun.shadow_enabled = true
	cine.get_camera().far = 4000.0
	cine._flash_light.omni_range = 7.0
	cine._beam_light.omni_range = 8.0
	FxSettings.set_reduced(false)
	# The cinematic's camera pose without anything else: is the view itself heavier?
	var cam := cine.get_camera()
	cam.global_position = (shrine.get_node("CinePoints/CamClose") as Node3D).global_position + Vector3(0, -0.8, 0)
	cam.look_at(shrine.global_position + Vector3(0, 1.3, 0), Vector3.UP)
	cam.fov = 42.0
	cam.make_current()
	print("SummonBench reveal camera pose, nothing playing: %.0f fps" % await _bench_fps(2.0))
	cam.far = 400.0
	print("SummonBench same pose, far 400: %.0f fps" % await _bench_fps(2.0))
	cam.current = false
	rig_cam.make_current()
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)


func _bench_fps(seconds: float) -> float:
	var start: int = Time.get_ticks_usec()
	var frames: int = 0
	while Time.get_ticks_usec() - start < int(seconds * 1000000.0):
		await _frames(1)
		frames += 1
	return frames / ((Time.get_ticks_usec() - start) / 1000000.0)


func _summon_snapshot_dir() -> String:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--summon-snapshot="):
			return arg.trim_prefix("--summon-snapshot=")
	return ""


func _summon_snapshots(_main: Node3D, shrine: GachaShrine, cine: SummonCinematic) -> void:
	var dir: String = _summon_snapshot_dir()
	if dir == "" or DisplayServer.get_name() == "headless":
		return
	var cam := cine.get_camera()
	var prev := get_viewport().get_camera_3d()
	var crystal := shrine.get_node("Crystal") as Node3D
	for h: Node in get_tree().get_nodes_in_group(&"hud"):
		(h as CanvasLayer).visible = false
	for point_name: String in ["CamStart", "CamClose"]:
		cam.global_position = (shrine.get_node("CinePoints/" + point_name) as Node3D).global_position
		cam.look_at(crystal.global_position, Vector3.UP)
		cam.make_current()
		await _frames(6)
		get_viewport().get_texture().get_image().save_png(dir.path_join("cine_%s.png" % point_name.to_lower()))
	cam.current = false
	if prev != null:
		prev.make_current()
	for h: Node in get_tree().get_nodes_in_group(&"hud"):
		(h as CanvasLayer).visible = true
	# Each tier at full speed: the flash moment and the reveal shot.
	var dbg := _main.get_node("DebugPanel") as DebugPanel
	for tier: CreatureData.Tier in GachaSystem.TIER_ORDER:
		var style := cine.get_style(tier)
		var tname: String = CreatureData.tier_name(tier).to_lower()
		dbg._on_preview_summon(tier)
		await _seconds(style.flash_at - 0.25)
		get_viewport().get_texture().get_image().save_png(dir.path_join("tier_%s_charge.png" % tname))
		await _seconds(0.35)
		get_viewport().get_texture().get_image().save_png(dir.path_join("tier_%s_flash.png" % tname))
		await _seconds(style.duration - style.flash_at - 0.3)
		get_viewport().get_texture().get_image().save_png(dir.path_join("tier_%s_reveal.png" % tname))
		while cine.is_playing():
			await _frames(1)
	# The shrine menu and the F1 panel (new checkbox and rows must fit a 720p window).
	var gacha := shrine.get_node("GachaUI") as GachaUI
	gacha.open()
	await _frames(4)
	get_viewport().get_texture().get_image().save_png(dir.path_join("shrine_menu.png"))
	gacha.close()
	dbg.open()
	await _frames(4)
	get_viewport().get_texture().get_image().save_png(dir.path_join("f1_panel.png"))
	dbg.close()
		# x10 highlight reel: one shot per highlight.
	var batch: Array[GachaSystem.PullResult] = [_fake_pull(CreatureDB.get_gacha_pool(CreatureData.Tier.COMMON)[0], false),
		_fake_pull(CreatureDB.get_gacha_pool(CreatureData.Tier.EPIC)[0], true),
		_fake_pull(CreatureDB.get_gacha_pool(CreatureData.Tier.LEGENDARY)[0], true)]
	cine.play(batch, 1.0)
	var first: float = cine.get_style(CreatureData.Tier.LEGENDARY).flash_at * SummonCinematic.X10_BUILDUP + SummonCinematic.HIGHLIGHT_LEAD
	await _seconds(first + 0.9)
	for i: int in cine.last_highlights.size():
		get_viewport().get_texture().get_image().save_png(dir.path_join("x10_highlight_%d.png" % i))
		await _seconds(SummonCinematic.HIGHLIGHT_TIME)
	while cine.is_playing():
		await _frames(1)


func _test_summon_cinematic() -> void:
	_fresh_game(100000)
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _frames(3)
	var shrine := main.get_node("Map/Town/GachaShrine") as GachaShrine
	var gacha := shrine.get_node("GachaUI") as GachaUI
	var cine := shrine.get_cinematic()
	var player := main.get_node("Player") as Node3D
	var rig_cam := player.find_child("Camera3D", true, false) as Camera3D
	rig_cam.make_current()
	_check(cine != null and gacha.cinematic == cine, "shrine owns a SummonCinematic wired into GachaUI")
	_check_cine_points(shrine, cine, player)
	await _summon_snapshots(main, shrine, cine)
	await _summon_bench(main, shrine, cine, player, rig_cam)
	await _test_summon_tiers(main, cine, rig_cam, player)
	await _test_summon_reveal(cine, rig_cam, player)
	await _test_summon_x10(cine, rig_cam, player)
	await _test_summon_reduced(cine, rig_cam, player)
	gacha.cinematic_speed = CINE_SPEED
	gacha.open()
	_check(cine.is_warmed_up(), "first shrine open warms up the cinematic effects")
	_check(cine._overlay.visible and cine._title.visible and cine._title.modulate.a < 0.02 and not cine._skip_button.visible
		and cine._title_name.text == SummonCinematic.WARM_GLYPHS, "warm-up draws the title card's glyphs invisibly")
	await _frames(4)
	_check(cine.lights_on() == 0 and cine.live_particles() == 0, "warm-up leaves no light or particle on")
	_check(not cine._overlay.visible and not cine._title.visible and cine._skip_button.visible and not cine.is_title_visible(),
		"warm-up hides the overlay again and puts the skip controls back")
	var locks_open: int = GameManager._input_locks

	# Full run.
	await _start_summon(gacha, 1)
	var hud := main.get_node("HUD") as CanvasLayer
	_check(cine.is_playing() and get_viewport().get_camera_3d() == cine.get_camera() and not player.visible
		and not hud.visible and not gacha.visible and GameManager._input_locks == locks_open + 1 and not gacha.can_close,
		"cinematic takes the camera, hides Player, HUD and GachaUI, holds one extra lock, blocks closing")
	await _wait_summon_done(gacha)
	_check(_cine_restored(cine, gacha, rig_cam, player, locks_open), "cinematic restores camera, Player, GachaUI and lock")
	_check(_rows_match(gacha) and gacha.can_close, "result rows show the summoned creature afterwards")

	# Esc mid-sequence skips only the cinematic (consumed before ModalUI sees it).
	await _start_summon(gacha, 1)
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.physical_keycode = KEY_ESCAPE
	esc.pressed = true
	get_viewport().push_input(esc)
	await _frames(1)
	_check(not cine.is_playing() and gacha.is_open, "Esc mid-sequence skips the cinematic but leaves the shrine open")
	await _wait_summon_done(gacha)
	_check(_cine_restored(cine, gacha, rig_cam, player, locks_open) and _rows_match(gacha), "after an Esc skip the rows still match")

	# A real x10 through the menu: rows for all 10, highlights for at most 3 Epic/Legendary results.
	await _start_summon(gacha, 10)
	var epics: int = gacha.last_results.filter(func(r: GachaSystem.PullResult) -> bool: return r.data.tier >= CreatureData.Tier.EPIC).size()
	_check(cine.is_playing() and cine.last_highlights.size() == mini(epics, SummonCinematic.MAX_HIGHLIGHTS),
		"x10 through the menu highlights %d of %d Epic+ results" % [cine.last_highlights.size(), epics])
	await _wait_summon_done(gacha)
	_check(gacha.last_results.size() == 10 and _rows_match(gacha) and _cine_restored(cine, gacha, rig_cam, player, locks_open),
		"x10 shows all 10 rows afterwards and restores everything")
	await _start_summon(gacha, 10)
	await _seconds(1.2 / CINE_SPEED)
	cine.skip()
	await _wait_summon_done(gacha)
	_check(_rows_match(gacha) and gacha.last_results.size() == 10 and _cine_restored(cine, gacha, rig_cam, player, locks_open),
		"skipping an x10 mid-reel jumps to all 10 rows")

	# "Skip cinematics" in the shrine menu: straight to the rows, only the reveal sound.
	gacha._skip_check.button_pressed = true
	_check(FxSettings.skips_summon_cinematics(), "shrine 'Skip cinematics' checkbox turns the setting on")
	AudioManager.recent_ids.clear()
	gacha._on_pull(1)
	await _frames(1)
	var tier_sound := StringName("reveal_" + CreatureData.tier_name(gacha.last_results[0].data.tier).to_lower())
	_check(not cine.is_playing() and get_viewport().get_camera_3d() == rig_cam and AudioManager.recent_ids.has(tier_sound),
		"with cinematics skipped there is no camera takeover, just %s" % tier_sound)
	await _wait_summon_done(gacha)
	_check(_rows_match(gacha) and GameManager._input_locks == locks_open, "skipped-cinematic summon shows its rows")
	FxSettings.load_settings()
	MapSettings.load_settings()
	var cfg := ConfigFile.new()
	cfg.load(TEST_SETTINGS)
	_check(FxSettings.skips_summon_cinematics() and bool(cfg.get_value("graphics", "skip_summon_cinematics", false)),
		"skip setting persists in settings.cfg")
	var dbg_panel := main.get_node("DebugPanel") as DebugPanel
	dbg_panel._on_opened()  # opening F1 syncs its checkboxes with the settings
	_check(dbg_panel._skip_cine_check.button_pressed, "F1 shows the skip setting as on")
	dbg_panel._skip_cine_check.button_pressed = false
	gacha._on_opened()
	_check(not FxSettings.skips_summon_cinematics() and not gacha._skip_check.button_pressed,
		"F1 'Skip summon cinematics' turns it off and the shrine checkbox follows")

	# Space, click and the Skip button skip too.
	var space := InputEventKey.new()
	space.keycode = KEY_SPACE
	space.pressed = true
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = Vector2(200, 200)
	for spec: Array in [["Space", space], ["click", click], ["Skip button", null]]:
		await _start_summon(gacha, 1)
		var was_playing: bool = cine.is_playing()
		if spec[1] == null:
			cine._skip_button.pressed.emit()
		else:
			get_viewport().push_input(spec[1] as InputEvent)
		await _frames(1)
		_check(was_playing and not cine.is_playing() and gacha.is_open, "%s skips the cinematic" % spec[0])
		await _wait_summon_done(gacha)
	_check(_cine_restored(cine, gacha, rig_cam, player, locks_open), "state restored after every kind of skip")

	# Watchdog: a timeline that never completes still ends, with the lock released.
	cine.test_stall = true
	await _start_summon(gacha, 1)
	_check(cine.is_playing(), "stalled cinematic is playing")
	await _seconds((cine.get_duration() + SummonCinematic.WATCHDOG_MARGIN) / CINE_SPEED + 0.3)
	cine.test_stall = false
	await _wait_summon_done(gacha)
	_check(_cine_restored(cine, gacha, rig_cam, player, locks_open) and _rows_match(gacha), "watchdog ends a stalled cinematic and restores everything")

	# The camera that was current gets freed mid-sequence: fall back to the Player's camera.
	var temp_cam := Camera3D.new()
	main.add_child(temp_cam)
	temp_cam.make_current()
	await _start_summon(gacha, 1)
	temp_cam.free()
	cine.skip()
	await _wait_summon_done(gacha)
	_check(get_viewport().get_camera_3d() == rig_cam and GameManager._input_locks == locks_open, "a freed previous camera falls back to the rig camera")

	gacha.close()
	_check(GameManager._input_locks == 0, "no input lock left after closing the shrine")

	# The shrine leaves the tree mid-sequence: the cinematic still pops its own lock.
	gacha.open()
	await _start_summon(gacha, 1)
	var locks_mid: int = GameManager._input_locks
	main.queue_free()
	await _frames(2)
	_check(GameManager._input_locks == locks_mid - 1, "freeing the shrine mid-sequence pops the cinematic's lock")
	GameManager._input_locks = 0  # the freed GachaUI never closed; reset its lock for the next tests
	GameManager.input_lock_changed.emit(false)


# --- Shop, inventory, economy -------------------------------------------------

const ITEM_TABLE: Dictionary = {  # id: [price, kind, power]
	"basic_orb": [8, ItemData.Kind.ORB, 1.0], "great_orb": [20, ItemData.Kind.ORB, 1.5],
	"ultra_orb": [45, ItemData.Kind.ORB, 2.2], "potion": [12, ItemData.Kind.HEAL, 40.0],
	"super_potion": [30, ItemData.Kind.HEAL, 120.0], "revive_herb": [40, ItemData.Kind.REVIVE, 0.5],
}


func _test_shop() -> void:
	seed(4242)
	# Item data.
	var items := CreatureDB.get_items().filter(func(i: ItemData) -> bool: return i.kind != ItemData.Kind.QUEST)
	var table_ok: bool = items.size() == ITEM_TABLE.size()
	for item: ItemData in items:
		var row: Array = ITEM_TABLE.get(String(item.id), [])
		table_ok = table_ok and row.size() == 3 and item.price == row[0] and item.kind == row[1] \
			and is_equal_approx(item.power, row[2]) and not item.description.is_empty()
	_check(table_ok, "six shop items with the planned prices, kinds and power")

	# New game kit; inventory basics.
	_fresh_game(1000)
	_check(GameManager.get_item_count(&"basic_orb") == 5 and GameManager.get_item_count(&"potion") == 2
		and GameManager.save_data.inventory.size() == 2, "new game starts with 5 Basic Orbs and 2 Potions")
	_check(GameManager.get_tokens() == 1000 and Economy.STARTING_TOKENS == 250 and GachaSystem.PULL_COST == 50,
		"pull costs 50 and new games start with 250 tokens")
	var changes: Array[int] = [0]
	var on_change := func() -> void: changes[0] += 1
	GameManager.inventory_changed.connect(on_change)
	GameManager.add_item(&"great_orb", 2)
	var used: bool = GameManager.use_item(&"great_orb") and GameManager.use_item(&"great_orb")
	_check(used and not GameManager.use_item(&"great_orb") and GameManager.get_item_count(&"great_orb") == 0
		and not GameManager.save_data.inventory.has("great_orb"), "use_item stops at 0 and never goes negative")
	_check(changes[0] == 3, "inventory_changed fires on add/use (%d)" % changes[0])
	GameManager.add_item(&"no_such_item", 3)
	_check(not GameManager.save_data.inventory.has("no_such_item"), "unknown items are ignored")
	GameManager.inventory_changed.disconnect(on_change)

	# Buying and selling.
	_fresh_game(100)
	_check(GameManager.buy_item(&"great_orb", 1) and GameManager.get_tokens() == 80 and GameManager.get_item_count(&"great_orb") == 1,
		"buy 1 Great Orb: -20 tokens")
	_check(GameManager.buy_item(&"basic_orb", 5) and GameManager.get_tokens() == 40 and GameManager.get_item_count(&"basic_orb") == 10,
		"buy 5 Basic Orbs: -40 tokens")
	_check(not GameManager.buy_item(&"ultra_orb", 1) and GameManager.get_tokens() == 40 and GameManager.get_item_count(&"ultra_orb") == 0,
		"can't buy what you can't afford")
	_check(GameManager.sell_item(&"great_orb") and GameManager.get_tokens() == 50, "selling pays 50% (Great Orb +10)")
	_check(not GameManager.sell_item(&"great_orb") and GameManager.get_tokens() == 50 and GameManager.get_item_count(&"great_orb") == 0,
		"can't sell below 0 owned")

	# Saves: inventory and visited zones persist; old saves get no starter kit.
	_fresh_game(0)
	GameManager.add_item(&"ultra_orb", 3)
	GameManager.visit_zone(&"whisperwood")
	GameManager.save_game()
	GameManager.new_game()
	GameManager.load_game()
	_check(GameManager.get_item_count(&"ultra_orb") == 3 and GameManager.get_item_count(&"basic_orb") == 5
		and GameManager.save_data.visited_zones == ["whisperwood"], "inventory and visited zones persist through save/load")
	_check(GameManager.visit_zone(&"whisperwood") == 0 and GameManager.get_tokens() == 50, "first-visit bonus is paid only once, even after reload")
	_check(GameManager.visit_zone(&"thornreach") == 100 and GameManager.visit_zone(&"goldmeadow_grass") == 25, "first-visit bonuses 25/50/100")
	GameManager.save_path = OLD_SAVE_FIXTURE
	GameManager.load_game()  # read only
	GameManager.save_path = TEST_SAVE
	_check(GameManager.save_data.inventory.is_empty() and GameManager.save_data.visited_zones.is_empty()
		and GameManager.save_data.tokens == 321, "old save loads with an empty inventory (no starter kit)")

	# Catching: orbs are consumed, tokens untouched, better orbs catch more.
	_fresh_game(500)
	var target := CreatureInstance.create(CreatureDB.get_creature(&"duskwolf"), 18)
	target.current_hp = target.get_max_hp() / 2
	var state := BattleState.new(GameManager.get_party(), target)
	var expect: float = clampf(target.data.catch_rate * (0.5 + 1.5 * (1.0 - target.get_hp_ratio())) * 1.5, 0.03, 0.95)
	_check(is_equal_approx(state.catch_chance(1.5), expect), "catch_chance(1.5) matches the formula (%.2f)" % expect)
	GameManager.add_item(&"great_orb", 1)
	var lines := state.player_throw_orb(&"great_orb")
	_check(GameManager.get_item_count(&"great_orb") == 0 and GameManager.get_tokens() == 500 and lines[0].contains("Great Orb"),
		"a throw uses one orb and no tokens")
	if state.phase == BattleState.Phase.PLAYER_INPUT:
		var hp_before: int = state.active.current_hp
		var refused := state.player_throw_orb(&"great_orb")
		_check(refused.size() == 1 and refused[0].contains("merchant") and state.active.current_hp == hp_before
			and state.phase == BattleState.Phase.PLAYER_INPUT, "no Great Orbs: refused with a shop hint, turn not used")
	var rates: Array[float] = []
	for orb_id: StringName in [&"basic_orb", &"great_orb", &"ultra_orb"]:
		var caught: int = 0
		for i: int in 300:
			_fresh_game(0)
			GameManager.add_item(orb_id, 1)
			var foe := CreatureInstance.create(CreatureDB.get_creature(&"duskwolf"), 18)
			foe.current_hp = foe.get_max_hp() / 2
			var st := BattleState.new(GameManager.get_party(), foe)
			st.player_throw_orb(orb_id)
			if st.phase == BattleState.Phase.CAUGHT:
				caught += 1
		rates.append(float(caught) / 300.0)
	print("      measured catch rate vs half-HP Duskwolf: Basic %.0f%%, Great %.0f%%, Ultra %.0f%%" % [rates[0] * 100, rates[1] * 100, rates[2] * 100])
	_check(rates[0] < rates[1] and rates[1] < rates[2], "Great and Ultra Orbs measurably catch more")

	# Items in battle.
	_fresh_game(0)
	GameManager.save_data.roster.clear()
	var lead := CreatureInstance.create(CreatureDB.get_creature(&"thornstag"), 30)
	var down := CreatureInstance.create(CreatureDB.get_creature(&"voltlynx"), 30)
	down.current_hp = 0
	GameManager.save_data.roster.append_array([lead, down])
	lead.current_hp = lead.get_max_hp() - 25
	GameManager.add_item(&"potion", 2)
	GameManager.add_item(&"revive_herb", 1)
	var wild := CreatureInstance.create(CreatureDB.get_creature(&"leafkit"), 2)
	state = BattleState.new(GameManager.get_party(), wild)
	var refuse_dead := state.player_use_item(&"potion", 1)
	_check(refuse_dead.size() == 1 and down.current_hp == 0 and GameManager.get_item_count(&"potion") == 4,
		"Potion can't be used on a fainted creature (turn and item kept)")
	var refuse_alive := state.player_use_item(&"revive_herb", 0)
	_check(refuse_alive.size() == 1 and GameManager.get_item_count(&"revive_herb") == 1, "Revive Herb only works on fainted creatures")
	lines = state.player_use_item(&"potion", 0)
	_check(lines[0] == "Potion: Thornstag recovered 25 HP!" and lead.current_hp <= lead.get_max_hp()
		and GameManager.get_item_count(&"potion") == 3, "Potion heals, capped at max HP")
	_check(lines.size() > 1 and lines[1].begins_with(wild.get_display_name() + " used "), "using an item costs the turn (the wild creature acts)")
	lines = state.player_use_item(&"revive_herb", 1)
	_check(down.current_hp == roundi(down.get_max_hp() * 0.5) and GameManager.get_item_count(&"revive_herb") == 0,
		"Revive Herb revives at 50%% HP (%d/%d)" % [down.current_hp, down.get_max_hp()])
	lead.current_hp = lead.get_max_hp()
	var potions_left: int = GameManager.get_item_count(&"potion")
	var full_lines := state.player_use_item(&"potion", 0)
	_check(state.phase == BattleState.Phase.PLAYER_INPUT and full_lines.size() == 1 and full_lines[0].contains("won't have any effect")
		and GameManager.get_item_count(&"potion") == potions_left, "Potion refused at full HP (item and turn kept)")

	# Economy numbers.
	var reward_ok: bool = true
	for i: int in 200:
		var foe := CreatureInstance.create(CreatureDB.get_creature(&"cinderfox"), 12)
		var r: int = Economy.win_reward(foe)
		var base: int = roundi(Economy.base_win_reward(CreatureData.Tier.RARE, 12))
		reward_ok = reward_ok and r >= base and r <= base + Economy.WIN_VARIANCE
	_check(reward_ok, "win reward stays within the formula range")
	var pace_ok: bool = true
	var pace: Array[String] = []
	for zone: WildZoneData in CreatureDB.get_zones():
		var bpp: float = Economy.battles_per_pull(zone)
		pace.append("%s %.1f" % [zone.id, bpp])
		pace_ok = pace_ok and bpp >= 3.0 and bpp <= 5.0
	_check(pace_ok, "casual player affords a pull every 3-5 battles (%s)" % ", ".join(pace))
	var report: String = Economy.report()
	_check(CreatureDB.get_zones().all(func(z: WildZoneData) -> bool: return report.contains(z.display_name.left(11)))
		and report.contains("Ultra Orb"), "economy report covers every zone and orb")

	# UI: merchant shop, HUD, battle menus, party Use item, debug buttons.
	_fresh_game(200)
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _frames(3)
	var merchant := main.get_node("Map/Town/Merchant") as Merchant
	var hud := main.get_node("HUD") as GameHUD
	var player := main.get_node("Player") as PlayerController
	_check(merchant != null and merchant.get_prompt() == "[E] Shop at the Merchant", "merchant stands in town")
	merchant.interact(player)
	await _frames(2)
	var shop := merchant.get_shop()
	_check(shop.is_open and GameManager.is_input_locked, "talking to the merchant opens the shop")
	var basic_row := shop._list.get_node("basic_orb")
	var ultra_row := shop._list.get_node("ultra_orb")
	(basic_row.get_node("Buy5") as Button).pressed.emit()
	await _frames(1)
	_check(GameManager.get_tokens() == 160 and GameManager.get_item_count(&"basic_orb") == 10
		and hud.get_items_text().begins_with("Orbs B 10 · G 0 · U 0"), "Buy 5 in the shop updates tokens and HUD counts")
	GameManager.save_data.tokens = 40
	GameManager.tokens_changed.emit(40)
	await _frames(1)
	ultra_row = shop._list.get_node("ultra_orb")
	_check((ultra_row.get_node("Buy1") as Button).disabled and not (shop._list.get_node("basic_orb/Buy1") as Button).disabled,
		"Buy buttons are disabled when unaffordable")
	shop.show_tab(ShopUI.Tab.SELL)
	await _frames(1)
	_check(shop._list.get_node_or_null("ultra_orb") == null and shop._list.get_node_or_null("potion") != null, "Sell tab lists only owned items")
	(shop._list.get_node("potion/Sell1") as Button).pressed.emit()
	await _frames(1)
	_check(GameManager.get_tokens() == 46 and GameManager.get_item_count(&"potion") == 1, "Sell 1 in the shop pays half price")
	shop.close()
	await _frames(1)

	# Battle menus: no orbs -> disabled + hint; Great Orb through the UI; Item heals.
	var battle := main.get_node("BattleUI") as BattleUI
	GameManager.clear_inventory()
	GameManager.request_wild_battle(CreatureInstance.create(CreatureDB.get_creature(&"leafkit"), 3))
	await _seconds(2.0)
	var orb_btn := battle._menu_box.find_child("OrbButton", true, false) as Button
	_check(orb_btn != null and orb_btn.disabled and battle._hint_label.text.contains("merchant"),
		"no orbs: Orb is disabled and the hint points to the merchant")
	battle._state.phase = BattleState.Phase.FLED
	battle._finish()
	await _frames(2)
	GameManager.add_item(&"great_orb", 1)
	GameManager.add_item(&"potion", 1)
	var hurt: CreatureInstance = GameManager.get_party()[0]
	hurt.level = 30
	hurt.heal_full()
	hurt.current_hp -= 30
	var easy := CreatureInstance.create(CreatureDB.get_creature(&"leafkit"), 3)
	easy.current_hp = 1
	GameManager.request_wild_battle(easy)
	await _seconds(2.0)
	_check(battle._hint_label.text.begins_with("Catch chance with Great Orb: ~"), "battle hint shows catch chance with the orb ('%s')" % battle._hint_label.text)
	(battle._menu_box.find_child("ItemButton", true, false) as Button).pressed.emit()
	await _frames(1)
	(battle._menu_box.find_child("potion", true, false) as Button).pressed.emit()
	await _frames(1)
	var target_btn := battle._menu_box.get_child(0).get_child(0) as Button
	var before_ui: int = hurt.current_hp
	var hp_at_heal: Array[int] = [-1]
	var spy := func() -> void:
		if hp_at_heal[0] == -1:
			hp_at_heal[0] = hurt.current_hp  # apply_item emits roster_changed right after healing
	GameManager.roster_changed.connect(spy)
	target_btn.pressed.emit()
	while battle._busy:
		await _seconds(0.2)
	GameManager.roster_changed.disconnect(spy)
	_check(GameManager.get_item_count(&"potion") == 0 and hp_at_heal[0] == mini(hurt.get_max_hp(), before_ui + 40),
		"Item menu: Potion heals the chosen creature (%d -> %d)" % [before_ui, hp_at_heal[0]])
	if battle._state.phase == BattleState.Phase.PLAYER_INPUT:
		(battle._menu_box.find_child("OrbButton", true, false) as Button).pressed.emit()
		await _frames(1)
		var great := battle._menu_box.find_child("great_orb", true, false) as Button
		var basic := battle._menu_box.find_child("basic_orb", true, false) as Button
		_check(great != null and not great.disabled and basic.disabled, "Orb submenu: owned orbs enabled, empty ones disabled")
		great.pressed.emit()
		while battle._busy:
			await _seconds(0.2)
		_check(GameManager.get_item_count(&"great_orb") == 0, "throwing through the UI uses the chosen Great Orb")
	if battle.is_open:
		battle._finish()
	await _frames(2)

	# Party screen: Use item outside battle.
	var party := main.get_node("PartyUI") as PartyUI
	GameManager.add_item(&"super_potion", 1)
	hurt.current_hp = 1
	party.open()
	await _frames(2)
	party._on_row_pressed(0)
	await _frames(2)
	var sp_btn := party._detail_box.find_child("super_potion", true, false) as Button
	_check(sp_btn != null and not sp_btn.disabled, "party details offer the Super Potion")
	sp_btn.pressed.emit()
	await _frames(2)
	_check(hurt.current_hp == mini(hurt.get_max_hp(), 121) and GameManager.get_item_count(&"super_potion") == 0,
		"party Use item heals outside battle")
	party.close()

	# Debug buttons.
	var dbg := main.get_node("DebugPanel") as DebugPanel
	dbg._on_add_items()
	_check(CreatureDB.get_items().all(func(it: ItemData) -> bool: return GameManager.get_item_count(it.id) >= 10 or it.kind == ItemData.Kind.QUEST),
		"debug: +10 of every item (no quest items)")
	dbg._on_clear_items()
	_check(GameManager.save_data.inventory.is_empty(), "debug: clear inventory")
	_check(dbg._on_print_economy().begins_with("ECONOMY REPORT"), "debug: print economy report")
	main.queue_free()
	await _frames(2)
	_check(GameManager._input_locks == 0, "no input lock left after shop tests")


# --- Wild zones -----------------------------------------------------------------

const ZONE_IDS: Array[StringName] = [&"goldmeadow_grass", &"thornreach", &"whisperwood"]


func _test_zones() -> void:
	seed(77)
	# Data.
	var zones := CreatureDB.get_zones()
	var ids: Array = zones.map(func(z: WildZoneData) -> StringName: return z.id)
	_check(ids == ZONE_IDS, "three wild zones load (%s)" % str(ids))
	var valid: bool = true
	var legendary: bool = false
	for zone: WildZoneData in zones:
		valid = valid and not zone.entries.is_empty() and not zone.display_name.is_empty()
		for entry: WildEntry in zone.entries:
			valid = valid and entry.species != null and entry.weight > 0.0 and entry.min_level >= 1 and entry.min_level <= entry.max_level
			legendary = legendary or entry.species.tier == CreatureData.Tier.LEGENDARY
	_check(valid, "every zone entry has a species, weight and a valid level range")
	_check(not legendary, "Legendaries stay gacha-only (none in any zone)")
	var gold := CreatureDB.get_zone(&"goldmeadow_grass")
	_check(gold.entries.all(func(e: WildEntry) -> bool: return e.species.tier == CreatureData.Tier.COMMON)
		and gold.level_range() == Vector2i(3, 7), "Goldmeadow Grass: Commons only, Lv 3-7")
	var wood := CreatureDB.get_zone(&"whisperwood")
	_check(wood.level_range() == Vector2i(8, 14) and is_equal_approx(wood.encounter_chance, 0.12), "Whisperwood: Lv 8-14, 12% chance")
	var thorn := CreatureDB.get_zone(&"thornreach")
	var epic_weight: float = 0.0
	for entry: WildEntry in thorn.entries:
		if entry.species.tier == CreatureData.Tier.EPIC:
			epic_weight += entry.weight
	_check(thorn.level_range() == Vector2i(12, 20) and absf(epic_weight / thorn.total_weight() - 0.02) < 0.001,
		"Thornreach: Lv 12-20, Epics %.1f%% of weight" % (100.0 * epic_weight / thorn.total_weight()))

	# 50 rolls per zone: only that zone's species, inside that species' level range.
	for zone: WildZoneData in zones:
		var allowed: Dictionary = {}
		for entry: WildEntry in zone.entries:
			allowed[entry.species.id] = Vector2i(entry.min_level, entry.max_level)
		var counts: Dictionary = {}
		var ok: bool = true
		for i: int in 50:
			var wild := CreatureDB.roll_zone_encounter(zone)
			var range_ok: bool = allowed.has(wild.data.id) and wild.level >= allowed[wild.data.id].x and wild.level <= allowed[wild.data.id].y
			ok = ok and range_ok
			counts[String(wild.data.id)] = int(counts.get(String(wild.data.id), 0)) + 1
		print("      %s: %s" % [zone.id, str(counts)])
		_check(ok, "50 %s encounters: own species at own levels" % zone.id)

	# Legacy patch (no zone_data) still uses the global pool and its own levels.
	var legacy := (load("res://scenes/world/tall_grass_zone.tscn") as PackedScene).instantiate() as TallGrassZone
	legacy.min_level = 30
	legacy.max_level = 31
	legacy.encounter_chance = 0.5
	add_child(legacy)
	var legacy_ok: bool = legacy.get_encounter_chance() == 0.5 and legacy.get_step_distance() == legacy.step_distance
	for i: int in 30:
		var wild := legacy.roll_wild()
		legacy_ok = legacy_ok and wild.level >= 30 and wild.level <= 31 and wild.data.wild_weight > 0.0
	_check(legacy_ok, "TallGrassZone without zone_data keeps the old pool, levels and chance")
	legacy.queue_free()

	# Generated world: cosmetic grass, signs and teleport points for every area.
	_fresh_game(1000)
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _frames(3)
	var patches: Array[Node] = get_tree().get_nodes_in_group(&"tall_grass")
	_check(patches.size() >= 5 * CreatureDB.get_areas(&"route1").size() and patches.all(func(n: Node) -> bool:
		var g := n as TallGrassZone
		return not g.encounters and not g.monitoring and not g.is_physics_processing()), "grass is only for looks: %d patches, no turn-based encounters" % patches.size())
	var signs_ok: bool = true
	for area: AreaData in CreatureDB.get_areas(&"route1"):
		var label := main.get_node_or_null("Map/WildZone/Sign_%s/Label" % area.id) as Label3D
		signs_ok = signs_ok and label != null and label.text.contains(area.level_text()) and label.text.contains(area.display_name)
	_check(signs_ok, "each area has a sign with its name and levels")
	var hud := main.get_node("HUD") as GameHUD
	var dbg := main.get_node("DebugPanel") as DebugPanel
	var player := main.get_node("Player") as PlayerController
	var toasts: Array[String] = []
	var record := func(msg: String) -> void: toasts.append(msg)
	GameManager.toast_requested.connect(record)
	await _seconds(0.3)
	_check(main.get_current_area() == "Goldmeadow Village" and hud.get_banner_subtitle() == "", "banner says Goldmeadow Village in town")

	# Walk the areas by teleporting into them, then back to town.
	var tour: Array = [[&"goldmeadow_grass", "Goldmeadow", "Lv 3-5"], [&"whisperwood", "Whisperwood", "Lv 8-10"],
		[&"thornreach", "Thornreach", "Lv 16-18"], [&"millbrook", "Millbrook", "Lv 5-7"], [&"whisperwood", "Whisperwood", "Lv 8-10"]]
	for stop: Array in tour:
		var c: Vector2 = CreatureDB.get_area(stop[0]).center
		player.teleport(Vector3(c.x, WorldTerrain.height_at(c.x, c.y) + 0.5, c.y))
		await _seconds(0.3)
		_check(hud.get_banner_text() == stop[1] and hud.get_banner_subtitle() == stop[2],
			"banner inside %s: '%s' / '%s'" % [stop[0], hud.get_banner_text(), hud.get_banner_subtitle()])
	var entered: Array = toasts.filter(func(m: String) -> bool: return m.begins_with("Entered "))
	_check(entered == ["Entered Goldmeadow: wild creatures Lv 3-5  (+25 tokens, first visit!)",
		"Entered Whisperwood: wild creatures Lv 8-10  (+50 tokens, first visit!)",
		"Entered Thornreach: wild creatures Lv 16-18  (+100 tokens, first visit!)",
		"Entered Millbrook: wild creatures Lv 5-7"],
		"first-entry toast once per area, bonus for the three old ones only (%d)" % entered.size())
	player.global_position = Vector3(60.0, 0.6, 0.0)  # on the path between areas
	await _seconds(0.5)
	_check(hud.get_banner_text() == "Whisperwood", "banner holds briefly outside an area (no flicker)")
	await _seconds(1.5)
	_check(hud.get_banner_text() == "Wilds" and hud.get_banner_subtitle() == "", "banner says Wilds between areas")
	_check(dbg.teleport("Town") and player.global_position.distance_to(Vector3(0, 0.5, 10)) < 0.6, "debug teleport to Town")
	await _seconds(0.3)
	_check(hud.get_banner_text() == "Goldmeadow Village", "walking back to town shows the village banner")

	# Debug: teleports, a forced mob, the old turn-based battle.
	var hubs: Dictionary = {}
	for npc: NpcData in CreatureDB.get_npcs(&"route1"):
		if npc.hub != "Village":
			hubs[npc.hub] = true
	var tp_ok: bool = DebugPanel.teleport_names().size() == 1 + CreatureDB.get_areas(&"route1").size() + hubs.size()
	for point: String in DebugPanel.teleport_names():
		tp_ok = tp_ok and dbg.teleport(point) and player.global_position.distance_to(main.get_node("Map/TeleportPoints/" + point).global_position) < 0.6
	_check(tp_ok, "every debug teleport point moves the player")
	dbg.teleport("Thornreach")
	await _seconds(0.3)
	var forced := dbg._on_force_nearest()
	var battle := main.get_node("BattleUI") as BattleUI
	await _frames(3)
	_check(forced != null and CreatureDB.get_area(&"thornreach").get_species().has(forced.data) and not battle.visible,
		"force encounter at Thornreach spawns a Thornreach mob (%s)" % (forced.data.display_name if forced else "none"))
	var old_mode := dbg._on_turn_based()
	await _frames(3)
	_check(old_mode != null and battle.visible, "the turn-based battle still opens from F1")
	if battle.visible:
		battle._finish()
	await _frames(2)
	var table: String = dbg._on_print_spawn_table()
	_check(table.split("\n").size() == CreatureDB.get_areas(&"route1").size(), "Print spawn table covers all areas")
	_check(Leveling.curve_report().contains("Whisperwood"), "XP curve report uses the zone tables")
	GameManager.toast_requested.disconnect(record)
	main.queue_free()
	await _frames(2)
	_check(GameManager._input_locks == 0, "no input lock left after zone tests")


# --- Levelling ----------------------------------------------------------------

const OLD_SAVE_FIXTURE: String = "res://tests/fixtures/pre_xp_save.tres"


## Catching an owned species at a higher level raises yours to it, keeping the +5% duplicate bonus.
func _test_catch_raises_level() -> void:
	GameManager.save_data.roster.clear()
	var mine := _make(&"leafkit", 5)
	mine.xp = 7
	mine.current_hp = 3
	GameManager.save_data.roster.append(mine)
	var lines: Array[String] = []
	var max_before: int = _make(&"leafkit", 5).get_max_hp()
	var result := BattleRewards.capture(_make(&"leafkit", 19), [] as Array[CreatureInstance], lines)
	var want := _make(&"leafkit", 19)
	want.duplicates = 1
	_check(result.caught == mine and mine.level == 19 and mine.duplicates == 1 and mine.xp == 7 and GameManager.get_roster().size() == 1
		and mine.get_max_hp() == want.get_max_hp() and mine.current_hp >= 3 + want.get_max_hp() - ceili(max_before * 1.05) and mine.current_hp < mine.get_max_hp(),
		"catching an owned species at a higher level raises yours and keeps the +5%% (Lv %d, HP %d/%d)" % [mine.level, mine.current_hp, mine.get_max_hp()])
	_check(result.raised_to == 19 and lines.has("Your Leafkit is now Lv 19, like the one you caught!") and result.level_ups.size() == 1
		and result.level_ups[0]["old_level"] == 5 and result.level_ups[0]["new_level"] == 19, "the catch message says the new level")
	lines.clear()
	result = BattleRewards.capture(_make(&"leafkit", 8), [] as Array[CreatureInstance], lines)
	_check(mine.level == 19 and mine.duplicates == 2 and result.raised_to == 0 and result.level_ups.is_empty()
		and not lines.any(func(l: String) -> bool: return l.contains("is now Lv")), "a lower-level catch only adds the duplicate bonus")
	mine.current_hp = 0
	BattleRewards.capture(_make(&"leafkit", 25), [] as Array[CreatureInstance], lines)
	_check(mine.level == 25 and mine.current_hp == 0, "a fainted creature is raised but stays fainted")
	GameManager.add_creature(mine.data, 40)
	_check(mine.level == 25 and mine.duplicates == 4, "a summon duplicate doesn't change the level")


func _make(id: StringName, level: int) -> CreatureInstance:
	return CreatureInstance.create(CreatureDB.get_creature(id), level)


## Keeps attacking until the battle ends (moves can miss). Returns all log lines.
func _fight_to_end(state: BattleState) -> Array[String]:
	var lines: Array[String] = []
	var guard: int = 0
	while not state.is_over() and guard < 60:
		guard += 1
		if state.phase == BattleState.Phase.FORCED_SWITCH:
			for i: int in state.party.size():
				if not state.party[i].is_fainted():
					lines.append_array(state.player_switch(i))
					break
		else:
			lines.append_array(state.player_use_move(0))
	return lines


func _test_leveling() -> void:
	seed(2024)
	# Curve and rewards.
	var increasing: bool = true
	for level: int in range(1, Leveling.MAX_LEVEL - 1):
		increasing = increasing and Leveling.xp_to_next(level + 1) > Leveling.xp_to_next(level)
	_check(increasing, "XP curve is strictly increasing")
	_check(Leveling.xp_to_next(5) >= 80 and Leveling.xp_to_next(5) <= 95, "Lv5 needs %d XP (target 80-95)" % Leveling.xp_to_next(5))
	_check(Leveling.xp_to_next(Leveling.MAX_LEVEL) == 0, "nothing to earn at max level")
	var wild8 := _make(&"leafkit", 8)
	var base8: float = Leveling.base_reward(wild8)
	var in_range: bool = true
	for i: int in 300:
		var r: int = Leveling.xp_reward(wild8)
		in_range = in_range and r >= floori(base8 * 0.9) and r <= ceili(base8 * 1.1)
	_check(in_range, "rewards stay within +/-10%% of %.1f" % base8)
	_check(Leveling.base_reward(_make(&"leafkit", 10)) < Leveling.base_reward(_make(&"cinderfox", 10))
		and Leveling.base_reward(_make(&"cinderfox", 10)) < Leveling.base_reward(_make(&"magmadrake", 10))
		and Leveling.base_reward(_make(&"magmadrake", 10)) < Leveling.base_reward(_make(&"aurelion", 10)),
		"rewards rise by tier at equal level")

	# Level falloff (WoW style): full XP down to XP_FULL_DIFF levels under, then less, a floor from XP_FLOOR_DIFF.
	var shares: Array[float] = []
	for diff: int in [3, 0, -1, -2, -3, -4, -5, -6, -10]:
		shares.append(CombatConfig.xp_level_share(20 + diff, 20))
	_check(shares.slice(0, 4).all(func(v: float) -> bool: return v == 1.0) and is_equal_approx(shares[4], 0.7) and is_equal_approx(shares[5], 0.4)
		and shares.slice(6).all(func(v: float) -> bool: return is_equal_approx(v, CombatConfig.XP_FLOOR_SHARE)),
		"XP falloff by level difference: +3..-2 full, -3 70%%, -4 40%%, -5 and lower %d%% (%s)" % [roundi(CombatConfig.XP_FLOOR_SHARE * 100.0), str(shares)])
	var falling := true
	for diff: int in range(-12, 6):
		falling = falling and CombatConfig.xp_level_share(20 + diff, 20) <= CombatConfig.xp_level_share(21 + diff, 20)
	_check(falling and CombatConfig.XP_FULL_DIFF > CombatConfig.XP_FLOOR_DIFF and CombatConfig.XP_FLOOR_SHARE > 0.0, "the falloff never rises as the wild creature gets lower, and never reaches 0")
	var low_wild := _make(&"leafkit", 10)
	var even := _make(&"emberpup", 11)
	var high := _make(&"emberpup", 15)
	var falloff_result := BattleRewards.Result.new()
	var falloff_lines: Array[String] = []
	var xp_even0: int = even.xp
	var xp_high0: int = high.xp
	BattleRewards.award_xp(low_wild, [even, high] as Array[CreatureInstance], 1.0, falloff_lines, falloff_result)
	_check(falloff_result.xp_each.size() == 2 and falloff_result.xp_each[0] == falloff_result.xp and falloff_result.xp_each[1] == maxi(1, roundi(falloff_result.xp * 0.1))
		and even.xp - xp_even0 == falloff_result.xp_each[0] and high.xp - xp_high0 == falloff_result.xp_each[1] and falloff_lines[1].ends_with("gained %d XP!" % falloff_result.xp_each[1]),
		"each participant gets XP for its own level: a Lv11 gets the full %d, a Lv15 the floor %d" % [falloff_result.xp, falloff_result.xp_each[1] if falloff_result.xp_each.size() > 1 else -1])

	# add_xp.
	var a := _make(&"emberpup", 5)
	a.current_hp = a.get_max_hp() - 5
	var hp_before: int = a.current_hp
	var max_before: int = a.get_max_hp()
	_check(a.add_xp(Leveling.xp_to_next(5) - 1) == 0 and a.level == 5, "one XP short of the threshold: no level")
	_check(a.add_xp(1) == 1 and a.level == 6 and a.xp == 0, "reaching the threshold gives exactly one level")
	_check(a.current_hp == hp_before + (a.get_max_hp() - max_before) and a.current_hp < a.get_max_hp(),
		"level-up adds the max-HP gain without a full heal")
	var b := _make(&"emberpup", 5)
	var gained: int = b.add_xp(Leveling.xp_to_next(5) + Leveling.xp_to_next(6) + Leveling.xp_to_next(7) + 3)
	_check(gained == 3 and b.level == 8 and b.xp == 3, "one big award gives several levels (+%d)" % gained)
	var c := _make(&"emberpup", 5)
	c.current_hp = 0
	c.add_xp(1000)
	_check(c.level > 5 and c.current_hp == 0, "a fainted creature levels but stays fainted")
	var d := _make(&"emberpup", Leveling.MAX_LEVEL)
	_check(d.add_xp(5000) == 0 and d.xp == 0 and d.level == Leveling.MAX_LEVEL, "max level: no XP, no level, no error")
	var e := _make(&"emberpup", Leveling.MAX_LEVEL - 1)
	_check(e.add_xp(999999) == 1 and e.level == Leveling.MAX_LEVEL and e.xp == 0, "reaching max level mid-award zeroes XP")

	# Battle awards: participants only, fainted participants included.
	_fresh_game(1000)
	GameManager.save_data.roster.clear()
	var starter := _make(&"emberpup", 30)
	var switched_in := _make(&"voltlynx", 30)
	var bench := _make(&"leafkit", 30)
	GameManager.save_data.roster.append_array([starter, switched_in, bench])
	var wild := _make(&"pebblepup", 2)
	var state := BattleState.new(GameManager.get_party(), wild)
	state.player_switch(1)
	starter.current_hp = 0  # fought, then fainted: still counts
	var xp_before: Array[int] = [starter.xp, switched_in.xp, bench.xp]
	var lines := _fight_to_end(state)
	_check(state.phase == BattleState.Phase.WON and state.xp_awarded > 0, "won the participant battle (%d XP each)" % state.xp_awarded)
	_check(starter.xp - xp_before[0] == state.xp_awarded and switched_in.xp - xp_before[1] == state.xp_awarded,
		"every participant gets the full reward, fainted or switched in")
	_check(bench.xp == xp_before[2], "a party member that never fought gets nothing")
	_check(lines.any(func(l: String) -> bool: return l.ends_with("gained %d XP!" % state.xp_awarded)), "log says who gained XP")

	# Multi-level in one battle, with log lines and level_ups.
	GameManager.save_data.roster.clear()
	var rookie := _make(&"emberpup", 1)
	var veteran := _make(&"voltlynx", 30)
	GameManager.save_data.roster.append_array([rookie, veteran])
	state = BattleState.new(GameManager.get_party(), _make(&"cinderfox", 10))
	state.player_switch(1)
	lines = _fight_to_end(state)
	_check(rookie.level >= 3, "a Lv1 participant jumps several levels in one battle (now Lv %d)" % rookie.level)
	_check(lines.any(func(l: String) -> bool: return l == "Emberpup grew to Lv %d!" % rookie.level), "log says it grew to its new level")
	_check(state.level_ups.size() >= 1 and state.level_ups[0]["old_level"] == 1 and state.level_ups[0]["new_level"] == rookie.level,
		"level_ups records old and new level")

	# Max-level participant: nothing awarded to it, no errors.
	GameManager.save_data.roster.clear()
	var champ := _make(&"aurelion", Leveling.MAX_LEVEL)
	GameManager.save_data.roster.append(champ)
	state = BattleState.new(GameManager.get_party(), _make(&"leafkit", 3))
	lines = _fight_to_end(state)
	_check(state.phase == BattleState.Phase.WON and champ.xp == 0 and state.level_ups.is_empty()
		and not lines.any(func(l: String) -> bool: return l.contains("XP")), "max-level participant: no XP lines, no level-ups")

	# Capture gives half; fleeing and losing give nothing.
	GameManager.save_data.roster.clear()
	var catcher := _make(&"voltlynx", 8)  # same level: no falloff
	GameManager.save_data.roster.append(catcher)
	var target := _make(&"splashling", 8)
	target.current_hp = 1
	state = BattleState.new(GameManager.get_party(), target)
	var guard: int = 0
	while state.phase == BattleState.Phase.PLAYER_INPUT and guard < 60:
		guard += 1
		state.player_throw_orb()
		target.current_hp = 1
	var base_catch: float = Leveling.base_reward(target) * Leveling.CAPTURE_SHARE
	_check(state.phase == BattleState.Phase.CAUGHT and catcher.xp == state.xp_awarded
		and state.xp_awarded >= floori(base_catch * 0.9) and state.xp_awarded <= ceili(base_catch * 1.1),
		"capture gives 50%% (%d XP vs full ~%.0f)" % [state.xp_awarded, Leveling.base_reward(target)])
	_test_catch_raises_level()
	var runner := _make(&"voltlynx", 30)
	GameManager.save_data.roster.clear()
	GameManager.save_data.roster.append(runner)
	state = BattleState.new(GameManager.get_party(), _make(&"leafkit", 3))
	guard = 0
	while state.phase != BattleState.Phase.FLED and guard < 60:
		guard += 1
		state.player_flee()
	_check(state.phase == BattleState.Phase.FLED and runner.xp == 0 and state.xp_awarded == 0, "fleeing gives no XP")
	var loser := _make(&"leafkit", 2)
	GameManager.save_data.roster.clear()
	GameManager.save_data.roster.append(loser)
	state = BattleState.new(GameManager.get_party(), _make(&"aurelion", 60))
	_fight_to_end(state)
	_check(state.phase == BattleState.Phase.LOST and loser.xp == 0 and state.xp_awarded == 0, "losing gives no XP")

	# Saves: an old save (no xp field) loads with xp 0; new xp persists.
	GameManager.save_path = OLD_SAVE_FIXTURE
	GameManager.load_game()  # read only: nothing here saves
	GameManager.save_path = TEST_SAVE
	var old := GameManager.save_data
	var levels: Array = old.roster.map(func(ci: CreatureInstance) -> int: return ci.level)
	_check(old.tokens == 321 and old.roster.size() == 4 and old.roster.all(func(ci: CreatureInstance) -> bool: return ci.xp == 0),
		"pre-levelling save loads, every creature at 0 XP")
	_check(levels == [5, 10, 15, 4] and old.roster[1].duplicates == 1 and old.roster[0].current_hp == 7 and old.roster[3].current_hp == 0,
		"old save keeps levels, duplicates and HP")
	var lead_old: CreatureInstance = old.roster[0]
	_check(lead_old.add_xp(Leveling.xp_to_next(5)) == 1, "a creature from an old save can level up")
	_fresh_game(0)
	GameManager.get_roster()[0].xp = 42
	GameManager.save_game()
	GameManager.new_game()
	GameManager.load_game()
	_check(GameManager.get_roster()[0].xp == 42, "XP persists through save and load")

	# UI: battle XP bar, party screen, debug buttons.
	_fresh_game(1000)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _frames(3)
	var battle := main.get_node("BattleUI") as BattleUI
	var lead: CreatureInstance = GameManager.get_roster()[0]
	lead.level = 20
	lead.xp = 10
	lead.heal_full()
	var foe := _make(&"leafkit", 8)
	foe.current_hp = 1
	GameManager.request_wild_battle(foe)
	await _seconds(2.0)
	_check(is_equal_approx(battle._player_xp_bar.max_value, float(Leveling.xp_to_next(20)))
		and is_equal_approx(battle._player_xp_bar.value, 10.0), "battle XP bar starts at the lead's XP")
	guard = 0
	while not battle._state.is_over() and guard < 30:
		guard += 1
		battle._on_move_pressed(0)
		while battle._busy:
			await _seconds(0.2)
	await _seconds(1.5)
	_check(battle._state.phase == BattleState.Phase.WON and is_equal_approx(battle._player_xp_bar.value, float(lead.xp))
		and lead.xp > 10, "battle XP bar animates to the new XP (%d)" % lead.xp)
	battle._finish()
	await _frames(2)
	var party := main.get_node("PartyUI") as PartyUI
	party.open()
	await _frames(2)
	var row_bar := (party._rows[0] as Node).find_child("XPBar", true, false) as ProgressBar
	_check(row_bar != null and is_equal_approx(row_bar.value, float(lead.xp)), "party rows show an XP bar")
	party._on_row_pressed(0)
	await _frames(2)
	var detail_text: String = ""
	for label: Node in party._detail_box.find_children("*", "Label", true, false):
		detail_text += (label as Label).text + "\n"
	_check(detail_text.contains("XP %d / %d to Lv %d" % [lead.xp, Leveling.xp_to_next(lead.level), lead.level + 1]), "party details show XP to next level")
	party.close()
	var dbg := main.get_node("DebugPanel") as DebugPanel
	_fresh_game(0)
	dbg._on_lead_xp()
	_check(GameManager.get_roster()[0].level == 8, "debug +500 XP takes a Lv5 lead to Lv 8 (got %d)" % GameManager.get_roster()[0].level)
	dbg._level_spin.value = 20
	dbg._on_set_lead_level()
	var set_lead: CreatureInstance = GameManager.get_roster()[0]
	_check(set_lead.level == 20 and set_lead.xp == 0 and set_lead.current_hp == set_lead.get_max_hp(), "debug Set lead level works")
	var report: String = dbg._on_print_curve()
	_check(report.split("\n").size() == 3 + Leveling.MAX_LEVEL, "Print XP curve lists levels 1-50")
	_check(GameManager._input_locks == 0, "no input lock left after levelling tests")
	main.queue_free()
	await _frames(2)


# --- Party management ---------------------------------------------------------

## A fresh game holding `count` different species (starter first).
func _game_with(count: int) -> void:
	_fresh_game(500)
	for data: CreatureData in CreatureDB.get_all_creatures():
		if GameManager.get_roster().size() >= count:
			break
		GameManager.add_creature(data, 5)


func _roster_ids() -> Array:
	return GameManager.get_roster().map(func(c: CreatureInstance) -> StringName: return c.data.id)


func _test_party() -> void:
	# GameManager helpers with 10 creatures.
	_game_with(10)
	var changes: Array[int] = [0]
	var counter := func() -> void: changes[0] += 1
	GameManager.roster_changed.connect(counter)
	var ids: Array = _roster_ids()
	_check(GameManager.get_party().size() == 6 and GameManager.get_storage().size() == 4, "10 creatures: party 6, storage 4")
	GameManager.swap_roster(0, 3)
	_check(_roster_ids()[0] == ids[3] and _roster_ids()[3] == ids[0], "swap_roster reorders the party")
	GameManager.swap_roster(1, 8)
	_check(GameManager.get_party()[1].data.id == ids[8] and GameManager.get_storage()[2].data.id == ids[1], "swap_roster swaps party and storage")
	var before: Array = _roster_ids()
	var changes_before: int = changes[0]
	GameManager.swap_roster(2, 2)
	GameManager.swap_roster(-1, 3)
	GameManager.swap_roster(0, 99)
	GameManager.move_roster_to_front(0)
	GameManager.move_roster_to_front(42)
	_check(_roster_ids() == before and changes[0] == changes_before, "out-of-range and a == b calls change nothing")
	GameManager.move_roster_to_front(9)
	_check(_roster_ids()[0] == before[9] and _roster_ids()[1] == before[0] and _roster_ids().size() == 10,
		"move_roster_to_front makes a storage creature lead")
	_check(changes[0] == changes_before + 1, "roster_changed fires once per change")
	GameManager.roster_changed.disconnect(counter)

	# Battle uses the new order; a fainted lead hands over to the next conscious creature.
	var wild := CreatureInstance.create(CreatureDB.get_creature(&"leafkit"), 3)
	var lead: CreatureInstance = GameManager.get_party()[0]
	_check(BattleState.new(GameManager.get_party(), wild).active == lead, "next battle starts with the new lead")
	lead.current_hp = 0
	_check(BattleState.new(GameManager.get_party(), wild).active == GameManager.get_party()[1], "fainted lead: the next conscious creature starts")
	GameManager.heal_all()

	# Order persists through save/load (test save path).
	var order: Array = _roster_ids()
	GameManager.save_game()
	GameManager.new_game()
	GameManager.load_game()
	_check(_roster_ids() == order, "party order persists after save and load")

	# PartyUI.
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _frames(3)
	var party := main.get_node("PartyUI") as PartyUI
	var p_key := InputEventAction.new()
	p_key.action = &"party"
	p_key.pressed = true
	party._unhandled_input(p_key)
	await _frames(2)
	_check(party.is_open and GameManager.is_input_locked, "P opens the party screen")
	_check(party._rows.size() == 10 and party._party_box.get_child_count() == 6, "party screen lists 6 party rows + 4 storage rows")
	order = _roster_ids()
	party._on_row_pressed(4)
	await _frames(1)
	var detail_head := party._detail_box.get_child(0) as Label
	_check(party._selected == 4 and detail_head.text.begins_with(GameManager.get_roster()[4].get_display_name()),
		"click selects a creature and shows its details")
	party._on_row_pressed(1)
	await _frames(2)
	_check(_roster_ids()[1] == order[4] and _roster_ids()[4] == order[1] and party._selected == -1, "clicking a second creature swaps them")
	party._on_row_pressed(7)
	party._on_row_pressed(7)
	await _frames(1)
	_check(party._selected == -1 and _roster_ids()[7] == order[7], "clicking the same creature twice deselects")
	order = _roster_ids()
	party._on_row_pressed(8)
	party._on_make_lead()
	await _frames(2)
	_check(_roster_ids()[0] == order[8], "Make Lead moves a storage creature to slot 1")
	order = _roster_ids()
	for i: int in PartyUI.SORT_MODES.size():
		party._cycle_sort()
		await _frames(1)
	_check(_roster_ids() == order and party._rows.size() == 10, "storage sorting doesn't change roster order")
	# All party fainted with a conscious creature in storage: allowed, but warned.
	for i: int in 6:
		GameManager.get_roster()[i].current_hp = 0
	party._on_row_pressed(0)
	party._on_row_pressed(1)
	await _frames(1)
	_check(party._status_label.text.begins_with("Warning"), "warns when nobody in the party can fight")
	GameManager.heal_all()
	var esc := InputEventAction.new()
	esc.action = &"ui_cancel"
	esc.pressed = true
	party._unhandled_input(esc)
	_check(not party.is_open and not GameManager.is_input_locked, "Esc closes the party screen and unlocks input")
	var slot_ui := main.get_node("Map/Town/Tavern/SlotMachine0/SlotMachineUI") as SlotMachineUI
	slot_ui.open()
	party._unhandled_input(p_key)
	_check(not party.is_open and GameManager._input_locks == 1, "P is ignored while another menu is open")
	slot_ui.close()
	var gacha := main.get_node("Map/Town/GachaShrine/GachaUI") as GachaUI
	gacha.open()
	gacha._open_party()
	await _frames(2)
	_check(party.is_open and not gacha.is_open and GameManager._input_locks == 1, "shrine's Manage Party opens the party screen (1 lock)")
	party.close()
	_check(GameManager._input_locks == 0, "lock count back to 0")

	# Edge cases: 1 creature and exactly 6.
	_fresh_game(0)
	party.open()
	await _frames(2)
	_check(party._rows.size() == 1 and party._party_box.get_child_count() == 6 and party._lead_button.disabled,
		"new game: 1 creature, 5 empty slots, nothing to lead")
	party._on_row_pressed(0)
	party._on_make_lead()
	await _frames(1)
	_check(GameManager.get_roster().size() == 1, "1 creature: Make Lead is a safe no-op")
	party.close()
	_game_with(6)
	party.open()
	await _frames(2)
	_check(party._rows.size() == 6 and GameManager.get_storage().is_empty(), "exactly 6: full party, empty storage")
	party.close()

	# Debug panel: Grant 8 adds 8 new rows.
	_fresh_game(0)
	var dbg := main.get_node("DebugPanel") as DebugPanel
	dbg._on_grant_eight()
	_check(GameManager.get_roster().size() == 9, "debug Grant 8 adds 8 new species")
	_check(GameManager._input_locks == 0, "no input lock left after party tests")
	main.queue_free()
	await _frames(2)


# --- Models (assets/asset_manifest.json) -------------------------------------

func _test_models() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _frames(3)
	var stats: Dictionary = {}
	for node: Node in main.find_children("*", "ModelSlot", true, false):
		var slot := node as ModelSlot
		var id := String(slot.asset_id)
		var entry: Variant = ModelSlot._get_entry(slot.asset_id)
		var path: String = entry if entry is String else (String((entry as Dictionary).get("path", "")) if entry is Dictionary else "")
		if path == "" or not ResourceLoader.exists(path):
			continue  # no model for this id: placeholder stays by design
		var st: Dictionary = stats.get(id, {"n": 0, "loaded": 0, "left": 0, "gap_lo": INF, "gap_hi": -INF, "off": 0.0})
		st.n += 1
		for ph_name: String in slot.placeholder_names:
			var ph := slot.get_parent().get_node_or_null(ph_name)
			if ph != null and not ph.is_queued_for_deletion():
				st.left += 1
		if slot.get_child_count() > 0:
			st.loaded += 1
			var box := _world_aabb(slot.get_child(0))
			# The player sits mid-air before physics runs; measure it relative to its own origin.
			var ground: float = slot.global_position.y if id == "player" else WorldTerrain.height_at(slot.global_position.x, slot.global_position.z)
			st.gap_lo = minf(st.gap_lo, box.position.y - ground)
			st.gap_hi = maxf(st.gap_hi, box.position.y - ground)
			var c := box.get_center()
			st.off = maxf(st.off, Vector2(c.x - slot.global_position.x, c.z - slot.global_position.z).length())
		stats[id] = st
	for id: String in stats:
		var st: Dictionary = stats[id]
		print("      %-13s x%-3d ground gap [%.2f, %.2f] m, max off-centre %.2f m" % [id, st.n, st.gap_lo, st.gap_hi, st.off])
		_check(st.loaded == st.n and st.left == 0, "model '%s' loaded in all %d slots, placeholders removed" % [id, st.n])
		# Banners hang 2.2 m up a pole; everything else must touch the ground (within 15 cm).
		var expect: float = 2.2 if id == "banner" else 0.0
		_check(absf(st.gap_lo - expect) < 0.15 and absf(st.gap_hi - expect) < 0.15, "model '%s' sits at the right height" % id)
	var player_slot := main.get_node("Player/ModelPivot/ModelSlot")
	if player_slot.get_child_count() > 0:
		var h: float = _world_aabb(player_slot.get_child(0)).size.y
		_check(h > 1.6 and h < 2.4, "player model height %.2f m fits the 1.8 m capsule" % h)
		var anim := main.get_node("Player").get("_anim") as AnimationPlayer
		_check(anim != null and anim.is_playing(), "player model animates (%s)" % (anim.current_animation if anim else "none"))
		await _frames(20)
		_check(_skins_bound(player_slot.get_child(0)), "player mesh is attached to its skeleton (no T-pose)")
		_check(_bones_posed(player_slot.get_child(0)), "player animation moves the bones away from the rest pose")
	var missing: Array[String] = []
	for data: CreatureData in CreatureDB.get_all_creatures():
		var inst: Node = data.model_scene.instantiate() if data.model_scene != null else null
		if inst == null:
			missing.append(String(data.id))
		else:
			inst.free()
	_check(missing.is_empty(), "every creature has a model_scene %s" % str(missing))
	var view := CreatureView.new()
	add_child(view)
	var bad: Array[String] = []
	for data: CreatureData in CreatureDB.get_all_creatures():
		view.show_creature(CreatureInstance.create(data, 5))
		var box := _world_aabb(view._model)
		# Unturned, scaled size: the 40-degree turn would inflate an axis-aligned world box.
		var fitted: Vector3 = CreatureModel.local_aabb(view._model).size * view._model.scale.x
		var tallest: float = maxf(fitted.y, maxf(fitted.x, fitted.z))
		if not view.has_model() or absf(box.position.y) > 0.02 or tallest > CreatureView.FIT_SIZE + 0.02 or tallest < 1.0:
			bad.append("%s(bottom %.2f, size %.2f)" % [data.id, box.position.y, tallest])
	_check(bad.is_empty(), "every creature model fits the battle stage %s" % str(bad))
	view.queue_free()
	main.queue_free()
	await _frames(2)


## Every skinned mesh under `root` points at a Skeleton3D (else it renders in its rest/T pose).
func _skins_bound(root: Node) -> bool:
	var any: bool = false
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.skin == null:
			continue
		any = true
		if not (mi.get_node_or_null(mi.skeleton) is Skeleton3D):
			return false
	return any


## The first Skeleton3D under `root` has bones posed away from their rest transforms.
func _bones_posed(root: Node) -> bool:
	var skel: Skeleton3D = null
	for node: Node in root.find_children("*", "Skeleton3D", true, false):
		skel = node as Skeleton3D
		break
	if skel == null:
		return false
	for b: int in skel.get_bone_count():
		if not skel.get_bone_pose(b).is_equal_approx(skel.get_bone_rest(b)):
			return true
	return false


func _world_aabb(n: Node) -> AABB:
	var acc := AABB()
	var has := false
	var nodes: Array[Node] = [n]
	nodes.append_array(n.find_children("*", "MeshInstance3D", true, false))
	for m: Node in nodes:
		var mi := m as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var b := mi.global_transform * mi.get_aabb()
		acc = acc.merge(b) if has else b
		has = true
	return acc


func _cleanup() -> void:
	if FileAccess.file_exists(TEST_SAVE):
		DirAccess.remove_absolute(TEST_SAVE)
	if FileAccess.file_exists(TEST_SETTINGS):
		DirAccess.remove_absolute(TEST_SETTINGS)
	var settings_now: String = FileAccess.get_file_as_string(REAL_SETTINGS) if FileAccess.file_exists(REAL_SETTINGS) else ""
	_check(settings_now == _real_settings_before, "real settings.cfg untouched")
	_check(_read_real_save() == _real_save_before, "real savegame.tres untouched")


func _read_real_save() -> String:
	if not FileAccess.file_exists(SaveData.SAVE_PATH):
		return ""
	return FileAccess.get_file_as_string(SaveData.SAVE_PATH)


# --- Onboarding -------------------------------------------------------------

const ALL_EVENTS: Array[StringName] = [
	&"moved", &"camera_orbited", &"shrine_opened", &"pull_done", &"area_entered", &"battle_started",
	&"battle_won", &"creature_caught", &"creature_fainted", &"level_up", &"shop_opened", &"slots_opened",
]


## Collects every error and warning the engine prints while it is added with OS.add_logger().
class WarningLog extends Logger:
	var lines: PackedStringArray = PackedStringArray()
	var _mutex := Mutex.new()

	func _log_error(function: String, _file: String, _line: int, code: String, rationale: String, _editor_notify: bool,
			_error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		_mutex.lock()
		lines.append("%s: %s %s" % [function, code, rationale])
		_mutex.unlock()

	func count() -> int:
		_mutex.lock()
		var n: int = lines.size()
		_mutex.unlock()
		return n


func _spawn_main() -> Node3D:
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _frames(4)
	return main


func _key_event(code: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = pressed
	Input.parse_input_event(ev)


func _tap_key(code: Key) -> void:
	_key_event(code, true)
	await _frames(2)
	_key_event(code, false)
	await _frames(1)


## Plays a UI battle to its end by attacking (switching when forced).
func _ui_fight(battle: BattleUI) -> void:
	var guard: int = 0
	while not battle._state.is_over() and guard < 60:
		guard += 1
		if battle._state.phase == BattleState.Phase.FORCED_SWITCH:
			for i: int in battle._state.party.size():
				if not battle._state.party[i].is_fainted():
					battle._on_switch_pressed(i)
					break
		else:
			battle._on_move_pressed(0)
		while battle._busy:
			await _seconds(0.1)


func _test_onboarding() -> void:
	var skip_cine_before: bool = FxSettings.skips_summon_cinematics()
	var reduced_before: bool = FxSettings.is_reduced()
	_test_tutorial_logic()
	await _test_onboarding_old_save()
	Onboarding.enabled = true
	await _test_onboarding_walkthrough()
	await _test_onboarding_cinematic_hold()
	await _test_start_menu()
	Onboarding.enabled = false
	StartMenu.show_on_boot = false
	StartMenu.reload_hook = Callable()
	FxSettings.set_skip_summon_cinematics(skip_cine_before)
	FxSettings.set_reduced(reduced_before)


func _test_tutorial_logic() -> void:
	var order: Array[StringName] = [&"moved", &"shrine_opened", &"pull_done", &"area_entered", &"battle_won", &"shop_opened"]
	var step: int = 0
	var in_order: bool = true
	for i: int in order.size():
		var next: int = TutorialSteps.advance(step, order[i])
		in_order = in_order and next == (i + 1 if i < TutorialSteps.LAST_STEP else SaveData.TUTORIAL_DONE)
		step = next
	_check(in_order and step == SaveData.TUTORIAL_DONE, "each goal event advances exactly one step, in order, to DONE")
	var ignored: bool = true
	for s: int in TutorialSteps.LAST_STEP + 1:
		var triggers: Array = TutorialSteps.STEPS[s]["triggers"]
		for ev: StringName in ALL_EVENTS:
			if not triggers.has(ev):
				ignored = ignored and TutorialSteps.advance(s, ev) == s
	_check(ignored, "every out-of-order event leaves every step unchanged")
	_check(TutorialSteps.advance(0, &"camera_orbited") == 0 and TutorialSteps.advance(0, &"moved") == 1,
		"step 0 completes on moved alone (camera_orbited is not a trigger)")
	_check(TutorialSteps.advance(4, &"creature_caught") == 5 and TutorialSteps.advance(4, &"battle_won") == 5, "win or catch completes step 4")
	_check(TutorialSteps.sanitize(-2) == SaveData.TUTORIAL_DONE and TutorialSteps.sanitize(42) == SaveData.TUTORIAL_DONE
		and TutorialSteps.sanitize(3) == 3 and TutorialSteps.sanitize(SaveData.TUTORIAL_DONE) == SaveData.TUTORIAL_DONE,
		"a corrupt tutorial step becomes DONE, valid steps are kept")
	_check(TutorialSteps.text(2, 120).contains(str(Economy.PULL_COST)) and TutorialSteps.text(2, 120).contains("120"),
		"summon goal text uses PULL_COST and the current tokens")
	GameManager.new_game()
	_check(GameManager.get_tutorial_step() == 0 and GameManager.save_data.tips_enabled and GameManager.is_tutorial_active(),
		"a new game starts the tutorial at step 0 with tips on")


func _test_onboarding_old_save() -> void:
	GameManager.save_path = OLD_SAVE_FIXTURE
	GameManager.load_game()  # read only
	GameManager.save_path = TEST_SAVE
	var save := GameManager.save_data
	_check(save.tutorial_step == SaveData.TUTORIAL_DONE and not save.tips_enabled and save.tips_seen.is_empty()
		and not save.tutorial_reward_paid, "old save without onboarding fields loads as DONE with tips off")
	Onboarding.enabled = true
	var main: Node3D = await _spawn_main()
	var ob := main.get_node("Onboarding") as Onboarding
	_check(not ob.tracker.visible and not ob.marker.visible, "old save: no tracker and no marker")
	GameManager.emit_event(&"battle_started", {"wild_level": 3})
	GameManager.emit_event(&"creature_fainted")
	await _frames(2)
	_check(ob.get_card_id() == "" and ob.shown_cards.is_empty(), "old save: no hint cards")
	main.queue_free()
	await _frames(2)
	Onboarding.enabled = false


func _test_onboarding_walkthrough() -> void:
	FxSettings.set_skip_summon_cinematics(true)
	GameManager.new_game()
	GameManager.save_game()
	var main: Node3D = await _spawn_main()
	var ob := main.get_node("Onboarding") as Onboarding
	var dbg := main.get_node("DebugPanel") as DebugPanel
	var player := main.get_node("Player") as PlayerController
	var shrine := main.get_node("Map/Town/GachaShrine") as GachaShrine
	var gacha := shrine.get_node("GachaUI") as GachaUI
	var merchant := main.get_node("Map/Town/Merchant") as Merchant
	var battle := main.get_node("BattleUI") as BattleUI
	var camp: SpawnCamp = (main.get_node("MobSpawner") as MobSpawner).nearest_camp(shrine.global_position, TutorialSteps.AREA_ID)

	# Five-minute budget: the marked route is short.
	var spawn := (main.get_node("Map/SpawnPoint") as Node3D).global_position
	var route: float = spawn.distance_to(shrine.global_position) + shrine.global_position.distance_to(camp.position) \
		+ camp.position.distance_to(merchant.global_position)
	_check(route / player.walk_speed < 60.0, "walking the tutorial route takes %.0f s (< 60 s)" % (route / player.walk_speed))

	# Step 0: one move completes it.
	_check(ob.get_step() == 0 and ob.tracker.visible and ob.tracker_title.text.contains("Look around")
		and ob.tracker_text.text.contains("right mouse") and not ob.marker.visible and GameManager.watch_moves,
		"new game: tracker shows goal 1 (with the camera hint), no marker")
	_check(ob.tracker.get_parent() == (main.get_node("HUD") as GameHUD).tracker_slot, "tracker sits under the HUD stats")
	Input.action_press(&"move_forward")
	await _frames(3)
	Input.action_release(&"move_forward")
	await _frames(1)
	_check(ob.get_step() == 1 and ob.chime_count == 1 and not GameManager.watch_moves, "moving completes goal 1 with a chime")
	_check(ob.marker.visible and ob.marker.get_target() == shrine and ob.marker.beam.visible and not ob.marker.ring.visible,
		"goal 2 marks the shrine with a beam")

	# Step 1 -> 2 -> 3: shrine, then a normal pull (cinematics skipped: presentation is immediate).
	shrine.interact(player)
	await _frames(2)
	_check(ob.get_step() == 2 and gacha.is_open, "opening the shrine completes goal 2")
	_check(ob.get_card_id() == "shrine_pity" and ob.card_text.text.contains(str(GachaSystem.PITY_LIMIT)),
		"first shrine visit explains the pity bar")
	_check(GameManager.get_tokens() == Economy.STARTING_TOKENS and not GameManager.save_data.tutorial_grant_paid,
		"a new player can afford the pull: no top-up")
	var pulls_before: int = GameManager.save_data.total_pulls
	var chimes: int = ob.chime_count
	gacha._on_pull(1)  # runs synchronously up to the reveal rows
	_check(ob.get_step() == 3 and ob.chime_count == chimes + 1 and ob.get_shown_step() == 3,
		"skip-cinematics: pull_done completes goal 3 and presents it the same frame")
	await _wait_summon_done(gacha)
	_check(GameManager.save_data.total_pulls == pulls_before + 1 and GameManager.get_tokens() == Economy.STARTING_TOKENS - Economy.PULL_COST,
		"the tutorial pull is a normal paid pull")
	gacha.close()
	await _frames(2)
	var marked := ob.marker.get_target()
	_check(marked == ob._camp_point and CreatureDB.area_at(marked.global_position).id == TutorialSteps.AREA_ID, "goal 4 marks the nearest Goldmeadow camp")

	# Distance label changes only per whole metre (player physics paused so it cannot drift).
	var out: Vector3 = (marked.global_position - Vector3(115.0, marked.global_position.y, -100.0)).normalized()  # away from the area
	ob._camp_check = 99.0  # nor the marker hop to a nearer camp
	player.set_physics_process(false)
	player.global_position = marked.global_position + out * 72.0
	player.velocity = Vector3.ZERO
	await _frames(3)
	var updates: int = ob.marker.updates
	player.global_position = marked.global_position + out * 72.3
	await _frames(3)
	var same: bool = ob.marker.updates == updates
	player.global_position = marked.global_position + out * 74.3
	await _frames(3)
	_check(same and ob.marker.updates == updates + 1 and ob.marker.label.text.ends_with("74 m") and ob.tracker_distance.text == "74 m",
		"distance label: unchanged after 0.3 m, updated once after 2 m")
	player.set_physics_process(true)
	ob._camp_check = 0.0

	# Step 3 -> 4: entering Goldmeadow.
	player.global_position = marked.global_position + Vector3(2.0, 0.6, 1.0)
	player.velocity = Vector3.ZERO
	await _seconds(0.3)
	_check(ob.get_step() == 4 and not ob.marker.visible, "entering Goldmeadow completes goal 4; the marker hides next to a camp with a mob")

	# Step 4 -> 5: a battle (first-battle hint card, placed clear of the battle menu).
	ob._card_queue.clear()
	ob.dismiss_card()
	var wild := _make(&"emberpup", 2)
	wild.current_hp = 1
	GameManager.request_wild_battle(wild)
	await _seconds(1.8)
	_check(ob.get_card_id() == "first_battle" and ob.card_text.text.contains("Weaken"), "first battle shows one hint card")
	_check(ob.card_button.focus_mode == Control.FOCUS_NONE, "'Got it' never takes keyboard focus")
	var menu_rect: Rect2 = (battle._menu_box.get_parent() as Control).get_global_rect()
	_check(not ob.card.get_global_rect().intersects(menu_rect), "hint card does not cover the battle menu")
	await _ui_fight(battle)
	_check(battle._state.phase == BattleState.Phase.WON and ob.get_step() == 5, "winning completes goal 5")
	battle._finish()
	await _frames(2)
	_check(ob.marker.get_target() == merchant, "goal 6 marks the merchant")

	# Step 5 -> DONE: the merchant. Reward exactly once.
	var tokens_before: int = GameManager.get_tokens()
	merchant.interact(player)
	await _frames(2)
	_check(ob.get_step() == SaveData.TUTORIAL_DONE and GameManager.get_tokens() == tokens_before + Economy.TUTORIAL_REWARD
		and GameManager.save_data.tutorial_reward_paid, "visiting the merchant finishes the tutorial and pays the reward")
	_check(not ob.tracker.visible and not ob.marker.visible and ob.chime_count == 6, "tracker and marker hide when done (6 chimes)")
	merchant.get_shop().close()
	ob.dismiss_card()
	await _frames(2)
	_check(ob.shown_cards.has("tutorial_done"), "a done card follows")

	# Replay: changes only the step; moved alone completes step 0 again; no second reward.
	var snap: Array = [GameManager.get_tokens(), _roster_ids(), GameManager.get_roster()[0].level,
		GameManager.get_roster()[0].xp, GameManager.save_data.inventory.duplicate()]
	GameManager.replay_tutorial()
	await _frames(1)
	_check(ob.get_step() == 0 and ob.tracker.visible and GameManager.watch_moves, "replay restarts at step 0 with the tracker")
	_check(snap == [GameManager.get_tokens(), _roster_ids(), GameManager.get_roster()[0].level,
		GameManager.get_roster()[0].xp, GameManager.save_data.inventory], "replay keeps tokens, roster, levels, XP and inventory")
	Input.action_press(&"move_right")
	await _frames(3)
	Input.action_release(&"move_right")
	await _frames(1)
	_check(ob.get_step() == 1, "after a replay, moving alone completes step 0 again")
	for ev: StringName in [&"shrine_opened", &"pull_done", &"area_entered", &"creature_caught", &"shop_opened"]:
		GameManager.emit_event(ev)
	_check(ob.get_step() == SaveData.TUTORIAL_DONE and GameManager.get_tokens() == snap[0], "completing a replay pays no second reward")

	# Skip: DONE at once, no reward.
	GameManager.replay_tutorial()
	ob.skip_tutorial()
	_check(ob.get_step() == SaveData.TUTORIAL_DONE and GameManager.get_tokens() == snap[0] and not ob.tracker.visible,
		"Skip tutorial sets DONE without a reward")

	# Step-2 safety net: top-up once per save, then the step is passed instead.
	GameManager.save_data.tokens = 0
	GameManager.save_data.tutorial_grant_paid = false
	dbg.skip_to_step(2)
	_check(ob.get_step() == 2 and GameManager.get_tokens() == Economy.PULL_COST and GameManager.save_data.tutorial_grant_paid,
		"short of tokens at goal 3: the shrine lends exactly enough for one pull")
	player.global_position = shrine.global_position + Vector3(0.0, 0.6, 6.0)  # out of any area
	player.velocity = Vector3.ZERO
	await _seconds(0.3)
	GameManager.save_data.tokens = 0
	GameManager.emit_event(&"shrine_opened")
	_check(ob.get_step() == 3 and GameManager.get_tokens() == 0, "top-up already used: goal 3 is passed, never stuck")

	# Step 3 while already standing in an area completes at once.
	player.global_position = camp.position + Vector3(-2.0, 0.8, 2.0)
	player.velocity = Vector3.ZERO
	await _seconds(0.3)
	dbg.skip_to_step(3)
	await _frames(1)
	_check(ob.get_step() == 4, "goal 4 completes at once when the player is already in an area")

	# Step 4 worst case: no orbs and no tokens. Winning alone advances, and wins are reachable.
	GameManager.clear_inventory()
	var wins: int = 0
	for i: int in 6:
		var starter := CreatureInstance.create(CreatureDB.get_creature(GameManager.STARTER_ID), 5)
		if CombatSim.duel(starter, CreatureInstance.create(camp.pick_species(), randi_range(camp.min_level, camp.max_level))).player_won:
			wins += 1
	_check(wins >= 1, "a Lv5 starter wins Goldmeadow real-time fights without orbs (%d/6)" % wins)
	for c: CreatureInstance in GameManager.get_roster():
		c.current_hp = 0
	var tokens_pre_heal: int = GameManager.get_tokens()  # simulated wins above paid out tokens
	gacha._on_heal()
	_check(GameManager.has_living_party_member() and GameManager.get_tokens() == tokens_pre_heal, "a fainted team heals for free at the shrine")

	# Missing marker target: marker hides, step stays, the event still completes it.
	merchant.remove_from_group(&"merchant")
	dbg.skip_to_step(5)
	await _frames(1)
	_check(ob.get_step() == 5 and not ob.marker.visible, "missing marker target hides the marker and keeps the step")
	GameManager.emit_event(&"shop_opened")
	_check(ob.get_step() == SaveData.TUTORIAL_DONE, "the step still completes on its event")
	merchant.add_to_group(&"merchant")

	# Reduced effects from F1 and from Settings: the marker reads FxSettings itself.
	dbg.skip_to_step(1)
	await _frames(1)
	FxSettings.set_reduced(false)
	dbg.open()  # panels re-read the store when they open
	dbg._fx_check.button_pressed = true
	dbg.close()
	await _frames(1)
	var ring_ok: bool = FxSettings.is_reduced() and ob.marker.ring.visible and not ob.marker.beam.visible
	var settings := main.get_node("SettingsPanel") as SettingsPanel
	settings.open()
	settings.reduced_check.button_pressed = false
	settings.close()
	await _frames(1)
	_check(ring_ok and ob.marker.beam.visible and not ob.marker.ring.visible, "marker swaps beam/ring when F1 or Settings toggles reduced effects")
	ob.skip_tutorial()
	main.queue_free()
	await _frames(2)


func _test_onboarding_cinematic_hold() -> void:
	FxSettings.set_skip_summon_cinematics(false)
	GameManager.new_game()
	GameManager.save_data.tokens = 1000
	GameManager.set_tutorial_step(2)
	GameManager.save_game()
	var main: Node3D = await _spawn_main()
	var ob := main.get_node("Onboarding") as Onboarding
	var shrine := main.get_node("Map/Town/GachaShrine") as GachaShrine
	var gacha := shrine.get_node("GachaUI") as GachaUI
	var cine := shrine.get_cinematic()
	gacha.cinematic_speed = 1.0
	gacha.open()
	await _frames(2)
	ob._card_queue.clear()
	ob.dismiss_card()
	GameManager.save_data.tips_seen.erase("first_level_up")
	# The pull's own tips (duplicate / rare) depend on the roll: mark them seen so only the test tip queues.
	GameManager.save_data.tips_seen["first_duplicate"] = true
	GameManager.save_data.tips_seen["first_rare_summon"] = true
	var locks: int = GameManager._input_locks
	var chimes: int = ob.chime_count
	await _start_summon(gacha, 1)
	var saved := ResourceLoader.load(TEST_SAVE, "", ResourceLoader.CACHE_MODE_IGNORE) as SaveData
	_check(cine.is_playing() and ob.get_step() == 3 and saved != null and saved.tutorial_step == 3,
		"pull_done advances and saves the step as soon as the pull commits")
	ob.show_tip("first_level_up")
	ob.show_tip("first_level_up")
	await _frames(3)
	_check(ob.chime_count == chimes and ob.get_shown_step() == 2 and ob.get_card_id() == "",
		"during the cinematic: no chime, tracker change or card")
	_key_event(KEY_ESCAPE, true)
	await _frames(1)
	_key_event(KEY_ESCAPE, false)
	var limit: int = Time.get_ticks_msec() + 5000
	while cine.is_playing() and Time.get_ticks_msec() < limit:
		await _frames(1)
	await _frames(2)
	_check(not cine.is_playing() and ob.chime_count == chimes + 1 and ob.get_shown_step() == 3,
		"Esc skips the cinematic; the held chime and tracker update play exactly once")
	_check(ob.get_card_id() == "first_level_up" and ob.shown_cards.count("first_level_up") == 1, "a tip raised mid-cinematic shows afterwards, once")
	await _wait_summon_done(gacha)
	_check(GameManager._input_locks == locks, "lock count back to the shrine's own after the cinematic")
	GameManager.save_game()
	GameManager.load_game()
	_check(GameManager.save_data.tips_seen.has("first_level_up"), "seen tips persist through save and reload")
	ob.dismiss_card()
	ob.show_tip("first_level_up")
	await _frames(2)
	_check(ob.get_card_id() == "", "a seen tip never shows again")
	gacha.close()
	ob.skip_tutorial()
	main.queue_free()
	await _frames(2)


func _test_start_menu() -> void:
	StartMenu.show_on_boot = true
	# No save: boot menu with Start and without Continue.
	if FileAccess.file_exists(TEST_SAVE):
		DirAccess.remove_absolute(TEST_SAVE)
	GameManager.load_game()
	# A warm-up that never ends: the menu waits for it, but only until the cap.
	CombatWarmup.done = false
	CombatWarmup.test_stall = true
	var main: Node3D = await _spawn_main()
	var menu := main.get_node("StartMenu") as StartMenu
	_check(menu.is_open and menu.preparing and menu.new_game_button.disabled and menu.new_game_button.text == "Preparing...",
		"the boot menu says Preparing... while the combat warm-up runs")
	var waited: int = Time.get_ticks_msec()
	while menu.preparing and Time.get_ticks_msec() - waited < 6000:
		await _frames(1)
	waited = Time.get_ticks_msec() - waited
	_check(not menu.preparing and not menu.new_game_button.disabled and waited <= 4200, "a stuck warm-up releases the menu at the 4 s cap (%d ms)" % waited)
	CombatWarmup.test_stall = false
	while not CombatWarmup.done:
		await _frames(1)
	_check(menu.is_open and menu.mode == StartMenu.Mode.BOOT and not menu.continue_button.visible
		and menu.new_game_button.text == "Start" and GameManager.is_input_locked and menu.title_label.text == StartMenu.GAME_TITLE,
		"no save: boot menu shows Start, no Continue, and locks input")
	await _tap_key(KEY_ESCAPE)
	_check(menu.is_open, "Esc does not dismiss the boot menu")
	var settings := main.get_node("SettingsPanel") as SettingsPanel
	var controls := main.get_node("ControlsPanel") as ControlsPanel
	menu.settings_button.pressed.emit()
	_check(settings.is_open and settings.volume_slider != null and settings.music_slider == null and GameManager._input_locks == 2,
		"Settings opens over the menu: one Volume slider, no Music slider without a track")
	await _tap_key(KEY_ESCAPE)
	_check(not settings.is_open and menu.is_open, "Esc closes Settings first")
	menu.controls_button.pressed.emit()
	_check(controls.is_open, "Controls opens from the menu")
	controls.close()
	menu.new_game_button.pressed.emit()
	await _frames(1)
	_check(not menu.is_open and GameManager._input_locks == 0 and GameManager.get_tutorial_step() == 0, "Start closes the menu; lock count 0")
	main.queue_free()
	await _frames(2)

	# With a save at step 3: Continue resumes the tracker at step 3.
	GameManager.set_tutorial_step(3)
	GameManager.save_game()
	GameManager.load_game()
	main = await _spawn_main()
	menu = main.get_node("StartMenu") as StartMenu
	var ob := main.get_node("Onboarding") as Onboarding
	_check(menu.is_open and menu.continue_button.visible and menu.new_game_button.text == "New Game", "with a save: Continue and New Game")
	menu.continue_button.pressed.emit()
	await _frames(2)
	var marked := ob.marker.get_target()
	_check(not menu.is_open and ob.get_step() == 3 and ob.tracker.visible and ob.tracker_title.text.contains("Head for Goldmeadow")
		and marked != null and CreatureDB.area_at(marked.global_position).id == TutorialSteps.AREA_ID, "Continue resumes the tracker at step 3")

	# Pause menu: Esc with nothing open; Cancel on New Game changes nothing.
	settings = main.get_node("SettingsPanel") as SettingsPanel
	controls = main.get_node("ControlsPanel") as ControlsPanel
	var dbg := main.get_node("DebugPanel") as DebugPanel
	var player := main.get_node("Player") as PlayerController
	var rig := player.get_node("CameraRig") as CameraRig
	rig.set_mouse_look(false)
	await _tap_key(KEY_ESCAPE)
	_check(menu.is_open and menu.mode == StartMenu.Mode.PAUSE and menu.resume_button.visible and not menu.continue_button.visible
		and menu.replay_button.visible, "Esc in game opens the pause menu with Resume and Replay tutorial")
	var save_text: String = FileAccess.get_file_as_string(TEST_SAVE)
	menu.new_game_button.pressed.emit()
	_check(menu.confirm_box.visible, "New Game asks for confirmation")
	menu.confirm_no.pressed.emit()
	_check(not menu.confirm_box.visible and FileAccess.get_file_as_string(TEST_SAVE) == save_text and ob.get_step() == 3,
		"Cancel leaves the save untouched")
	menu.resume_button.pressed.emit()
	_check(not menu.is_open and GameManager._input_locks == 0, "Resume closes the pause menu; lock count 0")
	rig.set_mouse_look(true)
	await _tap_key(KEY_ESCAPE)
	_check(not menu.is_open and not rig.is_mouse_look(), "Esc in mouse-look only frees the mouse")
	var wild := _make(&"emberpup", 3)
	GameManager.request_wild_battle(wild)
	await _frames(2)
	await _tap_key(KEY_ESCAPE)
	var battle := main.get_node("BattleUI") as BattleUI
	_check(battle.is_open and not menu.is_open, "Esc during a battle does not open the menu")
	while battle._busy:
		await _seconds(0.1)
	battle._finish()
	await _frames(2)

	# H: Controls in game, ignored while another modal is open.
	await _tap_key(KEY_H)
	var h_opens: bool = controls.is_open
	await _tap_key(KEY_H)
	_check(h_opens and not controls.is_open, "H opens and closes Controls in game")
	var merchant := main.get_node("Map/Town/Merchant") as Merchant
	merchant.interact(player)
	await _frames(1)
	await _tap_key(KEY_H)
	_check(merchant.get_shop().is_open and not controls.is_open, "H is ignored while the shop is open")
	merchant.get_shop().close()

	# Settings and F1 show the same values (one store).
	settings.open()
	settings.volume_slider.value = 40.0
	settings.close()
	dbg.open()
	var f1_slider := dbg._volume_sliders[&"SFX"] as HSlider
	var f1_sees: bool = is_equal_approx(f1_slider.value, 40.0)
	dbg._mute_check.button_pressed = true
	dbg.close()
	settings.open()
	_check(f1_sees and settings.mute_check.button_pressed and is_equal_approx(AudioManager.get_volume(&"SFX"), 0.4),
		"Settings and F1 read and write the same volume and mute")
	settings.mute_check.button_pressed = false
	settings.volume_slider.value = 80.0
	settings.close()
	_check(not AudioManager.is_muted(), "unmuted again")

	# New Game confirm: wipes, restarts the world, and the menu does not show again after the reload.
	var reloaded: Array[bool] = [false]
	StartMenu.reload_hook = func() -> void: reloaded[0] = true
	GameManager.add_tokens(777)
	await _tap_key(KEY_ESCAPE)
	menu.new_game_button.pressed.emit()
	menu.confirm_yes.pressed.emit()
	_check(reloaded[0] and GameManager.get_tutorial_step() == 0 and GameManager.get_tokens() == Economy.STARTING_TOKENS
		and GameManager.suppress_start_menu_once and not menu.is_open and GameManager._input_locks == 0,
		"New Game confirm wipes the save, starts at step 0 and reloads with the menu suppressed")
	main.queue_free()
	await _frames(2)
	main = await _spawn_main()
	menu = main.get_node("StartMenu") as StartMenu
	_check(not menu.is_open and not GameManager.suppress_start_menu_once and not GameManager.is_input_locked,
		"after the New Game reload the start menu stays closed")
	main.queue_free()
	await _frames(2)
	StartMenu.reload_hook = Callable()
	StartMenu.show_on_boot = false
	_check(GameManager._input_locks == 0, "lock count is 0 after every menu closed")


# --- World combat: math and timing --------------------------------------------

const GOLD_SPECIES: Array[StringName] = [&"emberpup", &"leafkit", &"pebblepup", &"sparkmouse", &"splashling"]


func _test_combat_core() -> void:
	# Parity: the real-time base is calc_damage() scaled, with the same random draw.
	var parity: bool = true
	for a: StringName in GOLD_SPECIES:
		for d: StringName in GOLD_SPECIES:
			var att := _make(a, 5)
			var def := _make(d, 5)
			for move: MoveData in BattleState.moves_of(att):
				seed(777)
				var turn: int = BattleState.calc_damage(att, def, move)
				seed(777)
				var real: float = CombatMath.scaled_base(att, def, move, 1.0)
				parity = parity and is_equal_approx(real, float(turn) * CombatConfig.HP_SCALE)
	_check(parity, "CombatMath base equals calc_damage x HP_SCALE for every Goldmeadow pair and move")

	# Hit and crit rates over a seeded sample.
	seed(4242)
	var att5 := _make(&"emberpup", 5)
	var def5 := _make(&"pebblepup", 5)
	var headbutt := CreatureDB.get_move(&"headbutt")
	var hits: int = 0
	var crits: int = 0
	var n: int = 4000
	for i: int in n:
		var h := CombatMath.roll(att5, def5, headbutt, 1.0)
		if h.hit:
			hits += 1
			if h.crit:
				crits += 1
	var hit_rate: float = float(hits) / float(n)
	var crit_rate: float = float(crits) / float(maxi(hits, 1))
	_check(absf(hit_rate - headbutt.accuracy) < 0.02, "hit rate %.3f matches accuracy %.2f" % [hit_rate, headbutt.accuracy])
	_check(absf(crit_rate - CombatConfig.CRIT_CHANCE) < 0.01, "crit rate %.3f is about 5%%" % crit_rate)
	seed(9)
	var normal_max: float = 0.0
	for i: int in 200:
		normal_max = maxf(normal_max, CombatMath.scaled_base(att5, def5, CombatMath.auto_move(), 1.0))
	_check(CombatMath.auto_move().power == CombatConfig.AUTO_POWER and CombatMath.auto_move().accuracy == 1.0
		and normal_max > 0.0, "auto-attack is a Normal power-%d swing that never misses" % CombatConfig.AUTO_POWER)

	# Derived ability stats.
	var derived := func(id: StringName) -> Array:
		var mv := CreatureDB.get_move(id)
		return [CombatMath.cooldown(mv), CombatMath.cast_time(mv), CombatMath.focus_cost(mv)]
	_check(derived.call(&"tackle") == [0.0, 0.0, 10.0] and derived.call(&"ember") == [4.5, 0.0, 11.25]
		and derived.call(&"headbutt") == [6.0, 0.0, 15.0] and derived.call(&"aqua_jet") == [6.5, 1.5, 16.25]
		and derived.call(&"inferno") == [9.0, 2.5, 22.5], "ability cooldown/cast/focus derive from power")
	var custom := MoveData.new()
	custom.power = 90
	custom.cooldown = 1.0
	custom.cast_time = 0.0
	custom.focus_cost = 5.0
	_check(CombatMath.cooldown(custom) == 1.0 and CombatMath.cast_time(custom) == 0.0 and CombatMath.focus_cost(custom) == 5.0
		and CombatMath.ability_range(custom, att5) == 3.5, "explicit MoveData fields override the derivation; range defaults to melee 3.5 m")
	_check(CombatMath.level_color(-6) != CombatMath.level_color(-3) and CombatMath.level_color(0) != CombatMath.level_color(4)
		and CombatMath.level_color(-3) != CombatMath.level_color(0), "level colours: gray / green / yellow / red")

	# Timing by stepping fake deltas.
	var unit := CombatUnit.create_owned(_make(&"emberpup", 5))
	var ember: int = 1
	_check(unit.moves.size() == 3 and unit.moves[2].id == &"burst" and unit.moves[ember].id == &"ember", "a Lv 5 creature's hotbar holds its first three kit abilities in order")
	_check(unit.can_use(ember) == CombatUnit.Use.OK and unit.begin(ember), "ember fires instantly")
	_check(unit.can_use(0) == CombatUnit.Use.GCD and is_equal_approx(unit.focus, CombatConfig.FOCUS_MAX - 11.25), "GCD blocks the next ability; focus spent")
	_step(unit, 1.4, true)
	var gcd_still: bool = unit.can_use(0) == CombatUnit.Use.GCD
	_step(unit, 0.2, true)
	_check(gcd_still and unit.can_use(0) == CombatUnit.Use.OK, "GCD lasts 1.5 s")
	_check(unit.can_use(ember) == CombatUnit.Use.COOLDOWN, "ember is on cooldown after the GCD")
	_step(unit, 2.8, true)  # 4.4 s since ember
	var cd_still: bool = unit.can_use(ember) == CombatUnit.Use.COOLDOWN
	_step(unit, 0.2, true)
	_check(cd_still and unit.can_use(ember) == CombatUnit.Use.OK, "ember's cooldown ends at 4.5 s")

	var caster := CombatUnit.create(_make(&"reefclaw", 8), CombatConfig.PLAYER_DAMAGE_SCALE)
	var jet: int = 1  # aqua_jet: power 65 -> 1.5 s cast
	var focus0: float = caster.focus
	_check(not caster.begin(jet) and caster.is_casting() and caster.focus == focus0, "a 1.5 s cast starts; focus is spent only when it lands")
	var landed: int = -1
	var t: float = 0.0
	while landed < 0 and t < 3.0:
		t += 0.1
		landed = caster.tick(0.1, true)
	_check(landed == jet and absf(t - 1.5) < 0.11 and is_equal_approx(caster.focus, minf(100.0, focus0 + 5.0 * t) - 16.25),
		"the cast completes at 1.5 s and then spends its focus (%.1f s)" % t)
	_step(caster, 7.0, true)
	caster.begin(jet)
	_step(caster, 0.5, true)
	var focus_mid: float = caster.focus
	caster.cancel_cast()
	_check(not caster.is_casting() and caster.can_use(jet) != CombatUnit.Use.COOLDOWN and caster.focus == focus_mid,
		"a cancelled cast costs no focus and starts no cooldown")
	caster.focus = 0.0
	_step(caster, 1.0, false)
	var out_regen: float = caster.focus
	_step(caster, 1.0, true)
	_check(is_equal_approx(out_regen, 10.0) and is_equal_approx(caster.focus, 15.0), "focus regen: 10/s out of combat, 5/s in combat")
	_check(caster.take_swing() and not caster.take_swing(), "auto-attack swing is ready, then waits")
	_step(caster, 1.9, true)
	var swing_wait: bool = not caster.take_swing()
	_step(caster, 0.2, true)
	_check(swing_wait and caster.take_swing(), "auto-attack swings every 2 s")

	# HP: regen accumulates in scaled units, write-back, level-up refresh.
	var hurt := CombatUnit.create(_make(&"emberpup", 5), CombatConfig.PLAYER_DAMAGE_SCALE)
	hurt.take_damage(hurt.max_hp * 0.5)
	var hp0: float = hurt.hp
	for i: int in 60:
		hurt.heal(hurt.max_hp * CombatConfig.HP_REGEN_PER_SEC / 60.0)  # 1 s of regen in 60 frames
	_check(is_equal_approx(hurt.hp - hp0, hurt.max_hp * CombatConfig.HP_REGEN_PER_SEC),
		"HP regen accumulates exactly in scaled units (%.2f per second)" % (hurt.hp - hp0))
	_check(hurt.inst.current_hp == ceili(hurt.hp / CombatConfig.HP_SCALE), "combat HP writes back to the saved creature (ceil)")
	var max0: float = hurt.max_hp
	var hp_before: float = hurt.hp
	var gained: int = hurt.inst.add_xp(Leveling.xp_to_next(hurt.inst.level))
	hurt.refresh_max_hp()
	_check(gained == 1 and hurt.max_hp > max0 and is_equal_approx(hurt.hp, hp_before + (hurt.max_hp - max0))
		and is_equal_approx(hurt.max_hp, float(hurt.inst.get_max_hp()) * CombatConfig.HP_SCALE),
		"a mid-fight level-up refreshes scaled max HP and adds the gain")
	hurt.take_damage(1e9)
	_check(hurt.is_dead() and hurt.inst.current_hp == 0 and hurt.inst.is_fainted(), "a dead unit leaves its creature fainted")

	# Time-to-kill bands for same-level fights (90% facing uptime), and a seeded win.
	seed(2024)
	var times: Array[float] = []
	var losses: Array[float] = []
	var wins: int = 0
	for d: StringName in GOLD_SPECIES:
		for i: int in 60:
			var o := CombatSim.duel(_make(&"emberpup", 5), _make(d, 5), CombatConfig.MOB_DAMAGE_SCALE, 0.1, 120.0, 0.9)
			if o.player_won:
				wins += 1
				times.append(o.seconds)
				losses.append(o.hp_lost / o.seconds * 10.0)
	times.sort()
	losses.sort()
	var med_t: float = times[times.size() / 2] if not times.is_empty() else 0.0
	var med_l: float = losses[losses.size() / 2] if not losses.is_empty() else 0.0
	if not times.is_empty():
		print("  TTK at 90%% facing: median %.1f s, p10 %.1f s, p90 %.1f s; damage taken median %.0f%% per 10 s" % [
			med_t, times[times.size() / 10], times[times.size() * 9 / 10], med_l * 100.0])
	_check(med_t >= 12.0 and med_t <= 20.0, "same-level median time to kill at 90%% facing %.1f s (12-20)" % med_t)
	_check(med_l >= 0.15 and med_l <= 0.25, "same-level median damage taken %.0f%% of max HP per 10 s (15-25%%)" % (med_l * 100.0))
	_check(wins >= 1, "a Lv5 starter wins seeded real-time fights (%d/300)" % wins)
	_test_party_rules()
	_test_companion_ai()
	_report_party_sim()


func _owned(id: StringName, level: int, slot: int = 0) -> CombatUnit:
	var u := CombatUnit.create_owned(_make(id, level))
	u.slot = slot
	return u


## Threat switching and Taunt, role multipliers, Guard, Burst, Heal, Renew and the weakest-ally pick.
func _test_party_rules() -> void:
	var t := ThreatTable.new()
	var all: int = 0b111
	_check(t.pick(1, all) == 1 and t.pick(-1, all) == -1, "no threat: a mob keeps its target")
	t.add(0, 100.0)
	t.add(1, 109.0)
	var stays: bool = t.pick(0, all) == 0
	t.add(1, 2.0)
	_check(stays and t.pick(0, all) == 1 and t.pick(1, all) == 1, "a mob switches only above 110% of its target's threat")
	t.add(0, 15.0)  # 115 vs 111: ahead, but not by 10%
	_check(t.pick(1, all) == 1, "being slightly ahead is not enough to take it back")
	t.taunt(2, 4.0, 50.0)
	_check(t.pick(1, all) == 2 and is_equal_approx(t.values[2], 115.0 * 1.1 + 50.0), "Taunt: top threat plus 10% and a bonus, target forced")
	t.add(0, 1000.0)
	t.tick(3.9)
	var held: bool = t.pick(2, all) == 2
	t.tick(0.2)
	_check(held and t.pick(2, all) == 0, "Taunt holds for 4 s against any threat, then threat decides")
	t.taunt(2, 4.0, 0.0)
	_check(t.pick(2, 0b011) == 0, "a fainted taunter can't be a target")
	t.drop(0)
	_check(t.values[0] == 0.0 and t.pick(0, 0b110) == 2, "a fainted target: the next highest living creature is picked")
	t.reset()
	_check(t.top() == 0.0 and t.forced == -1, "reset clears threat and Taunt")

	var tank := _owned(&"pebblepup", 5, 0)
	var healer := _owned(&"leafkit", 5, 1)
	var dmg := _owned(&"emberpup", 5, 2)
	var mob := CombatUnit.create(_make(&"pebblepup", 5), CombatConfig.MOB_DAMAGE_SCALE, 2)
	_check(is_equal_approx(tank.max_hp, float(tank.inst.get_max_hp()) * CombatConfig.HP_SCALE * tank.role.hp_mult)
		and mob.role == null and is_equal_approx(mob.max_hp, float(mob.inst.get_max_hp()) * CombatConfig.HP_SCALE),
		"the role's HP multiplier applies to owned creatures only")
	var normal_max: int = tank.inst.get_max_hp()
	tank.take_damage(tank.max_hp * 0.5)
	var saved: int = tank.inst.current_hp
	tank.sync_from_instance()
	_check(saved == ceili(normal_max * 0.5) and absf(tank.hp_ratio() - 0.5) < 1.0 / normal_max + 0.001,
		"HP is saved as a share of the normal maximum (%d of %d)" % [saved, normal_max])
	tank.heal_full()
	_check(tank.inst.current_hp == normal_max, "full combat HP saves as full HP")

	var sum := func(a: CombatUnit, d: CombatUnit) -> float:
		seed(31)
		var total: float = 0.0
		for i: int in 400:
			total += CombatRules.roll_damage(a, d, CombatMath.auto_move()).amount
		return total
	var plain: float = sum.call(mob, tank)
	tank.guard.start(0.3, 6.0)
	var guarded: float = sum.call(mob, tank)
	_check(absf(guarded / plain - 0.7) < 0.03, "Guard cuts damage taken by 30%% (x%.2f)" % (guarded / plain))
	for i: int in 61:
		tank.tick(0.1, true)
	_check(not tank.guard.is_active() and is_equal_approx(sum.call(mob, tank), plain), "Guard ends after 6 s")
	var base: float = sum.call(dmg, mob)
	dmg.burst.start(0.3, 8.0)
	_check(absf(sum.call(dmg, mob) / base - 1.3) < 0.03, "Burst adds 30% damage")

	var heal := CreatureDB.get_move(&"heal")
	var renew := CreatureDB.get_move(&"renew")
	dmg.hp = dmg.max_hp * 0.2
	var want: float = healer.max_hp * heal.magnitude * healer.role.heal_mult
	_check(is_equal_approx(CombatRules.apply_friendly(healer, dmg, heal), want) and is_equal_approx(dmg.hp, dmg.max_hp * 0.2 + want),
		"Heal restores its share of the healer's max HP")
	dmg.hp = dmg.max_hp - 1.0
	_check(is_equal_approx(CombatRules.apply_friendly(healer, dmg, heal), 1.0), "only HP actually restored counts (no overheal threat)")
	dmg.hp = dmg.max_hp * 0.1
	var effect: StatusEffect = dmg.renew
	CombatRules.apply_friendly(healer, dmg, renew)
	var ticks: int = 0
	var restored: float = 0.0
	for i: int in 100:
		dmg.tick(0.1, true)
		ticks += 1 if dmg.renewed > 0.0 else 0
		restored += dmg.renewed
	_check(ticks == 3 and is_equal_approx(restored, CombatRules.heal_amount(healer, renew)) and not dmg.renew.is_active(),
		"Renew ticks 3 times in 9 s for its full amount")
	CombatRules.apply_friendly(healer, dmg, renew)
	dmg.tick(1.0, true)
	CombatRules.apply_friendly(healer, dmg, renew)
	_check(dmg.renew == effect and is_equal_approx(dmg.renew.left, 9.0), "recasting refreshes the same effect object (no stacking, no allocation)")
	dmg.take_damage(1e9)
	_check(not dmg.renew.is_active() and CombatRules.apply_friendly(healer, dmg, heal) == 0.0 and dmg.is_dead(), "fainting ends effects; heals don't revive")
	healer.hp = healer.max_hp * 0.5
	tank.hp = tank.max_hp * 0.4
	var trio: Array[CombatUnit] = [tank, healer, dmg]
	_check(CombatRules.weakest(trio) == tank, "smart heal: the living ally with the smallest share of HP")
	_check(is_equal_approx(CombatRules.heal_threat(healer, 100.0, 2), 15.0) and is_equal_approx(CombatRules.damage_threat(tank, 10.0, CombatMath.auto_move()), 10.0 * tank.role.threat_mult),
		"threat: healing 0.3 per HP split over the mobs; damage times the role's multiplier")

	var pup := _owned(&"emberpup", 5)
	pup.begin(1)
	var cd: float = pup.cooldowns[1]
	pup.inst.level = 6
	var added := pup.refresh_abilities()
	_check(added.size() == 1 and added[0].id == &"flame_burst" and pup.moves.size() == 4 and pup.cooldowns[1] == cd,
		"a level-up appends the new ability and keeps running cooldowns")


func _test_companion_ai() -> void:
	var ai := CompanionAI.new()
	var tank := _owned(&"pebblepup", 15, 0)
	var healer := _owned(&"leafkit", 15, 1)
	var dmg := _owned(&"emberpup", 15, 2)
	var trio: Array[CombatUnit] = [tank, healer, dmg]
	var id_of := func(u: CombatUnit, i: int) -> StringName: return u.moves[i].id if i >= 0 else &""
	_check(id_of.call(tank, ai.decide(tank, trio, true, true)) == &"taunt" and ai.at_loose_mob, "tank AI taunts a mob that attacks an ally")
	_check(id_of.call(tank, ai.decide(tank, trio, true, false)) == &"headbutt", "tank AI otherwise uses its strongest attack")
	tank.hp = tank.max_hp * 0.5
	_check(id_of.call(tank, ai.decide(tank, trio, true, false)) == &"guard" and ai.ally == tank, "tank AI guards below 60% HP")
	_check(id_of.call(healer, ai.decide(healer, trio, true, false)) == &"heal" and ai.ally == tank, "healer AI heals the weakest ally below 70%")
	tank.hp = tank.max_hp * 0.8
	_check(id_of.call(healer, ai.decide(healer, trio, true, false)) == &"renew" and ai.ally == tank, "healer AI keeps Renew on a lightly hurt ally")
	tank.renew.start(1.0, 9.0, 3.0)
	_check(id_of.call(healer, ai.decide(healer, trio, true, false)) == &"vine_whip", "healer AI attacks when nobody needs it")
	healer.focus = 45.0
	_check(ai.decide(healer, trio, true, false) == -1, "healer AI saves Focus for heals")
	var burst: int = ai.decide(dmg, trio, true, false)
	_check(id_of.call(dmg, burst) == &"burst", "damage AI opens with Burst")
	dmg.begin(burst)
	_check(ai.decide(dmg, trio, true, false) == -1, "the AI waits for the GCD like a player")
	_step(dmg, 1.6, true)
	_check(id_of.call(dmg, ai.decide(dmg, trio, true, false)) == &"flame_burst" and ai.decide(dmg, trio, false, false) == -1,
		"damage AI uses its strongest ready attack, and nothing without a target")


## Prints the multi-unit numbers the balance stage tunes towards, and checks that each role can fight alone.
func _report_party_sim() -> void:
	var species: Array[CreatureData] = []
	for id: StringName in GOLD_SPECIES:
		species.append(CreatureDB.get_creature(id))
	seed(77)
	var line := func(label: String, ids: Array[StringName], level: int, count: int, runs: int) -> Dictionary:
		var team: Array[CreatureInstance] = []
		for id: StringName in ids:
			team.append(_make(id, level))
		var r := CombatSim.report(team, species, level, count, runs)
		print("  SIM Lv%-2d %-24s vs %d: win %3.0f%%  median %5.1f s  p90 %5.1f s  HP left %3.0f%%  fainted %.1f" % [
			level, label, count, r["wins"] * 100.0, r["seconds"], r["p90"], r["hp_left"] * 100.0, r["fainted"]])
		return r
	# Solo bands: every species in its role against one same-level mob, as in the open world.
	var bands: Dictionary = {CreatureData.Role.DAMAGE: Vector2(12.0, 20.0), CreatureData.Role.TANK: Vector2(18.0, 26.0), CreatureData.Role.HEALER: Vector2(18.0, 28.0)}
	var lost: Dictionary = {}
	var reef: Array[float] = []
	for role: CreatureData.Role in [CreatureData.Role.DAMAGE, CreatureData.Role.TANK, CreatureData.Role.HEALER]:
		var times: Array[float] = []
		var hp_lost: float = 0.0
		var wins: float = 0.0
		var n: int = 0
		for data: CreatureData in CreatureDB.get_all_creatures():
			if data.role != role:
				continue
			for level: int in [5, 10, 15]:
				var r := CombatSim.report([CreatureInstance.create(data, level)] as Array[CreatureInstance], _same_tier(data.tier), level, 1, 50)
				print("  SOLO %-12s Lv%-2d win %3.0f%%  median %5.1f s  p90 %5.1f s  HP lost %3.0f%%" % [data.display_name, level, r["wins"] * 100.0, r["seconds"], r["p90"], (1.0 - r["hp_left"]) * 100.0])
				times.append(r["seconds"])
				if data.id == &"reefclaw":
					reef.append(r["seconds"])
				hp_lost += 1.0 - r["hp_left"]
				wins += r["wins"]
				n += 1
		times.sort()
		var mid: float = times[n / 2]
		lost[role] = hp_lost / n
		var band: Vector2 = bands[role]
		_check(mid >= band.x and mid <= band.y and wins / n >= 0.95, "solo %s: median %.1f s (goal %.0f-%.0f), wins %.0f%%, loses %.0f%% HP" % [
			CreatureDB.get_role(role).display_name, mid, band.x, band.y, wins / n * 100.0, hp_lost / n * 100.0])
		print("  SOLO %s median %.1f s, range %.1f-%.1f, HP lost %.0f%%" % [CreatureDB.get_role(role).display_name, mid, times[0], times[-1], hp_lost / n * 100.0])
	_check(lost[CreatureData.Role.TANK] <= 0.75 * lost[CreatureData.Role.DAMAGE] and lost[CreatureData.Role.HEALER] <= 0.75 * lost[CreatureData.Role.DAMAGE],
		"alone, tanks and healers lose clearly less HP than damage creatures (%.0f%% and %.0f%% against %.0f%%)" % [
			lost[CreatureData.Role.TANK] * 100.0, lost[CreatureData.Role.HEALER] * 100.0, lost[CreatureData.Role.DAMAGE] * 100.0])
	_check(reef.size() == 3 and reef.all(func(t: float) -> bool: return t >= 18.0 and t <= 26.0), "Reefclaw alone stays in the tank band at Lv 5, 10, 15 %s" % str(reef))
	line.call("tank healer damage", [&"pebblepup", &"leafkit", &"emberpup"] as Array[StringName], 5, 6, 40)


## Wild species of about the same strength: what a creature of this tier meets.
func _same_tier(tier: CreatureData.Tier) -> Array[CreatureData]:
	var out: Array[CreatureData] = []
	for data: CreatureData in CreatureDB.get_all_creatures():
		if data.tier == mini(tier, CreatureData.Tier.RARE):
			out.append(data)
	return out


func _step(unit: CombatUnit, seconds: float, in_combat: bool) -> void:
	var t: float = 0.0
	while t < seconds - 0.0001:
		unit.tick(0.05, in_combat)
		t += 0.05


# --- World combat: wild mobs ----------------------------------------------------

## The ground-height seam: flat with no terrain, the heightmap with the spike terrain.
func _test_world_terrain() -> void:
	_check(not WorldTerrain.has_terrain() and WorldTerrain.height_at(300.0, -200.0) == 0.0
		and WorldTerrain.normal_at(300.0, -200.0) == Vector3.UP, "WorldTerrain is flat at y = 0 with no terrain in the tree")
	const DIR: String = "res://assets/terrain/hills"
	_check(Engine.get_version_info()["string"].begins_with("4.7.2-stable"), "Godot is the pinned 4.7.2 (%s)" % Engine.get_version_info()["string"])
	var plugin := ConfigFile.new()
	_check(plugin.load("res://addons/terrain_3d/plugin.cfg") == OK and plugin.get_value("plugin", "version", "") == "1.1.0"
		and ClassDB.class_exists(&"Terrain3D"), "Terrain3D is the pinned 1.1.0 and loaded")
	_fresh_game(500)
	var main: Node3D = await _spawn_main()
	await _frames(2)
	_check(not main.get_node("Map/Terrain/WorldTerrain").call(&"is_placeholder"), "the world uses Terrain3D, not the placeholder ground")
	var ground_mat: Resource = main.get_node("Map/Terrain/WorldTerrain/Terrain3D").get(&"material")
	var ground_shader := ground_mat.get(&"shader_override") as Shader
	_check(ground_mat.get(&"shader_override_enabled") and ground_shader != null and ground_shader.code.contains("uniform ivec4 _region_map[256];")
		and not ground_shader.code.contains("int _region_map[1024]"), "the ground shader fits a 16 KB uniform block (Apple GPUs in browsers)")
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + "/terrain.json"))
	var raw: PackedByteArray = FileAccess.get_file_as_bytes(DIR + "/heightmap.r16")
	var size: int = int(meta["size"])
	var span: float = float(meta["max_height"]) - float(meta["min_height"])
	var worst: float = 0.0
	for i: int in 400:
		var x: int = randi_range(1, size - 2)
		var z: int = randi_range(1, size - 2)
		var want: float = float(raw.decode_u16((z * size + x) * 2)) / 65535.0 * span + float(meta["min_height"])
		worst = maxf(worst, absf(WorldTerrain.height_at(x - size * 0.5, z - size * 0.5) - want))
	_check(WorldTerrain.has_terrain() and worst < 0.03, "terrain matches the heightmap (worst %.3f m)" % worst)
	var off: float = 0.0
	for i: int in 200:
		var p := Vector2.from_angle(randf() * TAU) * randf_range(0.0, 68.0)
		off = maxf(off, absf(WorldTerrain.height_at(p.x, p.y)))
	_check(off < 0.001, "the village plateau is flat at y = 0 (worst %.4f m)" % off)
	var space := main.get_world_3d().direct_space_state
	var gap: float = 0.0
	var props: Array[RID] = []  # rays that land on a tree or rock say nothing about the ground
	for holder: String in ["Scatter", "WildZone"]:
		for body: Node in main.get_node("Map/" + holder).find_children("*", "CollisionObject3D", true, false):
			props.append((body as CollisionObject3D).get_rid())
	for i: int in 100:
		var x: float = randf_range(130.0, 480.0)
		var z: float = randf_range(-480.0, 480.0)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, 80.0, z), Vector3(x, -80.0, z), 1, props))
		gap = maxf(gap, absf((hit["position"] as Vector3).y - WorldTerrain.height_at(x, z)) if not hit.is_empty() else 99.0)
	_check(gap < 0.1, "collision matches height_at (worst %.3f m)" % gap)
	(main.get_node("Player") as PlayerController).teleport(Vector3(115.0, WorldTerrain.height_at(115.0, -100.0) + 0.5, -100.0))
	await _seconds(1.5)
	var spawner := main.get_node("MobSpawner") as MobSpawner
	var grounded: bool = spawner.alive_count() >= 20
	for mob: WildMob in spawner.mobs:
		grounded = grounded and not mob.is_alive() or absf(mob.global_position.y - WorldTerrain.height_at(mob.global_position.x, mob.global_position.z)) < 0.8
	_check(grounded, "%d mobs stand on the terrain" % spawner.alive_count())
	_check_props_on_ground(main)
	main.queue_free()
	await _frames(2)
	_check(not WorldTerrain.has_terrain(), "removing the world unregisters its terrain")
	await _test_placeholder_ground(raw, size, span, float(meta["min_height"]))


## Props, grass and colliders follow the hills.
func _check_props_on_ground(main: Node3D) -> void:
	var worst: float = 0.0
	for node: Node in main.get_node("Map/WildZone").get_children():
		var n := node as Node3D
		if n == null or n is MobSpawner:
			continue
		var above: float = n.global_position.y - WorldTerrain.height_at(n.global_position.x, n.global_position.z)
		if String(n.name).begins_with("Rock"):  # a boulder's origin is its centre
			above = minf(absf(above), absf(above - 0.35 * (n.get_node("CollisionShape3D") as CollisionShape3D).shape.radius / 0.85))
		worst = maxf(worst, absf(above))
	_check(worst < 0.05, "wild zone props and grass sit on the ground (worst %.3f m)" % worst)
	var blades: float = 0.0
	var inside: bool = true
	for node: Node in get_tree().get_nodes_in_group(&"tall_grass"):
		var zone := node as TallGrassZone
		for point: Vector3 in zone.blade_points:
			var at: Vector3 = zone.global_transform * point
			blades = maxf(blades, absf(at.y - 0.45 - WorldTerrain.height_at(at.x, at.z)))
		var col := zone.get_node("CollisionShape3D") as CollisionShape3D
		var half: float = (col.shape as BoxShape3D).size.y * 0.5
		for corner: Vector2 in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(-0.5, 0.5), Vector2(0.5, 0.5)]:
			var cx: float = zone.global_position.x + corner.x * zone.zone_size.x
			var cz: float = zone.global_position.z + corner.y * zone.zone_size.z
			var h: float = WorldTerrain.height_at(cx, cz)
			inside = inside and h >= col.global_position.y - half - 0.05 and h + 2.0 <= col.global_position.y + half
	_check(blades < 0.02, "grass blades follow the slope (worst %.3f m)" % blades)
	_check(inside, "grass boxes cover a walker on every corner of the slope")
	var scatter := main.get_node("Map/Scatter") as WorldScatter
	_check(absi(scatter.instance_total - 2000) < 60 and scatter.collider_total > 1780,
		"about 2,000 scattered trees, bushes and rocks (%d, %d with a collider)" % [scatter.instance_total, scatter.collider_total])
	_check(scatter.grove_total > 1300, "most trees stand in groves (%d)" % scatter.grove_total)
	var astray: int = 0
	var groves: Array = WorldScatter.load_groves()
	for g: Array in groves:
		for k: int in 16:
			var edge := Vector2(float(g[0]), float(g[1])) + Vector2.from_angle(k * TAU / 16.0) * float(g[2])
			astray += 0 if WorldScatter.is_clear_of_town(edge.x, edge.y) else 1
	_check(groves.size() >= 40 and astray == 0, "groves keep clear of the village, the gate field and the path")
	var shiny: Array[String] = []
	for id: String in ["tree", "pine", "rock", "bush", "flower_red", "mushrooms"]:
		var slot := ModelSlot.new()
		slot.asset_id = StringName(id)
		main.add_child(slot)
		for node: Node in slot.find_children("*", "MeshInstance3D", true, false):
			var mi := node as MeshInstance3D
			for k: int in mi.mesh.get_surface_count():
				var mat := mi.get_active_material(k) as BaseMaterial3D
				if mat.metallic > 0.0 or (mat.albedo_color.b > mat.albedo_color.g and mat.resource_name.begins_with("leafs")):
					shiny.append("%s/%s" % [id, mat.resource_name])
		slot.queue_free()
	_check(shiny.is_empty(), "nature models take the manifest colours and lose their metallic shine %s" % str(shiny))


## The ground without the Terrain3D addon.
func _test_placeholder_ground(raw: PackedByteArray, size: int, span: float, lo: float) -> void:
	var world := Node3D.new()
	var ground := Node3D.new()
	ground.set_script(load("res://scripts/world/terrain3d_backend.gd"))
	ground.set(&"force_placeholder", true)
	world.add_child(ground)
	add_child(world)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := world.get_world_3d().direct_space_state
	var off: float = 0.0
	var gap: float = 0.0
	for i: int in 100:
		var x: int = randi_range(-500, 500)
		var z: int = randi_range(-500, 500)
		var h: float = WorldTerrain.height_at(x, z)
		off = maxf(off, absf(h - float(raw.decode_u16(((z + size / 2) * size + x + size / 2) * 2)) / 65535.0 * span - lo))
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, 80.0, z), Vector3(x, -80.0, z), 1))
		gap = maxf(gap, absf((hit["position"] as Vector3).y - h) if not hit.is_empty() else 99.0)
	_check(ground.call(&"is_placeholder") and off < 1.5 and gap < 0.02,
		"placeholder ground without the addon: near the real heights (worst %.2f m), collision matches (%.3f m)" % [off, gap])
	world.queue_free()
	await _frames(2)


func _test_mobs() -> void:
	_fresh_game(500)
	var main: Node3D = await _spawn_main()
	var spawner := main.get_node("MobSpawner") as MobSpawner
	WildMob.aggro_enabled = true  # WorldCombat is off in this test; mobs aggro on a dummy target
	await _check_streaming(main, spawner)
	await _check_mob_separation(main, spawner)
	await _check_crowded_plates(main, spawner)

	# Aggro radius: a target at 9 m is ignored, at 7.9 m it is chased.
	var mob: WildMob = spawner.mobs[0]
	var home := Vector3(45.0, 0.5, -13.0)
	mob.spawn(CreatureInstance.create(CreatureDB.get_creature(&"leafkit"), 4), home, 0.0, home, 0.0)
	var dummy := Node3D.new()
	dummy.name = "MobTargetDummy"
	main.add_child(dummy)
	dummy.global_position = home + Vector3(0.0, 0.0, 9.0)
	dummy.add_to_group(&"mob_target")
	await _seconds(0.4)
	var ignored: bool = mob.state == WildMob.State.IDLE or mob.state == WildMob.State.WANDER
	mob.global_position = home
	dummy.global_position = home + Vector3(0.0, 0.0, 7.9)
	await _seconds(0.3)
	_check(ignored and mob.is_engaged() and mob.target == dummy, "aggro at 7.9 m, not at 9 m")

	# Leash: beyond 30 m from home the mob evades, runs home and heals fully.
	mob.unit.take_damage(mob.unit.max_hp * 0.5)
	var evade_seen: Array[bool] = [false, false]
	mob.evade_started.connect(func(_m: WildMob) -> void: evade_seen[0] = true)
	mob.evaded.connect(func(_m: WildMob) -> void: evade_seen[1] = true)
	mob.global_position = home + Vector3(0.0, 0.0, 30.5)
	dummy.global_position = home + Vector3(0.0, 0.0, 33.0)
	await _seconds(0.3)
	var evading: bool = mob.state == WildMob.State.EVADE and not mob.take_hit(10.0, dummy)
	var limit: int = Time.get_ticks_msec() + 8000
	while mob.state == WildMob.State.EVADE and Time.get_ticks_msec() < limit:
		await _frames(2)
	_check(evading and evade_seen[0], "past the 30 m leash the mob evades and cannot be hit")
	_check(evade_seen[1] and mob.state == WildMob.State.IDLE and is_equal_approx(mob.unit.hp, mob.unit.max_hp)
		and WildMob._flat_dist(mob.global_position, home) < 1.0, "evade ends at home with full HP")

	# Village safe zone: chasing a target into the village makes the mob evade; nothing aggroes inside it.
	dummy.global_position = mob.global_position + Vector3(0.0, 0.0, 5.0)
	await _seconds(0.3)
	var chased: bool = mob.is_engaged()
	evade_seen[0] = false
	dummy.global_position = Vector3(_route1_safe_edge() - 1.0, 0.5, -13.0)
	await _seconds(0.3)
	_check(chased and evade_seen[0] and not mob.is_engaged(), "a mob evades when its target crosses into the village")
	while mob.state == WildMob.State.EVADE and Time.get_ticks_msec() < limit + 8000:
		await _frames(2)
	var town_mob: WildMob = spawner.mobs[1]
	town_mob.spawn(CreatureInstance.create(CreatureDB.get_creature(&"leafkit"), 4), Vector3(_route1_safe_edge() - 4.0, 0.5, 0.0),
		0.0, Vector3(_route1_safe_edge() - 4.0, 0.5, 0.0), 0.0)
	dummy.global_position = Vector3(_route1_safe_edge() - 3.0, 0.5, 0.0)
	await _seconds(0.3)
	_check(not town_mob.is_engaged(), "no aggro inside the village")
	spawner.release(town_mob)

	# Pause: a menu's input lock freezes mobs.
	dummy.global_position = mob.global_position + Vector3(0.0, 0.0, 6.0)
	await _seconds(0.2)
	GameManager.push_ui_lock()
	await _frames(2)
	var frozen_at: Vector3 = mob.global_position
	var frozen_state: WildMob.State = mob.state
	await _seconds(0.4)
	_check(mob.global_position.is_equal_approx(frozen_at) and mob.state == frozen_state, "mobs freeze while a menu holds the input lock")
	GameManager.pop_ui_lock()
	await _frames(2)
	_check(GameManager._input_locks == 0, "lock count back to 0")
	dummy.remove_from_group(&"mob_target")
	mob.force_evade()

	# Death and corpse.
	var died: Array[bool] = [false]
	mob.died.connect(func(_m: WildMob) -> void: died[0] = true)
	mob.state = WildMob.State.IDLE
	_check(mob.take_hit(1e9, null) and died[0] and mob.state == WildMob.State.DEAD and not mob.is_hostile_target(), "a killed mob dies")
	await _seconds(CombatConfig.MOB_CORPSE_SECONDS + 0.3)
	_check(mob.state == WildMob.State.POOLED and not mob.visible, "the corpse returns to the pool after 3 s")

	# Pool: 20 spawn/kill cycles leave no extra or orphaned nodes.
	for m: WildMob in spawner.mobs:
		spawner.release(m)
	await _frames(3)
	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for i: int in 20:
		var m := spawner.spawn_at(home + Vector3(float(i % 5), 0.0, 0.0))
		if i % 2 == 0:
			m.take_hit(1e9, null)
			m.remove()
		spawner.release(m)
	await _frames(4)
	var orphans_after: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var one_model_each: bool = true
	for m: WildMob in spawner.mobs:
		one_model_each = one_model_each and m.get_node("ModelPivot").get_child_count() <= 2  # placeholder + model
	_check(orphans_after <= orphans_before and spawner.mobs.size() == CombatConfig.MAX_MOBS and spawner.get_child_count() == CombatConfig.MAX_MOBS and one_model_each,
		"20 spawn/kill cycles reuse the pooled mobs: no orphans (%d -> %d), one model each" % [orphans_before, orphans_after])
	spawner.set_physics_process(true)
	dummy.queue_free()
	main.queue_free()
	await _frames(2)


# --- World combat: possession, targeting, rewards, defeat ------------------------

func _tab(shift: bool = false) -> void:
	var ev := InputEventKey.new()
	ev.keycode = KEY_TAB
	ev.physical_keycode = KEY_TAB
	ev.shift_pressed = shift
	ev.pressed = true
	Input.parse_input_event(ev)
	await _frames(1)
	var up := ev.duplicate() as InputEventKey
	up.pressed = false
	Input.parse_input_event(up)
	await _frames(1)


func _place_mob(spawner: MobSpawner, slot: int, species: StringName, level: int, pos: Vector3) -> WildMob:
	var mob: WildMob = spawner.mobs[slot]
	spawner.release(mob)
	mob.spawn(CreatureInstance.create(CreatureDB.get_creature(species), level), pos, 0.0, pos, 0.0)
	return mob


## Camps wake near the player and sleep far away, inside the mob cap; respawn timers run while they sleep.
func _check_streaming(main: Node3D, spawner: MobSpawner) -> void:
	var player := main.get_node("Player") as PlayerController
	var go := func(id: StringName) -> void:
		var c: Vector2 = CreatureDB.get_area(id).center
		player.teleport(Vector3(c.x, WorldTerrain.height_at(c.x, c.y) + 0.5, c.y))
	go.call(&"goldmeadow_grass")
	await _seconds(1.5)
	var camp_ok: bool = true
	var pairs: int = 0
	var here: int = 0
	for camp: MobSpawner.Camp in spawner.camps:
		for mob: WildMob in camp.mobs:
			if mob == null:
				continue
			here += 1
			var inst: CreatureInstance = mob.get_instance()
			camp_ok = camp_ok and camp.distance < CombatConfig.CAMP_SLEEP_RADIUS and camp.data.species.has(inst.data) \
				and inst.level >= camp.data.min_level and inst.level <= camp.data.max_level \
				and WildMob._flat_dist(mob.home, camp.data.position) <= camp.data.wander_radius
		if camp.mobs.size() == 2 and camp.mobs[0] != null and camp.mobs[1] != null:
			pairs += 1
			camp_ok = camp_ok and camp.mobs[0].partner == camp.mobs[1] and camp.mobs[1].partner == camp.mobs[0] \
				and camp.mobs[0].get_instance().data == camp.mobs[1].get_instance().data
	_check(camp_ok and here == spawner.alive_count() and here >= 20 and here <= CombatConfig.MAX_MOBS and pairs > 0,
		"camps near Goldmeadow are filled: %d mobs, %d pairs, right species, levels and places" % [here, pairs])
	_check(spawner.mobs.any(func(m: WildMob) -> bool: return m.is_alive() and m.asleep) and spawner.mobs.any(func(m: WildMob) -> bool: return m.is_alive() and not m.asleep),
		"far mobs stand still, near ones are awake")
	var phys_ms: float = 0.0
	for i: int in 60:
		await get_tree().physics_frame
		phys_ms += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0 / 60.0
	print("  World physics with %d mobs: %.2f ms per physics frame" % [here, phys_ms])
	_check(phys_ms < 8.0, "%d live mobs keep the physics frame under 8 ms on the desktop (%.2f ms)" % [here, phys_ms])
	# A kill starts the camp's timer; it keeps running while the player is away.
	var home_camp: MobSpawner.Camp = null
	for camp: MobSpawner.Camp in spawner.camps:
		if camp.area.id == &"goldmeadow_grass" and camp.mobs.size() == 1 and camp.mobs[0] != null:
			home_camp = camp
	home_camp.mobs[0].take_hit(1e9, null)
	var empty: bool = home_camp.mobs[0] == null and is_equal_approx(home_camp.ready_at[0], spawner.clock + home_camp.data.respawn_delay)
	go.call(&"thornreach")
	await _seconds(1.5)
	var away: bool = not home_camp.awake and spawner.camps.all(func(c: MobSpawner.Camp) -> bool: return c.area.id != &"goldmeadow_grass" or c.mobs.all(func(m: WildMob) -> bool: return m == null))
	_check(away and spawner.alive_count() >= 20 and spawner.alive_count() <= CombatConfig.MAX_MOBS, "far camps go to sleep; Thornreach wakes (%d mobs)" % spawner.alive_count())
	go.call(&"goldmeadow_grass")
	await _seconds(1.0)
	var waited: bool = home_camp.awake and home_camp.mobs[0] == null
	spawner.clock += home_camp.data.respawn_delay
	await _seconds(1.0)
	_check(empty and waited and home_camp.mobs[0] != null, "a camp refills %d s after a kill, counted while it sleeps too" % home_camp.data.respawn_delay)
	# A fighting mob keeps its camp awake.
	var dummy := Node3D.new()
	main.add_child(dummy)
	dummy.add_to_group(&"mob_target")
	dummy.global_position = home_camp.mobs[0].global_position + Vector3(0.0, 0.0, 3.0)
	home_camp.mobs[0].pull(dummy)
	spawner.scan(home_camp.data.position + Vector3(400.0, 0.0, 0.0))
	_check(home_camp.awake and home_camp.mobs[0] != null and home_camp.mobs[0].is_engaged(), "a camp stays awake while its mob fights")
	dummy.free()
	for area: AreaData in CreatureDB.get_areas():  # nowhere needs more mobs than the pool has
		var need: int = 0
		for camp: MobSpawner.Camp in spawner.camps:
			if Vector2(camp.data.position.x, camp.data.position.z).distance_to(area.center) <= CombatConfig.CAMP_WAKE_RADIUS:
				need += camp.data.count
		camp_ok = camp_ok and need <= CombatConfig.MAX_MOBS
	_check(camp_ok, "no area centre needs more than %d mobs" % CombatConfig.MAX_MOBS)
	spawner.set_physics_process(false)  # no spawns during the checks that follow
	for m: WildMob in spawner.mobs:
		spawner.release(m)
	player.teleport(Vector3(45.0, 0.5, 2.0))


## The areas and camps written by tools/generate_camps.py keep the rules it promises.
## Long teleports and whiteouts: the trainer (and its creature) stand still for PlayerController.SETTLE_TICKS physics
## ticks, so the first move after the jump doesn't test the terrain along the whole jump (which printed "Vector3
## cannot be normalized" by the thousand). Jumps every two frames across the map, like F1 teleports in a row.
func _test_long_teleport() -> void:
	_fresh_game(100)
	GameManager.set_tutorial_step(SaveData.TUTORIAL_DONE)
	var main: Node3D = await _spawn_main()
	var player := main.get_node("Player") as PlayerController
	await _frames(3)
	var log := WarningLog.new()
	OS.add_logger(log)
	for area: AreaData in CreatureDB.get_areas(&"route1"):
		player.teleport(Vector3(area.center.x, WorldTerrain.height_at(area.center.x, area.center.y) + 0.5, area.center.y))
		await _frames(2)
	var far := CreatureDB.get_area(&"thornreach").center
	player.teleport(Vector3(far.x, WorldTerrain.height_at(far.x, far.y) + 0.5, far.y))
	var settling: bool = player.is_settling()
	await get_tree().physics_frame
	GameManager.whiteout()
	for i: int in 60:
		await get_tree().physics_frame
	OS.remove_logger(log)
	_check(log.count() == 0, "14 long teleports and a whiteout print no engine warnings (%d): %s" % [log.count(), log.lines[0] if log.count() > 0 else ""])
	var avatar := (main.get_node("WorldCombat") as WorldCombat).avatar
	_check(settling and not player.is_settling() and player.is_on_floor() and player.global_position.distance_to(player.spawn_position) < 2.0
		and (avatar == null or avatar.global_position.distance_to(player.global_position) < 6.0),
		"after a teleport the trainer stands still briefly, then a whiteout lands it (and its creature) at the spawn point")
	main.queue_free()
	await _frames(2)


func _test_areas() -> void:
	_fresh_game(0)
	var main: Node3D = await _spawn_main()
	var all: Array[SpawnCamp] = []
	var ids: Dictionary = {}
	var ok: Dictionary = {"levels": true, "slope": true, "clear": true, "themes": true, "inside": true}
	var theme_element: Dictionary = {"Grass": CreatureData.Element.GRASS, "Fire": CreatureData.Element.FIRE, "Water": CreatureData.Element.WATER,
		"Electric": CreatureData.Element.ELECTRIC, "Normal": CreatureData.Element.NORMAL}
	var pairs: int = 0
	for area: AreaData in CreatureDB.get_areas(&"route1"):
		for camp: SpawnCamp in area.camps:
			all.append(camp)
			ids[camp.id] = true
			pairs += 1 if camp.count == 2 else 0
			var p: Vector3 = camp.position
			ok["levels"] = ok["levels"] and camp.min_level >= area.min_level and camp.max_level <= area.max_level and camp.min_level <= camp.max_level
			ok["slope"] = ok["slope"] and WorldTerrain.slope_deg_at(p.x, p.z) < 25.0 and absf(p.y - WorldTerrain.height_at(p.x, p.z)) < 0.05
			ok["clear"] = ok["clear"] and not CombatConfig.is_safe(p) and Vector2(p.x, p.z).length() >= 88.0 and _off_path(p) >= 20.0
			ok["inside"] = ok["inside"] and area.contains(p) and CreatureDB.area_at(p) == area
			var rare: float = 0.0
			for i: int in camp.species.size():
				if theme_element.has(area.theme):
					ok["themes"] = ok["themes"] and camp.species[i].element == theme_element[area.theme]
				ok["themes"] = ok["themes"] and camp.species[i].tier != CreatureData.Tier.LEGENDARY
				rare += camp.weights[i] if camp.species[i].tier == CreatureData.Tier.EPIC else 0.0
			ok["themes"] = ok["themes"] and (is_zero_approx(rare) or is_equal_approx(rare, 2.0) and area.min_level >= 12)
	var nearest_sum: float = 0.0
	var closest: float = INF
	for a: SpawnCamp in all:
		var near: float = INF
		for b: SpawnCamp in all:
			if a != b:
				near = minf(near, WildMob._flat_dist(a.position, b.position))
		closest = minf(closest, near)
		nearest_sum += near
	_check(CreatureDB.get_areas(&"route1").size() == 14 and ids.size() == all.size() and all.size() > 250, "14 areas, %d camps with unique ids" % all.size())
	_check(closest >= 23.9 and nearest_sum / all.size() >= 28.0, "camps at least 24 m apart (closest %.1f m, nearest one %.1f m away on average)" % [closest, nearest_sum / all.size()])
	_check(ok["levels"] and ok["inside"], "every camp lies in its own area, inside its level band")
	_check(ok["slope"], "every camp stands on the ground, under 25 degrees")
	_check(ok["clear"], "no camp in or next to the village or within 20 m of the path")
	_check(ok["themes"], "species fit their area's theme; Epics are 2% of three far areas, no Legendaries")
	var share: float = float(pairs) / all.size()
	_check(share > 0.25 and share < 0.35, "%.0f%% of the camps are pairs" % (share * 100.0))
	main.queue_free()
	await _frames(2)
	# Same seed, same files; a locked camp survives. Needs python3 and the project folder, which a test run has.
	var dir: String = ProjectSettings.globalize_path("res://")
	var out: Array = []
	for map: MapData in CreatureDB.get_maps():
		out.clear()
		var code: int = OS.execute("python3", ["-B", dir + "tools/generate_camps.py", "--check", "--map", String(map.id)], out, true)
		_check(code == 0, "the camp generator reproduces %s's files and keeps locked camps %s" % [map.id, str(out).right(200)])


func _off_path(p: Vector3) -> float:
	var best: float = INF
	for x: int in range(24, 508):
		best = minf(best, Vector2(p.x - x, p.z - smoothstep(60.0, 150.0, float(x)) * 16.0 * sin((x - 60.0) / 60.0)).length())
	return best


## The Mournbriar: the maze (walk grid, banks, clearings, trees, props), jumping at its walls, the Briar Gate, real
## travel 1 -> 3 -> 1, the gate question, saving inside, the light, the names, the [E] prompt and the framed world map.
func _test_dungeon_map() -> void:
	var map := CreatureDB.get_map(&"mournbriar")
	var lark := CreatureDB.get_map(&"larkhaven")
	_check(map != null and map.kind == MapData.Kind.DUNGEON and map.title_with_band() == "The Mournbriar, Lv 20–22"
		and map.get_areas().is_empty(), "the Mournbriar is a dungeon map with its level band and no areas yet")
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(map.terrain_dir.path_join("terrain.json")))
	var layout: Dictionary = meta["layout"]
	var walk: Dictionary = meta["walk"]
	var origin := Vector2(walk["origin"][0], walk["origin"][1])
	var cell: float = walk["cell"]
	var rows: Array = walk["rows"]
	var open_at := func(c: Vector2i) -> bool:
		return c.y >= 0 and c.y < rows.size() and c.x >= 0 and c.x < String(rows[c.y]).length() and String(rows[c.y])[c.x] == "1"
	var cell_of := func(p: Vector2) -> Vector2i: return Vector2i(((p - origin) / cell).floor())
	var centre_of := func(c: Vector2i) -> Vector2: return origin + (Vector2(c) + Vector2(0.5, 0.5)) * cell
	var dirs: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]
	var seen: Dictionary = {cell_of.call(Vector2(map.spawn.x, map.spawn.z)): true}
	var queue: Array = seen.keys()
	while not queue.is_empty():
		var at: Vector2i = queue.pop_back()
		for d: Vector2i in dirs:
			if not seen.has(at + d) and open_at.call(at + d):
				seen[at + d] = true
				queue.append(at + d)
	var lost: Array = (layout["clearings"] as Array).filter(func(c: Array) -> bool: return not seen.has(cell_of.call(Vector2(c[1], c[2])))).map(func(c: Array) -> String: return c[0])
	_check(lost.is_empty() and (layout["clearings"] as Array).size() == 8, "the entrance reaches every clearing and the chest on the walk grid %s" % str(lost))
	var v := func(p: Array) -> Vector2: return Vector2(p[0], p[1])
	var lanes: Array = layout["lanes"]
	var loop: Array = lanes[int(layout["main_lanes"])]
	var before_bramble: Array = lanes[2]
	var rejoin: Vector2 = v.call(loop[-1])
	var on_lane: bool = false
	for k: int in before_bramble.size() - 1:
		on_lane = on_lane or Geometry2D.get_closest_point_to_segment(rejoin, v.call(before_bramble[k]), v.call(before_bramble[k + 1])).distance_to(rejoin) < 0.1
	_check(on_lane and v.call(loop[0]) == v.call(before_bramble[0]), "the chest loop leaves pack 2 and rejoins the lane before Old Bramble")

	_fresh_game(100)
	GameManager.set_tutorial_step(SaveData.TUTORIAL_DONE)
	for id: StringName in [&"pebblepup", &"leafkit", &"sparkmouse"]:
		GameManager.add_creature(CreatureDB.get_creature(id), 20)
	MapManager.gates_forced_open = false
	WorldCombat.enabled = true
	CompanionDriver.enabled = false
	var main: Node3D = await _spawn_main()
	var maps := main.get_node("MapManager") as MapManager
	var wc := main.get_node("WorldCombat") as WorldCombat
	var player := main.get_node("Player") as PlayerController
	var dbg := main.get_node("DebugPanel") as DebugPanel
	maps.fade_seconds = 0.02
	maps.load_initial(&"larkhaven")
	await _frames(6)

	# The Briar Gate.
	var north: GateData = lark.get_gate(&"larkhaven.briar_gate")
	var way_out: GateData = map.get_gate(&"mournbriar.exit")
	_check(north != null and way_out != null and north.target_map == map.id and north.target_gate == way_out.id
		and way_out.target_map == lark.id and way_out.target_gate == north.id and north.unlock_quest == &"larkhaven.thinning_moor",
		"the Briar Gate and the dungeon's way out lead to each other; the gate waits for Thinning the Moor")
	var closest: float = INF
	for area: AreaData in CreatureDB.get_areas(&"larkhaven"):
		for camp: SpawnCamp in area.camps:
			closest = minf(closest, Vector2(camp.position.x - north.position.x, camp.position.z - north.position.z).length())
	_check(closest >= 25.0, "no Larkhaven camp within 25 m of the Briar Gate (nearest %.0f m)" % closest)
	_check(maps.refusal(north).contains("Thinning the Moor"), "the Briar Gate is locked before the quest: %s" % maps.refusal(north))
	GameManager.save_data.completed_quests.append("larkhaven.thinning_moor")
	_check(maps.refusal(north).is_empty(), "and open after it")
	for pair: Array in [[north, way_out], [way_out, north]]:
		var from: GateData = pair[0]
		var to: GateData = pair[1]
		_check(Vector2(to.arrival_position.x - to.position.x, to.arrival_position.z - to.position.z).length() > to.radius + 1.0,
			"coming through %s you arrive outside the trigger of %s" % [from.display_name, to.display_name])

	# The gate question.
	GameManager.get_party()[1].current_hp = 0
	var text: String = MapManager.gate_details(map)
	_check(text.contains("1. ") and text.contains("Lv 20") and text.contains("(fainted)") and text.split("\n").size() == 4,
		"the question into the dungeon lists the team, the fainted one marked: %s" % text.replace("\n", " | "))
	var roster: Array[CreatureInstance] = GameManager.save_data.roster.duplicate()
	GameManager.save_data.roster.resize(2)
	_check(MapManager.gate_details(map).contains("3. (empty place)"), "an empty place is marked")
	GameManager.save_data.roster.assign(roster)
	GameManager.get_party()[1].current_hp = GameManager.get_party()[1].get_max_hp()

	_check(wc.units.size() == 1, "one creature in Larkhaven")
	maps.travel(north)
	await maps.travelled
	await _frames(6)
	_check(MapManager.current_id() == map.id and wc.units.size() == 3, "through the gate: three creatures walk into the dungeon")
	_check(MapManager.gate_details(lark) == "Leaving resets the dungeon.", "the way out says leaving resets the dungeon")

	# Terrain: banks all round, level clearings, trees up on the banks, props clear of the banks.
	# Flood from the entrance over the ground's triangles (1 m grid), only those gentler than 45 degrees (what a body
	# can stand on): it must never get up a bank. Both ways of splitting a square into triangles.
	for flip: int in [1, -1]:
		var climb: Dictionary = _flood_ground(Vector2i(int(map.spawn.x) * flip, int(map.spawn.z)), flip)
		var reached: Dictionary = climb["cells"]
		var missed: Array = (layout["clearings"] as Array).filter(func(c: Array) -> bool: return not reached.has(Vector2i(int(c[1]) * flip, int(c[2])))).map(func(c: Array) -> String: return c[0])
		_check(climb["top"] == null and missed.is_empty() and reached.size() > 8000,
			"no walkable way up the banks from the entrance, and every clearing is on foot (%d m2; up at %s; missed %s)" % [reached.size(), str(climb["top"]), str(missed)])
	var bumpy: Array[String] = []
	for c: Array in layout["clearings"]:
		for i: int in 60:
			var p: Vector2 = v.call([c[1], c[2]]) + Vector2.from_angle(i * 2.4) * (float(c[3]) - 1.5) * sqrt(i / 60.0)  # the outer metre blends into the bank
			if absf(WorldTerrain.height_at(p.x, p.y)) > 0.1:
				bumpy.append(String(c[0]))
				break
	_check(bumpy.is_empty(), "every fighting circle is level %s" % str(bumpy))
	var reach: float = 0.0
	var low_trunks: int = 0
	for t: Array in meta["trees"]:
		var p := Vector2(t[0], t[1])
		if WorldTerrain.height_at(p.x, p.y) < 2.5:
			low_trunks += 1
		var crown: float = float(layout["crowns"][t[2]]) * float(t[3])
		for lane: Array in lanes:
			for k: int in lane.size() - 1:
				var near: float = Geometry2D.get_closest_point_to_segment(p, v.call(lane[k]), v.call(lane[k + 1])).distance_to(p)
				reach = maxf(reach, float(layout["lane_half"]) - (near - crown))
	var hanging: int = (meta["trees"] as Array).filter(func(t: Array) -> bool: return int(t[4]) == 1).size()
	_check(low_trunks == 0 and (meta["trees"] as Array).size() > 1000, "%d trees, every trunk up on a bank (%d low)" % [(meta["trees"] as Array).size(), low_trunks])
	_check(hanging > 80 and reach <= 2.05, "%d crowns hang over the ways, at most %.2f m, so most of each lane stays open" % [hanging, reach])
	_check(get_tree().get_nodes_in_group(WorldScatter.OVERHANG).size() > 0, "overhanging trees have their own meshes for the map render to hide")
	var near_bank: Array[String] = []
	var steps: Array[String] = []
	var checked: int = 0
	for body: Node in maps.map_node.get_node("Town").find_children("*", "StaticBody3D", true, false):
		for shape: Node in body.find_children("*", "CollisionShape3D", false, false):
			var box := (shape as CollisionShape3D).shape as BoxShape3D
			if box == null:
				continue
			checked += 1
			var at: Transform3D = (shape as CollisionShape3D).global_transform
			var top: float = at.origin.y + box.size.y * 0.5 - WorldTerrain.height_at(at.origin.x, at.origin.z)
			if top > 1.55 and top < 4.0:
				steps.append("%s %.1f" % [body.name, top])
			for sx: float in [-0.5, 0.5]:
				for sz: float in [-0.5, 0.5]:
					var corner: Vector3 = at * Vector3(box.size.x * sx, 0.0, box.size.z * sz)
					for i: int in 8:
						var q := Vector2(corner.x, corner.z) + Vector2.from_angle(i * TAU / 8.0) * 3.0
						if WorldTerrain.height_at(q.x, q.y) > 2.0 and not near_bank.has(String(body.name)):
							near_bank.append(String(body.name))
	_check(checked >= 14 and steps.is_empty() and near_bank.is_empty(),
		"%d prop colliders are low or out of reach, and 3 m from any bank (steps %s, near %s)" % [checked, str(steps), str(near_bank)])

	await _jump_at_walls(player, wc, layout)

	# Saving inside stores the entrance.
	player.teleport(Vector3(-70.0, 0.5, 82.0))
	await _frames(20)
	GameManager.save_game()
	var sd: SaveData = GameManager.save_data
	_check(sd.current_map == "mournbriar" and Vector2(sd.map_position.x, sd.map_position.z).distance_to(Vector2(map.spawn.x, map.spawn.z)) < 0.5,
		"a save made inside puts you at the entrance (%s)" % str(sd.map_position))

	# One light (dim), on the characters too; the banks are projected and their ground casts no shadow.
	var lamp := player.get_node("CameraRig/CharacterLight") as DirectionalLight3D
	var light := maps.map_node.get_node("MapLight") as MapLight
	_check(is_equal_approx(lamp.light_energy, light.character_energy) and dbg.find_children("*", "Button", true, false).all(
		func(n: Node) -> bool: return not (n as Button).text.begins_with("Dungeon light")), "the maze has one light, with no switch in F1")
	var ground: Resource = load(map.terrain_dir.path_join("t3d_material.tres"))
	_check(bool(ground.get(&"projection_enabled")) and FileAccess.get_file_as_string(map.ground_scene).contains("cast_shadows = 0"),
		"steep banks are projected and the ground casts no shadow lines on them")

	# Place names: the lanes are the maze's, each clearing is named for its landmark.
	var named: Array[String] = []
	for spot: Vector2 in [Vector2(-10.0, 64.0), Vector2(-70.0, 82.0), Vector2(42.0, 48.0), Vector2(-52.0, 6.0),
			Vector2(64.0, -30.0), Vector2(-52.0, -64.0), Vector2(10.0, -106.0), Vector2(6.0, 8.0), Vector2(map.spawn.x, map.spawn.z)]:
		player.teleport(Vector3(spot.x, 0.5, spot.y))
		await _frames(8)
		named.append(String(main.call(&"get_current_area")))
	_check(named == ["The Mournbriar", "Fallen Giant", "Still Pond", "Standing Stones", "Broken Cart", "Hollow Stump",
		"The Hollow Court", "Hoard Nook", "Briar Camp"], "lanes, clearings and camp show their names: %s" % str(named))

	# A wipe clears the [E] prompt (something to press stands where the trainer was).
	var hud := main.get_node("HUD") as GameHUD
	var thing := Interactable.new()
	var reach_shape := CollisionShape3D.new()
	reach_shape.shape = SphereShape3D.new()
	(reach_shape.shape as SphereShape3D).radius = 2.0
	thing.add_child(reach_shape)
	maps.map_node.add_child(thing)
	thing.global_position = Vector3(-70.0, 1.0, 82.0)
	player.teleport(Vector3(-70.0, 0.5, 82.0))
	await _frames(40)
	var before: String = hud._prompt_label.text
	GameManager.whiteout()
	await _frames(40)
	_check(before == "[E] Interact" and hud._prompt_label.text.is_empty() and player.interaction_target() == null,
		"a wipe clears the [E] prompt (before '%s', after '%s')" % [before, hud._prompt_label.text])
	thing.queue_free()

	# The world map is framed on the maze.
	var world_map := main.get_node("WorldMap") as WorldMap
	world_map.open()
	await _frames(3)
	var view: Rect2 = map.view_rect()
	_check(view == Rect2(-140, -140, 280, 280) and world_map.image.texture is AtlasTexture
		and world_map.world_to_overlay(view.position).length() < 0.01
		and world_map.overlay_to_world(world_map.world_to_overlay(Vector2(30.0, -40.0))).distance_to(Vector2(30.0, -40.0)) < 0.01,
		"the world map shows the maze's square, and points on it map back")
	world_map.close()

	maps.travel(way_out)
	await maps.travelled
	await _frames(6)
	_check(MapManager.current_id() == lark.id and wc.units.size() == 1 and is_equal_approx(lamp.light_energy, 0.26),
		"back through the way out: one creature, the fill light as it was")

	# Every other change of map clears it too: a direct load (F1, boot) and loading a save.
	for way: String in ["a gate", "a direct load", "loading a save"]:
		var giver := get_tree().get_first_node_in_group(&"quest_giver") as QuestGiver
		player.teleport(giver.global_position + Vector3(1.0, 0.5, 0.0))
		await _frames(40)
		var shown: String = hud._prompt_label.text
		if way == "a gate":
			maps.travel(north)
			await maps.travelled
		elif way == "a direct load":
			maps.load_initial(map.id)
		else:
			GameManager.save_data.current_map = String(map.id)
			GameManager.save_data.map_position = map.spawn
			GameManager.save_data.has_map_position = true
			maps.boot_from_save(player)
		await _frames(20)
		_check(shown.contains("Talk to") and MapManager.current_id() == map.id and hud._prompt_label.text.is_empty(),
			"%s clears the [E] prompt (before '%s', after '%s')" % [way, shown, hud._prompt_label.text])
		maps.load_initial(lark.id)
		await _frames(10)
	_check(GameManager._input_locks == 0, "no input lock left after the dungeon checks")
	CompanionDriver.enabled = true
	main.queue_free()
	await _frames(2)


## Floods the current map's ground from grid square `from` over triangles of at most 45 degrees. x is mirrored when
## `flip` is -1, which splits each square the other way. Returns {"cells": squares reached, "top": the first spot more
## than 3 m up (or far off the maze), else null}.
func _flood_ground(from: Vector2i, flip: int) -> Dictionary:
	var heights: Dictionary = {}
	var h := func(x: int, z: int) -> float:
		var key := Vector2i(x, z)
		if not heights.has(key):
			heights[key] = WorldTerrain.height_at(x * flip, z)
		return heights[key]
	var first := Vector3i(from.x, from.y, 0)
	var seen: Dictionary = {first: true}
	var front: Array[Vector3i] = [first]
	var cells: Dictionary = {}
	while not front.is_empty():
		var t: Vector3i = front.pop_back()
		var x: int = t.x
		var z: int = t.y
		cells[Vector2i(x, z)] = true
		var top: float = maxf(h.call(x + 1, z), h.call(x, z + 1))
		top = maxf(top, h.call(x, z) if t.z == 0 else h.call(x + 1, z + 1))
		if top > 3.0 or absi(x) > 150 or absi(z) > 150:
			return {"cells": cells, "top": Vector2i(x * flip, z)}
		var around: Array[Vector3i] = [Vector3i(x, z, 1 - t.z)]
		if t.z == 0:
			around.append_array([Vector3i(x, z - 1, 1), Vector3i(x - 1, z, 1)])
		else:
			around.append_array([Vector3i(x + 1, z, 0), Vector3i(x, z + 1, 0)])
		for n: Vector3i in around:
			if seen.has(n):
				continue
			seen[n] = true
			var gx: float
			var gz: float
			if n.z == 0:
				gx = h.call(n.x + 1, n.y) - h.call(n.x, n.y)
				gz = h.call(n.x, n.y + 1) - h.call(n.x, n.y)
			else:
				gx = h.call(n.x + 1, n.y + 1) - h.call(n.x, n.y + 1)
				gz = h.call(n.x + 1, n.y + 1) - h.call(n.x + 1, n.y)
			if Vector2(gx, gz).length() <= 1.0:
				front.append(n)
	return {"cells": cells, "top": null}


## Runs and jumps at the walls of the maze on real physics: into every narrow V between two ways, at both sides of
## every straight stretch, and at every landmark. The trainer must never get up on top; the creature you steer (it
## can't jump) is pushed into the Vs too.
func _jump_at_walls(player: PlayerController, wc: WorldCombat, layout: Dictionary) -> void:
	var v := func(p: Array) -> Vector2: return Vector2(p[0], p[1])
	var ways: Dictionary = {}  # junction or bend -> the directions its ways leave in
	var straight: Array = []
	for lane: Array in layout["lanes"]:
		for k: int in lane.size() - 1:
			var a: Vector2 = v.call(lane[k])
			var b: Vector2 = v.call(lane[k + 1])
			for end: Array in [[a, b], [b, a]]:
				if not ways.has(end[0]):
					ways[end[0]] = []
				(ways[end[0]] as Array).append((end[1] as Vector2 - end[0] as Vector2).angle())
			var mid: Vector2 = a.lerp(b, 0.5)
			for side: float in [-1.0, 1.0]:
				straight.append([mid, (b - a).normalized().orthogonal() * side])
	var wedges: Array = []  # [start, direction]
	for at: Vector2 in ways:
		var angles: Array = ways[at]
		angles.sort()
		for i: int in angles.size():
			var gap: float = fposmod(float(angles[(i + 1) % angles.size()]) - float(angles[i]), TAU)
			if angles.size() > 1 and gap > 0.01 and gap < deg_to_rad(125.0):
				wedges.append([at, Vector2.from_angle(float(angles[i]) + gap * 0.5)])
	var props: Array = []
	for mark: Array in layout["landmarks"]:
		for i: int in 8:
			var d := Vector2.from_angle(i * TAU / 8.0)
			props.append([Vector2(mark[1], mark[2]) - d * 5.0, d])
	var speed: float = 8.0
	Engine.physics_ticks_per_second = roundi(60.0 * speed)
	Engine.max_physics_steps_per_frame = 64
	Engine.time_scale = speed
	var rig := player.get_node("CameraRig") as CameraRig
	var climbed: Array[Vector2] = []
	var highest: float = 0.0
	var runs: Array = wedges + straight + props
	for run: Array in runs:
		var start: Vector2 = run[0]
		var dir: Vector2 = run[1]
		player.teleport(Vector3(start.x, WorldTerrain.height_at(start.x, start.y) + 0.3, start.y))
		rig.rotation.y = atan2(-dir.x, -dir.y)
		for i: int in 6:
			await get_tree().physics_frame
		for i: int in 200:
			Input.action_press(&"move_forward")
			if i % 6 == 0:
				Input.action_press(&"jump")
			elif i % 6 == 3:
				Input.action_release(&"jump")
			await get_tree().physics_frame
			var y: float = player.global_position.y
			if player.is_on_floor():
				highest = maxf(highest, y)
			if (player.is_on_floor() and y > 3.0) or y < -3.0:
				climbed.append(player.global_position.snappedf(0.1).x * Vector2.RIGHT + player.global_position.snappedf(0.1).z * Vector2.DOWN)
				break
		Input.action_release(&"jump")
		Input.action_release(&"move_forward")
	_check(wedges.size() >= 10 and climbed.is_empty(), "jumping at %d narrow Vs, %d straight banks and %d landmark sides never gets on top (highest footing %.1f m; %s)" % [
		wedges.size(), straight.size(), props.size(), highest, str(climbed.slice(0, 4))])
	wc.begin_possession()
	await get_tree().physics_frame
	var body: CreatureAvatar = wc.avatar
	var up: Array[Vector2] = []
	for run: Array in wedges:
		var start: Vector2 = run[0]
		var dir: Vector2 = run[1]
		player.teleport(Vector3(start.x, WorldTerrain.height_at(start.x, start.y) + 0.3, start.y))
		body.global_position = player.global_position
		body.velocity = Vector3.ZERO
		rig.rotation.y = atan2(-dir.x, -dir.y)
		for i: int in 150:
			Input.action_press(&"move_forward")
			await get_tree().physics_frame
			if body.global_position.y > 3.0:
				up.append(start)
				break
		Input.action_release(&"move_forward")
	wc.end_possession()
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	Engine.max_physics_steps_per_frame = 8
	_check(up.is_empty(), "the creature you steer can't climb out of a V either %s" % str(up.slice(0, 4)))


## In a crowd only the target and hurt mobs keep their names; fighting ones show just a bar, idle ones nothing.
func _check_crowded_plates(main: Node3D, spawner: MobSpawner) -> void:
	spawner.set_physics_process(false)
	var aggro: bool = WildMob.aggro_enabled
	WildMob.aggro_enabled = false
	for m: WildMob in spawner.mobs:
		spawner.release(m)
	var a := _place_mob(spawner, 0, &"leafkit", 4, Vector3(45.0, 0.5, 0.0))
	await _seconds(0.25)
	_check(not a.crowded and a._nameplate.visible, "a mob on its own keeps its nameplate")
	var b := _place_mob(spawner, 1, &"leafkit", 4, Vector3(47.0, 0.5, 0.0))
	var c := _place_mob(spawner, 2, &"leafkit", 4, Vector3(45.0, 0.5, 2.0))
	await _seconds(0.25)
	_check(a.crowded and b.crowded and c.crowded and not (a._nameplate.visible or b._nameplate.visible or c._nameplate.visible)
		and not (a.bar.visible or b.bar.visible or c.bar.visible), "three idle mobs close together show no plates")
	# Standing still from here on, so distances are exact.
	for m: WildMob in [a, b, c]:
		m.set_physics_process(false)
	var dummy := Node3D.new()
	main.add_child(dummy)
	dummy.global_position = a.global_position + Vector3(0.0, 0.0, -1.0)
	a.pull(dummy)
	a.update_bar_visibility()
	_check(a.is_engaged() and a.bar.visible and not a._nameplate.visible, "an engaged mob in a crowd shows only its bar")
	b.set_targeted(true)
	_check(b._nameplate.visible and b.bar.visible and b._nameplate.outline_render_priority > c._nameplate.render_priority
		and b.bar.border.material_override.render_priority > a.bar.fill_material.render_priority, "the target shows name and bar, drawn over the others")
	b.set_targeted(false)
	_check(not b._nameplate.visible and not b.bar.visible, "no longer the target: the plate hides again")
	c.unit.take_damage(1.0)
	c.update_bar_visibility()
	_check(c._nameplate.visible and c.bar.visible, "a hurt mob in a crowd keeps name and bar")
	b.global_position = a.global_position + Vector3(6.5, 0.0, 0.0)
	a._update_crowded()
	var held: bool = a.crowded
	b.global_position = a.global_position + Vector3(7.5, 0.0, 0.0)
	a._update_crowded()
	a.update_bar_visibility()
	var left: bool = not a.crowded and a._nameplate.visible
	b.global_position = a.global_position + Vector3(6.5, 0.0, 0.0)
	a._update_crowded()
	_check(held and left and not a.crowded, "leaving a crowd takes 7 m, joining one 6 m, so plates don't flicker")
	dummy.queue_free()
	WildMob.aggro_enabled = aggro
	for m: WildMob in spawner.mobs:
		spawner.release(m)


## Six mobs pulled from the same side end up around the target, apart from each other and standing still.
func _check_mob_separation(main: Node3D, spawner: MobSpawner) -> void:
	spawner.set_physics_process(false)
	var dummy := Node3D.new()
	main.add_child(dummy)
	dummy.global_position = Vector3(45.0, 0.0, 0.0)
	dummy.add_to_group(&"mob_target")
	var pack: Array[WildMob] = spawner.mobs.slice(0, 6)
	for i: int in 6:
		var m: WildMob = pack[i]
		spawner.release(m)
		m.spawn(CreatureInstance.create(CreatureDB.get_creature(&"leafkit"), 4),
			Vector3(54.0 + 0.2 * i, 0.5, 0.1 * (i % 2)), CombatConfig.AI_TICK * i / 6.0, dummy.global_position, 0.0)
		m.pull(dummy)
	await _seconds(5.0)
	var before: Array[Vector3] = []
	for m: WildMob in pack:
		before.append(m.global_position)
	var fighting: int = 0
	var samples: int = 0
	for i: int in 20:
		await _seconds(0.1)
		for m: WildMob in pack:
			samples += 1
			fighting += 1 if m.state == WildMob.State.ATTACK else 0
	var closest: float = INF
	var drift: float = 0.0
	for i: int in 6:
		drift = maxf(drift, WildMob._flat_dist(before[i], spawner.mobs[i].global_position))
		for j: int in range(i + 1, 6):
			closest = minf(closest, WildMob._flat_dist(spawner.mobs[i].global_position, spawner.mobs[j].global_position))
	_check(closest >= 0.8, "six mobs chasing one target settle at distinct positions (closest pair %.2f m)" % closest)
	_check(fighting == samples and drift < 0.1, "the settled pack keeps attacking and stands still (%d/%d in range, drift %.3f m in 2 s)" % [fighting, samples, drift])
	dummy.remove_from_group(&"mob_target")
	dummy.queue_free()
	for m: WildMob in pack:
		spawner.release(m)


func _test_world_combat() -> void:
	WorldCombat.enabled = true
	CompanionDriver.enabled = false  # these checks stage every hit by hand
	_fresh_game(100)
	var main: Node3D = await _spawn_main()
	var wc := main.get_node("WorldCombat") as WorldCombat
	var player := main.get_node("Player") as PlayerController
	var rig := player.get_node("CameraRig") as CameraRig
	var dbg := main.get_node("DebugPanel") as DebugPanel
	var menu := main.get_node("StartMenu") as StartMenu
	var spawner := main.get_node("MobSpawner") as MobSpawner
	var avatar := wc.avatar
	var events: Array[StringName] = []
	var record := func(id: StringName, _data: Dictionary) -> void: events.append(id)
	GameManager.game_event.connect(record)
	var notices: Array[String] = []
	wc.notice.connect(func(t: String) -> void: notices.append(t))
	await _frames(3)

	# Avatar: follows the trainer, mirrors its visibility, snaps back on respawn and teleport.
	_check(avatar.visible and avatar.creature == GameManager.get_party()[0] and avatar.is_in_group(&"mob_target")
		and wc.state == WorldCombat.State.EXPLORING and rig.get_follow_target() == player and rig.top_level,
		"the lead creature walks beside the trainer; the camera follows the trainer")
	player.visible = false
	await _frames(2)
	var hidden: bool = not avatar.visible
	player.visible = true
	await _frames(2)
	_check(hidden and avatar.visible, "the creature hides with the trainer (summon cinematic)")
	avatar.global_position = Vector3(90.0, 0.5, 0.0)
	player.respawn()
	var snapped_respawn: bool = avatar.global_position.distance_to(player.global_position) < 3.0
	dbg.teleport("Goldmeadow")
	_check(snapped_respawn and avatar.global_position.distance_to(player.global_position) < 3.0, "the creature snaps to the trainer on respawn and teleport")

	# Tutorial: mobs hit softer while it is active.
	await _frames(1)
	var soft: bool = is_equal_approx(WildMob.damage_mult, CombatConfig.TUTORIAL_MOB_DAMAGE)
	GameManager.set_tutorial_step(SaveData.TUTORIAL_DONE)
	await _frames(1)
	_check(soft and is_equal_approx(WildMob.damage_mult, 1.0), "mob damage x0.7 during the tutorial, x1 after")

	# Controlled mob layout in front of the camera (yaw 0 looks down -Z). No aggro while targeting.
	spawner.set_physics_process(false)
	for m: WildMob in spawner.mobs:
		spawner.release(m)
	WildMob.aggro_enabled = false
	player.teleport(Vector3(45.0, 0.5, 2.0))
	rig.rotation.y = 0.0
	await _frames(2)
	var a := _place_mob(spawner, 0, &"leafkit", 5, Vector3(45.0, 0.5, -7.0))     # ahead, 9 m
	var c := _place_mob(spawner, 1, &"pebblepup", 5, Vector3(45.0, 0.5, -18.0))  # ahead, 20 m
	var b := _place_mob(spawner, 2, &"sparkmouse", 5, Vector3(51.0, 0.5, -10.0)) # off to the side
	var behind := _place_mob(spawner, 3, &"splashling", 5, Vector3(45.0, 0.5, 12.0))
	var far := _place_mob(spawner, 4, &"emberpup", 5, Vector3(45.0, 0.5, -40.0))
	var cands := wc.target_candidates()
	_check(cands == [a, c, b] and not cands.has(behind) and not cands.has(far), "Tab candidates: in front, within 40 m, by angle then distance")
	await _tab()
	var first: WildMob = wc.target
	await _tab()
	var second: WildMob = wc.target
	await _tab()
	var third: WildMob = wc.target
	await _tab()
	var wrapped: WildMob = wc.target
	await _tab(true)
	_check(first == a and second == c and third == b and wrapped == a and wc.target == b, "Tab cycles a, c, b and wraps; Shift+Tab goes back")

	# Tab with a focused Button still targets and leaves GUI focus alone.
	var layer := CanvasLayer.new()
	main.add_child(layer)
	var focus_btn := Button.new()
	focus_btn.text = "focus"
	focus_btn.focus_mode = Control.FOCUS_ALL
	var other_btn := Button.new()
	other_btn.focus_mode = Control.FOCUS_ALL
	layer.add_child(focus_btn)
	layer.add_child(other_btn)
	await _frames(1)
	focus_btn.grab_focus()
	await _tab()
	_check(wc.target == a and get_viewport().gui_get_focus_owner() == focus_btn, "Tab targets even with a Button focused, and focus does not move")
	focus_btn.release_focus()
	layer.queue_free()

	# Esc clears the target first; with no target Esc opens the pause menu.
	await _tap_key(KEY_ESCAPE)
	var cleared: bool = wc.target == null and not menu.is_open
	await _tap_key(KEY_ESCAPE)
	_check(cleared and menu.is_open and menu.mode == StartMenu.Mode.PAUSE, "Esc clears the target, then a second Esc opens the pause menu")
	menu.resume_button.pressed.emit()
	await _frames(1)

	# Village: no engaging inside it.
	wc.set_target(a)
	player.teleport(Vector3(10.0, 0.5, 10.0))
	await _frames(2)
	_check(not wc.use_ability(0) and wc.state == WorldCombat.State.EXPLORING and notices.has("You can't fight in the village."),
		"abilities can't start a fight inside the village")
	player.teleport(Vector3(45.0, 0.5, 2.0))
	await _frames(2)

	# Possession: an ability key on a target hands control and camera to the creature.
	wc.set_target(a)
	var started: bool = wc.use_ability(0)
	_check(not started and wc.state == WorldCombat.State.POSSESSED and not player.controls_enabled
		and avatar.mode == CreatureAvatar.Mode.CONTROLLED and rig.get_follow_target() == avatar and notices.has("Out of range"),
		"an ability on a far target possesses the creature (out of range, no hit yet)")
	await _seconds(CombatConfig.CAMERA_BLEND + 0.1)
	_check(not rig.is_blending() and rig.global_position.distance_to(avatar.global_position + Vector3.UP * CameraRig.FOLLOW_HEIGHT) < 0.3,
		"the camera blends onto the creature in 0.4 s")
	_check(GameManager._input_locks == 0, "possession never takes the input lock")

	# First hit starts combat; killing the only mob ends it and pays out.
	avatar.global_position = a.global_position + Vector3(0.0, 0.0, 1.5)
	avatar.face_towards(a.global_position)
	await _frames(2)
	var tokens0: int = GameManager.get_tokens()
	var xp0: int = wc.unit.inst.xp + wc.unit.inst.level * 100000
	a.unit.take_damage(a.unit.max_hp - 1.0)
	await _seconds(0.1)
	_check(wc.in_combat and events.has(&"battle_started"), "the first hit starts combat (battle_started)")
	var limit: int = Time.get_ticks_msec() + 6000
	while a.is_alive() and Time.get_ticks_msec() < limit:
		await _frames(2)
	await _frames(2)
	_check(not a.is_alive() and events.has(&"battle_won") and GameManager.get_tokens() > tokens0
		and wc.unit.inst.xp + wc.unit.inst.level * 100000 > xp0, "a kill pays tokens and XP through the shared reward path")
	_check(wc.state == WorldCombat.State.EXPLORING and player.controls_enabled and rig.get_follow_target() == player and not wc.in_combat,
		"with every engaged mob dead, control returns to the trainer")
	_check(GameManager._input_locks == 0, "lock count still 0 after combat")

	# The active creature faints: the next living party member steps in on the same spot, in the same fight.
	GameManager.add_creature(CreatureDB.get_creature(&"leafkit"), 5)
	await _frames(1)
	var lead: CreatureInstance = GameManager.get_party()[0]
	var reserve: CreatureInstance = GameManager.get_party()[1]
	avatar.global_position = b.global_position + Vector3(0.0, 0.0, 1.5)
	wc.set_target(b)
	wc.begin_possession()
	b.pull(avatar)
	wc.unit.hp = 0.5
	wc._on_mob_strike(b, CombatMath.auto_move())
	_check(wc.avatars.size() == 1 and lead.is_fainted() and events.has(&"creature_fainted") and wc.unit.inst == reserve and avatar.creature == reserve
		and avatar.mode == CreatureAvatar.Mode.CONTROLLED and avatar.global_position.distance_to(b.global_position) < 3.0 and b.target == avatar
		and wc.state == WorldCombat.State.POSSESSED, "when the active creature faints, the next one steps in on the spot and the fight goes on")

	# Defeat: none left -> whiteout (tokens never below 0), team healed, trainer respawned, mobs evade.
	GameManager.save_data.tokens = 5
	var b_evaded: Array[bool] = [false]
	b.evade_started.connect(func(_m: WildMob) -> void: b_evaded[0] = true)
	wc.unit.hp = 0.5
	wc._on_mob_strike(b, CombatMath.auto_move())
	await _frames(2)
	_check(GameManager.get_tokens() == 0 and GameManager.has_living_party_member() and lead.current_hp == lead.get_max_hp()
		and player.global_position.distance_to(player.spawn_position) < 1.0 and wc.state == WorldCombat.State.EXPLORING
		and b_evaded[0] and avatar.global_position.distance_to(player.global_position) < 3.0,
		"defeat: lose up to the penalty (never below 0), team healed, trainer and creature respawn, mobs evade")

	# HP regen out of combat: nothing before the 5 s delay, then 2% of max HP per second.
	wc.unit.take_damage(wc.unit.max_hp * 0.5)
	wc.since_combat = 0.0
	var hp_a: float = wc.unit.hp
	await _seconds(0.5)
	var no_regen_yet: bool = is_equal_approx(wc.unit.hp, hp_a)
	wc.since_combat = CombatConfig.HP_REGEN_DELAY
	var hp_b: float = wc.unit.hp
	await _seconds(1.0)
	var gained: float = wc.unit.hp - hp_b
	var expect: float = wc.unit.max_hp * CombatConfig.HP_REGEN_PER_SEC
	_check(no_regen_yet and gained > expect * 0.8 and gained < expect * 1.3, "HP regen waits 5 s, then 2%%/s (%.1f of %.1f)" % [gained, expect])

	# --- Stage (e): HUD, floating text, target ring, orb throw ---
	var hud := main.get_node("CombatHUD") as CombatHUD
	WildMob.aggro_enabled = false
	player.teleport(Vector3(45.0, 0.5, 2.0))
	await _frames(2)
	var orb_mob := _place_mob(spawner, 0, &"leafkit", 4, Vector3(45.0, 0.5, -4.0))
	wc.set_target(orb_mob)
	await _frames(2)
	_check(hud.is_in_group(&"hud") and hud.root.visible and hud.target_frame.visible and hud.hotbar.visible
		and wc.ring.visible and hud._target_name.text == orb_mob.get_instance().get_display_name(),
		"targeting shows the target frame, hotbar and ring")
	var slots_ok: bool = true
	for i: int in CombatHUD.SLOTS:
		slots_ok = slots_ok and hud._slots[i].visible == (i < wc.unit.inst.data.kit_ids.size())
	_check(slots_ok and hud._slot_names[0].text == wc.unit.moves[0].display_name, "the hotbar lists the creature's moves")
	_check(CombatMath.level_color(-6) != CombatMath.level_color(0) and CombatMath.level_color(0) != CombatMath.level_color(4),
		"target level colours differ for gray / yellow / red")

	# Floating text: a pool of 20, reused (no new nodes), crit pulse off with Reduced effects.
	var text_nodes: int = wc.combat_text.get_child_count()
	for i: int in 30:
		wc.floating_text.emit(orb_mob.global_position, str(i), WorldCombat.Kind.DAMAGE_OUT, i == 29)
	_check(wc.combat_text.get_child_count() == CombatConfig.TEXT_POOL and text_nodes == CombatConfig.TEXT_POOL
		and wc.combat_text.active_count() == CombatConfig.TEXT_POOL, "30 floating texts reuse the 20-label pool")
	FxSettings.set_reduced(true)
	wc.floating_text.emit(orb_mob.global_position, "9", WorldCombat.Kind.DAMAGE_OUT, true)
	var last: int = (wc.combat_text._next - 1 + CombatConfig.TEXT_POOL) % CombatConfig.TEXT_POOL
	var no_pulse: bool = not wc.combat_text._crit[last]
	FxSettings.set_reduced(false)
	await _seconds(CombatText.LIFE + 0.1)
	_check(no_pulse and wc.combat_text.active_count() == 0, "Reduced effects drops the crit pulse; texts fade out after 1 s")

	# Orb: refused with no orbs and on an evading mob; T starts a 2.5 s cast.
	GameManager.save_data.inventory.clear()
	notices.clear()
	_check(not wc.throw_orb() and notices.has("No orbs. Buy orbs from the merchant in town."), "no orbs: T says where to buy them")
	GameManager.add_item(&"great_orb", 1)
	GameManager.add_item(&"basic_orb", 2)
	_check(WorldCombat.cheapest_orb().id == &"basic_orb", "T picks the cheapest owned orb")
	orb_mob.force_evade()
	_check(not wc.throw_orb() and notices.has("It's evading!"), "no orb throw at an evading mob")
	orb_mob = _place_mob(spawner, 0, &"leafkit", 4, Vector3(45.0, 0.5, -4.0))
	wc.set_target(orb_mob)
	await _frames(1)

	# Cancelled throws use no orb: moving, out of range, target dead, target evading.
	var orbs0: int = GameManager.get_item_count(&"basic_orb")
	avatar.face_towards(orb_mob.global_position)
	_check(wc.throw_orb() and wc.state == WorldCombat.State.POSSESSED and wc.orb_item != null, "T starts the throw (possessing the creature)")
	await _frames(2)
	_check(hud.cast_bar.visible and hud._cast_label.text.contains("Basic"), "the cast bar shows the throw")
	var t_cancel: bool = not wc.throw_orb() and wc.orb_item == null
	wc.throw_orb()
	avatar.input_dir = Vector2(1.0, 0.0)
	wc._tick_orb(0.016)
	var moved_cancel: bool = t_cancel and wc.orb_item == null
	avatar.input_dir = Vector2.ZERO
	wc.throw_orb()
	orb_mob.global_position = avatar.global_position + Vector3(0.0, 0.0, -(CombatConfig.ORB_RANGE + 2.0))
	wc._tick_orb(0.016)
	var range_cancel: bool = wc.orb_item == null
	orb_mob.global_position = avatar.global_position + Vector3(0.0, 0.0, -4.0)
	wc.throw_orb()
	orb_mob.force_evade()
	wc._tick_orb(0.016)
	var evade_cancel: bool = wc.orb_item == null
	orb_mob = _place_mob(spawner, 0, &"leafkit", 4, avatar.global_position + Vector3(0.0, 0.0, -3.0))
	wc.set_target(orb_mob)
	wc.throw_orb()
	orb_mob.take_hit(1e9, null)
	wc._tick_orb(0.016)
	var dead_cancel: bool = wc.orb_item == null
	_check(moved_cancel and range_cancel and evade_cancel and dead_cancel and GameManager.get_item_count(&"basic_orb") == orbs0,
		"T again, moving, range, evade and death cancel the throw without using an orb")

	# Failure: one orb used, the mob stays and fights. Success: one orb used, creature added, mob gone.
	var fail_mob := _place_mob(spawner, 1, &"leafkit", 4, avatar.global_position + Vector3(0.0, 0.0, -3.0))
	wc.set_target(fail_mob)
	seed(7)
	var caught_species: StringName = fail_mob.get_instance().data.id
	var outcomes: Array = []
	wc.orb_result.connect(func(m: WildMob, ok: bool) -> void: outcomes.append([m, ok]))
	fail_mob.unit.hp = fail_mob.unit.max_hp  # full HP: low catch chance
	var basic_before: int = GameManager.get_item_count(&"basic_orb")
	var tries: int = 0
	while tries < 12 and (outcomes.is_empty() or outcomes[-1][1]):
		outcomes.clear()
		if not fail_mob.is_alive():
			fail_mob = _place_mob(spawner, 1, &"leafkit", 4, avatar.global_position + Vector3(0.0, 0.0, -3.0))
			wc.set_target(fail_mob)
		GameManager.add_item(&"basic_orb", 1)
		basic_before = GameManager.get_item_count(&"basic_orb")
		wc.throw_orb()
		wc._tick_orb(CombatConfig.ORB_CAST + 0.1)
		tries += 1
	_check(not outcomes.is_empty() and not outcomes[-1][1] and fail_mob.is_alive() and fail_mob.is_engaged()
		and GameManager.get_item_count(&"basic_orb") == basic_before - 1, "a failed orb uses one orb and the mob keeps fighting")
	var caught_seen: Array[bool] = [false]
	var on_caught := func(id: StringName, _d: Dictionary) -> void:
		if id == &"creature_caught":
			caught_seen[0] = true
	GameManager.game_event.connect(on_caught)
	fail_mob.unit.hp = 1.0  # nearly fainted: high chance
	outcomes.clear()
	tries = 0
	var roster0: int = GameManager.save_data.roster.size()
	var owned0: CreatureInstance = GameManager.find_instance(caught_species)
	var dupes0: int = owned0.duplicates if owned0 != null else -1
	while tries < 12 and (outcomes.is_empty() or not outcomes[-1][1]):
		outcomes.clear()
		if not fail_mob.is_alive():
			fail_mob = _place_mob(spawner, 1, &"leafkit", 4, avatar.global_position + Vector3(0.0, 0.0, -3.0))
			fail_mob.unit.hp = 1.0
			wc.set_target(fail_mob)
		basic_before = GameManager.get_item_count(&"basic_orb")
		if basic_before == 0:
			GameManager.add_item(&"basic_orb", 1)
			basic_before = 1
		wc.throw_orb()
		wc._tick_orb(CombatConfig.ORB_CAST + 0.1)
		tries += 1
	GameManager.game_event.disconnect(on_caught)
	_check(not outcomes.is_empty() and outcomes[-1][1] and caught_seen[0] and fail_mob.state == WildMob.State.POOLED
		and GameManager.get_item_count(&"basic_orb") == basic_before - 1 and wc.target == null
		and GameManager.has_species(caught_species), "a caught mob is removed from the world and used exactly one orb")
	var owned1: CreatureInstance = GameManager.find_instance(caught_species)
	_check((owned0 == null and GameManager.save_data.roster.size() == roster0 + 1)
		or (owned0 != null and owned1.duplicates == dupes0 + 1 and GameManager.save_data.roster.size() == roster0),
		"the catch adds the creature (or +1 duplicate when already owned)")
	_check(b.state == WildMob.State.POOLED or b.partner == null, "a caught mob leaves the world")

	# --- Facing ---
	var fwd := Vector3(0.0, 0.0, -1.0)
	var o := Vector3.ZERO
	var at_deg := func(deg: float) -> Vector3: return Vector3(sin(deg_to_rad(deg)), 0.0, -cos(deg_to_rad(deg))) * 5.0
	_check(CombatMath.is_facing(o, fwd, at_deg.call(30.0), 70.0) and CombatMath.is_facing(o, fwd, at_deg.call(70.0), 70.0)
		and CombatMath.is_facing(o, fwd, at_deg.call(-70.0), 70.0) and not CombatMath.is_facing(o, fwd, at_deg.call(70.5), 70.0)
		and not CombatMath.is_facing(o, fwd, at_deg.call(180.0), 70.0) and CombatMath.is_facing(o, fwd, o, 70.0),
		"facing: inside 30, exactly 70 (both sides), not 70.5 or behind; same spot counts")
	_check(is_equal_approx(CombatConfig.FACING_HALF_ANGLE, 90.0) and CombatMath.is_facing(o, fwd, at_deg.call(85.0), CombatConfig.FACING_HALF_ANGLE)
		and not CombatMath.is_facing(o, fwd, at_deg.call(95.0), CombatConfig.FACING_HALF_ANGLE),
		"in-game facing is the front half (90 degrees): 85 counts, 95 does not")
	WildMob.aggro_enabled = false
	for m: WildMob in spawner.mobs:
		spawner.release(m)
	wc.end_possession()
	await _frames(2)
	var fmob := _place_mob(spawner, 2, &"pebblepup", 5, avatar.global_position + Vector3(0.0, 0.0, -2.0))
	fmob.unit.hp = fmob.unit.max_hp
	wc.set_target(fmob)
	avatar.face_towards(avatar.global_position + Vector3(0.0, 0.0, 5.0))  # turned away
	_check(not wc.is_facing_target(), "the creature turned away does not face the target")
	notices.clear()
	var u: CombatUnit = wc.unit
	var gcd0: float = u.gcd_left
	var cds0: PackedFloat32Array = u.cooldowns.duplicate()
	var focus0: float = u.focus
	var orb_count0: int = GameManager.get_item_count(&"basic_orb") + GameManager.get_item_count(&"great_orb")
	var r1: bool = wc.use_ability(0)
	var r2: bool = wc.use_ability(1 if u.moves.size() > 1 else 0)
	var r3: bool = wc.throw_orb()
	_check(not r1 and not r2 and not r3 and is_equal_approx(u.gcd_left, gcd0) and u.cooldowns == cds0 and is_equal_approx(u.focus, focus0)
		and wc.orb_item == null and GameManager.get_item_count(&"basic_orb") + GameManager.get_item_count(&"great_orb") == orb_count0,
		"not facing: abilities and the orb spend no GCD, cooldown, focus or orb")
	_check(notices.count("You must face your target") == 1, "the facing message shows once for three quick tries")
	wc._process(CombatConfig.NOTICE_REPEAT + 0.05)
	wc.use_ability(0)
	_check(notices.count("You must face your target") == 2, "and again after 0.4 s")

	# Auto-attack waits while turned away (timer not reset), then swings as soon as the target is faced.
	await _frames(2)
	var hp_full: float = fmob.unit.hp
	var limit_aa: int = Time.get_ticks_msec() + 2500
	var timer_ok: bool = true
	while Time.get_ticks_msec() < limit_aa:
		await _frames(1)
		avatar.global_position = fmob.global_position + Vector3(0.0, 0.0, 2.0)
		timer_ok = timer_ok and u.swing_left <= CombatConfig.SWING_TIME
	_check(is_equal_approx(fmob.unit.hp, hp_full) and is_zero_approx(u.swing_left) and timer_ok,
		"turned away: no swings, the swing timer waits at ready")
	var misses: Array[int] = [0]
	var on_text := func(_p: Vector3, txt: String, _k: int, _c: bool) -> void:
		if txt == "Miss":
			misses[0] += 1
	wc.floating_text.connect(on_text)
	avatar.face_towards(fmob.global_position)
	await _frames(2)
	wc.floating_text.disconnect(on_text)
	_check((fmob.unit.hp < hp_full or misses[0] > 0) and u.swing_left > CombatConfig.SWING_TIME - 0.2,
		"facing again: the waiting swing goes off at once")

	# Turning in place does not cancel a cast; moving does.
	var cast_i: int = -1
	for i: int in u.moves.size():
		if CombatMath.cast_time(u.moves[i]) > 0.0:
			cast_i = i
	if cast_i < 0:
		var slow := MoveData.new()
		slow.display_name = "Test Cast"
		slow.power = 70
		slow.accuracy = 1.0
		slow.element = u.moves[0].element
		u.moves.append(slow)
		u.cooldowns.append(0.0)
		cast_i = u.moves.size() - 1
	u.gcd_left = 0.0
	u.cooldowns[cast_i] = 0.0
	u.focus = CombatConfig.FOCUS_MAX
	var started_cast: bool = wc.use_ability(cast_i) and u.is_casting()
	avatar.face_towards(avatar.global_position + Vector3(0.0, 0.0, 5.0))  # turn round in place
	avatar.input_dir = Vector2.ZERO
	await _seconds(0.3)
	var still_casting: bool = u.is_casting()
	avatar.face_towards(fmob.global_position)
	u.cancel_cast()
	u.gcd_left = 0.0
	u.cooldowns[cast_i] = 0.0
	wc.use_ability(cast_i)
	Input.action_press(&"move_left")
	await _frames(3)
	Input.action_release(&"move_left")
	await _frames(1)
	_check(started_cast and still_casting and not u.is_casting() and notices.has("Interrupted"),
		"turning in place keeps a cast going; moving interrupts it")
	await _check_presses(wc, hud, fmob, cast_i)
	wc.set_target(null)

	# Target ring: red disc + rim, only under a living, non-evading target.
	var ring: TargetRing = wc.ring
	wc.set_target(fmob)
	await _frames(2)
	var patch_top: float = 0.07
	var ground_y: float = WorldTerrain.height_at(fmob.global_position.x, fmob.global_position.z)
	_check(ring.visible and is_equal_approx(ring.radius(), WildMob.COLLISION_RADIUS * 1.6) and is_equal_approx(ring.scale.x, ring.radius())
		and ring.global_position.y - ground_y >= patch_top + 0.005 and ring.global_position.y - ground_y <= 0.12
		and Vector2(ring.global_position.x - fmob.global_position.x, ring.global_position.z - fmob.global_position.z).length() < 0.01,
		"the ring sits under the target just above the ground (%.3f m), radius 0.72, clear of the grass-patch top" % (ring.global_position.y - ground_y))
	_check(ring.rim_material().no_depth_test == TargetRing.RIM_IGNORES_DEPTH and not ring.disc_material().no_depth_test
		and ring.disc_material().albedo_color.r > 0.8 and ring.disc.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		"rim and disc depth-tested (the creature hides the far side), red, no shadows")
	FxSettings.set_reduced(true)
	await _frames(3)
	var a1: float = ring.disc_material().albedo_color.a
	await _seconds(0.5)
	var static_alpha: bool = is_equal_approx(a1, TargetRing.DISC_ALPHA) and is_equal_approx(ring.disc_material().albedo_color.a, a1)
	FxSettings.set_reduced(false)
	_check(static_alpha, "Reduced effects: the disc is static at alpha 0.40")
	await _tap_key(KEY_ESCAPE)
	var esc_hidden: bool = not ring.visible and wc.target == null
	wc.set_target(fmob)
	fmob.force_evade()
	await _frames(2)
	var evade_hidden: bool = not ring.visible
	var dmob := _place_mob(spawner, 3, &"leafkit", 4, avatar.global_position + Vector3(0.0, 0.0, -2.0))
	wc.set_target(dmob)
	await _frames(1)
	var shown_again: bool = ring.visible
	dmob.take_hit(1e9, null)
	await _frames(2)
	_check(esc_hidden and evade_hidden and shown_again and not ring.visible, "the ring hides on Esc, evade and death")
	fmob = _place_mob(spawner, 2, &"pebblepup", 5, avatar.global_position + Vector3(0.0, 0.0, -2.0))

	# Overhead HP bar: fill follows HP, colour bands, red border on the target, visibility rules, reuse.
	wc.set_target(null)
	await _frames(1)
	var hb: OverheadBar = fmob.bar
	_check(hb.visible and is_equal_approx(hb.ratio, 1.0) and hb.border.material_override == OverheadBar.border_material(false)
		and hb.get_child_count() == 3, "a nearby mob shows a full bar (3 quads) with a gray border")
	fmob.take_hit(fmob.unit.max_hp * 0.4, avatar)
	var r_hit: float = hb.ratio
	var c_hit: Color = hb.fill_material.get_shader_parameter(&"color")
	_check(absf(r_hit - fmob.unit.hp_ratio()) < 0.001 and c_hit == OverheadBar.GREEN, "after a hit the fill matches HP (%.2f), still green" % r_hit)
	fmob.take_hit(fmob.unit.max_hp * 0.2, avatar)
	var c_mid: Color = hb.fill_material.get_shader_parameter(&"color")
	fmob.take_hit(fmob.unit.max_hp * 0.3, avatar)
	var c_low: Color = hb.fill_material.get_shader_parameter(&"color")
	_check(c_mid == OverheadBar.YELLOW and c_low == OverheadBar.RED and absf(hb.ratio - fmob.unit.hp_ratio()) < 0.001,
		"fill turns yellow at 40% and red at 10%")
	wc.set_target(fmob)
	var red_border: bool = hb.border.material_override == OverheadBar.border_material(true) and fmob.targeted
	wc.set_target(null)
	_check(red_border and hb.border.material_override == OverheadBar.border_material(false) and not fmob.targeted,
		"the border turns red on target and gray again on untarget")
	fmob.force_evade()
	await _frames(1)
	var hidden_evade: bool = not hb.visible
	var limit_home: int = Time.get_ticks_msec() + 8000
	while fmob.state == WildMob.State.EVADE and Time.get_ticks_msec() < limit_home:
		await _frames(2)
	await _seconds(0.15)
	_check(hidden_evade and is_equal_approx(hb.ratio, 1.0) and hb.fill_material.get_shader_parameter(&"color") == OverheadBar.GREEN,
		"hidden while evading; full and green again after the heal at home")
	# Distance rule: idle at full HP shows within 25 m, hides beyond.
	var far_mob := _place_mob(spawner, 4, &"leafkit", 4, player.global_position + Vector3(20.0, 0.0, 0.0))
	await _seconds(0.15)
	var near_shown: bool = far_mob.bar.visible
	far_mob.global_position = player.global_position + Vector3(32.0, 0.0, 0.0)
	avatar.global_position = player.global_position
	await _seconds(0.15)
	_check(near_shown and not far_mob.bar.visible, "an idle full-HP mob shows its bar at 20 m, not at 32 m")
	wc.set_target(far_mob)
	await _frames(1)
	var shown_targeted: bool = far_mob.bar.visible
	far_mob.take_hit(1e9, null)
	await _frames(1)
	_check(shown_targeted and not far_mob.bar.visible, "targeted shows it at any distance; dead hides it")
	# Reuse: a pooled shell respawned as another species/level resets nameplate and bar.
	wc.set_target(fmob)
	fmob.take_hit(fmob.unit.max_hp * 0.5, avatar)
	spawner.release(fmob)
	var reused := _place_mob(spawner, 2, &"sparkmouse", 7, avatar.global_position + Vector3(0.0, 0.0, -2.0))
	await _frames(1)
	_check(reused == fmob and fmob._nameplate.text.contains("Lv7") and fmob._nameplate.text.contains(fmob.get_instance().get_display_name())
		and is_equal_approx(fmob.bar.ratio, 1.0) and not fmob.targeted
		and fmob.bar.border.material_override == OverheadBar.border_material(false), "a reused mob shell gets a fresh nameplate and bar")
	# Warm-up: everything a first fight shows, drawn briefly under the camera, then freed; the HUD is as before.
	OverheadBar.warmed_up = false
	CombatWarmup.done = false
	var cam: Camera3D = get_viewport().get_camera_3d()
	var cam_children: int = cam.get_child_count()
	var hud_shown: bool = hud.root.visible
	CombatWarmup.run(cam)
	var during: bool = cam.get_child_count() == cam_children + 1
	while not CombatWarmup.done:
		await _frames(1)
	await _frames(2)
	var warmed: Dictionary = CombatWarmup.last_report["items"]
	_check(during and OverheadBar.warmed_up and cam.get_child_count() == cam_children and hud.root.visible == hud_shown
		and is_equal_approx(hud.root.modulate.a, 1.0), "the combat warm-up draws under the camera, then cleans up after itself")
	_check(warmed.has("target ring") and warmed.has("combat text") and warmed.has("combat hud")
		and warmed.keys().filter(func(k: String) -> bool: return k.begins_with("creature ")).size() >= 5,
		"the warm-up covers ring, text, HUD and the species around the village (%d items)" % warmed.size())

	# No per-frame allocations: resources and nodes stay the same over 100 frames of a fight.
	fmob.unit.hp = fmob.unit.max_hp
	wc.set_target(fmob)
	avatar.global_position = fmob.global_position + Vector3(0.0, 0.0, 1.5)
	avatar.face_towards(fmob.global_position)
	wc.begin_possession()
	fmob.pull(avatar)
	await _frames(20)
	var res0: int = int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT))
	var nodes0: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var ring_mat0: Material = ring.disc.material_override
	var fill_mat0: Material = fmob.bar.fill_material
	for i: int in 100:
		if fmob.unit.hp < fmob.unit.max_hp * 0.3:
			fmob.unit.hp = fmob.unit.max_hp
		await _frames(1)
	var res1: int = int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT))
	var nodes1: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	_check(res1 == res0 and nodes1 == nodes0 and ring.disc.material_override == ring_mat0 and fmob.bar.fill_material == fill_mat0,
		"100 fight frames: resources %d -> %d, nodes %d -> %d, same ring/bar materials" % [res0, res1, nodes0, nodes1])
	wc.end_possession()

	# A mob's first hit auto-targets it when nothing is targeted.
	wc.set_target(null)
	fmob.pull(avatar)
	wc._on_mob_strike(fmob, CombatMath.auto_move())
	_check(wc.target == fmob, "the first mob to hit us becomes the target when none is set")

	# Pause: a menu freezes combat timers.
	GameManager.push_ui_lock()
	await _frames(2)
	var frozen: float = wc.unit.hp
	await _seconds(0.4)
	var held: bool = is_equal_approx(wc.unit.hp, frozen)
	GameManager.pop_ui_lock()
	_check(held and GameManager._input_locks == 0, "world combat freezes while a menu is open")

	GameManager.game_event.disconnect(record)
	spawner.set_physics_process(true)
	main.queue_free()
	await _frames(2)
	WorldCombat.enabled = false
	WildMob.aggro_enabled = true


# --- Tutorial walkthrough with world combat (Goldmeadow) --------------------------

# --- Quests ------------------------------------------------------------------------

func _objective(type: ObjectiveData.Type, fields: Dictionary) -> ObjectiveData:
	var obj := ObjectiveData.new()
	obj.type = type
	for key: String in fields:
		obj.set(key, fields[key])
	return obj


## A quest for the rule checks (ids under "test." so they never clash with content).
func _make_quest(id: String, giver: StringName, objectives: Array[ObjectiveData], level_min: int = 1, pre: Array[StringName] = []) -> QuestData:
	var q := QuestData.new()
	q.id = StringName("test." + id)
	q.title = id.capitalize()
	q.giver_npc_id = giver
	q.turn_in_npc_id = giver
	q.level_min = level_min
	q.recommended_level = level_min
	q.prerequisites = pre
	q.objectives = objectives
	return q


func _kill_event(species: StringName, area: StringName) -> Dictionary:
	return {"world": true, "species_id": species, "level": 4, "area_id": area, "camp_id": &"x"}


func _test_quests() -> void:
	_fresh_game(100)
	var save := GameManager.save_data
	var kill := _make_quest("kill", &"test.tobin", [_objective(ObjectiveData.Type.KILL, {"species": &"leafkit", "area_id": &"goldmeadow_grass", "count": 3}),
		_objective(ObjectiveData.Type.VISIT, {"area_id": &"pebble_rise"})] as Array[ObjectiveData])
	var later := _make_quest("later", &"test.tobin", [_objective(ObjectiveData.Type.TALK, {"npc_id": &"test.ada"})] as Array[ObjectiveData], 8, [kill.id] as Array[StringName])
	later.turn_in_npc_id = &"test.ada"
	# Pure rules.
	_check(QuestRules.state_of(kill, save, 5) == QuestRules.State.AVAILABLE and QuestRules.state_of(later, save, 9) == QuestRules.State.LOCKED,
		"a quest without prerequisites is on offer; its follow-up is locked")
	var p: Array[int] = [0, 0]
	p = QuestRules.apply_event(kill, p, &"battle_won", _kill_event(&"leafkit", &"whisperwood"))
	var wrong_area: bool = p == [0, 0]
	p = QuestRules.apply_event(kill, p, &"battle_won", _kill_event(&"pebblepup", &"goldmeadow_grass"))
	var wrong_kind: bool = p == [0, 0]
	for i: int in 5:
		p = QuestRules.apply_event(kill, p, &"battle_won", _kill_event(&"leafkit", &"goldmeadow_grass"))
	_check(wrong_area and wrong_kind and p == [3, 0], "kills count for the right species in the right area, and stop at the target")
	p = QuestRules.apply_event(kill, p, &"area_entered", {"area_id": &"pebble_rise"})
	_check(p == [3, 1] and QuestRules.is_complete(kill, p), "entering the area meets a VISIT objective")
	var catch := _make_quest("catch", &"test.wren", [_objective(ObjectiveData.Type.CATCH, {"species": &"pebblepup", "count": 1})] as Array[ObjectiveData])
	_check(QuestRules.apply_event(catch, [0] as Array[int], &"creature_caught", _kill_event(&"pebblepup", &"pebble_rise")) == [1]
		and QuestRules.apply_event(catch, [0] as Array[int], &"battle_won", _kill_event(&"pebblepup", &"pebble_rise")) == [0], "a catch counts for CATCH, a kill does not")

	# Through the QuestManager in the world.
	var main: Node3D = await _spawn_main()
	var qm := main.get_node("QuestManager") as QuestManager
	for q: QuestData in [kill, later, catch]:
		qm.register(q)
	GameManager.emit_event(&"battle_won", _kill_event(&"leafkit", &"goldmeadow_grass"))
	_check(not save.quests.has("test.kill") and qm.progress(kill.id) == [0, 0], "kills before accepting don't count")
	_check(qm.marker_for(&"test.tobin") == QuestRules.Marker.AVAILABLE and qm.accept(kill.id) and not qm.accept(kill.id)
		and qm.state(kill.id) == QuestRules.State.ACTIVE and qm.is_tracked(kill.id) and qm.focused() == kill, "accepting takes, tracks and focuses the quest, once")
	for i: int in 4:
		GameManager.emit_event(&"battle_won", _kill_event(&"leafkit", &"goldmeadow_grass"))
	_check(qm.progress(kill.id) == [3, 0] and qm.marker_for(&"test.tobin") == QuestRules.Marker.ACTIVE, "progress counts while active; the giver shows a grey ?")
	# Save and reload mid-quest.
	GameManager.save_game()
	GameManager.load_game()
	_check(GameManager.save_data.quests.has("test.kill") and qm.progress(kill.id) == [3, 0] and qm.focused() == kill, "progress survives a save and reload")
	save = GameManager.save_data
	GameManager.emit_event(&"area_entered", {"area_id": &"pebble_rise"})
	_check(qm.state(kill.id) == QuestRules.State.COMPLETE and qm.marker_for(&"test.tobin") == QuestRules.Marker.READY, "all objectives done: ready to turn in, yellow ?")
	_check(qm.abandon(kill.id) and qm.state(kill.id) == QuestRules.State.AVAILABLE and qm.focused() == null and qm.accept(kill.id)
		and qm.progress(kill.id) == [0, 0], "abandoning clears progress; the quest can be taken again")
	# Prerequisites and level gating (turned in by hand here; turn-in comes with rewards).
	save.quests.erase("test.kill")
	save.completed_quests.append("test.kill")
	_check(qm.state(kill.id) == QuestRules.State.DONE and qm.state(later.id) == QuestRules.State.TOO_LOW and qm.marker_for(&"test.tobin") == QuestRules.Marker.TOO_LOW
		and not qm.accept(later.id), "the follow-up unlocks after turn-in but needs Lv 8: grey !")
	GameManager.get_party()[0].level = 8
	GameManager.roster_changed.emit()
	_check(qm.state(later.id) == QuestRules.State.AVAILABLE and qm.accept(later.id), "at Lv 8 it is on offer")
	GameManager.emit_event(&"npc_talked", {"npc_id": &"test.ada"})
	_check(qm.state(later.id) == QuestRules.State.COMPLETE and qm.marker_for(&"test.ada") == QuestRules.Marker.READY
		and qm.quests_at(&"test.ada") == [later], "talking to the NPC meets a TALK objective; it turns in there")
	# Tracking cap.
	var many: Array[QuestData] = []
	for i: int in 6:
		var q := _make_quest("track%d" % i, &"test.nell", [_objective(ObjectiveData.Type.VISIT, {"area_id": &"mirefen"})] as Array[ObjectiveData])
		qm.register(q)
		qm.accept(q.id)
		many.append(q)
	_check(qm.tracked_quests().size() == QuestManager.MAX_TRACKED and not qm.set_tracked(many[5].id, true) and qm.set_tracked(many[0].id, false)
		and qm.set_tracked(many[5].id, true), "at most 5 quests are tracked")
	# Enriched events from a real world kill and catch.
	WorldCombat.enabled = false
	main.queue_free()
	await _frames(2)
	await _check_quest_events()


## Quest items, drops, turn-in rewards and the economy numbers.
func _test_quest_rewards() -> void:
	_fresh_game(100)
	var save := GameManager.save_data
	var clover := CreatureDB.get_item(&"route1.sweet_clover")
	_check(clover != null and clover.kind == ItemData.Kind.QUEST and clover.price == 0, "quest items load as kind QUEST")
	GameManager.add_item(clover.id, 2)
	_check(not GameManager.sell_item(clover.id) and not GameManager.buy_item(clover.id) and GameManager.get_item_count(clover.id) == 2
		and not GameManager.can_apply_item(clover.id, GameManager.get_party()[0]) and GameManager.get_tokens() == 100,
		"quest items can't be sold, bought or used")
	var shop := ShopUI.new()
	add_child(shop)
	shop.open()
	shop.show_tab(ShopUI.Tab.SELL)
	var listed: bool = shop.find_child(String(clover.id), true, false) != null
	shop.show_tab(ShopUI.Tab.BUY)
	listed = listed or shop.find_child(String(clover.id), true, false) != null
	shop.close()
	shop.queue_free()
	_check(not listed, "the shop lists no quest items")
	GameManager.clear_inventory()

	var main: Node3D = await _spawn_main()
	var qm := main.get_node("QuestManager") as QuestManager
	var collect := _make_quest("collect", &"test.wren", [_objective(ObjectiveData.Type.COLLECT,
		{"species": &"leafkit", "area_id": &"goldmeadow_grass", "item_id": clover.id, "count": 3, "drop_chance": 1.0})] as Array[ObjectiveData])
	collect.recommended_level = 5
	collect.reward_tokens = 30
	collect.reward_xp = 400
	collect.reward_items = {"potion": 2}
	qm.register(collect)
	var leafkit := _kill_event(&"leafkit", &"goldmeadow_grass")
	_check(qm.roll_drops(leafkit).is_empty() and GameManager.get_item_count(clover.id) == 0, "nothing drops before the quest is taken")
	qm.accept(collect.id)
	var got: int = 0
	for i: int in 5:
		got += qm.roll_drops(_kill_event(&"leafkit", &"whisperwood")).size() + qm.roll_drops(_kill_event(&"pebblepup", &"goldmeadow_grass")).size()
	_check(got == 0, "no drops from the wrong species or area")
	for i: int in 5:
		got += qm.roll_drops(leafkit).size()
	_check(got == 3 and GameManager.get_item_count(clover.id) == 3 and qm.state(collect.id) == QuestRules.State.COMPLETE,
		"matching kills drop the item until the objective is full; the quest completes")
	GameManager.use_item(clover.id)
	_check(qm.state(collect.id) == QuestRules.State.ACTIVE and qm.progress(collect.id) == [2], "COLLECT follows the items held")
	qm.roll_drops(leafkit)
	# Abandon removes the items; re-accept counts again from zero.
	_check(qm.abandon(collect.id) and GameManager.get_item_count(clover.id) == 0, "abandoning takes the quest items away")
	qm.accept(collect.id)
	for i: int in 3:
		qm.roll_drops(leafkit)
	# Turn in: rewards once.
	var active := GameManager.get_active()
	var lvl: int = active.level
	var tokens: int = GameManager.get_tokens()
	var potions: int = GameManager.get_item_count(&"potion")
	var ups: Array[int] = [0]
	var count_up := func(id: StringName, _d: Dictionary) -> void:
		if id == &"level_up":
			ups[0] += 1
	GameManager.game_event.connect(count_up)
	var lines := qm.turn_in(collect.id)
	var again := qm.turn_in(collect.id)
	GameManager.game_event.disconnect(count_up)
	_check(not lines.is_empty() and again.is_empty() and GameManager.get_tokens() == tokens + 30 and GameManager.get_item_count(&"potion") == potions + 2
		and GameManager.get_item_count(clover.id) == 0 and save.completed_quests.has("test.collect") and not save.quests.has("test.collect")
		and qm.state(collect.id) == QuestRules.State.DONE, "turn-in pays tokens and items once and takes the quest items")
	_check(active.level > lvl and ups[0] == 1 and (main.get_node("WorldCombat") as WorldCombat).units[0].max_hp == CombatUnit.create_owned(active).max_hp,
		"turn-in XP goes to the active creature; the level-up reaches the fighter (Lv %d -> %d)" % [lvl, active.level])
	main.queue_free()
	await _frames(2)

	# Economy numbers.
	var kill := _make_quest("eco_kill", &"test.a", [_objective(ObjectiveData.Type.KILL, {"species": &"leafkit", "count": 6})] as Array[ObjectiveData])
	kill.recommended_level = 4
	var errand := _make_quest("eco_errand", &"test.a", [_objective(ObjectiveData.Type.TALK, {"npc_id": &"test.b"})] as Array[ObjectiveData])
	errand.turn_in_npc_id = &"test.b"
	var report := _make_quest("eco_report", &"test.a", [_objective(ObjectiveData.Type.COLLECT, {"species": &"thornstag", "count": 4, "drop_chance": 0.5}),
		_objective(ObjectiveData.Type.CATCH, {"species": &"thornstag", "count": 1})] as Array[ObjectiveData])
	report.turn_in_npc_id = &"test.b"
	report.recommended_level = 14
	_check(is_equal_approx(Economy.quest_kill_equivalents(kill), 6.0) and is_equal_approx(Economy.quest_kill_equivalents(errand), 2.0)
		and is_equal_approx(Economy.quest_kill_equivalents(report), 12.0), "kill equivalents: kills, travel, drops at their chance, catches")
	_check(Economy.quest_tokens(kill) == 23 and Leveling.quest_xp(kill) == 14 and Leveling.quest_xp(report) == roundi(1.0 * 3.5 * 14.0 * float(Leveling.TIER_MULT[CreatureData.Tier.RARE])),
		"quest tokens are 25%% of the same time's kill tokens; XP is 1 same-level kill (%d tokens, %d XP)" % [Economy.quest_tokens(kill), Leveling.quest_xp(kill)])
	var text := Economy.report()
	_check(text.contains("QUESTS") and text.contains("kill equivalents"), "the F1 economy report has the quest table")


func _make_npc(id: String, model_id: StringName) -> NpcData:
	var npc := NpcData.new()
	npc.npc_id = StringName("test." + id)
	npc.display_name = id.capitalize()
	npc.model_id = model_id
	npc.placeholder_color = Color(0.3, 0.5, 0.8)
	return npc


## Quest givers in the world: model or placeholder, markers, the dialog's accept / decline / complete flows.
func _test_quest_givers() -> void:
	_fresh_game(100)
	GameManager.set_tutorial_step(SaveData.TUTORIAL_DONE)
	var main: Node3D = await _spawn_main()
	var qm := main.get_node("QuestManager") as QuestManager
	var player := main.get_node("Player") as PlayerController
	var dialog := qm.get_node("QuestDialog") as QuestDialog
	var tobin := QuestGiver.new()
	tobin.npc = _make_npc("tobin", &"npc_worker_male")
	var ghost := QuestGiver.new()
	ghost.npc = _make_npc("ghost", &"no_such_model")
	var kill := _make_quest("giver_kill", &"test.tobin", [_objective(ObjectiveData.Type.KILL, {"species": &"leafkit", "area_id": &"goldmeadow_grass", "count": 2})] as Array[ObjectiveData])
	kill.reward_tokens = 15
	var follow := _make_quest("giver_follow", &"test.tobin", [_objective(ObjectiveData.Type.TALK, {"npc_id": &"test.ghost"})] as Array[ObjectiveData], 1, [kill.id] as Array[StringName])
	follow.turn_in_npc_id = &"test.ghost"
	var high := _make_quest("giver_high", &"test.ghost", [_objective(ObjectiveData.Type.VISIT, {"area_id": &"thornreach"})] as Array[ObjectiveData], 30)
	for q: QuestData in [kill, follow, high]:
		qm.register(q)
	main.add_child(tobin)
	main.add_child(ghost)
	var at := player.global_position + Vector3(3.0, 0.0, 0.0)
	tobin.global_position = at
	ghost.global_position = at + Vector3(4.0, 0.0, 0.0)
	await _frames(2)
	_check(tobin.get_node("ModelSlot").get_child_count() > 0 and tobin.get_node_or_null("Placeholder") == null or tobin.get_node("Placeholder").is_queued_for_deletion(),
		"a giver with a model shows it; the placeholder goes")
	_check(ghost.get_node("ModelSlot").get_child_count() == 0 and ghost.get_node("Placeholder").visible and ghost.get_node("Body") is StaticBody3D,
		"a giver whose model is missing keeps a coloured capsule and its collider")
	_check(tobin.marker.visible and tobin.marker.text == "!" and tobin.marker.modulate == QuestGiver.COLOR_YELLOW
		and ghost.marker.visible and ghost.marker.text == "!" and ghost.marker.modulate == QuestGiver.COLOR_GREY,
		"yellow ! for a quest on offer, grey ! for one that needs a higher level")
	_check(is_equal_approx(tobin.marker.visibility_range_end, 40.0) and is_equal_approx(tobin.name_label.visibility_range_end, 40.0), "markers and names show within 40 m")
	# Decline, then accept.
	tobin.interact(player)
	_check(dialog.is_open and dialog.selected == kill and dialog.accept_button.visible and dialog.decline_button.visible and not dialog.complete_button.visible
		and dialog._text.text == kill.offer_text, "talking opens the offer with Accept and Decline")
	dialog.decline_button.pressed.emit()
	_check(not dialog.is_open and qm.state(kill.id) == QuestRules.State.AVAILABLE, "Decline closes and takes nothing")
	tobin.interact(player)
	dialog.accept_button.pressed.emit()
	_check(not dialog.is_open and qm.state(kill.id) == QuestRules.State.ACTIVE and tobin.marker.text == "?" and tobin.marker.modulate == QuestGiver.COLOR_GREY,
		"Accept takes the quest; the giver shows a grey ?")
	tobin.interact(player)
	_check(dialog.is_open and dialog.close_button.visible and not dialog.accept_button.visible and not dialog.complete_button.visible, "in progress: only Close")
	var esc := InputEventAction.new()
	esc.action = &"ui_cancel"
	esc.pressed = true
	dialog._unhandled_input(esc)
	_check(not dialog.is_open and not GameManager.is_input_locked, "Esc closes the dialog")
	for i: int in 2:
		GameManager.emit_event(&"battle_won", _kill_event(&"leafkit", &"goldmeadow_grass"))
	_check(tobin.marker.text == "?" and tobin.marker.modulate == QuestGiver.COLOR_YELLOW, "done: yellow ?")
	var tokens: int = GameManager.get_tokens()
	tobin.interact(player)
	dialog.complete_button.pressed.emit()
	dialog.complete()
	_check(GameManager.get_tokens() == tokens + 15 and qm.state(kill.id) == QuestRules.State.DONE, "Complete pays once, even pressed twice")
	_check(dialog.is_open and dialog.selected == follow and dialog.accept_button.visible, "the follow-up is offered right away")
	dialog.accept()
	_check(not dialog.is_open and tobin.marker.visible == false and ghost.marker.text == "?" and ghost.marker.modulate == QuestGiver.COLOR_GREY,
		"with its quest taken the giver shows nothing; the turn-in NPC a grey ?")
	ghost.interact(player)
	_check(dialog.is_open and dialog.selected == follow and dialog.complete_button.visible, "talking to the NPC completes the TALK quest; Complete shows")
	dialog.complete()
	_check(not dialog.is_open and qm.state(follow.id) == QuestRules.State.DONE and ghost.marker.text == "!" and ghost.marker.modulate == QuestGiver.COLOR_GREY,
		"turned in; the NPC's grey ! is back")
	# Several quests at once: a list.
	var a := _make_quest("list_a", &"test.ghost", [_objective(ObjectiveData.Type.VISIT, {"area_id": &"mirefen"})] as Array[ObjectiveData])
	var b := _make_quest("list_b", &"test.ghost", [_objective(ObjectiveData.Type.VISIT, {"area_id": &"duskmere"})] as Array[ObjectiveData])
	qm.register(a)
	qm.register(b)
	ghost.interact(player)
	_check(dialog._list.visible and dialog._list.get_child_count() == 2, "a giver with several quests lists them")
	(dialog._list.get_child(1) as Button).pressed.emit()
	_check(dialog.selected == b, "picking one from the list shows it")
	dialog.close()
	main.queue_free()
	await _frames(2)


## Quest log (L), HUD tracker, focus beam, the hand-off to the first giver, and the quest tips (old saves too).
func _test_quest_ui() -> void:
	Onboarding.enabled = true
	_fresh_game(100)
	var save := GameManager.save_data
	save.tips_enabled = false  # an old save that finished the tutorial before quests existed
	GameManager.set_tutorial_step(SaveData.TUTORIAL_DONE)
	var main: Node3D = await _spawn_main()
	var qm := main.get_node("QuestManager") as QuestManager
	var ob := main.get_node("Onboarding") as Onboarding
	var log_ui := qm.get_node("QuestLog") as QuestLog
	var tracker := qm.get_node("QuestTracker") as QuestTracker
	var hud := get_tree().get_first_node_in_group(&"hud") as GameHUD
	var player := main.get_node("Player") as PlayerController
	await _frames(2)
	_check(InputMap.has_action(&"quest_log") and InputMap.action_get_events(&"quest_log").size() == 1
		and ControlsPanel.CONTROLS.any(func(row: Array) -> bool: return row[0] == "L") and ControlsPanel.hint_text().contains("L quest log"), "L opens the quest log; it is in the controls list and hint line")
	var l_users: Array[String] = []
	for action: StringName in InputMap.get_actions():
		if String(action).begins_with("ui_"):
			continue  # editor text shortcuts (Ctrl/Cmd + L) don't reach the game
		for ev: InputEvent in InputMap.action_get_events(action):
			if ev is InputEventKey and ((ev as InputEventKey).physical_keycode == KEY_L or (ev as InputEventKey).keycode == KEY_L):
				l_users.append(String(action))
	_check(l_users == ["quest_log"], "no game key uses L %s" % str(l_users))
	_check(tracker.panel.get_parent() == hud.tracker_slot and tracker.panel.get_index() > ob.tracker.get_index() and not tracker.panel.visible,
		"the quest tracker sits under the tutorial tracker, hidden with nothing tracked")
	# The hand-off: no quest yet, the beam shows the first giver (Elder Maren in the village).
	var maren := tracker.giver_node(&"route1.elder_maren") as QuestGiver
	var first := _make_quest("first", &"route1.elder_maren", [_objective(ObjectiveData.Type.KILL, {"species": &"leafkit", "area_id": &"goldmeadow_grass", "count": 2}),
		_objective(ObjectiveData.Type.VISIT, {"area_id": &"pebble_rise"}), _objective(ObjectiveData.Type.TALK, {"npc_id": &"test.nobody"})] as Array[ObjectiveData])
	first.id = QuestTracker.FIRST_QUEST
	first.area_id = &"goldmeadow_grass"
	qm.register(first)
	await _seconds(0.6)
	_check(maren != null and tracker.marker.get_target() == maren and tracker.marker.visible, "after the tutorial the beam points at the first quest giver")
	GameManager.set_tutorial_step(3)
	await _seconds(0.1)
	_check(not tracker.marker.visible, "the quest beam waits while a tutorial goal shows")
	GameManager.set_tutorial_step(SaveData.TUTORIAL_DONE)
	# Accepting: tracked, focused, tip shown even on an old save.
	ob._card_queue.clear()
	ob.dismiss_card()
	qm.accept(first.id)
	await _seconds(0.6)
	_check(ob.get_card_id() == "first_quest_accepted" or ob._card_queue.any(func(c: Dictionary) -> bool: return c.get("id", "") == "first_quest_accepted"),
		"the first accepted quest shows the quest-log tip (old save too)")
	_check(tracker.panel.visible and tracker._rows.get_child_count() == 4, "the tracker lists the quest and its objectives")
	var beam_at: Node3D = tracker.marker.get_target()
	var camp := tracker.nearest_camp_of(&"leafkit", &"goldmeadow_grass")
	_check(beam_at == tracker._point and camp != null and Vector2(beam_at.global_position.x - camp.position.x, beam_at.global_position.z - camp.position.z).length() < 0.1
		and tracker.marker.get_target_name() == "Leafkit", "KILL: the beam points at the nearest Leafkit camp in Goldmeadow")
	for i: int in 2:
		GameManager.emit_event(&"battle_won", _kill_event(&"leafkit", &"goldmeadow_grass"))
	await _seconds(0.6)
	var area := CreatureDB.get_area(&"pebble_rise")
	_check(tracker.marker.get_target_name() == area.display_name and Vector2(tracker._point.global_position.x - area.center.x, tracker._point.global_position.z - area.center.y).length() < 0.1,
		"VISIT: then the area centre")
	_check((tracker._rows.get_child(1) as Label).get_theme_color("font_color") == QuestTracker.COLOR_DONE, "a finished objective line turns green")
	GameManager.emit_event(&"area_entered", {"area_id": &"pebble_rise"})
	var nobody := QuestGiver.new()
	nobody.npc = _make_npc("nobody", &"")
	main.add_child(nobody)
	nobody.global_position = player.global_position + Vector3(-6.0, 0.0, 0.0)
	await _seconds(0.6)
	_check(tracker.marker.get_target() == nobody, "TALK: then the NPC")
	nobody.interact(player)
	(qm.get_node("QuestDialog") as QuestDialog).close()
	await _seconds(0.6)
	_check(tracker.marker.get_target() == maren, "done: the beam goes to the turn-in NPC")
	_check(ob.get_card_id() == "first_quest_ready" or ob._card_queue.any(func(c: Dictionary) -> bool: return c.get("id", "") == "first_quest_ready")
		or save.tips_seen.has("first_quest_ready"), "a finished quest shows the turn-in tip")
	# The log.
	var l_key := InputEventAction.new()
	l_key.action = &"quest_log"
	l_key.pressed = true
	log_ui._unhandled_input(l_key)
	_check(log_ui.is_open and log_ui.selected == first and log_ui._list.get_child_count() == 2 and (log_ui._list.get_child(0) as Label).text == "Goldmeadow"
		and log_ui._level.text.contains("Lv"), "L opens the log: grouped by area, the focused quest shown")
	log_ui._unhandled_input(l_key)
	_check(not log_ui.is_open, "L again closes it")
	var others: Array[QuestData] = []
	for i: int in 5:
		var q := _make_quest("ui_more%d" % i, &"test.x", [_objective(ObjectiveData.Type.VISIT, {"area_id": &"mirefen"})] as Array[ObjectiveData])
		q.area_id = &"mirefen"
		qm.register(q)
		qm.accept(q.id)
		others.append(q)
	log_ui.open()
	log_ui.select(others[4])
	_check(not qm.is_tracked(others[4].id) and log_ui.track_button.disabled, "a sixth quest can't be tracked")
	log_ui.select(others[0])
	log_ui.toggle_track()
	log_ui.select(others[4])
	_check(not log_ui.track_button.disabled, "untracking one frees a slot")
	log_ui.toggle_track()
	log_ui.focus()
	await _seconds(0.6)
	_check(qm.is_tracked(others[4].id) and qm.focused() == others[4] and tracker.marker.get_target_name() == "Mirefen", "Track and Show the way move the beam")
	log_ui.abandon()
	_check(qm.state(others[4].id) == QuestRules.State.ACTIVE, "Abandon does nothing until confirmed")
	log_ui.ask_abandon()
	log_ui.confirm_yes.pressed.emit()
	_check(qm.state(others[4].id) == QuestRules.State.AVAILABLE and log_ui.selected != others[4] and log_ui.is_open, "confirming abandons it")
	log_ui.close()
	# Layout: a tutorial goal plus five tracked quests stay above the combat frames; the hint line sits under the hotbar.
	for q: QuestData in others.slice(0, 4):
		qm.set_tracked(q.id, true)
	GameManager.set_tutorial_step(4)
	GameManager.emit_event(&"tutorial_changed")
	await _frames(3)
	tracker.refresh()
	await _frames(2)
	var screen_h: float = tracker.get_viewport().get_visible_rect().size.y
	var bottom: float = tracker.panel.get_global_rect().end.y
	var hud_combat := main.get_node("CombatHUD") as CombatHUD
	var hint_top: float = screen_h - 30.0
	_check(qm.tracked_quests().size() == 5 and ob.tracker.visible and bottom <= screen_h - CombatHUD.BOTTOM_RESERVED,
		"tutorial goal + 5 quests end above the combat frames (%.0f <= %.0f)" % [bottom, screen_h - CombatHUD.BOTTOM_RESERVED])
	_check(hud_combat.hotbar.get_global_rect().end.y <= hint_top and hud_combat.creature_frame.get_global_rect().end.y <= hint_top
		and hud_combat.creature_frame.get_global_rect().position.y >= screen_h - CombatHUD.BOTTOM_RESERVED - 0.5, "the hotbar and creature frame leave the hint line clear")
	GameManager.set_tutorial_step(SaveData.TUTORIAL_DONE)
	main.queue_free()
	await _frames(2)
	Onboarding.enabled = false


## Every map's content: every target resolves, chains have no cycles, levels fit the areas, hubs are clear of camps,
## rewards follow the formulas, and the pacing report runs.
func _test_quest_content() -> void:
	var quests := CreatureDB.get_quests()
	var npcs := CreatureDB.get_npcs()
	_check(CreatureDB.get_quests().filter(func(q: QuestData) -> bool: return q.map_id == &"route1").size() == 18
		and quests.size() == 21 and npcs.size() == 12, "%d quests and %d quest givers load (Route 1 18 and 9, Larkhaven 3 and 3)" % [quests.size(), npcs.size()])
	var bad: Array[String] = []
	var ids: Array[StringName] = []
	var covered: Dictionary = {}
	for quest: QuestData in quests:
		ids.append(quest.id)
		var name := String(quest.id)
		if (not name.begins_with(String(quest.map_id) + ".") or CreatureDB.get_map(quest.map_id) == null
				or CreatureDB.map_of(quest.giver_npc_id) != quest.map_id or CreatureDB.map_of(quest.turn_in_npc_id) != quest.map_id
				or CreatureDB.get_npc(quest.giver_npc_id) == null or CreatureDB.get_npc(quest.turn_in_npc_id) == null):
			bad.append(name + " ids/npcs")
		if quest.objectives.is_empty() or quest.title == "" or quest.offer_text == "" or quest.progress_text == "" or quest.complete_text == "":
			bad.append(name + " text")
		if quest.level_min > quest.recommended_level or quest.level_min < 1:
			bad.append(name + " levels")
		for item_id: String in quest.reward_items:
			if CreatureDB.get_item(StringName(item_id)) == null:
				bad.append(name + " reward " + item_id)
		for obj: ObjectiveData in quest.objectives:
			var area := CreatureDB.get_area(obj.area_id)
			match obj.type:
				ObjectiveData.Type.KILL, ObjectiveData.Type.CATCH, ObjectiveData.Type.COLLECT:
					if area == null or not area.get_species().any(func(d: CreatureData) -> bool: return d.id == obj.species):
						bad.append("%s: %s doesn't live in %s" % [name, obj.species, obj.area_id])
					elif quest.recommended_level < area.min_level - 1 or quest.recommended_level > area.max_level + 1:
						bad.append("%s: Lv %d outside %s (%s)" % [name, quest.recommended_level, area.display_name, area.level_text()])
					if obj.type == ObjectiveData.Type.COLLECT:
						var item := CreatureDB.get_item(obj.item_id)
						if item == null or item.kind != ItemData.Kind.QUEST or obj.drop_chance <= 0.0:
							bad.append(name + " quest item " + String(obj.item_id))
				ObjectiveData.Type.VISIT:
					if area == null:
						bad.append(name + " visit " + String(obj.area_id))
				ObjectiveData.Type.TALK:
					if CreatureDB.get_npc(obj.npc_id) == null:
						bad.append(name + " talk " + String(obj.npc_id))
			if area != null:
				covered[area.id] = true
		if Economy.quest_tokens(quest) != quest.reward_tokens or Leveling.quest_xp(quest) != quest.reward_xp:
			bad.append("%s rewards %d/%d, formula %d/%d" % [name, quest.reward_tokens, quest.reward_xp, Economy.quest_tokens(quest), Leveling.quest_xp(quest)])
	for quest: QuestData in quests:
		for pre: StringName in quest.prerequisites:
			if not ids.has(pre):
				bad.append("%s needs unknown %s" % [quest.id, pre])
	_check(bad.is_empty(), "every quest target, text, level and reward checks out %s" % str(bad))
	var order := Leveling.quest_chain_order(quests)
	_check(order.size() == quests.size(), "prerequisite chains have no cycles (every quest is reachable)")
	var missing: Array[String] = []
	for area: AreaData in CreatureDB.get_areas():
		if not covered.has(area.id):
			missing.append(String(area.id))
	_check(missing.is_empty(), "every area has a quest %s" % str(missing))
	_check(CreatureDB.get_quest(QuestTracker.FIRST_QUEST) != null and CreatureDB.get_quest(QuestTracker.FIRST_QUEST).prerequisites.is_empty()
		and CreatureDB.get_quest(QuestTracker.FIRST_QUEST).level_min <= 1, "the first quest needs nothing")
	_check(CreatureDB.get_quest(&"route1.road_east") != null and CreatureDB.get_npc(CreatureDB.get_quest(&"route1.road_east").turn_in_npc_id).position.x > 480.0,
		"the last chain ends at the east gate")
	# Economy share, and the content matches its generator.
	var kill_tokens: float = 0.0
	var quest_tokens: int = 0
	for quest: QuestData in quests:
		kill_tokens += Economy.quest_kill_equivalents(quest) * Economy.quest_kill_tokens(quest)
		quest_tokens += quest.reward_tokens
	var share: float = quest_tokens / kill_tokens
	_check(share >= 0.2 and share <= 0.3, "quests add %.0f%% to the tokens earned in the same time (20-30%%)" % (share * 100.0))
	var out: Array = []
	var code: int = 0
	for map: MapData in CreatureDB.get_maps():
		code += OS.execute("python3", ["-B", ProjectSettings.globalize_path("res://tools/generate_quests.py"), "--map", String(map.id), "--check"], out, true)
	_check(code == 0, "tools/generate_quests.py --check: every map's quest files match its table %s" % str(out))
	var pacing := Leveling.quest_pacing()
	print(Leveling.quest_pacing_report())
	_check(pacing.size() == quests.size(), "the level-pacing report covers every quest")
	# In the world: one giver per NPC, models loaded, the hub teleports.
	_fresh_game(100)
	GameManager.set_tutorial_step(SaveData.TUTORIAL_DONE)
	var main: Node3D = await _spawn_main()
	# Hubs: clear of camps, on flat ground, inside the map.
	var close: Array[String] = []
	for npc: NpcData in npcs:
		var npc_map := CreatureDB.get_map(CreatureDB.map_of(npc.npc_id))
		for area: AreaData in CreatureDB.get_areas(npc_map.id):
			for camp: SpawnCamp in area.camps:
				var d: float = Vector2(npc.position.x - camp.position.x, npc.position.z - camp.position.z).length()
				if d < 30.0:
					close.append("%s %.0f m from %s" % [npc.npc_id, d, camp.id])
		var edge: float = npc_map.world_max.x - 14.0
		var on_this_map: bool = npc_map.id == MapManager.current_id()  # WorldTerrain is the current map's ground
		if absf(npc.position.x) > edge or absf(npc.position.z) > edge or on_this_map and absf(WorldTerrain.height_at(npc.position.x, npc.position.z) - npc.position.y) > 0.3:
			close.append("%s off the ground or map (y %.2f, terrain %.2f)" % [npc.npc_id, npc.position.y, WorldTerrain.height_at(npc.position.x, npc.position.z)])
	_check(close.is_empty(), "every quest giver stands 30 m or more from camps, on the ground %s" % str(close))
	var givers := get_tree().get_nodes_in_group(&"quest_giver")
	var no_model: Array[String] = []
	for g: Node in givers:
		if (g as QuestGiver).get_node("ModelSlot").get_child_count() == 0:
			no_model.append(String((g as QuestGiver).get_npc_id()))
	_check(givers.size() == CreatureDB.get_npcs(MapManager.current_id()).size() and no_model.is_empty(),
		"every NPC of the map stands in the world with its model %s" % str(no_model))
	var maren := (main.get_node("QuestManager/QuestTracker") as QuestTracker).giver_node(&"route1.elder_maren") as QuestGiver
	await _seconds(0.6)
	_check(maren != null and maren.marker.text == "!" and maren.marker.visible
		and (main.get_node("QuestManager/QuestTracker") as QuestTracker).marker.get_target() == maren,
		"a new player sees Elder Maren's yellow ! and the beam on her")
	var sol := (main.get_node("QuestManager/QuestTracker") as QuestTracker).giver_node(&"route1.warden_sol") as QuestGiver
	_check(maren.is_animating() and not sol.is_animating(), "givers near the player animate; far ones stay still (CPU)")
	var dbg := main.get_node("DebugPanel") as DebugPanel
	_check(dbg.teleport("Eastwatch Post"), "F1 teleports to the quest hubs")
	main.queue_free()
	await _frames(2)


## A real kill and catch in Goldmeadow send species, level, area and camp.
func _check_quest_events() -> void:
	WorldCombat.enabled = true
	_fresh_game(100)
	GameManager.set_tutorial_step(SaveData.TUTORIAL_DONE)
	var main: Node3D = await _spawn_main()
	var wc := main.get_node("WorldCombat") as WorldCombat
	var spawner := main.get_node("MobSpawner") as MobSpawner
	var player := main.get_node("Player") as PlayerController
	var area := CreatureDB.get_area(&"goldmeadow_grass")
	player.teleport(Vector3(area.center.x, WorldTerrain.height_at(area.center.x, area.center.y) + 0.5, area.center.y))
	await _seconds(1.0)
	spawner.set_physics_process(false)
	WildMob.aggro_enabled = false
	var events: Array[Dictionary] = []
	var record := func(id: StringName, data: Dictionary) -> void:
		if id == &"battle_won" or id == &"creature_caught":
			events.append(data)
	GameManager.game_event.connect(record)
	var mobs: Array[WildMob] = spawner.mobs.filter(func(m: WildMob) -> bool: return m.is_alive())
	var a: WildMob = mobs[0]
	var camp: SpawnCamp = spawner.camp_of(a)
	var kind_a: StringName = a.get_instance().data.id
	var area_a: StringName = CreatureDB.area_at(a.global_position).id
	a.unit.hp = 0.0
	a.state = WildMob.State.DEAD
	wc._on_mob_killed(a)
	var b: WildMob = mobs[1]
	var camp_b: SpawnCamp = spawner.camp_of(b)
	var kind_b: StringName = b.get_instance().data.id
	wc.set_target(b)
	b.unit.hp = 1.0
	GameManager.add_item(&"ultra_orb", 5)
	seed(1)
	for i: int in 20:
		if wc.target != b:
			break
		wc.avatar.global_position = b.global_position + Vector3(0.0, 0.0, 2.0)
		wc.avatar.face_towards(b.global_position)
		wc.throw_orb()
		wc._tick_orb(CombatConfig.ORB_CAST + 0.1)
	GameManager.game_event.disconnect(record)
	_check(events.size() == 2 and events[0]["species_id"] == kind_a and events[0]["area_id"] == area_a and events[0]["camp_id"] == camp.id
		and int(events[0]["level"]) >= camp.min_level and events[1]["species_id"] == kind_b and events[1]["camp_id"] == camp_b.id and events[1]["species"] == kind_b,
		"kills and catches send species, level, area and camp %s" % str(events))
	WildMob.aggro_enabled = true
	main.queue_free()
	await _frames(2)
	WorldCombat.enabled = false


## Party mode by map, the locked team, getting up after a won fight, and the F1 test that never saves.
func _test_party_mode() -> void:
	WorldCombat.enabled = true
	CompanionDriver.enabled = false
	_fresh_game(100)
	GameManager.set_tutorial_step(SaveData.TUTORIAL_DONE)
	for id: StringName in [&"pebblepup", &"leafkit", &"sparkmouse"]:
		GameManager.add_creature(CreatureDB.get_creature(id), 5)
	GameManager.save_game()
	GameManager.load_game()  # creatures as a real save holds them: built-in subresources
	var main: Node3D = await _spawn_main()
	var wc := main.get_node("WorldCombat") as WorldCombat
	var hud := main.get_node("CombatHUD") as CombatHUD
	var player := main.get_node("Player") as PlayerController
	var spawner := main.get_node("MobSpawner") as MobSpawner
	var maps := main.get_node("MapManager") as MapManager
	var dbg := main.get_node("DebugPanel") as DebugPanel
	var game_hud := main.find_children("*", "GameHUD", true, false)[0] as GameHUD
	spawner.set_physics_process(false)
	WildMob.aggro_enabled = false
	for m: WildMob in spawner.mobs:
		spawner.release(m)
	await _frames(3)

	# A stand-in dungeon map (the real one is stage 2).
	var dungeon := MapData.new()
	dungeon.kind = MapData.Kind.DUNGEON
	var owned: Array = GameManager.get_party().map(func(c: CreatureInstance) -> StringName: return c.data.id)
	var slots := func() -> Array: return wc.units.map(func(u: CombatUnit) -> StringName: return u.inst.data.id if u != null else &"")
	wc.apply_party_mode(dungeon)
	await _frames(2)
	_check(wc.units.size() == 3 and wc.avatars.size() == 3 and get_tree().get_nodes_in_group(&"creature_avatar").size() == 3
		and slots.call() == owned.slice(0, 3) and wc.team_locked, "in a dungeon, party slots 1-3 walk out %s" % str(slots.call()))
	GameManager.get_party()[1].current_hp = 0
	GameManager.roster_changed.emit()
	_check(slots.call() == [owned[0], &"", owned[2]], "a fainted team member's place stays empty: no reserve steps in %s" % str(slots.call()))
	GameManager.swap_roster(0, 3)
	GameManager.move_roster_to_front(2)
	_check(GameManager.get_party().map(func(c: CreatureInstance) -> StringName: return c.data.id) == owned, "the team order can't change inside")

	# A won fight gets the fallen up at 25%; a fight a mob got away from doesn't.
	player.teleport(Vector3(45.0, 0.5, 2.0))
	await _frames(2)
	var fight := func(won: bool) -> void:
		var prey := _place_mob(spawner, 0, &"leafkit", 3, Vector3(45.0, 0.5, -4.0))
		prey.set_physics_process(false)
		wc.begin_possession()
		wc._engage(prey)
		if won:
			prey.unit.hp = 0.0
			prey.state = WildMob.State.DEAD
			wc._on_mob_killed(prey)
		else:
			prey.force_evade()
		wc.end_possession()
		spawner.release(prey)
	fight.call(false)
	var fallen: CreatureInstance = GameManager.get_party()[1]
	_check(fallen.is_fainted(), "no getting up when the mob got away")
	fight.call(true)
	_check(fallen.current_hp == ceili(fallen.get_max_hp() * CombatConfig.DUNGEON_REVIVE_HP) and slots.call() == owned.slice(0, 3),
		"after a won fight the fallen gets up at 25%% (%d/%d HP)" % [fallen.current_hp, fallen.get_max_hp()])
	wc.apply_party_mode()
	await _frames(2)
	_check(wc.units.size() == 1 and wc.avatars.size() == 1 and not wc.team_locked and not GameManager.team_locked
		and get_tree().get_nodes_in_group(&"creature_avatar").size() == 1, "back on an open map: one creature, order unlocked")

	# The F1 test: a copy of the save, nothing written.
	GameManager.save_game()
	var bytes: String = FileAccess.get_file_as_string(TEST_SAVE)
	var mine: SaveData = GameManager.save_data
	var mine_lead: CreatureInstance = mine.roster[0]
	var mine_hp: int = mine_lead.current_hp
	var tokens: int = GameManager.get_tokens()
	_check(dbg._on_test_trio(), "F1 starts the test trio")
	await _frames(2)
	_check(slots.call() == GameManager.TEST_TRIO and wc.units.all(func(u: CombatUnit) -> bool: return u.inst.level == 20)
		and GameManager.test_mode and GameManager.save_data != mine and mine.roster.size() == 4,
		"the test trio is a Lv 20 tank, healer and damage dealer on a copy of the save %s" % str(slots.call()))
	_check(game_hud.test_label.visible, "the HUD says TEST: not saving")
	await _frames(2)
	wc.begin_possession()
	await _frames(2)
	_check(hud.party_box.visible and hud.party_frames.all(func(f: PanelContainer) -> bool: return f.visible),
		"the party frames appear when the size changes mid-session")
	wc.end_possession()

	# The pack: pull one, get all three, at x2 HP and damage.
	player.teleport(Vector3(45.0, 0.5, 2.0))
	await _frames(2)
	var pack: Array[WildMob] = dbg._on_test_pack()
	var plain := CombatUnit.create(pack[0].get_instance(), CombatConfig.MOB_DAMAGE_SCALE, 2) if not pack.is_empty() else null
	_check(pack.size() == 3 and is_equal_approx(pack[0].unit.max_hp, plain.max_hp * 2.0)
		and is_equal_approx(pack[0].unit.damage_scale, plain.damage_scale * 2.0) and pack[0].unit.hp == pack[0].unit.max_hp,
		"the test pack is three mobs at x2 HP and damage")
	for m: WildMob in pack:
		m.set_physics_process(false)
	WildMob.aggro_enabled = true
	pack[0].pull(wc.avatars[0])
	WildMob.aggro_enabled = false
	_check(wc.engaged.size() == 3, "pulling one pulls the pack (%d engaged)" % wc.engaged.size())
	for m: WildMob in pack.duplicate():
		m.unit.hp = 0.0
		m.state = WildMob.State.DEAD
		wc._on_mob_killed(m)
	wc.end_possession()
	GameManager.add_tokens(500)
	GameManager.save_game()
	GameManager.delete_save_and_restart()
	GameManager.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	maps.travel_to(&"larkhaven")
	await maps.travelled
	await _frames(2)
	_check(MapManager.current_id() == &"larkhaven" and wc.units.size() == 3, "the test trio stays three across travel")
	_check(FileAccess.get_file_as_string(TEST_SAVE) == bytes,
		"kills, travel, a wipe, losing focus: the save file is byte-identical")
	dbg._on_end_test()
	await _frames(2)
	_check(not GameManager.test_mode and GameManager.save_data == mine and GameManager.get_tokens() == tokens
		and mine.roster[0] == mine_lead and mine_lead.current_hp == mine_hp and mine.roster.size() == 4 and wc.units.size() == 1
		and pack.all(func(m: WildMob) -> bool: return m.state == WildMob.State.POOLED),
		"End test puts your own team and tokens back, one creature out")
	maps.travel_to(&"route1")
	await maps.travelled
	await _frames(2)
	_check(wc.units.size() == 1 and FileAccess.get_file_as_string(TEST_SAVE) != bytes, "saving works again after the test")
	_check(GameManager._input_locks == 0, "no input lock left after the party mode checks")
	WildMob.aggro_enabled = true
	CompanionDriver.enabled = true
	main.queue_free()
	await _frames(2)
	WorldCombat.enabled = false


## The open world: one creature fights, the others wait in the party.
func _test_open_world_party() -> void:
	WorldCombat.enabled = true
	_fresh_game(100)
	for id: StringName in [&"pebblepup", &"leafkit", &"sparkmouse"]:
		GameManager.add_creature(CreatureDB.get_creature(id), 5)
	GameManager.set_tutorial_step(SaveData.TUTORIAL_DONE)
	var main: Node3D = await _spawn_main()
	var wc := main.get_node("WorldCombat") as WorldCombat
	var hud := main.get_node("CombatHUD") as CombatHUD
	var player := main.get_node("Player") as PlayerController
	var party := main.get_node("PartyUI") as PartyUI
	var spawner := main.get_node("MobSpawner") as MobSpawner
	var notices: Array[String] = []
	wc.notice.connect(func(t: String) -> void: notices.append(t))
	await _frames(3)
	_check(CombatConfig.ACTIVE_PARTY_SIZE == 1 and wc.avatars.size() == 1 and wc.units.size() == 1 and wc.unit.inst.data.id == &"emberpup"
		and get_tree().get_nodes_in_group(&"creature_avatar").size() == 1, "the open world has one creature out")
	spawner.set_physics_process(false)
	WildMob.aggro_enabled = false
	for m: WildMob in spawner.mobs:
		spawner.release(m)
	player.teleport(Vector3(45.0, 0.5, 2.0))
	await _frames(2)
	# Z/X/C pick the active creature without reordering; not in combat, not a fainted one.
	var order: Array = _roster_ids()
	_check(wc.pick_creature(1) and wc.unit.inst.data.id == &"pebblepup" and wc.avatar.creature == wc.unit.inst and _roster_ids() == order
		and GameManager.get_active() == wc.unit.inst, "X makes the 2nd party creature the active one, the party order stays")
	GameManager.get_party()[2].current_hp = 0
	_check(not wc.pick_creature(2) and notices.has("Leafkit has fainted"), "a fainted creature can't be picked")
	GameManager.heal_all()
	var mob := _place_mob(spawner, 0, &"leafkit", 5, Vector3(45.0, 0.5, -2.0))
	mob.set_physics_process(false)
	wc.set_target(mob)
	mob.pull(wc.avatar)
	wc._start_combat(mob)
	await _frames(2)
	_check(not hud.party_box.visible and hud.creature_frame.visible, "no party frames in the open world")
	_check(not wc.pick_creature(0) and wc.unit.inst.data.id == &"pebblepup" and notices.has("Not during combat"), "no swapping during combat")
	party.open()
	await _frames(1)
	party._on_row_pressed(2)
	party._on_make_lead()
	_check(_roster_ids() == order and party._status_label.text == "Not during combat.", "nor from the party screen")
	party.close()
	# Rewards go to the active creature, once.
	var xp: Array = GameManager.get_party().map(func(c: CreatureInstance) -> int: return c.xp + c.level * 100000)
	var tokens: int = GameManager.get_tokens()
	seed(5)
	mob.unit.hp = 0.0
	mob.state = WildMob.State.DEAD
	wc._on_mob_killed(mob)
	var gained: Array = []
	for i: int in 4:
		var c: CreatureInstance = GameManager.get_party()[i]
		gained.append(c.xp + c.level * 100000 - int(xp[i]))
	_check(gained[1] > 0 and gained[0] == 0 and gained[2] == 0 and gained[3] == 0 and GameManager.get_tokens() > tokens,
		"a kill pays XP to the active creature only %s" % str(gained))
	spawner.release(mob)
	# One faints after another: each next one steps in at once; whiteout when none is left.
	mob = _place_mob(spawner, 1, &"leafkit", 5, Vector3(45.0, 0.5, -2.0))
	mob.set_physics_process(false)
	mob.pull(wc.avatar)
	GameManager.save_data.tokens = 500
	var line_up: Array = []
	for i: int in 4:
		line_up.append(wc.unit.inst.data.id)
		var now: CombatUnit = wc.unit
		for hit: int in 40:
			if wc.unit != now or now.is_dead():
				break
			now.hp = 0.5
			wc._on_mob_strike(mob, CombatMath.auto_move())
		if i == 0:
			_check(wc.is_fighting() and wc.unit.gcd_left == 0.0 and mob.target == wc.avatar and wc.avatar.is_in_group(&"mob_target"), "the next creature can act at once")
	_check(line_up == [&"pebblepup", &"emberpup", &"leafkit", &"sparkmouse"] and GameManager.get_tokens() == 500 - Economy.WHITEOUT_PENALTY
		and wc.state == WorldCombat.State.EXPLORING and GameManager.has_living_party_member(), "all of the party can step in; whiteout when none is left %s" % str(line_up))
	# Party screen: role, active mark, ability details, "Set as active".
	await _frames(1)
	party.open()
	await _frames(2)
	party._on_row_pressed(1)
	await _frames(2)
	var lines: Array = party._detail_box.get_node("Abilities").get_children().map(func(l: Node) -> String: return (l as Label).text)
	_check(lines.size() == 4 and String(lines[1]).begins_with("2. Taunt: 10 Focus, instant, 8 s cooldown, 15 m") and String(lines[3]).begins_with("Lv 6  4. Headbutt")
		and (party._detail_box.get_child(0) as Label).text.contains("Tank"), "the party screen lists role and abilities %s" % str(lines.slice(1, 4, 2)))
	var panel_size: Vector2 = (party._detail_box.get_parent().get_parent().get_parent() as Control).size
	_check(panel_size.y <= 720.0 and panel_size.x <= 1280.0, "the party screen fits 1280x720 (%s)" % str(panel_size))
	party._on_make_lead()
	await _frames(2)
	_check(_roster_ids()[0] == &"pebblepup" and wc.unit.inst.data.id == &"pebblepup" and GameManager.get_active() == GameManager.get_party()[0],
		"Set as active moves the creature to slot 1 and puts it in the world")
	party.close()
	# A world catch of the fighting creature's own species, at a higher level.
	var fighter: CombatUnit = wc.unit
	var prey := _place_mob(spawner, 2, &"pebblepup", 12, wc.avatar.global_position + Vector3(0.0, 0.0, -3.0))
	prey.set_physics_process(false)
	var said: Array[String] = []
	var on_text := func(_at: Vector3, text: String, _kind: int, _crit: bool) -> void: said.append(text)
	wc.floating_text.connect(on_text)
	notices.clear()
	for attempt: int in 40:
		if not prey.is_alive():
			break
		GameManager.add_item(&"ultra_orb", 1)
		prey.unit.hp = 1.0
		wc.orb_item = CreatureDB.get_item(&"ultra_orb")
		wc._orb_target = prey
		wc._finish_orb()
	wc.floating_text.disconnect(on_text)
	var normal: int = fighter.inst.get_max_hp()
	_check(fighter.inst.level == 12 and said.has("Gotcha! Pebblepup - yours is now Lv 12") and notices.has("Pebblepup grew to Lv 12!")
		and is_equal_approx(fighter.max_hp, float(normal) * CombatConfig.HP_SCALE * fighter.role.hp_mult) and fighter.inst.current_hp <= normal,
		"a world catch raises the fighting creature, updates its HP and says so")
	wc.end_possession()
	_check(GameManager._input_locks == 0, "no input lock left after the open-world checks")
	WildMob.aggro_enabled = true
	main.queue_free()
	await _frames(2)
	WorldCombat.enabled = false


## Every hotbar press does something at once or says why not; nothing is queued.
func _check_presses(wc: WorldCombat, hud: CombatHUD, mob: WildMob, cast_i: int) -> void:
	var u: CombatUnit = wc.unit
	var results: Array = []
	var said: Array[String] = []
	var on_press := func(_i: int, r: WorldCombat.Press) -> void: results.append(r)
	var on_say := func(t: String) -> void: said.append(t)
	wc.ability_pressed.connect(on_press)
	wc.notice.connect(on_say)
	wc.set_physics_process(false)
	mob.set_physics_process(false)
	var ready := func() -> void:
		u.cancel_cast()
		u.gcd_left = 0.0
		u.cooldowns.fill(0.0)
		u.focus = CombatConfig.FOCUS_MAX
		mob.unit.hp = mob.unit.max_hp
		wc.avatar.input_dir = Vector2.ZERO
		wc.avatar.global_position = mob.global_position + Vector3(0.0, 0.0, 2.0)
		wc.avatar.face_towards(mob.global_position)
		wc.set_target(mob)
		wc._clock += 1.0
	# An instant fires on the press; during its GCD a second press only says so, and nothing fires later.
	ready.call()
	var fired: bool = wc.use_ability(0)
	var again: bool = wc.use_ability(0)
	_check(fired and not again and results == [WorldCombat.Press.FIRED, WorldCombat.Press.GCD] and said.has("Can't cast that yet"),
		"an instant fires on the press; a press during the GCD says it can't")
	hud._process(0.0)
	var swept: int = 0
	for i: int in u.moves.size():
		swept += 1 if hud._slot_gcd[i].size.y > 20.0 else 0
	_check(swept == u.moves.size(), "the GCD sweeps over every ability slot (%d)" % swept)
	_check(hud._slot_styles[0].border_color == Color.WHITE, "a press brightens its slot")
	hud._process(CombatHUD.PRESSED_SECONDS + 0.01)
	_check(hud._slot_styles[0].border_color == UIKit.COLOR_BORDER, "for a moment only")
	var focus: float = u.focus
	results.clear()
	for i: int in 20:
		u.tick(0.1, true)
	_check(is_zero_approx(u.gcd_left) and u.focus >= focus and results.is_empty() and not u.is_casting(), "the refused press doesn't fire when the GCD ends")
	# Every reason is told, also in quick succession.
	var reason := func(want: WorldCombat.Press, index: int) -> bool:
		results.clear()
		said.clear()
		var ok: bool = not wc.use_ability(index) and results == [want] and said == [WorldCombat.PRESS_TEXT[want]]
		ready.call()
		return ok
	var told: Dictionary = {}
	ready.call()
	u.cooldowns[0] = 3.0
	told["cooldown"] = reason.call(WorldCombat.Press.COOLDOWN, 0)
	u.focus = 0.0
	told["focus"] = reason.call(WorldCombat.Press.FOCUS, 0)
	wc.avatar.global_position = mob.global_position + Vector3(0.0, 0.0, 30.0)
	told["range"] = reason.call(WorldCombat.Press.RANGE, 0)
	wc.avatar.face_towards(wc.avatar.global_position + Vector3(0.0, 0.0, 5.0))
	told["facing"] = reason.call(WorldCombat.Press.FACING, 0)
	wc.set_target(null)
	told["no target"] = reason.call(WorldCombat.Press.NO_TARGET, 0)
	wc.avatar.input_dir = Vector2.RIGHT
	told["moving"] = reason.call(WorldCombat.Press.MOVING, cast_i)
	_check(told.values().all(func(ok: bool) -> bool: return ok), "each refused press says why: %s" % str(told))
	u.begin(cast_i)
	u.gcd_left = 0.0
	results.clear()
	wc.use_ability(0)
	_check(results == [WorldCombat.Press.CASTING] and u.is_casting(), "a press during a cast is refused and the cast goes on")
	ready.call()
	wc.avatar.input_dir = Vector2.RIGHT
	wc.use_ability(cast_i)
	_check(not u.is_casting() and is_zero_approx(u.gcd_left), "a cast pressed while moving costs no GCD")
	wc.avatar.input_dir = Vector2.ZERO
	wc.use_ability(cast_i)
	wc.avatar.input_dir = Vector2.RIGHT
	wc._tick_unit(u, 0.01)
	_check(not u.is_casting() and is_zero_approx(u.gcd_left) and u.focus >= CombatConfig.FOCUS_MAX - 0.1, "moving during a cast gives the GCD back")
	# The F1 log, and a key that something else swallowed.
	var lost: Array[int] = []
	wc.key_lost.connect(func(i: int, _f: String) -> void: lost.append(i))
	CombatHUD.log_presses = true
	ready.call()
	var key := InputEventKey.new()
	key.physical_keycode = KEY_1
	key.pressed = true
	wc._input(key)
	wc._unhandled_input(key)
	wc._process(0.0)
	var none_lost: bool = lost.is_empty()
	wc._input(key)
	wc._process(0.0)
	_check(none_lost and lost == [0] and hud._log_label.text.contains("FIRED") and hud._log_label.text.contains("SWALLOWED"),
		"the press log shows results and swallowed keys")
	CombatHUD.log_presses = false
	ready.call()
	wc.ability_pressed.disconnect(on_press)
	wc.notice.disconnect(on_say)
	wc.set_physics_process(true)
	mob.set_physics_process(true)
	await _frames(1)


## The active trio in the world: bodies, control, threat, social aggro, rewards, defeat.
func _test_party_combat() -> void:
	WorldCombat.enabled = true
	WorldCombat.party_size = CombatConfig.MAX_ACTIVE_CREATURES  # the dungeon mode
	CompanionDriver.enabled = false  # on again for the companion checks at the end
	_fresh_game(100)
	for id: StringName in [&"pebblepup", &"leafkit", &"sparkmouse", &"splashling"]:
		GameManager.add_creature(CreatureDB.get_creature(id), 5)
	GameManager.swap_roster(0, 1)  # Pebblepup, Emberpup, Leafkit, then reserves
	GameManager.swap_roster(1, 2)  # Pebblepup, Leafkit, Emberpup, Sparkmouse, Splashling
	GameManager.set_tutorial_step(SaveData.TUTORIAL_DONE)
	var main: Node3D = await _spawn_main()
	var wc := main.get_node("WorldCombat") as WorldCombat
	var player := main.get_node("Player") as PlayerController
	var rig := player.get_node("CameraRig") as CameraRig
	var spawner := main.get_node("MobSpawner") as MobSpawner
	var notices: Array[String] = []
	wc.notice.connect(func(t: String) -> void: notices.append(t))
	await _frames(3)
	var ids: Array = wc.units.map(func(u: CombatUnit) -> StringName: return u.inst.data.id)
	_check(ids == [&"pebblepup", &"leafkit", &"emberpup"] and wc.avatars.all(func(v: CreatureAvatar) -> bool: return v.visible and v.is_in_group(&"mob_target"))
		and not player.is_in_group(&"mob_target"), "the first three party members walk in the world; mobs can target them, not the trainer")
	var kept: CombatUnit = wc.units[2]
	kept.focus = 40.0
	GameManager.swap_roster(0, 2)
	_check(wc.units[0] == kept and wc.units[0].focus >= 40.0 and wc.units[0].slot == 0 and wc.avatars[0].creature.data.id == &"emberpup",
		"reordering the party moves a creature's slot and keeps its state")
	GameManager.swap_roster(0, 2)

	# A staged fight: no spawns, no aggro by distance.
	spawner.set_physics_process(false)
	WildMob.aggro_enabled = false
	for m: WildMob in spawner.mobs:
		spawner.release(m)
	player.teleport(Vector3(45.0, 0.5, 2.0))
	await _frames(2)
	var spread: float = INF
	for i: int in 3:
		spread = minf(spread, WorldCombat._flat_dist(wc.avatars[i], wc.avatars[(i + 1) % 3]))
	_check(spread > 1.0, "the trio snaps beside the trainer without stacking (%.1f m apart)" % spread)
	var mob := _place_mob(spawner, 0, &"leafkit", 5, Vector3(45.0, 0.5, -4.0))
	wc.set_target(mob)
	wc.begin_possession()
	mob.pull(wc.avatars[2])
	wc._start_combat(mob)
	mob.set_physics_process(false)  # only the checks below move its threat
	_check(wc.avatars[0].mode == CreatureAvatar.Mode.CONTROLLED and wc.avatars[1].mode == CreatureAvatar.Mode.COMPANION
		and wc.avatars[2].mode == CreatureAvatar.Mode.COMPANION and mob.target == wc.avatars[2], "in a fight you control one; the others are companions")

	# Threat decides whom the mob attacks; Taunt forces it.
	mob.threat.add(1, CombatConfig.AGGRO_THREAT * 1.05)
	mob.retarget()
	var stays: bool = mob.target == wc.avatars[2]
	mob.threat.add(1, CombatConfig.AGGRO_THREAT * 0.1)
	mob.retarget()
	_check(stays and mob.target == wc.avatars[1], "a mob changes target only past 110% threat")
	wc.avatars[0].global_position = mob.global_position + Vector3(0.0, 0.0, 2.0)
	wc.avatars[0].face_towards(mob.global_position)
	_check(wc.use_ability(1) and mob.target == wc.avatars[0] and mob.threat.forced == 0, "Taunt turns the mob on the tank")
	var hp1: float = wc.units[1].hp
	var hp0: float = wc.units[0].hp
	for i: int in 5:
		wc._on_mob_strike(mob, CombatMath.auto_move())
	_check(wc.units[0].hp < hp0 and wc.units[1].hp == hp1, "a mob's hits land on the creature it targets")

	# Healing: needs no enemy or facing, picks the weakest ally, makes threat.
	wc.units[0].hp = wc.units[0].max_hp * 0.5
	wc._swap_cd = 0.0
	_check(wc.set_control(1) and wc.unit.inst.data.id == &"leafkit" and rig.get_follow_target() == wc.avatars[1]
		and wc.avatars[0].mode == CreatureAvatar.Mode.COMPANION and wc.target == mob, "swapping control moves the camera and keeps the target")
	_check(not wc.set_control(2), "control can't be swapped again for 1 s")
	wc._process(CombatConfig.SWAP_COOLDOWN + 0.05)
	wc.avatars[1].face_towards(wc.avatars[1].global_position + Vector3(0.0, 0.0, 9.0))
	var threat1: float = mob.threat.values[1]
	hp0 = wc.units[0].hp
	wc.unit.gcd_left = 0.0
	var casting: bool = wc.use_ability(1) and wc.unit.is_casting()
	wc._tick_unit(wc.unit, 1.6)
	_check(casting and wc.units[0].hp > hp0 and mob.threat.values[1] > threat1, "Heal: 1.5 s cast, goes to the weakest ally without facing anything, makes threat")

	# HUD: party frames, whom the target attacks, locked hotbar slots, swap keys and clicks.
	var hud := main.get_node("CombatHUD") as CombatHUD
	await _frames(2)
	_check(hud.party_box.visible and hud.party_frames.all(func(f: PanelContainer) -> bool: return f.visible)
		and hud._party_names[0].text.begins_with("T ") and hud._party_names[1].text.begins_with("H ") and hud._party_names[2].text.begins_with("D ")
		and hud._party_styles[1].border_color == UIKit.COLOR_BORDER and hud._party_styles[0].border_color != UIKit.COLOR_BORDER,
		"party frames show the trio with role letters, the controlled one framed in gold")
	_check(hud._target_attacks.visible and hud._target_attacks.text == "Attacking: Pebblepup", "the target frame shows whom the target attacks")
	_check(hud._slots[3].visible and hud._slots[3].modulate == CombatHUD.LOCKED_TINT and hud._slot_costs[3].text == "Lv 6" and not hud._slots[4].visible
		and not wc.use_ability(3) and notices.has("Unlocks at level 6"), "a Lv 5 Common shows its 4th ability locked until Lv 6, and no 5th slot")
	_check(hud._slots[1].modulate == Color.WHITE and hud._slots[0].modulate != Color.WHITE, "turned away: the attack slot is tinted, the heal slot isn't")
	var press := func(code: Key, meta: bool) -> void:
		var key := InputEventKey.new()
		key.physical_keycode = code
		key.pressed = true
		key.meta_pressed = meta
		key.ctrl_pressed = meta
		wc._swap_cd = 0.0
		wc._unhandled_input(key)
	press.call(KEY_C, true)
	var copy_ignored: bool = wc.controlled == 1
	press.call(KEY_C, false)
	var by_c: bool = wc.controlled == 2
	press.call(KEY_Z, false)
	var by_z: bool = wc.controlled == 0
	press.call(KEY_X, false)
	_check(copy_ignored and by_c and by_z and wc.controlled == 1, "Z, X and C take control of creatures 1-3; Cmd/Ctrl+C doesn't")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	wc._swap_cd = 0.0
	hud._on_party_frame_input(click, 0)
	_check(wc.controlled == 0, "clicking a party frame takes control of that creature")
	var party_rect: Rect2 = hud.party_box.get_global_rect()
	_check(party_rect.end.y < hud.creature_frame.get_global_rect().position.y and party_rect.end.y < 640.0,
		"the party frames end above the creature frame (%.0f)" % party_rect.end.y)

	# Rewards: tokens once per kill, full XP to everyone standing.
	var kill := func(who: Array[int]) -> Array:
		var prey := _place_mob(spawner, 1, &"leafkit", 5, Vector3(45.0, 0.5, -6.0))
		prey.set_physics_process(false)
		for i: int in 3:
			wc.units[i].hp = wc.units[i].max_hp * 0.9 if who.has(i) else 0.0
		var tokens: int = GameManager.get_tokens()
		var xp: Array = wc.units.map(func(u: CombatUnit) -> int: return u.inst.xp + u.inst.level * 100000)
		prey.unit.hp = 0.0
		prey.state = WildMob.State.DEAD
		seed(99)
		wc._on_mob_killed(prey)
		spawner.release(prey)
		return [GameManager.get_tokens() - tokens, wc.units.map(func(u: CombatUnit) -> int: return u.inst.xp + u.inst.level * 100000 - int(xp[u.slot]))]
	wc.controlled = 0
	var solo: Array = kill.call([0] as Array[int])
	var trio: Array = kill.call([0, 1, 2] as Array[int])
	_check(int(solo[0]) > 0 and solo[0] == trio[0], "a trio kill pays the same tokens as a solo kill (%d)" % int(trio[0]))
	_check(solo[1][0] > 0 and solo[1][1] == 0 and solo[1][2] == 0 and trio[1][0] == solo[1][0] and trio[1][1] == solo[1][0] and trio[1][2] == solo[1][0],
		"each standing creature gets the full XP, a fainted one none (%s, %s)" % [str(solo[1]), str(trio[1])])

	# Social aggro: the pair partner joins, nobody else, never past party size + 1, and not in the tutorial.
	var pack := func(already: int) -> int:
		for m: WildMob in spawner.mobs:
			m.partner = null
			spawner.release(m)
		wc.engaged.clear()
		for i: int in 6:
			var m := _place_mob(spawner, i, &"leafkit", 5, Vector3(45.0 + 1.5 * i, 0.5, -8.0))
			m.set_physics_process(false)
			if i >= 6 - already:
				wc.engaged.append(m)
		spawner.mobs[0].partner = spawner.mobs[1]
		spawner.mobs[1].partner = spawner.mobs[0]
		WildMob.aggro_enabled = true
		spawner.mobs[0].pull(wc.avatars[0])
		WildMob.aggro_enabled = false
		return wc.engaged.size() - already
	var two: int = pack.call(0)
	var capped: int = pack.call(3)
	GameManager.set_tutorial_step(4)
	var taught: int = pack.call(0)
	GameManager.set_tutorial_step(SaveData.TUTORIAL_DONE)
	for m: WildMob in spawner.mobs:
		m.partner = null
	for i: int in 3:
		wc.units[i].hp = wc.units[i].max_hp
	_check(two == 2 and capped == 1 and taught == 1, "social aggro: only the pair partner joins, up to party size + 1, never in the tutorial (%d, %d, %d)" % [two, capped, taught])

	# Fainting one by one: control passes on, reserves don't step in, defeat only when all three are down.
	for m: WildMob in spawner.mobs:
		spawner.release(m)
	mob = _place_mob(spawner, 0, &"leafkit", 5, Vector3(45.0, 0.5, -4.0))
	mob.set_physics_process(false)
	mob.pull(wc.avatars[0])
	var faint := func(slot: int) -> void:
		mob.target = wc.avatars[slot]
		for i: int in 30:
			if not WorldCombat.is_up(wc.units[slot]):
				break
			wc.units[slot].hp = 0.5
			wc._on_mob_strike(mob, CombatMath.auto_move())
	faint.call(1)
	var one_down: bool = wc.controlled == 0 and wc.living_count() == 2 and wc.state == WorldCombat.State.POSSESSED
	faint.call(0)
	var two_down: bool = wc.controlled == 2 and wc.living_count() == 1 and wc.state == WorldCombat.State.POSSESSED \
		and wc.avatars[2].mode == CreatureAvatar.Mode.CONTROLLED and mob.target == wc.avatars[2]
	_check(one_down and two_down and wc.units[0].inst.data.id == &"pebblepup", "fainted creatures stay down; control and mobs move to whoever stands")
	mob.force_evade()
	wc.end_possession()
	ids = wc.units.map(func(u: CombatUnit) -> StringName: return u.inst.data.id)
	_check(ids == [&"emberpup", &"sparkmouse", &"splashling"] and wc.controlled == 0 and wc.avatars[0].is_in_group(&"mob_target"),
		"after the fight the next living party members fill the trio %s" % str(ids))
	GameManager.heal_all()
	await _frames(1)
	mob = _place_mob(spawner, 1, &"leafkit", 5, Vector3(45.0, 0.5, -4.0))
	mob.set_physics_process(false)
	mob.pull(wc.avatars[0])
	GameManager.save_data.tokens = 500
	for slot: int in 3:
		faint.call(slot)
	_check(GameManager.get_tokens() == 500 - Economy.WHITEOUT_PENALTY and wc.state == WorldCombat.State.EXPLORING and wc.living_count() == 3
		and wc.units[0].inst.data.id == &"pebblepup", "all three down is a defeat, even with healthy reserves; everyone is healed")

	GameManager.add_item(&"potion", 1)
	wc.in_combat = true
	wc.units[0].hp = wc.units[0].max_hp * 0.3
	wc.units[0]._write_back()
	var low: float = wc.units[0].hp
	GameManager.apply_item(&"potion", wc.units[0].inst)
	_check(wc.units[0].hp > low, "a potion used from the party screen mid-fight reaches the fighting creature")
	wc.in_combat = false
	GameManager.heal_all()
	await _check_companions(wc, player, spawner)
	_check(GameManager._input_locks == 0, "no input lock left after party combat")
	WorldCombat.party_size = CombatConfig.ACTIVE_PARTY_SIZE
	WildMob.aggro_enabled = true
	main.queue_free()
	await _frames(2)
	WorldCombat.enabled = false


## The two AI companions in a live fight, while the creature you control does nothing.
func _check_companions(wc: WorldCombat, player: PlayerController, spawner: MobSpawner) -> void:
	CompanionDriver.enabled = true
	for m: WildMob in spawner.mobs:
		spawner.release(m)
	wc.set_target(null)
	player.teleport(Vector3(45.0, 0.5, 4.0))
	await _seconds(0.5)
	# Control the damage creature; tank and healer play themselves.
	wc._swap_cd = 0.0
	wc.set_control(2)
	var idle := _place_mob(spawner, 4, &"leafkit", 5, Vector3(62.0, 0.5, -4.0))
	var foe := _place_mob(spawner, 0, &"pebblepup", 5, Vector3(45.0, 0.5, -6.0))
	foe.pull(wc.avatars[2])
	_check(wc.companions.pick_target(wc.units[0]) == foe, "companions pick the mob that attacks you")
	wc.units[2].hp = wc.units[2].max_hp * 0.5
	var seen: Dictionary = {}
	var foe_hp: float = foe.unit.hp
	var low: float = wc.units[2].hp
	var limit: int = Time.get_ticks_msec() + 12000
	while Time.get_ticks_msec() < limit and seen.size() < 5:
		await _frames(1)
		if wc.units[2].hp < wc.units[2].max_hp * 0.15:
			wc.units[2].hp = wc.units[2].max_hp * 0.15  # keep the bait standing
		if foe.target == wc.avatars[0]:
			seen["taunt"] = true
		if wc.units[2].hp > low + 1.0:
			seen["heal"] = true
		low = wc.units[2].hp
		if foe.unit.hp < foe_hp:
			seen["damage"] = true
		if WorldCombat._flat_dist(wc.avatars[0], foe) <= 3.5 and wc.companions.can_hit(wc.units[0], foe):
			seen["tank in melee"] = true
		if wc.companions.can_hit(wc.units[1], foe) and WorldCombat._flat_dist(wc.avatars[1], foe) > 4.0:
			seen["healer at range"] = true
	_check(seen.size() == 5, "companions play their roles in a live fight: %s" % str(seen.keys()))
	_check(not idle.is_engaged() and idle.unit.hp == idle.unit.max_hp and wc.controlled == 2, "companions leave mobs outside the fight alone")

	# A long fight creates no lasting objects (threat, effects and decisions are reused).
	for u: CombatUnit in wc.units:
		u.heal_full()
	foe.unit.heal_full()
	foe.set_physics_process(false)
	for u: CombatUnit in wc.units:
		u.focus = 0.0
	wc.combat_text.set_process(false)
	wc._process(0.05)
	# Count only after deferred frees have run: on a busy machine frees queued by earlier steps (or by the fight)
	# can still be pending when the count is taken, which read as a leak (+59) that wasn't one.
	await _frames(2)
	var objects: int = int(Performance.get_monitor(Performance.OBJECT_COUNT))
	for i: int in 400:
		foe.unit.hp = foe.unit.max_hp
		foe.threat.tick(0.05)
		wc._process(0.05)
	await _frames(2)
	var grown: int = int(Performance.get_monitor(Performance.OBJECT_COUNT)) - objects
	_check(grown <= 2, "20 s of party combat leaves no objects behind (%+d)" % grown)
	wc.combat_text.set_process(true)
	foe.force_evade()
	wc.end_possession()
	for m: WildMob in spawner.mobs:
		spawner.release(m)
	player.teleport(Vector3(45.0, 0.5, 30.0))
	await _seconds(0.6)
	var near: bool = true
	for body: CreatureAvatar in wc.avatars:
		near = near and body.mode == CreatureAvatar.Mode.FOLLOW and WorldCombat._flat_dist(body, player) < 5.0
	_check(near, "after the fight the whole trio follows the trainer")


## MapData, MapMath and the baked texture (stage 1 of the maps slice).
func _test_maps() -> void:
	var map := CreatureDB.get_map(&"route1")
	_check(map != null and map.display_name != "" and map.size() == Vector2(1024.0, 1024.0), "route1 MapData loads with 1024 m bounds")
	if map == null:
		return
	var worst: float = 0.0
	var corners: Array[Vector2] = [map.world_min, map.world_max, Vector2(map.world_min.x, map.world_max.y),
		Vector2(map.world_max.x, map.world_min.y), (map.world_min + map.world_max) * 0.5, Vector2(2.8, 7.4)]
	for p: Vector2 in corners:
		worst = maxf(worst, MapMath.uv_to_world(map, MapMath.world_to_uv(map, p)).distance_to(p))
	_check(worst < 0.001, "world -> UV -> world round trip on the corners, centre and village (worst %.5f m)" % worst)
	_check(MapMath.world_to_uv(map, map.world_min).is_equal_approx(Vector2.ZERO) and MapMath.world_to_uv(map, map.world_max).is_equal_approx(Vector2.ONE)
		and MapMath.world_to_uv(map, Vector2.ZERO).is_equal_approx(Vector2(0.5, 0.5)), "UV corners: north-west (0,0), south-east (1,1), centre (0.5,0.5)")
	_check(MapMath.world_to_uv(map, Vector2(0.0, -100.0)).y < 0.5, "north (-Z) is up on the map")
	var outside: Array[String] = []
	for area: AreaData in map.get_areas():
		for edge: Vector2 in [Vector2(area.radius, 0), Vector2(-area.radius, 0), Vector2(0, area.radius), Vector2(0, -area.radius)]:
			if not MapMath.contains(map, area.center + edge):
				outside.append(String(area.id))
				break
	for poi: MapPoi in map.pois:
		if not MapMath.contains(map, poi.position):
			outside.append(String(poi.id))
	_check(map.get_areas().size() == CreatureDB.get_areas(&"route1").size() and outside.is_empty(), "all %d areas and %d points of interest lie inside the map (outside: %s)" % [map.get_areas().size(), map.pois.size(), outside])
	var kinds: Dictionary = {}
	var hubs_ok := true
	for poi: MapPoi in map.pois:
		kinds[poi.kind] = int(kinds.get(poi.kind, 0)) + 1
		if poi.kind == MapPoi.Kind.HUB and not CreatureDB.get_npcs().any(func(n: NpcData) -> bool: return n.hub == poi.hub):
			hubs_ok = false
	_check(int(kinds.get(MapPoi.Kind.VILLAGE, 0)) == 1 and int(kinds.get(MapPoi.Kind.GATE, 0)) == 1 and int(kinds.get(MapPoi.Kind.HUB, 0)) == 6 and hubs_ok
		and map.get_poi(&"route1.village").always_known, "points of interest: the village (always known), 6 hubs with their givers, the east gate")
	var tex := map.get_texture()
	var info: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/map/route1.json"))
	var per_m: int = int((info as Dictionary).get("texels_per_metre", 1)) if info is Dictionary else 1
	_check(tex != null and per_m >= 1 and tex.get_width() == roundi(map.size().x) * per_m and tex.get_height() == roundi(map.size().y) * per_m,
		"baked texture matches the bounds (%d texel(s) per metre): %s" % [per_m, tex.get_size() if tex != null else "missing"])
	var mini_tex := map.get_minimap_texture()
	_check(mini_tex != null and mini_tex != tex and mini_tex.get_size() == tex.get_size() and map.texture_path.ends_with(".webp") and map.minimap_texture_path.ends_with(".webp"),
		"two textures: the painted world map and the rendered minimap, same size, both WebP")
	var no_mini := MapData.new()
	no_mini.texture_path = map.texture_path
	_check(no_mini.get_minimap_texture() == no_mini.get_texture() and no_mini.get_texture() != null, "a map without a minimap texture uses its world map texture")
	var info_ok: bool = info is Dictionary and Vector2(info["world_min"][0], info["world_min"][1]) == map.world_min and Vector2(info["world_max"][0], info["world_max"][1]) == map.world_max
	_check(info_ok, "tools/bake_map.py baked the same bounds as the MapData")
	# Every map: both textures, at its bounds, and not stale (bake_map --check reads the sources, the kit and the config).
	var art_bad: Array[String] = []
	var root: String = ProjectSettings.globalize_path("res://")
	for each: MapData in CreatureDB.get_maps():
		var m_info: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/map/%s.json" % each.id))
		var m_per: int = int((m_info as Dictionary).get("texels_per_metre", 0)) if m_info is Dictionary else 0
		var w := each.get_texture()
		var mm_tex := each.get_minimap_texture()
		if (w == null or mm_tex == null or mm_tex == w or m_per < 1 or w.get_width() != roundi(each.size().x) * m_per
				or mm_tex.get_size() != w.get_size() or Vector2(m_info["world_min"][0], m_info["world_min"][1]) != each.world_min):
			art_bad.append("%s textures" % each.id)
		var out: Array = []
		if OS.execute("python3", ["-B", root + "tools/bake_map.py", "--check", "--map", String(each.id)], out, true) != 0:
			art_bad.append("%s stale: %s" % [each.id, str(out).strip_edges().right(120)])
	_check(art_bad.is_empty() and CreatureDB.get_maps().size() == 3,
		"every map's world map and minimap are baked at its bounds and up to date (%d maps) %s" % [CreatureDB.get_maps().size(), art_bad])
	var no_tex := MapData.new()
	no_tex.texture_path = "res://assets/map/missing.png"
	_check(no_tex.get_texture() == null, "a missing map texture gives null (the UI draws a plain background)")
	var c := Vector2(100.0, -50.0)
	var back := MapMath.from_minimap(MapMath.to_minimap(Vector2(130.0, -10.0), c, 1.7, 0.6), c, 1.7, 0.6)
	_check(back.distance_to(Vector2(130.0, -10.0)) < 0.001 and MapMath.to_minimap(Vector2(100.0, -60.0), c, 1.0, 0.0).is_equal_approx(Vector2(0.0, -10.0)),
		"minimap offsets: north is up when unrotated, and the rotation round-trips")
	_check(MapMath.clamp_to_rim(Vector2(300.0, 400.0), 80.0).is_equal_approx(Vector2(48.0, 64.0)) and MapMath.clamp_to_rim(Vector2(10.0, 0.0), 80.0) == Vector2(10.0, 0.0), "edge arrows clamp to the minimap rim")
	_check(is_equal_approx(MapMath.heading(Basis.IDENTITY), 0.0) and is_equal_approx(MapMath.heading(Basis(Vector3.UP, -PI / 2.0)), PI / 2.0), "heading: 0 facing north, +90 degrees facing east")


## The HUD minimap: settings, zoom, icons, discovery, edge arrow, layout, no per-frame allocations.
func _test_minimap() -> void:
	_fresh_game(100)
	GameManager.set_tutorial_step(SaveData.TUTORIAL_DONE)
	MapSettings.set_show_minimap(true)
	MapSettings.set_rotate(false)
	MapSettings.set_zoom(MapSettings.DEFAULT_ZOOM)
	var main: Node3D = await _spawn_main()
	var hud := get_tree().get_first_node_in_group(&"hud") as GameHUD
	var mm := hud.minimap
	var qm := main.get_node("QuestManager") as QuestManager
	var player := main.get_node("Player") as PlayerController
	await _frames(3)
	_check(mm != null and hud.is_ancestor_of(mm) and mm.frame.visible and mm.map != null and mm._mat.shader != null and mm._mat.get_shader_parameter(&"has_tex")
		and mm._mat.get_shader_parameter(&"map_tex") == mm.map.get_minimap_texture(),
		"the minimap is in the HUD (hidden with it in cinematics), drawing the rendered minimap texture")
	var cfg := ConfigFile.new()
	_check(cfg.load(TEST_SETTINGS) == OK and bool(cfg.get_value("map", "show_minimap", false)), "Show minimap is on by default and saved in settings.cfg")
	MapSettings.set_show_minimap(false)
	await _frames(2)
	var hidden: bool = not mm.frame.visible
	MapSettings.set_show_minimap(true)
	MapSettings.load_settings()
	await _frames(2)
	_check(hidden and mm.frame.visible and MapSettings.shows_minimap(), "Show minimap off hides it; the setting survives a reload")
	# Zoom: - / = and the buttons, clamped, saved.
	var before: float = mm.get_metres_per_px()
	var plus := InputEventAction.new()
	plus.action = &"minimap_zoom_in"
	plus.pressed = true
	mm._unhandled_input(plus)
	var zoomed_in: bool = mm.get_metres_per_px() < before
	for i: int in 6:
		mm.zoom_out_button.pressed.emit()
	_check(zoomed_in and MapSettings.zoom() == MapSettings.ZOOM_METRES.size() - 1 and mm.zoom_out_button.disabled and not mm.zoom_in_button.disabled,
		"= zooms in, the buttons zoom out and stop at the last step")
	var keys: Dictionary = {}
	var shared: Array[String] = []
	for action: StringName in InputMap.get_actions():
		if String(action).begins_with("ui_"):
			continue
		for ev: InputEvent in InputMap.action_get_events(action):
			var k := ev as InputEventKey
			if k == null:
				continue
			var key: String = "%d/%s" % [k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode, k.shift_pressed]
			if keys.has(key):
				shared.append("%s+%s" % [keys[key], action])
			keys[key] = action
	_check(shared.is_empty() and InputMap.has_action(&"minimap_zoom_out"), "no two game actions share a key (zoom on - and =): %s" % str(shared))
	MapSettings.set_zoom(MapSettings.DEFAULT_ZOOM)
	mm._apply_zoom()
	# Icons: near Brightfield Farmstead the hub is discovered and the givers' markers match QuestRules.
	var hub: MapPoi = mm.map.get_poi(&"route1.hub_brightfield_farmstead")
	GameManager.save_data.completed_quests.append("route1.welcome_wilds")  # Tobin's and Maren's next quests open
	qm.quest_changed.emit(&"route1.welcome_wilds")
	player.teleport(Vector3(hub.position.x - 20.0, WorldTerrain.height_at(hub.position.x - 20.0, hub.position.y) + 0.5, hub.position.y))
	await _frames(2)
	mm.discover_nearby()
	mm.collect_icons()
	var snap := mm.icon_snapshot()
	var ids: Array = snap.map(func(e: Array) -> StringName: return e[0])
	_check(GameManager.save_data.discovered_pois.has(String(hub.id)) and ids.has(hub.id) and not ids.has(&"route1.hub_millbrook_mill"),
		"walking up to a hub discovers it; undiscovered hubs stay off the minimap")
	var wrong: Array[String] = []
	var shown_npcs: int = 0
	for npc: NpcData in CreatureDB.get_npcs():
		var m := qm.marker_for(npc.npc_id)
		var off := MapMath.to_minimap(Vector2(npc.position.x, npc.position.z), mm._center, mm.get_metres_per_px(), 0.0)
		var entry: Array = []
		for e: Array in snap:
			if e[0] == npc.npc_id:
				entry = e
		var expect: bool = m != QuestRules.Marker.NONE and off.length() <= mm.icon_radius()
		if expect != not entry.is_empty() or (expect and int(entry[1]) != Minimap.marker_icon(m)):
			wrong.append(String(npc.npc_id))
		shown_npcs += 1 if expect else 0
	_check(wrong.is_empty() and shown_npcs >= 1, "minimap quest icons equal QuestRules.marker_for for every NPC in range (%d shown; wrong: %s)" % [shown_npcs, wrong])
	_check(snap.all(func(e: Array) -> bool: return (e[2] as Vector2).length() <= mm.icon_radius()), "every icon sits inside the rim")
	# Edge arrow toward an out-of-range beam target.
	var tracker := qm.get_node("QuestTracker") as QuestTracker
	var far := _make_quest("mm_far", &"test.x", [_objective(ObjectiveData.Type.VISIT, {"area_id": &"thornreach"})] as Array[ObjectiveData])
	qm.register(far)
	qm.accept(far.id)
	qm.set_focus(far.id)
	await _seconds(0.6)
	mm.collect_icons()
	_check(tracker.marker.get_target() != null and mm.has_goal_arrow(), "an out-of-range quest goal shows an arrow on the rim")
	qm.abandon(far.id)
	# Rotation follows the camera when set.
	MapSettings.set_rotate(true)
	var cam := get_viewport().get_camera_3d()
	await _frames(2)
	_check(cam != null and is_equal_approx(mm.get_angle(), MapMath.heading(cam.global_basis)), "Rotate minimap turns it with the camera")
	MapSettings.set_rotate(false)
	await _frames(2)
	_check(mm.get_angle() == 0.0, "north up by default")
	# Layout: clear of the stats panel, trackers, toast, target frame, combat log and creature frame.
	var ob := main.get_node("Onboarding") as Onboarding
	var combat := main.get_node("CombatHUD") as CombatHUD
	GameManager.set_tutorial_step(4)
	GameManager.emit_event(&"tutorial_changed")
	hud.show_toast("A rather long toast message that would run all the way across the top of the screen if nothing stopped it")
	await _frames(3)
	var box := Rect2(mm.get_global_rect().position, Vector2(Minimap.SIZE, Minimap.SIZE + Minimap.LABEL_HEIGHT))
	var others := {"stats and trackers": hud.tracker_slot.get_parent().get_global_rect(), "tutorial tracker": ob.tracker.get_global_rect(),
		"toast": hud._toast_label.get_global_rect(), "target frame": combat.target_frame.get_global_rect(),
		"combat log": combat._log_label.get_global_rect(), "creature frame": combat.creature_frame.get_global_rect(),
		"tip card": ob.card.get_global_rect()}
	var hits: Array[String] = []
	for key: String in others:
		if box.intersects(others[key] as Rect2):
			hits.append(key)
	var screen := get_viewport().get_visible_rect()
	_check(hits.is_empty() and screen.encloses(box), "the minimap overlaps nothing on the HUD and stays on screen (%s)" % str(hits))
	var hint: Label = null
	for node: Node in hud.find_children("*", "Label", true, false):
		if (node as Label).text == ControlsPanel.hint_text():
			hint = node as Label
	_check(hint != null and hint.get_minimum_size().x + 16.0 <= 1280.0, "the key hint line fits a 1280 px wide screen (%.0f px)" % (hint.get_minimum_size().x if hint != null else -1.0))
	GameManager.set_tutorial_step(SaveData.TUTORIAL_DONE)
	# No per-frame allocations: objects and static memory stay flat over 300 frames of minimap updates.
	for i: int in 30:
		mm._process(0.016)
	var objects: float = Performance.get_monitor(Performance.OBJECT_COUNT)
	var memory: float = Performance.get_monitor(Performance.MEMORY_STATIC)
	for i: int in 300:
		mm._process(0.016)
	var d_obj: float = Performance.get_monitor(Performance.OBJECT_COUNT) - objects
	var d_mem: float = Performance.get_monitor(Performance.MEMORY_STATIC) - memory
	_check(d_obj == 0.0 and d_mem < 16384.0, "300 minimap frames allocate nothing that stays (objects %+d, memory %+d bytes)" % [d_obj, d_mem])
	main.queue_free()
	await _frames(2)


## Moves the player without physics: long jumps make the physics step print "Vector3 cannot be normalized" while the
## ground collision catches up (also on main; F1 teleports do it too). These checks only need the position.
func _jump(player: PlayerController, pos: Vector3) -> void:
	player.set_physics_process(false)
	player.teleport(pos)


## The world map (M): fog of war, discovery, labels, tooltip, objective ring, waypoint, keys.
func _test_world_map() -> void:
	# Old saves: no discovered_pois field loads empty, visited areas kept.
	GameManager.save_path = OLD_SAVE_FIXTURE
	GameManager.load_game()  # read only
	GameManager.save_path = TEST_SAVE
	_check(GameManager.save_data.discovered_pois.is_empty() and GameManager.save_data.tokens == 321, "the pre_xp save loads with no discovered places and is otherwise unchanged")
	_fresh_game(100)
	GameManager.set_tutorial_step(SaveData.TUTORIAL_DONE)
	var main: Node3D = await _spawn_main()
	var wm := main.get_node("WorldMap") as WorldMap
	var qm := main.get_node("QuestManager") as QuestManager
	var tracker := qm.get_node("QuestTracker") as QuestTracker
	var player := main.get_node("Player") as PlayerController
	await _frames(3)
	_check(wm != null and not wm.is_open and wm.map != null and wm.image.texture is Texture2D and wm.area_labels.size() == CreatureDB.get_areas(&"route1").size(), "the world map is built and closed")
	# M opens it (exact match: Shift+M does not), it locks input like any menu, M or Esc closes.
	var m := InputEventKey.new()
	m.physical_keycode = KEY_M
	m.pressed = true
	wm._unhandled_input(m)
	var opened: bool = wm.is_open and GameManager.is_input_locked
	wm._unhandled_input(m)
	var shift_m := m.duplicate() as InputEventKey
	shift_m.shift_pressed = true
	wm._unhandled_input(shift_m)
	_check(opened and not wm.is_open and not GameManager.is_input_locked, "M opens the world map (input locked, combat frozen) and closes it; Shift+M does not")
	_check(ControlsPanel.CONTROLS.any(func(r: Array) -> bool: return r[0] == "M") and ControlsPanel.CONTROLS.any(func(r: Array) -> bool: return r[0] == "Shift+M" and r[1] == "Mute")
		and ControlsPanel.hint_text().contains("M world map"), "controls list: M world map, Shift+M mute, - / = zoom; M in the hint line")
	# Fog of war: every area registers through area_entered.
	_check(wm.area_labels.all(func(l: Label) -> bool: return l.text == "???"), "a new game shows every area as ???")
	var entered: Array[String] = []
	var listener := func(id: StringName, data: Dictionary) -> void:
		if id == &"area_entered":
			entered.append(String(data.get("area_id", "")))
	GameManager.game_event.connect(listener)
	for area: AreaData in CreatureDB.get_areas(&"route1"):
		_jump(player, Vector3(area.center.x, WorldTerrain.height_at(area.center.x, area.center.y) + 0.5, area.center.y))
		await _frames(2)
	GameManager.game_event.disconnect(listener)
	var mill: MapPoi = wm.map.get_poi(&"route1.hub_millbrook_mill")
	_jump(player, Vector3(mill.position.x + 10.0, WorldTerrain.height_at(mill.position.x + 10.0, mill.position.y) + 0.5, mill.position.y))
	await _frames(2)
	(get_tree().get_first_node_in_group(&"hud") as GameHUD).minimap.discover_nearby()
	var missing: Array[String] = []
	for area: AreaData in CreatureDB.get_areas(&"route1"):
		if not entered.has(String(area.id)) or not GameManager.save_data.visited_zones.has(String(area.id)):
			missing.append(String(area.id))
	_check(missing.is_empty(), "all 14 areas register through area_entered and are discovered (missing: %s)" % str(missing))
	# The one-time map tip: on the first area (or place) found after the tutorial, old saves too; not during it.
	var ob := main.get_node("Onboarding") as Onboarding
	var has_map_tip := func() -> bool:
		return ob.get_card_id() == "first_map" or ob._card_queue.any(func(c: Dictionary) -> bool: return c.get("id", "") == "first_map")
	GameManager.game_event.connect(ob._on_tip_event)  # this test runs with Onboarding off; only its tips listen
	GameManager.save_data.tips_enabled = false  # an old save: no onboarding hints, but this tip still shows
	GameManager.set_tutorial_step(3)
	GameManager.save_data.visited_zones.erase("pebble_rise")
	GameManager.visit_zone(&"pebble_rise")
	await _frames(2)
	var during: bool = has_map_tip.call()
	GameManager.set_tutorial_step(SaveData.TUTORIAL_DONE)
	GameManager.save_data.visited_zones.erase("millbrook")
	GameManager.visit_zone(&"millbrook")
	await _frames(2)
	_check(not during and has_map_tip.call(), "the first area found after the tutorial shows the one-time map tip (old saves too, not during the tutorial)")
	GameManager.game_event.disconnect(ob._on_tip_event)
	ob._card_queue.clear()
	ob.dismiss_card()
	GameManager.save_game()
	GameManager.load_game()
	_check(GameManager.save_data.visited_zones.size() == CreatureDB.get_areas(&"route1").size() and not GameManager.save_data.discovered_pois.is_empty(), "discovered areas and places survive a save and reload")
	wm.open()
	await _frames(2)
	var undiscovered: int = wm.area_labels.filter(func(l: Label) -> bool: return l.text.begins_with("???")).size()
	_check(undiscovered == 0, "discovered areas show their names")
	# Labels: no overlaps at 1280x720 and 1920x1080 (names only where a level band would collide).
	for screen: Vector2 in [Vector2(1280.0, 720.0), Vector2(1920.0, 1080.0)]:
		var rects := wm.layout_labels(WorldMap.map_rect_for(screen).size)
		var overlaps: Array[String] = []
		for i: int in rects.size():
			for j: int in range(i + 1, rects.size()):
				if rects[i].intersects(rects[j]):
					overlaps.append("%s/%s" % [wm._areas[i].id, wm._areas[j].id])
		var compacted: int = wm.compact.count(true)
		var side := WorldMap.map_rect_for(screen).size
		for r: Rect2 in rects:
			if not Rect2(Vector2.ZERO, side).encloses(r):
				overlaps.append("outside the map")
			if r.intersects(wm.cartouche_rect(side)) or r.intersects(wm.compass_rect(side)):
				overlaps.append("over the cartouche or compass")
		_check(overlaps.is_empty(), "world map labels don't overlap at %dx%d (%d show the name only): %s" % [screen.x, screen.y, compacted, str(overlaps)])
	wm._layout()
	var some: AreaData = CreatureDB.get_area(&"goldmeadow_grass")
	var tip := wm.tooltip_text(some)
	_check(tip.contains("Goldmeadow") and tip.contains(some.level_text()) and tip.contains("Leafkit"), "hovering a discovered area shows name, level band and species")
	var hover := InputEventMouseMotion.new()
	hover.position = wm.world_to_overlay(some.center)
	wm._on_overlay_input(hover)
	_check(wm.tooltip.visible and wm.tooltip_label.text == tip, "the tooltip follows the mouse over an area")
	GameManager.save_data.visited_zones.erase("goldmeadow_grass")
	_check(wm.tooltip_text(some).begins_with("???") and not wm.tooltip_text(some).contains("Leafkit"), "an undiscovered area's tooltip hides its species")
	GameManager.save_data.visited_zones.append("goldmeadow_grass")
	# Places: hovering a discovered hub, the village or the gate shows its name and quest givers; undiscovered ones
	# have no marker and no tooltip.
	var farm := wm.map.get_poi(&"route1.hub_brightfield_farmstead")
	var gate := wm.map.get_poi(&"route1.east_gate")
	GameManager.save_data.discovered_pois.erase(String(gate.id))
	_check(farm != null and gate != null and wm.poi_at_px(wm.world_to_overlay(gate.position)) == null, "an undiscovered gate has no marker to hover")
	GameManager.discover_poi(farm)
	var farm_tip := wm.poi_tooltip_text(farm)
	hover.position = wm.world_to_overlay(farm.position)
	wm._on_overlay_input(hover)
	_check(wm.poi_at_px(hover.position) == farm and farm_tip.begins_with("Brightfield Farmstead") and farm_tip.contains("Farmer Tobin") and farm_tip.contains("Wren")
		and wm.tooltip.visible and wm.tooltip_label.text == farm_tip, "hovering a hub shows its name and quest givers (over the area under it): %s" % farm_tip.replace("\n", " | "))
	var village_tip := wm.poi_tooltip_text(wm.map.get_poi(&"route1.village"))
	_check(village_tip.begins_with("Goldmeadow Village") and village_tip.contains("Elder Maren"), "the village tooltip lists its quest giver")
	_jump(player, Vector3(gate.position.x - 20.0, WorldTerrain.height_at(gate.position.x - 20.0, gate.position.y) + 0.5, gate.position.y))
	var mini := (get_tree().get_first_node_in_group(&"hud") as GameHUD).minimap
	mini._process(Minimap.DISCOVER_SECONDS + 0.1)
	_check(GameManager.is_poi_discovered(gate) and wm.poi_at_px(wm.world_to_overlay(gate.position)) == gate and wm.poi_tooltip_text(gate).contains("Warden Sol"),
		"walking near the east gate discovers it; it then shows as a marker with a tooltip")
	# The focused quest's objective ring.
	var q := _make_quest("wm_ring", &"test.x", [_objective(ObjectiveData.Type.KILL, {"species": &"voltlynx", "area_id": &"stormcrag", "count": 2})] as Array[ObjectiveData])
	qm.register(q)
	qm.accept(q.id)
	qm.set_focus(q.id)
	var ring := tracker.objective_ring()
	var storm := CreatureDB.get_area(&"stormcrag")
	_check(ring.size() == 2 and (ring[0] as Vector2) == storm.center and is_equal_approx(float(ring[1]), storm.radius), "the ring marks the focused quest's objective area")
	# Waypoint: right-click sets it, again clears it, outside the image and over a button nothing happens.
	var spot := wm.world_to_overlay(Vector2(200.0, 200.0))
	var click := func(at: Vector2) -> void:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_RIGHT
		ev.pressed = true
		ev.position = at
		ev.global_position = at
		get_viewport().push_input(ev, true)  # viewport coordinates (the headless window is tiny)
		var up := ev.duplicate() as InputEventMouseButton
		up.pressed = false
		get_viewport().push_input(up, true)
	click.call(wm.overlay.get_global_rect().position + spot)
	await _frames(1)
	var set_ok: bool = tracker.has_waypoint() and tracker.get_waypoint().distance_to(Vector2(200.0, 200.0)) < 2.0
	await _seconds(0.6)
	_check(set_ok and tracker.marker.get_target() == tracker._waypoint_point and tracker.marker.get_target_name() == "Waypoint", "right-click on the map sets a waypoint; the gold beam points there")
	click.call(wm.overlay.get_global_rect().position + spot + Vector2(4.0, 3.0))
	await _frames(1)
	_check(not tracker.has_waypoint(), "right-clicking the waypoint clears it")
	var outside := wm.overlay.get_global_rect().position + Vector2(-20.0, 40.0)
	click.call(outside)
	await _frames(1)
	var over_button := wm.close_button.get_global_rect().get_center()
	click.call(over_button)
	await _frames(1)
	_check(not tracker.has_waypoint() and wm.is_open and not wm.right_click(Vector2(-5.0, 10.0)), "right-clicks outside the map image or on the Close button are ignored")
	wm.right_click(spot)
	_check(tracker.has_waypoint(), "waypoint set again")
	wm.close()
	_check(not wm.is_open and not GameManager.is_input_locked, "Esc / Close leaves the map")
	var wp := tracker.get_waypoint()
	_jump(player, Vector3(wp.x + 3.0, WorldTerrain.height_at(wp.x + 3.0, wp.y) + 0.5, wp.y))
	await _seconds(0.7)
	_check(not tracker.has_waypoint() and tracker.marker.get_target() != tracker._waypoint_point, "arriving at the waypoint clears it; the beam goes back to the quest")
	var dp := main.get_node("DebugPanel") as DebugPanel
	dp._on_reset_map()
	var kept: Array[String] = GameManager.save_data.visited_zones.duplicate()
	_check(GameManager.save_data.discovered_pois.is_empty() and kept.all(func(z: String) -> bool: return Economy.first_visit_bonus(StringName(z)) > 0),
		"F1 Reset map discovery greys the map but keeps bonus areas found (no bonus pays twice)")
	dp._on_reveal_map()
	var places: int = 0
	for each_map: MapData in CreatureDB.get_maps():
		places += each_map.pois.filter(func(p: MapPoi) -> bool: return not p.always_known).size()
	_check(GameManager.save_data.visited_zones.size() == CreatureDB.get_areas().size() and GameManager.save_data.discovered_pois.size() == places,
		"F1 Reveal map finds every area and place, on every map (%d places)" % places)
	player.set_physics_process(true)
	main.queue_free()
	await _frames(2)


func _test_world_tutorial() -> void:
	Onboarding.enabled = true
	WorldCombat.enabled = true
	FxSettings.set_skip_summon_cinematics(true)
	GameManager.new_game()
	GameManager.save_game()
	var main: Node3D = await _spawn_main()
	var ob := main.get_node("Onboarding") as Onboarding
	var dbg := main.get_node("DebugPanel") as DebugPanel
	var player := main.get_node("Player") as PlayerController
	var wc := main.get_node("WorldCombat") as WorldCombat
	var merchant := main.get_node("Map/Town/Merchant") as Merchant
	await _frames(2)
	# Steps 0-2 are covered by the turn-based walkthrough; jump to "Head for Goldmeadow".
	dbg.skip_to_step(3)
	await _frames(2)
	var marked := ob.marker.get_target()
	WildMob.aggro_enabled = false  # a roaming mob could start the fight (and its one-time tip) before we watch for it
	player.teleport(marked.global_position + Vector3(2.0, 0.6, 1.0))
	await _seconds(0.3)
	_check(ob.get_step() == 4 and ob.tracker_text.text.contains("Tab"), "world tutorial: reaching Goldmeadow completes goal 4; goal 5 explains Tab, 1-6 and T")
	_check(is_equal_approx(WildMob.damage_mult, CombatConfig.TUTORIAL_MOB_DAMAGE), "mobs hit at x0.7 during the tutorial")

	# F1 "Force encounter" in Goldmeadow spawns a mob in front of the player (no battle screen).
	ob._card_queue.clear()
	ob.dismiss_card()
	var battle := main.get_node("BattleUI") as BattleUI
	var forced := dbg._on_force_nearest()
	await _frames(2)
	var mob: WildMob = null
	for node: Node in get_tree().get_nodes_in_group(&"hostile"):
		if (node as WildMob).get_instance() == forced:
			mob = node as WildMob
	_check(forced != null and mob != null and not battle.visible
		and WildMob._flat_dist(mob.global_position, player.global_position) < 7.0, "F1 force encounter spawns a mob 6 m ahead in Goldmeadow")

	# Tab to target, 1 to attack; the creature's hits and auto-attacks win the fight.
	for other: Node in get_tree().get_nodes_in_group(&"hostile"):
		if other != mob:
			(other.get_parent() as MobSpawner).release(other as WildMob)
	await _tab()
	_check(wc.target == mob, "Tab targets the forced mob")
	WildMob.aggro_enabled = true
	mob.unit.take_damage(mob.unit.max_hp * 0.8)
	await _tap_key(KEY_1)
	var limit: int = Time.get_ticks_msec() + 15000
	var world_tip_text: Array[bool] = [false]
	while mob.is_alive() and Time.get_ticks_msec() < limit:
		if ob.get_card_id() == "first_battle" and ob.card_text.text.contains("Tab targets"):
			world_tip_text[0] = true
		elif ob.get_card_id() != "":
			ob.dismiss_card()  # the goal-complete card first
		if wc.unit != null and wc.state == WorldCombat.State.POSSESSED:
			wc.avatar.global_position = mob.global_position + Vector3(0.0, 0.0, 1.5)
			wc.avatar.face_towards(mob.global_position)
			wc.use_ability(0)
		await _seconds(0.25)
	var waited: int = Time.get_ticks_msec() + 8000
	while not world_tip_text[0] and Time.get_ticks_msec() < waited:
		if ob.get_card_id() == "first_battle" and ob.card_text.text.contains("Tab targets"):
			world_tip_text[0] = true
		elif ob.get_card_id() != "":
			ob.dismiss_card()
		await _frames(2)
	ob.dismiss_card()
	_check(world_tip_text[0] and ob.shown_cards.count("first_battle") == 1 and GameManager.save_data.tips_seen.has("first_battle"),
		"the first world fight shows the world-combat first-battle tip, once")
	var left_end: float = (main.get_node("HUD") as GameHUD).tracker_slot.get_global_rect().end.y
	_check(left_end <= CombatHUD.PARTY_TOP, "the goal tracker ends above the party frames (%.0f of %.0f)" % [left_end, CombatHUD.PARTY_TOP])
	for i: int in 2:
		GameManager.emit_event(&"battle_started", {"world": true, "allies": 2})
	var team_wait: int = Time.get_ticks_msec() + 8000
	while not ob.shown_cards.has("first_party_battle") and Time.get_ticks_msec() < team_wait:
		if ob.get_card_id() != "first_party_battle":
			ob.dismiss_card()
		await _frames(2)
	_check(ob.shown_cards.count("first_party_battle") == 1 and ob.card_text.text.contains("Swap with Z/X/C"), "the first fight with 2+ creatures shows the team tip, once")
	ob.dismiss_card()
	_check(not mob.is_alive() and ob.get_step() == 5, "a world-combat win completes goal 5")
	await _seconds(0.3)

	# Step 5 -> DONE at the merchant, as in the turn-based walkthrough.
	var tokens_before: int = GameManager.get_tokens()
	wc.end_possession()
	merchant.interact(player)
	await _frames(2)
	_check(ob.get_step() == SaveData.TUTORIAL_DONE and GameManager.get_tokens() == tokens_before + Economy.TUTORIAL_REWARD,
		"the world tutorial reaches DONE and pays the reward")
	merchant.get_shop().close()
	await _frames(1)
	_check(is_equal_approx(WildMob.damage_mult, 1.0) or wc.process_mode == Node.PROCESS_MODE_DISABLED, "mob damage back to x1 after the tutorial")
	main.queue_free()
	await _frames(2)
	_check(GameManager._input_locks == 0, "no input lock left after the world tutorial")
	Onboarding.enabled = false
	WorldCombat.enabled = false
	FxSettings.set_skip_summon_cinematics(false)


## Route 1's village safe zone ends at this x (its gate).
func _route1_safe_edge() -> float:
	return CreatureDB.get_map(&"route1").safe_zones[0].w


# --- Map framework ----------------------------------------------------------------

## MapData describes a whole map; ids are unique across maps (unprefixed = Route 1, every other map prefixes its
## own); the shell holds the current map as its "Map" node; Route 1's safe zone and scatter rules are the old ones.
func _test_map_framework() -> void:
	var route1 := CreatureDB.get_map(&"route1")
	_check(route1 != null and route1.kind == MapData.Kind.ROUTE and route1.town_name == "Goldmeadow Village"
		and ResourceLoader.exists(route1.scene_path) and ResourceLoader.exists(route1.ground_scene)
		and FileAccess.file_exists(route1.terrain_dir.path_join("terrain.json")) and route1.safe_zones.size() == 1,
		"route1 MapData describes the map: kind, town, scene, terrain, ground scene and safe zone")
	# Ids: unique, and carrying their map.
	var bad: Array[String] = []
	var seen: Dictionary = {}
	var note := func(kind: String, id: StringName, map_id: StringName) -> void:
		var key := "%s:%s" % [kind, id]
		if seen.has(key):
			bad.append("duplicate " + key)
		seen[key] = true
		var s := String(id)
		var ok: bool = not s.contains(".") if map_id == &"route1" and kind in ["area", "camp"] else s.begins_with(String(map_id) + ".")
		if not ok:
			bad.append("%s %s (map %s)" % [kind, id, map_id])
	for quest: QuestData in CreatureDB.get_quests():
		note.call("quest", quest.id, quest.map_id)
	for npc: NpcData in CreatureDB.get_npcs():
		note.call("npc", npc.npc_id, CreatureDB.map_of(npc.npc_id))
	for area: AreaData in CreatureDB.get_areas():
		note.call("area", area.id, area.map_id)
		for camp: SpawnCamp in area.camps:
			note.call("camp", camp.id, area.map_id)
	for map: MapData in CreatureDB.get_maps():
		for poi: MapPoi in map.pois:
			note.call("poi", poi.id, map.id)
	_check(bad.is_empty() and seen.size() > 300, "quest, NPC, area, camp and POI ids are unique and carry their map (%d ids): %s" % [seen.size(), bad.slice(0, 4)])
	_check(CreatureDB.get_areas(&"route1").size() == CreatureDB.get_areas().filter(func(a: AreaData) -> bool: return a.map_id == &"route1").size()
		and CreatureDB.get_areas(&"nowhere").is_empty() and CreatureDB.get_npcs(&"route1").size() == 9
		and CreatureDB.map_of(&"larkhaven.reeve") == &"larkhaven" and CreatureDB.map_of(&"goldmeadow_grass") == &"route1",
		"CreatureDB filters areas and NPCs by map; an unprefixed id is Route 1's")
	# Route 1's safe zone is the old village rule (west of x = 24 and within 70 m of the fountain).
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var safe_diff: int = 0
	var scatter_diff: int = 0
	for i: int in 4000:
		var p := Vector3(rng.randf_range(-120.0, 120.0), 0.0, rng.randf_range(-120.0, 120.0))
		if route1.is_safe(p) != (p.x < 24.0 and Vector2(p.x, p.z).length() < 70.0):
			safe_diff += 1
		var q := Vector2(rng.randf_range(-520.0, 520.0), rng.randf_range(-120.0, 120.0))
		var old_clear: bool = absf(q.x) < 500.0 and absf(q.y) < 500.0 and q.length() > 75.0 \
			and not (q.x > 20.0 and q.x < 60.0 and absf(q.y) < 36.0) and not (q.x > 20.0 and absf(q.y) < 22.0)
		if route1.is_scatter_clear(q.x, q.y) != old_clear:
			scatter_diff += 1
	_check(safe_diff == 0 and scatter_diff == 0 and CombatConfig.is_safe(Vector3(0, 0, 10)) and not CombatConfig.is_safe(Vector3(30, 0, 0)),
		"Route 1's safe zone and scatter rules match the old hard-coded ones (%d and %d of 4000 points differ)" % [safe_diff, scatter_diff])
	# The shell: the map is its "Map" node, MapManager knows it, the spawner fills only its camps.
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _frames(3)
	var maps := main.get_node("MapManager") as MapManager
	var spawner := main.get_node("MobSpawner") as MobSpawner
	var player := main.get_node("Player") as PlayerController
	var camp_total: int = 0
	for area: AreaData in CreatureDB.get_areas(&"route1"):
		camp_total += area.camps.size()
	_check(maps.map_node != null and maps.map_node.name == "Map" and maps.map_node.map_id == &"route1" and MapManager.current() == route1
		and MapManager.current_id() == &"route1" and maps.map_node_at("Town/Merchant") != null,
		"the shell holds Route 1 as its Map node and MapManager.current() is Route 1")
	_check(spawner.camps.size() == camp_total and spawner.camps.all(func(c: MobSpawner.Camp) -> bool: return c.area.map_id == &"route1")
		and player.spawn_position.distance_to(maps.spawn_point()) < 0.01 and maps.spawn_point().distance_to(route1.spawn) < 0.01,
		"the spawner fills the current map's %d camps; the player spawns at its spawn point" % camp_total)
	main.queue_free()
	await _frames(2)
	_check(MapManager.current() == route1, "with no MapManager in the tree, Route 1 is the current map")


## The painted character look: AO baked at import, the detail textures, every character painted (trainer, NPCs,
## mobs, the companion), the CharacterLight, the A/B and outline toggles, hit flash and status tints, and the
## per-species size and HP-bar height.
func _test_painted_look() -> void:
	# Baked at import: every character and creature mesh has AO in COLOR.
	var unbaked: Array[String] = []
	var meshes_seen: int = 0
	for dir: String in ["res://assets/models/characters/", "res://assets/models/monsters/"]:
		for f: String in DirAccess.get_files_at(dir):
			if not f.ends_with(".gltf"):
				continue
			var scene := (load(dir + f) as PackedScene).instantiate()
			for node: Node in scene.find_children("*", "MeshInstance3D", true, false):
				var m := (node as MeshInstance3D).mesh as ArrayMesh
				meshes_seen += 1
				var arrays: Array = m.surface_get_arrays(0)
				var cols: Variant = arrays[Mesh.ARRAY_COLOR]
				if not m.get_meta(&"painted_ao", false) or not cols is PackedColorArray or (cols as PackedColorArray).is_empty():
					unbaked.append(f)
			scene.free()
	_check(unbaked.is_empty() and meshes_seen >= 21, "AO is baked at import into all %d character and creature meshes %s" % [meshes_seen, unbaked])
	var out: Array = []
	var code: int = OS.execute("python3", ["-B", ProjectSettings.globalize_path("res://tools/gen_painted_textures.py"), "--check"], out, true)
	_check(code == 0 and PaintedLook.PRESETS.all(func(p: StringName) -> bool: return PaintedLook.detail_texture(p, 256) != null and PaintedLook.detail_texture(p, 512) != null),
		"the painted detail textures (7 presets, 256 and 512 px) are up to date %s" % str(out).right(120))
	_check(PaintedLook.preset_for_material("Skin") == &"skin" and PaintedLook.preset_for_material("Armor_Dark") == &"metal"
		and PaintedLook.preset_for_material("Belt") == &"leather" and PaintedLook.preset_for_material("Shirt") == &"cloth",
		"humanoid materials map to painted presets by name")
	# Per-species size and HP-bar height, measured from the models.
	var size_bad: Array[String] = []
	for data: CreatureData in CreatureDB.get_all_creatures():
		var fitted := CreatureModel.instance_species(data, WildMob.FIT_SIZE)
		var h: float = CreatureModel.local_aabb(fitted).size.y * fitted.scale.x if fitted != null else 0.0
		if fitted != null:
			fitted.free()
		if data.model_scale < 0.8 or data.model_scale > 1.8 or data.plate_height < h + 0.12 or data.plate_height > h + 0.35 \
				or not PaintedLook.PRESETS.has(data.paint_preset):
			size_bad.append("%s (h %.2f, plate %.2f)" % [data.id, h, data.plate_height])
	_check(size_bad.is_empty(), "all 15 species have a model scale, a painted preset and an HP bar 0.12-0.35 m over their head %s" % [size_bad])
	_check(CreatureModel.instance_fitted(null, 1.0) == null and CreatureModel.instance_species(null, 1.0) == null,
		"no model: no instance (the capsule placeholder stays)")
	PaintedLook.apply(null)
	# In the world.
	_fresh_game(100)
	GameManager.set_tutorial_step(SaveData.TUTORIAL_DONE)
	WorldCombat.enabled = true
	var main: Node3D = await _spawn_main()
	await _frames(4)
	var player := main.get_node("Player") as PlayerController
	var spawner := main.get_node("MobSpawner") as MobSpawner
	var wc := main.get_node("WorldCombat") as WorldCombat
	var trainer_model := player.get_node("ModelPivot/ModelSlot").get_child(0) as Node3D
	var tracker := main.get_node("QuestManager/QuestTracker") as QuestTracker
	var maren_model := tracker.giver_node(&"route1.elder_maren").get_node("ModelSlot").get_child(0) as Node3D
	var mob: WildMob = spawner.mobs[0]
	spawner.set_physics_process(false)
	spawner.release(mob)
	var spot := Vector3(60.0, 0.0, -60.0)
	spot.y = WorldTerrain.height_at(spot.x, spot.z)
	mob.spawn(CreatureInstance.create(CreatureDB.get_creature(&"cinderfox"), 16), spot, 0.0, spot, 0.0)
	await _frames(2)
	var shader_of := func(model: Node3D) -> Shader:
		for node: Node in model.find_children("*", "MeshInstance3D", true, false):
			var mat := (node as MeshInstance3D).get_surface_override_material(0) as ShaderMaterial
			return mat.shader if mat != null else null
		return null
	var layered := func(model: Node3D) -> bool:
		return model.find_children("*", "MeshInstance3D", true, false).all(func(n: Node) -> bool: return ((n as MeshInstance3D).layers & PaintedLook.CHAR_LAYER) != 0)
	var light := player.get_node("CameraRig/CharacterLight") as DirectionalLight3D
	var painted_shaders: Array[Shader] = [PaintedLook.SHADER_1S, PaintedLook.SHADER_2S]  # the glTF's sidedness decides
	_check(PaintedLook.is_painted(trainer_model) and painted_shaders.has(shader_of.call(trainer_model)) and int(trainer_model.get_meta(&"painted_size")) == 512
		and PaintedLook.is_painted(maren_model) and painted_shaders.has(shader_of.call(maren_model))
		and PaintedLook.is_painted(mob.model()) and shader_of.call(mob.model()) == PaintedLook.SHADER_2S
		and wc.avatar != null and PaintedLook.is_painted(wc.avatar.model()),
		"the trainer (512 px detail), Elder Maren, a mob and the companion wear the painted look (%s %s %s / %s %s / %s %s / %s)" % [
			PaintedLook.is_painted(trainer_model), shader_of.call(trainer_model), trainer_model.get_meta(&"painted_size", 0),
			PaintedLook.is_painted(maren_model), shader_of.call(maren_model), PaintedLook.is_painted(mob.model()), shader_of.call(mob.model()),
			wc.avatar != null and PaintedLook.is_painted(wc.avatar.model())])
	_check(layered.call(trainer_model) and layered.call(mob.model()) and light != null and light.light_cull_mask == PaintedLook.CHAR_LAYER
		and not light.shadow_enabled and light.visible, "characters join the characters layer, which the shadowless CharacterLight lights alone")
	_check(is_equal_approx(mob.bar.position.y, mob.unit.inst.data.plate_height) and is_equal_approx(mob._nameplate.position.y, mob.unit.inst.data.plate_height)
		and mob.unit.inst.data.plate_height < 1.5, "a mob's HP bar and nameplate sit at its species' height (Cinderfox %.2f m, not 1.9)" % mob.bar.position.y)
	# A/B off and on.
	var mesh0 := trainer_model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	PaintedLook.set_enabled(false, get_tree())
	var off_ok: bool = not PaintedLook.is_painted(trainer_model) and not mesh0.get_surface_override_material(0) is ShaderMaterial and not light.visible \
		and not PaintedLook.is_painted(mob.model())
	PaintedLook.set_enabled(true, get_tree())
	_check(off_ok and PaintedLook.is_painted(trainer_model) and light.visible, "F1 Painted look off shows the stock materials (and hides the light); on again repaints")
	# Outlines.
	FxSettings.set_outlines(true)
	PaintedLook.refresh_all(get_tree())
	var with_outline: bool = (mesh0.get_surface_override_material(0) as ShaderMaterial).next_pass == PaintedLook.outline_material()
	FxSettings.set_outlines(false)
	PaintedLook.refresh_all(get_tree())
	_check(with_outline and (mesh0.get_surface_override_material(0) as ShaderMaterial).next_pass == null and not FxSettings.outlines(),
		"Settings > Outlines adds the outline pass and removes it again (off by default)")
	# Hit flash and status tint (instance uniforms on the mob's meshes).
	var mob_mesh := mob.model().find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	mob.take_hit(1.0, null)
	await _frames(1)
	var flash_now: float = float(mob_mesh.get_instance_shader_parameter(&"flash"))
	await _seconds(PaintedLook.FLASH_SECONDS + 0.15)
	var flash_after: float = float(mob_mesh.get_instance_shader_parameter(&"flash"))
	_check(flash_now > 0.4 and flash_after < 0.01, "a hit flashes the mob white and fades (%.2f, then %.2f)" % [flash_now, flash_after])
	mob.unit.guard.start(0.3, 5.0)
	var guard_tint := PaintedLook.status_color(mob.unit)
	PaintedLook.set_status_tint(mob.model(), guard_tint)
	var tinted: Color = mob_mesh.get_instance_shader_parameter(&"status_tint")
	mob.unit.guard.clear()
	mob.unit.burst.start(0.3, 5.0)
	var burst_tint := PaintedLook.status_color(mob.unit)
	mob.unit.burst.clear()
	_check(guard_tint == PaintedLook.TINT_GUARD and tinted == PaintedLook.TINT_GUARD and burst_tint == PaintedLook.TINT_BURST
		and PaintedLook.status_color(mob.unit).a == 0.0, "Guard and Burst tint the creature that carries them; none, no tint")
	# Skin: the trainer's from the manifest, each NPC's own (NpcData.skin_tone); never the glTF's near-black.
	var skin_of := func(model: Node3D) -> Color:
		for node: Node in model.find_children("*", "MeshInstance3D", true, false):
			var mi := node as MeshInstance3D
			for i: int in mi.mesh.get_surface_count():
				if mi.mesh.surface_get_material(i) != null and mi.mesh.surface_get_material(i).resource_name == "Skin":
					var sm := mi.get_surface_override_material(i) as ShaderMaterial
					return sm.get_shader_parameter(&"albedo_color") if sm != null else Color.BLACK
		return Color.BLACK
	var maren_npc: NpcData = load("res://resources/npcs/route1.elder_maren.tres")
	var tones: Dictionary = {}
	for npc_path: String in DirAccess.get_files_at("res://resources/npcs/"):
		if npc_path.ends_with(".tres"):
			tones[(load("res://resources/npcs/" + npc_path) as NpcData).skin_tone] = true
	var trainer_skin: Color = skin_of.call(trainer_model)
	var maren_skin: Color = skin_of.call(maren_model)
	_check(trainer_skin.get_luminance() > 0.4 and maren_skin.is_equal_approx(maren_npc.skin_tone) and maren_npc.skin_tone.a > 0.0
		and tones.size() >= 5, "the trainer and every NPC have a natural skin tone, varied (%d tones)" % tones.size())
	_check(PaintedLook.clean_kind("Face") == 3 and PaintedLook.clean_kind("Eyes_White") == 1 and PaintedLook.clean_kind("Eyes_Pupil") == 2
		and PaintedLook.clean_kind("Skin") == 0 and bool((mob_mesh.get_surface_override_material(0) as ShaderMaterial).get_shader_parameter(&"atlas_cells")),
		"eyes, noses, teeth and claws are kept clean (by atlas column on creatures, by material name on characters)")
	# A creature's nameplate is world-sized but limited on screen; the goal label too.
	var plate := mob._nameplate as NameplateLabel
	var near_share: float = plate.screen_limited(plate.base_pixel_size, 1.0, 40.0) * plate.font_size / (2.0 * tan(deg_to_rad(20.0)))
	var far_share: float = plate.screen_limited(plate.base_pixel_size, 60.0, 75.0) * plate.font_size / (2.0 * 60.0 * tan(deg_to_rad(37.5)))
	_check(plate != null and not plate.fixed_size and is_equal_approx(near_share, WildMob.NAMEPLATE_MAX_SCREEN)
		and is_equal_approx(far_share, WildMob.NAMEPLATE_MIN_SCREEN), "creature nameplates stay within %.3f-%.3f of the screen (%.3f up close, %.3f far)"
		% [WildMob.NAMEPLATE_MIN_SCREEN, WildMob.NAMEPLATE_MAX_SCREEN, near_share, far_share])
	_check(not wc.ring.rim_material().no_depth_test and not wc.ring.disc_material().no_depth_test,
		"the target ring is depth-tested: the creature hides its far side")
	spawner.release(mob)
	# The zone name follows a teleport at once (it used to keep the old area for WILDS_DELAY).
	var area_spot := Vector3.ZERO
	var wild_spot := Vector3.INF
	for area: AreaData in CreatureDB.get_areas(MapManager.current_id()):
		area_spot = Vector3(area.center.x, 0.0, area.center.y)
		break
	for gx: int in range(-20, 21):
		for gz: int in range(-20, 21):
			var p := Vector3(gx * 20.0, 0.0, gz * 20.0)
			if wild_spot == Vector3.INF and CreatureDB.area_at(p) == null and not CombatConfig.is_safe(p) \
					and MapManager.current().place_at(p).is_empty() and absf(p.x) < 400.0 and absf(p.z) < 400.0:
				wild_spot = p
	if area_spot != Vector3.ZERO and wild_spot != Vector3.INF:
		player.teleport(Vector3(area_spot.x, WorldTerrain.height_at(area_spot.x, area_spot.z) + 0.5, area_spot.z))
		await _frames(2)
		var in_area: String = main.call(&"get_current_area")
		player.teleport(Vector3(wild_spot.x, WorldTerrain.height_at(wild_spot.x, wild_spot.z) + 0.5, wild_spot.z))
		await _frames(2)
		var after: String = main.call(&"get_current_area")
		_check(in_area != "Wilds" and after == "Wilds", "the zone name updates right after a teleport (%s, then %s)" % [in_area, after])
	else:
		_check(false, "found an area and a wild spot for the zone-name check (%s, %s)" % [area_spot, wild_spot])
	main.queue_free()
	await _frames(2)
	WorldCombat.enabled = false


## Where the trainer stands survives a save: the map, the spot and facing (never a spot mid-fight), the load grace,
## old saves and New Game at Route 1's spawn; goals on another map point the beam at the gate towards it.
func _test_map_save() -> void:
	var lark := CreatureDB.get_map(&"larkhaven")
	WorldCombat.enabled = true  # the fight and the grace need open-world combat
	# Old saves: no position fields, so Route 1's spawn.
	GameManager.save_path = OLD_SAVE_FIXTURE
	GameManager.load_game()  # read only: the path goes back before anything saves
	GameManager.save_path = TEST_SAVE
	var old_fields: bool = not GameManager.save_data.has_map_position and GameManager.save_data.current_map == "route1"
	var main: Node3D = await _spawn_main()
	var player := main.get_node("Player") as PlayerController
	_check(old_fields and MapManager.current_id() == &"route1" and player.global_position.distance_to(MapManager.current().spawn) < 1.5
		and not WildMob.in_load_grace(), "an old save (pre_xp) loads into Route 1 at the spawn point, with no load grace")
	main.queue_free()
	await _frames(2)
	# Save and load inside Larkhaven.
	_fresh_game(100)
	GameManager.set_tutorial_step(SaveData.TUTORIAL_DONE)
	main = await _spawn_main()
	var maps := main.get_node("MapManager") as MapManager
	player = main.get_node("Player") as PlayerController
	maps.load_initial(&"larkhaven")
	await _frames(2)
	var wild := Vector3(120.0, 0.0, 120.0)
	wild.y = WorldTerrain.height_at(wild.x, wild.z) + 0.3
	player.teleport(wild)
	player.face(1.1)
	await _seconds(0.6)  # on the ground, tracked
	GameManager.save_game()
	var sd := GameManager.save_data
	_check(sd.current_map == "larkhaven" and sd.has_map_position and Vector2(sd.map_position.x - wild.x, sd.map_position.z - wild.z).length() < 0.5
		and absf(sd.map_yaw - 1.1) < 0.01 and not lark.is_safe(wild), "a save in Larkhaven's wilds writes the map, the spot and the facing")
	# A save mid-fight writes the last spot out of combat.
	var wc := main.get_node("WorldCombat") as WorldCombat
	var spawner := main.get_node("MobSpawner") as MobSpawner
	var far := wild + Vector3(12.0, 0.0, 0.0)
	far.y = WorldTerrain.height_at(far.x, far.z) + 0.3
	var mob := _place_mob(spawner, 0, &"cinderfox", 18, far + Vector3(2.0, 0.0, 0.0))
	wc._engage(mob)
	player.teleport(far)
	await _seconds(0.6)
	GameManager.save_game()
	var mid_fight: Vector3 = GameManager.save_data.map_position
	_check(wc.is_fighting() and Vector2(mid_fight.x - wild.x, mid_fight.z - wild.z).length() < 0.5,
		"a save during a fight writes the last spot out of combat (%.1f m from it; the trainer stands 12 m away)" % Vector2(mid_fight.x - wild.x, mid_fight.z - wild.z).length())
	main.queue_free()
	await _frames(3)
	# Boot from that save: Larkhaven, the spot, the facing, the grace.
	GameManager.load_game()
	GameManager.heal_all()  # the Lv 5 starter may have fainted in that fight; the avatar is the mobs' target
	main = await _spawn_main()
	maps = main.get_node("MapManager") as MapManager
	player = main.get_node("Player") as PlayerController
	spawner = main.get_node("MobSpawner") as MobSpawner
	var yaw: float = (player.get_node("CameraRig") as Node3D).rotation.y
	_check(MapManager.current_id() == &"larkhaven" and maps.map_node.map_id == &"larkhaven"
		and Vector2(player.global_position.x - wild.x, player.global_position.z - wild.z).length() < 0.5 and absf(yaw - 1.1) < 0.01,
		"loading boots into Larkhaven at the saved spot and facing (%s, yaw %.2f)" % [player.global_position, yaw])
	var near := player.global_position + Vector3(3.0, 0.0, 0.0)
	near.y = WorldTerrain.height_at(near.x, near.z) + 0.3
	mob = _place_mob(spawner, 0, &"cinderfox", 18, near)
	await _seconds(1.0)
	var calm: bool = WildMob.in_load_grace() and not mob.is_engaged()
	WildMob.grace_until_msec = 0  # the grace is over
	var aggro_wait: int = 0
	while aggro_wait < 120 and not mob.is_engaged():
		await get_tree().physics_frame
		aggro_wait += 1
	var av: CreatureAvatar = (main.get_node("WorldCombat") as WorldCombat).avatar
	_check(calm and mob.is_engaged() and CombatConfig.LOAD_GRACE == 3.0,
		"after a load a mob 3 m away doesn't aggro during the %.0f s grace, then does (calm %s, state %d; avatar %s, trainer visible %s)"
		% [CombatConfig.LOAD_GRACE, calm, mob.state, "none" if av == null else "creature %s visible %s" % [av.creature, av.visible], player.visible])
	# A goal on another map: the beam points at the gate, the text names the map.
	var quests := main.get_node("QuestManager") as QuestManager
	var tracker := main.get_node("QuestManager/QuestTracker") as QuestTracker
	var thin: QuestData = quests.get_quest(&"larkhaven.thinning_moor")
	var corvin_talk: ObjectiveData = quests.get_quest(&"larkhaven.mended_bridge").objectives[0]
	var here_text: String = QuestManager.objective_text(thin.objectives[0])
	main.queue_free()
	await _frames(3)
	_fresh_game(100)
	GameManager.set_tutorial_step(SaveData.TUTORIAL_DONE)
	main = await _spawn_main()
	quests = main.get_node("QuestManager") as QuestManager
	tracker = main.get_node("QuestManager/QuestTracker") as QuestTracker
	maps = main.get_node("MapManager") as MapManager
	GameManager.save_data.completed_quests.append("route1.road_east")
	GameManager.save_data.quests[String(thin.id)] = {"progress": [0], "tracked": true}
	quests.set_focus(thin.id)
	tracker._retarget = 0.0
	await _frames(3)
	var goal := tracker.beam_goal()
	var east: Gate = maps.gate_toward(&"larkhaven")
	var ring := tracker.objective_ring()
	_check(east != null and east.data.target_map == &"larkhaven" and goal[0] == east and String(goal[1]) == "East Gate → Larkhaven"
		and tracker.marker.get_target() == east and not ring.is_empty() and (ring[0] as Vector2).distance_to(MapMath.flat(east.global_position)) < 0.1,
		"on Route 1 a Larkhaven goal points the beam (and the map ring) at the east gate: %s" % str(goal[1]))
	var away_text: String = QuestManager.objective_text(thin.objectives[0])
	_check(away_text == here_text + " (Larkhaven)" and QuestManager.objective_text(corvin_talk) == "Talk to Reeve Corvin (Larkhaven)"
		and not here_text.contains("("), "a goal on another map names it: \"%s\" (in Larkhaven: \"%s\")" % [away_text, here_text])
	# New Game while in Larkhaven: the next boot is Route 1's spawn.
	maps.load_initial(&"larkhaven")
	await _frames(2)
	var mid_town := Vector3(0.0, 1.0, 0.0)
	player = main.get_node("Player") as PlayerController
	player.teleport(mid_town)
	await _seconds(0.5)
	GameManager.delete_save_and_restart()
	GameManager.save_game()
	var after_new: bool = not GameManager.save_data.has_map_position
	main.queue_free()
	await _frames(3)
	GameManager.load_game()
	main = await _spawn_main()
	player = main.get_node("Player") as PlayerController
	_check(after_new and MapManager.current_id() == &"route1" and player.global_position.distance_to(MapManager.current().spawn) < 1.5,
		"New Game in Larkhaven boots into Route 1 at its spawn")
	main.queue_free()
	await _frames(2)
	_check(GameManager._input_locks == 0, "no input lock left after the map save tests")
	WorldCombat.enabled = false


## Gates: the data, the refusals (locked, in combat, closed), "Travel to X?" with Stay and Travel, a round trip
## Route 1 -> Larkhaven -> Route 1 with no engine warnings and nothing left pointing at the freed map, camp timers
## kept, a whiteout in Larkhaven, and no leaks over 10 round trips.
func _test_gates() -> void:
	var route1 := CreatureDB.get_map(&"route1")
	var lark := CreatureDB.get_map(&"larkhaven")
	var east := route1.get_gate(&"route1.east_gate")
	var west := lark.get_gate(&"larkhaven.west_gate") if lark != null else null
	var closed := lark.get_gate(&"larkhaven.east_gate") if lark != null else null
	_check(east != null and west != null and east.target_map == &"larkhaven" and east.target_gate == west.id
		and west.target_map == &"route1" and west.target_gate == east.id and east.unlock_quest == &"route1.road_east"
		and closed != null and closed.is_closed() and ResourceLoader.exists(lark.scene_path),
		"Route 1's east gate and Larkhaven's west gate lead to each other; the east gate waits for The Road East; Larkhaven's east gate is closed")
	if east == null or west == null:
		return
	_check(route1.title_with_band() == "Route 1, Lv 3–18" and lark.title_with_band() == "Larkhaven, Lv 18–20",
		"a map's title carries its level band (%s / %s)" % [route1.title_with_band(), lark.title_with_band()])
	_fresh_game(100)
	GameManager.set_tutorial_step(SaveData.TUTORIAL_DONE)
	MapManager.gates_forced_open = false
	WorldCombat.enabled = true  # the fight by the gate
	var main: Node3D = await _spawn_main()
	var maps := main.get_node("MapManager") as MapManager
	maps.fade_seconds = 0.02
	var player := main.get_node("Player") as PlayerController
	var wc := main.get_node("WorldCombat") as WorldCombat
	var spawner := main.get_node("MobSpawner") as MobSpawner
	var hud := main.get_node("HUD") as GameHUD
	var toasts: Array[String] = []
	var on_toast := func(text: String) -> void: toasts.append(text)
	GameManager.toast_requested.connect(on_toast)
	var log := WarningLog.new()
	OS.add_logger(log)
	var gate_node := main.get_node("Map/Gates/Gate_east_gate") as Gate
	var walk_in := func(g: Gate) -> void:
		var out: Vector3 = g.global_position + g.global_transform.basis.z * (g.data.radius + 4.0)  # down the road
		player.teleport(Vector3(out.x, WorldTerrain.height_at(out.x, out.z) + 0.5, out.z))
		for i: int in 6:
			await get_tree().physics_frame
		player.teleport(g.global_position + Vector3.UP * 0.5)
		for i: int in 6:
			await get_tree().physics_frame
	# Locked: a toast naming the quest, and a step back out of the trigger.
	_check(gate_node != null and gate_node.data == east and gate_node.get_node("Barrier").visible, "the east gate stands in Route 1 with its barrier up")
	await walk_in.call(gate_node)
	_check(toasts.has("The way opens after \"The Road East\"") and not maps.get_confirm().is_open
		and player.global_position.distance_to(gate_node.global_position) > east.radius and player.global_position.x < gate_node.global_position.x - east.radius,
		"locked: \"The way opens after The Road East\", and the trainer steps back out (toasts: %s)" % [toasts])
	# Open (quest done), but in combat.
	GameManager.save_data.completed_quests.append("route1.road_east")
	GameManager.emit_event(&"quest_turned_in", {"quest_id": &"route1.road_east"})
	wc.in_combat = true
	toasts.clear()
	await walk_in.call(gate_node)
	wc.in_combat = false
	_check(toasts.has("Can't leave while in combat") and not maps.get_confirm().is_open and not gate_node.get_node("Barrier").visible,
		"in combat: \"Can't leave while in combat\"; the barrier is down once the quest is done")
	# A real fight by the gate: steering the creature into the gate is refused too (playtest: no dialog, no toast).
	var near: Vector3 = gate_node.global_position + gate_node.global_transform.basis.z * 9.0
	player.teleport(Vector3(near.x, WorldTerrain.height_at(near.x, near.z) + 0.5, near.z))
	for i: int in 6:
		await get_tree().physics_frame
	var foe := spawner.spawn_at(player.global_position + gate_node.global_transform.basis.z * 4.0)
	var steered := wc.avatar
	steered.snap_to_trainer()
	wc.set_target(foe)
	var possessed: bool = wc.begin_possession()
	foe.pull(steered)
	toasts.clear()
	steered.global_position = gate_node.global_position + Vector3.UP * 0.5
	for i: int in 6:
		await get_tree().physics_frame
	_check(possessed and toasts.has("Can't leave while in combat") and not maps.get_confirm().is_open and MapManager.current_id() == &"route1"
		and steered.global_position.distance_to(gate_node.global_position) > east.radius,
		"steering your creature into the gate mid-fight: \"Can't leave while in combat\", and it steps back out (toasts: %s)" % [toasts])
	wc.end_possession()
	spawner.release(foe)
	wc.in_combat = false
	steered.snap_to_trainer()
	await _frames(2)
	# Stay: nothing changes.
	await walk_in.call(gate_node)
	var confirm := maps.get_confirm()
	_check(confirm.is_open and confirm.title_label.text == "Travel to Larkhaven, Lv 18–20?", "the gate asks \"%s\" (with the level band)" % confirm.title_label.text)
	confirm.stay_button.pressed.emit()
	await _frames(2)
	_check(MapManager.current_id() == &"route1" and not confirm.is_open and not GameManager.is_input_locked
		and player.global_position.distance_to(gate_node.global_position) > east.radius, "Stay keeps Route 1 and steps back")
	# Travel with a live beam target and an interact prompt showing.
	var tracker := main.get_node("QuestManager/QuestTracker") as QuestTracker
	var maren := tracker.giver_node(&"route1.elder_maren")
	player.teleport(maren.global_position + Vector3(0.0, 0.5, 1.2))
	for i: int in 30:
		await get_tree().physics_frame
	tracker._retarget = 0.0
	await _frames(2)
	var had_prompt: bool = player.interaction_target() != null
	var had_beam: bool = tracker.marker.get_target() == maren
	var old_map: Node = maps.map_node
	var timer_camp: SpawnCamp = CreatureDB.get_area(&"goldmeadow_grass").camps[0]
	spawner.set_ready_time(timer_camp.id, 0, spawner.clock + 500.0)  # as if just cleared, with a long respawn
	var cleared_at: float = spawner.ready_times(timer_camp.id)[0]
	maps.travel(east)
	await maps.travelled
	await _frames(2)
	var arrive_ok: bool = Vector2(player.global_position.x - west.arrival_position.x, player.global_position.z - west.arrival_position.z).length() < 0.5
	var cam_yaw: float = (player.get_node("CameraRig") as Node3D).rotation.y
	_check(had_prompt and had_beam, "before travelling: Elder Maren's prompt shows and the beam points at her")
	_check(MapManager.current_id() == &"larkhaven" and maps.map_node.map_id == &"larkhaven" and maps.map_node.name == "Map"
		and arrive_ok and absf(angle_difference(cam_yaw, west.arrival_yaw)) < 0.01 and not GameManager.is_input_locked,
		"Travel: Larkhaven is the Map, the trainer stands at its west gate's arrival point facing away from it")
	_check(not is_instance_valid(old_map) and player.interaction_target() == null and hud._prompt_label.text.is_empty()
		and tracker.marker.get_target() == null and wc.target == null
		and spawner.camps.all(func(c: MobSpawner.Camp) -> bool: return c.area.map_id == &"larkhaven")
		and hud.minimap.map == lark and (main.get_node("WorldMap") as WorldMap).map == lark,
		"after travel nothing points at the freed map: prompt cleared, beam target gone, no combat target, spawner, minimap and world map on Larkhaven")
	_check(wc.avatar == null or wc.avatar.global_position.distance_to(player.global_position) < 6.0, "the creature arrives beside the trainer")
	# Larkhaven's content: its camps (Lv 18-20), its three givers, and the new-region tip on the first arrival.
	var lark_camps: int = 0
	for area: AreaData in CreatureDB.get_areas(&"larkhaven"):
		lark_camps += area.camps.size()
	var lark_givers: Array[StringName] = []
	for g: Node in get_tree().get_nodes_in_group(&"quest_giver"):
		lark_givers.append((g as QuestGiver).get_npc_id())
	lark_givers.sort()
	_check(spawner.camps.size() == lark_camps and lark_camps >= 15 and lark.level_band() == "Lv 18–20"
		and lark_givers == [&"larkhaven.gatewarden_ilse", &"larkhaven.reeve_corvin", &"larkhaven.scout_tamsin"]
		and CreatureDB.get_npc(&"larkhaven.gatewarden_ilse").position.x < -200.0 and CreatureDB.get_npc(&"larkhaven.scout_tamsin").position.x > 200.0
		and absf(CreatureDB.get_npc(&"larkhaven.reeve_corvin").position.x) < 15.0,
		"Larkhaven has %d camps (Lv 18–20) and three givers: Ilse at the west gate, Corvin on the square, Tamsin at the east gate" % lark_camps)
	var ob := main.get_node("Onboarding") as Onboarding
	# (Onboarding doesn't listen in the smoke test: its handler is called here; MapManager's event is checked below.)
	var tip_up := func() -> bool:  # shown, or queued behind a card already on screen
		return GameManager.save_data.tips_seen.has("new_map") or ob._card_id == "new_map" \
			or ob._card_queue.any(func(c: Dictionary) -> bool: return String(c["id"]) == "new_map")
	ob._on_tip_event(&"map_entered", {"map": "route1"})
	var not_for_route1: bool = not tip_up.call()
	ob._on_tip_event(&"map_entered", {"map": "larkhaven"})
	_check(not_for_route1 and tip_up.call() and ob.tip_text("new_map")[1] == "Each region has its own map: press M to see Larkhaven.",
		"arriving in Larkhaven (not Route 1) shows the new-region tip: %s" % ob.tip_text("new_map")[1])
	# Larkhaven's closed east gate; a whiteout stays in Larkhaven.
	toasts.clear()
	await walk_in.call(main.get_node("Map/Gates/Gate_east_gate") as Gate)
	_check(toasts.has("Road closed, coming soon") and not maps.get_confirm().is_open, "Larkhaven's east gate: \"Road closed, coming soon\"")
	var dp := main.get_node("DebugPanel") as DebugPanel
	var forced := dp._on_force_nearest()
	var forced_ok: bool = forced != null and forced.level >= 18 and forced.level <= 20
	var scrub := CreatureDB.get_area(&"larkhaven.east_scrub")
	forced_ok = forced_ok and scrub != null and scrub.camps.any(func(c: SpawnCamp) -> bool:
		return c.species.any(func(d: CreatureData) -> bool: return d.id == forced.data.id))
	if forced != null:
		for mob: WildMob in spawner.mobs:
			if mob.is_alive():
				spawner.release(mob)
	_check(forced_ok, "F1 Force encounter in Larkhaven: a mob of the nearest camp (East Scrub), Lv 18-20")
	dp._on_knock_out()
	for i: int in 10:
		await get_tree().physics_frame
	_check(MapManager.current_id() == &"larkhaven" and player.global_position.distance_to(maps.spawn_point()) < 1.5
		and maps.spawn_point().distance_to(lark.spawn) < 0.01, "F1 Knock out in Larkhaven respawns at Larkhaven's spawn point (%s, spawn %s)" % [player.global_position, maps.spawn_point()])
	# Larkhaven's town: real ground (the town flat, the outskirts not), the inn's healer, the shrine and the merchant.
	var healer := get_tree().get_first_node_in_group(&"healer") as Healer
	var lead_inst := GameManager.get_active()
	lead_inst.current_hp = 1
	toasts.clear()
	if healer != null:
		healer.interact(player)
	_check(healer != null and lead_inst.current_hp == lead_inst.get_max_hp() and toasts.size() == 1 and toasts[0].begins_with("Innkeeper Mabry:")
		and not get_tree().get_nodes_in_group(&"quest_giver").has(healer),
		"Larkhaven's inn: Innkeeper Mabry heals the team on [E] (and is no quest giver)")
	# The revised town: the square level, the inn up on its terrace with a solid ceiling, the trainer's name hidden
	# inside it, and every nameplate's size on screen clamped.
	_check(absf(WorldTerrain.height_at(0.0, -6.0)) < 0.02 and absf(WorldTerrain.height_at(0.0, -20.0) - 0.8) < 0.05
		and main.get_node_or_null("Map/Town/Inn/Ceiling") is StaticBody3D and main.get_node_or_null("Map/Town/Inn/Room") is IndoorArea
		and main.get_node_or_null("Map/Terrain/TownPlaza") != null and main.get_node_or_null("Map/Town/Curb/Stone0") != null,
		"Larkhaven's square is level and paved, the inn stands 0.8 m up on its terrace with a solid ceiling and a room")
	player.teleport(Vector3(1.5, 1.4, -21.0))
	for i: int in 12:
		await get_tree().physics_frame
	var hidden_inside: bool = not player.nameplate.visible
	player.teleport(Vector3(0.0, 0.5, -6.0))
	for i: int in 12:
		await get_tree().physics_frame
	var keeper_label := healer.get_node_or_null("NameLabel") as NameplateLabel if healer != null else null
	_check(hidden_inside and player.nameplate.visible and player.nameplate is NameplateLabel and keeper_label != null
		and is_equal_approx(keeper_label.clamp_factor(2.0), 2.0 / keeper_label.near_distance) and is_equal_approx(keeper_label.clamp_factor(15.0), 1.0)
		and keeper_label.clamp_factor(60.0) > 1.9 and keeper_label.render_priority > player.nameplate.render_priority,
		"the trainer's nameplate hides inside the inn and shows on the square; nameplates keep a clamped size on screen and NPC names draw over the trainer's")
	_check(absf(WorldTerrain.height_at(0.0, 0.0)) < 0.05 and absf(WorldTerrain.height_at(-150.0, 120.0)) > 2.0
		and main.get_node_or_null("Map/Town/GachaShrine") != null and main.get_node_or_null("Map/Town/Merchant") != null,
		"Larkhaven has its own ground (flat town, hills at %.1f m) with the shrine and the merchant in the square" % WorldTerrain.height_at(-150.0, 120.0))
	var lark_t3d: Array[Node] = main.get_node("Map/Terrain/WorldTerrain").find_children("*", "Terrain3D", true, false)
	_check(lark.terrain_collision_radius > CombatConfig.CAMP_SLEEP_RADIUS and lark_t3d.size() == 1
		and int(lark_t3d[0].get(&"collision_mode")) == 1 and int(lark_t3d[0].get(&"collision_radius")) == lark.terrain_collision_radius,
		"Larkhaven's terrain collision follows the camera out past the camps' wake radius (%d m > %d m)" % [lark.terrain_collision_radius, CombatConfig.CAMP_SLEEP_RADIUS])
	# Back through the west gate, with the confirm.
	await walk_in.call(main.get_node("Map/Gates/Gate_west_gate") as Gate)
	_check(maps.get_confirm().is_open and maps.get_confirm().title_label.text == "Travel to Route 1, Lv 3–18?", "the west gate asks \"%s\"" % maps.get_confirm().title_label.text)
	var entered: Array[String] = []
	var on_event := func(id: StringName, data: Dictionary) -> void:
		if id == &"map_entered":
			entered.append(String(data.get("map", "")))
	GameManager.game_event.connect(on_event)
	maps.get_confirm().travel_button.pressed.emit()
	await get_tree().process_frame
	_check(maps.is_travelling and maps.card_text() == "Travelling to Route 1…\nLv 3–18",
		"travelling shows the card \"%s\" during the fade" % maps.card_text().replace("\n", " / "))
	await maps.travelled
	await _frames(2)
	arrive_ok = Vector2(player.global_position.x - east.arrival_position.x, player.global_position.z - east.arrival_position.z).length() < 0.5
	GameManager.game_event.disconnect(on_event)
	_check(entered == ["route1"], "a finished travel sends map_entered with the new map (%s)" % str(entered))
	_check(MapManager.current_id() == &"route1" and arrive_ok and absf(spawner.ready_times(timer_camp.id)[0] - cleared_at) < 0.01,
		"back on Route 1 at the east gate's arrival point; a cleared camp's respawn timer survived the round trip")
	# By the gate: Eastwatch Post on the banner; back in the village it isn't.
	await _frames(2)
	_check((main as Node).call(&"get_current_area") == "Eastwatch Post" and route1.place_at(Vector3(484.0, 0.0, 8.0)) == "Eastwatch Post"
		and route1.place_at(Vector3.ZERO).is_empty(), "by the open east gate the banner reads Eastwatch Post")
	_check(not maps.has_method(&"is_prefetched") and maps.get_child_count() >= 2, "no prefetch: the next map loads only on Travel")
	var r1_t3d: Array[Node] = main.get_node("Map/Terrain/WorldTerrain").find_children("*", "Terrain3D", true, false)
	_check(route1.terrain_collision_radius == 0 and r1_t3d.size() == 1 and int(r1_t3d[0].get(&"collision_mode")) == 3
		and MapData.new().terrain_collision_radius > CombatConfig.CAMP_SLEEP_RADIUS,
		"Route 1 keeps whole-map terrain collision; a new map defaults to collision around the camera")
	_check(main.get_node_or_null("Map/Town/Tavern/Ceiling") is StaticBody3D and main.get_node_or_null("Map/Town/Tavern/Room") is IndoorArea,
		"the Gilded Goblin has a solid ceiling (the camera stays in the room) and a room that hides the trainer's name")
	MobSpawner.respawn_scale = 10.0
	var slow_camp: MobSpawner.Camp = spawner.camps[0]
	var slow_ok: bool = false
	var slow_mob := spawner.spawn_at(player.global_position + Vector3(4.0, 0.0, 0.0))
	if slow_mob != null:
		var place: int = 0
		if slow_camp.mobs[place] != null:
			spawner.release(slow_camp.mobs[place])
		slow_camp.mobs[place] = slow_mob  # as if it were this camp's
		spawner.release(slow_mob)
		slow_ok = absf(slow_camp.ready_at[place] - spawner.clock - slow_camp.data.respawn_delay * 10.0) < 0.1
	MobSpawner.respawn_scale = 1.0
	_check(slow_ok, "F1 Slow camp respawns makes a cleared place wait 10 times longer")
	dp.open()
	await _frames(3)
	var view_h: float = get_viewport().get_visible_rect().size.y
	_check(dp._scroll.custom_minimum_size.y <= maxf(240.0, view_h - DebugPanel.CHROME_HEIGHT) + 0.5 and dp._scroll.custom_minimum_size.y > 100.0,
		"the F1 panel's columns scroll inside the screen (%d of %d px)" % [dp._scroll.custom_minimum_size.y, view_h])
	dp.close()
	OS.remove_logger(log)
	_check(log.count() == 0, "a gate round trip prints no engine warnings (%d): %s" % [log.count(), log.lines[0] if log.count() > 0 else ""])
	# Leaks: 10 more round trips leave the node and orphan counts where one round trip left them.
	MapManager.gates_forced_open = true
	maps.travel(east)
	await maps.travelled
	maps.travel(west)
	await maps.travelled
	await _frames(3)
	var nodes0: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var orphans0: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var worst: int = 0
	for i: int in 10:
		maps.travel(east)
		await maps.travelled
		maps.travel(west)
		await maps.travelled
		worst = maxi(worst, maps.last_report["ms"])
	await _frames(3)
	var nodes1: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var orphans1: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_check(nodes1 == nodes0 and orphans1 <= orphans0, "10 round trips leak no nodes (nodes %d -> %d, orphans %d -> %d)" % [nodes0, nodes1, orphans0, orphans1])
	if DisplayServer.get_name() != "headless":
		_check(worst <= 3000, "travel takes at most 3.0 s on the desktop (worst %d ms; target %d)" % [worst, MapManager.TARGET_MS])
	MapManager.gates_forced_open = false
	WorldCombat.enabled = false
	GameManager.toast_requested.disconnect(on_toast)
	main.queue_free()
	await _frames(2)
