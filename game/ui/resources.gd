extends RefCounted
const Copy = preload("res://copy.gd")

static var _TERMS := {
	"{work}": [Copy.t(Copy.LABOR_FORCE), "labor"],
	"{coin}": [Copy.t(Copy.GOLD_UNIT), "gold"],
	"{gold}": [Copy.t(Copy.GOLD), "gold"],
	"{population}": [Copy.t(Copy.POPULATION), "population"],
	"{population_cap}": [Copy.t(Copy.POPULATION_CAP), "population"],
	"{recruit}": [Copy.t(Copy.TERM_RECRUIT_PROGRESS), "recruit"],
	"{recruit_speed}": [Copy.t(Copy.TERM_RECRUIT_SPEED), "recruit"],
	"{command}": [Copy.t(Copy.COMMAND), "command"],
	"{hp}": [Copy.t(Copy.HP), "heart"],
	"{attack}": [Copy.t(Copy.ATTACK_POWER), "sword"],
	"{armor}": [Copy.t(Copy.ARMOR), "shield"],
	"{attack_interval}": [Copy.t(Copy.ATTACK_INTERVAL), "stopwatch"],
	"{stun}": [Copy.t(Copy.STUN), "stun"],
	"{damage}": [Copy.t(Copy.TERM_DAMAGE), "damage"],
	"{regen}": [Copy.t(Copy.TERM_REGEN), "regen"],
	"{banish}": [Copy.t(Copy.TERM_BANISH), "banish"],
	"{work_icon}": ["", "labor"],
	"{coin_icon}": ["", "gold"],
	"{gold_icon}": ["", "gold"],
	"{population_icon}": ["", "population"],
	"{hp_icon}": ["", "heart"],
	"{attack_icon}": ["", "sword"],
	"{armor_icon}": ["", "shield"],
	"{interval_icon}": ["", "stopwatch"],
	"{stun_icon}": ["", "stun"],
	"{damage_icon}": ["", "damage"],
	"{regen_icon}": ["", "regen"],
	"{banish_icon}": ["", "banish"],
}
static var _placeholder := RegEx.create_from_string("\\{[a-z_]+\\}")
const ICON_SIZE := 18
const GAP := 3

