class_name Minimap
extends Control
## Round HUD minimap (top right, inside GameHUD so cinematics hide it): a window onto the map's baked texture
## through minimap.gdshader, no 3D render. Every frame only the shader's centre/angle and the player arrow change
## (no allocations); the icons are collected at ICON_HZ into fixed arrays: quest "!"/"?" from
## QuestManager.marker_for for NPCs in range, the village, discovered hubs and the gate, plus a rim arrow toward
## the gold beam's target when it is out of range. North up, or turning with the camera (MapSettings).
## Zoom with - / = or the frame buttons. It also discovers points of interest (DISCOVER_SECONDS), even when hidden.

const SIZE: float = 180.0
const MARGIN: float = 16.0
const LABEL_HEIGHT: float = 24.0
## Icons stay this many px inside the rim.
const ICON_INSET: float = 12.0
const ICON_SECONDS: float = 0.1
const DISCOVER_SECONDS: float = 0.5
const SHADER: Shader = preload("res://scripts/map/minimap.gdshader")

enum Icon { VILLAGE, HUB, GATE, MARK_AVAILABLE, MARK_TOO_LOW, MARK_ACTIVE, MARK_READY }

const COLOR_YELLOW: Color = Color(1.0, 0.82, 0.1)
const COLOR_GREY: Color = Color(0.7, 0.7, 0.7)
const COLOR_OUTLINE: Color = Color(0.12, 0.08, 0.04)
const COLOR_ARROW: Color = Color(1.0, 0.85, 0.35)

const P_CENTER: StringName = &"center_uv"
const P_SPAN: StringName = &"half_span_uv"
const P_ANGLE: StringName = &"angle"

var map: MapData
var frame: Control
var map_rect: ColorRect
var icons: Control
var arrow: Control
var north_label: Label
var area_label: Label
var zoom_in_button: Button
var zoom_out_button: Button

var _mat: ShaderMaterial
var _player: Node3D
var _pivot: Node3D
var _npcs: Array[NpcData] = []
var _quests: QuestManager
var _tracker: QuestTracker
var _icon_tick: float = 0.0
var _discover_tick: float = 0.0
var _center: Vector2 = Vector2.ZERO
var _angle: float = 0.0
var _metres_per_px: float = 1.0
## Icons collected at ICON_HZ (fixed capacity; _icon_count are in use).
var _icon_pos: PackedVector2Array = PackedVector2Array()
var _icon_kind: PackedInt32Array = PackedInt32Array()
var _icon_id: Array[StringName] = []
var _icon_count: int = 0
var _goal_out: bool = false
var _goal_dir: Vector2 = Vector2.UP
var _tri: PackedVector2Array = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
var _shown_setting: bool = true


func _ready() -> void:
	name = "Minimap"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_left = 1.0
	anchor_right = 1.0
	offset_left = -(SIZE + MARGIN)
	offset_right = -MARGIN
	offset_top = MARGIN
	offset_bottom = MARGIN + SIZE + LABEL_HEIGHT
	map = MapManager.current()
	_npcs = CreatureDB.get_npcs(map.id if map != null else MapManager.DEFAULT_MAP)
	_build()
	var capacity: int = _npcs.size() + (map.pois.size() if map != null else 0)
	_icon_pos.resize(capacity)
	_icon_kind.resize(capacity)
	_icon_id.resize(capacity)
	set_map(map)
	_apply_zoom()
	_connect.call_deferred()


