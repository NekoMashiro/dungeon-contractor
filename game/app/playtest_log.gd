extends RefCounted

var _log: Dictionary
var _operations: Array = []
var _preparation: Array = []
var _ledger_offset := 0
var _opening_gold: int


func _init(seed_value: int, rules_version: String, rules_digest: String, opening_gold: int,
		game_id: String) -> void:
	_log = {"game_id": game_id, "seed": seed_value, "rules_version": rules_version,
		"rules_digest": rules_digest, "gift_picked": "", "relics": [], "months": [],
		"defenses": [], "camp_battles": [], "final": {}, "debug_jumps": []}
	_opening_gold = opening_gold


func snapshot() -> Dictionary:
	return _log.duplicate(true)


func pending_operations() -> Array:
	return _operations.duplicate(true)


func pending_preparation() -> Array:
	return _preparation.duplicate(true)


func pending_ledger(ledger: Array) -> Array:
	return ledger.slice(_ledger_offset).duplicate(true)


func has_records() -> bool:
	return not (_log.months.is_empty() and _log.defenses.is_empty() and _log.camp_battles.is_empty()
		and _log.debug_jumps.is_empty() and _operations.is_empty() and _preparation.is_empty())


func sync_meta(state: Dictionary) -> void:
	_log.gift_picked = str(state.get("gift_picked", ""))
	_log.relics = state.get("relics", []).duplicate()


func camp_battle(state: Dictionary, site_id: String, camp_id: String, relic_id: String, outcome: Dictionary) -> void:
	sync_meta(state)
	_log.camp_battles.append({
		"year": int(state.get("year", 1)),
		"month": int(state.get("month", 1)),
		"site_id": site_id,
		"camp_id": camp_id,
		"relic_id": relic_id,
		"won": bool(outcome.get("won", false)),
		"remaining": int(outcome.get("remaining", 0)),
	})


func operation(cmd: Dictionary, phase: String, first_id: int, next_id: int,
		cells: Array) -> void:
	var params := cmd.duplicate()
	params.erase("revision")
	params.erase("op")
	var entry := {"op": cmd.op, "params": _json_value(params),
		"created_ids": range(first_id, next_id)}
	if not cells.is_empty():
		entry.cells = _json_value(cells)
	if phase == "prepare":
		_preparation.append(entry)
	else:
		_operations.append(entry)


func jump(state: Dictionary, cmd: Dictionary) -> void:
	# The debug date command skips time without running any of the skipped settlements.
	_log.debug_jumps.append({"year": state.year, "month": state.month,
		"to_year": cmd.year, "to_month": cmd.month, "operations": _operations,
		"preparation_operations": _preparation,
		"entries": state.ledger.slice(_ledger_offset)})
	_operations = []
	_preparation = []
	_ledger_offset = state.ledger.size()
	_opening_gold = state.gold
	_log.final = {}


func settle(state: Dictionary, rules: Dictionary, report: Dictionary) -> void:
	var entries: Array = state.ledger.slice(_ledger_offset)
	var spending := 0
	var refunds := 0
	var grants := 0
	for entry in entries:
		if entry.amount < 0:
			spending -= entry.amount
		elif entry.kind in ["cancel", "cancel_recruit", "demolish"]:
			refunds += entry.amount
		elif entry.kind in ["gift_loan", "debug_gold"]:
			grants += entry.amount
	var population: int = report.population
	var capacity: int = report.capacity
	var reserved: int = state.reserved
	var construction := []
	for order in state.orders:
		var progress := _progress(order, report.assigned[order.id])
		progress.cells = _json_value(order.cells)
		progress.shape = order.shape
		construction.append(progress)
		if order.type != "DIG" and progress.completed:
			capacity += int(rules.buildings.get(order.type, {}).get("capacity", 0))
	var recruitment := []
	var unit_id: int = state.units.size()
	for order in state.recruits:
		var progress := _progress(order, report.assigned[order.id])
		if progress.completed:
			unit_id += 1
			progress.unit_id = unit_id
			var recruited_population := int(rules.monsters[order.type].population)
			population += recruited_population
			reserved -= recruited_population
		recruitment.append(progress)
	_log.months.append({
		"year": report.year, "month": report.month, "operations": _operations,
		"gold": {"opening": _opening_gold, "closing": state.gold,
			"income": report.income, "upkeep": report.upkeep, "spending": spending,
			"refunds": refunds, "grants": grants, "entries": entries},
		"population": {"opening_used": report.population, "opening_limit": report.capacity,
			"used": population, "limit": capacity, "reserved": reserved},
		"labor": {"monsters": report.labor, "mining": report.production,
			"construction": report.spent, "construction_available": report.available,
			"lord_fallback": report.lord, "recruitment_available": report.recruit},
		"construction": construction, "recruitment": recruitment,
	})
	_operations = []
	_ledger_offset = state.ledger.size()
	_opening_gold = state.gold


func defend(state: Dictionary, rules: Dictionary, outcome: Dictionary) -> void:
	var squads := []
	for encounter in outcome.encounters:
		var monsters := []
		for i in encounter.monsters.size():
			var unit: Dictionary = encounter.monsters[i]
			monsters.append({"id": unit.id, "type": unit.type, "position": i + 1})
		squads.append({"index": encounter.index, "monsters": monsters})
	var heroes := []
	for type in outcome.hero_lineup.heroes:
		var position := heroes.size() + 1
		heroes.append({"id": -position, "type": type, "position": position,
			"hp": int(rules.heroes[type].hp)})
	_log.defenses.append({"year": state.year, "squads": squads, "heroes": heroes,
		"lineup_id": outcome.hero_lineup.id, "lineup_name": outcome.hero_lineup.name,
		"won": outcome.won, "remaining": outcome.remaining,
		"preparation_operations": _preparation})
	_preparation = []
	if state.ending in ["defeat", "victory"]:
		_log.final = {"year": state.year, "ending": state.ending}


static func _progress(order: Dictionary, assigned: int) -> Dictionary:
	var after: int = order.progress + assigned
	return {"id": order.id, "type": order.type, "work": order.work,
		"before": order.progress, "assigned": assigned, "after": after,
		"completed": after >= order.work}


static func _json_value(value: Variant) -> Variant:
	if value is Vector2i:
		return [value.x, value.y]
	if value is Array:
		var items := []
		for item in value:
			items.append(_json_value(item))
		return items
	if value is Dictionary:
		var fields := {}
		for key in value:
			fields[str(key)] = _json_value(value[key])
		return fields
	return value
