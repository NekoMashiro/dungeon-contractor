extends SceneTree

const Session = preload("res://app/session.gd")

var rules: Dictionary
var game: Session
var checks := 0
var failures := 0
var finished := 0


func _initialize() -> void:
    var data = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
    if not data is Dictionary:
        push_error("Run tools/export_rules.py before tests")
        quit(1)
        return
    rules = data
    var tests := [_economy, _stall, _grid, _queue, _money, _partial_production, _eta,
        _recruitment, _station, _new_labor, _formation, _invasion]
    for test in tests:
        game = Session.new(rules)
        test.call()
    print("Session tests: %d/%d suites, %d checks, %d failures" % [finished, tests.size(), checks, failures])
    quit(0 if failures == 0 and finished == tests.size() else 1)


func _check(condition: bool, label: String) -> void:
    checks += 1
    if not condition:
        failures += 1
        push_error(label)


func _place(type: String, x: int, y: int, shape := "SQUARE") -> Dictionary:
    return {"op": "build", "type": type, "anchor": Vector2i(x,y),
        "shape": shape, "rotation": 0, "mirror": false}


func _submit(cmd: Dictionary, valid := true) -> Dictionary:
    var before := game.view()
    cmd.revision = before.revision
    var preview := game.preview(cmd)
    _check(game.view() == before, "preview mutated state")
    var result := game.dispatch(cmd)
    _check(result == preview and result.ok == valid, "%s returned %s" % [cmd, result])
    var after := game.view()
    if valid:
        _check(after.revision == before.revision + 1, "revision")
    else:
        _check(after == before, "invalid command mutated state")
    return result


func _end() -> void:
    var predicted: Dictionary = game.view().forecast
    _submit({"op": "end"})
    var after := game.view()
    _check(predicted == after.last and predicted.balance == after.gold, "incorrect forecast")


func _eta() -> void:
    _submit(_place("MINE", 9, 7))
    _submit(_place("RECRUIT", 13, 7))
    var plan := game.view()
    var mine: int = plan.orders[0].id
    var station: int = plan.orders[1].id
    _check(plan.eta == {mine: 1, station: 3}, "future mine consumes labor")
    _submit({"op":"reorder", "id":station, "delta":-1})
    _check(game.view().eta == {station: 1, mine: 2}, "reorder recalculates estimates")
    _submit({"op":"cancel", "id":station})
    _submit(_place("MINE", 13, 7))
    _submit({"op":"dig", "a":Vector2i.ZERO, "b":Vector2i.ZERO})
    _check(not game.view().eta.has(game.view().orders.back().id), "stalled dig has no estimate")
    _end()
    _check(game.view().eta.get(game.view().orders.front().id) == 2, "estimate ticks down")
    game = Session.new(rules)
    for i in 10:
        _end()
    _submit({"op":"dig", "a":Vector2i.ZERO, "b":Vector2i(8,0)})
    _check(game.view().eta.size() == 8, "November forecast ends in December")
    _end()
    _check(game.view().eta.size() == 4, "December forecast excludes next year")
    _end()
    _check(game.view().eta.is_empty(), "no forecast in preparation")
    finished += 1


func _economy() -> void:
    var initial := game.view()
    _check(initial.dug.size() == 36 and initial.gold == 90 and initial.labor == 4, "initial state")
    _check(initial.population == 4 and initial.capacity == 8 and initial.forecast.net == 4, "opening budget")
    var cmd := _place("MINE", 9, 7)
    var result := _submit(cmd)
    result.cells.clear()
    _check(game.view().orders[0].cells.size() == 4, "command result leaked")
    var old := game.view()
    _check(not game.dispatch(cmd).ok and game.view() == old, "duplicate accepted")
    old.orders.clear()
    _check(game.view().orders.size() == 1, "snapshot leaked")
    _submit(_place("RECRUIT", 13, 7))
    _check(game.view().gold == 36, "upfront cost")
    _end()
    _check(game.view().gold == 40 and game.view().orders[0].progress == 0, "month 1")
    _end()
    _check(game.view().gold == 56 and game.view().orders[0].progress == 2, "month 2")
    _check(game.view().recruit == 0, "early recruiting")
    _end()
    _check(game.view().gold == 72 and game.view().recruit == 2, "month 3")
    _check(game.view().last.recruit == 0 and game.view().orders.is_empty(), "facility timing")
    _check(Session.new(rules).view() == initial, "restart leaked")
    finished += 1


