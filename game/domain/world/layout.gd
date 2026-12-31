extends RefCounted
const Copy = preload("res://copy.gd")

const Grid = preload("res://domain/world/grid.gd")
const DIRECTIONS := [Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.DOWN]
const EXIT_RADIUS := 9
# Radius, cumulative soft percentage, cumulative diggable percentage.
const LAYERS := [[5, 100, 100], [7, 80, 100], [EXIT_RADIUS, 65, 95], [2147483647, 55, 90]]
const EASY_SHAPES := ["SQUARE", "I", "L"]


static func adjacent(cell: Vector2i, reachable: Dictionary) -> bool:
	for direction in DIRECTIONS:
		if reachable.has(cell + direction):
			return true
	return false


static func free_cells(dug: Dictionary, buildings: Array, orders: Array) -> Dictionary:
	var free := dug.duplicate()
	for item in buildings + orders:
		if item.type != "DIG":
			for cell in item.cells:
				free.erase(cell)
	return free


# Start from every edge of the core. Never route through a building or a reservation.
static func roads(dug: Dictionary, buildings: Array, orders: Array) -> Dictionary:
	var free := free_cells(dug, buildings, orders)
	var sources: Array = []
	for item in buildings:
		if item.type == "CORE":
			sources.append_array(item.cells)
	var reached := {}
	_flood(sources, reached, free)
	return reached


# The caller has checked adjacency and completed excavation. Consume newly reached
# cells from the scratch set of passable tiles, including any isolated pockets.
static func expand_roads(cell: Vector2i, reachable: Dictionary, free: Dictionary) -> void:
	free.erase(cell)
	reachable[cell] = true
	_flood([cell], reachable, free)


static func _flood(sources: Array, reached: Dictionary, free: Dictionary) -> void:
	var index := 0
	while index < sources.size():
		var cell: Vector2i = sources[index]
		index += 1
		for direction in DIRECTIONS:
			var neighbor: Vector2i = cell + direction
			if not reached.has(neighbor) and free.erase(neighbor):
				reached[neighbor] = true
				sources.append(neighbor)


static func disconnected(buildings: Array, orders: Array, reachable: Dictionary) -> Array:
	var isolated := []
	for item in buildings + orders:
		if item.type in ["CORE", "DIG"]:
			continue
		if not item.cells.any(func(cell): return adjacent(cell, reachable)):
			isolated.append(item)
	return isolated


# Multi-source BFS with a stable map order inside each distance layer.
static func dig_cells(cells: Array, terrain: Dictionary, reachable: Dictionary, free: Dictionary = {}) -> Array:
	var pending := {}
	var frontier := []
	for cell in cells:
		if not terrain.get(cell, 0):
			continue
		if adjacent(cell, reachable):
			frontier.append(cell)
		else:
			pending[cell] = true
	var result := []
	var passable := free.duplicate()
	var reached := reachable.duplicate()
	while not frontier.is_empty():
		frontier.sort_custom(func(a, b): return a.x < b.x if a.y == b.y else a.y < b.y)
		result.append_array(frontier)
		# Already-dug pockets joined by this layer are roads immediately. Append
		# them to the BFS frontier only, never to the list of excavation orders.
		if not passable.is_empty() and not pending.is_empty():
			_flood(frontier, reached, passable)
		var following := []
		for cell in frontier:
			for direction in DIRECTIONS:
				var neighbor: Vector2i = cell + direction
				if pending.erase(neighbor):
					following.append(neighbor)
		frontier = following
	return result


static func generate(rules: Dictionary, seed_value: int, dug: Dictionary, core: Dictionary) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var shapes := {}
	var opening := []
	while opening.is_empty():
		for kind in rules.buildings:
			var pool: Array = rules.buildings[kind].shapes
			shapes[kind] = _pair(pool, rng) if kind in ["MINE", "DEN", "RECRUIT"] else pool.duplicate()
			if shapes[kind].is_empty():
				push_error(Copy.t(Copy.LAYOUT_NO_SHAPE_COMBO) + kind)
				return {}
		opening = _opening(rules, shapes, dug, [core])
	var g: Dictionary = rules.globals
	var center := Vector2i(int(g.CORE_X) + 1, int(g.CORE_Y) + 1)
	var terrain := {}
	while true:
		for y in int(g.MAP_H):
			for x in int(g.MAP_W):
				var cell := Vector2i(x, y)
				if not dug.has(cell):
					terrain[cell] = _material(cell - center, rng.randi_range(0, 99))
		if _has_exits(terrain, dug, center):
			break
	return {"shapes": shapes, "opening": opening, "terrain": terrain}


static func _pair(pool: Array, rng: RandomNumberGenerator) -> Array:
	var pairs := []
	for i in pool.size():
		for j in range(i + 1, pool.size()):
			if pool[i] in EASY_SHAPES or pool[j] in EASY_SHAPES:
				pairs.append([pool[i], pool[j]])
	return [] if pairs.is_empty() else pairs[rng.randi_range(0, pairs.size() - 1)]


# Search for a legal placement witness using the same transformed cells and roads as play.
static func _opening(rules: Dictionary, shapes: Dictionary, dug: Dictionary, buildings: Array) -> Array:
	var kind := "MINE" if buildings.size() == 1 else "RECRUIT"
	var free := free_cells(dug, buildings, [])
	for shape in shapes[kind]:
		for mirror in [false, true]:
			for rotation in 4:
				for anchor in dug:
					var cells := Grid.footprint(rules.shapes[shape], anchor, rotation, mirror)
					if not free.has_all(cells):
						continue
					var placed := buildings + [{"type": kind, "cells": cells}]
					if not disconnected(placed, [], roads(dug, placed, [])).is_empty():
						continue
					var cmd := {"op":"build", "type":kind, "anchor":anchor, "shape":shape,
						"rotation":rotation, "mirror":mirror}
					if kind == "RECRUIT":
						return [cmd]
					var station := _opening(rules, shapes, dug, placed)
					if not station.is_empty():
						return [cmd] + station
	return []


# Offsets are relative to the grid intersection at the center of the 2x2 core.
static func _material(offset: Vector2i, roll: int) -> int:
	var radius := maxi(maxi(-offset.x, offset.x + 1), maxi(-offset.y, offset.y + 1))
	for layer in LAYERS:
		if radius <= layer[0]:
			if roll < layer[1]:
				return 1
			return 2 if roll < layer[2] else 0
	return 0


static func _has_exits(terrain: Dictionary, dug: Dictionary, center: Vector2i) -> bool:
	var low := -EXIT_RADIUS
	var high := EXIT_RADIUS - 1
	var queue := dug.keys()
	var visited := dug.duplicate()
	var sides := {}
	var index := 0
	while index < queue.size():
		var cell: Vector2i = queue[index]
		index += 1
		var p := cell - center
		if p.x in [low, high] and p.y > low and p.y < high:
			sides[Vector2i(signi(p.x), 0)] = true
		if p.y in [low, high] and p.x > low and p.x < high:
			sides[Vector2i(0, signi(p.y))] = true
		if sides.size() >= 2:
			return true
		for direction in DIRECTIONS:
			var neighbor: Vector2i = cell + direction
			if not visited.has(neighbor) and terrain.get(neighbor, 0):
				visited[neighbor] = true
				queue.append(neighbor)
	return false
