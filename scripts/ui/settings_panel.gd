class_name SettingsPanel
extends ModalUI
## Player-facing settings, opened from the start/pause menu. Holds no values of its own: every control
## reads AudioManager / FxSettings when the panel opens and writes straight back, so the F1 debug panel
## and this panel always agree. The Music slider only exists once a music track ships.

var volume_slider: HSlider
var music_slider: HSlider = null
var mute_check: CheckBox
var reduced_check: CheckBox
var skip_cine_check: CheckBox
var minimap_check: CheckBox
var rotate_check: CheckBox
var outline_check: CheckBox
var replay_button: Button


func _ready() -> void:
	super._ready()
	layer = 31
	add_to_group(&"settings_panel")
	AudioManager.settings_changed.connect(_refresh)


func _build_ui() -> void:
	var dim := UIKit.make_dim_overlay()
	add_child(dim)
	var center := UIKit.make_center_container()
	dim.add_child(center)
	var panel := UIKit.make_panel()
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	col.custom_minimum_size = Vector2(480.0, 0.0)
	panel.add_child(col)
	col.add_child(UIKit.make_label("Settings", 30, UIKit.COLOR_GOLD, true))

	volume_slider = _add_slider(col, "Volume", func(v: float) -> void: AudioManager.set_volume(AudioManager.BUS_SFX, v / 100.0))
	if AudioManager.has_music():
		music_slider = _add_slider(col, "Music", func(v: float) -> void: AudioManager.set_volume(AudioManager.BUS_MUSIC, v / 100.0))

	mute_check = _add_check(col, "Mute all sound (Shift+M)", func(on: bool) -> void:
		if on != AudioManager.is_muted():
			AudioManager.set_muted(on))
	reduced_check = _add_check(col, "Reduced effects (no sparks or flashing)", FxSettings.set_reduced)
	skip_cine_check = _add_check(col, "Skip summon cinematics", FxSettings.set_skip_summon_cinematics)
	minimap_check = _add_check(col, "Show minimap", MapSettings.set_show_minimap)
	rotate_check = _add_check(col, "Rotate minimap with the camera", MapSettings.set_rotate)
	outline_check = _add_check(col, "Outlines round characters", func(on: bool) -> void:
		FxSettings.set_outlines(on)
		PaintedLook.refresh_all(get_tree()))

	replay_button = UIKit.make_button("Replay tutorial", Vector2(0.0, 42.0))
	replay_button.pressed.connect(_on_replay)
	col.add_child(replay_button)
	var close_button := UIKit.make_button("Back", Vector2(0.0, 42.0))
	close_button.name = "BackButton"
	close_button.pressed.connect(close)
	col.add_child(close_button)


func _add_slider(parent: Control, text: String, on_change: Callable) -> HSlider:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)
	var label := UIKit.make_label(text, 18)
	label.custom_minimum_size = Vector2(110.0, 0.0)
	row.add_child(label)
	var slider := HSlider.new()
	slider.name = "%sSlider" % text
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 5.0
	slider.focus_mode = Control.FOCUS_NONE
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.value_changed.connect(on_change)
	row.add_child(slider)
	return slider


func _add_check(parent: Control, text: String, on_toggle: Callable) -> CheckBox:
	var check := CheckBox.new()
	check.text = text
	check.focus_mode = Control.FOCUS_NONE
	check.add_theme_font_size_override("font_size", 18)
	check.toggled.connect(on_toggle)
	parent.add_child(check)
	return check


func _on_opened() -> void:
	_refresh()


## Re-reads every value from the stores (never from a copy of our own).
func _refresh() -> void:
	volume_slider.set_value_no_signal(AudioManager.get_volume(AudioManager.BUS_SFX) * 100.0)
	if music_slider != null:
		music_slider.set_value_no_signal(AudioManager.get_volume(AudioManager.BUS_MUSIC) * 100.0)
	mute_check.set_pressed_no_signal(AudioManager.is_muted())
	reduced_check.set_pressed_no_signal(FxSettings.is_reduced())
	skip_cine_check.set_pressed_no_signal(FxSettings.skips_summon_cinematics())
	minimap_check.set_pressed_no_signal(MapSettings.shows_minimap())
	rotate_check.set_pressed_no_signal(MapSettings.rotates())
	outline_check.set_pressed_no_signal(FxSettings.outlines())


func _on_replay() -> void:
	GameManager.replay_tutorial()
	GameManager.toast("Tutorial restarted. Follow the goals under your stats.")
	close()
	var menu := get_tree().get_first_node_in_group(&"start_menu") as StartMenu
	if menu != null and menu.is_open and menu.can_close:
		menu.close()
