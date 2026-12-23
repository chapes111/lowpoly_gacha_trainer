class_name QuestTracker
extends Node
## HUD list of up to QuestManager.MAX_TRACKED quests (under the tutorial tracker; finished objectives turn green) and a
## gold beam for the focused quest's next step: the nearest camp of the species in its area, the area to visit, or
## the NPC to talk to or turn in with. With no quest taken after the tutorial, the beam points at the first giver.
## The beam waits while a tutorial goal shows its own. A waypoint set on the world map (right-click) wins over the
## quest until it is reached (WAYPOINT_ARRIVE m) or cleared; it lasts for the session only.

## The first quest on the map: the beam shows its giver once the tutorial is over and nothing is taken yet.
const FIRST_QUEST: StringName = &"route1.welcome_wilds"
const COLOR_DONE: Color = Color(0.45, 0.9, 0.45)
const RETARGET_SECONDS: float = 0.5
const WAYPOINT_ARRIVE: float = 8.0
## Ring radius (m) on the world map around an NPC objective (TALK or turn-in).
const NPC_RING_RADIUS: float = 16.0

signal waypoint_changed

var panel: PanelContainer
var marker: GoalMarker
var _rows: VBoxContainer
var _quests: QuestManager
var _point: Node3D
var _waypoint_point: Node3D
var _waypoint: Vector2 = Vector2.ZERO
var _has_waypoint: bool = false
var _retarget: float = 0.0
## panel_top() at the last refresh: the tutorial tracker above can grow or go.
var _fitted_top: float = -1.0


func _ready() -> void:
	_quests = get_parent() as QuestManager
	_point = Node3D.new()
	_point.name = "BeamPoint"
	add_child(_point)
	_point.top_level = true
	_waypoint_point = Node3D.new()
	_waypoint_point.name = "WaypointPoint"
	add_child(_waypoint_point)
	_waypoint_point.top_level = true
	marker = GoalMarker.new()
	marker.name = "QuestBeam"
	add_child(marker)
	_build_panel()
	_attach.call_deferred()
	_quests.quest_changed.connect(func(_id: StringName) -> void: refresh())
	get_viewport().size_changed.connect(refresh)
	refresh.call_deferred()


func _build_panel() -> void:
	panel = UIKit.make_panel(Color(0.08, 0.06, 0.05, 0.78), 10)
	panel.name = "QuestTrackerPanel"
	panel.custom_minimum_size = Vector2(300.0, 0.0)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows = VBoxContainer.new()
	_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows.add_theme_constant_override("separation", 2)
	panel.add_child(_rows)
	panel.visible = false


func _attach() -> void:
	var maps := get_tree().get_first_node_in_group(&"map_manager") as MapManager
	if maps != null and not maps.map_changed.is_connected(_on_map_changed):
		maps.map_changed.connect(_on_map_changed)
	var hud := get_tree().get_first_node_in_group(&"hud") as GameHUD
	if hud != null and hud.tracker_slot != null:
		hud.tracker_slot.add_child(panel)  # after the tutorial tracker, which attaches first
	else:
		var layer := CanvasLayer.new()
		layer.layer = 5
		add_child(layer)
		layer.add_child(panel)


## Rebuilds the HUD list and the beam target. When the full list would reach the combat frames at the bottom, the
## quests other than the focused one shrink to one line each, then the last ones fold into "+N more (L)".
## Another map: the waypoint was on the old one, and the beam's target (a quest giver there) is gone.
func _on_map_changed(_map: MapData) -> void:
	if _has_waypoint:
		clear_waypoint()
	marker.set_target(null, "")
	_retarget = 0.0


func refresh() -> void:
	if not is_inside_tree():
		return
	var tracked := _quests.tracked_quests()
	panel.visible = not tracked.is_empty()
	_retarget = 0.0
	if tracked.is_empty():
		UIKit.clear_children(_rows)
		return
	_fitted_top = panel_top()
	var room: float = get_viewport().get_visible_rect().size.y - CombatHUD.BOTTOM_RESERVED - 12.0 - _fitted_top
	for shown: int in range(tracked.size(), 0, -1):
		for compact: bool in [false, true]:
			_build_rows(tracked, shown, compact)
			if _rows_height() <= room or (compact and shown == 1):
				return


## Where the panel's top edge sits on screen (below the stats panel and the tutorial tracker).
func panel_top() -> float:
	var slot := panel.get_parent() as Control
	if slot == null or not panel.visible:
		return 0.0
	var top: float = slot.global_position.y
	for child: Node in slot.get_children():
		if child == panel:
			break
		if child is Control and (child as Control).visible:
			top += (child as Control).get_combined_minimum_size().y + float(slot.get_theme_constant(&"separation"))
	return top


