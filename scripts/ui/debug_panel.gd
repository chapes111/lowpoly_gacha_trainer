class_name DebugPanel
extends ModalUI
## Dev/test panel. Toggle with F1 or the ` (backtick) key while exploring.
## Lets you skip the grind: tokens, pity, healing, forced battles, grant any creature.

const TOKEN_GRANT: int = 100
const SPAWN_TABLE_ROLLS: int = 50
## The F1 test pack: three mobs that attack together, at TEST_RANK's HP and damage.
const TEST_PACK: Array[StringName] = [&"cinderfox", &"voltlynx", &"cinderfox"]
const TEST_PACK_LEVEL: int = 20
const TEST_PACK_DISTANCE: float = 14.0

var _picker: OptionButton
var _creatures: Array[CreatureData] = []
var _status: Label
var _level_spin: SpinBox
var _volume_sliders: Dictionary = {}
var _mute_check: CheckBox
var _fx_check: CheckBox
var _paint_check: CheckBox
var _skip_cine_check: CheckBox
var _step_spin: SpinBox
var _tp_row: GridContainer
var _gates_check: CheckBox
var _map_picker: OptionButton
var _slow_check: CheckBox
## Switches a dungeon's light between dim and bright (MapLight).
var light_button: Button
var _scroll: ScrollContainer
var _test_mobs: Array[WildMob] = []
## Height left for the title, the status line, the bottom buttons and the panel's margins.
const CHROME_HEIGHT: float = 290.0


