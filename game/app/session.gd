extends RefCounted
const Copy = preload("res://copy.gd")

const Grid = preload("res://domain/world/grid.gd")
const Layout = preload("res://domain/world/layout.gd")
const MapGen = preload("res://domain/world/map_gen.gd")
const Mining = preload("res://domain/world/mining.gd")
const Events = preload("res://domain/world/events.gd")
const Blueprints = preload("res://domain/world/blueprints.gd")
const Placement = preload("res://domain/world/placement.gd")
const Month = preload("res://domain/economy/month.gd")
const Army = preload("res://domain/army/army.gd")
const Combat = preload("res://domain/combat/battle.gd")
const Oracle = preload("res://domain/combat/oracle.gd")
const Campaign = preload("res://domain/campaign/campaign.gd")
const Gifts = preload("res://domain/campaign/gifts.gd")
const PlaytestLog = preload("res://app/playtest_log.gd")

var _rules: Dictionary
var _bounds: Rect2i
var _next_id := 1
var _game_id := ""
var _snapshot_seq := 0
var _log: PlaytestLog
var _state := {
	"lord_used": false, "history": [], "ending": "", "debug_used": false,
	"revision": 0, "year": 1, "month": 1, "gold": 0, "reserved": 0,
	"phase": "manage", "units": [], "squads": [], "recruits": [], "result": {}, "hero_lineup": {},
	"roster": {}, "dug": {}, "buildings": [], "orders": [], "ledger": [], "last": {}
}


func _init(rules: Dictionary, seed_value: int = -1) -> void:
	_rules = rules.duplicate(true)
	var g: Dictionary = rules.globals
	_bounds = Rect2i(0, 0, int(g.MAP_W), int(g.MAP_H))
	_state.gold = int(g.START_GOLD)
	for type in rules.initial:
		if rules.monsters.has(type):
			for i in int(rules.initial[type]):
				Army.add_unit(_state, type)
	for y in int(g.START_DUG_H):
		for x in int(g.START_DUG_W):
			_state.dug[Vector2i(int(g.START_DUG_X) + x, int(g.START_DUG_Y) + y)] = true
	var core := Vector2i(int(g.CORE_X), int(g.CORE_Y))
	var shape: String = rules.buildings.CORE.shapes[0]
	var cells := Grid.footprint(rules.shapes[shape], core, 0, false)
	_state.buildings.append(_item("CORE", cells, shape, 0, false))
	_state.seed = seed_value if seed_value >= 0 else randi()
	if _is_v003():
		_state.relics = []
		_state.relic_flags = {}
		_state.camp_result = {}
		var generated := MapGen.generate(_rules, _state.seed)
		if generated.ok:
			for k in ["mine_shapes", "shapes", "terrain", "dug", "ore", "deposits", "caves", "sites", "opening_witness"]:
				_state[k] = generated[k]
			_state.map_metrics = generated.metrics
			Events.assign_sites(_state, _rules)
			_refresh_sites()
		else:
			push_error(str(generated.get("reason", Copy.t(Copy.SESSION_MAP_GEN_FAILED))))
		Blueprints.init_decks(_state, _rules)
		if _rules.has("relics") and not Gifts.all_gift_ids(_rules).is_empty():
			Gifts.init_offers(_state, _rules)
		else:
			Blueprints.open_year_offer(_state, _rules)
	else:
		_state.merge(Layout.generate(_rules, _state.seed, _state.dug, _state.buildings[0]))
	Campaign.lock_hero_lineup(_state, _rules)
	_game_id = _new_game_id()
	_log = PlaytestLog.new(_state.seed, str(_rules.get("version", "")), str(_rules.get("digest", "")),
		_state.gold, _game_id)


func playtest_log() -> Dictionary:
	return _log.snapshot()


func game_id() -> String:
	return _game_id


func has_uploadable_log() -> bool:
	return _log.has_records() or not _log.pending_ledger(_state.ledger).is_empty()


func upload_payload(reason: String) -> Dictionary:
	_snapshot_seq += 1
	var log := _log.snapshot()
	log.pending = {
		"year": _state.year,
		"month": _state.month,
		"phase": _state.phase,
		"operations": _log.pending_operations(),
		"preparation_operations": _log.pending_preparation(),
		"ledger": _log.pending_ledger(_state.ledger),
	}
	return {
		"game_id": _game_id,
		"snapshot_seq": _snapshot_seq,
		"reason": reason,
		"seed": _state.seed,
		"log": log,
	}


