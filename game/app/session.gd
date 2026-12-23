extends RefCounted

const Grid = preload("res://domain/world/grid.gd")
const Layout = preload("res://domain/world/layout.gd")
const Month = preload("res://domain/economy/month.gd")
const Army = preload("res://domain/army/army.gd")
const Combat = preload("res://domain/combat/battle.gd")
const Oracle = preload("res://domain/combat/oracle.gd")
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
	_state.merge(Layout.generate(_rules, _state.seed, _state.dug, _state.buildings[0]))
	_lock_hero_lineup()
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


func predict() -> Dictionary:
	return Oracle.predict(_state, _rules)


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
		"orders": _state.orders.duplicate(true), "buildings": _state.buildings.duplicate(),
		"roster": _state.roster.duplicate(), "year": _state.year, "month": _state.month,
		"gold": _state.gold, "units": _state.units.duplicate(), "reserved": _state.reserved,
		"recruits": _state.recruits.duplicate(true)}
	var report := first
	var horizon := mini(3, int(_rules.globals.MONTHS_YEAR) - _state.month + 1)
	for turns in range(1, horizon + 1):
		if turns > 1:
			report = Month.resolve(sim, _rules)
		if report.spent == 0 and (sim.recruits.is_empty() or report.recruit == 0):
			break
		for id in report.completed:
			eta[id] = turns
		if turns == horizon or report.completed.size() == sim.orders.size():
			break
		_advance_orders(sim, report)
		Army.advance(sim, report, _rules)
	return eta


func _item(type: String, cells: Array, shape: String, rotation: int, mirror: bool) -> Dictionary:
	var cost := int(_rules.globals.DIG_GOLD)
	var work: int
	if type == "DIG":
		work = _state.terrain[cells[0]] * int(_rules.globals.DIG_WORK)
	else:
		cost = int(_rules.buildings[type].cost)
		work = int(_rules.buildings[type].work)
	var id := _next_id
	_next_id += 1
	return {
		"id": id, "type": type, "shape": shape, "rotation": rotation, "mirror": mirror,
		"cells": cells.duplicate(), "cost": cost, "work": work, "progress": 0
	}


func _index(items: Array, id: int) -> int:
	for i in items.size():
		if items[i].id == id:
			return i
	return -1


func _occupied(except_id := -1) -> Dictionary:
	var occupied := {}
	for item in _state.buildings + _state.orders:
		if item.id != except_id:
			for cell in item.cells:
				occupied[cell] = true
	return occupied


func _result(reason := "", cells: Array = [], affected: Array = []) -> Dictionary:
	return {"ok": reason.is_empty(), "reason": reason, "cells": cells, "affected": affected}


