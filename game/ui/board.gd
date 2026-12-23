extends Control
## Dungeon grid. Only displays snapshots. Cell validity is decided by the session.
signal hovered(cell: Vector2i)
signal pressed(cell: Vector2i)
signal released(cell: Vector2i)
signal cancelled()
signal right_clicked(cell: Vector2i)
signal right_dragged(cell: Vector2i)

const Art = preload("res://ui/board_art.gd")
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
    _icons = Art.make_icons()


func building_icons() -> Dictionary:
    return _icons


func set_view(snapshot: Dictionary, rules: Dictionary) -> void:
    var grid := Vector2i(int(rules.globals.MAP_W), int(rules.globals.MAP_H))
    if not _terrain or _grid != grid or _state.dug != snapshot.dug or _state.seed != snapshot.seed:
        _grid = grid
        _terrain = Art.make_terrain(_grid, snapshot.dug, snapshot.terrain)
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
