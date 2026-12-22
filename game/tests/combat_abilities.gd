extends SceneTree

const Battle = preload("res://domain/combat/battle.gd")

var checks := 0
var failures := 0


func _initialize() -> void:
    _front_volley()
    _lowest_current_hp()
    _lowest_current_armor()
    _corrode_and_reset()
    _stun_stacks_and_resets()
    _stun_does_not_delay_a_kill()
    _bypass_then_stalemate()
    _erosion_unlocks_damage()
    _armor_only_progress_then_stalemate()
    _stun_only_is_stalemate()
    print("Combat ability checks: %d, failures: %d" % [checks, failures])
    quit(0 if failures == 0 else 1)


func _stats(hp: int, attack: int, armor: int, interval: int, ability := "", count := 0, effect := 0) -> Dictionary:
    var stats := {"hp": hp, "attack": attack, "armor": armor, "interval_ms": interval}
    if not ability.is_empty():
        stats.ability = ability
    if count > 0:
        stats.target_count = count
    if effect > 0:
        stats.effect = effect
    return stats


func _simulate(label: String, monsters: Dictionary, heroes: Dictionary, wave: Array, squads: Array) -> Dictionary:
    var rules := {"monsters": monsters, "heroes": heroes, "waves": {"1": wave}}
    var state := {"year": 1, "units": [], "squads": []}
    var id := 100
    for squad in squads:
        var ids := []
        for type in squad:
            ids.append(id)
            state.units.push_front({"id": id, "type": type})
            id -= 1
        state.squads.append(ids)
    var original_state := state.duplicate(true)
    var original_rules := rules.duplicate(true)
    var result := Battle.simulate(state, rules)
    var replay := Battle.simulate(state, rules)
    _check(state == original_state and rules == original_rules, label + ": inputs are unchanged")
    _check(result == replay, label + ": deterministic replay")
    return result


func _check(ok: bool, message: String) -> void:
    checks += 1
    if not ok:
        failures += 1
        push_error(message)


func _encounter(result: Dictionary, index: int) -> Dictionary:
    var encounters: Array = result.get("encounters", [])
    return encounters[index] if index < encounters.size() else {}


func _trace(label: String, encounter: Dictionary, expected: Array) -> void:
    var actual: Array = encounter.get("events", [])
    _check(actual.size() == expected.size(),
        "%s: expected %d events, got %d" % [label, expected.size(), actual.size()])
    for i in mini(actual.size(), expected.size()):
        _check(actual[i] == expected[i],
            "%s: event %d expected %s, got %s" % [label, i, expected[i], actual[i]])


func _event(time: int, side: int, actor: int, target: int, damage: int, hp: int, extra := {}) -> Dictionary:
    var event := {
        "time": time, "side": side, "actor": actor, "target": target,
        "damage": damage, "hp": hp, "killed": hp == 0,
    }
    event.merge(extra)
    return event


func _snapshot(encounter: Dictionary) -> Array:
    var values := []
    for hero in encounter.get("heroes", []):
        values.append([hero.initial, hero.hp, hero.armor])
    return values


func _front_volley() -> void:
    var result := _simulate("front volley",
        {"volley": _stats(5, 2, 0, 100, "front", 3)},
        {"left": _stats(3, 1, 0, 100), "fragile": _stats(1, 1, 0, 100), "middle": _stats(2, 1, 0, 100)},
        ["left", "fragile", "middle", "fragile", "fragile"], [["volley"]])
    var encounter := _encounter(result, 0)
    _check(result.ok and result.won and result.duration == 200 and result.remaining == 0,
        "front volley: victory at 200 ms")
    _trace("front volley", encounter, [
        _event(100, 0, 0, 0, 2, 1),
        _event(100, 0, 0, 1, 1, 0),
        _event(100, 0, 0, 2, 2, 0),
        _event(100, 1, 0, 0, 1, 4),
        _event(100, 1, 3, 0, 1, 3),
        _event(100, 1, 4, 0, 1, 2),
        _event(200, 0, 0, 0, 1, 0),
        _event(200, 0, 0, 3, 1, 0),
        _event(200, 0, 0, 4, 1, 0),
    ])
    _check(encounter.get("damage") == 8, "front volley: aggregate includes only applied HP damage")


