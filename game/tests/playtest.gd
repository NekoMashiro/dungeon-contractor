extends SceneTree
## Compare a fixed northern expansion with only the adjustments needed for each map.

const Session = preload("res://app/session.gd")
var rules: Dictionary
var game: Session
var failed := false


func _initialize() -> void:
    rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
    # Hold the opposition constant for the historical map comparison.
    rules.erase("wave_pools")
    _play(5, false)    # Squares, all soft soil along the northern route.
    _play(57, false)   # Two T shapes block the north edge.
    _play(57, true)
    _play(2, false)    # Obsidian in the planned large den.
    _play(2, true)
    quit(1 if failed else 0)


func _check(ok: bool, message: String) -> void:
    if not ok:
        failed = true
        push_error(message)


func _send(cmd: Dictionary, should_pass := true) -> void:
    cmd.revision = game.view().revision
    var result := game.dispatch(cmd)
    _check(result.ok == should_pass, "Unexpected command result %s: %s" % [cmd, result.reason])


func _play(seed_value: int, adapt: bool) -> void:
    game = Session.new(rules, seed_value)
    var compact := seed_value == 57
    var south := adapt and seed_value == 2
    var sealed := compact and not adapt
    var blocked := sealed or (seed_value == 2 and not adapt)
    var rotate := compact and adapt
    var shape := "T" if compact else "SQUARE"
    var east := 12 if compact and not rotate else 13
    var mine_month := 0
    var worker_month := 0
    var first_dig := 0
    var den_month := 0
    var dig_work := 0
    var waiting := []
    for month in range(1, 13):
        var before := game.view()
        if month == 1:
            for pair in [["MINE", 9], ["RECRUIT", east]]:
                _send({"op":"build", "type":pair[0], "shape":shape, "anchor":Vector2i(pair[1], 7),
                    "rotation":int(rotate), "mirror":false})
            _send({"op":"recruit", "type":"GOBLIN", "count":2})
            _check(game.view().gold == 46, "Opening budget mismatch")
            _send({"op":"dig", "a":Vector2i(11, 13 if south else 2),
                "b":Vector2i(13, 17 if south else 6)}, not sealed)
            for order in game.view().orders:
                if order.type == "DIG":
                    dig_work += order.work
        if month == 9:
            _send({"op":"build", "type":"DEN_L", "shape":"DEN8", "rotation":0, "mirror":false,
                "anchor":Vector2i(11, 15 if south else 2)}, not blocked)
        if month == 11:
            _send({"op":"recruit", "type":"TROLL", "count":1}, not blocked)
        var plan := game.view()
        if plan.revision == before.revision and (not plan.orders.is_empty() or not plan.recruits.is_empty()):
            waiting.append(month)
        if mine_month == 0 and plan.forecast.production > 0:
            mine_month = month
        _send({"op":"end"})
        var after := game.view()
        _check(after.last == plan.forecast, "Forecast mismatch")
        if first_dig == 0 and after.dug.size() > before.dug.size():
            first_dig = month
        if worker_month == 0 and after.labor >= 6:
            worker_month = month
        if den_month == 0 and after.capacity > 8:
            den_month = month
    var squad := [1,2,3,4,5,6]
    if game.view().units.size() == 7:
        squad.push_front(7)
    _send({"op":"formation", "squads":[squad]})
    _send({"op":"fight"})
    var result: Dictionary = game.view().result
    _check(mine_month == 2 and worker_month == 4, "Opening milestones changed")
    _check(den_month == (0 if blocked else 10) and result.won == (not blocked), "Expansion outcome changed")
    print("seed=%d adapt=%s mine=%d workers=%d first_dig=%d dig_work=%d den=%d wait=%s won=%s hero_HP=%d" % [
        seed_value, adapt, mine_month, worker_month, first_dig, dig_work, den_month, waiting, result.won, result.remaining])
