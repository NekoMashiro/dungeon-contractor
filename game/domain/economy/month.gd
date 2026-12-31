extends RefCounted
const Copy = preload("res://copy.gd")

const Layout = preload("res://domain/world/layout.gd")
const Mining = preload("res://domain/world/mining.gd")


static func format_mine_notices(notices: Array) -> String:
	var depleted := 0
	var depleted_unused := 0
	var short := 0
	var short_unused := 0
	for notice in notices:
		var unused := int(notice.get("unused", 0))
		if bool(notice.get("depleted_now", false)):
			depleted += 1
			depleted_unused += unused
		elif unused > 0:
			short += 1
			short_unused += unused
	var parts: Array[String] = []
	if depleted == 1:
		parts.append(Copy.t(Copy.MINE_DEPLETED_UNUSED) % depleted_unused if depleted_unused > 0 else Copy.t(Copy.MINE_DEPLETED))
	elif depleted > 1:
		parts.append(Copy.t(Copy.MINES_DEPLETED_UNUSED) % [depleted, depleted_unused] if depleted_unused > 0 else Copy.t(Copy.MINES_DEPLETED) % depleted)
	if short == 1:
		parts.append(Copy.t(Copy.MINE_ORE_SHORT) % short_unused)
	elif short > 1:
		parts.append(Copy.t(Copy.MINES_ORE_SHORT) % [short, short_unused])
	return " ".join(parts)


static func is_v003(state: Dictionary, rules: Dictionary) -> bool:
	return str(rules.get("version", "")).begins_with("0.0.3") or state.has("ore")


static func is_unit_available(unit: Dictionary, year: int, month: int) -> bool:
	if not unit.has("recover_until"):
		return true
	var r: Variant = unit.recover_until
	if r is Vector2i:
		return year > r.x or (year == r.x and month >= r.y)
	return true


static func is_unit_working(unit: Dictionary, year: int, month: int) -> bool:
	if not is_unit_available(unit, year, month):
		return false
	if unit.has("labor_from"):
		var lf: Variant = unit.labor_from
		if lf is Vector2i:
			return year > lf.x or (year == lf.x and month >= lf.y)
	return true


static func apply_extractions(state: Dictionary, report: Dictionary) -> void:
	var ore: Dictionary = state.get("ore", {})
	var mine_reports: Dictionary = report.get("mine_reports", {})
	for bid in mine_reports:
		Mining.apply_deductions(ore, mine_reports[bid].get("deductions", {}))


# Runs against completed facilities only. The session commits completions afterwards.
static func resolve(state: Dictionary, rules: Dictionary) -> Dictionary:
	if is_v003(state, rules):
		return _resolve_v003(state, rules)
	return _resolve_legacy(state, rules)


static func _relic_param(rules: Dictionary, id: String, index: int, fallback: int) -> int:
	var params: Array = rules.get("relics", {}).get(id, {}).get("params", [])
	return int(params[index]) if index < params.size() else fallback