func _build() -> void:
	frame = Control.new()
	frame.name = "Frame"
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.size = Vector2(SIZE, SIZE)
	add_child(frame)
	map_rect = ColorRect.new()
	map_rect.name = "MapView"
	map_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_rect.size = Vector2(SIZE, SIZE)
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	map_rect.material = _mat
	frame.add_child(map_rect)
	icons = Control.new()
	icons.name = "Icons"
	icons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icons.size = Vector2(SIZE, SIZE)
	icons.draw.connect(_draw_icons)
	frame.add_child(icons)
	arrow = Control.new()
	arrow.name = "PlayerArrow"
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arrow.size = Vector2(16.0, 16.0)
	arrow.position = Vector2(SIZE, SIZE) * 0.5 - arrow.size * 0.5
	arrow.pivot_offset = arrow.size * 0.5
	arrow.draw.connect(_draw_arrow)
	frame.add_child(arrow)
	north_label = UIKit.make_label("N", 13, Color(1.0, 0.95, 0.8), true)
	north_label.add_theme_color_override("font_outline_color", COLOR_OUTLINE)
	north_label.add_theme_constant_override("outline_size", 5)
	north_label.size = Vector2(18.0, 18.0)
	north_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(north_label)
	# Round buttons on the rim, bottom right (WoW style).
	var c := Vector2(SIZE, SIZE) * 0.5
	zoom_in_button = _small_button("+", c + Vector2.from_angle(deg_to_rad(28.0)) * (SIZE * 0.5 - 4.0), func() -> void: zoom_by(-1))
	zoom_out_button = _small_button("-", c + Vector2.from_angle(deg_to_rad(52.0)) * (SIZE * 0.5 - 4.0), func() -> void: zoom_by(1))
	area_label = UIKit.make_label("", 14, Color(1.0, 0.9, 0.65), true)
	area_label.name = "AreaName"
	area_label.add_theme_color_override("font_outline_color", COLOR_OUTLINE)
	area_label.add_theme_constant_override("outline_size", 5)
	area_label.position = Vector2(-20.0, SIZE + 2.0)
	area_label.size = Vector2(SIZE + 40.0, LABEL_HEIGHT - 2.0)
	area_label.clip_text = true
	area_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(area_label)


func _small_button(text: String, pos: Vector2, on_press: Callable) -> Button:
	var b := Button.new()
	b.name = "ZoomIn" if text == "+" else "ZoomOut"
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 15)
	b.add_theme_constant_override("outline_size", 0)
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var box := StyleBoxFlat.new()
		box.bg_color = {"normal": Color(0.2, 0.14, 0.08), "hover": Color(0.32, 0.23, 0.12),
			"pressed": Color(0.14, 0.1, 0.06), "disabled": Color(0.2, 0.14, 0.08, 0.6)}[state]
		box.border_color = Color(0.78, 0.64, 0.38)
		box.set_border_width_all(2)
		box.set_corner_radius_all(10)
		b.add_theme_stylebox_override(state, box)
	b.add_theme_color_override("font_color", Color(1.0, 0.92, 0.7))
	b.add_theme_color_override("font_disabled_color", Color(0.6, 0.55, 0.45))
	b.custom_minimum_size = Vector2(20.0, 20.0)
	b.size = Vector2(20.0, 20.0)
	b.position = pos - b.size * 0.5
	b.pressed.connect(on_press)
	frame.add_child(b)
	return b


func _connect() -> void:
	var maps := get_tree().get_first_node_in_group(&"map_manager") as MapManager
	if maps != null:
		maps.map_changed.connect(_on_map_changed)
	_player = get_tree().get_first_node_in_group(&"player") as Node3D
	_pivot = _player.get_node_or_null(^"ModelPivot") as Node3D if _player != null else null
	_quests = get_tree().get_first_node_in_group(&"quest_manager") as QuestManager
	_tracker = _quests.get_node_or_null(^"QuestTracker") as QuestTracker if _quests != null else null


## Another map is current: its givers, places and texture.
func _on_map_changed(new_map: MapData) -> void:
	_npcs = CreatureDB.get_npcs(new_map.id)
	var capacity: int = _npcs.size() + new_map.pois.size()
	_icon_pos.resize(capacity)
	_icon_kind.resize(capacity)
	_icon_id.resize(capacity)
	_icon_count = 0
	set_map(new_map)


