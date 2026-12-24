extends RefCounted
## Deterministic, headless invasion simulation. The UI plays a completed trace.
## Negative IDs identify the invading heroes, including repeated types.
const EVENT_LIMIT := 100000


static func simulate(state: Dictionary, rules: Dictionary) -> Dictionary:
    var lineup := lineup_for(state, rules)
    var result := {
        "ok": true, "reason": "", "won": false, "year": state.year,
        "encounters": [], "initial": 0, "remaining": 0, "duration": 0,
        "hero_lineup": lineup.duplicate(true),
    }
    var wave: Array = lineup.get("heroes", [])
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
            hero.armor = hero.base_armor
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


static func lineup_for(state: Dictionary, rules: Dictionary) -> Dictionary:
    if state.has("hero_lineup"):
        return state.hero_lineup
    if rules.has("wave_pools"):
        return {}
    # Fixed-wave fixtures and rules predating the pools still work.
    var heroes: Array = rules.waves.get(str(state.year), [])
    return {"id": "", "name": "", "heroes": heroes}


static func _stop(result: Dictionary, reason: String) -> Dictionary:
    result.ok = false
    result.reason = reason
    return result


static func _fighter(id: int, type: String, stats: Dictionary) -> Dictionary:
    return {
        "id": id, "type": type, "hp": int(stats.hp), "initial": int(stats.hp),
        "max_hp": int(stats.hp), "attack": int(stats.attack),
        "armor": int(stats.armor), "interval": int(stats.interval_ms),
        "base_armor": int(stats.armor), "ability": str(stats.get("ability", "front")),
        "target_count": int(stats.get("target_count", 1)), "effect": int(stats.get("effect", 0)),
    }


static func _first_alive(team: Array) -> int:
    for i in team.size():
        if team[i].hp > 0:
            return i
    return -1


static func _targets(source: Dictionary, enemies: Array, front: int) -> Array[int]:
    if source.target_count == 1 and source.ability in ["front", "stun"]:
        return [front]
    var targets: Array[int] = []
    match source.ability:
        "corrode":
            for i in range(front, enemies.size()):
                if enemies[i].hp > 0 and enemies[i].armor > 0:
                    targets.append(i)
                    break
        "lowest_hp":
            var best := front
            for i in range(front + 1, enemies.size()):
                if enemies[i].hp > 0 and enemies[i].hp < enemies[best].hp:
                    best = i
            targets.append(best)
        "lowest_armor":
            # Scan left to right with stable ties. Only keep the best few indices.
            for i in range(front, enemies.size()):
                if enemies[i].hp <= 0:
                    continue
                var slot := targets.size()
                while slot > 0 and enemies[i].armor < enemies[targets[slot - 1]].armor:
                    slot -= 1
                if slot < source.target_count:
                    targets.insert(slot, i)
                    if targets.size() > source.target_count:
                        targets.pop_back()
        _:
            for i in range(front, enemies.size()):
                if enemies[i].hp > 0:
                    targets.append(i)
                    if targets.size() == source.target_count:
                        break
    return targets


static func _can_progress(team: Array, enemies: Array, front: int) -> bool:
    for unit in team:
        if unit.hp <= 0:
            continue
        for target in _targets(unit, enemies, front):
            if unit.ability == "corrode":
                if unit.effect > 0:
                    return true
            elif unit.attack > enemies[target].armor:
                return true
    return false


static func _fight(encounter: Dictionary, budget: int) -> String:
    var teams := [encounter.monsters, encounter.heroes]
    var next := {}
    var uses_lowest_hp := false
    for team in teams:
        for unit in team:
            if unit.interval <= 0 or unit.max_hp <= 0 or unit.target_count <= 0:
                return "生命、攻击间隔或目标数量配置无效"
            next[unit.id] = unit.interval
            uses_lowest_hp = uses_lowest_hp or unit.ability == "lowest_hp"
    var front := [_first_alive(teams[0]), _first_alive(teams[1])]
    var check_progress := true
    while front[0] != -1 and front[1] != -1:
        if check_progress:
            if not _can_progress(teams[0], teams[1], front[1]) and not _can_progress(teams[1], teams[0], front[0]):
                return "双方均无法造成伤害或改变护甲"
            check_progress = false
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
        next[source.id] = time + source.interval
        var enemy_side := 1 - side
        var enemies: Array = teams[enemy_side]
        # Snapshot all targets before applying damage; never spill onto a fourth target.
        var targets := _targets(source, enemies, front[enemy_side])
        if encounter.events.size() + targets.size() > budget:
            return "战斗事件数量异常"
        var killed := false
        for target in targets:
            var victim: Dictionary = enemies[target]
            var damage := 0 if source.ability == "corrode" else clampi(source.attack - victim.armor, 0, victim.hp)
            victim.hp -= damage
            encounter.duration = time
            if side == 0:
                encounter.damage += damage
                encounter.remaining -= damage
            var event := {
                "time": time, "side": side, "actor": actor, "target": target,
                "damage": damage, "hp": victim.hp, "killed": victim.hp == 0,
            }
            if source.ability == "corrode" and source.effect > 0:
                var erosion := mini(victim.armor, source.effect)
                victim.armor -= erosion
                event.armor_lost = erosion
            elif source.ability == "stun" and source.effect > 0 and victim.hp > 0:
                next[victim.id] += source.effect
                event.delay_ms = source.effect
            killed = killed or victim.hp == 0
            # HP changes can switch a lowest-HP attack even without a kill.
            check_progress = check_progress or victim.hp == 0 or (uses_lowest_hp and damage > 0) or event.has("armor_lost")
            encounter.events.append(event)
        if killed:
            front[enemy_side] = _first_alive(enemies)
    encounter.won = front[1] == -1
    return ""
