extends Node
## Headless smoke test. Drives data, slots, gacha, battles, save/load and every menu.
## Run:  godot --headless res://tests/smoke_test.tscn
## Exits 0 when every check passes, 1 otherwise. Never touches the real save file.

const TEST_SAVE: String = "user://smoke_test_save.tres"

var _failures: int = 0
var _checks: int = 0
## Contents of the player's real save when the test started ("" = none), to prove it is untouched.
var _real_save_before: String = ""


func _ready() -> void:
	_real_save_before = _read_real_save()
	GameManager.save_path = TEST_SAVE
	GameManager.new_game()
	_run.call_deferred()


func _run() -> void:
	seed(12345)
	_test_data()
	_test_slots()
	_test_gacha()
	_test_battles()
	_test_save_load()
	await _test_models()
	await _test_scene_ui()
	_cleanup()
	print("\n%d checks, %d failed" % [_checks, _failures])
	print("SMOKE TEST %s" % ("PASSED" if _failures == 0 else "FAILED"))
	get_tree().quit(0 if _failures == 0 else 1)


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
	_check(move_count == 17, "17 move files (got %d)" % move_count)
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
	var s2 := BattleState.new(GameManager.get_party(), CreatureInstance.create(CreatureDB.get_creature(&"leafkit"), 3))
	_check(s2.player_throw_orb().size() == 1 and s2.phase == BattleState.Phase.PLAYER_INPUT,
		"orb with no tokens is refused without using the turn")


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
	var slot_ui := main.get_node("Town/Tavern/SlotMachine0/SlotMachineUI") as SlotMachineUI
	slot_ui.open()
	_check(not rig.is_mouse_look() and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "opening a menu frees the mouse")
	slot_ui.close()
	rig._unhandled_input(click)
	_check(rig.is_mouse_look(), "click after closing a menu locks again")
	rig.set_mouse_look(false)

	# Slots: every bet, one spin each.
	var slot := main.get_node("Town/Tavern/SlotMachine0/SlotMachineUI") as SlotMachineUI
	slot.open()
	_check(slot.is_open and GameManager.is_input_locked, "slot UI opens and locks input")
	for i: int in SlotMachineUI.BETS.size():
		var tokens_before: int = GameManager.get_tokens()
		slot._on_spin_pressed()
		slot.close()  # must be ignored mid-spin
		_check(slot.is_open, "slot UI can't close mid-spin (bet %d)" % SlotMachineUI.BETS[i])
		await _seconds(2.0)
		_check(not slot._spinning, "spin finished (bet %d)" % SlotMachineUI.BETS[i])
		slot._change_bet(1)
	slot.close()
	_check(not slot.is_open and not GameManager.is_input_locked, "slot UI closes and unlocks")

	# Gacha.
	var gacha := main.get_node("Town/GachaShrine/GachaUI") as GachaUI
	gacha.open()
	var roster_before: int = GameManager.save_data.total_pulls
	gacha._on_pull(1)
	await _seconds(0.5)
	gacha._on_pull(10)
	await _seconds(3.0)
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
			var ground: float = slot.global_position.y if id == "player" else 0.0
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
		var fitted: Vector3 = view._local_aabb(view._model).size * view._model.scale.x
		var tallest: float = maxf(fitted.y, maxf(fitted.x, fitted.z))
		if not view.has_model() or absf(box.position.y) > 0.02 or tallest > CreatureView.FIT_SIZE + 0.02 or tallest < 1.0:
			bad.append("%s(bottom %.2f, size %.2f)" % [data.id, box.position.y, tallest])
	_check(bad.is_empty(), "every creature model fits the battle stage %s" % str(bad))
	view.queue_free()
	main.queue_free()
	await _frames(2)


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
	_check(_read_real_save() == _real_save_before, "real savegame.tres untouched")


func _read_real_save() -> String:
	if not FileAccess.file_exists(SaveData.SAVE_PATH):
		return ""
	return FileAccess.get_file_as_string(SaveData.SAVE_PATH)