func _build_ui() -> void:
	var dim := UIKit.make_dim_overlay()
	add_child(dim)
	var center := UIKit.make_center_container()
	dim.add_child(center)
	var panel := UIKit.make_panel(Color(0.08, 0.1, 0.14, 0.98))
	center.add_child(panel)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	root.custom_minimum_size = Vector2(860.0, 0.0)
	panel.add_child(root)

	root.add_child(UIKit.make_label("DEBUG PANEL", 24, Color(0.5, 0.9, 1.0), true))
	_status = UIKit.make_label("", 14, Color(0.8, 0.8, 0.85), true)
	root.add_child(_status)
	# Two columns in a scroll box; the title and the Save / Wipe / Close row stay put (fits 720p and 1080p).
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(_scroll)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(cols)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 8)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(left)
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(right)

	_add_button(left, "+%d tokens" % TOKEN_GRANT, _on_add_tokens)
	_add_button(left, "Set pity to 49 (next pull = Legendary)", _on_pity_49)
	_add_button(left, "Reset pity to 0", _on_pity_0)
	_add_button(left, "Heal whole roster", _on_heal)
	_add_button(left, "Start random wild battle (Lv5)", _on_wild_battle)

	var grant_row := HBoxContainer.new()
	grant_row.add_theme_constant_override("separation", 8)
	left.add_child(grant_row)
	_picker = OptionButton.new()
	_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_picker.focus_mode = Control.FOCUS_NONE
	grant_row.add_child(_picker)
	var grant := UIKit.make_button("Grant", Vector2(90.0, 40.0))
	grant.pressed.connect(_on_grant)
	grant_row.add_child(grant)

	_add_button(left, "Grant 8 random creatures (new species)", _on_grant_eight)

	# Party test (dungeon stage 1): nothing is saved until End test.
	left.add_child(UIKit.make_label("Party test (no saving until End test)", 16))
	var party_row := HBoxContainer.new()
	party_row.add_theme_constant_override("separation", 8)
	left.add_child(party_row)
	for spec: Array in [["Test trio (Lv 20)", _on_test_trio], ["Test pack (x2)", _on_test_pack], ["End test", _on_end_test]]:
		var pb := UIKit.make_button(String(spec[0]), Vector2(0.0, 40.0))
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pb.add_theme_font_size_override("font_size", 14)
		pb.pressed.connect(spec[1] as Callable)
		party_row.add_child(pb)

	# Maps: open every locked gate (session only), travel straight to a map.
	left.add_child(UIKit.make_label("Maps", 16))
	var maps_row := HBoxContainer.new()
	maps_row.add_theme_constant_override("separation", 8)
	left.add_child(maps_row)
	_gates_check = CheckBox.new()
	_gates_check.text = "Open all gates"
	_gates_check.focus_mode = Control.FOCUS_NONE
	_gates_check.toggled.connect(_on_gates_toggled)
	maps_row.add_child(_gates_check)
	_map_picker = OptionButton.new()
	_map_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map_picker.focus_mode = Control.FOCUS_NONE
	for map: MapData in CreatureDB.get_maps():
		_map_picker.add_item(map.display_name)
		_map_picker.set_item_metadata(_map_picker.item_count - 1, map.id)
	maps_row.add_child(_map_picker)
	var go := UIKit.make_button("Travel", Vector2(90.0, 40.0))
	go.pressed.connect(_on_travel_pressed)
	maps_row.add_child(go)
	light_button = UIKit.make_button("", Vector2(0.0, 40.0))
	light_button.focus_mode = Control.FOCUS_NONE
	light_button.pressed.connect(_on_light_pressed)
	left.add_child(light_button)
	_label_light()

	# Onboarding tutorial.
	left.add_child(UIKit.make_label("Tutorial", 16))
	var tut_row := HBoxContainer.new()
	tut_row.add_theme_constant_override("separation", 8)
	left.add_child(tut_row)
	for spec: Array in [["Restart tutorial", _on_restart_tutorial], ["Reset all tips", _on_reset_tips]]:
		var tb := UIKit.make_button(String(spec[0]), Vector2(0.0, 40.0))
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.pressed.connect(spec[1])
		tut_row.add_child(tb)
	var step_row := HBoxContainer.new()
	step_row.add_theme_constant_override("separation", 8)
	left.add_child(step_row)
	step_row.add_child(UIKit.make_label("Step", 16))
	_step_spin = SpinBox.new()
	_step_spin.min_value = 0
	_step_spin.max_value = TutorialSteps.LAST_STEP
	_step_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	step_row.add_child(_step_spin)
	var step_button := UIKit.make_button("Skip to step", Vector2(150.0, 40.0))
	step_button.pressed.connect(func() -> void: skip_to_step(int(_step_spin.value)))
	step_row.add_child(step_button)

	# Levelling (two rows to keep the panel inside a 720p screen).
	var xp_row := HBoxContainer.new()
	xp_row.add_theme_constant_override("separation", 8)
	right.add_child(xp_row)
	var xp_button := UIKit.make_button("+500 XP to lead", Vector2(0.0, 40.0))
	xp_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	xp_button.pressed.connect(_on_lead_xp)
	xp_row.add_child(xp_button)
	var curve_button := UIKit.make_button("Print XP curve", Vector2(0.0, 40.0))
	curve_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	curve_button.pressed.connect(_on_print_curve)
	xp_row.add_child(curve_button)
	var level_row := HBoxContainer.new()
	level_row.add_theme_constant_override("separation", 8)
	right.add_child(level_row)
	level_row.add_child(UIKit.make_label("Lead level", 16))
	_level_spin = SpinBox.new()
	_level_spin.min_value = 1
	_level_spin.max_value = Leveling.MAX_LEVEL
	_level_spin.value = 10
	_level_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	level_row.add_child(_level_spin)
	var set_button := UIKit.make_button("Set lead level", Vector2(150.0, 40.0))
	set_button.pressed.connect(_on_set_lead_level)
	level_row.add_child(set_button)
	# Wild zones: teleports, forced encounter, spawn table.
	right.add_child(UIKit.make_label("Teleport", 16))
	_tp_row = GridContainer.new()
	_tp_row.columns = 4
	_tp_row.add_theme_constant_override("h_separation", 6)
	_tp_row.add_theme_constant_override("v_separation", 6)
	right.add_child(_tp_row)
	_fill_teleports()
	_add_button(right, "Force encounter (nearest camp's species; any map)", _on_force_nearest)
	_add_button(right, "Knock out now (whiteout on this map)", _on_knock_out)
	_slow_check = CheckBox.new()
	_slow_check.text = "Slow camp respawns (x10: 30 s becomes 5 min, this session)"
	_slow_check.focus_mode = Control.FOCUS_NONE
	_slow_check.toggled.connect(func(on: bool) -> void: MobSpawner.respawn_scale = 10.0 if on else 1.0)
	right.add_child(_slow_check)
	_add_button(right, "Turn-based battle (old mode)", _on_turn_based)
	_add_button(right, "Print spawn table (50 per area)", _on_print_spawn_table)

	# Shop and economy.
	var item_row := HBoxContainer.new()
	item_row.add_theme_constant_override("separation", 8)
	right.add_child(item_row)
	for spec: Array in [["+10 of every item", _on_add_items], ["Clear inventory", _on_clear_items]]:
		var b := UIKit.make_button(String(spec[0]), Vector2(0.0, 40.0))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(spec[1] as Callable)
		item_row.add_child(b)
	_add_button(right, "Print economy report", _on_print_economy)
	var quest_row := HBoxContainer.new()
	quest_row.add_theme_constant_override("separation", 8)
	right.add_child(quest_row)
	for spec: Array in [["Finish focused quest", _on_finish_quest], ["Reset all quests", _on_reset_quests], ["Quest pacing", _on_print_pacing]]:
		var qb := UIKit.make_button(String(spec[0]), Vector2(0.0, 40.0))
		qb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		qb.add_theme_font_size_override("font_size", 14)
		qb.pressed.connect(spec[1] as Callable)
		quest_row.add_child(qb)
	var map_row := HBoxContainer.new()
	map_row.add_theme_constant_override("separation", 8)
	right.add_child(map_row)
	for spec: Array in [["Reveal map", _on_reveal_map], ["Reset map discovery", _on_reset_map]]:
		var mb := UIKit.make_button(String(spec[0]), Vector2(0.0, 40.0))
		mb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mb.add_theme_font_size_override("font_size", 14)
		mb.pressed.connect(spec[1] as Callable)
		map_row.add_child(mb)
	var preview_row := HBoxContainer.new()
	preview_row.add_theme_constant_override("separation", 6)
	right.add_child(preview_row)
	preview_row.add_child(UIKit.make_label("Preview summon:", 15))
	for tier: CreatureData.Tier in GachaSystem.TIER_ORDER:
		var pb := UIKit.make_button(CreatureData.tier_name(tier), Vector2(0.0, 36.0))
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pb.pressed.connect(_on_preview_summon.bind(tier))
		preview_row.add_child(pb)
	var slot_row := HBoxContainer.new()
	slot_row.add_theme_constant_override("separation", 8)
	right.add_child(slot_row)
	for spec: Array in [["Run 100 slot spins (assert landing)", _on_slot_landing_test],
			["Next spin: jackpot", _on_force_jackpot]]:
		var b := UIKit.make_button(String(spec[0]), Vector2(0.0, 40.0))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(spec[1])
		slot_row.add_child(b)

	# Audio: SFX / Music volume and mute (saved to user://settings.cfg).
	for bus: StringName in [AudioManager.BUS_SFX, AudioManager.BUS_MUSIC]:
		var vol_row := HBoxContainer.new()
		vol_row.add_theme_constant_override("separation", 8)
		right.add_child(vol_row)
		var vol_label := UIKit.make_label("%s volume" % bus, 15)
		vol_label.custom_minimum_size = Vector2(110.0, 0.0)
		vol_row.add_child(vol_label)
		var slider := HSlider.new()
		slider.name = "%sSlider" % bus
		slider.min_value = 0.0
		slider.max_value = 100.0
		slider.step = 5.0
		slider.value = AudioManager.get_volume(bus) * 100.0
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slider.value_changed.connect(func(v: float) -> void: AudioManager.set_volume(bus, v / 100.0))
		vol_row.add_child(slider)
		_volume_sliders[bus] = slider
	_mute_check = CheckBox.new()
	_mute_check.text = "Mute all sound (Shift+M)"
	_mute_check.button_pressed = AudioManager.is_muted()
	_mute_check.toggled.connect(func(on: bool) -> void:
		if on != AudioManager.is_muted():
			AudioManager.set_muted(on))
	_fx_check = CheckBox.new()
	_fx_check.text = "Reduced effects (no sparks/flashing)"
	_fx_check.button_pressed = FxSettings.is_reduced()
	_fx_check.toggled.connect(FxSettings.set_reduced)
	var toggle_row := HBoxContainer.new()
	toggle_row.add_theme_constant_override("separation", 12)
	toggle_row.add_child(_mute_check)
	toggle_row.add_child(_fx_check)
	right.add_child(toggle_row)
	_paint_check = CheckBox.new()
	_paint_check.text = "Painted look (A/B)"
	_paint_check.button_pressed = PaintedLook.enabled
	_paint_check.toggled.connect(func(on: bool) -> void: PaintedLook.set_enabled(on, get_tree()))
	right.add_child(_paint_check)
	_skip_cine_check = CheckBox.new()
	_skip_cine_check.text = "Skip summon cinematics"
	_skip_cine_check.button_pressed = FxSettings.skips_summon_cinematics()
	_skip_cine_check.toggled.connect(FxSettings.set_skip_summon_cinematics)
	var press_check := CheckBox.new()
	press_check.text = "Log ability presses"
	press_check.button_pressed = CombatHUD.log_presses
	press_check.toggled.connect(func(on: bool) -> void: CombatHUD.log_presses = on)
	var check_row := HBoxContainer.new()
	check_row.add_theme_constant_override("separation", 12)
	check_row.add_child(_skip_cine_check)
	check_row.add_child(press_check)
	right.add_child(check_row)

	_add_button(root, "Save now", _on_save)
	_add_button(root, "WIPE SAVE and restart progress", _on_wipe)
	_add_button(root, "Close (F1)", close)


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo:
		if key.keycode == KEY_F1 or key.keycode == KEY_QUOTELEFT:
			if is_open:
				close()
			elif not GameManager.is_input_locked:
				open()
			get_viewport().set_input_as_handled()
			return
	super._unhandled_input(event)