func _lowest_current_hp() -> void:
    var result := _simulate("lowest hp",
        {"lead": _stats(5, 2, 0, 100), "hunter": _stats(5, 1, 0, 100, "lowest_hp")},
        {"left": _stats(7, 1, 0, 1000), "rear": _stats(4, 1, 0, 1000)},
        ["left", "rear", "rear"], [["lead", "hunter"]])
    _check(result.ok and result.won and result.duration == 500, "lowest hp: victory at 500 ms")
    _trace("lowest hp", _encounter(result, 0), [
        _event(100, 0, 0, 0, 2, 5),
        _event(100, 0, 1, 1, 1, 3),
        _event(200, 0, 0, 0, 2, 3),
        _event(200, 0, 1, 0, 1, 2),
        _event(300, 0, 0, 0, 2, 0),
        _event(300, 0, 1, 1, 1, 2),
        _event(400, 0, 0, 1, 2, 0),
        _event(400, 0, 1, 2, 1, 3),
        _event(500, 0, 0, 2, 2, 1),
        _event(500, 0, 1, 2, 1, 0),
    ])


func _lowest_current_armor() -> void:
    var result := _simulate("lowest armor",
        {"rust": _stats(5, 0, 2, 100, "corrode", 0, 1), "pierce": _stats(5, 3, 2, 100, "lowest_armor", 3)},
        {"plate": _stats(2, 1, 4, 1000), "mail": _stats(2, 1, 2, 1000),
            "cloth": _stats(5, 1, 0, 1000), "rear": _stats(1, 1, 2, 1000)},
        ["plate", "mail", "cloth", "rear", "rear"], [["rust", "pierce"]])
    _check(result.ok and result.won and result.duration == 300, "lowest armor: victory at 300 ms")
    _trace("lowest armor", _encounter(result, 0), [
        _event(100, 0, 0, 0, 0, 2, {"armor_lost": 1}),
        _event(100, 0, 1, 2, 3, 2),
        _event(100, 0, 1, 1, 1, 1),
        _event(100, 0, 1, 3, 1, 0),
        _event(200, 0, 0, 0, 0, 2, {"armor_lost": 1}),
        _event(200, 0, 1, 2, 2, 0),
        _event(200, 0, 1, 0, 1, 1),
        _event(200, 0, 1, 1, 1, 0),
        _event(300, 0, 0, 0, 0, 1, {"armor_lost": 1}),
        _event(300, 0, 1, 0, 1, 0),
        _event(300, 0, 1, 4, 1, 0),
    ])


func _corrode_and_reset() -> void:
    var result := _simulate("corrode reset",
        {"rust": _stats(2, 0, 0, 100, "corrode", 0, 1), "chip": _stats(1, 1, 0, 175),
            "finisher": _stats(1, 3, 0, 100)},
        {"cloth": _stats(2, 2, 0, 500), "plate": _stats(3, 2, 2, 500), "mail": _stats(2, 2, 1, 500)},
        ["cloth", "plate", "mail"], [["rust", "chip"], [], ["finisher"]])
    _check(result.ok and result.won and result.duration == 900 and result.encounters.size() == 2,
        "corrode reset: two encounters total 900 ms")
    var first := _encounter(result, 0)
    var second := _encounter(result, 1)
    _trace("corrode reset / first", first, [
        _event(100, 0, 0, 1, 0, 3, {"armor_lost": 1}),
        _event(175, 0, 1, 0, 1, 1),
        _event(200, 0, 0, 1, 0, 3, {"armor_lost": 1}),
        _event(300, 0, 0, 2, 0, 2, {"armor_lost": 1}),
        _event(350, 0, 1, 0, 1, 0),
        _event(500, 1, 1, 0, 2, 0),
        _event(500, 1, 2, 1, 1, 0),
    ])
    _trace("corrode reset / second", second, [
        _event(100, 0, 0, 1, 1, 2),
        _event(200, 0, 0, 1, 1, 1),
        _event(300, 0, 0, 1, 1, 0),
        _event(400, 0, 0, 2, 2, 0),
    ])
    _check(first.get("index") == 0 and second.get("index") == 2, "corrode reset: empty squad skipped")
    var first_snapshot := [[2, 0, 0], [3, 3, 0], [2, 2, 0]]
    _check(_snapshot(first) == first_snapshot, "corrode reset: first encounter preserves eroded armor and HP")
    _check(_snapshot(second) == [[0, 0, 0], [3, 0, 2], [2, 0, 1]],
        "corrode reset: armor restored but death and HP carry")
    if second.get("heroes", []).size() == 3:
        second.heroes[1].armor = 99
        _check(_snapshot(first) == first_snapshot, "corrode reset: hero snapshots do not share nested state")


