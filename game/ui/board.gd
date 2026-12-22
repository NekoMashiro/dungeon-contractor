extends Control
## Dungeon grid. Only displays snapshots. Cell validity is decided by the session.
signal hovered(cell: Vector2i)
signal pressed(cell: Vector2i)
signal released(cell: Vector2i)
signal cancelled()
signal right_clicked(cell: Vector2i)
signal right_dragged(cell: Vector2i)

const TILE := 32
const OUT := Vector2i(-1, -1)
const ACCENT := {
    "CORE": Color("#ff7169"), "MINE": Color("#ffd068"),
    "DEN": Color("#76ebc1"), "DEN_L": Color("#76ebc1"),
    "RECRUIT": Color("#ce9bff"),
}
const NORTH := Vector2i.UP
const SOUTH := Vector2i.DOWN
const WEST := Vector2i.LEFT
const EAST := Vector2i.RIGHT

var _grid := Vector2i(24, 20)
var _terrain: ImageTexture
var _icons: Dictionary = {}
var _state: Dictionary
var _preview: Array = []
var _affected: Array = []
var _valid: bool
var _selection: Array = []
var _pointer := OUT
var _dragging := false
var _right_sweeping := false
var _right_position := Vector2.ZERO


func _ready() -> void:
    custom_minimum_size = Vector2(768, 640)
    texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
    clip_contents = true
    mouse_exited.connect(_leave)
    get_window().focus_exited.connect(_leave)
    _make_icons()


func building_icons() -> Dictionary:
    return _icons


func set_view(snapshot: Dictionary, rules: Dictionary) -> void:
    var grid := Vector2i(int(rules.globals.MAP_W), int(rules.globals.MAP_H))
    if not _terrain or _grid != grid or _state.dug != snapshot.dug or _state.seed != snapshot.seed:
        _grid = grid
        _make_terrain(snapshot.dug, snapshot.terrain)
    _state = snapshot
    queue_redraw()


func set_preview(cells: Array, valid: bool, affected: Array = []) -> void:
    _affected = affected.duplicate()
    _preview = cells.duplicate()
    _valid = valid
    queue_redraw()


func set_selection(cells: Array) -> void:
    _selection = cells.duplicate()
    queue_redraw()


func _point(cell: Vector2i) -> void:
    if cell != _pointer:
        _pointer = cell
        hovered.emit(cell)
        queue_redraw()


func _leave() -> void:
    _point(OUT)
    _right_sweeping = false
    if _dragging:
        _dragging = false
        cancelled.emit()


func _gui_input(event: InputEvent) -> void:
    if not (event is InputEventMouseMotion or event is InputEventMouseButton):
        return
    if not Rect2(Vector2.ZERO, size).has_point(event.position):
        if _right_sweeping and (event.button_mask & MOUSE_BUTTON_MASK_RIGHT
                or event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT):
            _sweep_to(event.position)
        _leave()
        return
    var cell := Vector2i(event.position * Vector2(_grid) / size)
    _point(cell)
    if event is InputEventMouseMotion and _right_sweeping:
        if event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
            _sweep_to(event.position)
            accept_event()
        else:
            _right_sweeping = false
    if event is InputEventMouseButton:
        if event.button_index == MOUSE_BUTTON_RIGHT:
            if event.pressed:
                _dragging = false
                _right_sweeping = true
                _right_position = event.position
                right_clicked.emit(cell)
            elif _right_sweeping:
                _sweep_to(event.position)
                _right_sweeping = false
            accept_event()
        if event.button_index == MOUSE_BUTTON_LEFT and not _right_sweeping:
            if event.pressed:
                _dragging = true
                pressed.emit(_pointer)
            elif _dragging:
                _dragging = false
                released.emit(_pointer)


func _sweep_to(pos: Vector2) -> void:
    var scale_to_grid := Vector2(_grid) / size
    var start := _right_position * scale_to_grid
    var end := pos * scale_to_grid
    var steps := ceili(start.distance_to(end) * 4.0)
    var last := Vector2i(start)
    for i in range(1, steps + 1):
        var point := start.lerp(end, float(i) / steps)
        if not Rect2(Vector2.ZERO, Vector2(_grid)).has_point(point):
            break
        var cell := Vector2i(point)
        if cell != last:
            right_dragged.emit(cell)
            last = cell
    _right_position = pos


