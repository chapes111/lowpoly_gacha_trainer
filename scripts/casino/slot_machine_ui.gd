class_name SlotMachineUI
extends ModalUI
## 3-reel slot machine overlay. Result is rolled up-front (so closing mid-spin can't dodge a loss),
## then the reels are animated and the payout is credited when the last reel stops.
## Reels are 3D drums (SlotReels3D) when USE_3D_REELS is on and they build; otherwise 2D labels.
## Teasing: when reels 1 and 2 match, reel 3 stops later (TEASE_EXTRA) and slows down gradually.
## It only changes timing and effects: the result is rolled before the reels move, payouts are untouched.
## Triples and jackpots print one "SlotFX" line (frame times from SPIN to the end of the celebration).

signal spin_started
signal spin_finished(result: SlotMachineLogic.SpinResult)

const BETS: Array[int] = [10, 20, 50, 100]
const REEL_STOP_TIMES: Array[float] = [0.7, 1.2, 1.7]
const REEL_TICK: float = 0.06
const USE_3D_REELS: bool = true
## Extra seconds before reel 3 stops, by tease level (0 none, 1 low pair, 2 Orb/Gem/Seven pair).
const TEASE_EXTRA: Array[float] = [0.0, 1.0, 1.6]
const HIGH_TEASE_SYMBOLS: Array[int] = [SlotMachineLogic.Symbol.ORB, SlotMachineLogic.Symbol.GEM, SlotMachineLogic.Symbol.SEVEN]

## Tests flip this to exercise the 2D fallback.
static var force_2d: bool = false

## Test/debug hook: if set, the next spin uses these symbols instead of a random roll (payout rules unchanged).
var forced_reels: Array[int] = []
var last_result: SlotMachineLogic.SpinResult = null
var _reels_3d: SlotReels3D = null
var _reels_box_2d: HBoxContainer

## The last SlotFX report line (for tests and the console).
var last_fx_report: String = ""
var _bet_index: int = 0
var _fx_kind: StringName = &""
var _fx_end_msec: int = 0
var _fx_frames: int = 0
var _fx_time: float = 0.0
var _fx_worst: float = 0.0
var _fx_peak_sparks: int = 0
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
		_reels_3d.stop_fx()
		_reels_3d.set_active(false)
	_finish_fx_report()


func _on_opened() -> void:
	if _reels_3d != null:
		_reels_3d.set_active(true)
	_message_label.text = "Pull the lever!"
	_refresh_tokens(GameManager.get_tokens())
	GameManager.emit_event(&"slots_opened")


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
	AudioManager.play_sfx(&"lever", -3.0)
	_start_fx_report(result.kind)
	var stop_times: Array[float] = stop_times_for(result.reels)
	if _reels_3d != null:
		_reels_3d.pull_lever()
		await _reels_3d.spin_to(result.reels, stop_times, 1.0, tease_level(result.reels))
	else:
		await _animate_reels(result.reels, stop_times)

	if result.payout > 0:
		GameManager.add_tokens(result.payout)
	_message_label.text = _describe_result(result)
	_play_result_feedback(result)
	GameManager.save_game()

	_spinning = false
	can_close = true
	_set_controls_enabled(true)
	spin_finished.emit(result)


## 0 = no tease; 1 = reels 1 and 2 match on a low symbol; 2 = they match on Orb, Gem or Seven.
## Depends only on the already-rolled reels, so it can never change a result or a payout.
static func tease_level(reels: Array[int]) -> int:
	if reels.size() < 2 or reels[0] != reels[1]:
		return 0
	return 2 if reels[0] in HIGH_TEASE_SYMBOLS else 1


## Per-reel stop times for this result: REEL_STOP_TIMES, with reel 3 later when teasing.
static func stop_times_for(reels: Array[int]) -> Array[float]:
	var times: Array[float] = REEL_STOP_TIMES.duplicate()
	times[times.size() - 1] += TEASE_EXTRA[tease_level(reels)]
	return times


func _animate_reels(final_reels: Array[int], stop_times: Array[float]) -> void:
	var elapsed: float = 0.0
	var last_stop: float = stop_times[stop_times.size() - 1]
	while elapsed < last_stop:
		await get_tree().create_timer(REEL_TICK).timeout
		elapsed += REEL_TICK
		for i: int in SlotMachineLogic.REEL_COUNT:
			if elapsed >= stop_times[i]:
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
	var duration: float = 0.0
	if _reels_3d != null:
		duration = _reels_3d.celebrate(result.kind, winners, color)
	_fx_end_msec = Time.get_ticks_msec() + int(duration * 1000.0)


# --- SlotFX frame report ------------------------------------------------------

func _start_fx_report(kind: StringName) -> void:
	_fx_kind = kind if kind == &"jackpot" or kind == &"triple" else &""
	_fx_end_msec = 0
	_fx_frames = 0
	_fx_time = 0.0
	_fx_worst = 0.0
	_fx_peak_sparks = 0
	set_process(_fx_kind != &"")


func _process(delta: float) -> void:
	if _fx_kind == &"":
		set_process(false)
		return
	_fx_frames += 1
	_fx_time += delta
	_fx_worst = maxf(_fx_worst, delta)
	if _reels_3d != null:
		_fx_peak_sparks = maxi(_fx_peak_sparks, _reels_3d.live_sparks())
	if not _spinning and _fx_end_msec > 0 and Time.get_ticks_msec() >= _fx_end_msec:
		_finish_fx_report()


func _finish_fx_report() -> void:
	if _fx_kind == &"" or _fx_frames == 0:
		_fx_kind = &""
		return
	last_fx_report = "SlotFX %s: %.1f s, avg %.0f fps, worst frame %.0f ms, peak sparks %d, reduced=%s" % [
		_fx_kind, _fx_time, float(_fx_frames) / maxf(_fx_time, 0.001), _fx_worst * 1000.0, _fx_peak_sparks,
		str(FxSettings.is_reduced())]
	print(last_fx_report)
	_fx_kind = &""
	set_process(false)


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
