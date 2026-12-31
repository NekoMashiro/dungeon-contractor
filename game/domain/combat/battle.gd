extends RefCounted
## Deterministic, headless combat simulation for both annual invasions and ancient camps.
const Copy = preload("res://copy.gd")
## Negative IDs identify opposing units (heroes or camp garrisons), including repeated types.
const EVENT_LIMIT := 100000
const INF_TIME := 9223372036854775807
const MIRROR_ID_BASE := 1000000000


static func simulate(state: Dictionary, rules: Dictionary) -> Dictionary:
	return simulate_battle(state, rules)


static func simulate_battle(state: Dictionary, rules: Dictionary, options: Dictionary = {}) -> Dictionary:
	return simulate_with_setup(state, rules, resolve_setup(state, rules, options))


static func simulate_with_setup(state: Dictionary, rules: Dictionary, setup: Dictionary) -> Dictionary:
	var result := {
		"ok": true, "reason": "", "won": false, "year": int(state.get("year", 1)),
		"mode": setup.mode, "camp_id": setup.camp_id,
		"player_relics": setup.player_relics.duplicate(),
		"enemy_relics": setup.enemy_relics.duplicate(),
		"encounters": [], "initial": 0, "remaining": 0, "duration": 0,
		"hero_lineup": setup.lineup.duplicate(true),
	}
	if not setup.ok:
		return _stop(result, setup.reason)
	var wave: Array = setup.enemies
	var catalog: Dictionary = setup.catalog
	var enemies: Array = []
	for type in wave:
		if not catalog.has(type):
			return _stop(result, Copy.t(Copy.COMBAT_UNKNOWN_ENEMY_TYPE) % str(type))
		var enemy := _fighter(-1 - enemies.size(), type, catalog[type])
		enemies.append(enemy)
		result.initial += enemy.hp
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
				return _stop(result, Copy.t(Copy.COMBAT_FORMATION_DUPLICATE))
			var type: String = available[id]
			monsters.append(_fighter(id, type, rules.monsters[type]))
			available.erase(id)
		# A new encounter has its own snapshots. Earlier log entries stay immutable.
		var next_enemies: Array = []
		for prev_enemy in enemies:
			if prev_enemy.get("is_mirror", false):
				continue
			var enemy: Dictionary = prev_enemy.duplicate(true)
			enemy.initial = enemy.hp
			enemy.armor = enemy.base_armor
			enemy.attack = enemy.base_attack
			enemy.interval = enemy.base_interval
			enemy.erase("banished")
			enemy.erase("banish_until")
			next_enemies.append(enemy)
		enemies = next_enemies
		var encounter := {
			"index": index, "duration": 0, "damage": 0, "remaining": _living_hp(enemies),
			"heroes": enemies, "monsters": monsters, "events": [],
			"opening_events": [], "periodic_events": [], "won": false,
		}
		result.encounters.append(encounter)
		var error := _fight(encounter, budget, rules, setup.player_relics, setup.enemy_relics)
		budget -= encounter.events.size() + encounter.periodic_events.size()
		result.duration += encounter.duration
		if result.encounters.size() == 1:
			result.initial = maxi(result.initial, _initial_hp(encounter.heroes))
		result.remaining = encounter.remaining
		if not error.is_empty():
			return _stop(result, error)
		if encounter.won:
			result.won = true
			break
	return result


static func resolve_setup(state: Dictionary, rules: Dictionary, options: Dictionary = {}) -> Dictionary:
	var mode := str(options.get("mode", "invasion"))
	var camp_id := str(options.get("camp_id", ""))
	var raw_player: Array = options.player_relics if options.has("player_relics") else state.get("relics", [])
	var player_relics := normalize_relics(raw_player, rules)
	if mode == "camp":
		var camps: Dictionary = rules.get("camps", {})
		var enemy_catalog: Dictionary = options.get("enemy_catalog", rules.get("camp_monsters", {}))
		if options.has("enemies"):
			var custom_enemies: Array = options.enemies.duplicate()
			if custom_enemies.is_empty():
				return _bad_setup(mode, camp_id, player_relics, Copy.t(Copy.COMBAT_CAMP_GARRISON_MISSING))
			var raw_enemy: Array = options.get("enemy_relics", [])
			var enemy_relics := normalize_relics(raw_enemy, rules)
			return {
				"ok": true, "reason": "", "mode": mode, "camp_id": camp_id,
				"lineup": {"id": camp_id, "name": str(options.get("name", "")), "heroes": custom_enemies},
				"enemies": custom_enemies, "catalog": enemy_catalog,
				"player_relics": player_relics, "enemy_relics": enemy_relics,
			}
		if camp_id.is_empty() or not camps.has(camp_id):
			return _bad_setup(mode, camp_id, player_relics, Copy.t(Copy.COMBAT_UNKNOWN_CAMP))
		var camp: Dictionary = camps[camp_id]
		var garrison: Array = camp.get("garrison", []).duplicate()
		if garrison.is_empty():
			return _bad_setup(mode, camp_id, player_relics, Copy.t(Copy.COMBAT_CAMP_NO_GARRISON))
		var raw_camp_relics: Array = options.enemy_relics if options.has("enemy_relics") else [camp.relic]
		var camp_relics := normalize_relics(raw_camp_relics, rules)
		return {
			"ok": true, "reason": "", "mode": mode, "camp_id": camp_id,
			"lineup": {"id": camp_id, "name": str(camp.get("name", "")), "heroes": garrison},
			"enemies": garrison, "catalog": enemy_catalog,
			"player_relics": player_relics, "enemy_relics": camp_relics,
		}
	if mode != "invasion":
		return _bad_setup(mode, camp_id, player_relics, Copy.t(Copy.COMBAT_UNKNOWN_MODE))
	var lineup := lineup_for(state, rules)
	var heroes: Array = options.enemies.duplicate() if options.has("enemies") else lineup.get("heroes", []).duplicate()
	if heroes.is_empty():
		return _bad_setup(mode, camp_id, player_relics, Copy.t(Copy.COMBAT_NO_HERO_LINEUP))
	var enemy_relics := normalize_relics(options.get("enemy_relics", []), rules)
	return {
		"ok": true, "reason": "", "mode": mode, "camp_id": "",
		"lineup": lineup if not options.has("enemies") else {"id": "", "name": "", "heroes": heroes},
		"enemies": heroes, "catalog": options.get("enemy_catalog", rules.get("heroes", {})),
		"player_relics": player_relics, "enemy_relics": enemy_relics,
	}