static func _resolve_v003(state: Dictionary, rules: Dictionary) -> Dictionary:
	var year := int(state.get("year", 1))
	var month := int(state.get("month", 1))
	var relics: Array = state.get("relics", [])
	var labor := 0
	var population := 0
	var units: Array = state.get("units", [])
	if not units.is_empty():
		for unit in units:
			var def: Dictionary = rules.monsters[unit.type]
			population += int(def.population)
			if is_unit_working(unit, year, month):
				labor += int(def.labor)
	else:
		for type in state.get("roster", {}):
			var def: Dictionary = rules.monsters[type]
			var count := int(state.roster[type])
			population += int(def.population) * count
			labor += int(def.labor) * count

	var temp_labor := 0
	if relics.has("GIFT_TEMP_LABOR"):
		var max_year := _relic_param(rules, "GIFT_TEMP_LABOR", 1, 1)
		if year <= max_year:
			temp_labor = _relic_param(rules, "GIFT_TEMP_LABOR", 0, 2)
			labor += temp_labor

	var base_yield := int(rules.get("buildings", {}).get("MINE", {}).get("yield_per_work", 3))
	var yield_per := Mining.yield_per_labor(state, rules)
	var pickaxe_bonus := maxi(0, yield_per - base_yield)

	var ore: Dictionary = state.get("ore", {})
	var remaining := labor
	var income := 0
	var assigned := {}
	var mine_reports := {}
	var mine_notices: Array = []

	# Completed buildings receive labor in completion order (tie-broken by original order ID).
	# Never mutates building.labor_target on shortfall, ore cap, or depletion!
	for building in state.buildings:
		var definition: Dictionary = rules.buildings.get(building.type, {})
		if building.type != "MINE":
			assigned[building.id] = 0
			continue
		var max_labor := int(definition.get("labor", 3))
		var rem_ore := Mining.covered_remaining(ore, building.cells)
		var eff_max := Mining.effective_max_labor(state, rules, building.cells)
		var raw_target := clampi(int(building.get("labor_target", 0)), 0, max_labor)
		var eff_target := mini(raw_target, eff_max)
		var actual := 0
		var extraction: Dictionary
		if rem_ore <= 0:
			extraction = Mining.preview_extraction(ore, building.cells, 0)
		else:
			actual = mini(remaining, eff_target)
			remaining -= actual
			extraction = Mining.preview_extraction(ore, building.cells, actual * yield_per)
			income += int(extraction.extracted)
		var depleted_now := rem_ore > 0 and actual > 0 and bool(extraction.depleted)
		var ore_short := rem_ore > 0 and raw_target > 0 and eff_max < raw_target
		var unused := maxi(0, raw_target - eff_target) if ore_short or depleted_now else 0
		assigned[building.id] = actual
		mine_reports[building.id] = {
			"max_labor": eff_max,
			"target": eff_target,
			"actual": actual,
			"income": int(extraction.extracted),
			"deductions": extraction.deductions,
			"remaining_before": int(extraction.remaining_before),
			"remaining_after": int(extraction.remaining_after),
			"depleted": bool(extraction.depleted),
			"depleted_now": depleted_now,
			"unused": unused,
		}
		if depleted_now or (ore_short and unused > 0):
			mine_notices.append({
				"building_id": int(building.id),
				"income": int(extraction.extracted),
				"actual": actual,
				"target": eff_target,
				"labor_target": raw_target,
				"unused": unused,
				"depleted_now": depleted_now,
				"ore_short": ore_short,
			})

	var production := labor - remaining
	# v0.0.3 removes core fixed income, monster upkeep, and the 1-point lord fallback labor.
	var available := remaining
	var completed: Array = []
	var granted: Array = []
	var pending: Array = []
	for order in state.orders:
		assigned[order.id] = 0
		if not order.get("paused", false):
			pending.append(order)

	var roads := {}
	var free := {}
	var needs_roads := false
	for order in pending:
		if order.type == "DIG" or order.type == "RUIN":
			needs_roads = true
			break
	if needs_roads:
		free = Layout.free_cells(state.dug, state.buildings, state.orders)
		roads = Layout.roads(state.dug, state.buildings, state.orders)

	while remaining > 0 and not pending.is_empty():
		var index := 0
		while index < pending.size():
			var candidate: Dictionary = pending[index]
			if candidate.type == "DIG":
				if Layout.adjacent(candidate.cells[0], roads):
					break
			elif candidate.type == "RUIN":
				var ruin_reachable: bool = candidate.cells.is_empty()
				for rcell: Vector2i in candidate.cells:
					if Layout.adjacent(rcell, roads):
						ruin_reachable = true
						break
				if ruin_reachable:
					break
			else:
				break
			index += 1
		if index == pending.size():
			break
		var order: Dictionary = pending.pop_at(index)
		var need := int(order.work) - int(order.progress)
		var cap := int(order.get("monthly_cap", 0))
		var allowed := mini(need, cap) if cap > 0 else need
		var work := mini(remaining, allowed)
		assigned[order.id] = work
		remaining -= work
		if int(order.progress) + work >= int(order.work):
			completed.append(order.id)
			if order.type == "DIG":
				Layout.expand_roads(order.cells[0], roads, free)
			elif order.type == "RUIN" and needs_roads:
				for rcell: Vector2i in order.cells:
					Layout.expand_roads(rcell, roads, free)
			elif order.type == "BLUEPRINT":
				var bp_def: Dictionary = rules.get("blueprints", {}).get(str(order.get("bp_id", "")), {})
				for g in bp_def.get("grants", []):
					for _gi in int(g.count):
						granted.append(str(g.type))

	var waiting: Array = []
	for order in pending:
		if order.type == "DIG" and not Layout.adjacent(order.cells[0], roads):
			waiting.append(order.id)
		elif order.type == "RUIN" and not order.cells.is_empty():
			var ruin_reachable := false
			for rcell: Vector2i in order.cells:
				if Layout.adjacent(rcell, roads):
					ruin_reachable = true
					break
			if not ruin_reachable:
				waiting.append(order.id)

	return {
		"year": year, "month": month, "income": income, "upkeep": 0,
		"net": income, "balance": int(state.gold) + income,
		"lord": 0, "lord_hint": "", "blocked": waiting.front() if not waiting.is_empty() else -1,
		"waiting_for_access": waiting,
		"production": production, "available": available, "spent": available - remaining,
		"completed": completed, "granted": granted, "assigned": assigned,
		"mine_reports": mine_reports, "mine_notices": mine_notices,
		"population": population, "capacity": 0, "labor": labor,
		"temp_labor": temp_labor, "pickaxe_bonus": pickaxe_bonus,
		"recruit": 0, "recruited": [],
	}


