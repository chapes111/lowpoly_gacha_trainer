class_name Onboarding
extends Node
## First-five-minutes guide. Listens to GameManager.game_event only; gameplay never depends on it.
## - Goal tracker panel under the HUD stats (one goal at a time, Skip button), world GoalMarker.
## - Step logic lives in TutorialSteps; the step is saved in SaveData.tutorial_step.
## - Presentation hold: while a summon cinematic plays, the state still changes (and is saved) at once,
##   but the chime, tracker refresh and cards wait until it has finished or been skipped.
## - Step 2 safety net (replays): short of PULL_COST, the shrine tops tokens up once per save; after
##   that, the step is passed instead, so no step can stall.
## - One-time hint cards (TipCard), top right, clear of the battle menu, never focused.

## Tests turn this off so the other scene tests are not steered by the tutorial.
static var enabled: bool = true

const CARD_SECONDS: float = 15.0
## The fight goal's marker hides this close to its camp: the creature itself is in view.
const CAMP_REACHED: float = 20.0
const TARGET_NAMES: Dictionary = {
	TutorialSteps.TARGET_SHRINE: "Shrine",
	TutorialSteps.TARGET_AREA: "Goldmeadow",
	TutorialSteps.TARGET_MOB: "Wild creature",
	TutorialSteps.TARGET_MERCHANT: "Merchant",
}

var tracker: PanelContainer
var tracker_title: Label
var tracker_text: Label
var tracker_distance: Label
var skip_button: Button
var marker: GoalMarker
## Stands where the marker should point when the goal is a spawn camp.
var _camp_point: Node3D
var _camp_check: float = 0.0
var card_layer: CanvasLayer
var card: PanelContainer
var card_title: Label
var card_text: Label
var card_button: Button
## How often the goal chime played (tests).
var chime_count: int = 0
## Card ids shown so far this session, in order (tests).
var shown_cards: Array[String] = []

## Presentation callables waiting for a cinematic to end.
var _held: Array[Callable] = []
## Cards waiting to be shown: {"id": String, "title": String, "text": String, "tip": bool}.
var _card_queue: Array[Dictionary] = []
var _card_id: String = ""
var _card_time: float = 0.0
## The step the tracker currently shows (changes only when presented).
var _shown_step: int = SaveData.TUTORIAL_DONE


func _ready() -> void:
	_build_tracker()
	_build_card()
	_camp_point = Node3D.new()
	add_child(_camp_point)
	marker = GoalMarker.new()
	marker.name = "GoalMarker"
	add_child(marker)
	marker.distance_changed.connect(_on_distance_changed)
	_attach_tracker.call_deferred()  # always in the tree (hidden when unused), so nothing is orphaned
	if not enabled:
		set_process(false)
		return
	GameManager.game_event.connect(_on_game_event)
	GameManager.tokens_changed.connect(_on_tokens_changed)
	_sync.call_deferred()


# --- UI -----------------------------------------------------------------------

func _build_tracker() -> void:
	tracker = UIKit.make_panel(Color(0.08, 0.06, 0.05, 0.85), 10)
	tracker.name = "TrackerPanel"
	tracker.custom_minimum_size = Vector2(300.0, 0.0)
	tracker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 4)
	tracker.add_child(col)
	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(head)
	tracker_title = UIKit.make_label("", 17, UIKit.COLOR_GOLD)
	tracker_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(tracker_title)
	tracker_distance = UIKit.make_label("", 14, Color(1.0, 0.9, 0.6))
	head.add_child(tracker_distance)
	tracker_text = UIKit.make_label("", 14, Color(0.92, 0.9, 0.85))
	tracker_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tracker_text.custom_minimum_size = Vector2(280.0, 0.0)
	col.add_child(tracker_text)
	skip_button = UIKit.make_button("Skip tutorial", Vector2(0.0, 28.0))
	skip_button.add_theme_font_size_override("font_size", 13)
	skip_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	skip_button.pressed.connect(skip_tutorial)
	col.add_child(skip_button)
	tracker.visible = false


func _attach_tracker() -> void:
	var hud := get_tree().get_first_node_in_group(&"hud") as GameHUD
	if hud != null and hud.tracker_slot != null:
		hud.tracker_slot.add_child(tracker)
	else:
		# No HUD (shouldn't happen): keep the tracker on our own layer.
		var layer := CanvasLayer.new()
		layer.layer = 5
		add_child(layer)
		tracker.position = Vector2(16.0, 160.0)
		layer.add_child(tracker)