## The teleport buttons of the current map.
func _fill_teleports() -> void:
	for child: Node in _tp_row.get_children():
		child.queue_free()
	for point: String in teleport_names():
		var tp := UIKit.make_button(point, Vector2(0.0, 32.0))
		tp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tp.add_theme_font_size_override("font_size", 14)
		tp.pressed.connect(teleport.bind(point))
		_tp_row.add_child(tp)


func _on_gates_toggled(on: bool) -> void:
	MapManager.gates_forced_open = on
	GameManager.emit_event(&"gates_changed")  # barriers refresh
	GameManager.toast("All gates open (this session)." if on else "Gates follow their quests again.")


## Travels to the picked map (through the gate that leads there, else to its spawn point) and closes the panel.
func _on_travel_pressed() -> void:
	var maps := get_tree().get_first_node_in_group(&"map_manager") as MapManager
	var map_id: StringName = _map_picker.get_item_metadata(_map_picker.selected) if _map_picker.selected >= 0 else &""
	if maps == null or map_id.is_empty() or map_id == MapManager.current_id():
		GameManager.toast("Already on this map.")
		return
	close()
	maps.travel_to(map_id)


## The scroll box takes the screen's height minus the fixed rows; it scrolls only when the columns don't fit.
func _fit_scroll() -> void:
	var content: float = _scroll.get_child(0).get_combined_minimum_size().y
	_scroll.custom_minimum_size.y = minf(content, maxf(240.0, get_viewport().get_visible_rect().size.y - CHROME_HEIGHT))


