extends Control
## Dungeon grid. Only displays snapshots. Cell validity is decided by the session.
const Copy = preload("res://copy.gd")
signal hovered(cell: Vector2i)
signal pressed(cell: Vector2i)
signal released(cell: Vector2i)
signal cancelled()
signal right_clicked(cell: Vector2i)
signal right_dragged(cell: Vector2i)

const Art = preload("res://ui/board_art.gd")
const Mining = preload("res://domain/world/mining.gd")
const TILE := 32
const OUT := Vector2i(-1, -1)
const ACCENT := {
    "CORE": Color("#ff7169"), "MINE": Color("#ffd068"),
    "BLUEPRINT": Color("#76ebc1"),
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
var _origin := Vector2.ZERO
var _zoom := 1.0
var _base_zoom := 1.0
var _panning := false
var _right_inset := 24.0
var _bottom_inset := 220.0


func _ready() -> void:
    texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
    clip_contents = true
    resized.connect(_resize_camera)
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


func reset_camera() -> void:
    _resize_camera()
    _zoom = _base_zoom
    focus_cell(Vector2(_grid) / 2.0)


func _resize_camera() -> void:
    var available := size - Vector2(48, 202)
    var map_size := Vector2(_grid * TILE)
    _base_zoom = maxf(0.25, minf(available.x / map_size.x, available.y / map_size.y))
    var max_zoom := _base_zoom * (5.0 if _grid.x >= 40 else 3.0)
    _zoom = clampf(_zoom, _base_zoom * 0.65, max_zoom)
    _limit_camera()


func focus_cell(cell: Vector2) -> void:
    var safe_center := Vector2((size.x + 24 - _right_inset) / 2.0,
        (size.y + 110 - _bottom_inset) / 2.0)
    _origin = safe_center - cell * TILE * _zoom
    _limit_camera()


func set_hud_insets(right: float, bottom: float) -> void:
    _right_inset = right
    _bottom_inset = bottom


func _limit_camera() -> void:
    var map_size := Vector2(_grid * TILE) * _zoom
    var margin := Vector2.ONE * TILE * _zoom
    var start := Vector2(24, 110)
    var end := size - Vector2(_right_inset, _bottom_inset)
    _origin = _origin.clamp((end - map_size - margin).min(start - margin),
        (start + margin).max(end - map_size + margin))
    queue_redraw()


func pan_by(delta: Vector2) -> void:
    _origin += delta
    _limit_camera()


func cell_center(cell: Vector2i) -> Vector2:
    return _origin + (Vector2(cell) + Vector2(0.5, 0.5)) * TILE * _zoom


func cell_at(pos: Vector2) -> Vector2i:
    var point := (pos - _origin) / (TILE * _zoom)
    if not Rect2(Vector2.ZERO, Vector2(_grid)).has_point(point):
        return OUT
    return Vector2i(point)


func refresh_pointer(blocked: bool) -> void:
    _point(OUT if blocked or _panning else cell_at(get_local_mouse_position()))


func stop_map_gesture() -> void:
    _dragging = false
    _right_sweeping = false
    _panning = false
    _point(OUT)


func is_interacting() -> bool:
    return _dragging or _right_sweeping or _panning


func is_panning() -> bool:
    return _panning


func _point(cell: Vector2i) -> void:
    if cell != _pointer:
        _pointer = cell
        hovered.emit(cell)
        queue_redraw()


func _leave() -> void:
    var was_dragging := _dragging
    stop_map_gesture()
    if was_dragging:
        cancelled.emit()


func _gui_input(event: InputEvent) -> void:
    if not (event is InputEventMouseMotion or event is InputEventMouseButton):
        return
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_MIDDLE:
        _panning = event.pressed and not _dragging and not _right_sweeping
        refresh_pointer(false)
        accept_event()
        return
    if _panning:
        if event is InputEventMouseMotion:
            pan_by(event.relative)
        accept_event()
        return
    if event is InputEventMouseButton and event.pressed and not _dragging and not _right_sweeping:
        if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
            var factor := 1.15 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.15
            var previous := _zoom
            var max_zoom := _base_zoom * (5.0 if _grid.x >= 40 else 3.0)
            _zoom = clampf(_zoom * factor, _base_zoom * 0.65, max_zoom)
            _origin = event.position - (event.position - _origin) * (_zoom / previous)
            _limit_camera()
            refresh_pointer(false)
            accept_event()
            return
    var cell := cell_at(event.position)
    if cell == OUT:
        if event is InputEventMouseButton and not event.pressed:
            _leave()
        else:
            _point(OUT)
            if _right_sweeping:
                _sweep_to(event.position)
        return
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
    var start := (_right_position - _origin) / (TILE * _zoom)
    var end := (pos - _origin) / (TILE * _zoom)
    var steps := ceili(start.distance_to(end) * 4.0)
    var grid_rect := Rect2(Vector2.ZERO, Vector2(_grid))
    var last := Vector2i(start) if grid_rect.has_point(start) else OUT
    for i in range(1, steps + 1):
        var point := start.lerp(end, float(i) / steps)
        if not grid_rect.has_point(point):
            last = OUT
            continue
        var cell := Vector2i(point)
        if cell != last:
            right_dragged.emit(cell)
            last = cell
    _right_position = pos


func _draw() -> void:
    if not _terrain or _icons.is_empty():
        return
    draw_rect(Rect2(Vector2.ZERO, size), Color("#111626"))
    draw_rect(Rect2(_origin - Vector2.ONE, Vector2(_grid * TILE) * _zoom + Vector2(2, 2)), Color("#384258"))
    draw_set_transform(_origin, 0, Vector2.ONE * _zoom)
    draw_texture(_terrain, Vector2.ZERO)
    _draw_ore_and_sites()
    for cell: Vector2i in _state.roads:
        draw_rect(Rect2(cell * TILE + Vector2i(13, 13), Vector2i(6, 6)), Color("#79dfba"))
    for building: Dictionary in _state.buildings:
        _room(building, false)
    for order: Dictionary in _state.orders:
        if str(order.get("type", "")) == "RUIN":
            continue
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


func _draw_ore_and_sites() -> void:
    var font := preload("res://fonts/DungeonSC.ttf")
    var ore: Dictionary = _state.get("ore", {})
    for cell_v in ore:
        var cell: Vector2i = cell_v
        var rem := int(ore[cell])
        var p := Vector2(cell * TILE)
        if rem > 0:
            draw_rect(Rect2(p + Vector2(2, 2), Vector2(TILE - 4, TILE - 4)), Color("#ef941a88"))
            draw_rect(Rect2(p + Vector2(2, 2), Vector2(TILE - 4, TILE - 4)), Color("#ffd068"), false, 2)
            draw_string(font, p + Vector2(0, 22), str(rem), HORIZONTAL_ALIGNMENT_CENTER, TILE, 12, Color("#fff5d6"))
        else:
            draw_rect(Rect2(p + Vector2(4, 4), Vector2(TILE - 8, TILE - 8)), Color("#3d3a3680"))
    for site: Dictionary in _state.get("sites", []):
        if site.get("resolved", false):
            continue
        var anchor: Vector2i = site.anchor
        var rect := Rect2(Vector2(anchor * TILE) + Vector2(2, 2), Vector2(TILE * 2 - 4, TILE * 2 - 4))
        var revealed: bool = bool(site.get("revealed", false))
        var scouted: bool = bool(site.get("scouted", false))
        var connected: bool = bool(site.get("connected", false))
        var fill := Color("#554178")
        var edge := Color("#ceabff")
        var mark := "?"
        if revealed or scouted:
            mark = str(site.get("mark", "!"))
            match str(site.get("kind", "")):
                "SHOP":
                    fill = Color("#6e4d1c")
                    edge = Color("#ffd068")
                "RUIN":
                    fill = Color("#1f5961")
                    edge = Color("#76ebc1")
                "CAMP":
                    fill = Color("#692433")
                    edge = Color("#ff7d7d")
                _:
                    fill = Color("#6b4f9c")
                    edge = Color("#ceabff")
            if not connected:
                fill = fill.darkened(0.28)
                edge = edge.darkened(0.25)
        draw_rect(rect, fill)
        draw_rect(rect, edge, false, 2 if not connected else 3)
        var ruin_ord := {}
        if str(site.get("kind", "")) == "RUIN":
            for ord_item in _state.get("orders", []):
                if str(ord_item.get("type", "")) == "RUIN" and str(ord_item.get("site_id", "")) == str(site.get("id", "")):
                    ruin_ord = ord_item
                    break
        if ruin_ord.is_empty():
            draw_string(font, rect.position + Vector2(0, 42), mark, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 30, Color("#fff5e6"))
        else:
            var paused := bool(ruin_ord.get("paused", false))
            var prog := int(ruin_ord.get("progress", 0))
            var work := maxi(1, int(ruin_ord.get("work", 10)))
            var tag := Copy.t(Copy.PAUSE) if paused else (Copy.t(Copy.MARK_EXPLORE) if str(ruin_ord.get("mode", "")) == "explore" else Copy.t(Copy.MARK_DISMANTLE))
            draw_string(font, rect.position + Vector2(0, 29), tag, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 22,
                Color("#ffcc70") if paused else Color("#fff5e6"))
            draw_string(font, rect.position + Vector2(0, 46), "%d/%d" % [prog, work], HORIZONTAL_ALIGNMENT_CENTER,
                rect.size.x, 12, Color("#ffcc70") if paused else Color("#d7fff0"))
            var bar_w := rect.size.x - 10
            var bx := rect.position.x + 5
            var by := rect.position.y + rect.size.y - 9
            draw_rect(Rect2(bx, by, bar_w, 5), Color("#10131dcc"))
            draw_rect(Rect2(bx, by, bar_w * float(prog) / float(work), 5),
                Color("#ffcc70") if paused else Color("#79dfba"))
        if (revealed or scouted) and not connected:
            draw_rect(Rect2(rect.position + Vector2(2, 2), Vector2(28, 13)), Color("#10131dd8"))
            draw_string(font, rect.position + Vector2(2, 12), Copy.t(Copy.MARK_DISCONNECTED), HORIZONTAL_ALIGNMENT_CENTER, 28, 10, Color("#acbbd0"))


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
    var icon_tex: Texture2D = _icons.get(item.type, _icons.get("BLUEPRINT", _icons.get("DEN")))
    if icon_tex:
        draw_texture_rect(icon_tex, area, false, Color.WHITE if not pending else Color("#ffffffa8"))
    if pending and (item.type != "DIG" or item.work > 1):
        var bar := Rect2(origin.x * TILE + 4, origin.y * TILE + side - 8, side - 8, 5)
        draw_rect(bar, Color("#100e18"))
        bar.size.x *= float(item.progress) / maxf(1, item.work)
        draw_rect(bar, accent)
    if pending:
        _badge(cells, _state.eta.get(item.id, 0))
    elif item.type == "MINE" and _state.has("ore"):
        _mine_labor_badge(cells, item)


func _mine_labor_badge(cells: Array, building: Dictionary) -> void:
    var corner: Vector2i = cells[0]
    for cell: Vector2i in cells:
        if cell.y < corner.y or (cell.y == corner.y and cell.x < corner.x):
            corner = cell
    var rep: Dictionary = _state.get("forecast", {}).get("mine_reports", {}).get(building.id, {})
    var depleted: bool = int(rep.get("remaining_before", Mining.covered_remaining(_state.get("ore", {}), cells))) <= 0
    var target := int(rep.get("target", int(building.get("labor_target", 0))))
    var actual := int(rep.get("actual", 0))
    var text := Copy.t(Copy.MARK_EMPTY) if depleted else ("%d" % actual if actual == target else "%d/%d" % [actual, target])
    var tint := Color("#ff9089") if depleted else (Color("#79efc1") if actual > 0 else Color("#acbbd0"))
    var p := Vector2(corner * TILE) + Vector2(2, 2)
    draw_rect(Rect2(p, Vector2(24, 15)), Color("#10131dd8"))
    draw_string(preload("res://fonts/DungeonSC.ttf"), p + Vector2(0, 12),
        text, HORIZONTAL_ALIGNMENT_CENTER, 24, 11, tint)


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
        str(turns), HORIZONTAL_ALIGNMENT_CENTER, 17, 14, palette[mini(turns, palette.size() - 1)])
