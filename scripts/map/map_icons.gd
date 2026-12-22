class_name MapIcons
extends RefCounted
## Small vector icons shared by the minimap and the world map: the village (a house), a quest hub (a camp flag),
## the gate (a stone arch), plus the world map's compass rose. Each draws into the given CanvasItem's draw call at
## `p` with `s` = scale (1 = minimap size). The polygons reuse static buffers, so drawing allocates nothing.

const COLOR_OUTLINE: Color = Color(0.12, 0.08, 0.04)
const COLOR_WALL: Color = Color(0.93, 0.89, 0.78)
const COLOR_ROOF: Color = Color(0.78, 0.30, 0.22)
const COLOR_FLAG: Color = Color(0.35, 0.62, 0.95)
const COLOR_POLE: Color = Color(0.45, 0.32, 0.2)
const COLOR_STONE: Color = Color(0.72, 0.7, 0.66)
const COLOR_OPENING: Color = Color(0.2, 0.16, 0.12)
const COLOR_GOLD: Color = Color(1.0, 0.84, 0.4)

static var _poly: PackedVector2Array = PackedVector2Array()


static func _fill(points: Array[Vector2], p: Vector2, s: float) -> PackedVector2Array:
	_poly.resize(points.size())
	for i: int in points.size():
		_poly[i] = p + points[i] * s
	return _poly


static func _shape(ci: CanvasItem, points: Array[Vector2], p: Vector2, s: float, fill: Color, outline: float) -> void:
	var poly := _fill(points, p, s)
	ci.draw_colored_polygon(poly, fill)
	poly.append(poly[0])
	ci.draw_polyline(poly, COLOR_OUTLINE, outline, true)


const HOUSE_WALL: Array[Vector2] = [Vector2(-4.5, -1.0), Vector2(4.5, -1.0), Vector2(4.5, 5.0), Vector2(-4.5, 5.0)]
const HOUSE_ROOF: Array[Vector2] = [Vector2(-6.5, -0.5), Vector2(0.0, -6.5), Vector2(6.5, -0.5)]
const HOUSE_DOOR: Array[Vector2] = [Vector2(-1.2, 1.6), Vector2(1.2, 1.6), Vector2(1.2, 5.0), Vector2(-1.2, 5.0)]


## A house: pale walls, red roof, a dark door.
static func draw_village(ci: CanvasItem, p: Vector2, s: float = 1.0) -> void:
	_shape(ci, HOUSE_WALL, p, s, COLOR_WALL, 1.6 * s)
	_shape(ci, HOUSE_ROOF, p, s, COLOR_ROOF, 1.6 * s)
	ci.draw_colored_polygon(_fill(HOUSE_DOOR, p, s), COLOR_OPENING)


const FLAG: Array[Vector2] = [Vector2(-1.5, -6.5), Vector2(5.5, -4.2), Vector2(-1.5, -1.8)]


## A camp flag: a pole with a blue pennant on a small base.
static func draw_hub(ci: CanvasItem, p: Vector2, s: float = 1.0) -> void:
	ci.draw_line(p + Vector2(-1.5, -7.0) * s, p + Vector2(-1.5, 5.0) * s, COLOR_OUTLINE, 3.2 * s)
	ci.draw_line(p + Vector2(-1.5, -6.5) * s, p + Vector2(-1.5, 4.5) * s, COLOR_POLE, 1.4 * s)
	_shape(ci, FLAG, p, s, COLOR_FLAG, 1.4 * s)
	ci.draw_line(p + Vector2(-4.5, 5.0) * s, p + Vector2(1.5, 5.0) * s, COLOR_OUTLINE, 2.4 * s)


const ARCH: Array[Vector2] = [Vector2(-6.0, 5.0), Vector2(-6.0, -3.0), Vector2(-4.0, -5.5), Vector2(4.0, -5.5),
	Vector2(6.0, -3.0), Vector2(6.0, 5.0)]
const ARCH_OPENING: Array[Vector2] = [Vector2(-2.6, 5.0), Vector2(-2.6, -0.8), Vector2(-1.5, -2.4), Vector2(1.5, -2.4),
	Vector2(2.6, -0.8), Vector2(2.6, 5.0)]


## A stone arch with a dark opening.
static func draw_gate(ci: CanvasItem, p: Vector2, s: float = 1.0) -> void:
	_shape(ci, ARCH, p, s, COLOR_STONE, 1.6 * s)
	ci.draw_colored_polygon(_fill(ARCH_OPENING, p, s), COLOR_OPENING)


static func draw_poi(ci: CanvasItem, kind: MapPoi.Kind, p: Vector2, s: float = 1.0) -> void:
	match kind:
		MapPoi.Kind.VILLAGE:
			draw_village(ci, p, s)
		MapPoi.Kind.GATE:
			draw_gate(ci, p, s)
		_:
			draw_hub(ci, p, s)


## A compass rose of radius `r`: four long and four short points, the north point gold, and an "N" above it.
static func draw_compass(ci: CanvasItem, c: Vector2, r: float, font: Font) -> void:
	ci.draw_circle(c, r * 0.62, Color(0.95, 0.88, 0.7, 0.85))
	ci.draw_arc(c, r * 0.62, 0.0, TAU, 40, COLOR_OUTLINE, 1.5, true)
	ci.draw_arc(c, r * 0.54, 0.0, TAU, 40, Color(COLOR_OUTLINE, 0.6), 1.0, true)
	for k: int in 8:
		var angle: float = k * PI / 4.0
		var length: float = r if k % 2 == 0 else r * 0.62
		for half: int in 2:
			_poly.resize(4)
			_poly[0] = c + Vector2(0.0, -length).rotated(angle)
			_poly[1] = c + Vector2(0.16 * r * (1.0 if half == 0 else -1.0), -0.16 * r).rotated(angle)
			_poly[2] = c
			_poly[3] = _poly[0]
			var lit: bool = half == 0
			var col: Color = (COLOR_GOLD if lit else Color(0.75, 0.55, 0.2)) if k == 0 else (Color(0.96, 0.92, 0.82) if lit else Color(0.36, 0.28, 0.2))
			ci.draw_colored_polygon(_poly.slice(0, 3), col)
			ci.draw_polyline(_poly, COLOR_OUTLINE, 1.0, true)
	if font != null:
		var size: int = int(r * 0.5)
		var at := c + Vector2(-r, -r - 6.0)
		ci.draw_string_outline(font, at, "N", HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, size, 4, COLOR_OUTLINE)
		ci.draw_string(font, at, "N", HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, size, COLOR_GOLD)