func _new_game_id() -> String:
	var bytes := Crypto.new().generate_random_bytes(16)
	var hex := bytes.hex_encode()
	return "%s-%s-%s-%s-%s" % [hex.substr(0, 8), hex.substr(8, 4), hex.substr(12, 4),
		hex.substr(16, 4), hex.substr(20, 12)]


func _is_v003() -> bool:
	return Month.is_v003(_state, _rules)


func can_interact_site(site_id: String) -> Dictionary:
	if not _is_v003():
		return _result(Copy.t(Copy.SESSION_EVENTS_UNSUPPORTED))
	var roads := Layout.roads(_state.dug, _state.buildings, _state.orders)
	return Events.validate_interaction_access(_state, site_id, roads)


func _refresh_sites() -> Array:
	if not _is_v003():
		return []
	var roads := Layout.roads(_state.dug, _state.buildings, _state.orders)
	return Events.refresh_connectivity_and_reveals(_state, roads)


func predict(options: Dictionary = {}) -> Dictionary:
	return Oracle.predict_battle(_state, _rules, options)


func predict_camp(site_id: String, options: Dictionary = {}) -> Dictionary:
	if not _is_v003():
		return {"status": "error", "won": false, "title": Copy.t(Copy.CANNOT_PREDICT), "reason": Copy.t(Copy.SESSION_CAMPS_UNSUPPORTED), "key": ""}
	var site := Events.find_site(_state, site_id)
	if site.is_empty() or str(site.get("kind", "")) != "CAMP" or bool(site.get("resolved", false)):
		return {"status": "error", "won": false, "title": Copy.t(Copy.CANNOT_PREDICT), "reason": Copy.t(Copy.SESSION_CAMP_MISSING_OR_CLEARED), "key": ""}
	var camp_opts := options.duplicate()
	camp_opts.mode = "camp"
	camp_opts.camp_id = str(site.payload.camp_id)
	return Oracle.predict_battle(_state, _rules, camp_opts)


func _roads() -> Dictionary:
	return Layout.roads(_state.dug, _state.buildings, _state.orders)


func view() -> Dictionary:
	var result := _state.duplicate(true)
	var forecast := Month.resolve(_state, _rules)
	result.roads = _roads()
	result.forecast = forecast
	result.eta = _completion_times(forecast)
	for key in ["population", "capacity", "labor", "recruit"]:
		result[key] = forecast[key]
	if _state.phase == "prepare":
		result.oracle = Oracle.predict(_state, _rules)
	return result


# Simulate both queues privately. Recruits can restart a stalled construction queue.
func _completion_times(first: Dictionary) -> Dictionary:
	var eta := {}
	if _state.orders.is_empty() or _state.phase != "manage":
		return eta
	var sim := {"dug": _state.dug.duplicate(), "lord_used": _state.lord_used,
		"orders": _state.orders.duplicate(true), "buildings": _state.buildings.duplicate(true),
		"roster": _state.roster.duplicate(), "year": _state.year, "month": _state.month,
		"gold": _state.gold, "units": _state.units.duplicate(true), "reserved": _state.reserved,
		"recruits": _state.recruits.duplicate(true)}
	if _is_v003():
		sim.ore = _state.ore.duplicate()
		sim.terrain = _state.terrain.duplicate()
		sim.relics = _state.get("relics", []).duplicate()
		sim.deposits = _state.get("deposits", [])
		sim.sites = _state.get("sites", []).duplicate(true)
		sim.owned_blueprints = _state.get("owned_blueprints", []).duplicate(true)
		sim.next_unit_id = int(_state.get("next_unit_id", _state.units.size() + 1))
	var report := first
	var horizon: int = int(_rules.globals.MONTHS_YEAR) - int(_state.month) + 1
	for turns in range(1, horizon + 1):
		if turns > 1:
			report = Month.resolve(sim, _rules)
		var can_change_later := false
		if _is_v003():
			if int(report.get("production", 0)) > 0:
				can_change_later = true
			else:
				for u in sim.units:
					if u.has("recover_until") or u.has("labor_from"):
						can_change_later = true
						break
		if report.spent == 0 and (sim.recruits.is_empty() or report.recruit == 0) and not can_change_later:
			break
		for id in report.completed:
			eta[id] = turns
		if turns == horizon or report.completed.size() == sim.orders.size():
			break
		if _is_v003():
			Month.apply_extractions(sim, report)
		_advance_orders(sim, report, _rules)
		Army.advance(sim, report, _rules)
		sim.month += 1
	return eta


