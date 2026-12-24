extends Node
## Autoload "GameManager": global economy, gacha pity, roster and save state.
## No class_name on purpose - autoloads are already global.

signal tokens_changed(new_amount: int)
signal pity_changed(new_value: int)
signal roster_changed
signal input_lock_changed(is_locked: bool)
signal wild_battle_requested(wild: CreatureInstance)
signal toast_requested(message: String)
signal inventory_changed
## The F1 party test started or ended (test_mode).
signal test_mode_changed(active: bool)
## Decoupled gameplay events (moved, shrine_opened, pull_done, battle_won, ...). Only listeners such as
## the onboarding tutorial use it; gameplay code never depends on who listens.
signal game_event(id: StringName, data: Dictionary)

const STARTER_ID: StringName = &"emberpup"
const STARTING_TOKENS: int = Economy.STARTING_TOKENS
const MAX_PARTY_SIZE: int = 6

const _KEY_BINDINGS: Dictionary = {
	&"move_forward": [KEY_W],
	&"move_back": [KEY_S],
	&"move_left": [KEY_A],
	&"move_right": [KEY_D],
	&"jump": [KEY_SPACE],
	&"interact": [KEY_E, KEY_F],
	&"party": [KEY_P],
	&"world_map": [KEY_M],
	&"controls": [KEY_H],
	&"quest_log": [KEY_L],
	&"minimap_zoom_in": [KEY_EQUAL],
	&"minimap_zoom_out": [KEY_MINUS],
	# World combat: Tab / Shift+Tab cycle targets (Shift read from the event), 1-6 hotbar, T orb.
	&"target_next": [KEY_TAB],
	&"hotbar_1": [KEY_1],
	&"hotbar_2": [KEY_2],
	&"hotbar_3": [KEY_3],
	&"hotbar_4": [KEY_4],
	&"hotbar_5": [KEY_5],
	&"hotbar_6": [KEY_6],
	&"throw_orb": [KEY_T],
	# Control the creature in slot 1-3 of the active trio.
	&"control_1": [KEY_Z],
	&"control_2": [KEY_X],
	&"control_3": [KEY_C],
}

## Bound with Shift held (checked against the exact modifiers, so plain M stays the world map).
const _SHIFT_KEY_BINDINGS: Dictionary = {
	&"mute": [KEY_M],
}

var save_data: SaveData
var _active: CreatureInstance = null
var _input_locks: int = 0
## Where save_game()/load_game() read and write. Tests point this somewhere else.
var save_path: String = SaveData.SAVE_PATH
## Session state (not saved; an autoload survives scene reloads).
## True when load_game() actually read a save file: the start menu offers Continue.
var loaded_existing_save: bool = false
## Set right before a New Game scene reload so the start menu does not show again.
var suppress_start_menu_once: bool = false
## While true, the player emits one `moved` game event on its next move input, then clears this.
## A listener (the tutorial's first goal) sets it; a plain bool check keeps the per-frame cost nil.
var watch_moves: bool = false
## The F1 party test: save_data is a throwaway copy and nothing is written to disk until end_test().
var test_mode: bool = false
## The test put its own three creatures in the party.
var test_trio: bool = false
## Set by WorldCombat while the team is party slots 1-3: the order can't change.
var team_locked: bool = false
var _kept_save: SaveData = null
var _kept_active: CreatureInstance = null

const TEST_TRIO: Array[StringName] = [&"reefclaw", &"thornstag", &"voltlynx"]
const TEST_TRIO_LEVEL: int = 20

## True while any modal UI (slots, shrine, battle) is open. Player & camera obey this.
var is_input_locked: bool:
	get:
		return _input_locks > 0


func _ready() -> void:
	_register_input_actions()
	load_game()


## Autoloads leave the tree while the game shuts down, before the renderer does: release the cached
## creature models now so they are freed while the renderer still exists (see CreatureDB.unload()).
func _exit_tree() -> void:
	CreatureDB.unload()


func _notification(what: int) -> void:
	# Also autosave when the window loses focus (tabbing over to another game / browser tab).
	match what:
		NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			if save_data != null:
				save_game()


# --- Tokens -----------------------------------------------------------------

func get_tokens() -> int:
	return save_data.tokens


func can_afford(cost: int) -> bool:
	return save_data.tokens >= cost


func add_tokens(amount: int) -> void:
	if amount <= 0:
		return
	save_data.tokens += amount
	tokens_changed.emit(save_data.tokens)


## Returns false (and changes nothing) if the player cannot pay.
func spend_tokens(cost: int) -> bool:
	if cost < 0 or not can_afford(cost):
		return false
	save_data.tokens -= cost
	tokens_changed.emit(save_data.tokens)
	return true


# --- Inventory --------------------------------------------------------------

