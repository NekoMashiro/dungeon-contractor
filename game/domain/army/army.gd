extends RefCounted


# Unit IDs survive squad changes. There is no dismissal in v0.0.1.
static func add_unit(state: Dictionary, type: String) -> void:
	state.units.append({"id": state.units.size() + 1, "type": type})
	state.roster[type] = state.roster.get(type, 0) + 1


static func validate_formation(squads: Variant, units: Array, rules: Dictionary) -> String:
	if not squads is Array:
		return "编队格式无效"
	var used := {}
	var cap := int(rules.globals.SQUAD_CAP)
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