## 12-pixel resource and attribute symbols.
static var _icons := {
	"gold": _sprite(["#824526", "#dea242", "#ffe09a"], [
		"............",
		"...111111...",
		"..13333331..",
		".1322222231.",
		".1323332231.",
		".1322322231.",
		".1322322231.",
		".1323332231.",
		".1222222221.",
		"..12222221..",
		"...111111...",
		"............",
	]),
	"population": _sprite(["#306d64", "#68c5a7", "#b4f4d8"], [
		"............",
		"..22........",
		".2332..22...",
		".2332.2332..",
		"..22..2332..",
		".......22...",
		"..22........",
		".2332..22...",
		"2333322332..",
		"23333233332.",
		"11111111111.",
		"............",
	]),
	"labor": _sprite(["#875337", "#cb986c", "#eee5cd"], [
		"............",
		"....333.....",
		"...33333....",
		"...11333....",
		"....1133....",
		".....113....",
		"....121.....",
		"...121......",
		"..121.......",
		".121........",
		".11.........",
		"............",
	]),
	"recruit": _sprite(["#634988", "#a880df", "#e3cbff"], [
		"............",
		".1111111111.",
		"..33333333..",
		"..22222222..",
		"...222222...",
		".....22.....",
		".....22.....",
		"...221122...",
		"..22233222..",
		"..23333332..",
		".1111111111.",
		"............",
	]),
	"command": _sprite(["#407a94", "#70bed7", "#c7efff"], [
		"............",
		"..33........",
		"..31222221..",
		"..31233221..",
		"..31233221..",
		"..31222221..",
		"..3122211...",
		"..31111.....",
		"..3.........",
		"..3.........",
		".1111.......",
		"............",
	]),
	"heart": _sprite(["#9b384f", "#ed6378", "#ffafad"], [
		"............",
		"..111..111..",
		".1332112221.",
		".1322222221.",
		".1222222221.",
		"..12222221..",
		"...122221...",
		"....1221....",
		".....11.....",
		"............",
		"............",
		"............",
	]),
	"sword": _sprite(["#a66a3b", "#90a5c1", "#edf4ff"], [
		"............",
		"........333.",
		".......3322.",
		"......3322..",
		".....3322...",
		"....3322....",
		"..1.322.....",
		"...122......",
		"...11.1.....",
		"..11........",
		".11.........",
		"............",
	]),
	"shield": _sprite(["#59636e", "#98a3ae", "#e3e7ea"], [
		"............",
		".3333333333.",
		".3222222213.",
		".3232222323.",
		".3222332213.",
		".3223333213.",
		".3222332213.",
		"..32233213..",
		"..32222213..",
		"...322123...",
		"....3333....",
		".....33.....",
	]),
	"stopwatch": _sprite(["#82683e", "#edbb6b", "#fff0bc"], [
		"............",
		".....33.....",
		"......2..2..",
		"...223322...",
		"..23211232..",
		"..23121232..",
		"..23122232..",
		"..23111232..",
		"...233332...",
		"....2222....",
		"............",
		"............",
	]),
	"stun": _sprite(["#6a4e12", "#f0c84a", "#fff3b0"], [
		".......2222.",
		"......2....2",
		"...2.2.....2",
		"..2332.....2",
		"2333332....2",
		".23332....2.",
		".23.32...2..",
		"23...32.2...",
		".......2....",
		".....22.....",
		"...22.......",
		"............",
	]),
	"damage": _sprite(["#bb1a34", "#fcab40", "#fff4c2"], [
		".....1......",
		"..1.121..1..",
		".1.122221...",
		"..12222221.1",
		".1222332221.",
		"11223333221.",
		".1222332221.",
		"..122322221.",
		".1.1222221..",
		"...122221.1.",
		"..1.121.1...",
		".....1......",
	]),
	"regen": _sprite(["#9b384f", "#ed6378", "#ffafad", "#1f5a2c", "#3ecf55", "#d8ffd0"], [
		".......55...",
		"..111..551..",
		".1332555555.",
		".1322555555.",
		".1222225521.",
		"..12222551..",
		"...122221...",
		"....1221....",
		".....11.....",
		"............",
		"............",
		"............",
	]),
	"banish": _sprite(["#2a3a6e", "#5a78d4", "#c5d4ff"], [
		"............",
		"..111111....",
		"..133331....",
		"..13..31....",
		"..13..31.1..",
		"..13..3131..",
		"..13..3133..",
		"..13..31.1..",
		"..133331....",
		"..111111....",
		"............",
		"............",
	]),
}


static func draw(canvas: CanvasItem, kind: String, x: int, y: int) -> void:
	canvas.draw_texture_rect(_icons[kind], Rect2(x, y, 24, 24), false)


static func has_marks(text: String) -> bool:
	for placeholder in _placeholder.search_all(text):
		if _TERMS.has(placeholder.get_string()):
			return true
	return false


## Expand `{armor}` to `护甲` for logs, tests, and MCP observation.
static func plain(text: String) -> String:
	var out := text
	for placeholder in _placeholder.search_all(text):
		var key := placeholder.get_string()
		if _TERMS.has(key):
			out = out.replace(key, _plain_term(key))
	return out


static func measure(font: Font, text: String, font_size: int) -> float:
	var width := 0.0
	for token in _tokens(text):
		width += _token_width(font, token, font_size)
	return width