func _item(type: String, cells: Array, shape: String, rotation: int, mirror: bool, bp_item: Dictionary = {}) -> Dictionary:
	var cost := int(_rules.globals.DIG_GOLD)
	var work: int
	if type == "DIG":
		work = _state.terrain[cells[0]] * int(_rules.globals.DIG_WORK)
	elif type == "BLUEPRINT":
		cost = int(bp_item.cost)
		work = int(bp_item.work)
	else:
		cost = int(_rules.buildings[type].cost)
		work = int(_rules.buildings[type].work)
	var id := _next_id
	_next_id += 1
	var item := {
		"id": id, "type": type, "shape": shape, "rotation": rotation, "mirror": mirror,
		"cells": cells.duplicate(), "cost": cost, "work": work, "progress": 0
	}
	if type == "BLUEPRINT":
		item.blueprint_uid = int(bp_item.uid)
		item.bp_id = str(bp_item.bp_id)
		item.name = str(bp_item.name)
	return item


func _index(items: Array, id: int) -> int:
	return Placement.index_of(items, id)


func _result(reason := "", cells: Array = [], affected: Array = []) -> Dictionary:
	return Placement.result(reason, cells, affected)


func preview(cmd: Dictionary) -> Dictionary:
	if cmd.get("revision") != _state.revision:
		return _result(Copy.t(Copy.SESSION_PLAN_CHANGED))
	var op = cmd.get("op")
	if op is String and op.begins_with("debug_"):
		return _preview_debug(cmd)
	if _state.phase == "report":
		if cmd.get("op") == "next_year" and _state.ending == "continue":
			return _result()
		return _result(Copy.t(Copy.SESSION_RUN_ENDED))
	if _state.phase == "pick_gift":
		if cmd.get("op") == "pick_gift":
			return _result(Gifts.validate_pick(_state, _rules, cmd.get("id")))
		return _result(Copy.t(Copy.SESSION_PICK_GIFT_FIRST))
	if _state.phase == "pick_blueprints":
		if cmd.get("op") == "pick_blueprints":
			return _result(Blueprints.validate_pick(_state, _rules, cmd.get("ids")))
		return _result(Copy.t(Copy.SESSION_PICK_BLUEPRINTS_FIRST))
	if _state.phase == "prepare" and cmd.get("op") not in ["formation", "fight"]:
		return _result(Copy.t(Copy.SESSION_PREPARE_FORMATION_ONLY))
	var id: int = cmd.id if cmd.get("id") is int else -1
	var extra_cap := Army.deploy_cap_bonus(_state.get("relics", []), _rules)
	match cmd.get("op"):
		"pick_gift":
			return _result(Gifts.validate_pick(_state, _rules, cmd.get("id")))
		"pick_blueprints":
			return _result(Blueprints.validate_pick(_state, _rules, cmd.get("ids")))
		"dig":
			return Placement.preview_dig(_state, _bounds, cmd)
		"build", "move":
			return Placement.preview_place(_state, _rules, _bounds, cmd, id)
		"set_labor":
			if not _is_v003():
				return _result(Copy.t(Copy.SESSION_LABOR_UNSUPPORTED))
			var b_idx := _index(_state.buildings, id)
			if b_idx < 0:
				return _result(Copy.t(Copy.BUILDING_MISSING))
			var b: Dictionary = _state.buildings[b_idx]
			if b.type != "MINE":
				return _result(Copy.t(Copy.SESSION_LABOR_NOT_NEEDED))
			var max_labor := Mining.effective_max_labor(_state, _rules, b.cells)
			if not cmd.get("labor") is int or cmd.labor < 0 or cmd.labor > max_labor:
				if max_labor == 0:
					return _result(Copy.t(Copy.SESSION_MINE_DEPLETED_NO_LABOR))
				return _result(Copy.t(Copy.SESSION_MINE_LABOR_CAP) % max_labor)
		"recruit":
			if _is_v003():
				return _result(Copy.t(Copy.SESSION_RECRUIT_REMOVED))
			return _result(Army.validate_recruit(_state, _rules, cmd, Month.resolve(_state, _rules)))
		"formation":
			return _result(Army.validate_formation(cmd.get("squads"), _state.units, _rules, _state.year, extra_cap, _state.month, false))
		"fight":
			if _state.phase != "prepare":
				return _result(Copy.t(Copy.SESSION_NOT_IN_PREPARE))
			var illegal := Army.validate_formation(_state.squads, _state.units, _rules, _state.year, extra_cap, _state.month, false)
			if not illegal.is_empty():
				return _result(illegal)
		"cancel", "reorder", "prioritize", "cancel_recruit", "reorder_recruit":
			var queue: Array = _state.recruits if cmd.op.ends_with("_recruit") else _state.orders
			var index := _index(queue, id)
			if index < 0:
				return _result(Copy.t(Copy.ORDER_MISSING))
			if cmd.op == "prioritize" and index == 0:
				return _result(Copy.t(Copy.SESSION_ALREADY_QUEUE_HEAD))
			if cmd.op.begins_with("reorder"):
				if not cmd.get("delta") is int or cmd.delta not in [-1, 1]:
					return _result(Copy.t(Copy.SESSION_REORDER_DELTA_INVALID))
				if index + cmd.delta < 0 or index + cmd.delta >= queue.size():
					return _result(Copy.t(Copy.SESSION_QUEUE_EDGE))
		"demolish":
			var index := _index(_state.buildings, id)
			if index < 0:
				return _result(Copy.t(Copy.BUILDING_MISSING))
			var type: String = _state.buildings[index].type
			if type == "CORE":
				return _result(Copy.t(Copy.SESSION_CORE_CANNOT_DEMOLISH))
			if not _is_v003():
				var now := Month.resolve(_state, _rules)
				if now.capacity - int(_rules.buildings[type].capacity) < now.population + _state.reserved:
					return _result(Copy.t(Copy.SESSION_DEMOLISH_POP_SHORT))
		"shop_buy":
			if not _is_v003():
				return _result(Copy.t(Copy.SESSION_SHOP_UNSUPPORTED))
			var shop_check := Events.validate_shop_buy(_state, _rules, _roads(), cmd)
			if not shop_check.ok:
				return _result(str(shop_check.reason))
			return _result("", shop_check.site.cells)
		"ruin_start":
			if not _is_v003():
				return _result(Copy.t(Copy.SESSION_RUIN_UNSUPPORTED))
			var ruin_check := Events.validate_ruin_start(_state, _rules, _roads(), cmd)
			if not ruin_check.ok:
				return _result(str(ruin_check.reason))
			return _result("", ruin_check.site.cells)
		"ruin_pause":
			if not _is_v003():
				return _result(Copy.t(Copy.SESSION_RUIN_PAUSE_UNSUPPORTED))
			var pause_check := Events.validate_ruin_pause(_state, cmd)
			if not pause_check.ok:
				return _result(str(pause_check.reason))
			return _result("", pause_check.order.cells)
		"camp_fight":
			if not _is_v003():
				return _result(Copy.t(Copy.SESSION_CAMP_FIGHT_UNSUPPORTED))
			var camp_check := Events.validate_camp_fight(_state, _rules, _roads(), cmd)
			if not camp_check.ok:
				return _result(str(camp_check.reason))
			return _result("", camp_check.site.cells)
		"end":
			pass
		_:
			return _result(Copy.t(Copy.SESSION_UNKNOWN_OP))
	return _result()