func _on_opened() -> void:
	_fill_teleports()
	_fit_scroll.call_deferred()
	_gates_check.set_pressed_no_signal(MapManager.gates_forced_open)
	_slow_check.set_pressed_no_signal(MobSpawner.respawn_scale > 1.0)
	for bus: StringName in _volume_sliders:
		(_volume_sliders[bus] as HSlider).set_value_no_signal(AudioManager.get_volume(bus) * 100.0)
	_mute_check.set_pressed_no_signal(AudioManager.is_muted())
	_fx_check.set_pressed_no_signal(FxSettings.is_reduced())
	_paint_check.set_pressed_no_signal(PaintedLook.enabled)
	_skip_cine_check.set_pressed_no_signal(FxSettings.skips_summon_cinematics())
	if _picker.item_count == 0:
		_creatures = CreatureDB.get_all_creatures()
		_creatures.sort_custom(func(a: CreatureData, b: CreatureData) -> bool:
			return a.tier < b.tier or (a.tier == b.tier and a.display_name < b.display_name))
		for data: CreatureData in _creatures:
			_picker.add_item("[%s] %s" % [CreatureData.tier_name(data.tier), data.display_name])
	_refresh_status()


func _add_button(parent: Control, text: String, callback: Callable) -> void:
	var button := UIKit.make_button(text, Vector2(0.0, 40.0))
	button.pressed.connect(callback)
	parent.add_child(button)