func preview(cmd: Dictionary) -> Dictionary:
	if cmd.get("revision") != _state.revision:
		return _result("计划已更新，请重新操作")
	var op = cmd.get("op")
	if op is String and op.begins_with("debug_"):
		return _preview_debug(cmd)
	if _state.phase == "report":
		if cmd.get("op") == "next_year" and _state.ending == "continue":
			return _result()
		return _result("本局已结束")
	if _state.phase == "prepare" and cmd.get("op") not in ["formation", "fight"]:
		return _result("战前只能调整编队")
	var id: int = cmd.id if cmd.get("id") is int else -1
	match cmd.get("op"):
		"dig":
			if not cmd.get("a") is Vector2i or not cmd.get("b") is Vector2i:
				return _result("缺少挖掘坐标")
			if not _bounds.has_point(cmd.a) or not _bounds.has_point(cmd.b):
				return _result("请在地图内挖掘")
			var cells := Grid.dig_cells(cmd.a, cmd.b, _state.dug, _occupied())
			if cells.is_empty():
				return _result("此处已挖掘或已排队")
			if cmd.a == cmd.b and _state.terrain[cmd.a] == 0:
				return _result("黑曜石不可挖掘", cells)
			# Only planning can traverse queued digs. Flood from the core again
			# so a cancelled bridge cannot leave an isolated starting point.
			var planned: Dictionary = _state.dug.duplicate()
			for order in _state.orders:
				if order.type == "DIG":
					planned[order.cells[0]] = true
			var free := Layout.free_cells(planned, _state.buildings, _state.orders)
			var reachable := Layout.roads(planned, _state.buildings, _state.orders)
			var connected := Layout.dig_cells(cells, _state.terrain, reachable, free)
			if connected.is_empty():
				return _result("请从可达道路或与其相连的挖掘规划旁开始", cells)
			return _result("", connected)
		"build", "move":
			return _placement(cmd, id)
		"recruit":
			return _recruitment(cmd)
		"formation":
			return _result(Army.validate_formation(cmd.get("squads"), _state.units, _rules, _state.year))
		"fight":
			if _state.phase != "prepare":
				return _result("尚未进入战前确认")
			var illegal := Army.validate_formation(_state.squads, _state.units, _rules, _state.year)
			if not illegal.is_empty():
				return _result(illegal)
		"cancel", "reorder", "prioritize", "cancel_recruit", "reorder_recruit":
			var queue: Array = _state.recruits if cmd.op.ends_with("_recruit") else _state.orders
			var index := _index(queue, id)
			if index < 0:
				return _result("订单不存在")
			if cmd.op == "prioritize" and index == 0:
				return _result("已在队列首位")
			if cmd.op.begins_with("reorder"):
				if not cmd.get("delta") is int or cmd.delta not in [-1, 1]:
					return _result("请选择上移或下移")
				if index + cmd.delta < 0 or index + cmd.delta >= queue.size():
					return _result("已经到达队列边界")
		"demolish":
			var index := _index(_state.buildings, id)
			if index < 0:
				return _result("建筑不存在")
			var type: String = _state.buildings[index].type
			if type == "CORE":
				return _result("核心不可拆除")
			var now := Month.resolve(_state, _rules)
			if now.capacity - int(_rules.buildings[type].capacity) < now.population + _state.reserved:
				return _result("拆除后人口容量不足")
		"end":
			pass
		_:
			return _result("未知操作")
	return _result()


func _preview_debug(cmd: Dictionary) -> Dictionary:
	if cmd.op == "debug_date":
		var year = cmd.get("year")
		var month = cmd.get("month")
		if not year is int or not month is int or year < 1 or year > int(_rules.globals.WIN_YEARS) or month < 1 or month > int(_rules.globals.MONTHS_YEAR):
			return _result("请选择有效的年份和月份")
		if year < _state.year or (year == _state.year and (month <= _state.month or _state.phase != "manage")):
			return _result("请选择之后的未结算月份")
		return _result()
	if _state.phase == "report":
		return _result("本年已结算，请先跳转到后续年月")
	match cmd.op:
		"debug_gold":
			if not cmd.get("amount") is int or cmd.amount < 1 or cmd.amount > 10000:
				return _result("金币数量须为 1 至 10000")
		"debug_units":
			if not cmd.get("type") is String or not _rules.monsters.has(cmd.type):
				return _result("怪物类型无效")
			if not cmd.get("count") is int or cmd.count < 1 or cmd.count > 20:
				return _result("怪物数量须为 1 至 20")
		"debug_build":
			if _state.phase != "manage":
				return _result("只能在经营时放置建筑")
			return _placement(cmd, -1)
		_:
			return _result("未知作弊操作")
	return _result()


func _recruitment(cmd: Dictionary) -> Dictionary:
	if not cmd.get("type") is String or not _rules.monsters.has(cmd.type):
		return _result("怪物类型无效")
	if not cmd.get("count") is int or cmd.count <= 0:
		return _result("招募数量应为正整数")
	var stats: Dictionary = _rules.monsters[cmd.type]
	var now := Month.resolve(_state, _rules)
	var free: int = now.capacity - now.population - _state.reserved
	if cmd.count > free or cmd.count * int(stats.population) > free:
		return _result("人口容量不足，请先扩建巢穴")
	if cmd.count * int(stats.cost) > maxi(0, _state.gold):
		return _result("可用金币不足")
	return _result()


