class_name SlotMachineUI
extends ModalUI
## 3-reel slot machine overlay. Result is rolled up-front (so closing mid-spin can't dodge a loss),
## then the reels are animated and the payout is credited when the last reel stops.
## Reels are 3D drums (SlotReels3D) when USE_3D_REELS is on and they build; otherwise 2D labels.

signal spin_started
signal spin_finished(result: SlotMachineLogic.SpinResult)

const BETS: Array[int] = [10, 20, 50, 100]
const REEL_STOP_TIMES: Array[float] = [0.7, 1.2, 1.7]
const REEL_TICK: float = 0.06
const USE_3D_REELS: bool = true

## Tests flip this to exercise the 2D fallback.
static var force_2d: bool = false

## Test/debug hook: if set, the next spin uses these symbols instead of a random roll (payout rules unchanged).
var forced_reels: Array[int] = []
var last_result: SlotMachineLogic.SpinResult = null
var _reels_3d: SlotReels3D = null
var _reels_box_2d: HBoxContainer

var _bet_index: int = 0
var _spinning: bool = false

var _tokens_label: Label
var _bet_label: Label
var _message_label: Label
var _spin_button: Button
var _bet_down_button: Button
var _bet_up_button: Button
var _close_button: Button
var _reel_labels: Array[Label] = []
var _reel_styles: Array[StyleBoxFlat] = []