func _refresh_status() -> void:
	var step: int = GameManager.get_tutorial_step()
	_status.text = "Tokens %d  |  Pity %d/%d  |  Roster %d  |  Pulls %d  |  Tutorial %s" % [
		GameManager.get_tokens(), GameManager.get_pity(), GachaSystem.PITY_LIMIT,
		GameManager.get_roster().size(), GameManager.save_data.total_pulls,
		"goal %d" % (step + 1) if TutorialSteps.is_active(step) else "done"
	]


func _on_light_pressed() -> void:
	MapLight.bright = not MapLight.bright
	get_tree().call_group(MapLight.GROUP, &"apply")
	_label_light()


func _label_light() -> void:
	light_button.text = "Dungeon light: %s (switch)" % ("Bright" if MapLight.bright else "Dim")


func _on_restart_tutorial() -> void:
	GameManager.replay_tutorial()
	GameManager.toast("Tutorial restarted.")
	_refresh_status()


## Jumps the tutorial to goal `step` (0..TutorialSteps.LAST_STEP), keeping everything else.
func skip_to_step(step: int) -> void:
	GameManager.set_tutorial_step(clampi(step, 0, TutorialSteps.LAST_STEP))
	GameManager.save_game()
	GameManager.emit_event(&"tutorial_changed")
	GameManager.toast("Tutorial at goal %d." % (GameManager.get_tutorial_step() + 1))
	_refresh_status()


func _on_reset_tips() -> void:
	GameManager.save_data.tips_seen.clear()
	GameManager.save_data.tips_enabled = true
	GameManager.save_game()
	GameManager.toast("All tips will show again.")


func _on_add_tokens() -> void:
	GameManager.add_tokens(TOKEN_GRANT)
	_refresh_status()


func _on_pity_49() -> void:
	GameManager.set_pity(GachaSystem.PITY_LIMIT - 1)
	_refresh_status()


func _on_pity_0() -> void:
	GameManager.set_pity(0)
	_refresh_status()


func _on_heal() -> void:
	GameManager.heal_all()
	GameManager.toast("Roster healed.")


func _on_wild_battle() -> void:
	var species := CreatureDB.pick_weighted_wild()
	if species == null:
		return
	close()
	GameManager.request_wild_battle(CreatureInstance.create(species, 5))


func _on_grant() -> void:
	var index: int = _picker.selected
	if index < 0 or index >= _creatures.size():
		return
	var data: CreatureData = _creatures[index]
	var level: int = GachaSystem.TIER_START_LEVEL[data.tier]
	GameManager.add_creature(data, level)
	GameManager.toast("Granted %s." % data.display_name)
	_refresh_status()


## Adds up to 8 species not owned yet (an owned species would only stack +5%, not add a row).
func _on_grant_eight() -> void:
	var unowned: Array[CreatureData] = []
	for data: CreatureData in CreatureDB.get_all_creatures():
		if not GameManager.has_species(data.id):
			unowned.append(data)
	unowned.shuffle()
	var count: int = mini(8, unowned.size())
	for i: int in count:
		var data: CreatureData = unowned[i]
		GameManager.add_creature(data, GachaSystem.TIER_START_LEVEL[data.tier])
	GameManager.toast("Granted %d new creature%s." % [count, "" if count == 1 else "s"])
	_refresh_status()


func _on_lead_xp() -> void:
	var lead: CreatureInstance = GameManager.get_roster()[0]
	var gained: int = lead.add_xp(500)
	GameManager.roster_changed.emit()
	GameManager.save_game()
	GameManager.toast("%s +500 XP: %s" % [
		lead.get_display_name(), "now Lv %d (+%d)" % [lead.level, gained] if gained > 0 else "no level change"
	])
	_refresh_status()


