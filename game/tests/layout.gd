extends SceneTree

const Session = preload("res://app/session.gd")
const Layout = preload("res://domain/world/layout.gd")
const Grid = preload("res://domain/world/grid.gd")
const CENTER := Vector2i(12, 10)
const SAMPLES := 128
var failures := 0
var checks := 0


func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func _initialize() -> void:
	var rules: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	var dug := {}
	for y in range(7, 13):
		for x in range(9, 15):
			dug[Vector2i(x, y)] = true
	var core := {"type":"CORE", "cells":Grid.footprint(rules.shapes.SQUARE, Vector2i(11, 9), 0, false)}
	_check(Layout.roads(dug, [core], []).size() == 32, "all initial free cells accessible")
	_boundaries()
	_exits()
	_paths()
	_samples(rules, dug, core)
	print("Layout tests: %d seeds, %d checks, %d failures" % [SAMPLES, checks, failures])
	quit(1 if failures else 0)


func _samples(rules: Dictionary, dug: Dictionary, core: Dictionary) -> void:
	var pairs := {"MINE":{}, "RECRUIT":{}, "DEN":{}}
	var baseline := Layout.generate(rules, 0, dug, core)
	var changed := false
	for n in SAMPLES:
		var board := Layout.generate(rules, n, dug, core)
		var game := Session.new(rules, n)
		var start := game.view()
		_check(board.terrain == start.terrain and board.shapes == start.shapes and board.opening == start.opening,
			"seed must reproduce entire map")
		for cmd in start.opening + [{"op":"recruit", "type":"GOBLIN", "count":2}]:
			cmd.revision = game.view().revision
			_check(game.dispatch(cmd).ok, "opening rejected on seed %d" % n)
		_check(game.view().gold == 46, "opening budget")
		for month in 4:
			_check(game.dispatch({"op":"end", "revision":game.view().revision}).ok, "opening settlement")
		_check(game.view().labor == 6, "workers must arrive in April on seed %d" % n)
		changed = changed or baseline.terrain != board.terrain
		_check(board.terrain.size() == 444 and Layout._has_exits(board.terrain, dug, CENTER),
			"terrain area and two exits")
		_check(board.shapes.CORE == ["SQUARE"] and board.shapes.DEN_L == ["DEN8"], "fixed footprints")
		for kind in pairs:
			var pair: Array = board.shapes[kind]
			_check(pair.size() == 2 and pair[0] != pair[1] and
				pair.any(func(shape): return shape in ["SQUARE", "I", "L"]), "distinct legal pair")
			pairs[kind][pair] = true
		var buildings := [core]
		var free := dug.duplicate()
		for cell in core.cells:
			free.erase(cell)
		_check(board.opening.size() == 2 and board.opening[0].type == "MINE" and
			board.opening[1].type == "RECRUIT", "mine then station")
		for cmd in board.opening:
			var cells := Grid.footprint(rules.shapes[cmd.shape], cmd.anchor, cmd.rotation, cmd.mirror)
			_check(cmd.shape in board.shapes[cmd.type] and free.has_all(cells), "usable footprint")
			for cell in cells:
				free.erase(cell)
			buildings.append({"type":cmd.type, "cells":cells})
			var reachable := Layout.roads(dug, buildings, [])
			_check(Layout.disconnected(buildings, [], reachable).is_empty(), "connected opening")
		for cell in board.terrain:
			if Rect2i(7, 5, 10, 10).has_point(cell):
				_check(not dug.has(cell) and board.terrain[cell] == 1, "soft soil buffer")
			elif Rect2i(5, 3, 14, 14).has_point(cell):
				_check(board.terrain[cell] in [1, 2], "no obsidian in 14x14")
	_check(changed, "terrain varies")
	for kind in pairs:
		_check(pairs[kind].size() == 9, "all nine allowed pairs sampled for " + kind)


func _boundaries() -> void:
	# Exhaust every percentile at every cell, including both ends of each half-open square.
	for y in 20:
		for x in 24:
			var cell := Vector2i(x, y)
			var expected := [10, 55, 35]
			if Rect2i(7, 5, 10, 10).has_point(cell):
				expected = [0, 100, 0]
			elif Rect2i(5, 3, 14, 14).has_point(cell):
				expected = [0, 80, 20]
			elif Rect2i(3, 1, 18, 18).has_point(cell):
				expected = [5, 65, 30]
			var counts := [0, 0, 0]
			for roll in 100:
				counts[Layout._material(cell - CENTER, roll)] += 1
			_check(counts == expected, "incorrect terrain thresholds at " + str(cell))


func _exits() -> void:
	var terrain := {}
	var dug := {CENTER:true}
	for y in range(1, 11):
		terrain[Vector2i(12, y)] = 1
	for x in range(3, 13):
		terrain[Vector2i(x, 1)] = 2
	_check(not Layout._has_exits(terrain, dug, CENTER), "one edge and a corner do not suffice")
	terrain[Vector2i(3, 2)] = 2
	_check(Layout._has_exits(terrain, dug, CENTER), "second distinct edge through hard rock")
	terrain[Vector2i(4, 1)] = 0
	_check(not Layout._has_exits(terrain, dug, CENTER), "isolated edge behind obsidian")


func _paths() -> void:
	var core := {"type":"CORE", "cells":[Vector2i.ZERO]}
	var road := Vector2i.RIGHT
	var bridge := Vector2i(2, 0)
	var far := Vector2i(3, 0)
	var building := {"type":"MINE", "cells":[Vector2i(4, 0)]}
	var reservation := {"type":"DEN", "cells":[bridge]}
	var dug := {Vector2i.ZERO:true, road:true, bridge:true, far:true}
	var buildings := [core, building]
	var orders := [reservation]
	var reached := Layout.roads(dug, buildings, orders)
	_check(reached == {road:true}, "reserved building blocks travel")
	_check(Layout.disconnected(buildings, orders, reached) == [building], "affected existing building")
	_check(Layout.roads(dug, buildings, []).has(far), "cancel opens road")
	var terrain := {Vector2i(1, -1):2, bridge:1, Vector2i(1, 1):1, Vector2i(2, -1):1,
		Vector2i(3, 0):0, Vector2i(4, 0):1, Vector2i(2, 2):1}
	var cells := terrain.keys()
	cells.reverse()
	_check(Layout.dig_cells(cells, terrain, reached) == [Vector2i(1, -1), bridge, Vector2i(1, 1),
		Vector2i(2, -1)], "distance, row order, obsidian and diagonal exclusion")
	var free := {road:true, far:true, Vector2i(5, 0):true}
	Layout.expand_roads(bridge, reached, free)
	_check(reached == Layout.roads(dug, buildings, []), "excavation connects isolated pocket")
	_check(not free.has(far) and free.has(Vector2i(5, 0)), "consume only newly connected cells")
	var blocked := Layout.free_cells(dug, buildings, orders)
	_check(blocked == {road:true, far:true}, "reservations excluded from free tiles")
	var near := Vector2i(8, 9)
	var beyond := Vector2i(8, 6)
	var isolated := {Vector2i(8, 7):true, Vector2i(8, 8):true, Vector2i(9, 9):true}
	var before := isolated.duplicate()
	var roads := {Vector2i(9, 9):true}
	_check(Layout.dig_cells([beyond, near], {beyond:1, near:2}, roads, isolated) == [near, beyond],
		"digging a bridge immediately extends the frontier across previously isolated tiles")
	_check(isolated == before and roads == {Vector2i(9, 9):true}, "pure excavation preview")