func _build_ui() -> void:
	var dim := UIKit.make_dim_overlay()
	add_child(dim)
	var center := UIKit.make_center_container()
	dim.add_child(center)
	var panel := UIKit.make_panel(Color(0.2, 0.08, 0.07, 0.98))
	center.add_child(panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	panel.add_child(root)

	root.add_child(UIKit.make_label("GOBLIN'S GOLD SLOTS", 30, UIKit.COLOR_GOLD, true))
	_tokens_label = UIKit.make_label("", 20, Color.WHITE, true)
	root.add_child(_tokens_label)

	var reels_box := HBoxContainer.new()
	reels_box.alignment = BoxContainer.ALIGNMENT_CENTER
	reels_box.add_theme_constant_override("separation", 12)
	root.add_child(reels_box)
	_reels_box_2d = reels_box
	for i: int in SlotMachineLogic.REEL_COUNT:
		var reel_panel := PanelContainer.new()
		reel_panel.custom_minimum_size = Vector2(150.0, 130.0)
		var style := UIKit.make_flat_style(Color(0.15, 0.15, 0.18), 8)
		style.set_border_width_all(3)
		style.border_color = UIKit.COLOR_BORDER
		reel_panel.add_theme_stylebox_override("panel", style)
		var label := UIKit.make_label("?", 26, Color.WHITE, true)
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.size_flags_vertical = Control.SIZE_EXPAND_FILL
		reel_panel.add_child(label)
		reels_box.add_child(reel_panel)
		_reel_labels.append(label)
		_reel_styles.append(style)

	if USE_3D_REELS and not force_2d:
		var reels := SlotReels3D.new()
		reels.name = "Reels3D"
		reels.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		root.add_child(reels)
		root.move_child(reels, reels_box.get_index())
		if reels.build():
			_reels_3d = reels
			reels_box.visible = false
		else:
			push_warning("SlotMachineUI: 3D reels failed to build; using 2D reels.")
			reels.queue_free()

	_message_label = UIKit.make_label("Pull the lever!", 20, UIKit.COLOR_GOLD, true)
	_message_label.custom_minimum_size = Vector2(0.0, 30.0)
	root.add_child(_message_label)

	var bet_box := HBoxContainer.new()
	bet_box.alignment = BoxContainer.ALIGNMENT_CENTER
	bet_box.add_theme_constant_override("separation", 12)
	root.add_child(bet_box)
	_bet_down_button = UIKit.make_button("-", Vector2(48.0, 42.0))
	_bet_down_button.pressed.connect(_change_bet.bind(-1))
	bet_box.add_child(_bet_down_button)
	_bet_label = UIKit.make_label("", 22, Color.WHITE, true)
	_bet_label.custom_minimum_size = Vector2(150.0, 0.0)
	bet_box.add_child(_bet_label)
	_bet_up_button = UIKit.make_button("+", Vector2(48.0, 42.0))
	_bet_up_button.pressed.connect(_change_bet.bind(1))
	bet_box.add_child(_bet_up_button)

	var action_box := HBoxContainer.new()
	action_box.alignment = BoxContainer.ALIGNMENT_CENTER
	action_box.add_theme_constant_override("separation", 16)
	root.add_child(action_box)
	_spin_button = UIKit.make_button("SPIN", Vector2(180.0, 50.0))
	_spin_button.pressed.connect(_on_spin_pressed)
	action_box.add_child(_spin_button)
	_close_button = UIKit.make_button("Leave", Vector2(120.0, 50.0))
	_close_button.pressed.connect(close)
	action_box.add_child(_close_button)

	root.add_child(HSeparator.new())
	var paytable := UIKit.make_label(
		"\n".join(SlotMachineLogic.paytable_lines()), 14, Color(0.85, 0.85, 0.85), true
	)
	root.add_child(paytable)

	GameManager.tokens_changed.connect(_refresh_tokens)
	_refresh_tokens(GameManager.get_tokens())
	_refresh_bet()
	var start: Array[int] = []
	for i: int in SlotMachineLogic.REEL_COUNT:
		_set_reel(i, i * 2)
		start.append(i * 2)
	if _reels_3d != null:
		_reels_3d.show_symbols(start)


func _on_closed() -> void:
	if _reels_3d != null:
		_reels_3d.clear_glow()
		_reels_3d.set_active(false)


func _on_opened() -> void:
	if _reels_3d != null:
		_reels_3d.set_active(true)
	_message_label.text = "Pull the lever!"
	_refresh_tokens(GameManager.get_tokens())


func _change_bet(direction: int) -> void:
	if _spinning:
		return
	_bet_index = clampi(_bet_index + direction, 0, BETS.size() - 1)
	_refresh_bet()


func _on_spin_pressed() -> void:
	if _spinning:
		return
	var bet: int = BETS[_bet_index]
	if not GameManager.spend_tokens(bet):
		_message_label.text = "Not enough tokens! Win some in the wild."
		return
	_spinning = true
	can_close = false
	_set_controls_enabled(false)
	_message_label.text = "Spinning..."

	var result: SlotMachineLogic.SpinResult
	if forced_reels.size() == SlotMachineLogic.REEL_COUNT:
		result = SlotMachineLogic.evaluate(forced_reels.duplicate(), bet)
		forced_reels.clear()
	else:
		result = SlotMachineLogic.spin(bet)
	last_result = result
	spin_started.emit()
	if _reels_3d != null:
		await _reels_3d.spin_to(result.reels, REEL_STOP_TIMES)
	else:
		await _animate_reels(result.reels)

	if result.payout > 0:
		GameManager.add_tokens(result.payout)
	_message_label.text = _describe_result(result)
	_play_result_feedback(result)
	GameManager.save_game()

	_spinning = false
	can_close = true
	_set_controls_enabled(true)
	spin_finished.emit(result)


func _animate_reels(final_reels: Array[int]) -> void:
	var elapsed: float = 0.0
	var last_stop: float = REEL_STOP_TIMES[REEL_STOP_TIMES.size() - 1]
	while elapsed < last_stop:
		await get_tree().create_timer(REEL_TICK).timeout
		elapsed += REEL_TICK
		for i: int in SlotMachineLogic.REEL_COUNT:
			if elapsed >= REEL_STOP_TIMES[i]:
				_set_reel(i, final_reels[i])
			else:
				_set_reel(i, randi() % SlotMachineLogic.SYMBOL_COUNT)
	for i: int in SlotMachineLogic.REEL_COUNT:
		_set_reel(i, final_reels[i])


## The 3D reels, or null when the 2D fallback is in use.
func get_reels_3d() -> SlotReels3D:
	return _reels_3d


func is_spinning() -> bool:
	return _spinning


func _set_reel(index: int, symbol: int) -> void:
	_reel_labels[index].text = SlotMachineLogic.LABELS[symbol]
	_reel_styles[index].bg_color = (SlotMachineLogic.COLORS[symbol] as Color).darkened(0.35)


## Win/loss sound for the result kind, a coin chime on any payout, and the winning reels glow
## (3D reels only: a pair is the first two reels, a triple or jackpot all three).
func _play_result_feedback(result: SlotMachineLogic.SpinResult) -> void:
	var winners: Array[int] = []
	var color := Color(1.0, 0.85, 0.3)
	match result.kind:
		&"jackpot":
			AudioManager.play_sfx(&"jackpot")
			winners = [0, 1, 2]
			color = Color(1.0, 0.35, 0.2)
		&"triple":
			AudioManager.play_sfx(&"win_big")
			winners = [0, 1, 2]
		&"pair":
			AudioManager.play_sfx(&"win_small")
			winners = [0, 1]
		_:
			AudioManager.play_sfx(&"lose", -4.0)
	if result.payout > 0:
		AudioManager.play_sfx(&"coin", -3.0)
	if _reels_3d != null and not winners.is_empty():
		_reels_3d.glow(winners, color)


func _describe_result(result: SlotMachineLogic.SpinResult) -> String:
	match result.kind:
		&"jackpot":
			return "JACKPOT!!! +%d tokens" % result.payout
		&"triple":
			return "Triple %s! +%d tokens" % [SlotMachineLogic.LABELS[result.symbol], result.payout]
		&"pair":
			return "A pair - %d tokens back." % result.payout
		_:
			return "No luck. Try again!"


func _set_controls_enabled(enabled: bool) -> void:
	_spin_button.disabled = not enabled
	_close_button.disabled = not enabled
	_bet_down_button.disabled = not enabled
	_bet_up_button.disabled = not enabled


func _refresh_tokens(amount: int) -> void:
	_tokens_label.text = "Tokens: %d" % amount


func _refresh_bet() -> void:
	_bet_label.text = "Bet: %d" % BETS[_bet_index]