static func _bad_setup(mode: String, camp_id: String, player_relics: Array, reason: String) -> Dictionary:
	return {
		"ok": false, "reason": reason, "mode": mode, "camp_id": camp_id,
		"lineup": {}, "enemies": [], "catalog": {},
		"player_relics": player_relics, "enemy_relics": [],
	}


static func normalize_relics(raw: Array, rules: Dictionary) -> Array:
	if raw.is_empty():
		return []
	var seen := {}
	var ordered: Array = []
	var defs: Dictionary = rules.get("relics", {})
	for item in raw:
		var id := str(item)
		if id.is_empty() or seen.has(id):
			continue
		seen[id] = true
		ordered.append(id)
	ordered.sort_custom(func(a: String, b: String) -> bool:
		var oa := int(defs.get(a, {}).get("order", 999))
		var ob := int(defs.get(b, {}).get("order", 999))
		return a < b if oa == ob else oa < ob
	)
	return ordered


static func _merged_relics(player_relics: Array, enemy_relics: Array, rules: Dictionary) -> Array:
	var combined: Array = []
	var defs: Dictionary = rules.get("relics", {})
	for id in player_relics:
		combined.append({"id": id, "side": 0, "order": int(defs.get(id, {}).get("order", 999))})
	for id in enemy_relics:
		combined.append({"id": id, "side": 1, "order": int(defs.get(id, {}).get("order", 999))})
	combined.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.order != b.order:
			return a.order < b.order
		return a.side < b.side
	)
	return combined


static func _relic_param(rules: Dictionary, id: String, index: int, fallback: int) -> int:
	var params: Array = rules.get("relics", {}).get(id, {}).get("params", [])
	return int(params[index]) if index < params.size() else fallback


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
		"max_hp": int(stats.hp), "attack": int(stats.attack), "base_attack": int(stats.attack),
		"armor": int(stats.armor), "base_armor": int(stats.armor),
		"interval": int(stats.interval_ms), "base_interval": int(stats.interval_ms),
		"ability": str(stats.get("ability", "front")),
		"target_count": int(stats.get("target_count", 1)), "effect": int(stats.get("effect", 0)),
	}


static func _pct_floor(value: int, pct: int) -> int:
	if value <= 0 or pct <= 0:
		return 0
	return (value * pct) / 100


static func _pct_ceil(value: int, pct: int) -> int:
	if value <= 0 or pct <= 0:
		return 0
	return (value * pct + 99) / 100


static func _living_hp(team: Array) -> int:
	var total := 0
	for unit in team:
		if unit.hp > 0 and not unit.get("is_mirror", false):
			total += int(unit.hp)
	return total


static func _initial_hp(team: Array) -> int:
	var total := 0
	for unit in team:
		if not unit.get("is_mirror", false):
			total += int(unit.initial)
	return total


static func _is_active(unit: Dictionary) -> bool:
	return unit.hp > 0 and not unit.get("banished", false)


static func _has_any_living(team: Array) -> bool:
	for unit in team:
		if unit.hp > 0:
			return true
	return false


static func _has_banished(teams: Array) -> bool:
	for team in teams:
		for unit in team:
			if unit.hp > 0 and unit.get("banished", false):
				return true
	return false


static func _first_active(team: Array) -> int:
	for i in team.size():
		if _is_active(team[i]):
			return i
	return -1


static func _active_indices(team: Array) -> Array[int]:
	var indices: Array[int] = []
	for i in team.size():
		if _is_active(team[i]):
			indices.append(i)
	return indices


static func _front_indices(team: Array, count: int) -> Array[int]:
	var indices: Array[int] = []
	for i in team.size():
		if _is_active(team[i]):
			indices.append(i)
			if indices.size() >= count:
				break
	return indices


static func _rear_indices(team: Array, count: int) -> Array[int]:
	var indices: Array[int] = []
	for i in range(team.size() - 1, -1, -1):
		if _is_active(team[i]):
			indices.append(i)
			if indices.size() >= count:
				break
	indices.reverse()
	return indices


static func _init_ctx() -> Dictionary:
	return {
		"war_cry_until": [0, 0],
		"war_cry_bonus": [0, 0],
		"ambush": [0, 0],
		"deep_slash": [0, 0],
		"deep_slash_pct": [180, 180],
		"ethereal": [0, 0],
		"shell_chime_step": [0, 0],
		"shell_chime_min": [100, 100],
		"flesh_period": [0, 0],
		"flesh_pct": [0, 0],
		"flesh_next": [INF_TIME, INF_TIME],
		"miasma_period": [0, 0],
		"miasma_delta": [0, 0],
		"miasma_next": [INF_TIME, INF_TIME],
		"death_drum_pct": [0, 0],
	}


