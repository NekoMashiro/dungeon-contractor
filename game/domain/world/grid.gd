extends RefCounted


static func footprint(offsets: Array, anchor: Vector2i, rotation: int, mirror: bool) -> Array:
    var cells: Array = []
    var minimum := Vector2i(2147483647, 2147483647)
    for point in offsets:
        var cell := Vector2i(int(point[0]), int(point[1]))
        if mirror:
            cell.x = -cell.x
        for quarter in rotation:
            cell = Vector2i(-cell.y, cell.x)
        minimum = minimum.min(cell)
        cells.append(cell)
    for i in cells.size():
        cells[i] = cells[i] - minimum + anchor
    return cells


static func dig_cells(a: Vector2i, b: Vector2i, dug: Dictionary, occupied: Dictionary) -> Array:
    var cells: Array = []
    var first := a.min(b)
    var last := a.max(b)
    for y in range(first.y, last.y + 1):
        for x in range(first.x, last.x + 1):
            var cell := Vector2i(x, y)
            if not dug.has(cell) and not occupied.has(cell):
                cells.append(cell)
    return cells
