extends RefCounted
## Procedural dungeon tiles and building icons. The board control only displays them.

const TILE := 32
const NORTH := Vector2i.UP
const SOUTH := Vector2i.DOWN
const WEST := Vector2i.LEFT
const EAST := Vector2i.RIGHT


static func make_terrain(grid: Vector2i, dug: Dictionary, terrain: Dictionary) -> ImageTexture:
	var dims := grid * TILE
	var img := Image.create(dims.x, dims.y, false, Image.FORMAT_RGBA8)
	img.fill(Color("#111523"))
	for y in grid.y:
		for x in grid.x:
			var cell := Vector2i(x, y)
			var p := cell * TILE
			var rng := RandomNumberGenerator.new()
			rng.seed = (y * grid.x + x + 1) * 1879
			if dug.has(cell):
				_floor_tile(img, p, rng)
			else:
				_rock_tile(img, p, rng, terrain[cell])
	# Light cut edges show the perimeter of connected chambers.
	for cell: Vector2i in dug:
		var p := cell * TILE
		if not dug.has(cell + NORTH):
			_box(img, p, 0, -8, TILE, 8, "#3e3032")
			_box(img, p, 0, -8, TILE, 2, "#d1a06a")
			_box(img, p, 1, -6, 30, 4, "#8e6548")
			_box(img, p, 0, 0, TILE, 3, "#342833")
			if cell.x % 5 == 0:
				_torch(img, p + Vector2i(16, -7))
		if not dug.has(cell + SOUTH):
			_box(img, p, 0, 30, TILE, 2, "#ce9e68")
		if not dug.has(cell + WEST):
			_box(img, p, 0, 0, 4, TILE, "#46343a")
			_box(img, p, 0, 0, 2, TILE, "#c7915d")
		if not dug.has(cell + EAST):
			_box(img, p, 30, 0, 2, TILE, "#bd8658")
	return ImageTexture.create_from_image(img)


static func make_icons() -> Dictionary:
	var icons := {}
	_icon(icons, "CORE", ["27192b","833354","e64356","ff9362","fff1ae"], [
		"0000000110000000",
		"0000001441000000",
		"0100014554100010",
		"1410145333410141",
		"1510145333210151",
		"1410143332210141",
		"1210013322100121",
		"1521001221001251",
		"1432100110012341",
		"0143214554123410",
		"0015443333445100",
		"0012124444212100",
		"0144421551244410",
		"0122244334422210",
		"1455542552455541",
		"1111111111111111",
	])
	_icon(icons, "MINE", ["241d24","70422c","b86e35","ffba37","fff2a7"], [
		"0000001111000000",
		"0000113333110000",
		"0001331221331000",
		"0013310000133100",
		"0111111111111110",
		"1544333333333451",
		"1111111111111111",
		"0123100000013210",
		"0132100010012310",
		"0123100151013210",
		"0132101544102310",
		"0123115444513210",
		"1111544354451111",
		"1444444444444441",
		"1223333223333221",
		"1111111111111111",
	])
	_icon(icons, "DEN", ["16212b","235957","3ca18a","6aebc1","fff1cb"], [
		"0000001111000000",
		"0100113443110010",
		"1411333223331141",
		"1451134444311541",
		"0125511111155210",
		"0133555555553310",
		"0131555555551310",
		"0121511551151210",
		"0121511551151210",
		"0121555115551210",
		"0131155555511310",
		"0132115151112310",
		"0143211111123410",
		"1134322222234311",
		"1444444444444441",
		"1111111111111111",
	])
	icons["DEN_L"] = icons["DEN"]
	icons["BLUEPRINT"] = icons["DEN"]
	_icon(icons, "RECRUIT", ["221831","483168","7841b6","c694fb","fff0ac"], [
		"0000000110000000",
		"0000001551000000",
		"0011111551111100",
		"0155555555555510",
		"0011133443311100",
		"0001233443321000",
		"0001233553321000",
		"0001235555321000",
		"0001233553321000",
		"0001233443321000",
		"0001243443421000",
		"0001413443141000",
		"0001101441011000",
		"0000000110000000",
	])
	_icon(icons, "DIG", ["261f2a","855537","c48040","e9b35a","fff0bb"], [
		"0000000000000000",
		"0000000000111000",
		"0000111111451000",
		"0011555555111000",
		"0114444444551000",
		"0100111131555100",
		"0000001341145100",
		"0000013410145100",
		"0000134100145100",
		"0001341000141000",
		"0013410000141000",
		"0134100000100000",
		"0131000000000000",
		"0010000000000000",
	])
	return icons