func set_map(new_map: MapData) -> void:
	map = new_map
	var tex := map.get_minimap_texture() if map != null else null
	_mat.set_shader_parameter(&"map_tex", tex)
	_mat.set_shader_parameter(&"has_tex", tex != null)


func set_area_name(text: String) -> void:
	area_label.text = text


## Zoom steps: +1 = out (more metres), -1 = in.
func zoom_by(steps: int) -> void:
	MapSettings.set_zoom(MapSettings.zoom() + steps)
	_apply_zoom()
	_icon_tick = 0.0


func _apply_zoom() -> void:
	_metres_per_px = MapSettings.zoom_metres() / SIZE
	if map != null:
		_mat.set_shader_parameter(P_SPAN, Vector2(MapSettings.zoom_metres() * 0.5, MapSettings.zoom_metres() * 0.5) / map.size())
	zoom_in_button.disabled = MapSettings.zoom() == 0
	zoom_out_button.disabled = MapSettings.zoom() == MapSettings.ZOOM_METRES.size() - 1


func get_metres_per_px() -> float:
	return _metres_per_px


func get_angle() -> float:
	return _angle


## Pixels from the centre to where icons stop (and edge arrows sit).
func icon_radius() -> float:
	return SIZE * 0.5 - ICON_INSET


func _unhandled_input(event: InputEvent) -> void:
	if GameManager.is_input_locked or not frame.visible or event.is_echo():
		return
	if event.is_action_pressed(&"minimap_zoom_in"):
		zoom_by(-1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"minimap_zoom_out"):
		zoom_by(1)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _player == null:
		return
	_center = MapMath.flat(_player.global_position)
	_discover_tick -= delta
	if _discover_tick <= 0.0:
		_discover_tick = DISCOVER_SECONDS
		discover_nearby()
	var show: bool = MapSettings.shows_minimap()
	if show != _shown_setting:
		_shown_setting = show
		frame.visible = show
	if not show or not is_visible_in_tree() or map == null:
		return
	var cam := get_viewport().get_camera_3d()
	_angle = MapMath.heading(cam.global_basis) if MapSettings.rotates() and cam != null else 0.0
	_mat.set_shader_parameter(P_CENTER, MapMath.world_to_uv(map, _center))
	_mat.set_shader_parameter(P_ANGLE, _angle)
	var facing: float = MapMath.heading(_pivot.global_basis) if _pivot != null else 0.0
	arrow.rotation = facing - _angle
	north_label.position = Vector2(SIZE, SIZE) * 0.5 + Vector2(0.0, -(SIZE * 0.5 - 9.0)).rotated(-_angle) - north_label.size * 0.5
	_icon_tick -= delta
	if _icon_tick <= 0.0:
		_icon_tick = ICON_SECONDS
		collect_icons()


## Discovers every point of interest within its radius of the player.
func discover_nearby() -> void:
	if map == null:
		return
	for poi: MapPoi in map.pois:
		if not poi.always_known and _center.distance_squared_to(poi.position) <= poi.discover_radius * poi.discover_radius:
			if GameManager.discover_poi(poi):
				GameManager.toast("Discovered %s" % poi.display_name)


## Fills the icon arrays (positions in px from the minimap centre) and the rim arrow, then redraws.
func collect_icons() -> void:
	_icon_count = 0
	var limit: float = icon_radius()
	if map != null:
		for poi: MapPoi in map.pois:
			if GameManager.is_poi_discovered(poi):
				var kind: int = Icon.VILLAGE if poi.kind == MapPoi.Kind.VILLAGE else (Icon.GATE if poi.kind == MapPoi.Kind.GATE else Icon.HUB)
				_add_icon(poi.position, kind, poi.id, limit)
	if _quests != null:
		for npc: NpcData in _npcs:
			var m := _quests.marker_for(npc.npc_id)
			if m != QuestRules.Marker.NONE:
				_add_icon(Vector2(npc.position.x, npc.position.z), marker_icon(m), npc.npc_id, limit)
	_goal_out = false
	var goal := _goal_node()
	if goal != null:
		var off := MapMath.to_minimap(MapMath.flat(goal.global_position), _center, _metres_per_px, _angle)
		if off.length() > limit:
			_goal_out = true
			_goal_dir = off.normalized()
	icons.queue_redraw()


