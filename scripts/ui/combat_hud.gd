class_name CombatHUD
extends CanvasLayer
## World-combat overlay (code-built with UIKit; in group "hud" so the summon cinematic hides it):
## - target frame (top centre): name, "Lv N" coloured by level difference, HP bar, the target's cast bar
## - creature frame (bottom left of the hotbar): name, level, HP and Focus bars
## - hotbar (bottom centre): 6 slots with key, move name, focus cost, cooldown sweep and a thin GCD sweep;
##   tinted when out of range or short of focus
## - cast bar (lower middle): the creature's ability cast or the orb throw
## - notice line ("Out of range", "Not enough focus", ...)
## Shown while the creature is possessed or a target is selected. Text changes only when its value does.

const SLOTS: int = 6
const SLOT_SIZE: Vector2 = Vector2(78.0, 64.0)
const NOTICE_SECONDS: float = 1.6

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
var _creature_name: Label
var _creature_hp: ProgressBar
var _creature_hp_text: Label
var _focus: ProgressBar
var _cast_label: Label
var _slots: Array[PanelContainer] = []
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
	_build_cast_bar()
	notice_label = UIKit.make_label("", 20, Color(1.0, 0.45, 0.35), true)
	notice_label.add_theme_color_override("font_outline_color", Color.BLACK)
	notice_label.add_theme_constant_override("outline_size", 6)
	notice_label.set_anchors_preset(Control.PRESET_CENTER)
	notice_label.offset_left = -300.0
	notice_label.offset_right = 300.0
	notice_label.offset_top = -170.0
	notice_label.offset_bottom = -140.0
	notice_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(notice_label)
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
	target_frame.visible = false


func _build_hotbar() -> void:
	hotbar = HBoxContainer.new()
	hotbar.name = "Hotbar"
	hotbar.add_theme_constant_override("separation", 6)
	hotbar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	var width: float = SLOTS * SLOT_SIZE.x + (SLOTS - 1) * 6.0
	hotbar.offset_left = -width * 0.5
	hotbar.offset_right = width * 0.5
	hotbar.offset_top = -SLOT_SIZE.y - 14.0
	hotbar.offset_bottom = -14.0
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
		var cd := ColorRect.new()
		cd.color = Color(0.0, 0.0, 0.0, 0.6)
		cd.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cd.size = Vector2(SLOT_SIZE.x - 4.0, 0.0)
		box.add_child(cd)
		var gcd := ColorRect.new()
		gcd.color = Color(0.0, 0.0, 0.0, 0.35)
		gcd.mouse_filter = Control.MOUSE_FILTER_IGNORE
		gcd.size = Vector2(0.0, 4.0)
		gcd.position = Vector2(0.0, SLOT_SIZE.y - 8.0)
		box.add_child(gcd)
		var secs := UIKit.make_label("", 20, Color.WHITE, true)
		secs.add_theme_color_override("font_outline_color", Color.BLACK)
		secs.add_theme_constant_override("outline_size", 5)
		secs.position = Vector2(0.0, 16.0)
		secs.size = Vector2(SLOT_SIZE.x - 4.0, 28.0)
		box.add_child(secs)
		_slots.append(slot)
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
	creature_frame.offset_top = -SLOT_SIZE.y - 30.0
	creature_frame.offset_bottom = -14.0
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
	if unit == null:
		return
	_creature_name.text = "%s  Lv %d" % [unit.inst.get_display_name(), unit.inst.level]
	for i: int in SLOTS:
		var has: bool = i < unit.moves.size()
		_slots[i].visible = has
		if has:
			var move: MoveData = unit.moves[i]
			_slot_names[i].text = move.display_name
			var cost: int = roundi(CombatMath.focus_cost(move))
			_slot_costs[i].text = str(cost) if cost > 0 else ""
	_on_target_changed(combat.target)


func _on_target_changed(mob: WildMob) -> void:
	target_frame.visible = mob != null
	if mob == null:
		return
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
	for part: Control in [root, target_frame, creature_frame, hotbar, cast_bar, _target_cast]:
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
	if _notice_left > 0.0:
		_notice_left -= delta
		notice_label.modulate.a = clampf(_notice_left / 0.4, 0.0, 1.0)
	var unit: CombatUnit = combat.unit
	var show: bool = unit != null and (combat.state == WorldCombat.State.POSSESSED or combat.target != null)
	root.visible = show or _notice_left > 0.0
	hotbar.visible = show
	creature_frame.visible = show
	if not show:
		cast_bar.visible = false
		return
	_update_creature(unit)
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


func _update_target() -> void:
	var mob: WildMob = combat.target
	if mob == null or mob.unit == null:
		return
	_target_hp.value = mob.unit.hp_ratio()
	var casting: bool = mob.unit.is_casting()
	_target_cast.visible = casting
	if casting:
		_target_cast.value = 1.0 - mob.unit.cast_left / maxf(mob.unit.cast_total, 0.001)


func _update_hotbar(unit: CombatUnit) -> void:
	var gcd_ratio: float = unit.gcd_left / CombatConfig.GCD
	var in_reach: bool = true
	var mob: WildMob = combat.target
	var facing: bool = mob == null or combat.is_facing_target()
	for i: int in mini(SLOTS, unit.moves.size()):
		var move: MoveData = unit.moves[i]
		var total: float = CombatMath.cooldown(move)
		var left: float = unit.cooldowns[i]
		var ratio: float = clampf(left / total, 0.0, 1.0) if total > 0.0 else 0.0
		var cd: ColorRect = _slot_cd[i]
		cd.size.y = (SLOT_SIZE.y - 4.0) * ratio
		cd.position.y = (SLOT_SIZE.y - 4.0) - cd.size.y
		_slot_gcd[i].size.x = (SLOT_SIZE.x - 4.0) * gcd_ratio
		var secs: int = ceili(left) if left > 0.0 else 0
		if secs != _slot_shown_secs[i]:
			_slot_shown_secs[i] = secs
			_slot_secs[i].text = str(secs) if secs > 0 else ""
		if mob != null:
			in_reach = combat.avatar.global_position.distance_to(mob.global_position) <= CombatMath.ability_range(move, unit.inst)
		var usable: bool = in_reach and facing and unit.focus >= CombatMath.focus_cost(move)
		var tint: Color = Color.WHITE if usable else Color(1.0, 0.55, 0.55, 0.8)
		if _slots[i].modulate != tint:
			_slots[i].modulate = tint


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
