class_name GachaUI
extends ModalUI
## Summoning shrine overlay: x1 / x10 pulls, pity display, free team heal, roster viewer.

const REVEAL_DELAY: float = 0.16

## Set by GachaShrine. Plays after the pulls are resolved and saved; null = rows only.
var cinematic: SummonCinematic = null
## Tests raise this to run the cinematic faster.
var cinematic_speed: float = 1.0
## The pulls of the last summon, in order (tests compare the rows against them).
var last_results: Array[GachaSystem.PullResult] = []
var _skip_check: CheckBox

var _busy: bool = false
var _tokens_label: Label
var _pity_label: Label
var _pity_bar: ProgressBar
var _message_label: Label
var _results_box: VBoxContainer
var _buttons: Array[Button] = []
var _close_button: Button


func _build_ui() -> void:
	var dim := UIKit.make_dim_overlay()
	add_child(dim)
	var center := UIKit.make_center_container()
	dim.add_child(center)
	var panel := UIKit.make_panel(Color(0.1, 0.08, 0.16, 0.98))
	center.add_child(panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	root.custom_minimum_size = Vector2(560.0, 0.0)
	panel.add_child(root)

	root.add_child(UIKit.make_label("SHRINE OF SUMMONING", 30, Color(0.85, 0.7, 1.0), true))
	_tokens_label = UIKit.make_label("", 20, Color.WHITE, true)
	root.add_child(_tokens_label)
	root.add_child(UIKit.make_label(GachaSystem.rates_text(), 14, Color(0.8, 0.8, 0.85), true))

	_pity_bar = ProgressBar.new()
	_pity_bar.min_value = 0.0
	_pity_bar.max_value = float(GachaSystem.PITY_LIMIT)
	_pity_bar.show_percentage = false
	_pity_bar.custom_minimum_size = Vector2(0.0, 18.0)
	root.add_child(_pity_bar)
	_pity_label = UIKit.make_label("", 15, UIKit.COLOR_GOLD, true)
	root.add_child(_pity_label)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0.0, 260.0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	_results_box = VBoxContainer.new()
	_results_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_results_box.add_theme_constant_override("separation", 4)
	scroll.add_child(_results_box)

	_message_label = UIKit.make_label("Offer tokens to the shrine...", 16, Color.WHITE, true)
	root.add_child(_message_label)

	var row_pull := HBoxContainer.new()
	row_pull.alignment = BoxContainer.ALIGNMENT_CENTER
	row_pull.add_theme_constant_override("separation", 12)
	root.add_child(row_pull)
	var pull1 := UIKit.make_button("Summon x1  (%d)" % GachaSystem.PULL_COST, Vector2(190.0, 48.0))
	pull1.pressed.connect(_on_pull.bind(1))
	row_pull.add_child(pull1)
	var pull10 := UIKit.make_button("Summon x10  (%d)" % (GachaSystem.PULL_COST * 10), Vector2(190.0, 48.0))
	pull10.pressed.connect(_on_pull.bind(10))
	row_pull.add_child(pull10)

	_skip_check = CheckBox.new()
	_skip_check.text = "Skip cinematics"
	_skip_check.button_pressed = FxSettings.skips_summon_cinematics()
	_skip_check.toggled.connect(FxSettings.set_skip_summon_cinematics)
	row_pull.add_child(_skip_check)

	var row_misc := HBoxContainer.new()
	row_misc.alignment = BoxContainer.ALIGNMENT_CENTER
	row_misc.add_theme_constant_override("separation", 12)
	root.add_child(row_misc)
	var roster_btn := UIKit.make_button("View Roster", Vector2(150.0, 42.0))
	roster_btn.pressed.connect(_show_roster)
	row_misc.add_child(roster_btn)
	var heal_btn := UIKit.make_button("Bless Team (free)", Vector2(170.0, 42.0))
	heal_btn.pressed.connect(_on_heal)
	row_misc.add_child(heal_btn)
	var party_btn := UIKit.make_button("Manage Party", Vector2(140.0, 42.0))
	party_btn.pressed.connect(_open_party)
	row_misc.add_child(party_btn)
	_close_button = UIKit.make_button("Leave", Vector2(110.0, 42.0))
	_close_button.pressed.connect(close)
	row_misc.add_child(_close_button)

	_buttons = [pull1, pull10, roster_btn, heal_btn, party_btn, _close_button]

	GameManager.tokens_changed.connect(_refresh_tokens)
	GameManager.pity_changed.connect(_refresh_pity)
	_refresh_tokens(GameManager.get_tokens())
	_refresh_pity(GameManager.get_pity())


func _on_opened() -> void:
	if cinematic != null:
		cinematic.warm_up()  # first open only: compiles the effect shaders now, not mid-summon
	_skip_check.set_pressed_no_signal(FxSettings.skips_summon_cinematics())
	_message_label.text = "Offer tokens to the shrine..."
	_refresh_tokens(GameManager.get_tokens())
	_refresh_pity(GameManager.get_pity())
	GameManager.emit_event(&"shrine_opened")


func _on_pull(count: int) -> void:
	if _busy:
		return
	var total_cost: int = GachaSystem.PULL_COST * count
	if not GameManager.can_afford(total_cost):
		_message_label.text = "You need %d tokens." % total_cost
		return

	_busy = true
	can_close = false
	_set_buttons_disabled(true)
	UIKit.clear_children(_results_box)
	_message_label.text = "The crystal glows..."

	# Resolve every pull immediately (state is saved), then reveal them one by one.
	var results: Array[GachaSystem.PullResult] = []
	for i: int in count:
		var result := GachaSystem.pull_once()
		if result == null:
			break
		results.append(result)
	GameManager.save_game()
	last_results = results

	# Purely visual: the results above are final. can_close stays false until the cinematic has finished.
	if cinematic != null and not results.is_empty() and not FxSettings.skips_summon_cinematics():
		cinematic.play(results, cinematic_speed)
		_emit_pull_done(results)  # committed; the cinematic is now playing, so listeners hold their effects
		if cinematic.is_playing():
			await cinematic.finished
	elif not results.is_empty():
		_emit_pull_done(results)
		var best: GachaSystem.PullResult = results[0]
		for r: GachaSystem.PullResult in results:
			if r.data.tier > best.data.tier:
				best = r
		AudioManager.play_sfx(StringName("reveal_" + CreatureData.tier_name(best.data.tier).to_lower()))

	for result: GachaSystem.PullResult in results:
		_add_result_row(result)
		await get_tree().create_timer(REVEAL_DELAY).timeout

	_message_label.text = "Summoned %d creature%s!" % [results.size(), "" if results.size() == 1 else "s"]
	_busy = false
	can_close = true
	_set_buttons_disabled(false)


## Fired as soon as the pulls are committed (before any cinematic). Listeners hold their own
## presentation until the cinematic is over.
func _emit_pull_done(results: Array[GachaSystem.PullResult]) -> void:
	if results.is_empty():
		return
	var best_tier: int = results[0].data.tier
	var any_duplicate: bool = false
	for r: GachaSystem.PullResult in results:
		best_tier = maxi(best_tier, r.data.tier)
		any_duplicate = any_duplicate or not r.is_new
	GameManager.emit_event(&"pull_done", {"count": results.size(), "best_tier": best_tier, "any_duplicate": any_duplicate})


func _add_result_row(result: GachaSystem.PullResult) -> void:
	var tier_color: Color = CreatureData.tier_color(result.data.tier)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)

	var tier_label := UIKit.make_label(
		"[%s]" % CreatureData.tier_name(result.data.tier).to_upper(), 16, tier_color
	)
	tier_label.custom_minimum_size = Vector2(120.0, 0.0)
	row.add_child(tier_label)
	row.add_child(UIKit.make_label(result.data.display_name, 18, tier_color))

	var note: String = "NEW!" if result.is_new else "Duplicate  +5%% stats (x%d)" % result.instance.duplicates
	if result.was_pity:
		note += "   PITY!"
	row.add_child(UIKit.make_label(note, 14, UIKit.COLOR_GOLD))

	_results_box.add_child(row)
	row.modulate.a = 0.0
	create_tween().tween_property(row, "modulate:a", 1.0, 0.2)


