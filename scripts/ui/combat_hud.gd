class_name CombatHUD
extends CanvasLayer
## World-combat overlay (code-built with UIKit; in group "hud" so the summon cinematic hides it):
## - target frame (top centre): name, "Lv N" coloured by level difference, HP bar, cast bar, whom it attacks
## - party frames (left, only with a party size above 1): the active trio with role letter, name, HP, Focus and key; the controlled one has a gold
##   border; clicking one takes control of it
## - creature frame (bottom left of the hotbar): name, level, HP and Focus bars
## - hotbar (bottom centre): 6 slots with key, move name, focus cost, cooldown sweep over the GCD sweep;
##   tinted when out of range or short of focus; locked abilities are grey with their unlock level
## - cast bar (lower middle): the creature's ability cast or the orb throw
## - notice line ("Out of range", "Not enough focus", ...)
## Shown while the creature is possessed or a target is selected. Text changes only when its value does.

const SLOTS: int = 6
const SLOT_SIZE: Vector2 = Vector2(78.0, 64.0)
## Space under the hotbar and creature frame for the HUD's key-hint line.
const BOTTOM_GAP: float = 38.0
## How far up from the bottom edge the combat frames reach (the left-column trackers stop above it).
const BOTTOM_RESERVED: float = SLOT_SIZE.y + 16.0 + BOTTOM_GAP
const NOTICE_SECONDS: float = 1.6
const PRESSED_SECONDS: float = 0.12
const LOG_LINES: int = 8
const LOCKED_TINT: Color = Color(0.5, 0.5, 0.5, 0.75)
const TRIO_KEYS: String = "ZXC"
## Top of the party frames: below the stats and the goal tracker.
const PARTY_TOP: float = 330.0

## F1 "Log ability presses": the last presses and what each did, on screen and in the console.
static var log_presses: bool = false

var combat: WorldCombat = null
var root: Control
var target_frame: PanelContainer
var creature_frame: PanelContainer
var hotbar: HBoxContainer
var cast_bar: ProgressBar
var notice_label: Label

var _target_name: Label
var _target_level: Label
var _target_hp: ProgressBar
var _target_cast: ProgressBar
var _target_attacks: Label
var _shown_attacks: int = -1
var party_box: VBoxContainer
var party_frames: Array[PanelContainer] = []
var _party_styles: Array[StyleBoxFlat] = []
var _party_names: Array[Label] = []
var _party_hp: Array[ProgressBar] = []
var _party_focus: Array[ProgressBar] = []
var _creature_name: Label
var _creature_hp: ProgressBar
var _creature_hp_text: Label
var _focus: ProgressBar
var _cast_label: Label
var _slots: Array[PanelContainer] = []
var _slot_styles: Array[StyleBoxFlat] = []
var _pressed_left: PackedFloat32Array = PackedFloat32Array()
var _log_label: Label
var _log_lines: PackedStringArray = PackedStringArray()
var _slot_names: Array[Label] = []
var _slot_costs: Array[Label] = []
var _slot_cd: Array[ColorRect] = []
var _slot_gcd: Array[ColorRect] = []
var _slot_secs: Array[Label] = []
var _slot_shown_secs: PackedInt32Array = PackedInt32Array()
var _notice_left: float = 0.0
var _shown_hp: int = -1
var _shown_max: int = -1


func _ready() -> void:
	layer = 6
	add_to_group(&"hud")
	add_to_group(&"combat_hud")
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_build_target_frame()
	_build_hotbar()
	_build_creature_frame()
	_build_party_frames()
	_build_cast_bar()
	notice_label = UIKit.make_label("", 20, Color(1.0, 0.45, 0.35), true)
	notice_label.add_theme_color_override("font_outline_color", Color.BLACK)
	notice_label.add_theme_constant_override("outline_size", 6)
	notice_label.set_anchors_preset(Control.PRESET_CENTER)
	notice_label.offset_left = -300.0
	notice_label.offset_right = 300.0
	notice_label.offset_top = -190.0
	notice_label.offset_bottom = -160.0
	notice_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(notice_label)
	_pressed_left.resize(SLOTS)
	_log_label = UIKit.make_label("", 13, Color(0.8, 1.0, 0.8))
	_log_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_log_label.add_theme_constant_override("outline_size", 4)
	_log_label.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_log_label.offset_left = -330.0
	_log_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_log_label.visible = false
	root.add_child(_log_label)
	_slot_shown_secs.resize(SLOTS)
	_slot_shown_secs.fill(-1)
	root.visible = false
	_connect.call_deferred()