func _stall() -> void:
    _submit(_place("MINE", 9, 7))
    _submit(_place("MINE", 13, 7))
    _submit(_place("RECRUIT", 9, 9))
    for i in 3:
        _end()
    var now := game.view()
    _check(now.forecast.available == 0 and now.orders[0].progress == 0, "stall")
    _submit({"op": "demolish", "id": now.buildings[1].id})
    _check(game.view().gold == now.gold + 14 and game.view().forecast.available == 2, "demolition")
    _check(game.view().forecast.income == 20 and game.view().dug.has(Vector2i(9,7)), "demolished mine")
    _end()
    now = game.view()
    _check(now.orders[0].progress == 2, "construction after demolition")
    _submit({"op": "cancel", "id": now.orders[0].id})
    _check(game.view().gold == now.gold + 26 and game.view().forecast.available == 2, "partial refund")
    _submit(_place("DEN", 9, 9))
    _check(game.view().orders[0].progress == 0, "work refund")
    finished += 1


func _grid() -> void:
    _submit({"op":"build", "type":null, "shape":false}, false)
    _submit({"op":"build", "type":"DEN", "shape":42}, false)
    _submit({"op":"move", "type":"MINE", "shape":"SQUARE"}, false)
    _submit({"op":"invalid"}, false)
    _submit(_place("MINE", 11, 9), false)
    _submit(_place("MINE", 23, 19), false)
    _submit(_place("DEN", 0, 0), false)
    _submit(_place("DEN", 9, 7, "DEN8"), false)
    _submit({"op":"demolish", "id":1}, false)
    var cmd := _place("CORE", 9, 7)
    cmd.merge({"op":"move", "id":1}, true)
    _submit(cmd, false)
    cmd = _place("DEN", 9, 7, "L")
    cmd.rotation = 1
    cmd.mirror = true
    var result := _submit(cmd)
    _check(result.cells == [Vector2i(10,9), Vector2i(9,9), Vector2i(9,8), Vector2i(9,7)], "normalized mirrored L")
    _submit(_place("MINE", 9, 7), false)
    _end()
    _check(game.view().capacity == 12, "capacity")
    cmd.merge({"op":"move", "id":2, "anchor":Vector2i(9,8)}, true)
    _submit(cmd)
    _check(game.view().gold == 70 and game.view().capacity == 12, "self-overlap move")
    cmd.anchor = Vector2i(11, 8)
    _submit(cmd, false)
    _submit({"op":"recruit", "type":"GOBLIN", "count":5})
    _submit({"op":"demolish", "id":2}, false)
    _submit({"op":"cancel_recruit", "id":game.view().recruits[0].id})
    _submit({"op":"demolish", "id":2})
    _check(game.view().capacity == 8 and game.view().gold == 42, "den demolition")
    finished += 1


func _queue() -> void:
    _submit({"op":"dig", "a":Vector2i(-1, 0), "b":Vector2i.ZERO}, false)
    var cmd := {"op":"dig", "a":Vector2i(10,7), "b":Vector2i(8,6)}
    var cells: Array = _submit(cmd).cells
    _check(cells == [Vector2i(8,6), Vector2i(9,6), Vector2i(10,6), Vector2i(8,7)], "box order")
    _submit(cmd, false)
    _submit({"op":"reorder", "id":2, "delta":-1}, false)
    _submit({"op":"reorder", "id":2, "delta":1})
    _submit({"op":"cancel", "id":4})
    _submit(_place("DEN_L", 9, 7, "DEN8"))
    _check(game.view().forecast.completed == [3,2,5], "FIFO order")
    _end()
    _check(game.view().dug.size() == 39 and game.view().orders[0].progress == 1, "dig commit")
    _end()
    _end()
    _check(game.view().capacity == 18 and game.view().forecast.available == 4, "large den")
    finished += 1


