class_name DebugPanel
extends ModalUI
## Dev/test panel. Toggle with F1 or the ` (backtick) key while exploring.
## Lets you skip the grind: tokens, pity, healing, forced battles, grant any creature.

const TOKEN_GRANT: int = 100

var _picker: OptionButton
var _creatures: Array[CreatureData] = []
var _status: Label


func _build_ui() -> void:
	var dim := UIKit.make_dim_overlay()
	add_child(dim)
	var center := UIKit.make_center_container()
	dim.add_child(center)
	var panel := UIKit.make_panel(Color(0.08, 0.1, 0.14, 0.98))
	center.add_child(panel)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	root.custom_minimum_size = Vector2(420.0, 0.0)
	panel.add_child(root)

	root.add_child(UIKit.make_label("DEBUG PANEL", 24, Color(0.5, 0.9, 1.0), true))
	_status = UIKit.make_label("", 14, Color(0.8, 0.8, 0.85), true)
	root.add_child(_status)

	_add_button(root, "+%d tokens" % TOKEN_GRANT, _on_add_tokens)
	_add_button(root, "Set pity to 49 (next pull = Legendary)", _on_pity_49)
	_add_button(root, "Reset pity to 0", _on_pity_0)
	_add_button(root, "Heal whole roster", _on_heal)
	_add_button(root, "Start random wild battle (Lv5)", _on_wild_battle)

	var grant_row := HBoxContainer.new()
	grant_row.add_theme_constant_override("separation", 8)
	root.add_child(grant_row)
	_picker = OptionButton.new()
	_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_picker.focus_mode = Control.FOCUS_NONE
	grant_row.add_child(_picker)
	var grant := UIKit.make_button("Grant", Vector2(90.0, 40.0))
	grant.pressed.connect(_on_grant)
	grant_row.add_child(grant)

	_add_button(root, "Grant 8 random creatures (new species)", _on_grant_eight)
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


func _on_opened() -> void:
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
	_status.text = "Tokens %d  |  Pity %d/%d  |  Roster %d  |  Pulls %d" % [
		GameManager.get_tokens(), GameManager.get_pity(), GachaSystem.PITY_LIMIT,
		GameManager.get_roster().size(), GameManager.save_data.total_pulls
	]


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


func _on_save() -> void:
	GameManager.save_game()
	GameManager.toast("Saved.")


func _on_wipe() -> void:
	GameManager.delete_save_and_restart()
	GameManager.toast("Save wiped.")
	_refresh_status()
