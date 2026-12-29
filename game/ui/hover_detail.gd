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


static func seconds_text(ms: int) -> String:
	return str(ms / 1000.0)


static func is_executioner(unit: Dictionary) -> bool:
	return int(unit.get("attack", 0)) >= 9999


static func ability_target(unit: Dictionary) -> String:
	var targets := maxi(1, int(unit.get("target_count", 1)))
	match unit.get("ability", ""):
		"corrode":
			return "腐蚀最靠前的有甲敌人"
		"lowest_armor":
			return "攻击护甲最低的敌人" if targets == 1 else "最多打 %d 名最低护甲敌人" % targets
		"lowest_hp":
			return "攻击剩余生命最低的敌人" if targets == 1 else "攻击剩余生命最低的 %d 名敌人" % targets
		"priority_armor_le":
			return "优先打护甲≤%d的%d名敌人" % [int(unit.get("effect", 0)), targets]
		"rightmost":
			return "优先攻击最右侧存活敌人"
	if targets > 1:
		return "最多打前排 %d 名敌人" % targets
	if is_executioner(unit):
		return "重击最前方的敌人"
	return "攻击最前方的敌人"


static func ability_effect(unit: Dictionary) -> String:
	var effect := int(unit.get("effect", 0))
	match unit.get("ability", ""):
		"corrode":
			return "每次降低 %d 点护甲，不造成伤害" % effect
		"front_armor_break":
			return "命中后各自摧毁 %d 点护甲（最低为 0）" % effect
		"stun":
			return "延后下次攻击 %s 秒" % seconds_text(effect)
	return ""


static func ability_tiebreak(unit: Dictionary) -> String:
	var targets := maxi(1, int(unit.get("target_count", 1)))
	match unit.get("ability", ""):
		"corrode":
			return "只腐蚀仍有护甲的敌人；都有甲时打最靠前的。"
		"lowest_armor":
			if targets > 1:
				return "护甲相同则打更靠前的。人数不够只打现有目标，不补位。"
			return "护甲相同则打更靠前的。"
		"lowest_hp":
			return "看当前生命值，不看比例。生命值相同则打更靠前的。"
		"priority_armor_le":
			return "先按前排选护甲≤%d的存活敌人。" % int(unit.get("effect", 0))
	if targets > 1:
		return "人数不够只打现有目标，不补位、不重复命中。"
	return "只打存活目标。"


static func ability_lines(unit: Dictionary) -> Array:
	var lines := [ability_target(unit) + "。", ability_tiebreak(unit)]
	var effect := ability_effect(unit)
	if not effect.is_empty():
		lines.append("技能：" + effect + "。")
	match unit.get("ability", ""):
		"corrode":
			lines.append("护甲降低只在本场战斗中有效。")
		"stun":
			lines.append("只延后仍存活目标的下次攻击，多次命中会叠加。")
		"priority_armor_le":
			lines.append("不足 %d 名时从前排补齐，不重复命中。" % maxi(1, int(unit.get("target_count", 1))))
	if is_executioner(unit):
		lines.append("首击也要等满间隔，伤害仍先扣护甲。")
	return lines
