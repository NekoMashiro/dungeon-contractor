extends RefCounted
## Map placement, roads, excavation access, and construction queues.

const Session = preload("res://app/session.gd")


func run(h: SessionHarness) -> void:
    h.fresh()
    _grid(h)
    h.fresh()
    _roads(h)
    h.fresh()
    _blocked(h)
    h.fresh()
    _terrain(h)
    h.fresh()
    _queue(h)

func _grid(h: SessionHarness) -> void:
    h.submit({"op":"build", "type":null, "shape":false}, false)
    h.submit({"op":"build", "type":"DEN", "shape":42}, false)
    h.submit({"op":"move", "type":"MINE", "shape":"SQUARE"}, false)
    h.submit({"op":"invalid"}, false)
    h.submit(h.place("MINE", 11, 9), false)
    h.submit(h.place("MINE", 23, 19), false)
    h.submit(h.place("DEN", 0, 0), false)
    h.submit(h.place("DEN", 9, 7, "DEN8"), false)
    h.submit(h.place("DEN", 9, 7, "I"), false)
    h.submit({"op":"demolish", "id":1}, false)
    var cmd := h.place("CORE", 9, 7)
    cmd.merge({"op":"move", "id":1}, true)
    h.submit(cmd, false)
    cmd = h.place("DEN", 9, 7, "L")
    cmd.rotation = 1
    cmd.mirror = true
    var result := h.submit(cmd)
    h.check(result.cells == [Vector2i(10,9), Vector2i(9,9), Vector2i(9,8), Vector2i(9,7)], "normalized mirrored L")
    h.submit(h.place("MINE", 9, 7), false)
    h.end_month()
    h.check(h.game.view().capacity == 12, "capacity")
    cmd.merge({"op":"move", "id":2, "anchor":Vector2i(9,8)}, true)
    h.submit(cmd)
    h.check(h.game.view().gold == 100 and h.game.view().capacity == 12, "self-overlap move")
    cmd.anchor = Vector2i(11, 8)
    h.submit(cmd, false)
    h.submit({"op":"recruit", "type":"GOBLIN", "count":5})
    h.submit({"op":"demolish", "id":2}, false)
    h.submit({"op":"cancel_recruit", "id":h.game.view().recruits[0].id})
    h.submit({"op":"demolish", "id":2})
    h.check(h.game.view().capacity == 8 and h.game.view().gold == 72, "den demolition")
    h.finished += 1



func _roads(h: SessionHarness) -> void:
    # The northwest corner has just two exits, to the east and south.
    var corner := Vector2i(9, 7)
    h.submit(h.place("DEN", 9, 7))
    h.submit(h.place("DEN", 11, 7))
    var south := h.place("DEN", 9, 9)
    var refused := h.submit(south, false)
    h.check(corner in refused.affected, "reserved corner cut off")
    h.submit(h.place("DEN", 13, 11))
    for i in 3:
        h.end_month()
    var move := south.duplicate()
    move.merge({"op":"move", "id":4}, true)
    h.check(corner in h.submit(move, false).affected, "move would isolate finished corner")
    h.submit({"op":"demolish", "id":2})
    h.submit(move)
    h.check(not h.game.view().roads.has(corner), "diagonal core contact is insufficient")
    var isolated := h.submit(h.place("DEN", 9, 7), false)
    h.check(isolated.reason != refused.reason and corner in isolated.affected, "new building isolated")
    move.anchor = Vector2i(13, 11)
    h.submit(move)
    h.check(h.game.view().roads.has(corner), "relocation releases old road")
    move.anchor = Vector2i(9, 9)
    h.submit(move)
    h.submit({"op":"demolish", "id":3})
    h.check(h.game.view().roads.has(corner), "demolition reconnects pocket")

    h.game = Session.new(h.rules, h.SEED)
    h.submit({"op":"dig", "a":Vector2i(8,7), "b":Vector2i(8,8)})
    h.end_month()
    h.submit(h.place("MINE", 9, 7))
    h.end_month()
    h.check(not h.game.view().roads.has(Vector2i(8,7)), "pocket initially isolated")
    var across := h.submit({"op":"dig", "a":Vector2i(8,6), "b":Vector2i(8,9)})
    h.check(across.cells == [Vector2i(8,9), Vector2i(8,6)], "batch crosses reconnected pocket")
    h.end_month()
    h.check(h.game.view().roads.has(Vector2i(8,6)), "breakthrough restores roads within same month")
    h.finished += 1