func _on_set_lead_level() -> void:
	var lead: CreatureInstance = GameManager.get_roster()[0]
	lead.level = clampi(int(_level_spin.value), 1, Leveling.MAX_LEVEL)
	lead.xp = 0
	lead.heal_full()
	GameManager.roster_changed.emit()
	GameManager.save_game()
	GameManager.toast("%s set to Lv %d." % [lead.get_display_name(), lead.level])
	_refresh_status()


## Prints the tuning table to the Output panel (the browser console in the web build).
func _on_print_curve() -> String:
	var report: String = Leveling.curve_report()
	print(report)
	GameManager.toast("XP curve printed to the Output panel / browser console.")
	return report


## "Town", every area and hub of the current map: Marker3Ds under its TeleportPoints node (tools/generate_world.py).
static func teleport_names() -> Array[String]:
	var out: Array[String] = ["Town"]
	var map_id: StringName = MapManager.current_id()
	for area: AreaData in CreatureDB.get_areas(map_id):
		out.append(area.display_name)
	for npc: NpcData in CreatureDB.get_npcs(map_id):
		if npc.hub != "Village" and not out.has(npc.hub):
			out.append(npc.hub)
	return out


## Moves the player to a TeleportPoints marker and closes the panel. Returns false if it is missing.
func teleport(point: String) -> bool:
	var world := get_parent()
	var marker := world.get_node_or_null("Map/TeleportPoints/" + point) as Node3D
	var player := world.get_node_or_null("Player") as PlayerController
	if marker == null or player == null:
		GameManager.toast("No teleport point '%s' in this scene." % point)
		return false
	player.teleport(marker.global_position)
	close()
	GameManager.toast("Teleported to %s." % point)
	return true


## Spawns a wild mob of the nearest camp's kind 6 m in front of the player. Returns it or null.
func _on_force_nearest() -> CreatureInstance:
	var player := get_parent().get_node_or_null("Player") as Node3D
	var spawner := get_tree().get_first_node_in_group(&"mob_spawner") as MobSpawner
	if spawner == null or player == null:
		GameManager.toast("No wild creatures in this scene.")
		return null
	close()
	var rig := player.get_node_or_null(^"CameraRig") as CameraRig
	var yaw: float = rig.rotation.y if rig != null else 0.0
	var pos: Vector3 = player.global_position + Vector3.FORWARD.rotated(Vector3.UP, yaw) * 6.0
	if WorldTerrain.has_terrain():
		pos.y = WorldTerrain.height_at(pos.x, pos.z) + 0.5
	var mob := spawner.spawn_at(pos)
	if mob == null:
		GameManager.toast("Too many creatures are out already.")
		return null
	print("Forced mob: %s Lv %d" % [mob.get_instance().data.display_name, mob.get_instance().level])
	return mob.get_instance()


## A whiteout as if the active creature had fallen: token penalty, heal, respawn at this map's spawn point.
func _on_knock_out() -> void:
	var wc := get_tree().get_first_node_in_group(&"world_combat") as WorldCombat
	if wc != null and wc.in_combat:
		GameManager.toast("Finish or flee the fight first.")
		return
	close()
	GameManager.whiteout()


## The turn-based battle screen, kept for later: a creature of the first zone table.
func _on_turn_based() -> CreatureInstance:
	if not GameManager.has_living_party_member():
		GameManager.toast("Your team is exhausted! Heal at the shrine.")
		return null
	var wild := CreatureDB.roll_zone_encounter(CreatureDB.get_zones()[0])
	close()
	GameManager.request_wild_battle(wild)
	return wild


## Rolls SPAWN_TABLE_ROLLS spawns per area and prints the species counts.
func _on_print_spawn_table() -> String:
	var lines: Array[String] = []
	for area: AreaData in CreatureDB.get_areas(MapManager.current_id()):
		var counts: Dictionary = {}
		for i: int in SPAWN_TABLE_ROLLS:
			var camp: SpawnCamp = area.camps.pick_random()
			var kind: String = camp.pick_species().display_name
			counts[kind] = int(counts.get(kind, 0)) + 1
		var parts: Array[String] = []
		for species: String in counts:
			parts.append("%s %d" % [species, counts[species]])
		parts.sort()
		lines.append("%s (%s, %d camps): %s" % [area.display_name, area.level_text(), area.camps.size(), ", ".join(parts)])
	var report: String = "\n".join(lines)
	print(report)
	GameManager.toast("Spawn table printed to the Output panel / browser console.")
	return report