static func marker_icon(m: QuestRules.Marker) -> int:
	match m:
		QuestRules.Marker.READY:
			return Icon.MARK_READY
		QuestRules.Marker.ACTIVE:
			return Icon.MARK_ACTIVE
		QuestRules.Marker.TOO_LOW:
			return Icon.MARK_TOO_LOW
	return Icon.MARK_AVAILABLE


func _add_icon(world: Vector2, kind: int, id: StringName, limit: float) -> void:
	var off := MapMath.to_minimap(world, _center, _metres_per_px, _angle)
	if off.length() > limit or _icon_count >= _icon_pos.size():
		return
	_icon_pos[_icon_count] = off
	_icon_kind[_icon_count] = kind
	_icon_id[_icon_count] = id
	_icon_count += 1


func _goal_node() -> Node3D:
	if _tracker == null or _tracker.marker == null or _tracker.marker.suppressed:
		return null
	return _tracker.marker.get_target()


## For tests: [[id, Icon, offset px], ...] of the icons on the minimap now, and whether a rim arrow shows.
func icon_snapshot() -> Array:
	var out: Array = []
	for i: int in _icon_count:
		out.append([_icon_id[i], _icon_kind[i], _icon_pos[i]])
	return out


func has_goal_arrow() -> bool:
	return _goal_out


func _draw_icons() -> void:
	var c := Vector2(SIZE, SIZE) * 0.5
	var font := get_theme_default_font()
	for i: int in _icon_count:
		var p: Vector2 = c + _icon_pos[i]
		match _icon_kind[i]:
			Icon.VILLAGE:
				MapIcons.draw_village(icons, p)
			Icon.HUB:
				MapIcons.draw_hub(icons, p)
			Icon.GATE:
				MapIcons.draw_gate(icons, p)
			_:
				var ready: bool = _icon_kind[i] == Icon.MARK_READY or _icon_kind[i] == Icon.MARK_ACTIVE
				var col: Color = COLOR_YELLOW if _icon_kind[i] == Icon.MARK_READY or _icon_kind[i] == Icon.MARK_AVAILABLE else COLOR_GREY
				var text: String = "?" if ready else "!"
				var at := p + Vector2(-6.0, -4.0)
				icons.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_CENTER, 12.0, 17, 5, COLOR_OUTLINE)
				icons.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_CENTER, 12.0, 17, col)
	if _goal_out:
		var tip: Vector2 = c + _goal_dir * (icon_radius() + 6.0)
		var side := Vector2(-_goal_dir.y, _goal_dir.x) * 6.0
		_tri[0] = tip
		_tri[1] = tip - _goal_dir * 11.0 + side
		_tri[2] = tip - _goal_dir * 11.0 - side
		icons.draw_colored_polygon(_tri, COLOR_OUTLINE)
		var inner := tip - _goal_dir * 2.0
		_tri[0] = inner
		_tri[1] = inner - _goal_dir * 7.5 + side * 0.62
		_tri[2] = inner - _goal_dir * 7.5 - side * 0.62
		icons.draw_colored_polygon(_tri, COLOR_ARROW)


func _draw_arrow() -> void:
	var c := arrow.size * 0.5
	var pts := PackedVector2Array([c + Vector2(0.0, -8.0), c + Vector2(6.0, 7.0), c + Vector2(0.0, 3.5), c + Vector2(-6.0, 7.0)])
	arrow.draw_colored_polygon(pts, Color.WHITE)
	pts.append(pts[0])
	arrow.draw_polyline(pts, COLOR_OUTLINE, 1.5, true)