func _connect() -> void:
	combat = get_tree().get_first_node_in_group(&"world_combat") as WorldCombat
	if combat == null:
		set_process(false)
		return
	combat.unit_changed.connect(_on_unit_changed)
	combat.target_changed.connect(_on_target_changed)
	combat.notice.connect(show_notice)
	combat.ability_pressed.connect(_on_ability_pressed)
	combat.key_lost.connect(_on_key_lost)
	combat.orb_cast_changed.connect(_on_orb_cast_changed)
	_on_unit_changed(combat.unit)
	_on_target_changed(combat.target)


# --- Build -----------------------------------------------------------------------------

func _bar(fill: Color, height: float, width: float) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(width, height)
	bar.max_value = 1.0
	bar.step = 0.0
	bar.add_theme_stylebox_override("background", UIKit.make_flat_style(Color(0.0, 0.0, 0.0, 0.6), 3))
	bar.add_theme_stylebox_override("fill", UIKit.make_flat_style(fill, 3))
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return bar


func _frame_panel() -> PanelContainer:
	var panel := UIKit.make_panel(Color(0.08, 0.06, 0.05, 0.82), 8)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return panel


func _build_target_frame() -> void:
	target_frame = _frame_panel()
	target_frame.name = "TargetFrame"
	target_frame.set_anchors_preset(Control.PRESET_CENTER_TOP)
	target_frame.offset_left = -150.0
	target_frame.offset_right = 150.0
	target_frame.offset_top = 70.0
	root.add_child(target_frame)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	target_frame.add_child(col)
	var row := HBoxContainer.new()
	col.add_child(row)
	_target_name = UIKit.make_label("", 17)
	_target_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_target_name)
	_target_level = UIKit.make_label("", 17)
	row.add_child(_target_level)
	_target_hp = _bar(Color(0.8, 0.22, 0.18), 14.0, 280.0)
	col.add_child(_target_hp)
	_target_cast = _bar(Color(1.0, 0.7, 0.25), 6.0, 280.0)
	col.add_child(_target_cast)
	_target_attacks = UIKit.make_label("", 13, Color(1.0, 0.75, 0.6))
	col.add_child(_target_attacks)
	target_frame.visible = false


func _build_hotbar() -> void:
	hotbar = HBoxContainer.new()
	hotbar.name = "Hotbar"
	hotbar.add_theme_constant_override("separation", 6)
	hotbar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	var width: float = SLOTS * SLOT_SIZE.x + (SLOTS - 1) * 6.0
	hotbar.offset_left = -width * 0.5
	hotbar.offset_right = width * 0.5
	hotbar.offset_top = -SLOT_SIZE.y - BOTTOM_GAP
	hotbar.offset_bottom = -BOTTOM_GAP
	hotbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hotbar)
	for i: int in SLOTS:
		var slot := PanelContainer.new()
		slot.custom_minimum_size = SLOT_SIZE
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var style := UIKit.make_flat_style(Color(0.12, 0.1, 0.08, 0.9), 6)
		style.border_color = UIKit.COLOR_BORDER
		style.set_border_width_all(2)
		slot.add_theme_stylebox_override("panel", style)
		hotbar.add_child(slot)
		var box := Control.new()
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(box)
		var key := UIKit.make_label(str(i + 1), 13, UIKit.COLOR_GOLD)
		key.position = Vector2(5.0, 1.0)
		box.add_child(key)
		var cost := UIKit.make_label("", 12, Color(0.55, 0.8, 1.0))
		cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		cost.position = Vector2(SLOT_SIZE.x - 42.0, 1.0)
		cost.size = Vector2(36.0, 16.0)
		box.add_child(cost)
		var nm := UIKit.make_label("", 12, Color.WHITE, true)
		nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		nm.position = Vector2(2.0, 22.0)
		nm.size = Vector2(SLOT_SIZE.x - 4.0, 36.0)
		box.add_child(nm)
		var gcd := ColorRect.new()  # under the cooldown sweep
		gcd.color = Color(0.0, 0.0, 0.0, 0.45)
		gcd.mouse_filter = Control.MOUSE_FILTER_IGNORE
		gcd.size = Vector2(SLOT_SIZE.x - 4.0, 0.0)
		box.add_child(gcd)
		var cd := ColorRect.new()
		cd.color = Color(0.0, 0.0, 0.0, 0.6)
		cd.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cd.size = Vector2(SLOT_SIZE.x - 4.0, 0.0)
		box.add_child(cd)
		var secs := UIKit.make_label("", 20, Color.WHITE, true)
		secs.add_theme_color_override("font_outline_color", Color.BLACK)
		secs.add_theme_constant_override("outline_size", 5)
		secs.position = Vector2(0.0, 16.0)
		secs.size = Vector2(SLOT_SIZE.x - 4.0, 28.0)
		box.add_child(secs)
		_slots.append(slot)
		_slot_styles.append(style)
		_slot_names.append(nm)
		_slot_costs.append(cost)
		_slot_cd.append(cd)
		_slot_gcd.append(gcd)
		_slot_secs.append(secs)