func _placement(cmd: Dictionary, id: int) -> Dictionary:
	if not cmd.get("type") is String or not cmd.get("shape") is String:
		return _result("缺少建筑类型或形状")
	var type: String = cmd.type
	if type == "CORE" or not _rules.buildings.has(type):
		return _result("该建筑不可放置")
	var definition: Dictionary = _rules.buildings[type]
	var shape: String = cmd.shape
	if not _state.shapes[type].has(shape) or not cmd.get("anchor") is Vector2i:
		return _result("建筑形状或位置无效")
	if not cmd.get("rotation") is int or cmd.rotation < 0 or cmd.rotation > 3 or not cmd.get("mirror") is bool:
		return _result("建筑朝向无效")
	var cells := Grid.footprint(_rules.shapes[shape], cmd.anchor, cmd.rotation, cmd.mirror)
	if cmd.op == "move":
		var index := _index(_state.buildings, id)
		if index < 0:
			return _result("建筑不存在", cells)
		var source: Dictionary = _state.buildings[index]
		if source.type != type or source.shape != shape:
			return _result("搬迁时不可更换建筑种类或形状", cells)
	var occupied := _occupied(id if cmd.op == "move" else -1)
	for cell in cells:
		if not _bounds.has_point(cell):
			return _result("建筑超出边界", cells)
		if cmd.op != "debug_build" and not _state.dug.has(cell):
			return _result("请先挖掘地块", cells)
		if _state.terrain.get(cell, 1) == 0:
			return _result("黑曜石不可挖掘", cells)
		if occupied.has(cell):
			return _result("地块已占用或预留", cells)
	# Evaluate the final footprint, including all reserved buildings.
	var buildings: Array = _state.buildings.duplicate()
	if cmd.op == "move":
		buildings.remove_at(_index(buildings, id))
	var candidate := {"type": type, "cells": cells}
	var roads := Layout.roads(_state.dug, buildings + [candidate], _state.orders)
	var affected := []
	for item in Layout.disconnected(buildings, _state.orders, roads):
		affected.append_array(item.cells)
	if not Layout.disconnected([candidate], [], roads).is_empty():
		affected.append_array(cells)
		var reason := "新建筑无法到达核心" if cmd.op != "move" else "搬迁后建筑无法到达核心"
		if affected.size() > cells.size():
			reason += "，且会切断已有建筑的通路"
		return _result(reason, cells, affected)
	if not affected.is_empty():
		return _result("会切断已有建筑的通路", cells, affected)
	if cmd.op == "build" and int(definition.cost) > maxi(0, _state.gold):
		return _result("可用金币不足", cells)
	return _result("", cells)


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
		"debug_build":
			var building := _item(cmd.type, result.cells, cmd.shape, cmd.rotation, cmd.mirror)
			building.cost = 0
			building.progress = building.work
			for cell in building.cells:
				_state.dug[cell] = true
			_state.buildings.append(building)
		"debug_date":
			_log.jump(_state, cmd)
			if cmd.year != _state.year:
				_state.hero_lineup = {}
			_state.year = cmd.year
			_state.month = cmd.month
			_lock_hero_lineup()
			_state.phase = "manage"
			_state.result = {}
			_state.ending = ""
			_state.last = {}
		"dig":
			for cell in result.cells:
				_state.orders.append(_item("DIG", [cell], "", 0, false))
		"build":
			var order := _item(cmd.type, result.cells, cmd.shape, cmd.rotation, cmd.mirror)
			_state.orders.append(order)
			_record("build", -order.cost, order.id)
		"move":
			var building: Dictionary = _state.buildings[_index(_state.buildings, cmd.id)]
			building.cells = result.cells.duplicate()
			building.rotation = cmd.rotation
			building.mirror = cmd.mirror
		"cancel":
			var order: Dictionary = _state.orders.pop_at(_index(_state.orders, cmd.id))
			if order.type != "DIG":
				_record("cancel", order.cost, order.id)
		"demolish":
			var building: Dictionary = _state.buildings.pop_at(_index(_state.buildings, cmd.id))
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
			_archive_year(outcome)
			_log.defend(_state, _rules, outcome)
			_state.phase = "report"
		"next_year":
			# Damage belongs only to the combat snapshots. The roster stays intact.
			_state.year += 1
			_state.month = 1
			_state.hero_lineup = {}
			_lock_hero_lineup()
			_state.phase = "manage"
			_state.result = {}
			_state.ending = ""
			_state.last = {}
		"end":
			_end_month()
	if cmd.op not in ["end", "fight", "next_year", "debug_date"]:
		_log.operation(cmd, phase, first_id, _next_id, result.cells)
	if cmd.op.begins_with("debug_"):
		_state.debug_used = true
	_state.revision += 1
	return result