func _money() -> void:
    var custom := rules.duplicate(true)
    custom.globals.START_GOLD = 27
    custom.buildings.CORE.income = 0
    game = Session.new(custom)
    _submit(_place("MINE",9,7), false)
    _submit(_place("RECRUIT",9,7))
    _end()
    _check(game.view().gold == -3, "debt")
    _submit(_place("MINE",13,7), false)
    _submit({"op":"recruit", "type":"GOBLIN", "count":1}, false)
    _submit({"op":"dig", "a":Vector2i.ZERO, "b":Vector2i.ZERO})
    _submit({"op":"demolish", "id":2})
    _check(game.view().gold == 10 and game.view().recruit == 0, "balance recovery")
    var balance := 27
    for entry in game.view().ledger:
        balance += entry.amount
        _check(entry.balance == balance, "transaction ledger")
    finished += 1


func _partial_production() -> void:
    var custom := rules.duplicate(true)
    custom.initial.GOBLIN = 3
    game = Session.new(custom)
    _submit(_place("MINE",9,7))
    _submit(_place("MINE",13,7))
    for i in 4:
        _end()
    var report: Dictionary = game.view().forecast
    _check(report.assigned[2] == 2 and report.assigned[3] == 1, "sequential production")
    _check(report.income == 26 and report.upkeep == 3 and report.spent == 0, "partial mine")
    custom.initial.GOBLIN = 8
    custom.buildings.MINE.labor = 5
    game = Session.new(custom)
    _submit(_place("MINE", 9, 7))
    _submit(_place("MINE", 13, 7))
    _submit({"op":"reorder", "id":3, "delta":-1})
    _end()
    report = game.view().forecast
    _check(report.assigned[2] == 5 and report.assigned[3] == 3, "same month priority by ID")
    var move := _place("MINE", 9, 8)
    move.merge({"op":"move", "id":2}, true)
    _submit(move)
    _check(game.view().forecast == report, "relocation preserved production order")
    finished += 1


func _recruitment() -> void:
    _submit({"op":"recruit", "type":"GOBLIN", "count":5}, false)
    _submit({"op":"recruit", "type":"TROLL", "count":2}, false)
    _submit({"op":"recruit", "type":"CORE", "count":1}, false)
    for count in [null, -1, 0, 2.5, "1", 9223372036854775807]:
        _submit({"op":"recruit", "type":"GOBLIN", "count":count}, false)
    _submit({"op":"recruit", "type":"GOBLIN", "count":3})
    var batch := game.view()
    _check(batch.recruits.size() == 3 and batch.reserved == 3 and batch.gold == 60, "prepaid batch")
    _submit({"op":"recruit", "type":"ORC", "count":1}, false)
    _submit({"op":"recruit", "type":"SKELETON", "count":1})
    var skeleton: int = game.view().recruits[-1].id
    _submit({"op":"reorder_recruit", "id":skeleton, "delta":1}, false)
    _submit({"op":"reorder_recruit", "id":skeleton, "delta":-1})
    _submit({"op":"reorder_recruit", "id":skeleton, "delta":-1})
    _submit({"op":"cancel", "id":skeleton}, false)
    _submit(_place("RECRUIT", 9, 7))
    _end()
    var plan := game.view()
    _check(plan.reserved == 4 and plan.population == 4 and plan.recruit == 2, "waiting for station")
    _check(plan.forecast.recruited == [batch.recruits[0].id, skeleton], "ordered batch")
    _end()
    var now := game.view()
    _check(now.population == 6 and now.reserved == 2 and now.labor == 6, "reservation conversion")
    _check(now.units[5].type == "SKELETON" and now.squads.is_empty(), "unassigned on arrival")
    _check(now.last.upkeep == 4 and now.forecast.upkeep == 6, "maintenance delayed")
    _submit({"op":"cancel_recruit", "id":skeleton}, false)
    _end()
    _check(game.view().roster.GOBLIN == 7 and game.view().reserved == 0, "batch complete")
    finished += 1