func _build_creature_frame() -> void:
	creature_frame = _frame_panel()
	creature_frame.name = "CreatureFrame"
	creature_frame.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	var hotbar_half: float = (SLOTS * SLOT_SIZE.x + (SLOTS - 1) * 6.0) * 0.5
	creature_frame.offset_right = -hotbar_half - 12.0
	creature_frame.offset_left = creature_frame.offset_right - 230.0
	creature_frame.offset_top = -BOTTOM_RESERVED
	creature_frame.offset_bottom = -BOTTOM_GAP
	root.add_child(creature_frame)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 3)
	creature_frame.add_child(col)
	_creature_name = UIKit.make_label("", 16, UIKit.COLOR_GOLD)
	col.add_child(_creature_name)
	_creature_hp = _bar(Color(0.3, 0.8, 0.35), 14.0, 210.0)
	col.add_child(_creature_hp)
	_creature_hp_text = UIKit.make_label("", 11, Color(0.9, 0.9, 0.9), true)
	_creature_hp_text.set_anchors_preset(Control.PRESET_FULL_RECT)
	_creature_hp.add_child(_creature_hp_text)
	_focus = _bar(Color(0.35, 0.6, 1.0), 9.0, 210.0)
	col.add_child(_focus)


func _build_party_frames() -> void:
	party_box = VBoxContainer.new()
	party_box.name = "PartyFrames"
	party_box.position = Vector2(16.0, PARTY_TOP)
	party_box.add_theme_constant_override("separation", 6)
	party_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(party_box)
	for i: int in CombatConfig.MAX_ACTIVE_CREATURES:  # the party size changes with the map
		var panel := _frame_panel()
		panel.name = "Party%d" % (i + 1)
		panel.mouse_filter = Control.MOUSE_FILTER_PASS
		panel.gui_input.connect(_on_party_frame_input.bind(i))
		party_box.add_child(panel)
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 3)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(col)
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(row)
		var nm := UIKit.make_label("", 14)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nm)
		row.add_child(UIKit.make_label(TRIO_KEYS[i], 13, UIKit.COLOR_GOLD))
		var hp := _bar(Color(0.3, 0.8, 0.35), 10.0, 170.0)
		col.add_child(hp)
		var focus := _bar(Color(0.35, 0.6, 1.0), 5.0, 170.0)
		col.add_child(focus)
		party_frames.append(panel)
		_party_styles.append(panel.get_theme_stylebox("panel") as StyleBoxFlat)
		_party_names.append(nm)
		_party_hp.append(hp)
		_party_focus.append(focus)


func _on_party_frame_input(event: InputEvent, slot: int) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
		return
	party_frames[slot].accept_event()
	if combat != null and not GameManager.is_input_locked:
		combat.set_control(slot)


func _build_cast_bar() -> void:
	cast_bar = _bar(Color(1.0, 0.78, 0.3), 16.0, 260.0)
	cast_bar.name = "CastBar"
	cast_bar.set_anchors_preset(Control.PRESET_CENTER)
	cast_bar.offset_left = -130.0
	cast_bar.offset_right = 130.0
	cast_bar.offset_top = 150.0
	cast_bar.offset_bottom = 166.0
	root.add_child(cast_bar)
	_cast_label = UIKit.make_label("", 12, Color.WHITE, true)
	_cast_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	cast_bar.add_child(_cast_label)
	cast_bar.visible = false


# --- Signals -------------------------------------------------------------------------------

