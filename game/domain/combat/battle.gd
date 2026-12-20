extends RefCounted
## Deterministic, headless invasion simulation. The UI plays a completed trace.
## Negative IDs identify the invading heroes, including repeated types.
const EVENT_LIMIT := 100000


static func simulate(state: Dictionary, rules: Dictionary) -> Dictionary:
    var result := {
        "ok": true, "reason": "", "won": false, "year": state.year,
        "encounters": [], "initial": 0, "remaining": 0, "duration": 0,
    }
    var wave: Array = rules.waves.get(str(state.year), [])
    if wave.is_empty():
        return _stop(result, "本年未配置勇者阵容")
    var heroes: Array = []
    for type in wave:
        if not rules.heroes.has(type):
            return _stop(result, "未知勇者类型")
        var hero := _fighter(-1 - heroes.size(), type, rules.heroes[type])
        heroes.append(hero)
        result.initial += hero.hp
    result.remaining = result.initial
    var available := {}
    for unit in state.units:
        available[unit.id] = unit.type
    var budget := EVENT_LIMIT
    for index in state.squads.size():
        var squad: Array = state.squads[index]
        if squad.is_empty():
            continue
        var monsters: Array = []
        for id in squad:
            if not available.has(id) or not rules.monsters.has(available[id]):
                return _stop(result, "编队包含重复或无效的怪物")
            var type: String = available[id]
            monsters.append(_fighter(id, type, rules.monsters[type]))
            available.erase(id)
        # A new encounter has its own snapshots. Earlier log entries stay immutable.
        heroes = heroes.duplicate(true)
        for hero in heroes:
            hero.initial = hero.hp
        var encounter := {
            "index": index, "duration": 0, "damage": 0, "remaining": result.remaining,
            "heroes": heroes, "monsters": monsters, "events": [], "won": false,
        }
        result.encounters.append(encounter)
        var error := _fight(encounter, budget)
        budget -= encounter.events.size()
        result.duration += encounter.duration
        result.remaining = encounter.remaining
        if not error.is_empty():
            return _stop(result, error)
        if encounter.won:
            result.won = true
            break
    return result


static func _stop(result: Dictionary, reason: String) -> Dictionary:
    result.ok = false
    result.reason = reason
    return result


static func _fighter(id: int, type: String, stats: Dictionary) -> Dictionary:
    return {
        "id": id, "type": type, "hp": int(stats.hp), "initial": int(stats.hp),
        "max_hp": int(stats.hp), "attack": int(stats.attack),
        "armor": int(stats.armor), "interval": int(stats.interval_ms),
    }


static func _first_alive(team: Array) -> int:
    for i in team.size():
        if team[i].hp > 0:
            return i
    return -1


static func _can_damage(team: Array, enemy: Dictionary) -> bool:
    for unit in team:
        if unit.hp > 0 and unit.attack > enemy.armor:
            return true
    return false


static func _fight(encounter: Dictionary, budget: int) -> String:
    var teams := [encounter.monsters, encounter.heroes]
    var next := {}
    for team in teams:
        for unit in team:
            if unit.interval <= 0 or unit.max_hp <= 0:
                return "生命或攻击间隔配置无效"
            next[unit.id] = unit.interval
    var front := [_first_alive(teams[0]), _first_alive(teams[1])]
    var check_armor := true
    while front[0] != -1 and front[1] != -1:
        if check_armor:
            if not _can_damage(teams[0], teams[1][front[1]]) and not _can_damage(teams[1], teams[0][front[0]]):
                return "双方均无法击破前排护甲"
            check_armor = false
        if encounter.events.size() >= budget:
            return "战斗事件数量异常"
        # Strict less-than preserves monster priority and formation order on ties.
        # Selecting anew after every attack drops killed actors and retargets instantly.
        var side := -1
        var actor := -1
        var time := 9223372036854775807
        for s in 2:
            for i in teams[s].size():
                var candidate: Dictionary = teams[s][i]
                if candidate.hp > 0 and next[candidate.id] < time:
                    time = next[candidate.id]
                    side = s
                    actor = i
        var source: Dictionary = teams[side][actor]
        var target: int = front[1 - side]
        var victim: Dictionary = teams[1 - side][target]
        var damage := clampi(source.attack - victim.armor, 0, victim.hp)
        victim.hp -= damage
        next[source.id] = time + source.interval
        encounter.duration = time
        if side == 0:
            encounter.damage += damage
            encounter.remaining -= damage
        encounter.events.append({
            "time": time, "side": side, "actor": actor, "target": target,
            "damage": damage, "hp": victim.hp, "killed": victim.hp == 0,
        })
        if victim.hp == 0:
            front[1 - side] = _first_alive(teams[1 - side])
            check_armor = true
    encounter.won = front[1] == -1
    return ""