func get_item_count(id: StringName) -> int:
	return int(save_data.inventory.get(String(id), 0))


func add_item(id: StringName, count: int = 1) -> void:
	if count <= 0 or CreatureDB.get_item(id) == null:
		return
	save_data.inventory[String(id)] = get_item_count(id) + count
	inventory_changed.emit()
	emit_event(&"item_gained", {"item_id": id, "count": count})


## Takes up to `count` away (quest items on turn-in or abandon).
func remove_item(id: StringName, count: int) -> void:
	var left: int = get_item_count(id) - maxi(0, count)
	if left <= 0:
		save_data.inventory.erase(String(id))
	else:
		save_data.inventory[String(id)] = left
	inventory_changed.emit()


## Removes one. False (and nothing changes) if none are owned.
func use_item(id: StringName) -> bool:
	var count: int = get_item_count(id)
	if count <= 0:
		return false
	if count == 1:
		save_data.inventory.erase(String(id))
	else:
		save_data.inventory[String(id)] = count - 1
	inventory_changed.emit()
	return true


func clear_inventory() -> void:
	save_data.inventory.clear()
	inventory_changed.emit()


## Owned items of one kind, in shop order.
func owned_items(kind: ItemData.Kind) -> Array[ItemData]:
	var out: Array[ItemData] = []
	for item: ItemData in CreatureDB.get_items():
		if item.kind == kind and get_item_count(item.id) > 0:
			out.append(item)
	return out


## Buys `count` of an item. False (and nothing changes) if it is unknown or unaffordable. Saves.
func buy_item(id: StringName, count: int = 1) -> bool:
	var item := CreatureDB.get_item(id)
	if item == null or item.kind == ItemData.Kind.QUEST or count <= 0 or not spend_tokens(item.price * count):
		return false
	add_item(id, count)
	save_game()
	return true


## Sells one owned item for Economy.SELL_RATE of its price. False at 0 owned. Saves.
func sell_item(id: StringName) -> bool:
	var item := CreatureDB.get_item(id)
	if item == null or item.kind == ItemData.Kind.QUEST or not use_item(id):
		return false
	add_tokens(Economy.sell_price(item))
	save_game()
	return true


## Whether a heal/revive item would do anything for `inst` (orbs never apply to your own creatures).
func can_apply_item(id: StringName, inst: CreatureInstance) -> bool:
	var item := CreatureDB.get_item(id)
	if item == null or inst == null:
		return false
	match item.kind:
		ItemData.Kind.HEAL:
			return not inst.is_fainted() and inst.current_hp < inst.get_max_hp()
		ItemData.Kind.REVIVE:
			return inst.is_fainted()
	return false


## Uses a heal/revive item on `inst`. Returns the result line, or "" if it can't be used
## (nothing is consumed then). Shared by battles and the party screen; does not save.
func apply_item(id: StringName, inst: CreatureInstance) -> String:
	if not can_apply_item(id, inst) or not use_item(id):
		return ""
	var item := CreatureDB.get_item(id)
	var max_hp: int = inst.get_max_hp()
	var line: String
	if item.kind == ItemData.Kind.REVIVE:
		inst.current_hp = clampi(roundi(float(max_hp) * item.power), 1, max_hp)
		line = "%s was revived with %d HP!" % [inst.get_display_name(), inst.current_hp]
	else:
		var before: int = inst.current_hp
		inst.current_hp = max_hp if item.power < 0.0 else mini(max_hp, inst.current_hp + roundi(item.power))
		line = "%s recovered %d HP!" % [inst.get_display_name(), inst.current_hp - before]
	roster_changed.emit()
	return "%s: %s" % [item.display_name, line]


# --- Zones --------------------------------------------------------------------

## Pays the one-time first-visit bonus for a zone. Returns the tokens paid (0 if already visited). Saves.
func visit_zone(zone_id: StringName) -> int:
	if save_data.visited_zones.has(String(zone_id)):
		return 0
	save_data.visited_zones.append(String(zone_id))
	var bonus: int = Economy.first_visit_bonus(zone_id)
	add_tokens(bonus)
	save_game()
	emit_event(&"zone_discovered", {"zone_id": zone_id})
	return bonus


## True once a map point of interest is known (always for the village).
func is_poi_discovered(poi: MapPoi) -> bool:
	return poi != null and (poi.always_known or save_data.discovered_pois.has(String(poi.id)))


## Marks a point of interest found: saves and emits poi_discovered. Returns false if it was already known.
func discover_poi(poi: MapPoi) -> bool:
	if poi == null or is_poi_discovered(poi):
		return false
	save_data.discovered_pois.append(String(poi.id))
	save_game()
	emit_event(&"poi_discovered", {"poi_id": poi.id})
	return true


# --- Gacha pity -------------------------------------------------------------

