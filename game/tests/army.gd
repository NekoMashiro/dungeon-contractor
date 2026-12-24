extends RefCounted
## Recruitment, yearly deploy limits, and first-year invasion lock.

const Session = preload("res://app/session.gd")


func run(h: SessionHarness) -> void:
    h.fresh()
    _recruitment(h)
    h.fresh()
    _station(h)
    h.fresh()
    _formation(h)
    h.fresh()
    _deploy_limits(h)
    h.fresh()
    _legacy_squad_cap(h)
    h.fresh()
    _invasion(h)

func _recruitment(h: SessionHarness) -> void:
    h.submit({"op":"recruit", "type":"GOBLIN", "count":5}, false)
    h.submit({"op":"recruit", "type":"TROLL", "count":2}, false)
    h.submit({"op":"recruit", "type":"CORE", "count":1}, false)
    for count in [null, -1, 0, 2.5, "1", 9223372036854775807]:
        h.submit({"op":"recruit", "type":"GOBLIN", "count":count}, false)
    h.submit({"op":"recruit", "type":"GOBLIN", "count":3})
    var batch := h.game.view()
    h.check(batch.recruits.size() == 3 and batch.reserved == 3 and batch.gold == 90, "prepaid batch")
    h.submit({"op":"recruit", "type":"ORC", "count":1}, false)
    h.submit({"op":"recruit", "type":"SKELETON", "count":1})
    var skeleton: int = h.game.view().recruits[-1].id
    h.submit({"op":"reorder_recruit", "id":skeleton, "delta":1}, false)
    h.submit({"op":"reorder_recruit", "id":skeleton, "delta":-1})
    h.submit({"op":"reorder_recruit", "id":skeleton, "delta":-1})
    h.submit({"op":"cancel", "id":skeleton}, false)
    h.submit(h.place("RECRUIT", 9, 7))
    h.end_month()
    var plan := h.game.view()
    h.check(plan.reserved == 4 and plan.population == 4 and plan.recruit == 2, "waiting for station")
    h.check(plan.forecast.recruited == [batch.recruits[0].id, skeleton], "ordered batch")
    h.end_month()
    var now := h.game.view()
    h.check(now.population == 6 and now.reserved == 2 and now.labor == 6, "reservation conversion")
    h.check(now.units[5].type == "SKELETON" and now.squads.is_empty(), "unassigned on arrival")
    h.check(now.last.upkeep == 4 and now.forecast.upkeep == 6, "maintenance delayed")
    h.submit({"op":"cancel_recruit", "id":skeleton}, false)
    h.end_month()
    h.check(h.game.view().roster.GOBLIN == 7 and h.game.view().reserved == 0, "batch complete")
    h.finished += 1



func _station(h: SessionHarness) -> void:
    h.submit(h.place("RECRUIT", 9, 7))
    h.submit({"op":"recruit", "type":"TROLL", "count":1})
    h.end_month()
    h.end_month()
    var now := h.game.view()
    var troll: int = now.recruits[0].id
    h.check(now.recruits[0].progress == 2 and now.reserved == 4, "partial troll")
    h.submit({"op":"demolish", "id":now.buildings[1].id})
    h.end_month()
    h.check(h.game.view().recruits[0].progress == 2, "lost station retains progress")
    var gold: int = h.game.view().gold
    h.submit({"op":"cancel_recruit", "id":troll})
    h.check(h.game.view().reserved == 0 and h.game.view().gold == gold + int(h.rules.monsters.TROLL.cost), "full recruit refund")
    h.submit({"op":"recruit", "type":"TROLL", "count":1})
    h.check(h.game.view().recruits[0].progress == 0, "no recycled progress")
    h.submit(h.place("RECRUIT", 9, 7))
    h.end_month()
    h.end_month()
    h.end_month()
    h.check(h.game.view().labor == 5 and h.game.view().population == 8, "labor independent of capacity")
    h.finished += 1



func _formation(h: SessionHarness) -> void:
    var custom := h.rules.duplicate(true)
    custom.monsters.GOBLIN.command = 6
    h.game = Session.new(custom, h.SEED)
    for invalid in [1, [1], [[1,1]], [[1],[1]], [[0]], [[5]], [[1,2,3]], [["1"]]]:
        h.submit({"op":"formation", "squads":invalid}, false)
    var squads := [[2,1], []]
    h.submit({"op":"formation", "squads":squads})
    squads[0].clear()
    h.check(h.game.view().squads == [[2,1], []], "formation identity and order")
    h.check(h.game.view().labor == 4 and h.game.view().population == 4, "independent command")
    h.submit({"op":"formation", "squads":[]})
    h.check(h.game.view().units.size() == 4, "disband keeps units")
    h.finished += 1



