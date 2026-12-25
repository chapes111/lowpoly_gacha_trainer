class_name WorldMap
extends ModalUI
## Full-screen map (M; Esc or M closes). Like every menu it locks input, which freezes combat and the mobs.
## Draws the map's baked texture with: a title cartouche and a compass rose, area circles with name and level band
## (undiscovered areas grey, "???"), the village (a house), discovered hubs (camp flags) and the gate (an arch) with
## the givers' quest markers, the player arrow, a static gold ring on the focused quest's next objective, and the
## waypoint. Hovering an area shows its name, level band and (once discovered) its species; hovering the village, a
## hub or the gate shows its name and its quest givers. Right-click on the map image sets a waypoint for the QuestBeam; right-click on it again
## clears it. Clicks outside the image or on buttons do nothing. Area labels that would overlap show the name only
## (the level band moves to the tooltip).

const MARGIN: Vector2 = Vector2(40.0, 70.0)
const NAME_SIZE: int = 15
## Right-click within this many px of the waypoint clears it.
const WAYPOINT_PICK_PX: float = 14.0
## Hovering within this many px of a place shows its tooltip (it wins over the area under it).
const POI_PICK_PX: float = 14.0
const ICON_SCALE: float = 1.5
const COMPASS_RADIUS: float = 34.0
const CARTOUCHE_INSET: float = 22.0

const COLOR_AREA: Color = Color(1.0, 0.86, 0.45)
const COLOR_FOG: Color = Color(0.32, 0.3, 0.27, 0.62)
const COLOR_RING: Color = Color(1.0, 0.8, 0.2)
const COLOR_WAYPOINT: Color = Color(0.35, 0.85, 1.0)
const COLOR_OUTLINE: Color = Color(0.12, 0.08, 0.04)
const COLOR_SCROLL: Color = Color(0.93, 0.85, 0.66)
const COLOR_SCROLL_SHADE: Color = Color(0.74, 0.62, 0.42)
const COLOR_INK: Color = Color(0.3, 0.2, 0.1)

var map: MapData
var image: TextureRect
var overlay: Control
var title_label: Label
var hint_label: Label
var close_button: Button
var tooltip: PanelContainer
var tooltip_label: Label
## One Label per area (same order as _areas); compact ones show only the name.
var area_labels: Array[Label] = []
var compact: Array[bool] = []

var _areas: Array[AreaData] = []
var _quests: QuestManager
var _tracker: QuestTracker
var _player: Node3D
var _pivot: Node3D
var _tri: PackedVector2Array = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])


func _ready() -> void:
	map = MapManager.current()
	_areas = map.get_areas() if map != null else ([] as Array[AreaData])
	super._ready()
	layer = 12
	add_to_group(&"world_map")
	get_viewport().size_changed.connect(_layout)
	_connect.call_deferred()


func _apply_texture() -> void:
	var tex := map.get_texture() if map != null else null
	image.texture = _view_texture(tex) if tex != null else null
	image.self_modulate = Color.WHITE
	if tex == null:
		image.self_modulate = Color(0.78, 0.7, 0.52)
		image.texture = PlaceholderTexture2D.new()


func _add_area_labels() -> void:
	for area: AreaData in _areas:
		var label := UIKit.make_label("", NAME_SIZE, COLOR_AREA, true)
		label.add_theme_color_override("font_outline_color", COLOR_OUTLINE)
		label.add_theme_constant_override("outline_size", 5)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		overlay.add_child(label)
		area_labels.append(label)
		compact.append(false)


## Shows another map (MapManager.map_changed): its texture, areas and title.
func set_map(new_map: MapData) -> void:
	map = new_map
	_areas = map.get_areas() if map != null else ([] as Array[AreaData])
	_apply_texture()
	for label: Label in area_labels:
		label.queue_free()
	area_labels.clear()
	compact.clear()
	_add_area_labels()
	title_label.text = map.display_name if map != null else "Map"
	tooltip.visible = false
	_layout()
	overlay.queue_redraw()