func get_pity() -> int:
	return save_data.pity_counter


func set_pity(value: int) -> void:
	save_data.pity_counter = maxi(0, value)
	pity_changed.emit(save_data.pity_counter)


func register_pull() -> void:
	save_data.total_pulls += 1


# --- Roster -----------------------------------------------------------------

func get_roster() -> Array[CreatureInstance]:
	return save_data.roster


func has_species(id: StringName) -> bool:
	return find_instance(id) != null


func find_instance(id: StringName) -> CreatureInstance:
	for inst: CreatureInstance in save_data.roster:
		if inst.data.id == id:
			return inst
	return null


## Adds a creature. If the species is already owned, the existing one gains a
## duplicate (+5% stats) instead of a second copy. Returns the owning instance.
func add_creature(data: CreatureData, level: int = 5) -> CreatureInstance:
	var existing := find_instance(data.id)
	if existing != null:
		existing.duplicates += 1
		roster_changed.emit()
		return existing
	var inst := CreatureInstance.create(data, level)
	save_data.roster.append(inst)
	roster_changed.emit()
	return inst


## First MAX_PARTY_SIZE roster entries are the battle party.
func get_party() -> Array[CreatureInstance]:
	var party: Array[CreatureInstance] = []
	for i: int in mini(MAX_PARTY_SIZE, save_data.roster.size()):
		party.append(save_data.roster[i])
	return party


## The creature that fights in the open world: the one picked with set_active() this session, else the first living
## party member. Null when the whole party has fainted.
func get_active() -> CreatureInstance:
	var first: CreatureInstance = null
	for inst: CreatureInstance in get_party():
		if inst.is_fainted():
			continue
		if inst == _active:
			return inst
		if first == null:
			first = inst
	return first


## Picks the active creature without reordering the party (not saved).
func set_active(inst: CreatureInstance) -> void:
	if inst != _active:
		_active = inst
		roster_changed.emit()


func has_living_party_member() -> bool:
	for inst: CreatureInstance in get_party():
		if not inst.is_fainted():
			return true
	return false


## The whole team fainted (any battle kind): lose up to Economy.WHITEOUT_PENALTY tokens (never below 0),
## heal the team, send the trainer back to the spawn point. Returns the tokens lost.
func whiteout() -> int:
	var penalty: int = mini(get_tokens(), Economy.WHITEOUT_PENALTY)
	spend_tokens(penalty)
	heal_all()
	var player := get_tree().get_first_node_in_group(&"player") as PlayerController
	if player != null:
		player.respawn()
	toast("You blacked out and lost %d tokens. Your team was healed." % penalty)
	save_game()  # at the respawn point
	return penalty


func heal_all() -> void:
	for inst: CreatureInstance in save_data.roster:
		inst.heal_full()
	roster_changed.emit()


## Roster entries after the party (index MAX_PARTY_SIZE and up).
func get_storage() -> Array[CreatureInstance]:
	var storage: Array[CreatureInstance] = []
	for i: int in range(MAX_PARTY_SIZE, save_data.roster.size()):
		storage.append(save_data.roster[i])
	return storage


## Swaps two roster entries (party order = roster order). Saves. No-op if out of range or a == b.
func swap_roster(a: int, b: int) -> void:
	var n: int = save_data.roster.size()
	if a == b or a < 0 or b < 0 or a >= n or b >= n:
		return
	if team_locked and mini(a, b) < CombatConfig.MAX_ACTIVE_CREATURES:
		toast("Your team is locked in here.")
		return
	var tmp: CreatureInstance = save_data.roster[a]
	save_data.roster[a] = save_data.roster[b]
	save_data.roster[b] = tmp
	roster_changed.emit()
	save_game()


## Moves a roster entry to slot 1 (the battle lead); everything before it shifts down one. Saves.
func move_roster_to_front(index: int) -> void:
	if index <= 0 or index >= save_data.roster.size():
		return
	if team_locked:
		toast("Your team is locked in here.")
		return
	var inst: CreatureInstance = save_data.roster[index]
	save_data.roster.remove_at(index)
	save_data.roster.push_front(inst)
	_active = null  # slot 1 leads again
	roster_changed.emit()
	save_game()


## Kept for older callers: same as move_roster_to_front().
func make_lead(index: int) -> void:
	move_roster_to_front(index)


# --- UI input lock ----------------------------------------------------------

func push_ui_lock() -> void:
	_input_locks += 1
	if _input_locks == 1:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		input_lock_changed.emit(true)


func pop_ui_lock() -> void:
	_input_locks = maxi(0, _input_locks - 1)
	if _input_locks == 0:
		input_lock_changed.emit(false)


# --- Events -----------------------------------------------------------------

func request_wild_battle(wild: CreatureInstance) -> void:
	wild_battle_requested.emit(wild)


