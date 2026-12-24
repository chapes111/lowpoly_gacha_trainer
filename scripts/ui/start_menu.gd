class_name StartMenu
extends ModalUI
## Boot menu and in-game pause menu.
## - BOOT: shown when the game starts, before the player can move. Continue (only if a save was loaded),
##   New Game / Start, Settings, Controls. Esc does not close it.
## - PAUSE: Esc in game with nothing else open (and the mouse not captured). Resume, Settings, Controls,
##   Replay tutorial, New Game.
## Any button press is the user gesture browsers need before audio may start.
## New Game (with a save) asks first, then wipes the save and reloads the world; a session flag on
## GameManager keeps this menu from showing again after that reload.

enum Mode { BOOT, PAUSE }

const GAME_TITLE: String = "Lowpoly Gacha Trainer"
const WELCOME_TEXT: String = "Welcome, trainer! Try the tavern slots and the summoning shrine."

## Tests turn this off so scene tests start straight in the world.
static var show_on_boot: bool = true
## How New Game restarts the world. Empty = reload the current scene. Tests swap in their own.
static var reload_hook: Callable = Callable()

var mode: Mode = Mode.BOOT
## True while CombatWarmup runs behind the boot menu: Continue / New Game wait (at most CombatWarmup.CAP_SECONDS).
var preparing: bool = false
var title_label: Label
var continue_button: Button
var resume_button: Button
var new_game_button: Button
var settings_button: Button
var controls_button: Button
var replay_button: Button
var confirm_box: VBoxContainer
var confirm_yes: Button
var confirm_no: Button
var _main_box: VBoxContainer


func _ready() -> void:
	super._ready()
	layer = 30
	add_to_group(&"start_menu")
	if show_on_boot and not GameManager.suppress_start_menu_once:
		open_boot.call_deferred()
	else:
		GameManager.suppress_start_menu_once = false
		_welcome.call_deferred()


func _build_ui() -> void:
	var dim := UIKit.make_dim_overlay(Color(0.03, 0.02, 0.05, 0.72))
	add_child(dim)
	var center := UIKit.make_center_container()
	dim.add_child(center)
	var panel := UIKit.make_panel()
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	col.custom_minimum_size = Vector2(420.0, 0.0)
	panel.add_child(col)
	title_label = UIKit.make_label(GAME_TITLE, 36, UIKit.COLOR_GOLD, true)
	title_label.add_theme_color_override("font_outline_color", Color(0.15, 0.08, 0.0))
	title_label.add_theme_constant_override("outline_size", 8)
	col.add_child(title_label)

	_main_box = VBoxContainer.new()
	_main_box.add_theme_constant_override("separation", 10)
	col.add_child(_main_box)
	continue_button = _add_button(_main_box, "Continue", _on_continue)
	resume_button = _add_button(_main_box, "Resume", _on_continue)
	new_game_button = _add_button(_main_box, "New Game", _on_new_game)
	settings_button = _add_button(_main_box, "Settings", _on_settings)
	controls_button = _add_button(_main_box, "Controls", _on_controls)
	replay_button = _add_button(_main_box, "Replay tutorial", _on_replay)

	confirm_box = VBoxContainer.new()
	confirm_box.add_theme_constant_override("separation", 10)
	confirm_box.visible = false
	col.add_child(confirm_box)
	var warn := UIKit.make_label("Start over? Your tokens, creatures and items will be erased.", 18, Color(1.0, 0.75, 0.6), true)
	warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	warn.custom_minimum_size = Vector2(400.0, 0.0)
	confirm_box.add_child(warn)
	confirm_yes = _add_button(confirm_box, "Erase and start over", _on_confirm_new_game)
	confirm_no = _add_button(confirm_box, "Cancel", _on_cancel_new_game)


func _add_button(parent: Control, text: String, action: Callable) -> Button:
	var button := UIKit.make_button(text, Vector2(0.0, 46.0))
	button.add_theme_font_size_override("font_size", 20)
	button.pressed.connect(AudioManager.ensure_music)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func open_boot() -> void:
	_open_as(Mode.BOOT)
	_prepare()