func _connect() -> void:
	var maps := get_tree().get_first_node_in_group(&"map_manager") as MapManager
	if maps != null:
		maps.map_changed.connect(set_map)
	_player = get_tree().get_first_node_in_group(&"player") as Node3D
	_pivot = _player.get_node_or_null(^"ModelPivot") as Node3D if _player != null else null
	_quests = get_tree().get_first_node_in_group(&"quest_manager") as QuestManager
	_tracker = _quests.get_node_or_null(^"QuestTracker") as QuestTracker if _quests != null else null
	if _tracker != null:
		_tracker.waypoint_changed.connect(overlay.queue_redraw)


func _build_ui() -> void:
	var dim := UIKit.make_dim_overlay(Color(0.03, 0.025, 0.02, 0.86))
	dim.mouse_filter = Control.MOUSE_FILTER_STOP  # clicks around the map land here and do nothing
	add_child(dim)
	image = TextureRect.new()
	image.name = "MapImage"
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_SCALE
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_apply_texture()
	add_child(image)
	overlay = Control.new()
	overlay.name = "MapOverlay"
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.draw.connect(_draw_overlay)
	overlay.gui_input.connect(_on_overlay_input)
	overlay.mouse_exited.connect(func() -> void: tooltip.visible = false)
	add_child(overlay)
	_add_area_labels()
	title_label = UIKit.make_label(map.display_name if map != null else "Map", 24, COLOR_INK, true)
	title_label.add_theme_color_override("font_outline_color", Color(1.0, 0.96, 0.85, 0.6))
	title_label.add_theme_constant_override("outline_size", 2)
	title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(title_label)  # on the cartouche, drawn by _draw_overlay
	hint_label = UIKit.make_label("Right-click: set or clear a waypoint   |   M or Esc: close", 14, Color(1.0, 0.95, 0.85, 0.8), true)
	hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hint_label)
	close_button = UIKit.make_button("Close", Vector2(110.0, 36.0))
	close_button.name = "CloseButton"
	close_button.pressed.connect(close)
	add_child(close_button)
	tooltip = UIKit.make_panel(Color(0.08, 0.06, 0.05, 0.94), 8)
	tooltip.name = "Tooltip"
	tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tooltip.visible = false
	tooltip_label = UIKit.make_label("", 14, Color(0.95, 0.93, 0.88))
	tooltip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tooltip.add_child(tooltip_label)
	add_child(tooltip)
	_layout()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"world_map", false, true):
		if is_open:
			close()
			get_viewport().set_input_as_handled()
		elif not GameManager.is_input_locked:
			open()
			get_viewport().set_input_as_handled()
		return
	super._unhandled_input(event)


func _on_opened() -> void:
	tooltip.visible = false
	_layout()


# --- Layout ---------------------------------------------------------------------------------------------------------

## The square map image for a screen of `screen` logical px.
static func map_rect_for(screen: Vector2) -> Rect2:
	var side: float = minf(screen.x - MARGIN.x * 2.0, screen.y - MARGIN.y * 2.0)
	return Rect2((screen - Vector2(side, side)) * 0.5, Vector2(side, side))


func _layout() -> void:
	var screen := get_viewport().get_visible_rect().size if is_inside_tree() else Vector2(1280.0, 720.0)
	var rect := map_rect_for(screen)
	image.position = rect.position
	image.size = rect.size
	overlay.position = rect.position
	overlay.size = rect.size
	var scroll := cartouche_rect()
	title_label.position = scroll.position
	title_label.size = scroll.size
	hint_label.position = Vector2(0.0, rect.end.y + 10.0)
	hint_label.size = Vector2(screen.x, 22.0)
	close_button.position = Vector2(rect.end.x - close_button.size.x, rect.position.y - 44.0)
	layout_labels(rect.size)
	overlay.queue_redraw()


