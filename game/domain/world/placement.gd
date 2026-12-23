extends RefCounted
## Dig and building placement checks. Session commits only after these previews succeed.

const Grid = preload("res://domain/world/grid.gd")
const Layout = preload("res://domain/world/layout.gd")


static func result(reason := "", cells: Array = [], affected: Array = []) -> Dictionary:
	return {"ok": reason.is_empty(), "reason": reason, "cells": cells, "affected": affected}


static func occupied(state: Dictionary, except_id := -1) -> Dictionary:
	var taken := {}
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
	var cells := Grid.dig_cells(cmd.a, cmd.b, state.dug, occupied(state))
	if cells.is_empty():
		return result("此处已挖掘或已排队")
	if cmd.a == cmd.b and state.terrain[cmd.a] == 0:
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
	if not cmd.get("type") is String or not cmd.get("shape") is String:
		return result("缺少建筑类型或形状")
	var type: String = cmd.type
	if type == "CORE" or not rules.buildings.has(type):
		return result("该建筑不可放置")
	var definition: Dictionary = rules.buildings[type]
	var shape: String = cmd.shape
	if not state.shapes[type].has(shape) or not cmd.get("anchor") is Vector2i:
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
		return result(reason, cells, affected)
	if not affected.is_empty():
		return result("会切断已有建筑的通路", cells, affected)
	if cmd.op == "build" and int(definition.cost) > maxi(0, state.gold):
		return result("可用金币不足", cells)
	return result("", cells)