func _preview_debug(cmd: Dictionary) -> Dictionary:
	if cmd.op == "debug_date":
		var year = cmd.get("year")
		var month = cmd.get("month")
		if not year is int or not month is int or year < 1 or year > int(_rules.globals.WIN_YEARS) or month < 1 or month > int(_rules.globals.MONTHS_YEAR):
			return _result(Copy.t(Copy.SESSION_DATE_INVALID))
		if year < _state.year or (year == _state.year and (month <= _state.month or _state.phase != "manage")):
			return _result(Copy.t(Copy.SESSION_DATE_NOT_FUTURE))
		return _result()
	if _state.phase == "report":
		return _result(Copy.t(Copy.SESSION_YEAR_ALREADY_SETTLED))
	match cmd.op:
		"debug_gold":
			if not cmd.get("amount") is int or cmd.amount < 1 or cmd.amount > 10000:
				return _result(Copy.t(Copy.SESSION_DEBUG_GOLD_RANGE))
		"debug_units":
			if not cmd.get("type") is String or not _rules.monsters.has(cmd.type):
				return _result(Copy.t(Copy.SESSION_MONSTER_TYPE_INVALID))
			if not cmd.get("count") is int or cmd.count < 1 or cmd.count > 20:
				return _result(Copy.t(Copy.SESSION_DEBUG_UNIT_RANGE))
		"debug_blueprint":
			if not _rules.has("blueprints") or not cmd.get("blueprint_id") is String or not _rules.blueprints.has(cmd.blueprint_id):
				return _result(Copy.t(Copy.SESSION_BLUEPRINT_TYPE_INVALID))
		"debug_relic":
			if not _rules.has("relics") or not cmd.get("relic_id") is String or not _rules.relics.has(cmd.relic_id):
				return _result(Copy.t(Copy.SESSION_RELIC_ID_INVALID))
			if _state.get("relics", []).has(cmd.relic_id):
				return _result(Copy.t(Copy.RELIC_ALREADY_OWNED))
		"debug_reveal_all", "debug_clear_recovery":
			pass
		"debug_build":
			if _state.phase != "manage":
				return _result(Copy.t(Copy.SESSION_BUILD_MANAGE_ONLY))
			return Placement.preview_place(_state, _rules, _bounds, cmd, -1)
		_:
			return _result(Copy.t(Copy.SESSION_UNKNOWN_CHEAT))
	return _result()