## Places the area labels for a map image of `side` px; where a name plus level band would overlap another label,
## that area shows its name only. Returns the label rectangles (overlay px) for tests.
func layout_labels(side: Vector2) -> Array[Rect2]:
	var rects: Array[Rect2] = []
	var fixed: Array[Rect2] = [cartouche_rect(side), compass_rect(side)]  # labels keep clear of these too
	var font := area_labels[0].get_theme_font(&"font") if not area_labels.is_empty() else null
	for i: int in _areas.size():
		var area := _areas[i]
		var known: bool = is_area_discovered(area)
		var label := area_labels[i]
		var name_text: String = area.display_name if known else "???"
		var full_text: String = name_text + ("\n" + area.level_text() if known else "")
		var center: Vector2 = _view_uv(area.center) * side
		var full := _inside(_text_rect(font, full_text, center), side)
		var short := _inside(_text_rect(font, name_text, center), side)
		var use_full: bool = known and _is_free(full, rects) and _is_free(full, fixed)
		var r := full
		if not use_full:
			# Name only; if even that collides, slide it up or down a line at a time (it stays inside the circle).
			r = short
			for k: int in [1, -1, 2, -2]:
				if _is_free(r, rects) and _is_free(r, fixed):
					break
				r = _inside(Rect2(short.position + Vector2(0.0, short.size.y * k), short.size), side)
			if not (_is_free(r, rects) and _is_free(r, fixed)):
				r = short
		compact[i] = known and not use_full
		label.text = full_text if use_full else name_text
		label.add_theme_color_override("font_color", COLOR_AREA if known else Color(0.78, 0.76, 0.72))
		label.position = r.position
		label.size = r.size
		rects.append(r)
	return rects


## The title cartouche (overlay px): a scroll in the top-left corner of the map image.
func cartouche_rect(side: Vector2 = Vector2.ZERO) -> Rect2:
	var s := side if side != Vector2.ZERO else overlay.size
	var w: float = clampf(s.x * 0.26, 150.0, 240.0)
	return Rect2(Vector2(CARTOUCHE_INSET + 10.0, CARTOUCHE_INSET), Vector2(w, 40.0))


## The compass rose's box (overlay px), bottom-left of the map image, with room for its "N".
func compass_rect(side: Vector2 = Vector2.ZERO) -> Rect2:
	var s := side if side != Vector2.ZERO else overlay.size
	var r: float = COMPASS_RADIUS
	return Rect2(Vector2(CARTOUCHE_INSET + 6.0, s.y - CARTOUCHE_INSET - r * 2.0 - 18.0), Vector2(r * 2.0, r * 2.0 + 18.0))


## `r` moved (not resized) to lie inside the map image.
static func _inside(r: Rect2, side: Vector2) -> Rect2:
	return Rect2(r.position.clamp(Vector2.ZERO, (side - r.size).max(Vector2.ZERO)), r.size)


static func _is_free(r: Rect2, taken: Array[Rect2]) -> bool:
	for other: Rect2 in taken:
		if other.intersects(r):
			return false
	return true


func _text_rect(font: Font, text: String, center: Vector2) -> Rect2:
	var size := Vector2(90.0, 40.0)
	if font != null:
		size = font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, NAME_SIZE) + Vector2(10.0, 4.0)
	return Rect2(center - size * 0.5, size)


# --- State ----------------------------------------------------------------------------------------------------------

static func is_area_discovered(area: AreaData) -> bool:
	return GameManager.save_data.visited_zones.has(String(area.id))


func world_to_overlay(world: Vector2) -> Vector2:
	return _view_uv(world) * overlay.size


func overlay_to_world(px: Vector2) -> Vector2:
	var view := map.view_rect()
	return view.position + px / overlay.size * view.size


## A world position in the shown square: (0, 0) its north-west corner, (1, 1) its south-east (MapData.view_rect).
func _view_uv(world: Vector2) -> Vector2:
	var view := map.view_rect()
	return (world - view.position) / view.size


## The part of the baked texture (which covers the whole map) inside the shown square.
func _view_texture(tex: Texture2D) -> Texture2D:
	var view := map.view_rect()
	if view == Rect2(map.world_min, map.size()):
		return tex
	var part := AtlasTexture.new()
	part.atlas = tex
	var per_m: Vector2 = tex.get_size() / map.size()
	part.region = Rect2((view.position - map.world_min) * per_m, view.size * per_m)
	return part


## The area under an overlay point, or null.
func area_at_px(px: Vector2) -> AreaData:
	var world := overlay_to_world(px)
	for area: AreaData in _areas:
		if world.distance_to(area.center) <= area.radius:
			return area
	return null


## The discovered place (village, hub, gate) within POI_PICK_PX of an overlay point, or null.
func poi_at_px(px: Vector2) -> MapPoi:
	if map == null:
		return null
	for poi: MapPoi in map.pois:
		if GameManager.is_poi_discovered(poi) and world_to_overlay(poi.position).distance_to(px) <= POI_PICK_PX:
			return poi
	return null