func _stun_stacks_and_resets() -> void:
    var result := _simulate("stun stack",
        {"stunner": _stats(8, 1, 0, 600, "stun", 0, 500), "next": _stats(4, 1, 0, 800)},
        {"fast": _stats(5, 4, 1, 800), "cleanup": _stats(5, 6, 0, 6500)},
        ["fast", "cleanup"], [["stunner"], ["next"]])
    _check(result.ok and not result.won and result.duration == 7300,
        "stun stack: surviving invaders over 7300 ms")
    _trace("stun stack / first", _encounter(result, 0), [
        _event(600, 0, 0, 0, 0, 5, {"delay_ms": 500}),
        _event(1200, 0, 0, 0, 0, 5, {"delay_ms": 500}),
        _event(1800, 0, 0, 0, 0, 5, {"delay_ms": 500}),
        _event(2300, 1, 0, 0, 4, 4),
        _event(2400, 0, 0, 0, 0, 5, {"delay_ms": 500}),
        _event(3000, 0, 0, 0, 0, 5, {"delay_ms": 500}),
        _event(3600, 0, 0, 0, 0, 5, {"delay_ms": 500}),
        _event(4200, 0, 0, 0, 0, 5, {"delay_ms": 500}),
        _event(4800, 0, 0, 0, 0, 5, {"delay_ms": 500}),
        _event(5400, 0, 0, 0, 0, 5, {"delay_ms": 500}),
        _event(6000, 0, 0, 0, 0, 5, {"delay_ms": 500}),
        _event(6500, 1, 1, 0, 4, 0),
    ])
    _trace("stun stack / second", _encounter(result, 1), [
        _event(800, 0, 0, 0, 0, 5),
        _event(800, 1, 0, 0, 4, 0),
    ])


func _stun_does_not_delay_a_kill() -> void:
    var result := _simulate("hero stun",
        {"left": _stats(5, 1, 0, 200), "right": _stats(4, 1, 0, 200)},
        {"stunner": _stats(6, 4, 0, 100, "stun", 0, 500)},
        ["stunner"], [["left", "right"]])
    _check(result.ok and not result.won and result.remaining == 5, "hero stun: surviving invader")
    _trace("hero stun", _encounter(result, 0), [
        _event(100, 1, 0, 0, 4, 1, {"delay_ms": 500}),
        _event(200, 0, 1, 0, 1, 5),
        _event(200, 1, 0, 0, 1, 0),
        _event(300, 1, 0, 1, 4, 0),
    ])


func _bypass_then_stalemate() -> void:
    var result := _simulate("bypass",
        {"hunter": _stats(5, 2, 5, 100, "lowest_hp")},
        {"plate": _stats(9, 1, 2, 1000), "rear": _stats(2, 1, 0, 1000)},
        ["plate", "rear"], [["hunter"]])
    _check(not result.ok and not result.reason.is_empty() and result.remaining == 9,
        "bypass: only the reachable rear target takes damage before stalemate")
    _trace("bypass", _encounter(result, 0), [_event(100, 0, 0, 1, 2, 0)])


func _erosion_unlocks_damage() -> void:
    var result := _simulate("erosion unlocks damage",
        {"rust": _stats(1, 0, 5, 100, "corrode", 0, 1), "chip": _stats(1, 1, 5, 100)},
        {"plate": _stats(2, 1, 2, 150)},
        ["plate"], [["rust", "chip"]])
    _check(result.ok and result.won and result.duration == 300 and result.remaining == 0,
        "erosion unlocks damage: initially blocked attack can win after erosion")
    _trace("erosion unlocks damage", _encounter(result, 0), [
        _event(100, 0, 0, 0, 0, 2, {"armor_lost": 1}),
        _event(100, 0, 1, 0, 0, 2),
        _event(150, 1, 0, 0, 0, 1),
        _event(200, 0, 0, 0, 0, 2, {"armor_lost": 1}),
        _event(200, 0, 1, 0, 1, 1),
        _event(300, 0, 1, 0, 1, 0),
    ])


func _armor_only_progress_then_stalemate() -> void:
    # Corrode changes armor, never HP, even with a nonzero attack in the fixture.
    var result := _simulate("armor only",
        {"rust": _stats(5, 9, 4, 100, "corrode", 0, 1)},
        {"plate": _stats(3, 1, 2, 80)},
        ["plate"], [["rust"]])
    _check(not result.ok and not result.reason.is_empty() and result.remaining == 3,
        "armor only: eroding armor counts as progress; combat stops once erosion runs out")
    _trace("armor only", _encounter(result, 0), [
        _event(80, 1, 0, 0, 0, 5),
        _event(100, 0, 0, 0, 0, 3, {"armor_lost": 1}),
        _event(160, 1, 0, 0, 0, 5),
        _event(200, 0, 0, 0, 0, 3, {"armor_lost": 1}),
    ])


func _stun_only_is_stalemate() -> void:
    var result := _simulate("stun only",
        {"stunner": _stats(5, 1, 1, 100, "stun", 0, 500)},
        {"blocked": _stats(5, 1, 1, 100)},
        ["blocked"], [["stunner"]])
    _check(not result.ok and not result.reason.is_empty() and result.duration == 0,
        "stun only: schedule changes cannot break an HP and armor stalemate")
    _trace("stun only", _encounter(result, 0), [])