## Fills every objective of the focused quest (quest items included), ready to turn in.
func _on_finish_quest() -> bool:
	var qm := get_tree().get_first_node_in_group(&"quest_manager") as QuestManager
	var quest := qm.focused() if qm != null else null
	if quest == null:
		GameManager.toast("No focused quest.")
		return false
	var full: Array[int] = []
	for obj: ObjectiveData in quest.objectives:
		full.append(obj.count)
		if obj.type == ObjectiveData.Type.COLLECT:
			GameManager.add_item(obj.item_id, obj.count - GameManager.get_item_count(obj.item_id))
	qm._store(quest, qm.progress(quest.id), full)
	return true


## Marks every area visited and every map place discovered (no first-visit tokens).
func _on_reveal_map() -> void:
	for area: AreaData in CreatureDB.get_areas():
		if not GameManager.save_data.visited_zones.has(String(area.id)):
			GameManager.save_data.visited_zones.append(String(area.id))
	for map: MapData in CreatureDB.get_maps():
		for poi: MapPoi in map.pois:
			if not poi.always_known and not GameManager.save_data.discovered_pois.has(String(poi.id)):
				GameManager.save_data.discovered_pois.append(String(poi.id))
	GameManager.save_game()
	GameManager.toast("Map revealed.")


## Forgets the areas and places found. Areas with a first-visit bonus stay found, so no bonus pays twice.
func _on_reset_map() -> void:
	var keep: Array[String] = []
	for zone_id: String in GameManager.save_data.visited_zones:
		if Economy.first_visit_bonus(StringName(zone_id)) > 0:
			keep.append(zone_id)
	GameManager.save_data.visited_zones = keep
	GameManager.save_data.discovered_pois.clear()
	GameManager.save_game()
	GameManager.toast("Map discovery reset (bonus areas stay found, so no bonus pays twice).")


## Forgets every quest, taken or turned in (quest items too).
func _on_reset_quests() -> void:
	var qm := get_tree().get_first_node_in_group(&"quest_manager") as QuestManager
	for quest: QuestData in (qm.active_quests() if qm != null else ([] as Array[QuestData])):
		qm._remove_quest_items(quest)
	GameManager.save_data.quests.clear()
	GameManager.save_data.completed_quests.clear()
	GameManager.save_data.focused_quest = ""
	GameManager.save_game()
	if qm != null:
		qm.quest_changed.emit(&"")
	GameManager.toast("All quests reset.")


func _on_print_pacing() -> String:
	var report: String = Leveling.quest_pacing_report()
	print(report)
	GameManager.toast("Quest pacing printed to the Output panel / browser console.")
	return report


func _on_add_items() -> void:
	for item: ItemData in CreatureDB.get_items():
		if item.kind != ItemData.Kind.QUEST:
			GameManager.add_item(item.id, 10)
	GameManager.save_game()
	GameManager.toast("+10 of every item.")


func _on_clear_items() -> void:
	GameManager.clear_inventory()
	GameManager.save_game()
	GameManager.toast("Inventory cleared.")


## Prints Economy.report() to the Output panel (browser console on web).
func _on_print_economy() -> String:
	var report: String = Economy.report()
	print(report)
	GameManager.toast("Economy report printed to the Output panel / browser console.")
	return report


## Spins the first slot machine's 3D reels 100 times (visual only, sped up) and checks each landing.
## Returns the mismatches (empty = all landed); also prints a summary.
func _on_slot_landing_test() -> Array[String]:
	var station := get_tree().get_first_node_in_group(&"slot_station") as SlotMachineStation
	var reels: SlotReels3D = station.get_ui().get_reels_3d() if station != null else null
	if reels == null:
		GameManager.toast("No 3D slot reels in this scene.")
		return ["no reels"]
	GameManager.toast("Spinning 100 times...")
	var mismatches: Array[String] = await reels.run_landing_test(100)
	for line: String in mismatches:
		print("Slot landing mismatch: ", line)
	var summary: String = "Slot landing test: %d/100 landed on the rolled symbols." % (100 - mismatches.size())
	print(summary)
	GameManager.toast(summary)
	return mismatches