func _deploy_limits(h: SessionHarness) -> void:
    h.submit({"op":"formation", "squads":[[1,2,3,4]]})
    h.check(h.game.view().squads == [[1,2,3,4]], "year 1 accepts a legal squad")
    h.game = Session.new(h.rules, h.SEED)
    h.submit({"op":"debug_units", "type":"GOBLIN", "count":15})
    h.submit({"op":"formation", "squads":[[1,2,3,4,5,6,7,8,9,10,11,12]]})
    h.submit({"op":"formation", "squads":[[1,2,3,4,5,6,7,8,9,10,11,12,13]]}, false)
    h.check(h.game.view().squads == [[1,2,3,4,5,6,7,8,9,10,11,12]], "year 1 command overflow keeps the previous squad")
    h.submit({"op":"formation", "squads":[[1,2],[3,4]]}, false)
    h.submit({"op":"formation", "squads":[[1,2],[],[3]]}, false)
    h.submit({"op":"formation", "squads":[[1,2],[],[]]})
    h.check(h.game.view().squads == [[1,2],[],[]], "empty squads do not consume the yearly team cap")
    h.submit({"op":"formation", "squads":[[1,2,3,4,5,6,7,8,9,10,11,12]]})
    for month in 12:
        h.end_month()
    h.check(h.game.view().phase == "prepare" and h.game.view().year == 1, "limits stay active through December")
    h.submit({"op":"formation", "squads":[[1],[2]]}, false)
    h.submit({"op":"fight"})
    h.submit({"op":"next_year"})
    h.check(h.game.view().year == 2 and h.game.view().squads == [[1,2,3,4,5,6,7,8,9,10,11,12]],
        "year change keeps a still-legal formation")
    var second := Array(range(1, 15))
    h.submit({"op":"formation", "squads":[second]})
    h.submit({"op":"formation", "squads":[[1,2],[3,4]]}, false)
    h.submit({"op":"formation", "squads":[Array(range(1, 16))]}, false)
    h.check(h.game.view().squads == [second], "year 2 allows 14 points but rejects 15 or two squads")
    h.submit({"op":"debug_date", "year":3, "month":1})
    var third := Array(range(1, 19))
    h.submit({"op":"formation", "squads":[third]})
    h.submit({"op":"formation", "squads":[[1,2],[],[3]]}, false)
    h.submit({"op":"formation", "squads":[Array(range(1, 20))]}, false)
    h.check(h.game.view().squads == [third], "year 3 allows 18 points but rejects 19 or two squads")
    h.finished += 1



func _legacy_squad_cap(h: SessionHarness) -> void:
    var legacy := h.rules.duplicate(true)
    legacy.erase("deploy")
    legacy.globals.SQUAD_CAP = 16
    h.game = Session.new(legacy, h.SEED)
    h.submit({"op":"debug_units", "type":"GOBLIN", "count":14})
    h.submit({"op":"formation", "squads":[[1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16]]})
    h.submit({"op":"formation", "squads":[[1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17]]}, false)
    h.check(h.game.view().squads == [[1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16]],
        "legacy SQUAD_CAP keeps the previous 16-command squad")
    h.submit({"op":"formation", "squads":[[1,2,3,4,5,6,7,8],[9,10,11,12,13,14,15,16]]})
    h.check(h.game.view().squads.size() == 2, "legacy rules still allow more than one squad")
    h.finished += 1



func _invasion(h: SessionHarness) -> void:
    h.submit({"op":"fight"}, false)
    h.submit(h.place("RECRUIT", 9, 7))
    for i in 11:
        h.end_month()
    var before_order := h.game.view()
    h.submit({"op":"recruit", "type":"ORC", "count":1})
    h.end_month()
    var now := h.game.view()
    var expected_gold := int(before_order.gold) + int(before_order.forecast.net) - int(h.rules.monsters.ORC.cost)
    h.check(now.year == 1 and now.month == 12 and now.phase == "prepare" and now.gold == expected_gold, "December lock")
    h.check(now.population == 6 and now.last.upkeep == 4 and now.units[4].type == "ORC", "December recruit")
    h.submit({"op":"end"}, false)
    h.submit(h.place("DEN", 13, 7), false)
    h.submit({"op":"recruit", "type":"GOBLIN", "count":1}, false)
    h.submit({"op":"formation", "squads":[[5,4,3,2,1]]})
    h.submit({"op":"fight"})
    var final := h.game.view()
    h.check(final.phase == "report" and final.result.ok, "locked report")
    h.check(final.result.encounters[0].monsters[0].type == "ORC", "December recruit fought")
    final.result.clear()
    h.check(not h.game.view().result.is_empty(), "immutable report")
    h.submit({"op":"fight"}, false)
    h.submit({"op":"formation", "squads":[]}, false)
    h.submit({"op":"end"}, false)
    h.finished += 1

