extends SceneTree
## Replay two campaigns using only legal player commands and the bundled rules.

const Session = preload("res://app/session.gd")
const OPENING = [[7,1,2,3,4,5,6]]
const VANGUARD = [7,8,1,2,3,4,5,6,9,10]

var rules: Dictionary
var game: Session
var failures := 0
var checks := 0
var finished := 0


func _initialize() -> void:
    rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
    for expand in [true, false]:
        _campaign(expand)
    print("Campaign tests: %d/2 runs, %d checks, %d failures" % [finished, checks, failures])
    quit(0 if failures == 0 and finished == 2 else 1)


func _check(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        push_error(label)


func _send(cmd: Dictionary, expect_ok := true) -> void:
    var before := game.view()
    cmd.revision = before.revision
    var outcome := game.dispatch(cmd)
    _check(outcome.ok == expect_ok, "Y%d M%d %s: %s" % [before.year, before.month, cmd, outcome.reason])
    if not expect_ok:
        _check(game.view() == before, "Rejected command changed state")


func _build(type: String, x: int, y: int, mirror := false) -> void:
    _send({"op":"build", "type":type, "shape":"DEN8" if type == "DEN_L" else "SQUARE",
        "anchor":Vector2i(x,y), "rotation":0, "mirror":mirror})


func _recruit(type: String, count: int) -> void:
    _send({"op":"recruit", "type":type, "count":count})


func _opening(month: int) -> void:
    match month:
        1:
            _build("MINE", 9, 7)
            _build("RECRUIT", 13, 7)
        2:
            _build("MINE", 9, 11)
        4:
            _recruit("GOBLIN", 2)
        5:
            _build("DEN", 13, 11)
        6:
            # Leave a cross of roads through the starting area. Excavate side rooms.
            _send({"op":"dig", "a":Vector2i(7,8), "b":Vector2i(8,9)})
        7:
            _recruit("TROLL", 1)
        9:
            _build("DEN", 7, 8)
            _send({"op":"dig", "a":Vector2i(15,8), "b":Vector2i(16,9)})
        12:
            _recruit("TROLL", 1)
            _build("MINE", 15, 8)


func _expansion(month: int) -> void:
    match month:
        1:
            _recruit("GOBLIN", 2)
        2:
            _send({"op":"dig", "a":Vector2i(9,4), "b":Vector2i(14,6)})
        7:
            _build("DEN_L", 9, 4)
        8:
            _build("DEN_L", 12, 4, true)
        11:
            _recruit("TROLL", 4)


func _campaign(expand: bool) -> void:
    game = Session.new(rules, 5)  # Three square options and soft soil north of the core.
    var years := 3 if expand else 2
    var previous_history: Array = []
    for year in range(1, years + 1):
        for month in range(1, 13):
            var current := game.view()
            _check(current.phase == "manage" and current.year == year and current.month == month,
                "Calendar mismatch")
            if year == 1:
                _opening(month)
            elif year == 2 and expand:
                _expansion(month)
            elif year == 2 and month == 1:
                _send({"op":"cancel", "id":current.orders[0].id})
                _send({"op":"cancel_recruit", "id":current.recruits[0].id})
                _check(game.view().gold == current.gold + 28 + 44 and game.view().reserved == 0,
                    "Partial orders must refund their full prepaid costs across years")
            _send({"op":"end"})
            if year == 2 and month == 1 and expand:
                var resumed := game.view()
                _check(resumed.orders.is_empty() and resumed.units.size() == 8,
                    "Both partial orders should finish in January")
        _check(game.view().phase == "prepare", "December must enter preparation")
        _send({"op":"next_year"}, false)
        if year == 1:
            _send({"op":"formation", "squads":OPENING})
        elif expand and year == 2:
            _send({"op":"formation", "squads":[VANGUARD]})
        elif expand:
            _send({"op":"formation", "squads":[VANGUARD,[11,12,13,14]]})
        var ready := game.view()
        _send({"op":"fight"})
        var report := game.view()
        var won := expand or year == 1
        var ending := "continue" if year < years else ("victory" if expand else "defeat")
        print("expand=%s Y%d gold=%d hero HP=%d ending=%s" % [
            expand, year, report.gold, report.result.remaining, report.ending])
        _check(report.phase == "report" and report.result.won == won and report.ending == ending,
            "Wrong report outcome")
        _check(report.history.size() == year and report.history.slice(0, year-1) == previous_history,
            "Annual history overwritten")
        var record: Dictionary = report.history.back()
        _check(record.year == year and record.won == won and record.gold == ready.gold,
            "Year summary mismatch")
        if year == 1:
            _check(record.totals.build == -158 and record.totals.recruit == -108,
                "All prepayments belong to year one")
            _check(record.totals.cancel == 0 and record.totals.cancel_recruit == 0,
                "Year one cannot include future refunds")
        elif not expand:
            _check(record.totals.build == 0 and record.totals.recruit == 0,
                "Year two double-counted previous purchases")
            _check(record.totals.cancel == 28 and record.totals.cancel_recruit == 44,
                "Refunds must be booked in year two")
        previous_history = report.history
        var balance := int(rules.globals.START_GOLD)
        var months := 0
        for entry in report.ledger:
            balance += entry.amount
            if entry.kind == "income":
                months += 1
        _check(balance == report.gold and months == year * 12, "Campaign ledger mismatch")
        if year == 1:
            _check(report.orders.size() == 1 and report.orders[0].progress == 3,
                "Expected mine at 3/4")
            _check(report.recruits.size() == 1 and report.recruits[0].progress == 2,
                "Expected troll at 2/4")
        _send({"op":"end"}, false)
        _send({"op":"fight"}, false)
        _send({"op":"formation", "squads":[]}, false)
        if year == years:
            _send({"op":"next_year"}, false)
            _send({"op":"dig", "a":Vector2i.ZERO, "b":Vector2i.ZERO}, false)
        else:
            _send({"op":"next_year"})
            var january := game.view()
            for key in ["seed","terrain","shapes","roads","gold","ledger","dug","buildings","units","roster","squads","recruits","orders","reserved"]:
                _check(january[key] == ready[key], "Year boundary changed " + key)
            _check(january.history == previous_history, "Lost annual history")
            _send({"op":"next_year"}, false)
    finished += 1
