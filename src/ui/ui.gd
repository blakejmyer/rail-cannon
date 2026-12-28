class_name UI
extends RefCounted
## Shared look of the HUD and menus: colours, sizes and small drawing helpers.
## Everything is sized from the window height so it reads the same on a phone
## and on a desktop monitor.

const AMBER := Color(0.95, 0.71, 0.2)
const BONE := Color(0.91, 0.86, 0.78)
const DIM := Color(0.6, 0.56, 0.49)
const FAINT := Color(0.6, 0.56, 0.49, 0.45)
const RED := Color(0.9, 0.28, 0.18)
const HOT := Color(1.0, 0.5, 0.16)
const COOL := Color(0.5, 0.89, 0.88)
const PANEL := Color(0.05, 0.04, 0.03, 0.72)
const INK := Color(0.07, 0.06, 0.05)


## Pixels per design unit: the HUD is laid out for a window 700 units tall,
## which keeps the smallest words about 2 mm high on a 6-inch phone.
static func scale(ci: CanvasItem) -> float:
	return ci.get_viewport_rect().size.y / 700.0


static func text(ci: CanvasItem, pos: Vector2, s: String, size: float, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT,
		width := -1.0, bold := true) -> void:
	var f: Font = G.font_bold if bold else G.font
	var p := pos
	if align == HORIZONTAL_ALIGNMENT_CENTER and width < 0.0:
		var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, int(size)).x
		p.x -= w * 0.5
		align = HORIZONTAL_ALIGNMENT_LEFT
	elif align == HORIZONTAL_ALIGNMENT_RIGHT and width < 0.0:
		var w2 := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, int(size)).x
		p.x -= w2
		align = HORIZONTAL_ALIGNMENT_LEFT
	ci.draw_string(f, p, s, align, width, int(size), col)


## Text with a dark edge, for words drawn straight over the 3D view.
static func text_shadow(ci: CanvasItem, pos: Vector2, s: String, size: float, col: Color,
		align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var o := maxf(size * 0.07, 1.0)
	text(ci, pos + Vector2(o, o), s, size, Color(0, 0, 0, 0.75 * col.a), align)
	text(ci, pos, s, size, col, align)


static func text_width(s: String, size: float, bold := true) -> float:
	var f: Font = G.font_bold if bold else G.font
	return f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, int(size)).x


static func panel(ci: CanvasItem, r: Rect2, col := PANEL, edge := Color(0, 0, 0, 0)) -> void:
	ci.draw_rect(r, col)
	if edge.a > 0.0:
		ci.draw_rect(r, edge, false, maxf(scale(ci) * 1.5, 1.0))


## A box with the corners cut, as on the cannon's housing.
static func chamfer(ci: CanvasItem, r: Rect2, cut: float, col: Color, filled := true, width := 2.0) -> void:
	var p := PackedVector2Array([
		r.position + Vector2(cut, 0), r.position + Vector2(r.size.x, 0),
		r.position + Vector2(r.size.x, r.size.y - cut), r.position + Vector2(r.size.x - cut, r.size.y),
		r.position + Vector2(0, r.size.y), r.position + Vector2(0, cut)])
	if filled:
		ci.draw_colored_polygon(p, col)
	else:
		p.append(p[0])
		ci.draw_polyline(p, col, width, true)
