extends RefCounted
## Dig and building placement checks. Session commits only after these previews succeed.
const Copy = preload("res://copy.gd")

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
		return result(Copy.t(Copy.PLACE_DIG_COORDS_MISSING))
	if not bounds.has_point(cmd.a) or not bounds.has_point(cmd.b):
		return result(Copy.t(Copy.PLACE_DIG_OUT_OF_MAP))
	if cmd.a == cmd.b and site_cells(state).has(cmd.a):
		return result(Copy.t(Copy.PLACE_DIG_SITE_BLOCKED), [cmd.a])
	var cells := Grid.dig_cells(cmd.a, cmd.b, state.dug, occupied(state))
	if cells.is_empty():
		return result(Copy.t(Copy.PLACE_ALREADY_DUG_OR_QUEUED))
	if cmd.a == cmd.b and state.terrain.get(cmd.a, 0) == 0:
		return result(Copy.t(Copy.PLACE_OBSIDIAN_BLOCKED), cells)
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
		return result(Copy.t(Copy.PLACE_DIG_NEED_FRONTIER), cells)
	return result("", connected)


static func preview_place(state: Dictionary, rules: Dictionary, bounds: Rect2i, cmd: Dictionary, id: int) -> Dictionary:
	var v3 := is_v003(state, rules)
	if v3 and cmd.get("op", "") == "move":
		return result(Copy.t(Copy.PLACE_MOVE_REMOVED))
	if not cmd.get("type") is String:
		return result(Copy.t(Copy.PLACE_BUILD_ARGS_MISSING))
	var type: String = cmd.type
	var is_bp := v3 and type == "BLUEPRINT"
	var shape := ""
	var cost := 0
	var bp_item := {}
	if is_bp:
		if not cmd.get("blueprint_uid") is int:
			return result(Copy.t(Copy.PLACE_PICK_BLUEPRINT))
		bp_item = Blueprints.find_owned(state, int(cmd.blueprint_uid))
		if bp_item.is_empty():
			return result(Copy.t(Copy.PLACE_BLUEPRINT_MISSING))
		if str(bp_item.get("status", "")) != "available":
			return result(Copy.t(Copy.PLACE_BLUEPRINT_USED))
		shape = str(bp_item.shape)
		cost = int(bp_item.cost)
		if not rules.shapes.has(shape) or not cmd.get("anchor") is Vector2i:
			return result(Copy.t(Copy.PLACE_SHAPE_OR_POS_INVALID))
	else:
		if not cmd.get("shape") is String:
			return result(Copy.t(Copy.PLACE_BUILD_ARGS_MISSING))
		if type == "CORE" or not rules.buildings.has(type):
			return result(Copy.t(Copy.PLACE_BUILDING_FORBIDDEN))
		var definition: Dictionary = rules.buildings[type]
		shape = cmd.shape
		cost = int(definition.cost)
		var allowed_shapes: Array = state.get("shapes", {}).get(type, [])
		if type == "MINE" and allowed_shapes.is_empty() and state.has("mine_shapes"):
			allowed_shapes = state.mine_shapes
		if not allowed_shapes.has(shape) or not cmd.get("anchor") is Vector2i:
			return result(Copy.t(Copy.PLACE_SHAPE_OR_POS_INVALID))
	if not cmd.get("rotation") is int or cmd.rotation < 0 or cmd.rotation > 3 or not cmd.get("mirror") is bool:
		return result(Copy.t(Copy.PLACE_ROTATION_INVALID))
	var cells := Grid.footprint(rules.shapes[shape], cmd.anchor, cmd.rotation, cmd.mirror)
	if cmd.op == "move":
		var index := index_of(state.buildings, id)
		if index < 0:
			return result(Copy.t(Copy.BUILDING_MISSING), cells)
		var source: Dictionary = state.buildings[index]
		if source.type != type or source.shape != shape:
			return result(Copy.t(Copy.PLACE_MOVE_TYPE_LOCKED), cells)
	var taken := occupied(state, id if cmd.op == "move" else -1)
	for cell in cells:
		if not bounds.has_point(cell):
			return result(Copy.t(Copy.PLACE_OUT_OF_BOUNDS), cells)
		if cmd.op != "debug_build" and not state.dug.has(cell):
			return result(Copy.t(Copy.PLACE_NEED_DUG_CELL), cells)
		if state.terrain.get(cell, 1) == 0:
			return result(Copy.t(Copy.PLACE_OBSIDIAN_BLOCKED), cells)
		if taken.has(cell):
			return result(Copy.t(Copy.PLACE_CELL_OCCUPIED), cells)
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
		var reason := Copy.t(Copy.PLACE_NEW_UNREACHABLE) if cmd.op != "move" else Copy.t(Copy.PLACE_MOVE_UNREACHABLE)
		if affected.size() > cells.size():
			reason += Copy.t(Copy.PLACE_CUTS_PATH_SUFFIX)
		return result(reason, cells, affected, extra)
	if not affected.is_empty():
		return result(Copy.t(Copy.PLACE_CUTS_PATH), cells, affected, extra)
	if cmd.op == "build" and cost > maxi(0, state.gold):
		return result(Copy.t(Copy.GOLD_NOT_ENOUGH), cells, [], extra)
	return result("", cells, [], extra)