func _build_card() -> void:
	card_layer = CanvasLayer.new()
	card_layer.name = "TipLayer"
	card_layer.layer = 25  # above BattleUI (10), below the start menu (30)
	add_child(card_layer)
	card = UIKit.make_panel(Color(0.1, 0.08, 0.06, 0.95), 12)
	card.name = "TipCard"
	# Top right, under the minimap: clear of the battle menu and log at the bottom.
	card.anchor_left = 1.0
	card.anchor_right = 1.0
	card.offset_left = -376.0
	card.offset_right = -16.0
	card.offset_top = Minimap.MARGIN + Minimap.SIZE + Minimap.LABEL_HEIGHT + 16.0
	card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card_layer.add_child(card)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 6)
	card.add_child(col)
	card_title = UIKit.make_label("", 17, UIKit.COLOR_GOLD)
	col.add_child(card_title)
	card_text = UIKit.make_label("", 15, Color(0.95, 0.93, 0.88))
	card_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card_text.custom_minimum_size = Vector2(336.0, 0.0)
	col.add_child(card_text)
	card_button = UIKit.make_button("Got it", Vector2(96.0, 30.0))
	card_button.focus_mode = Control.FOCUS_NONE  # Space/Enter in battle must never press it
	card_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	card_button.pressed.connect(dismiss_card)
	col.add_child(card_button)
	card.visible = false


# --- State ----------------------------------------------------------------------

func get_step() -> int:
	return GameManager.get_tutorial_step()


func is_holding() -> bool:
	for shrine: Node in get_tree().get_nodes_in_group(&"gacha_shrine"):
		var cine: SummonCinematic = (shrine as GachaShrine).get_cinematic()
		if cine != null and cine.is_playing():
			return true
	return false


## Re-reads the saved step (load, replay, debug jump) and shows it without a chime.
func _sync() -> void:
	_enter_step(get_step())
	_present(_refresh_view)


func skip_tutorial() -> void:
	if not GameManager.is_tutorial_active():
		return
	GameManager.set_tutorial_step(SaveData.TUTORIAL_DONE)
	GameManager.watch_moves = false
	GameManager.save_game()
	GameManager.toast("Tutorial skipped. Replay it any time from the Esc menu.")
	_refresh_view()


func _on_game_event(id: StringName, data: Dictionary) -> void:
	if id == &"tutorial_changed":
		_sync()
		return
	_on_tip_event(id, data)
	var step: int = get_step()
	if not TutorialSteps.is_active(step):
		return
	if id == &"shrine_opened" and step == 2:
		_step2_safety_net()
		step = get_step()
	var next: int = TutorialSteps.advance(step, id)
	if next != step:
		_complete(next)


## Moves to `next` (saved at once); chime, tracker and cards follow when no cinematic is playing.
func _complete(next: int) -> void:
	GameManager.set_tutorial_step(next)
	if next == SaveData.TUTORIAL_DONE:
		_finish()
	GameManager.save_game()
	_present(_play_chime)
	_present(_refresh_view)
	_enter_step(next)


func _finish() -> void:
	GameManager.watch_moves = false
	var reward: int = 0
	if not GameManager.save_data.tutorial_reward_paid:
		GameManager.save_data.tutorial_reward_paid = true
		reward = Economy.TUTORIAL_REWARD
		GameManager.add_tokens(reward)
	var text: String = "Elder Maren by the fountain has work for you. Follow the gold beam!"
	if reward > 0:
		text = "You earned %d tokens. %s" % [reward, text]
	_present(func() -> void:
		GameManager.toast("Tutorial complete!" + (" +%d tokens" % reward if reward > 0 else ""))
		_queue_card("tutorial_done", "Tutorial complete!", text, false))


## Per-step setup when a step becomes active (also after load, replay or a debug jump).
func _enter_step(step: int) -> void:
	GameManager.watch_moves = step == 0
	match step:
		2:
			_step2_safety_net()
		3:
			var player := _player()
			if player != null and CreatureDB.area_at(player.global_position) != null:
				_complete(TutorialSteps.advance(3, &"area_entered"))