## Compiles the first fight's shaders behind the menu. The buttons come back when it is done or at the cap,
## whichever is first, so a slow (or stuck) warm-up can never lock the menu. The clock starts once the world
## has drawn: its own first frame can freeze a browser for many seconds, before this menu is even visible.
func _prepare() -> void:
	if CombatWarmup.done or not CombatWarmup.enabled:
		return
	_set_preparing(true)
	for i: int in 2:
		await get_tree().process_frame
	_release_at_cap()
	await CombatWarmup.run(get_viewport().get_camera_3d())
	if is_inside_tree():
		_set_preparing(false)


func _release_at_cap() -> void:
	var started: int = CombatWarmup.clock_ms()
	while preparing and CombatWarmup.clock_ms() - started < CombatWarmup.CAP_SECONDS * 1000.0:
		await get_tree().process_frame
		if not is_inside_tree():
			return
	_set_preparing(false)


func _set_preparing(on: bool) -> void:
	if on == preparing:
		return
	preparing = on
	var label: String = "Preparing..."
	for button: Button in [continue_button, new_game_button]:
		button.disabled = on
		if on:
			button.set_meta(&"label", button.text)
		button.text = label if on else String(button.get_meta(&"label"))


func open_pause() -> void:
	_open_as(Mode.PAUSE)


func _open_as(new_mode: Mode) -> void:
	if is_open:
		return
	mode = new_mode
	var boot: bool = mode == Mode.BOOT
	can_close = not boot
	var has_save: bool = GameManager.loaded_existing_save
	continue_button.visible = boot and has_save
	resume_button.visible = not boot
	replay_button.visible = not boot
	# Without a save there is nothing to erase: the boot menu just starts the fresh game.
	new_game_button.text = "New Game" if (has_save or not boot) else "Start"
	_show_confirm(false)
	open()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"ui_cancel"):
		return
	if is_open:
		if confirm_box.visible:
			_show_confirm(false)
		elif can_close:
			close()
		get_viewport().set_input_as_handled()
	elif _can_pause():
		open_pause()
		get_viewport().set_input_as_handled()


## Esc opens the pause menu only with nothing else open, the mouse not captured (that Esc only
## frees the mouse) and no summon cinematic playing.
func _can_pause() -> bool:
	if GameManager.is_input_locked:
		return false
	var player := get_tree().get_first_node_in_group(&"player") as PlayerController
	if player != null:
		var rig := player.get_node_or_null(^"CameraRig") as CameraRig
		if rig != null and rig.is_mouse_look():
			return false
	for shrine: Node in get_tree().get_nodes_in_group(&"gacha_shrine"):
		var cine: SummonCinematic = (shrine as GachaShrine).get_cinematic()
		if cine != null and cine.is_playing():
			return false
	return true


func _show_confirm(on: bool) -> void:
	confirm_box.visible = on
	_main_box.visible = not on


func _on_continue() -> void:
	_close_menu()


func _on_new_game() -> void:
	if GameManager.test_mode:
		GameManager.toast("End the party test first (F1).")
		return
	if mode == Mode.BOOT and not GameManager.loaded_existing_save:
		_close_menu()  # the fresh game GameManager made at boot is the new game
	else:
		_show_confirm(true)


func _on_cancel_new_game() -> void:
	_show_confirm(false)


func _on_confirm_new_game() -> void:
	if GameManager.test_mode:
		return
	GameManager.delete_save_and_restart()
	GameManager.save_game()
	GameManager.loaded_existing_save = true
	GameManager.suppress_start_menu_once = true
	can_close = true
	close()
	if reload_hook.is_valid():
		reload_hook.call()
	else:
		get_tree().reload_current_scene()


func _on_settings() -> void:
	var panel := get_tree().get_first_node_in_group(&"settings_panel") as SettingsPanel
	if panel != null:
		panel.open()


func _on_controls() -> void:
	var panel := get_tree().get_first_node_in_group(&"controls_panel") as ControlsPanel
	if panel != null:
		panel.open()


func _on_replay() -> void:
	GameManager.replay_tutorial()
	GameManager.toast("Tutorial restarted. Follow the goals under your stats.")
	_close_menu()


func _close_menu() -> void:
	var was_boot: bool = mode == Mode.BOOT
	can_close = true
	close()
	if was_boot:
		_welcome()


func _welcome() -> void:
	if not GameManager.is_tutorial_active():
		GameManager.toast(WELCOME_TEXT)