func _blocked(h: SessionHarness) -> void:
    var first := Vector2i(8, 7)
    var next := Vector2i(7, 7)
    h.submit({"op":"dig", "a":Vector2i(8,6), "b":Vector2i(8,6)}, false)
    h.submit({"op":"dig", "a":next, "b":next}, false)
    h.submit({"op":"dig", "a":first, "b":first})
    h.submit({"op":"dig", "a":next, "b":next})
    var single := h.game.view()
    h.check(not single.roads.has(first) and single.forecast.completed == [2,3],
        "sequential clicks plan through pending excavation without opening roads")
    h.submit({"op":"dig", "a":Vector2i(7,6), "b":Vector2i(8,6)})
    h.check(h.game.view().orders.size() == 4, "box extends the same pending path")
    h.submit({"op":"cancel", "id":4})
    h.submit({"op":"cancel", "id":5})
    h.game = Session.new(h.rules, single.seed)
    h.submit({"op":"dig", "a":first, "b":next})
    h.check(h.game.view().orders == single.orders and h.game.view().forecast == single.forecast,
        "clicks and box produce identical orders and forecast")
    h.submit({"op":"prioritize", "id":3})
    var plan := h.game.view()
    h.check(plan.forecast.completed == [2,3] and plan.eta.get(3) == 1,
        "automatic scheduling works through the prerequisite before its prioritized dependent")
    h.submit({"op":"cancel", "id":2})
    h.check(h.game.view().forecast.blocked == 3, "cancelling access blocks the next dig")
    h.submit({"op":"dig", "a":Vector2i(7,6), "b":Vector2i(7,6)}, false)
    var independent: Dictionary = h.submit({"op":"dig", "a":Vector2i(12,13), "b":Vector2i(12,13)})
    h.check(independent.ok and h.game.view().forecast.spent == 1 and h.game.view().forecast.completed == [4],
        "disconnected job leaves labor for independent work")
    h.end_month()
    h.check(not h.game.view().dug.has(next) and h.game.view().orders.front().progress == 0,
        "isolated plans cannot extend or advance")
    h.submit({"op":"dig", "a":first, "b":first})
    h.submit({"op":"prioritize", "id":5})
    h.submit(h.place("DEN", 9, 7))
    h.check(5 in h.game.view().forecast.waiting_for_access, "reserved building cuts off access immediately")
    h.submit({"op":"cancel", "id":6})
    h.end_month()
    h.check(h.game.view().roads.has(next), "released reservation allows chained excavation")
    h.finished += 1



func _terrain(h: SessionHarness) -> void:
    # Seed 2 has hard rock at (6,9), then soil, then obsidian to the west.
    h.game = Session.new(h.rules, 2)
    h.submit(h.place("DEN", 13, 7))
    h.end_month()
    h.submit({"op":"dig", "a":Vector2i(12,13), "b":Vector2i(12,13)})
    var cells: Array = h.submit({"op":"dig", "a":Vector2i(3,9), "b":Vector2i(8,9)}).cells
    var rock := Vector2i(6,9)
    h.check(cells == [Vector2i(8,9), Vector2i(7,9), rock, Vector2i(5,9)],
        "skip obsidian and isolated soil beyond it")
    h.check(h.game.view().eta.get(6) == 2 and h.game.view().eta.get(7) == 2, "hard rock forecast")
    h.end_month()
    var now := h.game.view()
    h.check(not now.dug.has(rock) and not now.roads.has(rock) and now.orders[0].progress == 1
        and now.orders[0].work == 2, "partial rock remains impassable")
    h.submit({"op":"prioritize", "id":7})
    h.check(h.game.view().forecast.completed == [6,7], "unfinished rock is cleared before the prioritized soil")
    h.submit({"op":"prioritize", "id":6})
    var move := h.place("DEN", 9, 9)
    move.merge({"op":"move", "id":2}, true)
    h.submit(move)
    h.end_month()
    now = h.game.view()
    h.check(now.last.blocked == 6 and now.last.spent == 0 and now.orders[0].progress == 1,
        "lost access preserves partial work")
    move.anchor = Vector2i(13, 7)
    h.submit(move)
    h.end_month()
    h.check(h.game.view().last.spent == 2 and h.game.view().roads.has(Vector2i(5,9)),
        "finish rock and next soil within one month")
    h.submit({"op":"dig", "a":Vector2i(4,9), "b":Vector2i(4,9)}, false)
    h.finished += 1



func _queue(h: SessionHarness) -> void:
    h.submit({"op":"dig", "a":Vector2i(-1, 0), "b":Vector2i.ZERO}, false)
    var cmd := {"op":"dig", "a":Vector2i(10,7), "b":Vector2i(8,6)}
    var cells: Array = h.submit(cmd).cells
    h.check(cells == [Vector2i(9,6), Vector2i(10,6), Vector2i(8,7), Vector2i(8,6)], "box order")
    h.submit(cmd, false)
    h.submit({"op":"reorder", "id":2, "delta":-1}, false)
    h.submit({"op":"reorder", "id":2, "delta":1})
    h.submit({"op":"cancel", "id":4})
    var large := h.place("DEN_L", 12, 10, "DEN8")
    large.rotation = 2
    h.submit(large)
    h.check(h.game.view().forecast.completed == [3,2,5], "FIFO order")
    h.end_month()
    h.check(h.game.view().dug.size() == 39 and h.game.view().orders[0].progress == 1, "dig commit")
    h.end_month()
    h.end_month()
    h.check(h.game.view().capacity == 18 and h.game.view().forecast.available == 4, "large den")
    h.finished += 1