func _on_unit_changed(unit: CombatUnit) -> void:
	_shown_hp = -1
	_shown_max = -1
	_slot_shown_secs.fill(-1)
	for i: int in party_frames.size():
		var member: CombatUnit = combat.units[i] if i < combat.units.size() else null
		party_frames[i].visible = member != null
		if member != null:
			_party_names[i].text = "%s  %s" % [CreatureDB.get_role(member.inst.data.role).letter, member.inst.get_display_name()]
			_party_styles[i].border_color = UIKit.COLOR_BORDER if i == combat.controlled else Color(0.25, 0.21, 0.17)
	if unit == null:
		return
	_creature_name.text = "%s  Lv %d" % [unit.inst.get_display_name(), unit.inst.level]
	for i: int in SLOTS:
		var has: bool = i < unit.moves.size()
		var locked: MoveData = null if has else unit.inst.get_locked_ability(i)
		_slots[i].visible = has or locked != null
		if locked != null:
			_slot_names[i].text = locked.display_name
			_slot_costs[i].text = "Lv %d" % CreatureData.KIT_UNLOCK_LEVELS[i]
			_slot_secs[i].text = ""
			_slot_cd[i].size.y = 0.0
			_slot_gcd[i].size.y = 0.0
			_slots[i].modulate = LOCKED_TINT
		elif has:
			var move: MoveData = unit.moves[i]
			_slot_names[i].text = move.display_name
			var cost: int = roundi(CombatMath.focus_cost(move))
			_slot_costs[i].text = str(cost) if cost > 0 else ""
	_on_target_changed(combat.target)


func _on_target_changed(mob: WildMob) -> void:
	target_frame.visible = mob != null
	if mob == null:
		return
	_shown_attacks = -2
	var inst: CreatureInstance = mob.get_instance()
	_target_name.text = inst.get_display_name()
	_target_level.text = "Lv %d" % inst.level
	var mine: int = combat.unit.inst.level if combat.unit != null else inst.level
	_target_level.add_theme_color_override("font_color", CombatMath.level_color(inst.level - mine))


func _on_orb_cast_changed(orb: ItemData) -> void:
	if orb != null:
		_cast_label.text = "Throwing %s" % orb.display_name


## CombatWarmup: shows every part at once, nearly transparent, so fonts and styles are ready for the first fight.
func show_for_warm_up(on: bool) -> void:
	set_process(not on and combat != null)
	root.modulate.a = 0.01 if on else 1.0
	for part: Control in [root, target_frame, creature_frame, party_box, hotbar, cast_bar, _target_cast]:
		part.visible = on
	if on:
		notice_label.text = CombatWarmup.GLYPHS
		_target_name.text = CombatWarmup.GLYPHS
		_cast_label.text = CombatWarmup.GLYPHS
	else:
		notice_label.text = ""
		_cast_label.text = ""
		if combat != null:
			_on_target_changed(combat.target)


func show_notice(text: String) -> void:
	notice_label.text = text
	notice_label.modulate.a = 1.0
	_notice_left = NOTICE_SECONDS


# --- Per frame (values only) ---------------------------------------------------------------

func _process(delta: float) -> void:
	if combat == null:
		return
	for i: int in SLOTS:
		if _pressed_left[i] > 0.0:
			_pressed_left[i] -= delta
			if _pressed_left[i] <= 0.0:
				_slot_styles[i].border_color = UIKit.COLOR_BORDER
	if _log_label.visible != log_presses:
		_log_label.visible = log_presses
	if _notice_left > 0.0:
		_notice_left -= delta
		notice_label.modulate.a = clampf(_notice_left / 0.4, 0.0, 1.0)
	var unit: CombatUnit = combat.unit
	var show: bool = unit != null and (combat.state == WorldCombat.State.POSSESSED or combat.target != null)
	root.visible = show or _notice_left > 0.0 or log_presses
	hotbar.visible = show
	creature_frame.visible = show
	party_box.visible = show and WorldCombat.party_size > 1
	if not show:
		cast_bar.visible = false
		return
	_update_creature(unit)
	_update_party()
	_update_target()
	_update_hotbar(unit)
	_update_cast(unit)


func _update_creature(unit: CombatUnit) -> void:
	_creature_hp.value = unit.hp_ratio()
	_focus.value = unit.focus / CombatConfig.FOCUS_MAX
	var hp: int = ceili(unit.hp / CombatConfig.HP_SCALE)
	var mx: int = roundi(unit.max_hp / CombatConfig.HP_SCALE)
	if hp != _shown_hp or mx != _shown_max:
		_shown_hp = hp
		_shown_max = mx
		_creature_hp_text.text = "%d / %d" % [hp, mx]