static func _resolve_legacy(state: Dictionary, rules: Dictionary) -> Dictionary:
	var labor := 0
	var population := 0
	var upkeep := 0
	for type in state.roster:
		var unit: Dictionary = rules.monsters[type]
		var count: int = state.roster[type]
		population += int(unit.population) * count
		labor += int(unit.labor) * count
		upkeep += int(unit.maintenance) * count

	var capacity := 0
	var recruit := 0
	var remaining := labor
	var income := 0
	var assigned := {}
	# The session appends buildings by month of completion, then by original ID.
	for building in state.buildings:
		var definition: Dictionary = rules.buildings[building.type]
		capacity += int(definition.capacity)
		recruit += int(definition.recruit)
		var work := mini(remaining, int(definition.labor))
		assigned[building.id] = work
		remaining -= work
		income += int(definition.income) + work * int(definition.yield_per_work)

	var production := labor - remaining
	var lord := 1 if remaining == 0 else 0
	remaining += lord
	var available := remaining
	var completed: Array = []
	var pending: Array = state.orders.duplicate()
	var roads := {}
	var free := {}
	var has_excavation := false
	for order in pending:
		assigned[order.id] = 0
		has_excavation = has_excavation or order.type == "DIG"
	if has_excavation:
		free = Layout.free_cells(state.dug, state.buildings, state.orders)
		roads = Layout.roads(state.dug, state.buildings, state.orders)
	# Follow the player's priority among jobs that can start. A breakthrough
	# can make an earlier skipped job eligible again within this same month.
	while remaining > 0 and not pending.is_empty():
		var index := 0
		while index < pending.size():
			var candidate: Dictionary = pending[index]
			if candidate.type != "DIG" or Layout.adjacent(candidate.cells[0], roads):
				break
			index += 1
		if index == pending.size():
			break
		var order: Dictionary = pending.pop_at(index)
		var work := mini(remaining, order.work - order.progress)
		assigned[order.id] = work
		remaining -= work
		if order.progress + work == order.work:
			completed.append(order.id)
			if order.type == "DIG":
				Layout.expand_roads(order.cells[0], roads, free)
	var waiting: Array = []
	for order in pending:
		if order.type == "DIG" and not Layout.adjacent(order.cells[0], roads):
			waiting.append(order.id)

	var lord_hint := ""
	if lord > 0 and remaining == 0 and not state.lord_used:
		lord_hint = Copy.t(Copy.MONTH_LORD_ALL_MINING)
		if labor == 0:
			lord_hint = Copy.t(Copy.MONTH_LORD_HELPING)

	# Recruiting uses station capacity, independently of mining and construction labor.
	var recruit_left := recruit
	var recruited: Array = []
	for order in state.recruits:
		var progress := mini(recruit_left, order.work - order.progress)
		assigned[order.id] = progress
		recruit_left -= progress
		if order.progress + progress == order.work:
			recruited.append(order.id)

	return {
		"year": state.year, "month": state.month, "income": income, "upkeep": upkeep,
		"net": income - upkeep, "balance": state.gold + income - upkeep,
		"lord": lord, "lord_hint": lord_hint, "blocked": waiting.front() if not waiting.is_empty() else -1,
		"waiting_for_access": waiting,
		"production": production, "available": available, "spent": available - remaining,
		"completed": completed, "assigned": assigned, "mine_notices": [], "population": population,
		"capacity": capacity, "labor": labor, "recruit": recruit, "recruited": recruited
	}
