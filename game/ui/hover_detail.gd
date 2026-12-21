extends Control

const Resources = preload("res://ui/resources.gd")
const FACE = preload("res://fonts/DungeonSC.ttf")
const DELAY := 0.35
const WIDTH := 360
const ROW_HEIGHT := 25

var _key := ""
var _elapsed := 0.0
var _anchor := Vector2.ZERO
var _title := ""
var _lines: Array = []
var _mouse_inside := true
var _focused := true


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	z_index = 10
	hide()
	get_window().mouse_entered.connect(func(): _mouse_inside = true)
	get_window().mouse_exited.connect(func():
		_mouse_inside = false
		clear())
	get_window().focus_entered.connect(func(): _focused = true)
	get_window().focus_exited.connect(func():
		_focused = false
		clear())


func clear() -> void:
	_key = ""
	hide()


func offer(key: String, anchor: Vector2, title: String, lines: Array, elapsed: float) -> void:
	if not _mouse_inside or not _focused:
		return
	if key != _key:
		_key = key
		_anchor = anchor
		_elapsed = 0.0
		hide()
		return
	_elapsed += elapsed
	if _elapsed < DELAY:
		return
	if visible and title == _title and lines == _lines:
		return
	_title = title
	_lines = lines
	var height := 51 + ROW_HEIGHT * lines.size()
	var bounds: Vector2 = get_parent().size
	var origin := _anchor + Vector2(18, 18)
	if origin.x + WIDTH > bounds.x - 12:
		origin.x = _anchor.x - WIDTH - 18
	if origin.y + height > bounds.y - 12:
		origin.y = _anchor.y - height - 18
	position = origin.clamp(Vector2(12, 12), (bounds - Vector2(WIDTH + 12, height + 12)).max(Vector2(12, 12)))
	size = Vector2(WIDTH, height)
	show()
	queue_redraw()


func _draw() -> void:
	var panel := Rect2(Vector2.ZERO, size)
	draw_rect(panel, Color("#141b29"))
	draw_rect(panel, Color("#63718c"), false, 2)
	draw_string(FACE, Vector2(16, 30), _title, HORIZONTAL_ALIGNMENT_LEFT, WIDTH - 32, 20, Color("#ffcc70"))
	for i in _lines.size():
		Resources.draw_inline(self, FACE, Vector2(16, 57 + i * ROW_HEIGHT), _lines[i], 16, Color("#f5efdf"))


static func combat_stats(health: String, attack: int, armor: int, interval_ms: int) -> Array:
	return [
		"{hp} %s   {attack_interval} %s 秒" % [health, str(interval_ms / 1000.0)],
		"{attack} %d   {armor} %d" % [attack, armor],
	]