func _step2_safety_net() -> void:
	if get_step() != 2 or GameManager.can_afford(Economy.PULL_COST):
		return
	var save := GameManager.save_data
	if not save.tutorial_grant_paid:
		save.tutorial_grant_paid = true
		var lend: int = Economy.PULL_COST - GameManager.get_tokens()
		GameManager.add_tokens(lend)
		GameManager.save_game()
		GameManager.toast("The shrine lends you %d tokens for your first summon." % lend)
	else:
		GameManager.toast("Summon later once you have %d tokens." % Economy.PULL_COST)
		_complete(3)


func _player() -> Node3D:
	return get_tree().get_first_node_in_group(&"player") as Node3D


# --- Presentation -------------------------------------------------------------------

func _present(action: Callable) -> void:
	if is_holding() or not _held.is_empty():
		_held.append(action)
	else:
		action.call()


func _process(delta: float) -> void:
	if not _held.is_empty() and not is_holding():
		var actions := _held.duplicate()
		_held.clear()
		for action: Callable in actions:
			action.call()
	_camp_check -= delta
	if _camp_check <= 0.0 and _is_camp_target(TutorialSteps.target(get_step())):
		_camp_check = 0.5
		_place_camp_point(TutorialSteps.target(get_step()))
	marker.suppressed = get_step() == 4 and marker.get_target() != null and _near_camp_point()
	if card.visible:
		_card_time += delta
		if _card_time >= CARD_SECONDS:
			dismiss_card()
	elif not _card_queue.is_empty() and _held.is_empty() and not is_holding():
		_show_next_card()


func _play_chime() -> void:
	chime_count += 1
	AudioManager.play_sfx(&"goal_complete", -2.0)


func _refresh_view() -> void:
	var step: int = get_step()
	_shown_step = step
	var active: bool = TutorialSteps.is_active(step)
	tracker.visible = active
	if not active:
		marker.set_target(null, "")
		return
	tracker_title.text = "Goal %d/%d: %s" % [step + 1, TutorialSteps.LAST_STEP + 1, TutorialSteps.title(step)]
	tracker_text.text = TutorialSteps.text(step, GameManager.get_tokens())
	tracker_distance.text = ""
	var kind: StringName = TutorialSteps.target(step)
	marker.set_target(_resolve_target(kind), String(TARGET_NAMES.get(kind, "")))


func get_shown_step() -> int:
	return _shown_step


## The node a marker points at, or null (the marker then hides; the step still completes on its event).
func _resolve_target(kind: StringName) -> Node3D:
	match kind:
		TutorialSteps.TARGET_SHRINE:
			return get_tree().get_first_node_in_group(&"gacha_shrine") as Node3D
		TutorialSteps.TARGET_MERCHANT:
			return get_tree().get_first_node_in_group(&"merchant") as Node3D
		TutorialSteps.TARGET_AREA, TutorialSteps.TARGET_MOB:
			return _camp_point if _place_camp_point(kind) else null
	return null


func _is_camp_target(kind: StringName) -> bool:
	return kind == TutorialSteps.TARGET_AREA or kind == TutorialSteps.TARGET_MOB


## Puts the marker's stand-in at the camp to go to: the nearest one in Goldmeadow, and once there the nearest with a
## living mob. False when the scene has no camps.
func _place_camp_point(kind: StringName) -> bool:
	var spawner := get_tree().get_first_node_in_group(&"mob_spawner") as MobSpawner
	var player := _player()
	if spawner == null or player == null:
		return false
	var camp: SpawnCamp = spawner.nearest_live_camp(player.global_position) if kind == TutorialSteps.TARGET_MOB else null
	if camp == null:
		camp = spawner.nearest_camp(player.global_position, TutorialSteps.AREA_ID)
	if camp == null:
		return false
	_camp_point.global_position = camp.position
	return true


func _near_camp_point() -> bool:
	var player := _player()
	return player != null and WildMob._flat_dist(player.global_position, _camp_point.global_position) < CAMP_REACHED


func _on_distance_changed(meters: int) -> void:
	tracker_distance.text = "%d m" % meters


func _on_tokens_changed(_amount: int) -> void:
	if _shown_step == 2 and get_step() == 2:
		tracker_text.text = TutorialSteps.text(2, GameManager.get_tokens())


# --- Cards ------------------------------------------------------------------------

func _queue_card(id: String, title: String, text: String, is_tip: bool) -> void:
	if _card_id == id:
		return
	for queued: Dictionary in _card_queue:
		if String(queued["id"]) == id:
			return
	_card_queue.append({"id": id, "title": title, "text": text, "tip": is_tip})
	if not card.visible and _held.is_empty() and not is_holding():
		_show_next_card()