static func _register_runtime_relics(ordered_relics: Array, rules: Dictionary, ctx: Dictionary) -> void:
	for entry in ordered_relics:
		var id: String = entry.id
		var side: int = entry.side
		match id:
			"CAMP_AMBUSH":
				ctx.ambush[side] += _relic_param(rules, id, 0, 6)
			"CAMP_DEEP_SLASH":
				ctx.deep_slash[side] += _relic_param(rules, id, 0, 4)
				ctx.deep_slash_pct[side] = _relic_param(rules, id, 1, 180)
			"CAMP_ETHEREAL":
				ctx.ethereal[side] += _relic_param(rules, id, 0, 4)
			"CAMP_SHELL_CHIME":
				ctx.shell_chime_step[side] += _relic_param(rules, id, 0, 20)
				ctx.shell_chime_min[side] = _relic_param(rules, id, 1, 100)
			"CAMP_FLESH_SURGE":
				var period := _relic_param(rules, id, 0, 1000)
				ctx.flesh_period[side] = period
				ctx.flesh_pct[side] = _relic_param(rules, id, 1, 1)
				ctx.flesh_next[side] = period
			"CAMP_MIASMA":
				var period := _relic_param(rules, id, 0, 2500)
				ctx.miasma_period[side] = period
				ctx.miasma_delta[side] = _relic_param(rules, id, 1, 1)
				ctx.miasma_next[side] = period
			"RUIN_DEATH_DRUM":
				ctx.death_drum_pct[side] = _relic_param(rules, id, 0, 80)


static func _apply_opening_static(
	teams: Array,
	ordered_relics: Array,
	rules: Dictionary,
	next: Dictionary,
	ctx: Dictionary,
	encounter: Dictionary,
	budget: int,
	uses_lowest_hp: bool
) -> String:
	var log: Array = encounter.opening_events
	for entry in ordered_relics:
		var id: String = entry.id
		var side: int = entry.side
		var enemy_side := 1 - side
		var allies: Array = teams[side]
		var foes: Array = teams[enemy_side]
		match id:
			"SHOP_STEEL_SHIELD":
				var count := _relic_param(rules, id, 0, 1)
				var bonus := _relic_param(rules, id, 1, 20)
				var targets := _front_indices(allies, count)
				for idx in targets:
					allies[idx].armor += bonus
				if not targets.is_empty():
					log.append({"relic": id, "side": side, "targets": targets, "armor_delta": bonus})
			"SHOP_WHETSTONE":
				var count := _relic_param(rules, id, 0, 2)
				var bonus := _relic_param(rules, id, 1, 20)
				var targets := _rear_indices(allies, count)
				for idx in targets:
					allies[idx].attack += bonus
				if not targets.is_empty():
					log.append({"relic": id, "side": side, "targets": targets, "attack_delta": bonus})
			"SHOP_ARMOR_WEDGE":
				var count := _relic_param(rules, id, 0, 1)
				var amount := _relic_param(rules, id, 1, 30)
				var ally_bonus := _relic_param(rules, id, 2, 0)
				var targets := _front_indices(foes, count)
				for idx in targets:
					foes[idx].armor = maxi(0, foes[idx].armor - amount)
				var ally_targets: Array[int] = _front_indices(allies, 1) if ally_bonus > 0 else []
				for idx in ally_targets:
					allies[idx].attack += ally_bonus
				if not targets.is_empty() or not ally_targets.is_empty():
					var ev := {"relic": id, "side": side, "targets": targets, "armor_delta": -amount}
					if ally_bonus > 0 and not ally_targets.is_empty():
						ev["ally_targets"] = ally_targets
						ev["attack_delta"] = ally_bonus
					log.append(ev)
			"SHOP_DULL_CURSE":
				var count := _relic_param(rules, id, 0, 2)
				var amount := _relic_param(rules, id, 1, 8)
				var targets := _rear_indices(foes, count)
				for idx in targets:
					foes[idx].attack = maxi(0, foes[idx].attack - amount)
				if not targets.is_empty():
					log.append({"relic": id, "side": side, "targets": targets, "attack_delta": -amount})
			"RUIN_ECHO_BELL":
				var bonus := _relic_param(rules, id, 0, 6)
				var seen_types := {}
				var targets: Array[int] = []
				for i in allies.size():
					if not _is_active(allies[i]):
						continue
					var t: String = allies[i].type
					if not seen_types.has(t):
						seen_types[t] = true
						allies[i].attack += bonus
						targets.append(i)
				if not targets.is_empty():
					log.append({"relic": id, "side": side, "targets": targets, "attack_delta": bonus})
			"RUIN_TERRACOTTA":
				var pct := _relic_param(rules, id, 0, 30)
				var counts := {}
				var first_pos := {}
				for i in allies.size():
					if not _is_active(allies[i]):
						continue
					var t: String = allies[i].type
					counts[t] = counts.get(t, 0) + 1
					if not first_pos.has(t):
						first_pos[t] = i
				var best_type := ""
				var best_count := 0
				var best_pos := 2147483647
				for t in counts:
					var c: int = counts[t]
					var pos: int = first_pos[t]
					if c > best_count or (c == best_count and pos < best_pos):
						best_count = c
						best_pos = pos
						best_type = t
				var targets: Array[int] = []
				if not best_type.is_empty():
					for i in allies.size():
						if _is_active(allies[i]) and allies[i].type == best_type:
							var bonus := _pct_floor(int(allies[i].max_hp), pct)
							allies[i].max_hp += bonus
							allies[i].hp += bonus
							allies[i].initial += bonus
							targets.append(i)
					log.append({"relic": id, "side": side, "type": best_type, "targets": targets, "hp_pct": pct})
			"CAMP_WAR_CRY":
				var duration := _relic_param(rules, id, 0, 2000)
				var bonus := _relic_param(rules, id, 1, 20)
				ctx.war_cry_until[side] = maxi(int(ctx.war_cry_until[side]), duration)
				ctx.war_cry_bonus[side] += bonus
				log.append({"relic": id, "side": side, "duration_ms": duration, "attack_delta": bonus})
			"CAMP_SHATTER_CANNON":
				var count := _relic_param(rules, id, 0, 2)
				var amount := _relic_param(rules, id, 1, 10)
				var direct_dmg := _relic_param(rules, id, 2, 0)
				var targets := _front_indices(foes, count)
				var hits: Array = []
				var killed_indices: Array[int] = []
				for idx in targets:
					var victim: Dictionary = foes[idx]
					var armor_lost := mini(victim.armor, amount)
					victim.armor -= armor_lost
					var dmg := mini(victim.hp, direct_dmg) if direct_dmg > 0 else 0
					victim.hp -= dmg
					if side == 0:
						encounter.damage += dmg
					if victim.hp == 0:
						killed_indices.append(idx)
					if direct_dmg > 0:
						hits.append({
							"target": idx, "damage": dmg, "armor_lost": armor_lost,
							"hp": victim.hp, "killed": victim.hp == 0,
						})
				encounter.remaining = _living_hp(teams[1])
				if not targets.is_empty():
					var ev := {"relic": id, "side": side, "targets": targets, "armor_delta": -amount}
					if direct_dmg > 0:
						ev["direct_damage"] = direct_dmg
						ev["hits"] = hits
					log.append(ev)
				if not killed_indices.is_empty():
					var front := [_first_active(teams[0]), _first_active(teams[1])]
					var drum_err := _trigger_death_drums(
						0, enemy_side, killed_indices, teams, front, next, ctx, encounter, budget, uses_lowest_hp
					)
					if not drum_err.is_empty():
						return drum_err
	return ""