func dispatch(cmd: Dictionary) -> Dictionary:
	var result := preview(cmd)
	if not result.ok:
		return result
	var first_id := _next_id
	var phase: String = _state.phase
	match cmd.op:
		"debug_gold":
			_record("debug_gold", cmd.amount)
		"debug_units":
			for i in cmd.count:
				Army.add_unit(_state, cmd.type)
		"debug_blueprint":
			Blueprints.grant_blueprint(_state, _rules, str(cmd.blueprint_id))
		"debug_relic":
			var rid := str(cmd.relic_id)
			Events.grant_relic(_state, _rules, rid)
			if str(_rules.relics[rid].get("pool", "")) == "GIFT":
				var eff := Gifts.apply_immediate_effect(_state, _rules, rid)
				if int(eff.gold_delta) != 0:
					_record("debug_gold", int(eff.gold_delta))
		"debug_reveal_all":
			for site in _state.get("sites", []):
				if not bool(site.get("resolved", false)):
					site.scouted = true
		"debug_clear_recovery":
			for unit in _state.units:
				unit.erase("recover_until")
				unit.erase("last_fought")
				unit.erase("labor_from")
		"debug_build":
			var bp_item := Blueprints.find_owned(_state, int(cmd.blueprint_uid)) if cmd.type == "BLUEPRINT" else {}
			var shape_name := str(bp_item.shape) if cmd.type == "BLUEPRINT" else str(cmd.shape)
			var building := _item(cmd.type, result.cells, shape_name, cmd.rotation, cmd.mirror, bp_item)
			building.cost = 0
			building.progress = building.work
			if _is_v003() and cmd.type == "MINE":
				building.labor_target = 0
				building.deposit_id = str(result.get("deposit_id", ""))
			for cell in building.cells:
				_state.dug[cell] = true
			_state.buildings.append(building)
			if cmd.type == "BLUEPRINT":
				Blueprints.set_status(_state, int(bp_item.uid), "built")
				building.unit_ids = Blueprints.grant_units(_state, _rules, str(bp_item.bp_id))
		"debug_date":
			_log.jump(_state, cmd)
			if cmd.year != _state.year:
				_state.hero_lineup = {}
			_state.year = cmd.year
			_state.month = cmd.month
			Campaign.lock_hero_lineup(_state, _rules)
			_state.phase = "manage"
			_state.result = {}
			_state.ending = ""
			_state.last = {}
		"pick_gift":
			var gift_effect := Gifts.commit_pick(_state, _rules, str(cmd.id))
			if int(gift_effect.gold_delta) != 0:
				_record("gift_loan", int(gift_effect.gold_delta))
			_state.last_gift_effect = gift_effect
			_log.sync_meta(_state)
		"pick_blueprints":
			Blueprints.commit_pick(_state, _rules, cmd.ids)
		"dig":
			for cell in result.cells:
				_state.orders.append(_item("DIG", [cell], "", 0, false))
		"build":
			var bp_item := Blueprints.find_owned(_state, int(cmd.blueprint_uid)) if cmd.type == "BLUEPRINT" else {}
			var shape_name := str(bp_item.shape) if cmd.type == "BLUEPRINT" else str(cmd.shape)
			var order := _item(cmd.type, result.cells, shape_name, cmd.rotation, cmd.mirror, bp_item)
			if _is_v003() and cmd.type == "MINE":
				order.labor_target = 0
				order.deposit_id = str(result.get("deposit_id", ""))
			_state.last_voucher_used = false
			if cmd.type == "BLUEPRINT" and _is_v003() and Gifts.can_use_voucher(_state, _rules, bp_item):
				_record("build", -order.cost, order.id)
				order.progress = order.work
				order.voucher_instant = true
				Blueprints.set_status(_state, int(bp_item.uid), "built")
				order.unit_ids = Blueprints.grant_units(_state, _rules, str(bp_item.bp_id))
				var next_month := Army.add_months(_state.year, _state.month, 1)
				for unit in _state.units:
					if int(unit.id) in order.unit_ids:
						unit.labor_from = next_month
				_state.buildings.append(order)
				if not _state.has("relic_flags"):
					_state.relic_flags = {}
				_state.relic_flags.voucher_used = true
				_state.last_voucher_used = true
			else:
				if cmd.type == "BLUEPRINT":
					Blueprints.set_status(_state, int(bp_item.uid), "queued")
				_state.orders.append(order)
				_record("build", -order.cost, order.id)
		"set_labor":
			var mine_b: Dictionary = _state.buildings[_index(_state.buildings, cmd.id)]
			mine_b.labor_target = int(cmd.labor)
		"move":
			var building: Dictionary = _state.buildings[_index(_state.buildings, cmd.id)]
			building.cells = result.cells.duplicate()
			building.rotation = cmd.rotation
			building.mirror = cmd.mirror
		"cancel":
			var order: Dictionary = _state.orders.pop_at(_index(_state.orders, cmd.id))
			if order.type == "BLUEPRINT":
				Blueprints.set_status(_state, int(order.blueprint_uid), "available")
			if order.type != "DIG":
				_record("cancel", order.cost, order.id)
		"demolish":
			var building: Dictionary = _state.buildings.pop_at(_index(_state.buildings, cmd.id))
			if building.type == "BLUEPRINT" and building.has("unit_ids"):
				Army.remove_units(_state, building.unit_ids)
			var refund := floori(building.cost * int(_rules.globals.REFUND_PCT) / 100.0)
			_record("demolish", refund, building.id)
		"recruit":
			var stats: Dictionary = _rules.monsters[cmd.type]
			for i in cmd.count:
				var order := {"id": _next_id, "type": cmd.type, "progress": 0,
					"work": int(stats.recruit), "cost": int(stats.cost)}
				_next_id += 1
				_state.reserved += int(stats.population)
				_state.recruits.append(order)
				_record("recruit", -order.cost, order.id)
		"cancel_recruit":
			var order: Dictionary = _state.recruits.pop_at(_index(_state.recruits, cmd.id))
			_state.reserved -= int(_rules.monsters[order.type].population)
			_record("cancel_recruit", order.cost, order.id)
		"reorder", "reorder_recruit", "prioritize":
			var queue: Array = _state.recruits if cmd.op == "reorder_recruit" else _state.orders
			var index := _index(queue, cmd.id)
			var order: Dictionary = queue.pop_at(index)
			var destination := 0 if cmd.op == "prioritize" else index + int(cmd.delta)
			queue.insert(destination, order)
		"formation":
			_state.squads = cmd.squads.duplicate(true)
		"fight":
			var outcome := Combat.simulate(_state, _rules)
			if not outcome.ok:
				push_error(outcome.reason)
				return _result(outcome.reason)
			_state.result = outcome
			Campaign.archive_year(_state, _rules, outcome)
			_log.defend(_state, _rules, outcome)
			if _is_v003():
				var deployed := Army.deployed_unit_ids(_state.squads)
				_state.last_recovery = Army.apply_post_battle_recovery(_state, _rules, deployed, true)
			_state.phase = "report"
		"next_year":
			Campaign.begin_next_year(_state, _rules)
		"shop_buy":
			var shop_check := Events.validate_shop_buy(_state, _rules, _roads(), cmd)
			Events.commit_shop_buy(_state, _rules, shop_check)
			_record("shop_buy", -int(shop_check.cost))
			_log.sync_meta(_state)
		"ruin_start":
			var ruin_check := Events.validate_ruin_start(_state, _rules, _roads(), cmd)
			var ruin_order := {
				"id": _next_id,
				"type": "RUIN",
				"site_id": str(ruin_check.site_id),
				"mode": str(ruin_check.mode),
				"name": str(ruin_check.name),
				"shape": "SQUARE",
				"rotation": 0,
				"mirror": false,
				"cells": ruin_check.site.cells.duplicate(),
				"cost": int(ruin_check.cost),
				"work": int(ruin_check.work),
				"monthly_cap": int(ruin_check.monthly_cap),
				"progress": 0,
				"paused": false,
			}
			_next_id += 1
			_state.orders.append(ruin_order)
			if int(ruin_order.cost) > 0:
				_record("ruin_start", -int(ruin_order.cost), ruin_order.id)
		"ruin_pause":
			var pause_check := Events.validate_ruin_pause(_state, cmd)
			pause_check.order.paused = bool(pause_check.paused)
		"camp_fight":
			var camp_check := Events.validate_camp_fight(_state, _rules, _roads(), cmd)
			var camp_outcome := Combat.simulate_battle(_state, _rules, {"mode": "camp", "camp_id": camp_check.camp_id})
			if not camp_outcome.ok or not camp_outcome.won:
				push_error(str(camp_outcome.get("reason", Copy.t(Copy.SESSION_CAMP_SETTLE_ERROR))))
				return _result(str(camp_outcome.get("reason", Copy.t(Copy.SESSION_CAMP_FIGHT_LOST))))
			_state.camp_result = camp_outcome
			var camp_commit := Events.commit_camp_victory(_state, _rules, camp_check)
			_state.last_recovery = camp_commit.recovery
			_log.camp_battle(_state, camp_check.site_id, camp_check.camp_id, camp_commit.relic_id, camp_outcome)
		"end":
			_end_month()
	if cmd.op in ["build", "debug_build", "cancel", "demolish", "move", "shop_buy", "camp_fight", "pick_gift", "debug_relic", "debug_reveal_all"]:
		_refresh_sites()
	if cmd.op in ["debug_relic", "end"]:
		_log.sync_meta(_state)
	if cmd.op not in ["end", "fight", "next_year", "debug_date"]:
		_log.operation(cmd, phase, first_id, _next_id, result.cells)
	if cmd.op.begins_with("debug_"):
		_state.debug_used = true
	_state.revision += 1
	return result