static func _box(img: Image, p: Vector2i, x: int, y: int, w: int, h: int, c: Color) -> void:
	var rect := Rect2i(p.x + x, p.y + y, w, h).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	if rect.has_area():
		img.fill_rect(rect, c)


static func _rock_tile(img: Image, p: Vector2i, rng: RandomNumberGenerator, cost: int) -> void:
	var offset := Vector2(p) / Vector2(img.get_size()) - Vector2(0.5, 0.5)
	var light := rng.randf_range(0.0, 0.052) - offset.length_squared() * 0.23
	var stone := Color("#252c3c").lightened(maxf(0.0, light)).darkened(maxf(0.0, -light) * 4)
	if cost == 2:
		stone = Color("#455b79").lightened(maxf(0.0, light))
	elif cost == 0:
		stone = Color("#21152f")
	var edge := stone.lightened(0.08)
	var shade := stone.darkened(0.31)
	_box(img, p, 1, 2, 30, 29, shade)
	_box(img, p, 2, 1, 28, 3, edge)
	_box(img, p, 1, 3, 29, 24, stone)
	_box(img, p, 3, 27, 23, 2, stone)
	_box(img, p, 1, 4, 1, 18, edge)
	_box(img, p, 26, 24, 4, 3, shade)
	if rng.randf() < 0.25:
		var x := rng.randi_range(9, 21)
		_box(img, p, x, 1, 3, 5, shade)
		_box(img, p, x - 2, 6, 3, 3, shade)
		_box(img, p, x - 5, 9, 4, 2, shade)
	for n in rng.randi_range(1, 4):
		var x := rng.randi_range(3, 22)
		var y := rng.randi_range(6, 23)
		var w := rng.randi_range(2, 6)
		_box(img, p, x, y, w, 2, shade)
		_box(img, p, x, y - 1, w - 1, 1, edge)
	# Cost markings remain distinguishable without colour.
	if cost == 2:
		for x in [11, 18]:
			_box(img, p, x, 10, 4, 11, "#182337")
			_box(img, p, x, 9, 4, 10, "#a6cbf4")
	elif cost == 0:
		for i in range(-3, 4):
			_box(img, p, 14 + i * 2, 13 + i * 2, 4, 4, "#ce9bff")
			_box(img, p, 14 - i * 2, 13 + i * 2, 4, 4, "#ce9bff")


static func _floor_tile(img: Image, p: Vector2i, rng: RandomNumberGenerator) -> void:
	var c := Color("#81634e").lightened(rng.randf_range(0.0, 0.09))
	_box(img, p, 0, 0, TILE, TILE, "#493839")
	_box(img, p, 1, 1, 30, 30, c.darkened(0.22))
	_box(img, p, 1, 1, 30, 28, c)
	_box(img, p, 2, 1, 28, 1, c.lightened(0.21))
	for i in 4:
		_box(img, p, rng.randi_range(3, 23), rng.randi_range(4, 23), rng.randi_range(2, 5), 2, c.darkened(0.12))


static func _torch(img: Image, p: Vector2i) -> void:
	_box(img, p, -4, 0, 8, 8, "#392736")
	_box(img, p, -6, -3, 12, 4, "#bd763c")
	_box(img, p, -4, -11, 8, 8, "#ff702c")
	_box(img, p, 0, -15, 3, 7, "#ff9d28")
	_box(img, p, -2, -9, 4, 6, "#fff598")


static func _icon(icons: Dictionary, kind: String, palette: Array, rows: Array) -> void:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	for y in rows.size():
		for x in rows[y].length():
			var digit := int(rows[y][x])
			if digit > 0:
				img.set_pixel(x, y, Color(palette[digit - 1]))
	icons[kind] = ImageTexture.create_from_image(img)