# The stone work is baked only on excavation. Grid overlays can redraw independently.
func _make_terrain(dug: Dictionary, terrain: Dictionary) -> void:
    var dims := _grid * TILE
    var img := Image.create(dims.x, dims.y, false, Image.FORMAT_RGBA8)
    img.fill(Color("#111523"))
    for y in _grid.y:
        for x in _grid.x:
            var cell := Vector2i(x, y)
            var p := cell * TILE
            var rng := RandomNumberGenerator.new()
            rng.seed = (y * _grid.x + x + 1) * 1879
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
    _terrain = ImageTexture.create_from_image(img)


func _box(img: Image, p: Vector2i, x: int, y: int, w: int, h: int, c: Color) -> void:
    var rect := Rect2i(p.x + x, p.y + y, w, h).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
    if rect.has_area():
        img.fill_rect(rect, c)


func _rock_tile(img: Image, p: Vector2i, rng: RandomNumberGenerator, cost: int) -> void:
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
            _box(img, p, 14 + i*2, 13 + i*2, 4, 4, "#ce9bff")
            _box(img, p, 14 - i*2, 13 + i*2, 4, 4, "#ce9bff")


func _floor_tile(img: Image, p: Vector2i, rng: RandomNumberGenerator) -> void:
    var c := Color("#81634e").lightened(rng.randf_range(0.0, 0.09))
    _box(img, p, 0, 0, TILE, TILE, "#493839")
    _box(img, p, 1, 1, 30, 30, c.darkened(0.22))
    _box(img, p, 1, 1, 30, 28, c)
    _box(img, p, 2, 1, 28, 1, c.lightened(0.21))
    for i in 4:
        _box(img, p, rng.randi_range(3, 23), rng.randi_range(4, 23), rng.randi_range(2, 5), 2, c.darkened(0.12))


func _torch(img: Image, p: Vector2i) -> void:
    _box(img, p, -4, 0, 8, 8, "#392736")
    _box(img, p, -6, -3, 12, 4, "#bd763c")
    _box(img, p, -4, -11, 8, 8, "#ff702c")
    _box(img, p, 0, -15, 3, 7, "#ff9d28")
    _box(img, p, -2, -9, 4, 6, "#fff598")


# Each sprite uses the same five palette slots. Source pixels are enlarged
# without filtering to fit the largest fully occupied square in the footprint.
func _icon(kind: String, palette: Array, rows: Array) -> void:
    var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
    for y in rows.size():
        for x in rows[y].length():
            var digit := int(rows[y][x])
            if digit > 0:
                img.set_pixel(x, y, Color(palette[digit - 1]))
    _icons[kind] = ImageTexture.create_from_image(img)