func toast(message: String) -> void:
	toast_requested.emit(message)


func emit_event(id: StringName, data: Dictionary = {}) -> void:
	game_event.emit(id, data)


# --- Onboarding -------------------------------------------------------------

func get_tutorial_step() -> int:
	return save_data.tutorial_step


func set_tutorial_step(step: int) -> void:
	save_data.tutorial_step = TutorialSteps.sanitize(step)


func is_tutorial_active() -> bool:
	return TutorialSteps.is_active(save_data.tutorial_step)


## Restarts the guided goals and re-enables hints. Tokens, creatures, items and seen tips are unchanged.
func replay_tutorial() -> void:
	save_data.tutorial_step = 0
	save_data.tips_enabled = true
	save_game()
	emit_event(&"tutorial_changed")


# --- Save / load ------------------------------------------------------------

func new_game() -> void:
	save_data = SaveData.new()
	save_data.tokens = STARTING_TOKENS
	save_data.tutorial_step = 0
	save_data.tips_enabled = true
	var starter := CreatureDB.get_creature(STARTER_ID)
	if starter != null:
		save_data.roster.append(CreatureInstance.create(starter, 5))
	else:
		push_warning("GameManager: starter creature '%s' not found." % STARTER_ID)
	for item_id: String in Economy.STARTER_KIT:
		if CreatureDB.get_item(StringName(item_id)) != null:
			save_data.inventory[item_id] = int(Economy.STARTER_KIT[item_id])
	_emit_all()


func save_game() -> Error:
	if test_mode:
		return ERR_UNAVAILABLE  # the F1 test: the save stays as it was
	var maps := get_tree().get_first_node_in_group(&"map_manager") as MapManager if is_inside_tree() else null
	if maps != null:
		maps.write_position(save_data)  # the map and the last spot out of combat
	var err: Error = ResourceSaver.save(save_data, save_path)
	if err != OK:
		push_error("GameManager: save failed (%s)" % error_string(err))
	return err


func load_game() -> void:
	loaded_existing_save = false
	if ResourceLoader.exists(save_path):
		var loaded := ResourceLoader.load(
			save_path, "", ResourceLoader.CACHE_MODE_IGNORE
		) as SaveData
		if loaded != null:
			save_data = loaded
			save_data.tutorial_step = TutorialSteps.sanitize(save_data.tutorial_step)
			loaded_existing_save = true
			_emit_all()
			return
		push_warning("GameManager: save file unreadable, starting a new game.")
	new_game()


func delete_save_and_restart() -> void:
	if test_mode:
		toast("End the party test first (F1).")
		return
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(save_path)
	new_game()
	var maps := get_tree().get_first_node_in_group(&"map_manager") as MapManager if is_inside_tree() else null
	if maps != null:
		maps.forget_position()  # New Game in Larkhaven boots at Route 1's spawn


# --- F1 party test ------------------------------------------------------------

## Saves, then swaps in a copy of the save until end_test(). Nothing happens when already testing.
func begin_test() -> void:
	if test_mode:
		return
	save_game()
	_kept_save = save_data
	_kept_active = _active
	save_data = save_data.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL) as SaveData
	save_data.tutorial_step = SaveData.TUTORIAL_DONE  # full mob damage, no goals in the way
	save_data.tips_enabled = false
	test_mode = true
	_active = null
	_emit_all()
	test_mode_changed.emit(true)


## The test team: a tank, a healer and a damage dealer, fresh, as the whole roster of the copy.
func use_test_trio() -> void:
	begin_test()
	test_trio = true
	save_data.roster.clear()
	for id: StringName in TEST_TRIO:
		save_data.roster.append(CreatureInstance.create(CreatureDB.get_creature(id), TEST_TRIO_LEVEL))
	_active = null
	roster_changed.emit()


## Puts your own save back. The caller then has WorldCombat.apply_party_mode() run.
func end_test() -> void:
	if not test_mode:
		return
	save_data = _kept_save
	_active = _kept_active
	_kept_save = null
	_kept_active = null
	test_mode = false
	test_trio = false
	_emit_all()
	emit_event(&"tutorial_changed")
	test_mode_changed.emit(false)


func _emit_all() -> void:
	tokens_changed.emit(save_data.tokens)
	pity_changed.emit(save_data.pity_counter)
	roster_changed.emit()
	inventory_changed.emit()


func _register_input_actions() -> void:
	for action: StringName in _KEY_BINDINGS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for keycode: int in _KEY_BINDINGS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = keycode as Key
			InputMap.action_add_event(action, ev)
	for action: StringName in _SHIFT_KEY_BINDINGS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for keycode: int in _SHIFT_KEY_BINDINGS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = keycode as Key
			ev.shift_pressed = true
			InputMap.action_add_event(action, ev)
