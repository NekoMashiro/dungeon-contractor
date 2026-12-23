extends RefCounted


# Unit IDs survive squad changes. There is no dismissal in v0.0.1.
static func add_unit(state: Dictionary, type: String) -> void:
	state.units.append({"id": state.units.size() + 1, "type": type})
	state.roster[type] = state.roster.get(type, 0) + 1


static func deploy_limit(rules: Dictionary, year: int) -> Dictionary:
	if rules.has("deploy") and rules.deploy.has(str(year)):
		var row: Dictionary = rules.deploy[str(year)]
		return {"squads": int(row.squads), "command": int(row.command)}
	return {"squads": 1_000_000, "command": int(rules.globals.SQUAD_CAP)}


static func nonempty_count(squads: Array) -> int:
	var count := 0
	for squad in squads:
		if squad is Array and not squad.is_empty():
			count += 1
	return count


static func validate_formation(squads: Variant, units: Array, rules: Dictionary, year: int = 1) -> String:
	if not squads is Array:
		return "编队格式无效"
	var used := {}
	var limits := deploy_limit(rules, year)
	var cap: int = limits.command
	var deployed := 0
	for squad in squads:
		if not squad is Array:
			return "小队格式无效"
		var points := 0
		for id in squad:
			if not id is int or id < 1 or id > units.size():
				return "单位不存在"
			if used.has(id):
				return "同一单位不能重复出战"
			used[id] = true
			points += int(rules.monsters[units[id - 1].type].command)
			if points > cap:
				return "单队指挥点不能超过 %d" % cap
		if not squad.is_empty():
			deployed += 1
			if deployed > int(limits.squads):
				if int(limits.squads) == 1:
					return "本年只能派出 1 支出战小队"
				return "出战小队不能超过 %d 支" % int(limits.squads)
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
