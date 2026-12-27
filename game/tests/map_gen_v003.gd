extends SceneTree
## Phase 2 tests: 48x48 v0.0.3 map generator across 100 seeds.
## Verifies all hard invariants in baseline §1.1, §1.2, §3, and §5.1, plus Web/WASM speed target.

const MapGen = preload("res://domain/world/map_gen.gd")
const Layout = preload("res://domain/world/layout.gd")
const Grid = preload("res://domain/world/grid.gd")

const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

var checks := 0
var failures := 0
var rules: Dictionary


func _initialize() -> void:
	rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	_test_determinism()
	_test_hundred_seeds()
	print("Phase 2 map_gen_v003 checks: %d, failures: %d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func _test_determinism() -> void:
	var a := MapGen.generate(rules, 42)
	var b := MapGen.generate(rules, 42)
	_check(a.ok and b.ok, "seed 42 generates successfully")
	_check(a.mine_shapes == b.mine_shapes, "determinism: mine_shapes identical")
	_check(a.ore == b.ore, "determinism: ore cells and amounts identical")
	_check(a.terrain == b.terrain, "determinism: terrain identical")
	_check(a.sites.size() == b.sites.size() and a.sites[0].anchor == b.sites[0].anchor and a.sites[10].anchor == b.sites[10].anchor,
		"determinism: sites identical")


func _test_hundred_seeds() -> void:
	var g: Dictionary = rules.globals
	var sx := int(g.START_DUG_X)
	var sy := int(g.START_DUG_Y)
	var sw := int(g.START_DUG_W)
	var sh := int(g.START_DUG_H)
	var cx := int(g.CORE_X)
	var cy := int(g.CORE_Y)

	var core_clearance := {}
	for dy in 2:
		for dx in 2:
			var cc := Vector2i(cx + dx, cy + dy)
			core_clearance[cc] = true
			for d in DIRS:
				core_clearance[cc + d] = true

	var total_ms := 0.0
	var max_ms := 0.0
	var warm_ms := 0.0
	var ring_mid_counts := [0, 0, 0] # obsidian, soil, rock (rings 4..12)
	var ring_far_counts := [0, 0, 0] # obsidian, soil, rock (rings >= 13)
	var blueprint_groups := {}
	var all_ok := true

	const SEED_COUNT := 100
	for seed_val in range(1, SEED_COUNT + 1):
		var m := MapGen.generate(rules, seed_val)
		if not m.ok:
			all_ok = false
			_check(false, "seed %d failed: %s" % [seed_val, str(m.get("reason", ""))])
			continue
		var dt := float(m.metrics.elapsed_ms)
		total_ms += dt
		if seed_val > 1:
			warm_ms += dt
			max_ms = maxf(max_ms, dt)
		blueprint_groups[",".join(m.mine_shapes)] = true

		# 1. Blueprints & deposits (3 shapes, 4 deposits = 3+3+6+7 = 19 ore cells, total 799 gold).
		var total_ore := 0
		for c in m.ore:
			total_ore += int(m.ore[c])
		if m.mine_shapes.size() != 3 or m.deposits.size() != 4 or m.ore.size() != 19 or total_ore != 799:
			all_ok = false
			_check(false, "seed %d: invalid deposits/ore count (%d cells, %d gold)" % [seed_val, m.ore.size(), total_ore])
			continue

		# 2. Every deposit is strictly 4-neighbor connected & starter deposits respect core clearance.
		for dep in m.deposits:
			if not _is_4_connected(dep.cells):
				all_ok = false
				_check(false, "seed %d: deposit %s not 4-connected" % [seed_val, dep.id])
			if dep.kind == "start":
				for c in dep.cells:
					if core_clearance.has(c) or c.x < sx or c.x >= sx + sw or c.y < sy or c.y >= sy + sh:
						all_ok = false
						_check(false, "seed %d: start deposit cell %s violates start/core clearance" % [seed_val, str(c)])

		# 3. Verify opening witness: all 3 blueprints have a valid simultaneous 2-mine + 2x3 barracks layout with roads & exit!
		var core_cells := [Vector2i(cx, cy), Vector2i(cx + 1, cy), Vector2i(cx, cy + 1), Vector2i(cx + 1, cy + 1)]
		var start_dug := {}
		for y in range(sy, sy + sh):
			for x in range(sx, sx + sw):
				start_dug[Vector2i(x, y)] = true
		for bp in m.mine_shapes:
			var plan: Dictionary = m.opening_witness.plans[bp]
			var buildings := [
				{"type": "CORE", "cells": core_cells},
				{"type": "MINE", "cells": plan.first},
				{"type": "MINE", "cells": plan.second},
				{"type": "BARRACKS", "cells": plan.barracks},
			]
			# No overlap & no core clearance violation for starter mines.
			var used := {}
			var overlap := false
			for b in buildings:
				for c in b.cells:
					if used.has(c):
						overlap = true
					used[c] = true
			for c in plan.first + plan.second:
				if core_clearance.has(c):
					overlap = true
			var roads := Layout.roads(start_dug, buildings, [])
			var iso := Layout.disconnected(buildings, [], roads)
			if overlap or not iso.is_empty():
				all_ok = false
				_check(false, "seed %d bp %s: opening witness invalid" % [seed_val, bp])

		# 4. Outer caves: backfill 2..4 cells, none on ore, cave connected, room gap >= 1.
		if m.caves.size() != 2:
			all_ok = false
			_check(false, "seed %d: expected 2 caves" % seed_val)
			continue
		for cave in m.caves:
			var fill_n: int = cave.fill_cells.size()
			if fill_n < 2 or fill_n > 4 or not _is_4_connected(cave.cells):
				all_ok = false
				_check(false, "seed %d cave %s: invalid backfill (%d) or disconnected" % [seed_val, cave.id, fill_n])
			for fc in cave.fill_cells:
				if m.ore.has(fc) or not (int(m.terrain.get(fc, 0)) in [1, 2]):
					all_ok = false
					_check(false, "seed %d cave %s: backfill hit ore or invalid terrain" % [seed_val, cave.id])

		# Gap between two outer cave rooms >= 1 (Chebyshev distance >= 2).
		if _min_chebyshev_gap(m.caves[0].room_cells, m.caves[1].room_cells) < 1:
			all_ok = false
			_check(false, "seed %d: outer cave rooms gap < 1" % seed_val)

		# 5. Sites: 11 sites, quota [3, 4, 4], start buffer >= 3, mine-site gap >= 3, site-site gap >= 2.
		if m.sites.size() != 11 or m.metrics.band_counts != [3, 4, 4]:
			all_ok = false
			_check(false, "seed %d: invalid sites/bands %s" % [seed_val, str(m.metrics.band_counts)])
			continue
		var all_room_cells: Array = m.caves[0].room_cells + m.caves[1].room_cells
		for i in m.sites.size():
			var sa: Dictionary = m.sites[i]
			for c in sa.cells:
				var ring := maxi(0, maxi(maxi(sx - c.x, c.x - (sx + sw - 1)), maxi(sy - c.y, c.y - (sy + sh - 1))))
				if ring <= 3:
					all_ok = false
					_check(false, "seed %d: site %s inside start buffer" % [seed_val, sa.id])
			if _min_chebyshev_gap(sa.cells, all_room_cells) < 3:
				all_ok = false
				_check(false, "seed %d: site %s within 3 cells of outer cave" % [seed_val, sa.id])
			for j in range(i + 1, m.sites.size()):
				if _min_chebyshev_gap(sa.cells, m.sites[j].cells) < 2:
					all_ok = false
					_check(false, "seed %d: sites %s and %s gap < 2" % [seed_val, sa.id, m.sites[j].id])

		# 6. Independent opening-map shortest-path verification (all 60 non-core starter cells open).
		var map_w := int(rules.globals.MAP_W)
		var map_h := int(rules.globals.MAP_H)
		var indep_work_dist := _independent_opening_dist(m, map_w, map_h, sx, sy, sw, sh, cx, cy)
		var indep_bands := [0, 0, 0]
		for sa in m.sites:
			var best := 999999
			for c in sa.cells:
				for dir: Vector2i in DIRS:
					var n: Vector2i = c + dir
					if n.x >= 0 and n.x < map_w and n.y >= 0 and n.y < map_h:
						best = mini(best, indep_work_dist[n.y * map_w + n.x])
			if best != int(sa.work_cost) or best < 8 or best > 34:
				all_ok = false
				_check(false, "seed %d site %s: independent opening work=%d != reported=%d" % [seed_val, sa.id, best, int(sa.work_cost)])
			indep_bands[0 if best <= 14 else (1 if best <= 22 else 2)] += 1
		if indep_bands != [3, 4, 4]:
			all_ok = false
			_check(false, "seed %d: independent opening bands=%s != [3,4,4]" % [seed_val, str(indep_bands)])

		# Metrics check: digs [8..10, 10..14], near mine work <= 12, independent site work in [8..12].
		var met: Dictionary = m.metrics
		if not (met.near_mine_digs >= 8 and met.near_mine_digs <= 10 and met.far_mine_digs >= 10 and met.far_mine_digs <= 14):
			all_ok = false
			_check(false, "seed %d: cave dig distances out of range (%d, %d)" % [seed_val, met.near_mine_digs, met.far_mine_digs])
		if met.near_mine_work > 12 or met.independent_site_work < 8 or met.independent_site_work > 12:
			all_ok = false
			_check(false, "seed %d: early branch work out of range (mine=%d, site=%d)" % [seed_val, met.near_mine_work, met.independent_site_work])

		# 7. Buffer ring 1..3 normal undug terrain must be 100% soil; tally ring 4..12 & 13+ stats.
		var site_set := {}
		for sa in m.sites:
			for c in sa.cells:
				site_set[c] = true
		var backfill_set := {}
		for cave in m.caves:
			for fc in cave.fill_cells:
				backfill_set[fc] = true
		for cell in m.terrain:
			if site_set.has(cell) or backfill_set.has(cell):
				continue
			var mat := int(m.terrain[cell])
			var ring := maxi(0, maxi(maxi(sx - cell.x, cell.x - (sx + sw - 1)), maxi(sy - cell.y, cell.y - (sy + sh - 1))))
			if ring >= 1 and ring <= 3:
				if mat != 1:
					all_ok = false
					_check(false, "seed %d: buffer ring cell %s is not soil (%d)" % [seed_val, str(cell), mat])
			elif ring <= 12:
				ring_mid_counts[mat] += 1
			else:
				ring_far_counts[mat] += 1

	var avg_warm := warm_ms / float(SEED_COUNT - 1)
	print("100 seeds generated: avg_warm=%.2f ms, max_warm=%.2f ms, total=%.1f ms, blueprint_groups=%d" % [
		avg_warm, max_ms, total_ms, blueprint_groups.size()
	])
	_check(all_ok, "all 100 seeds pass every hard invariant in §5.1")
	_check(avg_warm < 15.0, "average warm map generation < 15ms (actual: %.2f ms)" % avg_warm)
	_check(blueprint_groups.size() == 5, "all 5 compatible 3-blueprint groups appear across 100 seeds (got %d)" % blueprint_groups.size())

	# Verify 3-ring geological ratios statistically across 100 seeds.
	var mid_tot := float(ring_mid_counts[0] + ring_mid_counts[1] + ring_mid_counts[2])
	var far_tot := float(ring_far_counts[0] + ring_far_counts[1] + ring_far_counts[2])
	var mid_soil := float(ring_mid_counts[1]) / mid_tot
	var mid_rock := float(ring_mid_counts[2]) / mid_tot
	var mid_obs := float(ring_mid_counts[0]) / mid_tot
	var far_soil := float(ring_far_counts[1]) / far_tot
	var far_rock := float(ring_far_counts[2]) / far_tot
	var far_obs := float(ring_far_counts[0]) / far_tot
	print("Geology rings 4..12: soil=%.1f%% rock=%.1f%% obs=%.1f%% (target 80/18/2)" % [mid_soil * 100, mid_rock * 100, mid_obs * 100])
	print("Geology rings 13+:   soil=%.1f%% rock=%.1f%% obs=%.1f%% (target 65/28/7)" % [far_soil * 100, far_rock * 100, far_obs * 100])
	_check(absf(mid_soil - 0.80) < 0.03 and absf(mid_rock - 0.18) < 0.03 and absf(mid_obs - 0.02) < 0.015,
		"rings 4..12 geology matches 80/18/2 target")
	_check(absf(far_soil - 0.65) < 0.03 and absf(far_rock - 0.28) < 0.03 and absf(far_obs - 0.07) < 0.02,
		"rings 13+ geology matches 65/28/7 target")


func _is_4_connected(cells: Array) -> bool:
	if cells.is_empty():
		return false
	var set := {}
	for c in cells:
		set[c] = true
	var visited := {cells[0]: true}
	var q: Array = [cells[0]]
	var head := 0
	while head < q.size():
		var cur: Vector2i = q[head]
		head += 1
		for d in DIRS:
			var n: Vector2i = cur + d
			if set.has(n) and not visited.has(n):
				visited[n] = true
				q.append(n)
	return visited.size() == set.size()


func _min_chebyshev_gap(a_cells: Array, b_cells: Array) -> int:
	# Edge-to-edge empty cells strictly between a and b: Chebyshev(a,b) - 1.
	var best := 999999
	for a in a_cells:
		for b in b_cells:
			best = mini(best, maxi(absi(a.x - b.x), absi(a.y - b.y)) - 1)
	return best


func _independent_opening_dist(m: Dictionary, w: int, h: int, sx: int, sy: int, sw: int, sh: int, cx: int, cy: int) -> PackedInt32Array:
	var INF := 999999
	var dist := PackedInt32Array()
	dist.resize(w * h)
	dist.fill(INF)
	var site_block := {}
	for sa in m.sites:
		for c in sa.cells:
			site_block[c] = true
	var buckets: Array = [[], [], []]
	var pending := 0
	for y in range(sy, sy + sh):
		for x in range(sx, sx + sw):
			if x >= cx and x < cx + 2 and y >= cy and y < cy + 2:
				continue
			var idx := y * w + x
			dist[idx] = 0
			buckets[0].append(idx)
			pending += 1
	var cur := 0
	while pending > 0:
		var b: Array = buckets[cur % 3]
		if b.is_empty():
			cur += 1
			continue
		buckets[cur % 3] = []
		pending -= b.size()
		for idx_v in b:
			var idx: int = idx_v
			if dist[idx] != cur:
				continue
			var x := idx % w
			var y := idx / w
			for dir: Vector2i in DIRS:
				var nx: int = x + dir.x
				var ny: int = y + dir.y
				if nx < 0 or nx >= w or ny < 0 or ny >= h:
					continue
				if nx >= cx and nx < cx + 2 and ny >= cy and ny < cy + 2:
					continue
				var ncell := Vector2i(nx, ny)
				if site_block.has(ncell):
					continue
				var step := 0
				if not m.dug.has(ncell):
					var mat := int(m.terrain.get(ncell, 0))
					if mat == 0:
						continue
					step = mat
				var nidx := ny * w + nx
				var nd := cur + step
				if nd < dist[nidx]:
					dist[nidx] = nd
					buckets[nd % 3].append(nidx)
					pending += 1
		cur += 1
	return dist