func _update_party() -> void:
	for i: int in party_frames.size():
		var member: CombatUnit = combat.units[i] if i < combat.units.size() else null
		if member == null:
			continue
		_party_hp[i].value = member.hp_ratio()
		_party_focus[i].value = member.focus / CombatConfig.FOCUS_MAX
		var tint: Color = LOCKED_TINT if member.is_dead() else Color.WHITE
		if party_frames[i].modulate != tint:
			party_frames[i].modulate = tint


func _update_target() -> void:
	var mob: WildMob = combat.target
	if mob == null or mob.unit == null:
		return
	_target_hp.value = mob.unit.hp_ratio()
	var attacks: int = mob.target_slot() if mob.is_engaged() else -1
	if attacks >= 0 and combat.units[attacks] == null:
		attacks = -1
	if attacks != _shown_attacks:
		_shown_attacks = attacks
		_target_attacks.visible = attacks >= 0
		if attacks >= 0:
			_target_attacks.text = "Attacking: %s" % combat.units[attacks].inst.get_display_name()
	var casting: bool = mob.unit.is_casting()
	_target_cast.visible = casting
	if casting:
		_target_cast.value = 1.0 - mob.unit.cast_left / maxf(mob.unit.cast_total, 0.001)


func _update_hotbar(unit: CombatUnit) -> void:
	var gcd_ratio: float = unit.gcd_left / CombatConfig.GCD
	var in_reach: bool
	var mob: WildMob = combat.target
	var facing: bool = mob == null or combat.is_facing_target()
	for i: int in mini(SLOTS, unit.moves.size()):
		var move: MoveData = unit.moves[i]
		var total: float = CombatMath.cooldown(move)
		var left: float = unit.cooldowns[i]
		var ratio: float = clampf(left / total, 0.0, 1.0) if total > 0.0 else 0.0
		var cd: ColorRect = _slot_cd[i]
		_sweep(cd, ratio)
		_sweep(_slot_gcd[i], gcd_ratio)
		var secs: int = ceili(left) if left > 0.0 else 0
		if secs != _slot_shown_secs[i]:
			_slot_shown_secs[i] = secs
			_slot_secs[i].text = str(secs) if secs > 0 else ""
		in_reach = true
		if mob != null and move.needs_enemy():
			in_reach = combat.avatar.global_position.distance_to(mob.global_position) <= CombatMath.ability_range(move, unit.inst)
		var usable: bool = in_reach and (facing or not move.needs_enemy()) and unit.focus >= CombatMath.focus_cost(move)
		var tint: Color = Color.WHITE if usable else Color(1.0, 0.55, 0.55, 0.8)
		if _slots[i].modulate != tint:
			_slots[i].modulate = tint


## Covers the lower `ratio` of a slot; it drains downwards.
func _sweep(rect: ColorRect, ratio: float) -> void:
	rect.size.y = (SLOT_SIZE.y - 4.0) * ratio
	rect.position.y = (SLOT_SIZE.y - 4.0) - rect.size.y


## Every press brightens its slot's border for a moment, also a refused one: the key arrived.
func _on_ability_pressed(index: int, result: WorldCombat.Press) -> void:
	if index >= 0 and index < SLOTS:
		_pressed_left[index] = PRESSED_SECONDS
		_slot_styles[index].border_color = Color.WHITE
	if log_presses:
		var move: MoveData = combat.unit.moves[index] if combat.unit != null and index >= 0 and index < combat.unit.moves.size() else null
		_log_line("%d %s: %s" % [index + 1, move.display_name if move != null else "-", WorldCombat.Press.find_key(result)])


func _on_key_lost(index: int, focus: String) -> void:
	if log_presses:
		_log_line("%d: KEY SWALLOWED, focus on %s" % [index + 1, focus])


func _log_line(text: String) -> void:
	var line: String = "%.2fs  %s" % [Time.get_ticks_msec() / 1000.0, text]
	print("PRESS ", line)
	_log_lines.append(line)
	if _log_lines.size() > LOG_LINES:
		_log_lines.remove_at(0)
	_log_label.text = "\n".join(_log_lines)


func _update_cast(unit: CombatUnit) -> void:
	if combat.orb_item != null:
		cast_bar.visible = true
		cast_bar.value = 1.0 - combat.orb_left / CombatConfig.ORB_CAST
		return
	if unit.is_casting():
		if not cast_bar.visible or _cast_label.text != unit.moves[unit.cast_index].display_name:
			_cast_label.text = unit.moves[unit.cast_index].display_name
		cast_bar.visible = true
		cast_bar.value = 1.0 - unit.cast_left / maxf(unit.cast_total, 0.001)
		return
	cast_bar.visible = false
