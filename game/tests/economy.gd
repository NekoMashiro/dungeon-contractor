extends RefCounted
## Economy, labor floor, ledger, and completion estimates.

const Session = preload("res://app/session.gd")


func run(h: SessionHarness) -> void:
    h.fresh()
    _eta(h)
    h.fresh()
    _economy(h)
    h.fresh()
    _construction_floor(h)
    h.fresh()
    _money(h)
    h.fresh()
    _partial_production(h)
    h.fresh()
    _new_labor(h)

func _eta(h: SessionHarness) -> void:
    h.submit(h.place("MINE", 9, 7))
    h.submit(h.place("RECRUIT", 13, 7))
    var plan := h.game.view()
    var mine: int = plan.orders[0].id
    var station: int = plan.orders[1].id
    h.check(plan.eta == {mine: 1, station: 3}, "future mine consumes labor")
    h.submit({"op":"reorder", "id":station, "delta":-1})
    h.check(h.game.view().eta == {station: 1, mine: 2}, "reorder recalculates estimates")
    h.submit({"op":"cancel", "id":station})
    h.submit(h.place("MINE", 13, 7))
    h.submit({"op":"dig", "a":Vector2i(11,6), "b":Vector2i(11,6)})
    h.check(not h.game.view().eta.has(h.game.view().orders.back().id), "dig beyond three month horizon")
    h.end_month()
    h.check(h.game.view().eta.get(h.game.view().orders.front().id) == 2, "estimate ticks down")
    h.game = Session.new(h.rules, h.SEED)
    for i in 10:
        h.end_month()
    h.submit({"op":"dig", "a":Vector2i(9,5), "b":Vector2i(14,6)})
    h.check(h.game.view().eta.size() == 8, "November forecast ends in December")
    h.end_month()
    h.check(h.game.view().eta.size() == 4, "December forecast excludes next year")
    h.end_month()
    h.check(h.game.view().eta.is_empty(), "no forecast in preparation")
    h.finished += 1



func _economy(h: SessionHarness) -> void:
    var initial := h.game.view()
    h.check(initial.dug.size() == 36 and initial.gold == 120 and initial.labor == 4, "initial state")
    h.check(initial.population == 4 and initial.capacity == 8 and initial.forecast.net == 4, "opening budget")
    var cmd := h.place("MINE", 9, 7)
    var result := h.submit(cmd)
    result.cells.clear()
    h.check(h.game.view().orders[0].cells.size() == 4, "command result leaked")
    var old := h.game.view()
    h.check(not h.game.dispatch(cmd).ok and h.game.view() == old, "duplicate accepted")
    old.orders.clear()
    h.check(h.game.view().orders.size() == 1, "snapshot leaked")
    h.submit(h.place("RECRUIT", 13, 7))
    h.check(h.game.view().gold == 66, "upfront cost")
    h.submit({"op":"recruit", "type":"GOBLIN", "count":2})
    h.check(h.game.view().gold == 46 and h.game.view().reserved == 2, "opening recruitment budget")
    h.end_month()
    h.check(h.game.view().gold == 50 and h.game.view().orders[0].progress == 0, "month 1")
    h.end_month()
    h.check(h.game.view().gold == 66 and h.game.view().orders[0].progress == 2, "month 2")
    h.check(h.game.view().recruit == 0, "early recruiting")
    h.end_month()
    h.check(h.game.view().gold == 82 and h.game.view().recruit == 2, "month 3")
    h.check(h.game.view().last.recruit == 0 and h.game.view().orders.is_empty(), "facility timing")
    h.check(h.game.view().units.size() == 4, "recruits wait through station construction")
    h.end_month()
    h.check(h.game.view().units.size() == 6 and h.game.view().reserved == 0, "first workers arrive in April")
    h.check(Session.new(h.rules, h.SEED).view() == initial, "restart leaked")
    h.finished += 1



