extends RefCounted
const Copy = preload("res://copy.gd")


# Unit IDs are strictly monotonic and never reused after barracks demolition.
static func add_unit(state: Dictionary, type: String) -> int:
	var next_id := int(state.get("next_unit_id", 0))
	if next_id <= 0:
		next_id = 1
		for u in state.get("units", []):
			next_id = maxi(next_id, int(u.id) + 1)
	state.next_unit_id = next_id + 1
	state.units.append({"id": next_id, "type": type})
	state.roster[type] = state.roster.get(type, 0) + 1
	return next_id


static func remove_units(state: Dictionary, unit_ids: Array) -> Array:
	var targets := {}
	for raw_id in unit_ids:
		targets[int(raw_id)] = true
	if targets.is_empty():
		return []
	var kept: Array = []
	var removed: Array = []
	for u in state.get("units", []):
		var uid := int(u.id)
		if targets.has(uid):
			removed.append(uid)
			var mtype := str(u.type)
			var rem := int(state.roster.get(mtype, 0)) - 1
			if rem > 0:
				state.roster[mtype] = rem
			else:
				state.roster.erase(mtype)
		else:
			kept.append(u)
	state.units = kept
	if not removed.is_empty() and state.has("squads"):
		var removed_set := {}
		for uid in removed:
			removed_set[uid] = true
		for i in state.squads.size():
			var filtered: Array = []
			for uid in state.squads[i]:
				if not removed_set.has(int(uid)):
					filtered.append(uid)
			state.squads[i] = filtered
	return removed


static func deploy_cap_bonus(relics: Array, rules: Dictionary) -> int:
	if not relics.has("SHOP_TACTICS"):
		return 0
	var def: Dictionary = rules.get("relics", {}).get("SHOP_TACTICS", {})
	var params: Array = def.get("params", [1])
	return int(params[0]) if not params.is_empty() else 1


static func deploy_limit(rules: Dictionary, year: int, extra_cap: int = 0) -> Dictionary:
	if rules.has("deploy") and rules.deploy.has(str(year)):
		var row: Dictionary = rules.deploy[str(year)]
		if row.has("population"):
			var cap := int(row.population) + extra_cap
			return {"squads": int(row.squads), "population": cap, "command": cap, "metric": "population"}
		var cmd := int(row.command) + extra_cap
		return {"squads": int(row.squads), "command": cmd, "metric": "command"}
	var legacy := int(rules.globals.SQUAD_CAP) + extra_cap
	return {"squads": 1_000_000, "command": legacy, "metric": "command"}


static func nonempty_count(squads: Array) -> int:
	var count := 0
	for squad in squads:
		if squad is Array and not squad.is_empty():
			count += 1
	return count


static func add_months(year: int, month: int, delta: int) -> Vector2i:
	var total := (year - 1) * 12 + (month - 1) + delta
	return Vector2i(total / 12 + 1, (total % 12) + 1)


static func is_unit_available(unit: Dictionary, year: int, month: int) -> bool:
	if not unit.has("recover_until"):
		return true
	var r: Variant = unit.recover_until
	if r is Vector2i:
		return year > r.x or (year == r.x and month >= r.y)
	return true


static func fought_this_month(unit: Dictionary, year: int, month: int) -> bool:
	var lf: Variant = unit.get("last_fought", Vector2i(-1, -1))
	return lf is Vector2i and lf.x == year and lf.y == month


static func can_unit_fight(unit: Dictionary, year: int, month: int) -> bool:
	return is_unit_available(unit, year, month) and not fought_this_month(unit, year, month)


static func deployed_unit_ids(squads: Array) -> Array:
	var ids: Array = []
	for squad in squads:
		if squad is Array:
			for id in squad:
				ids.append(int(id))
	return ids