func _make_icons() -> void:
    _icon("CORE", ["27192b","833354","e64356","ff9362","fff1ae"], [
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
    _icon("MINE", ["241d24","70422c","b86e35","ffba37","fff2a7"], [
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
    _icon("DEN", ["16212b","235957","3ca18a","6aebc1","fff1cb"], [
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
    _icons["DEN_L"] = _icons["DEN"]
    _icon("RECRUIT", ["221831","483168","7841b6","c694fb","fff0ac"], [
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
    _icon("DIG", ["261f2a","855537","c48040","e9b35a","fff0bb"], [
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


func _draw() -> void:
    if not _terrain or _icons.is_empty():
        return
    draw_set_transform(Vector2.ZERO, 0, size / Vector2(_grid * TILE))
    draw_texture(_terrain, Vector2.ZERO)
    for cell: Vector2i in _state.roads:
        draw_rect(Rect2(cell * TILE + Vector2i(13, 13), Vector2i(6, 6)), Color("#79dfba"))
    for building: Dictionary in _state.buildings:
        _room(building, false)
    for order: Dictionary in _state.orders:
        _room(order, true)
    if not _selection.is_empty():
        _outline(_selection, Color("#fff1b2"), 3)
    if not _preview.is_empty():
        var tint := Color("#6affbe") if _valid else Color("#ff5d61")
        for cell: Vector2i in _preview:
            _tile(cell, Color(tint, 0.37))
        _outline(_preview, tint, 3)
    elif _pointer != OUT:
        _tile(_pointer, Color("#ffffff22"))
        _outline([_pointer], Color("#fff0c5"), 2)
    if not _affected.is_empty():
        for cell: Vector2i in _affected:
            _tile(cell, Color("#ff5d6160"))
        _outline(_affected, Color("#ff9089"), 4)


func _tile(cell: Vector2i, c: Color) -> void:
    draw_rect(Rect2(cell * TILE, Vector2(TILE, TILE)), c)


func _outline(cells: Array, tint: Color, width: int) -> void:
    var members := {}
    for cell: Vector2i in cells:
        members[cell] = true
    for cell: Vector2i in cells:
        var p := cell * TILE
        if not members.has(cell + NORTH):
            draw_rect(Rect2(p.x, p.y, TILE, width), tint)
        if not members.has(cell + SOUTH):
            draw_rect(Rect2(p.x, p.y + TILE - width, TILE, width), tint)
        if not members.has(cell + WEST):
            draw_rect(Rect2(p.x, p.y, width, TILE), tint)
        if not members.has(cell + EAST):
            draw_rect(Rect2(p.x + TILE - width, p.y, width, TILE), tint)


func _room(item: Dictionary, pending: bool) -> void:
    var cells: Array = item.cells
    if cells.is_empty():
        return
    var accent: Color = ACCENT.get(item.type, Color("#ffbe64"))
    var center := Vector2.ZERO
    for cell: Vector2i in cells:
        center += Vector2(cell)
        var p := cell * TILE
        if pending:
            _tile(cell, Color("#302437c9"))
            for i in 3:
                var a := Vector2(p) + Vector2(4 + i * 8, 12)
                draw_line(a, a + Vector2(8, -8), Color(accent, 0.36), 3)
        else:
            _tile(cell, accent.darkened(0.74))
            draw_rect(Rect2(p.x + 2, p.y + 2, 28, 26), accent.darkened(0.62))
            draw_rect(Rect2(p.x + 4, p.y + 2, 24, 2), accent.darkened(0.47))
            draw_rect(Rect2(p.x + 5, p.y + 5, 3, 3), accent)
            draw_rect(Rect2(p.x + 24, p.y + 23, 3, 3), accent)
    _outline(cells, accent, 2)
    center /= float(cells.size())
    var origin: Vector2i = cells[0]
    var span := 1
    for cell: Vector2i in cells:
        if cells.has(cell + EAST) and cells.has(cell + SOUTH) and cells.has(cell + EAST + SOUTH):
            origin = cell
            span = 2
            break
        if Vector2(cell).distance_squared_to(center) < Vector2(origin).distance_squared_to(center):
            origin = cell
    var side := TILE * span
    var icon_size := (side - 16) if span == 2 else 24
    var pos := Vector2(origin * TILE) + Vector2.ONE * ((side - icon_size) * 0.5)
    if pending:
        pos.y -= 2
    var area := Rect2(pos, Vector2.ONE * icon_size)
    draw_texture_rect(_icons[item.type], area, false, Color.WHITE if not pending else Color("#ffffffa8"))
    if pending and (item.type != "DIG" or item.work > 1):
        var bar := Rect2(origin.x * TILE + 4, origin.y * TILE + side - 8, side - 8, 5)
        draw_rect(bar, Color("#100e18"))
        bar.size.x *= float(item.progress) / maxf(1, item.work)
        draw_rect(bar, accent)
    if pending:
        _badge(cells, _state.eta.get(item.id, 0))


func _badge(cells: Array, turns: int) -> void:
    var corner: Vector2i = cells[0]
    for cell: Vector2i in cells:
        if cell.y < corner.y or (cell.y == corner.y and cell.x > corner.x):
            corner = cell
    var p := corner * TILE + Vector2i(13, 2)
    var palette := [Color("#b7c2da"), Color("#79efc1"), Color("#ffcf78"), Color("#ceabff")]
    draw_rect(Rect2(p, Vector2(17,17)), Color("#10131d"))
    if turns == 0:
        for x in [3, 7, 11]:
            draw_rect(Rect2(p+Vector2i(x,7), Vector2(3,3)), palette[0])
        return
    draw_string(preload("res://fonts/DungeonSC.ttf"), Vector2(p)+Vector2(0,13),
        str(turns), HORIZONTAL_ALIGNMENT_CENTER, 17, 14, palette[turns])