func _construction_floor(h: SessionHarness) -> void:
    h.submit(h.place("MINE", 9, 7))
    h.submit(h.place("MINE", 13, 7))
    h.submit(h.place("RECRUIT", 9, 9))
    for i in 3:
        h.end_month()
    var now := h.game.view()
    h.check(now.forecast.available == 1 and now.forecast.lord == 1 and now.orders[0].progress == 0,
        "exhausted labor gets a construction floor")
    h.check(now.forecast.income == 32 and now.forecast.production == 4 and now.forecast.recruit == 0,
        "construction floor does not affect mining or recruitment")
    h.check(now.forecast.lord_hint == "所有人都去挖矿了，你只好亲自上工。本月仍可推进 1 点工程。", "first floor hint")
    h.end_month()
    now = h.game.view()
    h.check(now.orders[0].progress == 1 and now.forecast.lord_hint.is_empty(), "floor hint appears once")
    h.submit({"op": "demolish", "id": now.buildings[1].id})
    h.check(h.game.view().gold == now.gold + 14 and h.game.view().forecast.available == 2, "demolition")
    h.check(h.game.view().forecast.income == 20 and h.game.view().dug.has(Vector2i(9,7)), "demolished mine")
    h.end_month()
    now = h.game.view()
    h.check(now.orders[0].progress == 3 and now.last.lord == 0, "construction after demolition")
    h.submit({"op": "cancel", "id": now.orders[0].id})
    h.check(h.game.view().gold == now.gold + 26 and h.game.view().forecast.available == 2, "partial refund")
    h.submit(h.place("DEN", 9, 9))
    h.check(h.game.view().orders[0].progress == 0, "work refund")

    var custom := h.rules.duplicate(true)
    custom.initial.clear()
    h.game = Session.new(custom, h.SEED)
    h.check(h.game.view().forecast.lord_hint.is_empty(), "no hint when idle")
    h.end_month()
    h.submit({"op":"dig", "a":Vector2i(8,7), "b":Vector2i(7,7)})
    h.end_month()
    var last: Dictionary = h.game.view().last
    h.check(last.available == 1 and last.spent == 1 and last.production == 0 and last.income == 8,
        "no workers, no banking or extra income")
    h.check(last.lord_hint == "城主亲自上工，本月可推进 1 点工程。", "no monster hint")
    h.finished += 1



func _money(h: SessionHarness) -> void:
    var custom := h.rules.duplicate(true)
    custom.globals.START_GOLD = 27
    custom.buildings.CORE.income = 0
    h.game = Session.new(custom, h.SEED)
    h.submit(h.place("MINE",9,7), false)
    h.submit(h.place("RECRUIT",9,7))
    h.end_month()
    h.check(h.game.view().gold == -3, "debt")
    h.submit(h.place("MINE",13,7), false)
    h.submit({"op":"recruit", "type":"GOBLIN", "count":1}, false)
    h.submit({"op":"dig", "a":Vector2i(11,6), "b":Vector2i(11,6)})
    h.submit({"op":"demolish", "id":2})
    h.check(h.game.view().gold == 10 and h.game.view().recruit == 0, "balance recovery")
    var balance := 27
    for entry in h.game.view().ledger:
        balance += entry.amount
        h.check(entry.balance == balance, "transaction ledger")
    h.finished += 1



func _partial_production(h: SessionHarness) -> void:
    var custom := h.rules.duplicate(true)
    custom.initial.GOBLIN = 3
    h.game = Session.new(custom, h.SEED)
    h.submit(h.place("MINE",9,7))
    h.submit(h.place("MINE",13,7))
    for i in 4:
        h.end_month()
        if i == 1:
            var forecast: Dictionary = h.game.view().forecast
            h.check(forecast.available == 1 and forecast.lord == 0, "one remaining worker needs no subsidy")
    var report: Dictionary = h.game.view().forecast
    h.check(report.assigned[2] == 2 and report.assigned[3] == 1, "sequential production")
    h.check(report.income == 26 and report.upkeep == 3 and report.spent == 0, "partial mine")
    custom.initial.GOBLIN = 8
    custom.buildings.MINE.labor = 5
    h.game = Session.new(custom, h.SEED)
    h.submit(h.place("MINE", 9, 7))
    h.submit(h.place("MINE", 13, 7))
    h.submit({"op":"reorder", "id":3, "delta":-1})
    h.end_month()
    report = h.game.view().forecast
    h.check(report.assigned[2] == 5 and report.assigned[3] == 3, "same month priority by ID")
    var move := h.place("MINE", 9, 8)
    move.merge({"op":"move", "id":2}, true)
    h.submit(move)
    h.check(h.game.view().forecast == report, "relocation preserved production order")
    h.finished += 1



func _new_labor(h: SessionHarness) -> void:
    var custom := h.rules.duplicate(true)
    custom.globals.START_GOLD = 200
    h.game = Session.new(custom, h.SEED)
    h.submit(h.place("RECRUIT", 9, 7))
    h.submit(h.place("MINE", 13, 7))
    h.submit(h.place("MINE", 9, 9))
    for i in 4:
        h.end_month()
    h.submit({"op":"dig", "a":Vector2i(11,5), "b":Vector2i(12,6)})
    h.submit({"op":"recruit", "type":"GOBLIN", "count":2})
    var plan := h.game.view()
    h.check(plan.forecast.available == 1 and plan.eta[plan.orders[2].id] == 2, "forecast new labor")
    h.end_month()
    h.check(h.game.view().orders.size() == 3, "no early labor")
    h.end_month()
    h.check(h.game.view().orders.size() == 1 and h.game.view().last.lord == 0, "new labor replaces the floor")
    h.finished += 1



