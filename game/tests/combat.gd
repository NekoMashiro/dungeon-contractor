extends SceneTree

const Combat = preload("res://domain/combat/battle.gd")
const Portraits = preload("res://ui/units.gd")
const Replay = preload("res://ui/battle.gd")
const Face = preload("res://fonts/DungeonSC.ttf")

var checks := 0
var failures := 0
var data: Dictionary
var skipped := false


func _initialize() -> void:
    data = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
    data.erase("wave_pools")
    _priority()
    _continuity()
    _guards()
    _real_waves()
    var icons := Portraits.make_icons()
    _check(icons.size() == data.monsters.size() + data.heroes.size(), "portrait count")
    for units in [data.monsters, data.heroes]:
        for type in units:
            _check(icons[type].get_size() == Vector2(20, 20), "portrait " + type)
            for character in units[type].name:
                _check(Face.has_char(character.unicode_at(0)), "unit name glyph " + character)
    _playback.call_deferred()


func _playback() -> void:
    for party in [_party([[]]), _party([[9], [19]])]:
        var battle := Combat.simulate(party, data)
        var expected := battle.duplicate(true)
        var ui := Replay.new()
        ui.size = Vector2(1440, 900)
        root.add_child(ui)
        ui.setup(battle, data)
        ui.set_process(false)
        await process_frame
        if not battle.encounters.is_empty():
            ui._act("pause")
            ui._process(60.0)
            _check(ui.step == 0, "paused timeline")
            ui._act("pause")
            ui._act("4")
            for encounter in battle.encounters:
                ui._process(encounter.duration / 4000.0)
                _check(ui._damage() == encounter.damage, "playback damage")
                await process_frame
                ui._process(0.5)
        _check(ui.ended, "playback finishes")
        skipped = false
        ui.finished.connect(func(): skipped = true)
        ui._act("skip")
        _check(skipped and expected == battle, "skip without simulation mutation")
        ui.queue_free()
        await process_frame
    print("Combat checks: %d, failures: %d" % [checks, failures])
    quit(0 if checks >= 51 and failures == 0 else 1)


func _check(ok: bool, message: String) -> void:
    checks += 1
    if not ok:
        push_error(message)
        failures += 1


func _party(squads: Array) -> Dictionary:
    return {"year": 1, "units": [{"id": 19, "type": "GOBLIN"}, {"id": 9, "type": "GOBLIN"}], "squads": squads}


func _fixture() -> Dictionary:
    var rules := data.duplicate(true)
    rules.monsters.GOBLIN = {"hp": 5, "attack": 8, "armor": 0, "interval_ms": 1000}
    rules.heroes.SCOUT = {"hp": 5, "attack": 5, "armor": 1, "interval_ms": 1000}
    rules.waves["1"] = ["SCOUT", "SCOUT"]
    return rules


func _priority() -> void:
    var rules := _fixture()
    var party := _party([[19, 9]])
    var result := Combat.simulate(party, rules)
    _check(result.ok and result.won, "equal-speed victory")
    var enc: Dictionary = result.encounters[0]
    _check(enc.duration == 1000 and enc.damage == 10, "first attack, capped overkill")
    _check(enc.events.size() == 2, "dead actors cannot attack")
    for i in 2:
        var event: Dictionary = enc.events[i]
        _check(event.side == 0 and event.actor == i and event.target == i, "formation tie and retarget")
        _check(event.time == 1000 and event.killed and event.hp == 0, "simultaneous attacks")
        _check(enc.monsters[i].hp == 5, "monster HP")
    # A survivor on the enemy team still acts at this timestamp.
    var loss := Combat.simulate(_party([[19]]), rules)
    var hits: Array = loss.encounters[0].events
    _check(not loss.won and loss.remaining == 5, "unassigned unit stays out")
    _check(hits[1].actor == 1 and hits[1].side == 1, "surviving enemy acts")


func _continuity() -> void:
    var rules := _fixture()
    rules.heroes.SCOUT.interval_ms = 1500
    rules.heroes.SCOUT.hp = 11
    rules.waves["1"] = ["SCOUT"]
    var state := _party([[], [19], [], [9]])
    var before := state.duplicate(true)
    var result := Combat.simulate(state, rules)
    _check(before == state, "input snapshot isolation")
    _check(result == Combat.simulate(state, rules), "identical replay")
    _check(result.won and result.duration == 2500, "full invasion clock")
    var first: Dictionary = result.encounters[0]
    var second: Dictionary = result.encounters[1]
    _check(first.index == 1 and second.index == 3, "empty squads")
    _check(first.damage == 7 and first.heroes[0].hp == 4, "armor and snapshot isolation")
    _check(second.heroes[0].initial == 4 and second.heroes[0].hp == 0, "carry damage")
    _check(second.events[0].time == 1000 and second.damage == 4, "reset cooldown")
    rules.heroes.SCOUT.hp = 5
    rules.waves["1"] = ["SCOUT", "SCOUT"]
    result = Combat.simulate(state, rules)
    second = result.encounters[1]
    _check(second.heroes[0].initial == 0 and second.events[0].target == 1, "carry death")


func _guards() -> void:
    var rules := _fixture()
    var empty := Combat.simulate(_party([[]]), rules)
    _check(empty.ok and not empty.won and empty.encounters.is_empty(), "no defenders")
    _check(not Combat.simulate(_party([[9, 9]]), rules).ok, "duplicate")
    rules.heroes.SCOUT.armor = 10
    var blocked := Combat.simulate(_party([[9]]), rules)
    _check(blocked.ok and blocked.encounters[0].events[0].damage == 0, "one side blocked")
    rules.monsters.GOBLIN.armor = 5
    var stalemate := Combat.simulate(_party([[9]]), rules)
    _check(not stalemate.ok and not stalemate.reason.is_empty(), "stalemate is an error")
    rules.monsters.GOBLIN.interval_ms = 0
    _check(not Combat.simulate(_party([[9]]), rules).ok, "invalid interval")


func _real_waves() -> void:
    for year in range(1, 4):
        var state := _party([[9, 19]])
        state.year = year
        var result := Combat.simulate(state, data)
        var enc: Dictionary = result.encounters[0]
        _check(result.ok and result.duration > 0, "wave %d" % year)
        _check(enc.heroes.size() == data.waves[str(year)].size(), "configured team size")
        _check(result.initial - enc.damage == result.remaining, "remaining HP")
        _check(result == Combat.simulate(state, data), "deterministic wave")