static func _apply_opening_timing(teams: Array, ordered_relics: Array, rules: Dictionary, next: Dictionary, log: Array) -> void:
	for entry in ordered_relics:
		var id: String = entry.id
		var side: int = entry.side
		var enemy_side := 1 - side
		var foes: Array = teams[enemy_side]
		match id:
			"SHOP_DUST_TRAP":
				var delay := _relic_param(rules, id, 0, 1000)
				var targets := _active_indices(foes)
				for idx in targets:
					next[foes[idx].id] += delay
				if not targets.is_empty():
					log.append({"relic": id, "side": side, "targets": targets, "delay_ms": delay})
			"CAMP_BOULDER_TOSS":
				var count := _relic_param(rules, id, 0, 3)
				var delay := _relic_param(rules, id, 1, 5000)
				var targets := _front_indices(foes, count)
				for idx in targets:
					next[foes[idx].id] += delay
				if not targets.is_empty():
					log.append({"relic": id, "side": side, "targets": targets, "delay_ms": delay})


static func _apply_opening_special(
	teams: Array,
	ordered_relics: Array,
	rules: Dictionary,
	next: Dictionary,
	ctx: Dictionary,
	encounter: Dictionary,
	budget: int,
	uses_lowest_hp: bool
) -> String:
	# Fixed sequence per §4.2: #25 Twin Mirror -> #26 Fireball -> #27 Banish -> #28 Ash Battery -> #29 Haste Charm.
	var log: Array = encounter.opening_events
	for entry in ordered_relics:
		if not _has_any_living(teams[0]) or not _has_any_living(teams[1]):
			break
		var id: String = entry.id
		var side: int = entry.side
		var enemy_side := 1 - side
		var allies: Array = teams[side]
		var foes: Array = teams[enemy_side]
		match id:
			"RUIN_TWIN_MIRROR":
				var first_idx := _first_active(allies)
				if first_idx < 0:
					continue
				var duration := _relic_param(rules, id, 0, 4000)
				var pct := _relic_param(rules, id, 1, 25)
				var orig: Dictionary = allies[first_idx]
				# Copy post-opening stats INCLUDING War Cry (at t=0), then mark skip_war_cry so it never double-counts.
				var effective_orig_atk := _effective_attack(orig, side, 0, ctx)
				var mirror_hp := maxi(1, _pct_floor(int(orig.max_hp), pct))
				var mirror_atk := _pct_floor(effective_orig_atk, pct)
				var mirror := {
					"id": MIRROR_ID_BASE + side, "type": orig.type,
					"hp": mirror_hp, "initial": mirror_hp, "max_hp": mirror_hp,
					"attack": mirror_atk, "base_attack": mirror_atk,
					"armor": orig.armor, "base_armor": orig.armor,
					"interval": orig.interval, "base_interval": orig.interval,
					"ability": orig.ability, "target_count": orig.target_count, "effect": orig.effect,
					"is_mirror": true, "skip_war_cry": true, "expire_at": duration,
				}
				allies.insert(0, mirror)
				next[mirror.id] = mirror.interval
				log.append({
					"relic": id, "side": side, "type": mirror.type,
					"hp": mirror_hp, "attack": mirror_atk, "armor": mirror.armor, "expire_at": duration,
				})
			"SHOP_FIREBALL_TRAP":
				var target_count := _relic_param(rules, id, 0, 2)
				var pct := _relic_param(rules, id, 1, 25)
				var cap := _relic_param(rules, id, 2, 200)
				var hits: Array = []
				var killed_indices: Array[int] = []
				var remaining_targets := target_count
				for i in foes.size():
					if remaining_targets <= 0:
						break
					if not _is_active(foes[i]):
						continue
					var victim: Dictionary = foes[i]
					var raw := _pct_floor(int(victim.hp), pct)
					var dmg := mini(victim.hp, mini(cap, raw))
					victim.hp -= dmg
					if side == 0:
						encounter.damage += dmg
					if victim.hp == 0:
						killed_indices.append(i)
					hits.append({"target": i, "damage": dmg, "hp": victim.hp, "killed": victim.hp == 0})
					remaining_targets -= 1
				encounter.remaining = _living_hp(teams[1])
				if not hits.is_empty():
					log.append({"relic": id, "side": side, "hits": hits})
				if not killed_indices.is_empty():
					var front := [_first_active(teams[0]), _first_active(teams[1])]
					var drum_err := _trigger_death_drums(
						0, enemy_side, killed_indices, teams, front, next, ctx, encounter, budget, uses_lowest_hp
					)
					if not drum_err.is_empty():
						return drum_err
			"RUIN_BANISH_SEAL":
				var target_idx := _first_active(foes)
				if target_idx < 0:
					continue
				var duration := _relic_param(rules, id, 0, 6000)
				var victim: Dictionary = foes[target_idx]
				victim.banished = true
				victim.banish_until = duration
				# Attack timer pauses during banishment; remaining delay resumes upon return at t = duration.
				next[victim.id] = int(next[victim.id]) + duration
				log.append({"relic": id, "side": side, "target": target_idx, "duration_ms": duration})
			"RUIN_ASH_BATTERY":
				var base_dmg := _relic_param(rules, id, 0, 60)
				var hits: Array = []
				var killed_indices: Array[int] = []
				for i in foes.size():
					if not _is_active(foes[i]):
						continue
					var victim: Dictionary = foes[i]
					var dmg := mini(victim.hp, maxi(0, base_dmg - victim.armor))
					victim.hp -= dmg
					if side == 0:
						encounter.damage += dmg
					if victim.hp == 0:
						killed_indices.append(i)
					hits.append({"target": i, "damage": dmg, "hp": victim.hp, "killed": victim.hp == 0})
				encounter.remaining = _living_hp(teams[1])
				if not hits.is_empty():
					log.append({"relic": id, "side": side, "hits": hits})
				if not killed_indices.is_empty():
					var front := [_first_active(teams[0]), _first_active(teams[1])]
					var drum_err := _trigger_death_drums(
						0, enemy_side, killed_indices, teams, front, next, ctx, encounter, budget, uses_lowest_hp
					)
					if not drum_err.is_empty():
						return drum_err
			"SHOP_HASTE_CHARM":
				var count := _relic_param(rules, id, 0, 2)
				var dmg_pct := _relic_param(rules, id, 1, 100)
				var actors := _rear_indices(allies, count)
				if actors.is_empty():
					continue
				log.append({"relic": id, "side": side, "actors": actors.duplicate(), "damage_pct": dmg_pct})
				var front := [_first_active(teams[0]), _first_active(teams[1])]
				for actor_idx in actors:
					if not _has_any_living(teams[0]) or not _has_any_living(teams[1]):
						break
					if not _is_active(allies[actor_idx]) or front[enemy_side] < 0:
						continue
					var unit: Dictionary = allies[actor_idx]
					var old_interval: int = unit.interval
					var atk_res := _resolve_attack(
						0, side, actor_idx, teams, front, next, ctx, encounter, budget, uses_lowest_hp, dmg_pct, {"haste_charm": true}
					)
					if not atk_res.error.is_empty():
						return atk_res.error
					# Keep existing stun/delay on next[id], while reflecting any Shell Chime interval reduction.
					if unit.interval < old_interval:
						next[unit.id] = maxi(unit.interval, int(next[unit.id]) - (old_interval - unit.interval))
					front[0] = _first_active(teams[0])
					front[1] = _first_active(teams[1])
					if not atk_res.killed_indices.is_empty():
						var drum_err := _trigger_death_drums(
							0, enemy_side, atk_res.killed_indices, teams, front, next, ctx, encounter, budget, uses_lowest_hp
						)
						if not drum_err.is_empty():
							return drum_err
	return ""