## Tooltip text for a place: its name and its quest givers, each with "!" (a quest to take), "?" (one to hand in
## or in progress) or nothing.
func poi_tooltip_text(poi: MapPoi) -> String:
	var lines: PackedStringArray = [poi.display_name]
	var gate := map.get_gate(poi.id)
	if gate != null:
		var dest := CreatureDB.get_map(gate.target_map)
		lines.append("To %s" % (dest.title_with_band() if dest != null else "the unknown"))
		if gate.is_closed():
			lines.append(gate.closed_text)
		elif not gate.is_open():
			var quest := CreatureDB.get_quest(gate.unlock_quest)
			lines.append("(opens after \"%s\")" % (quest.title if quest != null else String(gate.unlock_quest)))
	var givers: PackedStringArray = []
	for npc: NpcData in CreatureDB.get_npcs(map.id):
		if npc.hub != poi.hub:
			continue
		var mark := ""
		if _quests != null:
			match _quests.marker_for(npc.npc_id):
				QuestRules.Marker.AVAILABLE, QuestRules.Marker.TOO_LOW:
					mark = "  (!)"
				QuestRules.Marker.READY, QuestRules.Marker.ACTIVE:
					mark = "  (?)"
		givers.append(npc.display_name + mark)
	if givers.is_empty():
		if gate == null:
			lines.append("No quest givers")
	else:
		lines.append("Quest givers:")
		for g: String in givers:
			lines.append("  " + g)
	return "\n".join(lines)


## Tooltip text for an area: name, level band and species once discovered; "???" before.
func tooltip_text(area: AreaData) -> String:
	if not is_area_discovered(area):
		return "???\nUndiscovered"
	var names: Array[String] = []
	for data: CreatureData in area.get_species():
		names.append(data.display_name)
	return "%s\n%s\n%s" % [area.display_name, area.level_text(), ", ".join(names)]


# --- Input ----------------------------------------------------------------------------------------------------------

func _on_overlay_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion != null:
		var poi := poi_at_px(motion.position)
		var area := area_at_px(motion.position) if poi == null else null
		tooltip.visible = poi != null or area != null
		if tooltip.visible:
			tooltip_label.text = poi_tooltip_text(poi) if poi != null else tooltip_text(area)
			tooltip.reset_size()
			var at := overlay.position + motion.position + Vector2(18.0, 12.0)
			var screen := get_viewport().get_visible_rect().size
			tooltip.position = Vector2(minf(at.x, screen.x - tooltip.size.x - 8.0), minf(at.y, screen.y - tooltip.size.y - 8.0))
		return
	var button := event as InputEventMouseButton
	if button != null and button.pressed and button.button_index == MOUSE_BUTTON_RIGHT:
		right_click(button.position)
		overlay.accept_event()


## Right-click at an overlay point: clears the waypoint when near it, otherwise sets it there. Points off the map
## image are ignored. Returns true when something changed.
func right_click(px: Vector2) -> bool:
	if _tracker == null or not Rect2(Vector2.ZERO, overlay.size).has_point(px):
		return false
	if _tracker.has_waypoint() and world_to_overlay(_tracker.get_waypoint()).distance_to(px) <= WAYPOINT_PICK_PX:
		_tracker.clear_waypoint()
	else:
		_tracker.set_waypoint(overlay_to_world(px))
	overlay.queue_redraw()
	return true


# --- Drawing --------------------------------------------------------------------------------------------------------

func _process(_delta: float) -> void:
	if is_open:
		overlay.queue_redraw()  # the player arrow; the map is static while open (the game is paused by the lock)