## A resource placeholder such as {work} expands to its term followed by its icon.
static func draw_inline(canvas: CanvasItem, font: Font, baseline: Vector2, text: String,
		font_size: int, tint: Color, width := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var x := baseline.x
	if width > 0.0:
		var total := measure(font, text, font_size)
		if align == HORIZONTAL_ALIGNMENT_CENTER:
			x += (width - total) * 0.5
		elif align == HORIZONTAL_ALIGNMENT_RIGHT:
			x += width - total
	var icon_top := roundf(baseline.y - (font.get_ascent(font_size) - font.get_descent(font_size) + ICON_SIZE) / 2.0)
	for token in _tokens(text):
		if _TERMS.has(token):
			var term: Array = _TERMS[token]
			var phrase := String(term[0])
			if not phrase.is_empty():
				canvas.draw_string(font, Vector2(x, baseline.y), phrase, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, tint)
				x += font.get_string_size(phrase, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
			canvas.draw_texture_rect(_icons[term[1]], Rect2(roundf(x) + GAP, icon_top, ICON_SIZE, ICON_SIZE), false)
			x += ICON_SIZE + GAP * 2
		else:
			canvas.draw_string(font, Vector2(x, baseline.y), token, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, tint)
			x += font.get_string_size(token, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x


static func draw_wrapped(canvas: CanvasItem, font: Font, x: float, y: float, text: String, width: float,
		font_size: int, tint: Color, max_lines := -1, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var line := ""
	var cy := y
	var count := 0
	var line_step := font_size + 5
	for token in _tokens(text):
		var candidate := line + token
		if measure(font, candidate, font_size) > width and not line.is_empty():
			draw_inline(canvas, font, Vector2(x, cy), line, font_size, tint, width, align)
			cy += line_step
			count += 1
			if max_lines >= 0 and count >= max_lines:
				return
			line = token
		else:
			line = candidate
	if not line.is_empty() and (max_lines < 0 or count < max_lines):
		draw_inline(canvas, font, Vector2(x, cy), line, font_size, tint, width, align)


static func _tokens(text: String) -> PackedStringArray:
	var tokens := PackedStringArray()
	var offset := 0
	for placeholder in _placeholder.search_all(text):
		var key := placeholder.get_string()
		if not _TERMS.has(key):
			continue
		var start := placeholder.get_start()
		if start > offset:
			_append_chars(tokens, text.substr(offset, start - offset))
		tokens.append(key)
		offset = placeholder.get_end()
	if offset < text.length():
		_append_chars(tokens, text.substr(offset))
	return tokens


static func _append_chars(tokens: PackedStringArray, text: String) -> void:
	for ch in text:
		tokens.append(ch)


static func _token_width(font: Font, token: String, font_size: int) -> float:
	if _TERMS.has(token):
		var phrase := String(_TERMS[token][0])
		var text_w := 0.0 if phrase.is_empty() else font.get_string_size(phrase, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		return text_w + ICON_SIZE + GAP * 2
	return font.get_string_size(token, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x


static func _plain_term(key: String) -> String:
	var phrase := String(_TERMS[key][0])
	if not phrase.is_empty():
		return phrase
	match key:
		"{work_icon}":
			return Copy.t(Copy.LABOR_FORCE)
		"{coin_icon}", "{gold_icon}":
			return Copy.t(Copy.GOLD_UNIT)
		"{population_icon}":
			return Copy.t(Copy.POPULATION)
		"{hp_icon}":
			return Copy.t(Copy.HP)
		"{attack_icon}":
			return Copy.t(Copy.ATTACK_POWER)
		"{armor_icon}":
			return Copy.t(Copy.ARMOR)
		"{interval_icon}":
			return Copy.t(Copy.ATTACK_INTERVAL)
		"{stun_icon}":
			return Copy.t(Copy.STUN)
		"{damage_icon}":
			return Copy.t(Copy.TERM_DAMAGE)
		"{regen_icon}":
			return Copy.t(Copy.TERM_REGEN)
		"{banish_icon}":
			return Copy.t(Copy.TERM_BANISH)
	return ""


static func _sprite(colors: Array, rows: Array) -> ImageTexture:
	var image := Image.create_empty(12, 12, false, Image.FORMAT_RGBA8)
	var palette: Array[Color] = [Color.TRANSPARENT]
	for hex in colors:
		palette.append(Color(hex))
	for y in rows.size():
		for x in rows[y].length():
			image.set_pixel(x, y, palette[rows[y][x].to_int()])
	return ImageTexture.create_from_image(image)