static func _effective_attack(unit: Dictionary, side: int, time: int, ctx: Dictionary) -> int:
	var atk: int = unit.attack
	if ctx.war_cry_bonus[side] > 0 and time <= ctx.war_cry_until[side] and not unit.get("skip_war_cry", false):
		atk += int(ctx.war_cry_bonus[side])
	return maxi(0, atk)


static func _targets(source: Dictionary, enemies: Array, front: int) -> Array[int]:
	var targets: Array[int] = []
	if front < 0:
		return targets
	if source.target_count == 1 and source.ability in ["front", "stun"]:
		return [front]
	match source.ability:
		"corrode":
			for i in range(front, enemies.size()):
				if _is_active(enemies[i]) and enemies[i].armor > 0:
					targets.append(i)
					break
		"rightmost":
			for i in range(enemies.size() - 1, front - 1, -1):
				if _is_active(enemies[i]):
					targets.append(i)
					break
		"lowest_hp":
			var best := front
			for i in range(front + 1, enemies.size()):
				if _is_active(enemies[i]) and enemies[i].hp < enemies[best].hp:
					best = i
			targets.append(best)
		"lowest_armor":
			# Scan left to right with stable ties. Only keep the best few indices.
			for i in range(front, enemies.size()):
				if not _is_active(enemies[i]):
					continue
				var slot := targets.size()
				while slot > 0 and enemies[i].armor < enemies[targets[slot - 1]].armor:
					slot -= 1
				if slot < source.target_count:
					targets.insert(slot, i)
					if targets.size() > source.target_count:
						targets.pop_back()
		"priority_armor_le":
			# Pass 1: active enemies with armor <= effect, front-to-back without re-sorting.
			var threshold: int = source.effect
			for i in range(front, enemies.size()):
				if _is_active(enemies[i]) and enemies[i].armor <= threshold:
					targets.append(i)
					if targets.size() == source.target_count:
						break
			# Pass 2: if fewer than target_count, fill remaining slots front-to-back from armor > threshold.
			if targets.size() < source.target_count:
				for i in range(front, enemies.size()):
					if _is_active(enemies[i]) and enemies[i].armor > threshold:
						targets.append(i)
						if targets.size() == source.target_count:
							break
		_:
			for i in range(front, enemies.size()):
				if _is_active(enemies[i]):
					targets.append(i)
					if targets.size() == source.target_count:
						break
	return targets