## Plays the shrine cinematic for a random creature of `tier` without pulling: nothing is spent, added or
## saved. Closes this panel first. Returns false when there is no shrine in the scene.
func _on_preview_summon(tier: CreatureData.Tier, speed: float = 1.0) -> bool:
	var shrine := get_tree().get_first_node_in_group(&"gacha_shrine") as GachaShrine
	var pool := CreatureDB.get_gacha_pool(tier)
	if shrine == null or shrine.get_cinematic() == null or pool.is_empty():
		GameManager.toast("No shrine to preview.")
		return false
	var preview := GachaSystem.PullResult.new()
	preview.data = pool[randi() % pool.size()]
	preview.instance = CreatureInstance.create(preview.data, GachaSystem.TIER_START_LEVEL[tier])
	preview.is_new = not GameManager.has_species(preview.data.id)
	close()
	shrine.get_cinematic().play([preview] as Array[GachaSystem.PullResult], speed)
	return true


## Every slot machine's next spin lands SEVEN-SEVEN-SEVEN (real bet and payout), for testing the jackpot
## effects and their frame rate. Returns how many machines were set.
func _on_force_jackpot() -> int:
	var seven: int = SlotMachineLogic.Symbol.SEVEN
	var count: int = 0
	for node: Node in get_tree().get_nodes_in_group(&"slot_station"):
		(node as SlotMachineStation).get_ui().forced_reels = [seven, seven, seven] as Array[int]
		count += 1
	GameManager.toast("Next spin on any slot machine: JACKPOT (%d machines)." % count)
	return count


func _world_combat() -> WorldCombat:
	return get_tree().get_first_node_in_group(&"world_combat") as WorldCombat


## A temporary tank, healer and damage dealer, with the other two fighting beside you.
func _on_test_trio() -> bool:
	var wc := _world_combat()
	if wc == null or wc.is_fighting():
		GameManager.toast("Finish the fight first.")
		return false
	close()
	GameManager.use_test_trio()
	wc.apply_party_mode()
	GameManager.toast("Test trio out. Z, X, C change who you control. Nothing is saved.")
	return true


## Three tough mobs ahead of the camera; pull one and all three come.
func _on_test_pack() -> Array[WildMob]:
	var wc := _world_combat()
	var spawner := get_tree().get_first_node_in_group(&"mob_spawner") as MobSpawner
	var none: Array[WildMob] = []
	if wc == null or spawner == null or wc.trainer == null:
		return none
	var from: Vector3 = wc.trainer.global_position
	var at: Vector3 = from + Vector3.FORWARD.rotated(Vector3.UP, wc.rig.yaw) * TEST_PACK_DISTANCE
	if CombatConfig.is_safe(from) or CombatConfig.is_safe(at):
		GameManager.toast("Walk further out of town first: nothing fights there.")
		return none
	close()
	GameManager.begin_test()
	var spawned := spawner.spawn_pack(TEST_PACK, TEST_PACK_LEVEL, MobRank.make(2.0, 2.0), at)
	_test_mobs.append_array(spawned)
	GameManager.toast("Test pack ahead. Nothing is saved." if spawned.size() == TEST_PACK.size() else "No free mob bodies here.")
	return spawned


## Removes the test mobs and puts your own team, tokens, items and quests back.
func _on_end_test() -> void:
	var wc := _world_combat()
	var spawner := get_tree().get_first_node_in_group(&"mob_spawner") as MobSpawner
	if wc == null or not GameManager.test_mode:
		GameManager.toast("No test running.")
		return
	close()
	wc.set_party_size(wc.party_size, wc.team_locked)  # ends a running fight
	for mob: WildMob in _test_mobs:
		if spawner != null and is_instance_valid(mob) and mob.state != WildMob.State.POOLED and spawner.camp_of(mob) == null:
			spawner.release(mob)
	_test_mobs.clear()
	GameManager.end_test()
	wc.apply_party_mode()
	GameManager.toast("Test over: your own team is back.")


func _on_save() -> void:
	var err: Error = GameManager.save_game()
	GameManager.toast("Saved." if err == OK else "Not saved: party test running.")


func _on_wipe() -> void:
	GameManager.delete_save_and_restart()
	GameManager.toast("Save wiped.")
	_refresh_status()