func _archive_year(outcome: Dictionary) -> void:
	var totals := {"income":0,"upkeep":0,"build":0,"recruit":0,"cancel":0,"cancel_recruit":0,"demolish":0}
	for entry in _state.ledger:
		if entry.year == _state.year:
			totals[entry.kind] = totals.get(entry.kind, 0) + entry.amount
	_state.ending = "defeat"
	if outcome.won:
		_state.ending = "victory" if _state.year >= int(_rules.globals.WIN_YEARS) else "continue"
	_state.history.append({"year":_state.year, "won":outcome.won, "gold":_state.gold,
		"totals":totals, "remaining":outcome.remaining, "workers":_state.units.size(),
		"hero_lineup":outcome.hero_lineup.duplicate(true)})


func _record(kind: String, amount: int, id := 0) -> void:
	_state.gold += amount
	_state.ledger.append({
		"year": _state.year, "month": _state.month, "kind": kind,
		"amount": amount, "balance": _state.gold, "id": id
	})


func _end_month() -> void:
	var report := Month.resolve(_state, _rules)
	_record("income", report.income)
	_record("upkeep", -report.upkeep)
	_log.settle(_state, _rules, report)
	_advance_orders(_state, report)
	Army.advance(_state, report, _rules)
	if not report.lord_hint.is_empty():
		_state.lord_used = true
	_state.last = report
	if _state.month == int(_rules.globals.MONTHS_YEAR):
		_state.phase = "prepare"
	else:
		_state.month += 1
		_lock_hero_lineup()


func _lock_hero_lineup() -> void:
	if _state.month < int(_rules.globals.WARNING_MONTH) or not _state.hero_lineup.is_empty():
		return
	var year := str(_state.year)
	if not _rules.has("wave_pools"):
		_state.hero_lineup = Combat.lineup_for({"year": _state.year}, _rules).duplicate(true)
		return
	var pool: Array = _rules.wave_pools.get(year, [])
	if pool.is_empty():
		return
	# Isolate invasion draws from map generation, player actions and other years.
	var rng := RandomNumberGenerator.new()
	rng.seed = ("invasion:%s:%d:%d" % [_rules.get("version", ""), _state.seed, _state.year]).hash()
	_state.hero_lineup = pool[rng.randi_range(0, pool.size() - 1)].duplicate(true)


static func _advance_orders(target: Dictionary, report: Dictionary) -> void:
	var pending: Array = []
	var completed: Array = []
	for order in target.orders:
		order.progress += report.assigned[order.id]
		if order.progress < order.work:
			pending.append(order)
		elif order.type == "DIG":
			target.dug[order.cells[0]] = true
		else:
			completed.append(order)
	completed.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.id < b.id)
	target.buildings.append_array(completed)
	target.orders = pending