static func _can_progress(team: Array, side: int, enemies: Array, front: int, next: Dictionary, ctx: Dictionary) -> bool:
	if front < 0:
		return false
	var has_ambush: bool = int(ctx.ambush[side]) > 0
	var has_crit: bool = int(ctx.deep_slash[side]) > 0
	var crit_pct: int = int(ctx.deep_slash_pct[side])
	for unit in team:
		if not _is_active(unit):
			continue
		var atk := _effective_attack(unit, side, int(next[unit.id]), ctx)
		var eff_atk := _pct_floor(atk, crit_pct) if (has_crit and unit.ability != "corrode") else atk
		for target in _targets(unit, enemies, front):
			if unit.ability == "corrode":
				if unit.effect > 0:
					return true
			elif unit.ability == "front_armor_break":
				if (has_ambush and eff_atk > 0) or eff_atk > enemies[target].armor or (unit.effect > 0 and enemies[target].armor > 0):
					return true
			else:
				if (has_ambush and eff_atk > 0) or eff_atk > enemies[target].armor:
					return true
	return false


static func _next_timed_event_time(teams: Array, ctx: Dictionary) -> int:
	var earliest := INF_TIME
	for s in 2:
		earliest = mini(earliest, int(ctx.flesh_next[s]))
		earliest = mini(earliest, int(ctx.miasma_next[s]))
		for unit in teams[s]:
			if unit.hp > 0 and unit.get("is_mirror", false) and unit.has("expire_at"):
				earliest = mini(earliest, int(unit.expire_at))
			if unit.hp > 0 and unit.get("banished", false) and unit.has("banish_until"):
				earliest = mini(earliest, int(unit.banish_until))
	return earliest


static func _process_timed_at(time: int, teams: Array, front: Array, encounter: Dictionary, ctx: Dictionary, budget: int) -> Dictionary:
	# Same-tick priority BEFORE any unit attack at `time`:
	# 1. Twin Mirror expiry (2000ms) — removed without triggering Death Drum.
	# 2. Banish Seal return (6000ms) — restored to original slot with remaining timer.
	# 3. #23 Flesh Surge (1000ms) — active units only.
	# 4. #24 Miasma (2500ms) — active enemies only.
	var recheck := false
	for s in 2:
		for i in teams[s].size():
			var unit: Dictionary = teams[s][i]
			if unit.hp > 0 and unit.get("is_mirror", false) and int(unit.get("expire_at", INF_TIME)) == time:
				unit.hp = 0
				unit.expired = true
				unit.erase("expire_at")
				front[s] = _first_active(teams[s])
				encounter.periodic_events.append({
					"time": time, "relic": "RUIN_TWIN_MIRROR", "side": s, "event": "expire", "index": i,
				})
				recheck = true
	for s in 2:
		for i in teams[s].size():
			var unit: Dictionary = teams[s][i]
			if unit.hp > 0 and unit.get("banished", false) and int(unit.get("banish_until", INF_TIME)) == time:
				unit.banished = false
				unit.erase("banish_until")
				front[s] = _first_active(teams[s])
				encounter.periodic_events.append({
					"time": time, "relic": "RUIN_BANISH_SEAL", "side": s, "event": "return", "index": i,
				})
				recheck = true
	for s in 2:
		if int(ctx.flesh_next[s]) == time:
			ctx.flesh_next[s] = time + int(ctx.flesh_period[s])
			var pct: int = int(ctx.flesh_pct[s])
			var heals: Array = []
			var total_healed := 0
			for i in teams[s].size():
				var unit: Dictionary = teams[s][i]
				if not _is_active(unit):
					continue
				var missing: int = unit.max_hp - unit.hp
				if missing <= 0:
					continue
				var raw_heal := _pct_ceil(int(unit.max_hp), pct)
				var actual := mini(missing, raw_heal)
				if actual > 0:
					unit.hp += actual
					total_healed += actual
					heals.append({"index": i, "amount": actual, "hp": unit.hp})
			if s == 1 and total_healed > 0:
				encounter.remaining = _living_hp(teams[1])
			if encounter.events.size() + encounter.periodic_events.size() >= budget:
				return {"error": Copy.t(Copy.COMBAT_EVENT_LIMIT), "recheck": false}
			encounter.periodic_events.append({
				"time": time, "relic": "CAMP_FLESH_SURGE", "side": s, "heals": heals,
			})
			if total_healed > 0:
				recheck = true
	for s in 2:
		if int(ctx.miasma_next[s]) == time:
			ctx.miasma_next[s] = time + int(ctx.miasma_period[s])
			var delta: int = int(ctx.miasma_delta[s])
			var enemy_side := 1 - s
			var affected: Array = []
			var any_reduced := false
			for i in teams[enemy_side].size():
				var foe: Dictionary = teams[enemy_side][i]
				if not _is_active(foe):
					continue
				var before: int = foe.attack
				foe.attack = maxi(0, before - delta)
				if foe.attack < before:
					any_reduced = true
				affected.append({"index": i, "attack": foe.attack})
			if encounter.events.size() + encounter.periodic_events.size() >= budget:
				return {"error": Copy.t(Copy.COMBAT_EVENT_LIMIT), "recheck": false}
			encounter.periodic_events.append({
				"time": time, "relic": "CAMP_MIASMA", "side": s, "affected": affected,
			})
			if any_reduced:
				recheck = true
	return {"error": "", "recheck": recheck}