func _show_next_card() -> void:
	if _card_queue.is_empty():
		return
	var next: Dictionary = _card_queue.pop_front()
	_card_id = String(next["id"])
	if bool(next["tip"]):
		GameManager.save_data.tips_seen[_card_id] = true
		GameManager.save_game()
	card_title.text = String(next["title"])
	card_text.text = String(next["text"])
	_card_time = 0.0
	card.visible = true
	shown_cards.append(_card_id)


func dismiss_card() -> void:
	card.visible = false
	_card_id = ""


func get_card_id() -> String:
	return _card_id if card.visible else ""


# --- Tips ----------------------------------------------------------------------------

## One-time hints: [title, text]. Shown once per save (SaveData.tips_seen), only when tips are enabled
## (new games and replays; never for old saves), and never during a summon cinematic.
static func tip_text(id: String) -> Array[String]:
	match id:
		"first_battle":
			return ["Your first battle", "Fight attacks · Orb tries a catch · Item heals · Team switches · Run escapes. Weaken a wild creature before throwing an orb."]
		"first_battle_world":
			return ["Your first battle", "Tab targets · face your target (hold right mouse to turn) · 1-6 abilities · T throws an orb · Z/X/C picks your creature before a fight · Esc clears the target. Weaken a creature before throwing an orb."]
		"first_party_battle":
			return ["Fighting as a team", "Swap with Z/X/C; tanks hold enemy attention, healers heal the weakest ally."]
		"shrine_pity":
			return ["The pity bar", "The pity bar fills with every pull: a Legendary is guaranteed within %d pulls." % GachaSystem.PITY_LIMIT]
		"first_faint":
			return ["Fainted", "Fainted creatures can't fight. Heal for free at the shrine, or use a Potion."]
		"first_level_up":
			return ["Level up!", "Every creature that fought shares the XP."]
		"first_duplicate":
			return ["A duplicate", "Duplicates aren't wasted: each one gives that creature +5% stats."]
		"first_rare_summon":
			return ["A rare summon!", "An Epic or better! These are the rarest creatures the shrine offers."]
		"first_quest_accepted":
			return ["Your first quest", "Press L for your quest log; the gold beam points to your next objective."]
		"first_quest_ready":
			return ["Quest complete", "Return to the giver to turn in."]
		"first_map":
			return ["The world map", "Press M for the world map; right-click it to set a waypoint."]
		"new_map":
			return ["A new region", "Each region has its own map: press M to see %s." % MapManager.current().display_name]
	return []


func _on_tip_event(id: StringName, data: Dictionary) -> void:
	match id:
		&"battle_started":
			# Same tip id either way (shown once); world combat gets its own keys.
			show_tip("first_battle", "first_battle_world" if bool(data.get("world", false)) else "")
			if int(data.get("allies", 1)) >= 2:
				show_tip("first_party_battle")
		&"shrine_opened":
			show_tip("shrine_pity")
		&"creature_fainted":
			show_tip("first_faint")
		&"level_up":
			show_tip("first_level_up")
		&"quest_accepted":
			show_tip("first_quest_accepted", "", true)
		&"quest_ready":
			show_tip("first_quest_ready", "", true)
		&"map_entered":
			# The first arrival in any map but the first one.
			if StringName(data.get("map", "")) != MapManager.DEFAULT_MAP:
				show_tip("new_map", "", true)
		&"zone_discovered", &"poi_discovered":
			# The first area or place found after the tutorial (old saves too).
			if not GameManager.is_tutorial_active():
				show_tip("first_map", "", true)
		&"pull_done":
			if bool(data.get("any_duplicate", false)):
				show_tip("first_duplicate")
			if int(data.get("best_tier", 0)) >= CreatureData.Tier.EPIC:
				show_tip("first_rare_summon")


## Queues tip `id` unless tips are off for this save or it was already shown.
## `text_id` picks another text for the same one-time tip (e.g. the world-combat first battle).
## `any_save`: also for saves without onboarding hints (quest tips, for players who finished the tutorial before quests).
func show_tip(id: String, text_id: String = "", any_save: bool = false) -> void:
	var save := GameManager.save_data
	if (not save.tips_enabled and not any_save) or save.tips_seen.has(id):
		return
	var tip := tip_text(text_id if text_id != "" else id)
	if tip.is_empty():
		return
	_present(func() -> void: _queue_card(id, tip[0], tip[1], true))