func _station() -> void:
    _submit(_place("RECRUIT", 9, 7))
    _submit({"op":"recruit", "type":"TROLL", "count":1})
    _end()
    _end()
    var now := game.view()
    var troll: int = now.recruits[0].id
    _check(now.recruits[0].progress == 2 and now.reserved == 4, "partial troll")
    _submit({"op":"demolish", "id":now.buildings[1].id})
    _end()
    _check(game.view().recruits[0].progress == 2, "lost station retains progress")
    var gold: int = game.view().gold
    _submit({"op":"cancel_recruit", "id":troll})
    _check(game.view().reserved == 0 and game.view().gold == gold + 44, "full recruit refund")
    _submit({"op":"recruit", "type":"TROLL", "count":1})
    _check(game.view().recruits[0].progress == 0, "no recycled progress")
    _submit(_place("RECRUIT", 9, 7))
    _end()
    _end()
    _end()
    _check(game.view().labor == 5 and game.view().population == 8, "labor independent of capacity")
    finished += 1


func _new_labor() -> void:
    var custom := rules.duplicate(true)
    custom.globals.START_GOLD = 200
    game = Session.new(custom)
    _submit(_place("RECRUIT", 9, 7))
    _submit(_place("MINE", 13, 7))
    _submit(_place("MINE", 9, 9))
    for i in 4:
        _end()
    _submit({"op":"dig", "a":Vector2i.ZERO, "b":Vector2i.ZERO})
    _submit({"op":"recruit", "type":"TROLL", "count":1})
    var plan := game.view()
    _check(plan.forecast.available == 0 and plan.eta[plan.orders[0].id] == 3, "forecast new labor")
    _end()
    _end()
    _check(not game.view().dug.has(Vector2i.ZERO), "no early labor")
    _end()
    _check(game.view().dug.has(Vector2i.ZERO), "new labor restarted construction")
    finished += 1


func _formation() -> void:
    var custom := rules.duplicate(true)
    custom.monsters.GOBLIN.command = 8
    game = Session.new(custom)
    for invalid in [1, [1], [[1,1]], [[1],[1]], [[0]], [[5]], [[1,2,3]], [["1"]]]:
        _submit({"op":"formation", "squads":invalid}, false)
    var squads := [[2,1], [], [4]]
    _submit({"op":"formation", "squads":squads})
    squads[0].clear()
    _check(game.view().squads == [[2,1], [], [4]], "formation identity and order")
    _check(game.view().labor == 4 and game.view().population == 4, "independent command")
    _submit({"op":"formation", "squads":[]})
    _check(game.view().units.size() == 4, "disband keeps units")
    finished += 1


func _invasion() -> void:
    _submit({"op":"fight"}, false)
    _submit(_place("RECRUIT", 9, 7))
    for i in 11:
        _end()
    _submit({"op":"recruit", "type":"ORC", "count":1})
    _end()
    var now := game.view()
    _check(now.year == 1 and now.month == 12 and now.phase == "prepare" and now.gold == 90, "December lock")
    _check(now.population == 6 and now.last.upkeep == 4 and now.units[4].type == "ORC", "December recruit")
    _submit({"op":"end"}, false)
    _submit(_place("DEN", 13, 7), false)
    _submit({"op":"recruit", "type":"GOBLIN", "count":1}, false)
    _submit({"op":"formation", "squads":[[5],[4,3,2,1]]})
    _submit({"op":"fight"})
    var final := game.view()
    _check(final.phase == "report" and final.result.ok, "locked report")
    _check(final.result.encounters[0].monsters[0].type == "ORC", "December recruit fought")
    final.result.clear()
    _check(not game.view().result.is_empty(), "immutable report")
    _submit({"op":"fight"}, false)
    _submit({"op":"formation", "squads":[]}, false)
    _submit({"op":"end"}, false)
    finished += 1