static func _resolve_attack(
	time: int,
	side: int,
	actor: int,
	teams: Array,
	front: Array,
	next: Dictionary,
	ctx: Dictionary,
	encounter: Dictionary,
	budget: int,
	uses_lowest_hp: bool,
	damage_pct: int = 100,
	extra_flags: Dictionary = {}
) -> Dictionary:
	var source: Dictionary = teams[side][actor]
	var enemy_side := 1 - side
	var enemies: Array = teams[enemy_side]
	var targets := _targets(source, enemies, front[enemy_side])
	if targets.is_empty():
		return {"error": "", "killed": false, "killed_indices": [], "recheck": false}
	if encounter.events.size() + encounter.periodic_events.size() + targets.size() > budget:
		return {"error": Copy.t(Copy.COMBAT_EVENT_LIMIT), "killed": false, "killed_indices": [], "recheck": false}

	var is_damage_action: bool = source.ability != "corrode"
	var used_ambush := false
	var used_crit := false
	var used_ethereal := false
	var recheck := false

	if is_damage_action:
		if int(ctx.ambush[side]) > 0:
			ctx.ambush[side] = int(ctx.ambush[side]) - 1
			used_ambush = true
			if int(ctx.ambush[side]) == 0:
				recheck = true
		if int(ctx.deep_slash[side]) > 0:
			ctx.deep_slash[side] = int(ctx.deep_slash[side]) - 1
			used_crit = true
			if int(ctx.deep_slash[side]) == 0:
				recheck = true

	if int(ctx.ethereal[enemy_side]) > 0:
		ctx.ethereal[enemy_side] = int(ctx.ethereal[enemy_side]) - 1
		used_ethereal = true
		if int(ctx.ethereal[enemy_side]) == 0:
			recheck = true

	var eff_attack := _effective_attack(source, side, time, ctx)
	if used_crit:
		eff_attack = _pct_floor(eff_attack, int(ctx.deep_slash_pct[side]))

	var killed := false
	var killed_indices: Array[int] = []
	for target in targets:
		var victim: Dictionary = enemies[target]
		var damage := 0
		if source.ability != "corrode" and not used_ethereal:
			var raw_dmg := eff_attack if used_ambush else maxi(0, eff_attack - victim.armor)
			if damage_pct != 100:
				raw_dmg = _pct_floor(raw_dmg, damage_pct)
			damage = clampi(raw_dmg, 0, victim.hp)
		victim.hp -= damage
		encounter.duration = maxi(encounter.duration, time)
		if side == 0:
			encounter.damage += damage
		encounter.remaining = _living_hp(teams[1])
		var event := {
			"time": time, "side": side, "actor": actor, "target": target,
			"damage": damage, "hp": victim.hp, "killed": victim.hp == 0,
		}
		for k in extra_flags:
			event[k] = extra_flags[k]
		if used_ambush:
			event.ambush = true
		if used_crit:
			event.crit = true
		if used_ethereal:
			event.ethereal_blocked = true
		if source.ability == "corrode" and source.effect > 0:
			var erosion := mini(victim.armor, source.effect)
			victim.armor -= erosion
			event.armor_lost = erosion
		elif source.ability == "front_armor_break" and source.effect > 0 and victim.hp > 0:
			var break_amt := mini(victim.armor, source.effect)
			if break_amt > 0:
				victim.armor -= break_amt
				event.armor_lost = break_amt
		elif source.ability == "stun" and source.effect > 0 and victim.hp > 0:
			var before_next: int = int(next[victim.id])
			next[victim.id] = before_next + source.effect
			event.delay_ms = source.effect
			if ctx.war_cry_bonus[enemy_side] > 0 and before_next <= ctx.war_cry_until[enemy_side] and int(next[victim.id]) > ctx.war_cry_until[enemy_side]:
				recheck = true
		if victim.hp == 0:
			killed = true
			killed_indices.append(target)
		# HP changes can switch a lowest-HP attack even without a kill.
		recheck = recheck or victim.hp == 0 or (uses_lowest_hp and damage > 0) or event.has("armor_lost")
		encounter.events.append(event)

	# #22 Shell Chime: shorten this actor's interval after the action resolves (applies to next attack).
	if int(ctx.shell_chime_step[side]) > 0:
		source.interval = maxi(int(ctx.shell_chime_min[side]), source.interval - int(ctx.shell_chime_step[side]))

	return {"error": "", "killed": killed, "killed_indices": killed_indices, "recheck": recheck}