## The panel's height from its rows (container sizes update a frame late).
func _rows_height() -> float:
	var h: float = 0.0
	for child: Node in _rows.get_children():
		h += (child as Control).get_combined_minimum_size().y
	h += float(_rows.get_theme_constant(&"separation")) * maxf(0.0, _rows.get_child_count() - 1.0)
	var box := panel.get_theme_stylebox(&"panel")
	return h + (box.get_minimum_size().y if box != null else 0.0)


func _build_rows(tracked: Array[QuestData], shown: int, compact: bool) -> void:
	for child: Node in _rows.get_children():
		_rows.remove_child(child)
		child.free()  # sizes are measured right away
	for quest: QuestData in tracked.slice(0, shown):
		var done: bool = _quests.state(quest.id) == QuestRules.State.COMPLETE
		var title := UIKit.make_label(("» " if _quests.focused() == quest else "") + quest.title, 15,
			COLOR_DONE if done else CombatMath.level_color(quest.recommended_level - QuestManager.player_level()))
		title.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_rows.add_child(title)
		var progress := _quests.progress(quest.id)
		if compact and _quests.focused() != quest:
			var met: int = 0
			for i: int in quest.objectives.size():
				met += 1 if progress[i] >= quest.objectives[i].count else 0
			title.text += "  (done)" if done else "  %d/%d" % [met, quest.objectives.size()]
			continue
		if done:
			_rows.add_child(_line("  Return to %s" % QuestManager.npc_name(quest.turn_in_npc_id), COLOR_DONE))
			continue
		for i: int in quest.objectives.size():
			var obj: ObjectiveData = quest.objectives[i]
			var text: String = "  %s: %d/%d" % [QuestManager.objective_text(obj), progress[i], obj.count]
			_rows.add_child(_line(text, COLOR_DONE if progress[i] >= obj.count else Color(0.88, 0.86, 0.8)))
	if shown < tracked.size():
		_rows.add_child(_line("+%d more (L)" % (tracked.size() - shown), Color(0.75, 0.75, 0.75)))


func _line(text: String, col: Color) -> Label:
	var label := UIKit.make_label(text, 13, col)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _process(delta: float) -> void:
	marker.suppressed = GameManager.is_tutorial_active()
	_retarget -= delta
	if _retarget > 0.0:
		return
	_retarget = RETARGET_SECONDS
	if _has_waypoint:
		var player := get_tree().get_first_node_in_group(&"player") as Node3D
		if player != null and MapMath.flat(player.global_position).distance_to(_waypoint) <= WAYPOINT_ARRIVE:
			clear_waypoint()
			GameManager.toast("Waypoint reached")
	if panel.visible and not is_equal_approx(panel_top(), _fitted_top):
		refresh()
	var goal := beam_goal()
	if goal[0] != marker.get_target() or String(goal[1]) != marker.get_target_name():
		marker.set_target(goal[0] as Node3D, String(goal[1]))


## Sets the waypoint (world x/z): the beam and the minimap's rim arrow point there until it is reached or cleared.
func set_waypoint(world: Vector2) -> void:
	_waypoint = world
	_has_waypoint = true
	_waypoint_point.global_position = Vector3(world.x, WorldTerrain.height_at(world.x, world.y), world.y)
	_retarget = 0.0
	waypoint_changed.emit()


func clear_waypoint() -> void:
	if not _has_waypoint:
		return
	_has_waypoint = false
	_retarget = 0.0
	waypoint_changed.emit()


func has_waypoint() -> bool:
	return _has_waypoint


func get_waypoint() -> Vector2:
	return _waypoint


## [centre x/z, radius m] of the focused quest's next objective for the world map's ring: the area for kill,
## collect, catch and visit, a small ring around the NPC for talk and turn-in; [] with nothing focused.
func objective_ring() -> Array:
	var quest := _quests.focused()
	if quest == null:
		return []
	var progress := _quests.progress(quest.id)
	for i: int in quest.objectives.size():
		var obj: ObjectiveData = quest.objectives[i]
		if progress[i] >= obj.count:
			continue
		var elsewhere := _toward(QuestManager.objective_map(obj))
		if not elsewhere.is_empty():  # on another map: a ring round the gate that leads there
			return [MapMath.flat((elsewhere[0] as Node3D).global_position), NPC_RING_RADIUS] if elsewhere[0] != null else []
		if obj.type == ObjectiveData.Type.TALK:
			return _npc_ring(obj.npc_id)
		var area := CreatureDB.get_area(obj.area_id)
		if area != null:
			return [area.center, area.radius]
	var turn_in := _toward(CreatureDB.map_of(quest.turn_in_npc_id))
	if not turn_in.is_empty():
		return [MapMath.flat((turn_in[0] as Node3D).global_position), NPC_RING_RADIUS] if turn_in[0] != null else []
	return _npc_ring(quest.turn_in_npc_id)