static func apply_post_battle_recovery(state: Dictionary, rules: Dictionary,
		unit_ids: Array, is_year_end: bool) -> Dictionary:
	var year := int(state.get("year", 1))
	var month := int(state.get("month", 1))
	var out := {"waived": false, "recover_until": Vector2i.ZERO, "affected_ids": unit_ids.duplicate()}
	if unit_ids.is_empty():
		return out
	var target_set := {}
	for raw_id in unit_ids:
		target_set[int(raw_id)] = true

	var flags: Dictionary = state.get("relic_flags", {})
	var has_sanatorium: bool = state.get("relics", []).has("GIFT_SANATORIUM") and not bool(flags.get("sanatorium_used", false))
	var recovery_months := int(rules.get("globals", {}).get("RECOVERY_MONTHS", 2))

	if has_sanatorium:
		if not state.has("relic_flags"):
			state.relic_flags = {}
		state.relic_flags.sanatorium_used = true
		out.waived = true
		for u in state.get("units", []):
			if target_set.has(int(u.id)):
				u.last_fought = Vector2i(year, month)
		return out

	var until := Vector2i(year + 1, 1 + recovery_months) if is_year_end else add_months(year, month, recovery_months)
	out.recover_until = until
	for u in state.get("units", []):
		if target_set.has(int(u.id)):
			u.recover_until = until
			u.last_fought = Vector2i(year, month)

	# Strip recovering units from formation drafts so they appear greyed-out in the pool.
	if state.has("squads"):
		var cleaned: Array = []
		for squad in state.squads:
			if not squad is Array:
				continue
			var kept: Array = []
			for id in squad:
				if not target_set.has(int(id)):
					kept.append(id)
			if not kept.is_empty():
				cleaned.append(kept)
		state.squads = cleaned
	return out


static func validate_formation(squads: Variant, units: Array, rules: Dictionary,
		year: int = 1, extra_cap: int = 0, month: int = 0, check_same_month: bool = false) -> String:
	if not squads is Array:
		return Copy.t(Copy.ARMY_FORMATION_INVALID)
	var by_id := {}
	for u in units:
		by_id[int(u.id)] = u
	var used := {}
	var limits := deploy_limit(rules, year, extra_cap)
	var metric: String = limits.metric
	var cap: int = limits.population if metric == "population" else limits.command
	var deployed := 0
	for squad in squads:
		if not squad is Array:
			return Copy.t(Copy.ARMY_SQUAD_INVALID)
		var points := 0
		for id in squad:
			if not id is int or not by_id.has(id):
				return Copy.t(Copy.UNIT_MISSING)
			if used.has(id):
				return Copy.t(Copy.ARMY_UNIT_DUPLICATE)
			var u: Dictionary = by_id[id]
			if month > 0:
				if not is_unit_available(u, year, month):
					var until: Vector2i = u.recover_until
					return Copy.t(Copy.ARMY_UNIT_RECOVERING) % [id, until.x, until.y]
				if check_same_month and fought_this_month(u, year, month):
					return Copy.t(Copy.ARMY_UNIT_ALREADY_FOUGHT) % id
			used[id] = true
			var stats: Dictionary = rules.monsters[u.type]
			points += int(stats.population if metric == "population" else stats.command)
			if points > cap:
				if metric == "population":
					return Copy.t(Copy.ARMY_SQUAD_POP_CAP) % cap
				return Copy.t(Copy.ARMY_SQUAD_COMMAND_CAP) % cap
		if not squad.is_empty():
			deployed += 1
			if deployed > int(limits.squads):
				if int(limits.squads) == 1:
					return Copy.t(Copy.ARMY_ONE_SQUAD_THIS_YEAR)
				return Copy.t(Copy.ARMY_SQUAD_COUNT_CAP) % int(limits.squads)
	return ""


static func validate_recruit(state: Dictionary, rules: Dictionary, cmd: Dictionary, forecast: Dictionary) -> String:
	if not cmd.get("type") is String or not rules.monsters.has(cmd.type):
		return Copy.t(Copy.SESSION_MONSTER_TYPE_INVALID)
	if not cmd.get("count") is int or cmd.count <= 0:
		return Copy.t(Copy.ARMY_RECRUIT_COUNT_INVALID)
	var stats: Dictionary = rules.monsters[cmd.type]
	var free: int = int(forecast.capacity) - int(forecast.population) - int(state.reserved)
	if cmd.count > free or cmd.count * int(stats.population) > free:
		return Copy.t(Copy.ARMY_POP_CAP_SHORT)
	if cmd.count * int(stats.cost) > maxi(0, int(state.gold)):
		return Copy.t(Copy.GOLD_NOT_ENOUGH)
	return ""


static func advance(state: Dictionary, report: Dictionary, rules: Dictionary) -> void:
	var pending: Array = []
	for order in state.recruits:
		order.progress += report.assigned[order.id]
		if order.progress < order.work:
			pending.append(order)
		else:
			state.reserved -= int(rules.monsters[order.type].population)
			add_unit(state, order.type)
	state.recruits = pending
