extends RefCounted
## Dig and building placement checks. Session commits only after these previews succeed.

const Grid = preload("res://domain/world/grid.gd")
const Layout = preload("res://domain/world/layout.gd")
const Mining = preload("res://domain/world/mining.gd")
const Blueprints = preload("res://domain/world/blueprints.gd")


static func is_v003(state: Dictionary, rules: Dictionary) -> bool:
	return str(rules.get("version", "")).begins_with("0.0.3") or state.has("ore")


static func result(reason := "", cells: Array = [], affected: Array = [], extra: Dictionary = {}) -> Dictionary:
	var out := {"ok": reason.is_empty(), "reason": reason, "cells": cells, "affected": affected}
	for k in extra:
		out[k] = extra[k]
	return out


static func site_cells(state: Dictionary) -> Dictionary:
	var blocked := {}
	for site in state.get("sites", []):
		if site.get("resolved", false):
			continue
		for cell in site.get("cells", []):
			blocked[cell] = true
	return blocked


static func occupied(state: Dictionary, except_id := -1) -> Dictionary:
	var taken := site_cells(state)
	for item in state.buildings + state.orders:
		if item.id != except_id:
			for cell in item.cells:
				taken[cell] = true
	return taken


static func index_of(items: Array, id: int) -> int:
	for i in items.size():
		if items[i].id == id:
			return i
	return -1


static func preview_dig(state: Dictionary, bounds: Rect2i, cmd: Dictionary) -> Dictionary:
	if not cmd.get("a") is Vector2i or not cmd.get("b") is Vector2i:
		return result("缺少挖掘坐标")
	if not bounds.has_point(cmd.a) or not bounds.has_point(cmd.b):
		return result("请在地图内挖掘")
	if cmd.a == cmd.b and site_cells(state).has(cmd.a):
		return result("探索地点不可直接挖掘，请挖至其边缘以揭示", [cmd.a])
	var cells := Grid.dig_cells(cmd.a, cmd.b, state.dug, occupied(state))
	if cells.is_empty():
		return result("此处已挖掘或已排队")
	if cmd.a == cmd.b and state.terrain.get(cmd.a, 0) == 0:
		return result("黑曜石不可挖掘", cells)
	# Only planning can traverse queued digs. Flood from the core again
	# so a cancelled bridge cannot leave an isolated starting point.
	var planned: Dictionary = state.dug.duplicate()
	for order in state.orders:
		if order.type == "DIG":
			planned[order.cells[0]] = true
	var free := Layout.free_cells(planned, state.buildings, state.orders)
	var reachable := Layout.roads(planned, state.buildings, state.orders)
	var connected := Layout.dig_cells(cells, state.terrain, reachable, free)
	if connected.is_empty():
		return result("请从可达道路或与其相连的挖掘规划旁开始", cells)
	return result("", connected)


static func preview_place(state: Dictionary, rules: Dictionary, bounds: Rect2i, cmd: Dictionary, id: int) -> Dictionary:
	var v3 := is_v003(state, rules)
	if v3 and cmd.get("op", "") == "move":
		return result("本版已取消建筑搬迁")
	if not cmd.get("type") is String:
		return result("缺少建筑类型或形状")
	var type: String = cmd.type
	var is_bp := v3 and type == "BLUEPRINT"
	var shape := ""
	var cost := 0
	var bp_item := {}
	if is_bp:
		if not cmd.get("blueprint_uid") is int:
			return result("请选择要建造的怪物蓝图")
		bp_item = Blueprints.find_owned(state, int(cmd.blueprint_uid))
		if bp_item.is_empty():
			return result("怪物蓝图不存在")
		if str(bp_item.get("status", "")) != "available":
			return result("该蓝图已使用或正在建造中")
		shape = str(bp_item.shape)
		cost = int(bp_item.cost)
		if not rules.shapes.has(shape) or not cmd.get("anchor") is Vector2i:
			return result("建筑形状或位置无效")
	else:
		if not cmd.get("shape") is String:
			return result("缺少建筑类型或形状")
		if type == "CORE" or not rules.buildings.has(type):
			return result("该建筑不可放置")
		var definition: Dictionary = rules.buildings[type]
		shape = cmd.shape
		cost = int(definition.cost)
		var allowed_shapes: Array = state.get("shapes", {}).get(type, [])
		if type == "MINE" and allowed_shapes.is_empty() and state.has("mine_shapes"):
			allowed_shapes = state.mine_shapes
		if not allowed_shapes.has(shape) or not cmd.get("anchor") is Vector2i:
			return result("建筑形状或位置无效")
	if not cmd.get("rotation") is int or cmd.rotation < 0 or cmd.rotation > 3 or not cmd.get("mirror") is bool:
		return result("建筑朝向无效")
	var cells := Grid.footprint(rules.shapes[shape], cmd.anchor, cmd.rotation, cmd.mirror)
	if cmd.op == "move":
		var index := index_of(state.buildings, id)
		if index < 0:
			return result("建筑不存在", cells)
		var source: Dictionary = state.buildings[index]
		if source.type != type or source.shape != shape:
			return result("搬迁时不可更换建筑种类或形状", cells)
	var taken := occupied(state, id if cmd.op == "move" else -1)
	for cell in cells:
		if not bounds.has_point(cell):
			return result("建筑超出边界", cells)
		if cmd.op != "debug_build" and not state.dug.has(cell):
			return result("请先挖掘地块", cells)
		if state.terrain.get(cell, 1) == 0:
			return result("黑曜石不可挖掘", cells)
		if taken.has(cell):
			return result("地块已占用或预留", cells)
	var extra := {}
	if is_bp:
		extra = {
			"blueprint_uid": int(bp_item.uid),
			"bp_id": str(bp_item.bp_id),
			"shape": shape,
		}
	elif v3 and type == "MINE":
		var mine_check := Mining.validate_mine_cells(state, cells)
		if not mine_check.ok:
			return result(mine_check.reason, cells)
		extra = {
			"deposit_id": mine_check.deposit_id,
			"ore_cells": mine_check.ore_cells,
			"extractable": mine_check.extractable,
		}
	# Evaluate the final footprint, including all reserved buildings.
	var buildings: Array = state.buildings.duplicate()
	if cmd.op == "move":
		buildings.remove_at(index_of(buildings, id))
	var candidate := {"type": type, "cells": cells}
	var roads := Layout.roads(state.dug, buildings + [candidate], state.orders)
	var affected := []
	for item in Layout.disconnected(buildings, state.orders, roads):
		affected.append_array(item.cells)
	if not Layout.disconnected([candidate], [], roads).is_empty():
		affected.append_array(cells)
		var reason := "新建筑无法到达核心" if cmd.op != "move" else "搬迁后建筑无法到达核心"
		if affected.size() > cells.size():
			reason += "，且会切断已有建筑的通路"
		return result(reason, cells, affected, extra)
	if not affected.is_empty():
		return result("会切断已有建筑的通路", cells, affected, extra)
	if cmd.op == "build" and cost > maxi(0, state.gold):
		return result("可用金币不足", cells, [], extra)
	return result("", cells, [], extra)