## [the gate node on the way, "East Gate → Larkhaven"] when `map_id` is another map than the current one (the node is
## null when no gate leads there); [] when it is the current map (or no map there is).
func _toward(map_id: StringName) -> Array:
	if map_id == &"" or map_id == MapManager.current_id() or CreatureDB.get_map(map_id) == null:
		return []
	var maps := get_tree().get_first_node_in_group(&"map_manager") as MapManager
	var gate: Gate = maps.gate_toward(map_id) if maps != null else null
	var target := CreatureDB.get_map(map_id)
	if gate == null or target == null:
		return [null, ""]
	return [gate, "%s → %s" % [gate.data.display_name, target.display_name]]


func _npc_ring(npc_id: StringName) -> Array:
	var npc := CreatureDB.get_npc(npc_id)
	if npc == null:
		var node := giver_node(npc_id)
		return [MapMath.flat(node.global_position), NPC_RING_RADIUS] if node != null else []
	return [Vector2(npc.position.x, npc.position.z), NPC_RING_RADIUS]


## [node, label] the beam points at, or [null, ""].
func beam_goal() -> Array:
	if _has_waypoint:
		return [_waypoint_point, "Waypoint"]
	var quest := _quests.focused()
	if quest == null:
		if GameManager.is_tutorial_active() or _quests.state(FIRST_QUEST) != QuestRules.State.AVAILABLE:
			return [null, ""]
		var first := _quests.get_quest(FIRST_QUEST)
		return [giver_node(first.giver_npc_id), QuestManager.npc_name(first.giver_npc_id)]
	var progress := _quests.progress(quest.id)
	for i: int in quest.objectives.size():
		var obj: ObjectiveData = quest.objectives[i]
		if progress[i] >= obj.count:
			continue
		var elsewhere := _toward(QuestManager.objective_map(obj))
		if not elsewhere.is_empty():  # the goal is on another map: the beam points at the gate towards it
			return elsewhere
		match obj.type:
			ObjectiveData.Type.TALK:
				return [giver_node(obj.npc_id), QuestManager.npc_name(obj.npc_id)]
			ObjectiveData.Type.VISIT:
				var area := CreatureDB.get_area(obj.area_id)
				if area != null and area.map_id == MapManager.current_id():
					_place(Vector3(area.center.x, 0.0, area.center.y))
					return [_point, area.display_name]
			_:
				var camp := nearest_camp_of(obj.species, obj.area_id)
				if camp != null:
					_place(camp.position)
					return [_point, QuestManager.species_name(obj.species)]
	var turn_in := _toward(CreatureDB.map_of(quest.turn_in_npc_id))
	if not turn_in.is_empty():
		return turn_in
	return [giver_node(quest.turn_in_npc_id), QuestManager.npc_name(quest.turn_in_npc_id)]


func _place(pos: Vector3) -> void:
	_point.global_position = Vector3(pos.x, WorldTerrain.height_at(pos.x, pos.z), pos.z)


func giver_node(npc_id: StringName) -> Node3D:
	for node: Node in get_tree().get_nodes_in_group(&"quest_giver"):
		if (node as QuestGiver).get_npc_id() == npc_id:
			return node as Node3D
	return null


## The camp of `species` in `area_id` (any area when "") nearest to the player.
func nearest_camp_of(species: StringName, area_id: StringName) -> SpawnCamp:
	var spawner := get_tree().get_first_node_in_group(&"mob_spawner") as MobSpawner
	var player := get_tree().get_first_node_in_group(&"player") as Node3D
	if spawner == null or player == null:
		return null
	var best: SpawnCamp = null
	var best_d: float = INF
	for camp: MobSpawner.Camp in spawner.camps:
		if (area_id != &"" and camp.area.id != area_id) or not camp.data.species.any(func(d: CreatureData) -> bool: return d.id == species):
			continue
		var d: float = camp.data.position.distance_squared_to(player.global_position)
		if d < best_d:
			best_d = d
			best = camp.data
	return best
