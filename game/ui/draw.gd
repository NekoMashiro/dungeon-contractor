extends RefCounted
## Shared immediate-mode drawing. Screens keep their own button styles.

const FACE = preload("res://fonts/DungeonSC.ttf")
const Resources = preload("res://ui/resources.gd")
const INK := Color("#10131d")
const PANEL := Color("#191f2d")
const EDGE := Color("#354054")
const CARD := Color("#252e40")
const PAPER := Color("#f5efdf")
const SUB := Color("#acbbd0")
const GOLD := Color("#ffcc70")
const MINT := Color("#79dfba")
const VIOLET := Color("#ceabff")
const RED := Color("#ff9089")


static func box(canvas: CanvasItem, x: float, y: float, w: float, h: float, fill: Color,
		edge := Color.TRANSPARENT) -> void:
	var rect := Rect2(x, y, w, h)
	canvas.draw_rect(rect, fill)
	if edge.a:
		canvas.draw_rect(rect, edge, false, 2)


static func label(canvas: CanvasItem, x: float, y: float, text: String, fs := 18, tint := PAPER,
		width := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	if Resources.has_marks(text):
		Resources.draw_inline(canvas, FACE, Vector2(x, y), text, fs, tint, width, align)
		return
	canvas.draw_string(FACE, Vector2(x, y), text, align, width, fs, tint)


static func wrapped_label(canvas: CanvasItem, x: float, y: float, text: String, width: float,
		fs := 16, tint := PAPER, max_lines := -1, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	if Resources.has_marks(text):
		Resources.draw_wrapped(canvas, FACE, x, y, text, width, fs, tint, max_lines, align)
		return
	var flags := TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_GRAPHEME_BOUND
	canvas.draw_multiline_string(FACE, Vector2(x, y), text, align, width, fs, max_lines, tint, flags)


static func right(canvas: CanvasItem, x: float, y: float, text: String, fs := 18, tint := PAPER) -> void:
	label(canvas, x - 240, y, text, fs, tint, 240, HORIZONTAL_ALIGNMENT_RIGHT)


static func hud_button(canvas: CanvasItem, areas: Dictionary, over: String, key: String,
		x: int, y: int, w: int, h: int, msg: String, active := false, primary := false, fs := 17) -> void:
	areas[key] = Rect2(x, y, w, h)
	var fill := GOLD if primary else (Color("#453928") if active else CARD)
	if over == key:
		fill = fill.lightened(0.12)
	box(canvas, x, y, w, h, fill, GOLD if active or over == key else (fill if primary else EDGE))
	label(canvas, x, y + (h + fs) / 2 - 2, msg, fs, INK if primary else (GOLD if active else PAPER),
		w, HORIZONTAL_ALIGNMENT_CENTER)