func _draw_overlay() -> void:
	if map == null:
		return
	_draw_frame_art()
	var px_per_m: float = overlay.size.x / map.view_rect().size.x
	for area: AreaData in _areas:
		var c := world_to_overlay(area.center)
		var r: float = area.radius * px_per_m
		if is_area_discovered(area):
			overlay.draw_circle(c, r, Color(COLOR_AREA, 0.10))
			overlay.draw_arc(c, r, 0.0, TAU, 48, Color(COLOR_AREA, 0.75), 1.5, true)
		else:
			overlay.draw_circle(c, r, COLOR_FOG)
			overlay.draw_arc(c, r, 0.0, TAU, 48, Color(0.75, 0.72, 0.66, 0.6), 1.5, true)
	if _tracker != null:
		var ring := _tracker.objective_ring()
		if not ring.is_empty():
			overlay.draw_arc(world_to_overlay(ring[0] as Vector2), float(ring[1]) * px_per_m + 3.0, 0.0, TAU, 64, COLOR_RING, 3.0, true)
	var font := overlay.get_theme_default_font()
	for poi: MapPoi in map.pois:
		if not GameManager.is_poi_discovered(poi):
			continue
		MapIcons.draw_poi(overlay, poi.kind, world_to_overlay(poi.position), ICON_SCALE)
	if _quests != null:
		for npc: NpcData in CreatureDB.get_npcs(map.id):
			var poi := _poi_of(npc)
			if poi != null and not GameManager.is_poi_discovered(poi):
				continue
			var m := _quests.marker_for(npc.npc_id)
			if m == QuestRules.Marker.NONE:
				continue
			var ready: bool = m == QuestRules.Marker.READY or m == QuestRules.Marker.ACTIVE
			var col: Color = Minimap.COLOR_YELLOW if m == QuestRules.Marker.READY or m == QuestRules.Marker.AVAILABLE else Minimap.COLOR_GREY
			var at := world_to_overlay(Vector2(npc.position.x, npc.position.z)) + Vector2(-6.0, -10.0)
			overlay.draw_string_outline(font, at, "?" if ready else "!", HORIZONTAL_ALIGNMENT_CENTER, 12.0, 18, 5, COLOR_OUTLINE)
			overlay.draw_string(font, at, "?" if ready else "!", HORIZONTAL_ALIGNMENT_CENTER, 12.0, 18, col)
	if _tracker != null and _tracker.has_waypoint():
		var w := world_to_overlay(_tracker.get_waypoint())
		overlay.draw_circle(w, 7.0, COLOR_OUTLINE)
		overlay.draw_circle(w, 5.0, COLOR_WAYPOINT)
		overlay.draw_line(w + Vector2(0.0, -6.0), w + Vector2(0.0, -20.0), COLOR_OUTLINE, 3.0)
		overlay.draw_line(w + Vector2(0.0, -6.0), w + Vector2(0.0, -20.0), COLOR_WAYPOINT, 1.5)
	if _player != null:
		var p := world_to_overlay(MapMath.flat(_player.global_position))
		var dir := Vector2.UP.rotated(MapMath.heading(_pivot.global_basis) if _pivot != null else 0.0)
		var side := Vector2(-dir.y, dir.x)
		_tri[0] = p + dir * 11.0
		_tri[1] = p - dir * 7.0 + side * 7.0
		_tri[2] = p - dir * 7.0 - side * 7.0
		overlay.draw_colored_polygon(_tri, COLOR_OUTLINE)
		_tri[0] = p + dir * 8.0
		_tri[1] = p - dir * 5.0 + side * 5.0
		_tri[2] = p - dir * 5.0 - side * 5.0
		overlay.draw_colored_polygon(_tri, Color.WHITE)


## The title cartouche (a scroll with rolled ends) and the compass rose.
func _draw_frame_art() -> void:
	var r := cartouche_rect()
	var roll := Vector2(10.0, r.size.y + 8.0)
	for end: float in [r.position.x - 6.0, r.end.x - 4.0]:
		var e := Rect2(Vector2(end, r.position.y - 4.0), roll)
		overlay.draw_rect(e.grow(1.5), COLOR_OUTLINE)
		overlay.draw_rect(e, COLOR_SCROLL_SHADE)
	overlay.draw_rect(r.grow(1.5), COLOR_OUTLINE)
	overlay.draw_rect(r, COLOR_SCROLL)
	overlay.draw_rect(r.grow(-4.0), Color(COLOR_INK, 0.55), false, 1.0)
	MapIcons.draw_compass(overlay, compass_rect().get_center() + Vector2(0.0, 9.0), COMPASS_RADIUS, overlay.get_theme_default_font())


func _poi_of(npc: NpcData) -> MapPoi:
	for poi: MapPoi in map.pois:
		if poi.hub == npc.hub:
			return poi
	return null