static func _trigger_death_drums(
	time: int,
	dead_side: int,
	killed_indices: Array,
	teams: Array,
	front: Array,
	next: Dictionary,
	ctx: Dictionary,
	encounter: Dictionary,
	budget: int,
	uses_lowest_hp: bool
) -> String:
	var drum_pct: int = int(ctx.death_drum_pct[dead_side])
	if drum_pct <= 0 or killed_indices.is_empty():
		return ""
	# Multiple units killed by the same attack resolve left-to-right; mirrors never trigger.
	var sorted_dead: Array = killed_indices.duplicate()
	sorted_dead.sort()
	var enemy_side := 1 - dead_side
	for idx_v in sorted_dead:
		var idx := int(idx_v)
		if not _has_any_living(teams[enemy_side]):
			break
		var fallen: Dictionary = teams[dead_side][idx]
		if fallen.get("is_mirror", false):
			continue
		front[enemy_side] = _first_active(teams[enemy_side])
		if front[enemy_side] < 0:
			continue
		var res := _resolve_attack(
			time, dead_side, idx, teams, front, next, ctx, encounter, budget, uses_lowest_hp, drum_pct, {"death_drum": true}
		)
		if not res.error.is_empty():
			return res.error
		if res.killed:
			front[enemy_side] = _first_active(teams[enemy_side])
			if not res.killed_indices.is_empty():
				var chain_err := _trigger_death_drums(
					time, enemy_side, res.killed_indices, teams, front, next, ctx, encounter, budget, uses_lowest_hp
				)
				if not chain_err.is_empty():
					return chain_err
	return ""


static func _fight(encounter: Dictionary, budget: int, rules: Dictionary, player_relics: Array, enemy_relics: Array) -> String:
	var teams := [encounter.monsters, encounter.heroes]
	var next := {}
	var uses_lowest_hp := false
	for team in teams:
		for unit in team:
			if unit.interval <= 0 or unit.max_hp <= 0 or unit.target_count <= 0:
				return Copy.t(Copy.COMBAT_STATS_INVALID)
			next[unit.id] = unit.interval
			uses_lowest_hp = uses_lowest_hp or unit.ability == "lowest_hp"

	var ctx := _init_ctx()
	var ordered_relics := _merged_relics(player_relics, enemy_relics, rules)
	_register_runtime_relics(ordered_relics, rules, ctx)
	var static_err := _apply_opening_static(teams, ordered_relics, rules, next, ctx, encounter, budget, uses_lowest_hp)
	if not static_err.is_empty():
		return static_err
	encounter.remaining = _living_hp(teams[1])
	if _has_any_living(teams[0]) and _has_any_living(teams[1]):
		_apply_opening_timing(teams, ordered_relics, rules, next, encounter.opening_events)
		var special_err := _apply_opening_special(teams, ordered_relics, rules, next, ctx, encounter, budget, uses_lowest_hp)
		if not special_err.is_empty():
			return special_err

	var front := [_first_active(teams[0]), _first_active(teams[1])]
	var check_progress := true
	while _has_any_living(teams[0]) and _has_any_living(teams[1]):
		if check_progress:
			var has_banished := _has_banished(teams)
			var progress := has_banished \
				or _can_progress(teams[0], 0, teams[1], front[1], next, ctx) \
				or _can_progress(teams[1], 1, teams[0], front[0], next, ctx)
			if not progress:
				return Copy.t(Copy.COMBAT_STALEMATE)
			check_progress = false
		if encounter.events.size() + encounter.periodic_events.size() >= budget:
			return Copy.t(Copy.COMBAT_EVENT_LIMIT)
		# Find earliest scheduled active unit action.
		var side := -1
		var actor := -1
		var time := INF_TIME
		for s in 2:
			for i in teams[s].size():
				var candidate: Dictionary = teams[s][i]
				if _is_active(candidate) and next[candidate.id] < time:
					time = next[candidate.id]
					side = s
					actor = i
		# Timed events (Mirror expiry, Banish return, Flesh Surge, Miasma) resolve strictly BEFORE attacks at `time`.
		var timed_time := _next_timed_event_time(teams, ctx)
		if timed_time <= time:
			var t_res := _process_timed_at(timed_time, teams, front, encounter, ctx, budget)
			if not t_res.error.is_empty():
				return t_res.error
			check_progress = check_progress or t_res.recheck
			continue
		if side < 0:
			return Copy.t(Copy.COMBAT_STALEMATE)

		var source: Dictionary = teams[side][actor]
		var prev_time := time
		var atk_res := _resolve_attack(time, side, actor, teams, front, next, ctx, encounter, budget, uses_lowest_hp)
		if not atk_res.error.is_empty():
			return atk_res.error
		# Schedule next action AFTER Shell Chime may have reduced source.interval.
		next[source.id] = time + source.interval
		check_progress = check_progress or atk_res.recheck
		if ctx.war_cry_bonus[side] > 0 and prev_time <= ctx.war_cry_until[side] and next[source.id] > ctx.war_cry_until[side]:
			check_progress = true
		if atk_res.killed:
			var enemy_side := 1 - side
			front[enemy_side] = _first_active(teams[enemy_side])
			var drum_err := _trigger_death_drums(
				time, enemy_side, atk_res.killed_indices, teams, front, next, ctx, encounter, budget, uses_lowest_hp
			)
			if not drum_err.is_empty():
				return drum_err
			front[0] = _first_active(teams[0])
			front[1] = _first_active(teams[1])
	encounter.won = not _has_any_living(teams[1])
	return ""
