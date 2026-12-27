extends RefCounted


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


static func validate_formation(squads: Variant, units: Array, rules: Dictionary, year: int = 1, extra_cap: int = 0) -> String:
	if not squads is Array:
		return "编队格式无效"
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
			return "小队格式无效"
		var points := 0
		for id in squad:
			if not id is int or not by_id.has(id):
				return "单位不存在"
			if used.has(id):
				return "同一单位不能重复出战"
			used[id] = true
			var stats: Dictionary = rules.monsters[by_id[id].type]
			points += int(stats.population if metric == "population" else stats.command)
			if points > cap:
				if metric == "population":
					return "单队人口容量不能超过 %d" % cap
				return "单队指挥点不能超过 %d" % cap
		if not squad.is_empty():
			deployed += 1
			if deployed > int(limits.squads):
				if int(limits.squads) == 1:
					return "本年只能派出 1 支出战小队"
				return "出战小队不能超过 %d 支" % int(limits.squads)
	return ""


static func validate_recruit(state: Dictionary, rules: Dictionary, cmd: Dictionary, forecast: Dictionary) -> String:
	if not cmd.get("type") is String or not rules.monsters.has(cmd.type):
		return "怪物类型无效"
	if not cmd.get("count") is int or cmd.count <= 0:
		return "招募数量应为正整数"
	var stats: Dictionary = rules.monsters[cmd.type]
	var free: int = int(forecast.capacity) - int(forecast.population) - int(state.reserved)
	if cmd.count > free or cmd.count * int(stats.population) > free:
		return "人口容量不足，请先扩建巢穴"
	if cmd.count * int(stats.cost) > maxi(0, int(state.gold)):
		return "可用金币不足"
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
