extends Node
## Autoload "GameManager": global economy, gacha pity, roster and save state.
## No class_name on purpose - autoloads are already global.

signal tokens_changed(new_amount: int)
signal pity_changed(new_value: int)
signal roster_changed
signal input_lock_changed(is_locked: bool)
signal wild_battle_requested(wild: CreatureInstance)
signal toast_requested(message: String)

const STARTER_ID: StringName = &"emberpup"
const STARTING_TOKENS: int = 200
const MAX_PARTY_SIZE: int = 6

const _KEY_BINDINGS: Dictionary = {
	&"move_forward": [KEY_W],
	&"move_back": [KEY_S],
	&"move_left": [KEY_A],
	&"move_right": [KEY_D],
	&"jump": [KEY_SPACE],
	&"interact": [KEY_E, KEY_F],
	&"party": [KEY_P],
}

var save_data: SaveData
var _input_locks: int = 0
## Where save_game()/load_game() read and write. Tests point this somewhere else.
var save_path: String = SaveData.SAVE_PATH

## True while any modal UI (slots, shrine, battle) is open. Player & camera obey this.
var is_input_locked: bool:
	get:
		return _input_locks > 0


func _ready() -> void:
	_register_input_actions()
	load_game()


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


func has_living_party_member() -> bool:
	for inst: CreatureInstance in get_party():
		if not inst.is_fainted():
			return true
	return false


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
	var tmp: CreatureInstance = save_data.roster[a]
	save_data.roster[a] = save_data.roster[b]
	save_data.roster[b] = tmp
	roster_changed.emit()
	save_game()


## Moves a roster entry to slot 1 (the battle lead); everything before it shifts down one. Saves.
func move_roster_to_front(index: int) -> void:
	if index <= 0 or index >= save_data.roster.size():
		return
	var inst: CreatureInstance = save_data.roster[index]
	save_data.roster.remove_at(index)
	save_data.roster.push_front(inst)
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


# --- Save / load ------------------------------------------------------------

func new_game() -> void:
	save_data = SaveData.new()
	save_data.tokens = STARTING_TOKENS
	var starter := CreatureDB.get_creature(STARTER_ID)
	if starter != null:
		save_data.roster.append(CreatureInstance.create(starter, 5))
	else:
		push_warning("GameManager: starter creature '%s' not found." % STARTER_ID)
	_emit_all()


func save_game() -> Error:
	var err: Error = ResourceSaver.save(save_data, save_path)
	if err != OK:
		push_error("GameManager: save failed (%s)" % error_string(err))
	return err


func load_game() -> void:
	if ResourceLoader.exists(save_path):
		var loaded := ResourceLoader.load(
			save_path, "", ResourceLoader.CACHE_MODE_IGNORE
		) as SaveData
		if loaded != null:
			save_data = loaded
			_emit_all()
			return
		push_warning("GameManager: save file unreadable, starting a new game.")
	new_game()


func delete_save_and_restart() -> void:
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(save_path)
	new_game()


func _emit_all() -> void:
	tokens_changed.emit(save_data.tokens)
	pity_changed.emit(save_data.pity_counter)
	roster_changed.emit()


func _register_input_actions() -> void:
	for action: StringName in _KEY_BINDINGS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for keycode: int in _KEY_BINDINGS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = keycode as Key
			InputMap.action_add_event(action, ev)