func _show_roster() -> void:
	if _busy:
		return
	UIKit.clear_children(_results_box)
	var roster := GameManager.get_roster()
	_message_label.text = "Roster: %d creatures (first %d form your party)" % [
		roster.size(), GameManager.MAX_PARTY_SIZE
	]
	for i: int in roster.size():
		var inst: CreatureInstance = roster[i]
		var color: Color = CreatureData.tier_color(inst.data.tier)
		var text: String = "%s%s  Lv%d  HP %d/%d  +%d" % [
			"* " if i < GameManager.MAX_PARTY_SIZE else "  ",
			inst.get_display_name(), inst.level, inst.current_hp, inst.get_max_hp(), inst.duplicates
		]
		_results_box.add_child(UIKit.make_label(text, 16, color))


func _on_heal() -> void:
	if _busy:
		return
	GameManager.heal_all()
	GameManager.save_game()
	_message_label.text = "A warm light restores your team."


## Closes the shrine, then opens the party screen (only one menu is ever open).
func _open_party() -> void:
	if _busy:
		return
	var party := get_tree().get_first_node_in_group(&"party_ui") as PartyUI
	if party == null:
		return
	close()
	party.open.call_deferred()


func _set_buttons_disabled(disabled: bool) -> void:
	for b: Button in _buttons:
		b.disabled = disabled


func _refresh_tokens(amount: int) -> void:
	_tokens_label.text = "Tokens: %d" % amount


func _refresh_pity(value: int) -> void:
	_pity_bar.value = float(value)
	_pity_label.text = "Pity %d / %d  -  Legendary guaranteed in %d pull%s" % [
		value,
		GachaSystem.PITY_LIMIT,
		GachaSystem.pulls_until_guarantee(),
		"" if GachaSystem.pulls_until_guarantee() == 1 else "s",
	]
