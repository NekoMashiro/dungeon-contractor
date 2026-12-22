extends RefCounted

const _TERMS := {
	"{work}": ["劳动力", "labor"],
	"{coin}": ["金", "gold"],
	"{gold}": ["金币", "gold"],
	"{population}": ["人口", "population"],
	"{population_cap}": ["人口上限", "population"],
	"{recruit}": ["招募进度", "recruit"],
	"{recruit_speed}": ["招募速度", "recruit"],
	"{command}": ["指挥点", "command"],
	"{hp}": ["生命值", "heart"],
	"{attack}": ["攻击力", "sword"],
	"{armor}": ["护甲", "shield"],
	"{attack_interval}": ["攻击间隔", "stopwatch"],
}
static var _placeholder := RegEx.create_from_string("\\{[a-z_]+\\}")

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
}


static func draw(canvas: CanvasItem, kind: String, x: int, y: int) -> void:
	canvas.draw_texture_rect(_icons[kind], Rect2(x, y, 24, 24), false)


## A resource placeholder such as {work} expands to its term followed by its icon.
static func draw_inline(canvas: CanvasItem, font: Font, baseline: Vector2, text: String,
		font_size: int, tint: Color) -> void:
	const ICON_SIZE := 18
	const GAP := 3
	var x := baseline.x
	var icon_top := roundf(baseline.y - (font.get_ascent(font_size) - font.get_descent(font_size) + ICON_SIZE) / 2.0)
	var offset := 0
	for placeholder in _placeholder.search_all(text):
		var key := placeholder.get_string()
		if not _TERMS.has(key):
			continue
		var term: Array = _TERMS[key]
		var phrase := text.substr(offset, placeholder.get_start() - offset) + String(term[0])
		canvas.draw_string(font, Vector2(x, baseline.y), phrase, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, tint)
		x += font.get_string_size(phrase, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		canvas.draw_texture_rect(_icons[term[1]], Rect2(roundf(x) + GAP, icon_top, ICON_SIZE, ICON_SIZE), false)
		x += ICON_SIZE + GAP * 2
		offset = placeholder.get_end()
	if offset < text.length():
		canvas.draw_string(font, Vector2(x, baseline.y), text.substr(offset), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, tint)


static func _sprite(colors: Array, rows: Array) -> ImageTexture:
	var image := Image.create_empty(12, 12, false, Image.FORMAT_RGBA8)
	var palette := [Color.TRANSPARENT, Color(colors[0]), Color(colors[1]), Color(colors[2])]
	for y in rows.size():
		for x in rows[y].length():
			image.set_pixel(x, y, palette[rows[y][x].to_int()])
	return ImageTexture.create_from_image(image)
