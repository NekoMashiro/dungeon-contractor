extends SceneTree

const Session = preload("res://app/session.gd")
const Battle = preload("res://domain/combat/battle.gd")
var rules: Dictionary
var session: Session
var failed := false

func send(cmd: Dictionary) -> void:
    cmd.revision = session.view().revision
    var r := session.dispatch(cmd)
    if not r.ok:
        push_error("%s %s" % [cmd.op, r.reason])
        failed = true

func check(ok: bool, message: String) -> void:
    if not ok:
        push_error(message)
        failed = true

func _initialize() -> void:
    rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
    rules.erase("wave_pools")
    for defend in [false,true]:
        session = Session.new(rules, 5)  # All three four-cell buildings have a square option.
        for month in range(1,13):
            if defend:
                if month == 1:
                    for pair in [["MINE",9],["RECRUIT",13]]:
                        send({"op":"build","type":pair[0],"shape":"SQUARE","anchor":Vector2i(pair[1],7),"rotation":0,"mirror":false})
                if month == 3:
                    send({"op":"build","type":"DEN","shape":"SQUARE","anchor":Vector2i(9,11),"rotation":0,"mirror":false})
                if month in [4,8]:
                    send({"op":"recruit","type":"TROLL","count":1})
            send({"op":"end"})
        check(session.view().phase=="prepare","must stop at year end")
        if defend:
            send({"op":"formation","squads":[[5,6,1,2,3,4]]})
        var state := session.view()
        var result := Battle.simulate(state,rules)
        check(result.ok and result.won==defend,"unexpected outcome")
        check(result==Battle.simulate(state,rules),"replay divergence")
        send({"op":"fight"})
        var final := session.view()
        check(final.phase=="report" and final.result==result,"report mismatch")
        var balance := int(rules.globals.START_GOLD)
        for e in final.ledger:
            balance += e.amount
        check(balance==final.gold,"ledger mismatch")
        check(balance == (62 if defend else 168), "unexpected year-end gold")
        print("defend=",defend," gold=",balance," heroes=",result.remaining," won=",result.won)
    quit(1 if failed else 0)