func _record(kind: String, amount: int, id := 0) -> void:
	_state.gold += amount
	_state.ledger.append({
		"year": _state.year, "month": _state.month, "kind": kind,
		"amount": amount, "balance": _state.gold, "id": id
	})


func _end_month() -> void:
	var report := Month.resolve(_state, _rules)
	if _is_v003():
		Month.apply_extractions(_state, report)
	_record("income", report.income)
	_record("upkeep", -report.upkeep)
	_log.settle(_state, _rules, report)
	_advance_orders(_state, report, _rules)
	_refresh_sites()
	Army.advance(_state, report, _rules)
	if not report.lord_hint.is_empty():
		_state.lord_used = true
	_state.last = report
	Campaign.after_settlement(_state, _rules)


static func _advance_orders(target: Dictionary, report: Dictionary, rules: Dictionary) -> Array:
	var pending: Array = []
	var completed: Array = []
	var granted: Array = []
	for order in target.orders:
		order.progress += report.assigned[order.id]
		if order.progress < order.work:
			pending.append(order)
		elif order.type == "DIG":
			target.dug[order.cells[0]] = true
		elif order.type == "RUIN":
			Events.complete_ruin_order(target, rules, order)
		else:
			if order.type == "BLUEPRINT":
				Blueprints.set_status(target, int(order.blueprint_uid), "built")
				order.unit_ids = Blueprints.grant_units(target, rules, str(order.bp_id))
				granted.append_array(order.unit_ids)
			completed.append(order)
	completed.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.id < b.id)
	target.buildings.append_array(completed)
	target.orders = pending
	return granted
