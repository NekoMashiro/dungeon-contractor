extends RefCounted
## Shared read-only modal for viewing owned/active relics across Map HUD, Army/Prepare/Camp, and Battle Replay.
const Copy = preload("res://copy.gd")

const Draw = preload("res://ui/draw.gd")
const Gifts = preload("res://domain/campaign/gifts.gd")
const PER_PAGE := 8

static var POOL_CN := {
	"GIFT": Copy.t(Copy.OPENING_GIFT),
	"SHOP": Copy.t(Copy.SHOP_RELIC),
	"RUIN": Copy.t(Copy.RUIN_RELIC),
	"CAMP": Copy.t(Copy.CAMP_RELIC),
	"CAMP_1": Copy.t(Copy.RELICS_CAMP_LOW),
	"CAMP_2": Copy.t(Copy.RELICS_CAMP_MID),
	"CAMP_3": Copy.t(Copy.RELICS_CAMP_HIGH),
}


static func sorted_relics(relic_ids: Array, rules: Dictionary) -> Array:
	var ordered: Array = []
	for raw in relic_ids:
		ordered.append(str(raw))
	var defs: Dictionary = rules.get("relics", {})
	ordered.sort_custom(func(a: String, b: String) -> bool:
		var oa := int(defs.get(a, {}).get("order", 999))
		var ob := int(defs.get(b, {}).get("order", 999))
		if oa != ob:
			return oa < ob
		return a < b
	)
	return ordered


static func page_count(count: int) -> int:
	return maxi(1, ceili(float(count) / float(PER_PAGE)))


static func draw_modal(
	canvas: CanvasItem,
	relic_ids: Array,
	rules: Dictionary,
	areas: Dictionary,
	pointer: Vector2,
	page: int = 0,
	state: Dictionary = {},
	title: String = "",
	subtitle: String = "",
	close_key: String = "close_relics",
	page_key_prefix: String = "relics_page"
) -> void:
	var ordered := sorted_relics(relic_ids, rules)
	var total_pages := page_count(ordered.size())
	var cur_page := clampi(page, 0, total_pages - 1)

	Draw.box(canvas, 0, 0, 1440, 900, Color("#080c15cc"))
	Draw.box(canvas, 180, 72, 1080, 756, Draw.PANEL, Draw.EDGE)

	var heading := title if not title.is_empty() else Copy.t(Copy.RELICS_OWNED_TITLE) % ordered.size()
	var sub := subtitle if not subtitle.is_empty() else Copy.t(Copy.RELICS_AUTO_ORDER)
	Draw.label(canvas, 216, 126, heading, 28, Draw.GOLD)
	_button(canvas, areas, pointer, close_key, 1128, 94, 96, 42, Copy.t(Copy.CLOSE))
	Draw.label(canvas, 216, 158, sub, 15, Draw.SUB, 1008)
	Draw.box(canvas, 216, 174, 1008, 1, Draw.EDGE)

	if ordered.is_empty():
		Draw.label(canvas, 180, 444, Copy.t(Copy.RELICS_NONE_ACTIVE), 22, Draw.SUB, 1080, HORIZONTAL_ALIGNMENT_CENTER)
		Draw.label(canvas, 180, 484, Copy.t(Copy.RELICS_HOW_TO_GET), 16, Draw.SUB, 1080, HORIZONTAL_ALIGNMENT_CENTER)
		return

	var cols := 2
	var cw := 492
	var ch := 128
	var start := cur_page * PER_PAGE
	var end := mini(ordered.size(), start + PER_PAGE)
	for offset in range(end - start):
		var rid: String = ordered[start + offset]
		var rdef: Dictionary = rules.get("relics", {}).get(rid, {})
		var col := offset % cols
		var row := offset / cols
		var x := 216 + col * 516
		var y := 188 + row * 136
		var pool := str(rdef.get("pool", ""))
		var status := ""
		var faded := false
		if not state.is_empty():
			status = Gifts.relic_status_text(state, rules, rid)
			faded = status.contains(Copy.t(Copy.EXPIRED)) or status == Copy.t(Copy.CONSUMED)
		Draw.box(canvas, x, y, cw, ch, Color("#1a202d") if faded else Draw.CARD, Draw.EDGE)
		Draw.label(canvas, x + 14, y + 25, "#%02d  %s" % [int(rdef.get("order", 0)), str(rdef.get("name", rid))], 17, Draw.SUB if faded else Draw.GOLD, cw - 120)
		Draw.label(canvas, x + cw - 114, y + 24, str(POOL_CN.get(pool, pool)), 13, Draw.SUB, 100, HORIZONTAL_ALIGNMENT_RIGHT)
		_wrapped(canvas, x + 14, y + 46, str(rdef.get("desc", "")), cw - 28, 13, Draw.SUB if faded else Draw.PAPER, 4)
		if pool == "GIFT" and not status.is_empty():
			Draw.label(canvas, x + 14, y + ch - 8, status, 12, Draw.SUB if faded else Draw.MINT, cw - 28)

	if total_pages > 1:
		_button(canvas, areas, pointer, "%s:-1" % page_key_prefix, 616, 782, 54, 34, "<", cur_page > 0)
		Draw.label(canvas, 674, 805, "%d / %d" % [cur_page + 1, total_pages], 16, Draw.SUB, 92, HORIZONTAL_ALIGNMENT_CENTER)
		_button(canvas, areas, pointer, "%s:1" % page_key_prefix, 770, 782, 54, 34, ">", cur_page + 1 < total_pages)
	else:
		Draw.label(canvas, 216, 806, Copy.t(Copy.RELICS_FOOTER) % ordered.size(), 14, Draw.SUB)


static func _button(canvas: CanvasItem, areas: Dictionary, pointer: Vector2, key: String,
		x: int, y: int, w: int, h: int, text: String, enabled := true) -> void:
	var rect := Rect2(x, y, w, h)
	var hover := enabled and rect.has_point(pointer)
	if enabled:
		areas[key] = rect
	var fill := Draw.CARD.lightened(0.12) if hover else (Draw.CARD if enabled else Draw.PANEL)
	var edge := Draw.GOLD if hover else Draw.EDGE
	Draw.box(canvas, x, y, w, h, fill, edge)
	Draw.label(canvas, x, y + (h + 16) / 2 - 2, text, 16, Draw.PAPER if enabled else Draw.SUB, w, HORIZONTAL_ALIGNMENT_CENTER)


static func _wrapped(canvas: CanvasItem, x: int, y: int, text: String, width: int, fs: int, tint: Color, max_lines := 3) -> void:
	var line := ""
	var cy := y
	var count := 0
	for ch in text:
		var candidate := line + ch
		if Draw.FACE.get_string_size(candidate, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > width and not line.is_empty():
			Draw.label(canvas, x, cy, line, fs, tint)
			cy += fs + 5
			count += 1
			if count >= max_lines:
				return
			line = ch
		else:
			line = candidate
	if not line.is_empty() and count < max_lines:
		Draw.label(canvas, x, cy, line, fs, tint)
