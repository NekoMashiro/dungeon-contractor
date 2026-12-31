extends RefCounted
## Deterministic 48x48 v0.0.3 map generator.
const Copy = preload("res://copy.gd")
## Static small-table caching + 64-bit bitmask opening & backfill checks + O(V) 0-1-2 bucket shortest paths.

const Grid = preload("res://domain/world/grid.gd")

const CELL_OBSIDIAN := 0
const CELL_SOIL := 1
const CELL_ROCK := 2
const CELL_START := 3
const CELL_CORE := 4
const CELL_CAVE := 5
const CELL_SITE := 6

const INF_DIST := 999999
const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const SITE_QUOTA := [3, 4, 4] # 3 near (8..14), 4 mid (15..22), 4 far (23..34)
const BAND_NAMES := ["near", "mid", "far"]
const START_BUFFER := 3
const MINE_SITE_GAP := 3
const SITE_GAP := 2
const CLUSTER_RADIUS := 5

# Local 7x8 bitmask box for outer cave backfill (coords shifted by +1,+1 so rim [-1..5, -1..6] fits in [0..6, 0..7]).
const CAVE_BOX_W := 7
const CAVE_BOX_H := 8

# Static caches shared across runs.
static var _opening_cache := {}
static var _shape_outer_cache := {}
static var _outer_cache := {}
static var _ring_cache := {}


static func generate(rules: Dictionary, seed_value: int) -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var g: Dictionary = rules.globals
	var w := int(g.MAP_W)
	var h := int(g.MAP_H)
	var start_x := int(g.START_DUG_X)
	var start_y := int(g.START_DUG_Y)
	var start_w := int(g.START_DUG_W)
	var start_h := int(g.START_DUG_H)
	var core_x := int(g.CORE_X)
	var core_y := int(g.CORE_Y)

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	# Stage A & B: Lock 3 compatible mine shapes first; never redraw blueprints on outer retries.
	var opening := _generate_opening(rules, rng, start_x, start_y, start_w, start_h, core_x, core_y)
	if not opening.ok:
		return {"ok": false, "reason": opening.reason}

	var mine_shapes: Array = opening.blueprints
	var exits_mask := PackedByteArray()
	exits_mask.resize(w * h)
	for exit_cell in opening.exits:
		var ec: Vector2i = exit_cell
		exits_mask[ec.y * w + ec.x] = 1

	var start_sources: Array[int] = []
	for y in range(start_y, start_y + start_h):
		for x in range(start_x, start_x + start_w):
			if x >= core_x and x < core_x + 2 and y >= core_y and y < core_y + 2:
				continue
			start_sources.append(y * w + x)

	var templates_6 := _outer_templates(rules, mine_shapes, 6)
	var templates_7 := _outer_templates(rules, mine_shapes, 7)
	if templates_6.is_empty() or templates_7.is_empty():
		return {"ok": false, "reason": Copy.t(Copy.MAP_OUTER_DEPOSIT_FAILED)}

	var ring_meta := _get_ring_table(w, h, start_x, start_y, start_w, start_h, core_x, core_y)
	var cell_kind_base: PackedByteArray = ring_meta.base
	var cell_ring: PackedByteArray = ring_meta.ring

	# Stage C & D: Outer caves + backfill + 3-ring geology + 11 sites + unified verification.
	for _attempt in 1000:
		var grid := _sample_base_grid(w * h, cell_kind_base, cell_ring, rng)
		var dirs := [0, 1, 2, 3]
		_shuffle(dirs, rng)
		var sizes := [6, 7]
		if rng.randi_range(0, 1) == 1:
			sizes = [7, 6]

		var caves_info: Array = []
		var all_room_mask := PackedByteArray()
		all_room_mask.resize(w * h)
		var corridors: Array = []
		var outer_ok := true

		for c_idx in 2:
			var turns: int = dirs[c_idx]
			var dep_size: int = sizes[c_idx]
			var depth := rng.randi_range(8, 10) if c_idx == 0 else rng.randi_range(10, 12)
			var tmpl_list: Array = templates_6 if dep_size == 6 else templates_7
			var tmpl: Dictionary = tmpl_list[rng.randi_range(0, tmpl_list.size() - 1)]
			var left := start_x + start_w + depth + 1
			var row := rng.randi_range(start_y, start_y + start_h - 1)
			var entrance_row: int = tmpl.entrance_row

			# Map room cells to world & check bounds + separation in one pass.
			var room_world: Array[Vector2i] = []
			var oob := false
			for loc in tmpl.room_local:
				var raw := Vector2i(left + int(loc.x), row - entrance_row + int(loc.y))
				var wc := _rotate_map(raw, turns, w - 1)
				if wc.x < 1 or wc.x >= w - 1 or wc.y < 1 or wc.y >= h - 1:
					oob = true
					break
				room_world.append(wc)
			if oob or not _room_separated_fast(room_world, all_room_mask, grid, w, h):
				outer_ok = false
				break

			# Bitmask backfill directly in local 7x8 coordinates (zero Dictionary BFS).
			var fill_mask := _pick_backfill_mask(tmpl, rng)
			if fill_mask == 0:
				outer_ok = false
				break

			var dep_world: Array[Vector2i] = []
			for loc in tmpl.cells:
				dep_world.append(_rotate_map(Vector2i(left + int(loc.x), row - entrance_row + int(loc.y)), turns, w - 1))

			var cave_world: Array[Vector2i] = []
			var fill_world: Array[Vector2i] = []
			for i in tmpl.room_local.size():
				var loc: Vector2i = tmpl.room_local[i]
				var wc: Vector2i = room_world[i]
				var widx := wc.y * w + wc.x
				all_room_mask[widx] = 1
				var lbit := (loc.y + 1) * CAVE_BOX_W + (loc.x + 1)
				if (fill_mask & (1 << lbit)) != 0:
					grid[widx] = CELL_SOIL if rng.randi_range(0, 1) == 0 else CELL_ROCK
					fill_world.append(wc)
				else:
					grid[widx] = CELL_CAVE
					cave_world.append(wc)

			var gate := _rotate_map(Vector2i(left - 1, row), turns, w - 1)
			var route: Array[Vector2i] = []
			for rx in range(start_x + start_w, left - 1):
				route.append(_rotate_map(Vector2i(rx, row), turns, w - 1))

			caves_info.append({
				"size": dep_size,
				"deposit_cells": dep_world,
				"room_cells": room_world,
				"cave_cells": cave_world,
				"fill_cells": fill_world,
				"gate": gate,
				"route": route,
			})
			corridors.append(route)

		if not outer_ok:
			continue

		var corridor_hit := false
		for route in corridors:
			for rc in route:
				if all_room_mask[rc.y * w + rc.x] == 1:
					corridor_hit = true
					break
			if corridor_hit:
				break
		if corridor_hit:
			continue

		# Independent near exploration branch in a third sector (not behind either mine).
		var site_x := start_x + start_w + rng.randi_range(8, 10)
		var site_row := rng.randi_range(start_y, start_y + start_h - 2)
		var near_cells: Array[Vector2i] = []
		var near_min := Vector2i(w, h)
		for dy in 2:
			for dx in 2:
				var sc := _rotate_map(Vector2i(site_x + dx, site_row + dy), dirs[2], w - 1)
				near_cells.append(sc)
				near_min = near_min.min(sc)
		if near_min.x < 1 or near_min.y < 1 or near_min.x + 1 >= w - 1 or near_min.y + 1 >= h - 1:
			continue

		var near_route: Array[Vector2i] = []
		for rx in range(start_x + start_w, site_x):
			near_route.append(_rotate_map(Vector2i(rx, site_row), dirs[2], w - 1))

		# Fast pre-check on the two early branches BEFORE building mine buffer or running BFS!
		if not _route_within_work(corridors[0], grid, exits_mask, w, 12):
			continue
		if not _route_within_work(near_route, grid, exits_mask, w, 12):
			continue

		var mine_site_buf := PackedByteArray()
		mine_site_buf.resize(w * h)
		for ci in caves_info:
			for rc in ci.room_cells:
				var rcx: int = rc.x
				var rcy: int = rc.y
				var y0 := maxi(0, rcy - MINE_SITE_GAP)
				var y1 := mini(h - 1, rcy + MINE_SITE_GAP)
				var x0 := maxi(0, rcx - MINE_SITE_GAP)
				var x1 := mini(w - 1, rcx + MINE_SITE_GAP)
				for by in range(y0, y1 + 1):
					var row_off := by * w
					for bx in range(x0, x1 + 1):
						mine_site_buf[row_off + bx] = 1

		var near_bad := false
		for sc in near_cells:
			if mine_site_buf[sc.y * w + sc.x] == 1:
				near_bad = true
				break
		if not near_bad:
			for rc in near_route:
				if all_room_mask[rc.y * w + rc.x] == 1:
					near_bad = true
					break
		if near_bad:
			continue

		# Pick remaining 10 sites (total 11: 3 near, 4 mid, 4 far).
		var site_anchors := _pick_sites(
			rng, grid, w, h, start_x, start_y, start_w, start_h,
			start_sources, exits_mask, mine_site_buf,
			near_min, [corridors[0], corridors[1], near_route]
		)
		if site_anchors.size() != 11:
			continue

		# Stamp all 11 2x2 sites as obstacles before unified final verification.
		for anchor in site_anchors:
			var ay := anchor.y
			var ax := anchor.x
			grid[ay * w + ax] = CELL_SITE
			grid[ay * w + ax + 1] = CELL_SITE
			grid[(ay + 1) * w + ax] = CELL_SITE
			grid[(ay + 1) * w + ax + 1] = CELL_SITE

		# Unified final verification with all 11 sites acting as non-passable blocks.
		# 1) True opening-map shortest paths (all 8x8 starter edges open) enforce lower bounds & exact 3/4/4 site bands.
		var open_digs := _shortest_paths(grid, w, h, start_sources, PackedByteArray(), false, PackedByteArray())
		var dig_d0 := _min_cells_dist(caves_info[0].cave_cells, open_digs, w)
		var dig_d1 := _min_cells_dist(caves_info[1].cave_cells, open_digs, w)
		if not (dig_d0 >= 8 and dig_d0 <= 10 and dig_d1 >= 10 and dig_d1 <= 14):
			continue

		var open_work := _shortest_paths(grid, w, h, start_sources, PackedByteArray(), true, PackedByteArray())
		var band_counts := [0, 0, 0]
		var site_costs: Array[int] = []
		var sites_valid := true
		for anchor in site_anchors:
			var c := _site_access_cost(anchor.x, anchor.y, open_work, w, h)
			if c < 8 or c > 34:
				sites_valid = false
				break
			site_costs.append(c)
			band_counts[_work_band(c)] += 1
		if not sites_valid or band_counts != SITE_QUOTA:
			continue

		# 2) Witness-exit shortest paths guarantee upper-bound reachability even after starter mines + barracks occupy the starter room.
		var witness_work := _shortest_paths(grid, w, h, start_sources, exits_mask, true, PackedByteArray())
		var near_mine_work := _min_cells_dist(caves_info[0].cave_cells, witness_work, w)
		var gate0: Vector2i = caves_info[0].gate
		var gate1: Vector2i = caves_info[1].gate
		if near_mine_work > 12 or witness_work[gate0.y * w + gate0.x] > 12 or witness_work[gate1.y * w + gate1.x] >= INF_DIST:
			continue

		var branch_work := _shortest_paths(grid, w, h, start_sources, exits_mask, true, all_room_mask)
		var indep_work := _site_access_cost(near_min.x, near_min.y, branch_work, w, h)
		if indep_work < 8 or indep_work > 12:
			continue

		return _build_output(
			rules, grid, w, h, opening, caves_info, site_anchors, site_costs,
			[dig_d0, dig_d1], [near_mine_work, _min_cells_dist(caves_info[1].cave_cells, witness_work, w)],
			indep_work, band_counts, float(Time.get_ticks_usec() - t0) / 1000.0
		)

	return {"ok": false, "reason": Copy.t(Copy.MAP_RETRY_LIMIT) % seed_value}


# --- Ring Table Cache ---

static func _get_ring_table(w: int, h: int, start_x: int, start_y: int, start_w: int, start_h: int, core_x: int, core_y: int) -> Dictionary:
	var key := "%d,%d|%d,%d,%d,%d|%d,%d" % [w, h, start_x, start_y, start_w, start_h, core_x, core_y]
	if _ring_cache.has(key):
		return _ring_cache[key]
	var base := PackedByteArray()
	var ring := PackedByteArray()
	base.resize(w * h)
	ring.resize(w * h)
	var sx_hi := start_x + start_w - 1
	var sy_hi := start_y + start_h - 1
	for y in h:
		var row_off := y * w
		for x in w:
			var idx := row_off + x
			if x >= core_x and x < core_x + 2 and y >= core_y and y < core_y + 2:
				base[idx] = CELL_CORE
				ring[idx] = 0
			elif x >= start_x and x <= sx_hi and y >= start_y and y <= sy_hi:
				base[idx] = CELL_START
				ring[idx] = 0
			else:
				var r := maxi(0, maxi(maxi(start_x - x, x - sx_hi), maxi(start_y - y, y - sy_hi)))
				base[idx] = CELL_SOIL if r <= START_BUFFER else 255
				ring[idx] = mini(255, r)
	var entry := {"base": base, "ring": ring}
	_ring_cache[key] = entry
	return entry


static func _sample_base_grid(total: int, base: PackedByteArray, ring: PackedByteArray, rng: RandomNumberGenerator) -> PackedInt32Array:
	var grid := PackedInt32Array()
	grid.resize(total)
	for i in total:
		var b := base[i]
		if b != 255:
			grid[i] = b
		else:
			var roll := rng.randi_range(0, 99)
			if ring[i] <= 12:
				grid[i] = CELL_SOIL if roll < 80 else (CELL_ROCK if roll < 98 else CELL_OBSIDIAN)
			else:
				grid[i] = CELL_SOIL if roll < 65 else (CELL_ROCK if roll < 93 else CELL_OBSIDIAN)
	return grid


# --- Stage A & B: Bitmask Opening Catalog & Generation ---

static func _get_opening_catalog(rules: Dictionary, start_x: int, start_y: int, start_w: int, start_h: int, core_x: int, core_y: int) -> Dictionary:
	var key := "%s|%d,%d,%d,%d|%d,%d" % [str(rules.get("digest", "")), start_x, start_y, start_w, start_h, core_x, core_y]
	if _opening_cache.has(key):
		return _opening_cache[key]

	var shape_pool: Array = rules.buildings.MINE.shapes
	var core_lx := core_x - start_x
	var core_ly := core_y - start_y
	var core_mask := 0
	for dy in 2:
		for dx in 2:
			core_mask |= 1 << ((core_ly + dy) * start_w + (core_lx + dx))
	var clearance_mask := core_mask | _mask_neighbors(core_mask, start_w, start_h)

	var by_triple := {}
	for shape in shape_pool:
		var fp_masks := _local_footprint_masks(rules.shapes[shape], start_w, start_h)
		for fp in fp_masks:
			if (fp & clearance_mask) != 0:
				continue
			var bits := _mask_to_bits(fp)
			for skip in 4:
				var tri := 0
				var first_bit := -1
				for k in 4:
					if k == skip:
						continue
					tri |= 1 << bits[k]
					if first_bit < 0:
						first_bit = bits[k]
				if _mask_flood(tri, 1 << first_bit, start_w, start_h) == tri:
					if not by_triple.has(tri):
						by_triple[tri] = {}
					var smap: Dictionary = by_triple[tri]
					if not smap.has(shape):
						smap[shape] = []
					smap[shape].append(fp)

	var group_set := {}
	for tri in by_triple:
		var shapes: Array = by_triple[tri].keys()
		shapes.sort()
		for i in shapes.size():
			for j in range(i + 1, shapes.size()):
				for k in range(j + 1, shapes.size()):
					var gkey := "%s,%s,%s" % [shapes[i], shapes[j], shapes[k]]
					group_set[gkey] = [shapes[i], shapes[j], shapes[k]]
	var compatible_keys := group_set.keys()
	compatible_keys.sort()
	var compatible: Array = []
	for gk in compatible_keys:
		compatible.append(group_set[gk])

	# Guaranteeing a 2x3 / 3x2 barracks guarantees all 4 Y1 blueprints (one 2x3 + three 2x2) can be placed.
	var barracks_masks: Array[int] = []
	for dims in [[2, 3], [3, 2]]:
		var bw: int = dims[0]
		var bh: int = dims[1]
		for y in range(0, start_h - bh + 1):
			for x in range(0, start_w - bw + 1):
				var m := 0
				for dy in bh:
					for dx in bw:
						m |= 1 << ((y + dy) * start_w + (x + dx))
				if (m & core_mask) == 0:
					barracks_masks.append(m)

	var all_triples := by_triple.keys()
	all_triples.sort()
	var cat := {
		"core_mask": core_mask,
		"by_triple": by_triple,
		"all_triples": all_triples,
		"compatible": compatible,
		"barracks": barracks_masks,
	}
	_opening_cache[key] = cat
	return cat


static func _generate_opening(rules: Dictionary, rng: RandomNumberGenerator, start_x: int, start_y: int, start_w: int, start_h: int, core_x: int, core_y: int) -> Dictionary:
	var cat := _get_opening_catalog(rules, start_x, start_y, start_w, start_h, core_x, core_y)
	var compatible: Array = cat.compatible
	if compatible.is_empty():
		return {"ok": false, "reason": Copy.t(Copy.MAP_NO_START_BLUEPRINTS)}

	var blueprints: Array = compatible[rng.randi_range(0, compatible.size() - 1)].duplicate()
	var by_triple: Dictionary = cat.by_triple
	var all_triples: Array = cat.all_triples
	var core_mask: int = cat.core_mask
	var barracks: Array[int] = cat.barracks

	var universal: Array[int] = []
	var usable_second: Array[int] = []
	for tri in all_triples:
		var smap: Dictionary = by_triple[tri]
		var all_three := true
		var any_one := false
		for bp in blueprints:
			if smap.has(bp):
				any_one = true
			else:
				all_three = false
		if all_three:
			universal.append(tri)
		if any_one:
			usable_second.append(tri)

	var start_all_mask := -1
	if start_w * start_h < 64:
		start_all_mask = (1 << (start_w * start_h)) - 1

	for _try in 1000:
		var first_tri: int = universal[rng.randi_range(0, universal.size() - 1)]
		var second_tri: int = usable_second[rng.randi_range(0, usable_second.size() - 1)]
		if (first_tri & second_tri) != 0:
			continue
		var first_map: Dictionary = by_triple[first_tri]
		var second_map: Dictionary = by_triple[second_tri]

		var common_exits := {}
		var witnesses := {}
		var all_ok := true
		for bp_idx in blueprints.size():
			var bp: String = blueprints[bp_idx]
			var plan := _find_opening_plan(first_map[bp], second_map, blueprints, barracks, core_mask, start_all_mask, start_x, start_y, start_w, start_h)
			if not plan.ok:
				all_ok = false
				break
			witnesses[bp] = plan.witness
			if bp_idx == 0:
				common_exits = plan.exits
			else:
				var intersected := {}
				for ec in common_exits:
					if plan.exits.has(ec):
						intersected[ec] = true
				common_exits = intersected
				if common_exits.is_empty():
					all_ok = false
					break
		if all_ok and not common_exits.is_empty():
			var exits_arr: Array[Vector2i] = []
			for ec in common_exits:
				exits_arr.append(ec)
			return {
				"ok": true,
				"blueprints": blueprints,
				"first_cells": _mask_to_world(first_tri, start_x, start_y, start_w),
				"second_cells": _mask_to_world(second_tri, start_x, start_y, start_w),
				"exits": exits_arr,
				"witnesses": witnesses,
			}

	return {"ok": false, "reason": Copy.t(Copy.MAP_START_LAYOUT_FAILED)}


static func _find_opening_plan(
	first_fps: Array,
	second_map: Dictionary,
	blueprints: Array,
	barracks: Array[int],
	core_mask: int,
	start_all_mask: int,
	start_x: int,
	start_y: int,
	start_w: int,
	start_h: int
) -> Dictionary:
	var core_adj := _mask_neighbors(core_mask, start_w, start_h)
	for a_v in first_fps:
		var a: int = a_v
		for bp in blueprints:
			if not second_map.has(bp):
				continue
			for b_v in second_map[bp]:
				var b: int = b_v
				if (a & b) != 0:
					continue
				var ab_core := a | b | core_mask
				for brk in barracks:
					if (brk & ab_core) != 0:
						continue
					var free_mask := start_all_mask & ~(ab_core | brk)
					var seed_roads := core_adj & free_mask
					if seed_roads == 0:
						continue
					var roads := _mask_flood(free_mask, seed_roads, start_w, start_h)
					if (_mask_neighbors(a, start_w, start_h) & roads) == 0:
						continue
					if (_mask_neighbors(b, start_w, start_h) & roads) == 0:
						continue
					if (_mask_neighbors(brk, start_w, start_h) & roads) == 0:
						continue
					var exits := _road_exits(roads, start_x, start_y, start_w, start_h)
					if not exits.is_empty():
						return {
							"ok": true,
							"exits": exits,
							"witness": {
								"first": _mask_to_world(a, start_x, start_y, start_w),
								"second": _mask_to_world(b, start_x, start_y, start_w),
								"second_shape": bp,
								"barracks": _mask_to_world(brk, start_x, start_y, start_w),
							},
						}
	return {"ok": false}


# --- Stage C: Fast Per-Shape Bitmask Outer Templates & Local-Box Backfill ---

static func _single_shape_outer(rules: Dictionary, bp: String, dep_size: int) -> Dictionary:
	var key := "%s|%s|%d" % [str(rules.get("digest", "")), bp, dep_size]
	if _shape_outer_cache.has(key):
		return _shape_outer_cache[key]

	const BOX_W := 5
	const BOX_H := 6
	# Precompute column-0 and row-0 masks in 5x6 box so we only inspect canonically top-left aligned unions!
	var col0_mask := 0
	for y in BOX_H:
		col0_mask |= 1 << (y * BOX_W)
	var row0_mask := (1 << BOX_W) - 1

	var fps := _local_footprint_masks(rules.shapes[bp], BOX_W, BOX_H)
	# Maps lkey ("sig|erow") -> { cells, entrance_row, room_mask, room_local, gate_bit, fillable_bits, pair_masks: [a_cave_mask, b_cave_mask] }
	var out := {}
	for i in fps.size():
		var a := fps[i]
		for j in range(i + 1, fps.size()):
			var b := fps[j]
			var ore := a | b
			if (ore & col0_mask) == 0 or (ore & row0_mask) == 0:
				continue
			if _popcount(ore) != dep_size:
				continue
			if _mask_flood(ore, ore & -ore, BOX_W, BOX_H) != ore:
				continue

			# Shift into 7x8 cave box by (+1, +1) so 1-cell rim fits inside [0..6, 0..7] with 0 bounds checks!
			var a_c := _shift_mask(a, BOX_W, CAVE_BOX_W, 1, 1)
			var b_c := _shift_mask(b, BOX_W, CAVE_BOX_W, 1, 1)
			var ore_c := a_c | b_c
			var room_mask := _mask_rim_1(ore_c, CAVE_BOX_W, CAVE_BOX_H)

			# Left-most column in 5x6 is x=0 (in 7x8 it is x=1; gate sits at x=0!).
			var ore_cells: Array[Vector2i] = []
			var sig := ""
			var room_local: Array[Vector2i] = []
			for erow in BOX_H:
				if (ore & (1 << (erow * BOX_W))) == 0:
					continue
				var gate_bit := (erow + 1) * CAVE_BOX_W + 0
				var gate_m := 1 << gate_bit
				if not _mask_part_reachable(room_mask, a_c, gate_m, CAVE_BOX_W, CAVE_BOX_H):
					continue
				if not _mask_part_reachable(room_mask, b_c, gate_m, CAVE_BOX_W, CAVE_BOX_H):
					continue
				if ore_cells.is_empty():
					ore_cells = _mask_to_local_vec(ore, BOX_W)
					sig = _cells_sig(ore_cells)
				var lkey := "%s|%d" % [sig, erow]
				if out.has(lkey):
					continue
				if room_local.is_empty():
					for bit in CAVE_BOX_W * CAVE_BOX_H:
						if (room_mask & (1 << bit)) != 0:
							room_local.append(Vector2i((bit % CAVE_BOX_W) - 1, (bit / CAVE_BOX_W) - 1))
				var fillable_mask := room_mask & ~ore_c & ~gate_m
				var fillable_bits := _mask_to_bits(fillable_mask)
				out[lkey] = {
					"cells": ore_cells,
					"entrance_row": erow,
					"room_mask": room_mask,
					"room_local": room_local,
					"gate_mask": gate_m,
					"fillable_bits": fillable_bits,
					"pair": [a_c, b_c],
				}

	_shape_outer_cache[key] = out
	return out


static func _outer_templates(rules: Dictionary, blueprints: Array, dep_size: int) -> Array:
	var key := "%s|%s|%d" % [str(rules.get("digest", "")), ",".join(blueprints), dep_size]
	if _outer_cache.has(key):
		return _outer_cache[key]

	var merged := {}
	for bp in blueprints:
		var single := _single_shape_outer(rules, bp, dep_size)
		for lkey in single:
			var item: Dictionary = single[lkey]
			if not merged.has(lkey):
				merged[lkey] = {
					"cells": item.cells,
					"entrance_row": item.entrance_row,
					"room_mask": item.room_mask,
					"room_local": item.room_local,
					"gate_mask": item.gate_mask,
					"fillable_bits": item.fillable_bits,
					"pairs": [],
				}
			merged[lkey].pairs.append(item.pair)

	var result: Array = []
	var lkeys := merged.keys()
	lkeys.sort()
	for lkey in lkeys:
		var entry: Dictionary = merged[lkey]
		if entry.pairs.size() >= 2:
			result.append(entry)

	_outer_cache[key] = result
	return result


static func _pick_backfill_mask(tmpl: Dictionary, rng: RandomNumberGenerator) -> int:
	var fillable: Array[int] = tmpl.fillable_bits
	var n := fillable.size()
	if n < 2:
		return 0
	var max_fill := mini(4, n)
	var room_mask: int = tmpl.room_mask
	var gate_mask: int = tmpl.gate_mask
	var pairs: Array = tmpl.pairs
	var fallback := 0

	for _try in 20:
		var k := rng.randi_range(2, max_fill)
		var fill_mask := 0
		var picked := 0
		while picked < k:
			var bit := fillable[rng.randi_range(0, n - 1)]
			var bm := 1 << bit
			if (fill_mask & bm) == 0:
				fill_mask |= bm
				picked += 1
		var cave_mask := room_mask & ~fill_mask
		if _mask_flood(cave_mask, gate_mask, CAVE_BOX_W, CAVE_BOX_H) != cave_mask:
			continue
		if fallback == 0:
			fallback = fill_mask
		# Prefer backfills keeping >= 2 blueprints' dual placements open immediately inside cave_mask.
		var ok_bps := 0
		for pair in pairs:
			var a_c: int = pair[0]
			var b_c: int = pair[1]
			if (a_c & fill_mask) == 0 and (b_c & fill_mask) == 0:
				if _mask_part_reachable(cave_mask, a_c, gate_mask, CAVE_BOX_W, CAVE_BOX_H) \
						and _mask_part_reachable(cave_mask, b_c, gate_mask, CAVE_BOX_W, CAVE_BOX_H):
					ok_bps += 1
					if ok_bps >= 2:
						return fill_mask
	return fallback


# --- Stage D: Sites & O(V) 0-1-2 Bucket Shortest Paths ---

static func _shortest_paths(
	grid: PackedInt32Array,
	w: int,
	h: int,
	sources: Array[int],
	exits_mask: PackedByteArray,
	weighted: bool,
	blocked_mask: PackedByteArray
) -> PackedInt32Array:
	var dist := PackedInt32Array()
	dist.resize(w * h)
	dist.fill(INF_DIST)

	var buckets: Array = [[], [], []]
	var pending := 0
	for s in sources:
		dist[s] = 0
		buckets[0].append(s)
		pending += 1

	var has_block := not blocked_mask.is_empty()
	var cur_d := 0
	var rock_step := 2 if weighted else 1
	while pending > 0:
		var bucket: Array = buckets[cur_d % 3]
		if bucket.is_empty():
			cur_d += 1
			continue
		buckets[cur_d % 3] = []
		pending -= bucket.size()
		for cell_idx_v in bucket:
			var idx: int = cell_idx_v
			if dist[idx] != cur_d:
				continue
			var cx := idx % w
			var cy := idx / w
			var in_start := grid[idx] == CELL_START
			var filter_exits := not exits_mask.is_empty()

			# Unrolled 4-neighbor expansion (zero Vector2i allocation).
			if cx + 1 < w:
				var nidx := idx + 1
				if not (has_block and blocked_mask[nidx] == 1):
					var kind := grid[nidx]
					if kind != CELL_OBSIDIAN and kind != CELL_CORE and kind != CELL_SITE:
						if not (filter_exits and in_start and kind != CELL_START and exits_mask[nidx] == 0):
							var nd := cur_d + (1 if kind == CELL_SOIL else (rock_step if kind == CELL_ROCK else 0))
							if nd < dist[nidx]:
								dist[nidx] = nd
								buckets[nd % 3].append(nidx)
								pending += 1
			if cx > 0:
				var nidx := idx - 1
				if not (has_block and blocked_mask[nidx] == 1):
					var kind := grid[nidx]
					if kind != CELL_OBSIDIAN and kind != CELL_CORE and kind != CELL_SITE:
						if not (filter_exits and in_start and kind != CELL_START and exits_mask[nidx] == 0):
							var nd := cur_d + (1 if kind == CELL_SOIL else (rock_step if kind == CELL_ROCK else 0))
							if nd < dist[nidx]:
								dist[nidx] = nd
								buckets[nd % 3].append(nidx)
								pending += 1
			if cy + 1 < h:
				var nidx := idx + w
				if not (has_block and blocked_mask[nidx] == 1):
					var kind := grid[nidx]
					if kind != CELL_OBSIDIAN and kind != CELL_CORE and kind != CELL_SITE:
						if not (filter_exits and in_start and kind != CELL_START and exits_mask[nidx] == 0):
							var nd := cur_d + (1 if kind == CELL_SOIL else (rock_step if kind == CELL_ROCK else 0))
							if nd < dist[nidx]:
								dist[nidx] = nd
								buckets[nd % 3].append(nidx)
								pending += 1
			if cy > 0:
				var nidx := idx - w
				if not (has_block and blocked_mask[nidx] == 1):
					var kind := grid[nidx]
					if kind != CELL_OBSIDIAN and kind != CELL_CORE and kind != CELL_SITE:
						if not (filter_exits and in_start and kind != CELL_START and exits_mask[nidx] == 0):
							var nd := cur_d + (1 if kind == CELL_SOIL else (rock_step if kind == CELL_ROCK else 0))
							if nd < dist[nidx]:
								dist[nidx] = nd
								buckets[nd % 3].append(nidx)
								pending += 1
		cur_d += 1
	return dist


static func _pick_sites(
	rng: RandomNumberGenerator,
	grid: PackedInt32Array,
	w: int,
	h: int,
	start_x: int,
	start_y: int,
	start_w: int,
	start_h: int,
	start_sources: Array[int],
	exits_mask: PackedByteArray,
	mine_site_buf: PackedByteArray,
	near_anchor: Vector2i,
	protected_routes: Array
) -> Array[Vector2i]:
	var forbidden := mine_site_buf.duplicate()
	var buf_x0 := maxi(0, start_x - START_BUFFER)
	var buf_y0 := maxi(0, start_y - START_BUFFER)
	var buf_x1 := mini(w - 1, start_x + start_w - 1 + START_BUFFER)
	var buf_y1 := mini(h - 1, start_y + start_h - 1 + START_BUFFER)
	for y in range(buf_y0, buf_y1 + 1):
		var row_off := y * w
		for x in range(buf_x0, buf_x1 + 1):
			forbidden[row_off + x] = 1
	for route in protected_routes:
		for rc in route:
			forbidden[rc.y * w + rc.x] = 1

	var work := _shortest_paths(grid, w, h, start_sources, PackedByteArray(), true, PackedByteArray())
	var candidates: Array = [[], [], []]
	for y in range(3, h - 4):
		var row0 := y * w
		var row1 := row0 + w
		for x in range(3, w - 4):
			if forbidden[row0 + x] == 1 or forbidden[row0 + x + 1] == 1 \
					or forbidden[row1 + x] == 1 or forbidden[row1 + x + 1] == 1:
				continue
			var cost := _site_access_cost(x, y, work, w, h)
			if cost < 8 or cost > 34:
				continue
			candidates[_work_band(cost)].append(Vector2i(x, y))

	var chosen: Array[Vector2i] = [near_anchor]
	for band in 3:
		var need: int = SITE_QUOTA[band] - (1 if band == 0 else 0)
		for i in need:
			var options: Array[Vector2i] = []
			for cand in candidates[band]:
				if _site_spaced_from_all(cand, chosen, SITE_GAP):
					options.append(cand)
			if options.is_empty():
				return []
			var want_close := ((band + i) % 2) == 1
			var preferred: Array[Vector2i] = []
			for cand in options:
				var is_close := not _site_spaced_from_all(cand, chosen, CLUSTER_RADIUS)
				if is_close == want_close:
					preferred.append(cand)
			var pool := preferred if not preferred.is_empty() else options
			chosen.append(pool[rng.randi_range(0, pool.size() - 1)])
	return chosen


static func _site_spaced_from_all(a: Vector2i, others: Array[Vector2i], min_gap: int) -> bool:
	var min_delta := min_gap + 2
	for b in others:
		if maxi(absi(a.x - b.x), absi(a.y - b.y)) < min_delta:
			return false
	return true


# --- Output Construction ---

static func _build_output(
	rules: Dictionary,
	grid: PackedInt32Array,
	w: int,
	h: int,
	opening: Dictionary,
	caves_info: Array,
	site_anchors: Array[Vector2i],
	site_costs: Array[int],
	cave_digs: Array,
	cave_works: Array,
	indep_work: int,
	band_counts: Array,
	elapsed_ms: float
) -> Dictionary:
	var g: Dictionary = rules.globals
	var start_per := int(g.get("START_ORE_PER_CELL", 33))
	var outer6_per := int(g.get("OUTER_ORE6_PER_CELL", 50))
	var outer7_per := int(g.get("OUTER_ORE7_PER_CELL", 43))

	var terrain := {}
	var dug := {}
	for y in h:
		var row_off := y * w
		for x in w:
			var cell := Vector2i(x, y)
			var kind := grid[row_off + x]
			match kind:
				CELL_START, CELL_CORE, CELL_CAVE:
					dug[cell] = true
				CELL_SITE:
					terrain[cell] = 0
				_:
					terrain[cell] = kind

	var ore := {}
	var deposits: Array = []
	var start_deps := [
		{"id": "START_1", "kind": "start", "primary": true, "cells": opening.first_cells, "per_cell": start_per},
		{"id": "START_2", "kind": "start", "primary": false, "cells": opening.second_cells, "per_cell": start_per},
	]
	for sd in start_deps:
		var sorted_cells := _sort_cells(sd.cells)
		for c in sorted_cells:
			ore[c] = sd.per_cell
		deposits.append({
			"id": sd.id, "kind": sd.kind, "primary": sd.primary,
			"cells": sorted_cells, "per_cell": sd.per_cell,
			"total": sorted_cells.size() * sd.per_cell,
		})

	var caves: Array = []
	for ci in caves_info.size():
		var info: Dictionary = caves_info[ci]
		var per_cell := outer6_per if int(info.size) == 6 else outer7_per
		var dep_id := "OUTER_%d" % (ci + 1)
		var sorted_dep := _sort_cells(info.deposit_cells)
		for c in sorted_dep:
			ore[c] = per_cell
		deposits.append({
			"id": dep_id, "kind": "outer", "primary": false,
			"cells": sorted_dep, "per_cell": per_cell,
			"total": sorted_dep.size() * per_cell,
		})
		caves.append({
			"id": "CAVE_%d" % (ci + 1),
			"deposit_id": dep_id,
			"size": int(info.size),
			"cells": _sort_cells(info.cave_cells),
			"room_cells": _sort_cells(info.room_cells),
			"fill_cells": _sort_cells(info.fill_cells),
			"gate": info.gate,
			"dig_distance": int(cave_digs[ci]),
			"work_distance": int(cave_works[ci]),
		})

	var sites: Array = []
	for si in site_anchors.size():
		var anchor: Vector2i = site_anchors[si]
		var scells: Array[Vector2i] = [
			anchor,
			anchor + Vector2i(1, 0),
			anchor + Vector2i(0, 1),
			anchor + Vector2i(1, 1),
		]
		var cost := int(site_costs[si])
		var band_idx := _work_band(cost)
		sites.append({
			"id": "SITE_%02d" % (si + 1),
			"anchor": anchor,
			"cells": scells,
			"band": BAND_NAMES[band_idx],
			"work_cost": cost,
			"independent_branch": si == 0,
			"revealed": false,
			"scouted": false,
			"resolved": false,
		})

	return {
		"ok": true,
		"reason": "",
		"mine_shapes": opening.blueprints.duplicate(),
		"shapes": {"CORE": ["SQUARE"], "MINE": opening.blueprints.duplicate()},
		"terrain": terrain,
		"dug": dug,
		"ore": ore,
		"deposits": deposits,
		"caves": caves,
		"sites": sites,
		"opening_witness": {
			"exits": opening.exits,
			"plans": opening.witnesses,
		},
		"metrics": {
			"near_mine_digs": int(cave_digs[0]),
			"far_mine_digs": int(cave_digs[1]),
			"near_mine_work": int(cave_works[0]),
			"far_mine_work": int(cave_works[1]),
			"independent_site_work": indep_work,
			"band_counts": band_counts,
			"elapsed_ms": elapsed_ms,
		},
	}


# --- Helpers ---

static func _work_band(cost: int) -> int:
	if cost <= 14:
		return 0
	return 1 if cost <= 22 else 2


static func _site_access_cost(ax: int, ay: int, dist: PackedInt32Array, w: int, h: int) -> int:
	var best := INF_DIST
	if ay > 0:
		var top := (ay - 1) * w
		best = mini(best, mini(dist[top + ax], dist[top + ax + 1]))
	if ay + 2 < h:
		var bot := (ay + 2) * w
		best = mini(best, mini(dist[bot + ax], dist[bot + ax + 1]))
	if ax > 0:
		best = mini(best, mini(dist[ay * w + ax - 1], dist[(ay + 1) * w + ax - 1]))
	if ax + 2 < w:
		best = mini(best, mini(dist[ay * w + ax + 2], dist[(ay + 1) * w + ax + 2]))
	return best


static func _min_cells_dist(cells: Array, dist: PackedInt32Array, w: int) -> int:
	var best := INF_DIST
	for c in cells:
		best = mini(best, dist[c.y * w + c.x])
	return best


static func _route_within_work(route: Array[Vector2i], grid: PackedInt32Array, exits_mask: PackedByteArray, w: int, max_work: int) -> bool:
	if route.is_empty():
		return false
	var first: Vector2i = route[0]
	if exits_mask[first.y * w + first.x] == 0:
		return false
	var total := 0
	for c in route:
		var kind := grid[c.y * w + c.x]
		if kind == CELL_SOIL:
			total += 1
		elif kind == CELL_ROCK:
			total += 2
		elif kind != CELL_CAVE and kind != CELL_START:
			return false
		if total > max_work:
			return false
	return true


static func _room_separated_fast(room_world: Array[Vector2i], all_room_mask: PackedByteArray, grid: PackedInt32Array, w: int, h: int) -> bool:
	for rc in room_world:
		var cx := rc.x
		var cy := rc.y
		for dy in range(-1, 2):
			var ny := cy + dy
			if ny < 0 or ny >= h:
				return false
			var row_off := ny * w
			for dx in range(-1, 2):
				var nx := cx + dx
				if nx < 0 or nx >= w:
					return false
				var idx := row_off + nx
				if all_room_mask[idx] == 1:
					return false
				var kind := grid[idx]
				if kind == CELL_START or kind == CELL_CORE or kind == CELL_CAVE:
					return false
	return true


static func _rotate_map(cell: Vector2i, turns: int, edge: int) -> Vector2i:
	var x := cell.x
	var y := cell.y
	for _t in turns:
		var nx := edge - y
		var ny := x
		x = nx
		y = ny
	return Vector2i(x, y)


static func _local_footprint_masks(offsets: Array, w: int, h: int) -> Array[int]:
	var form_set := {}
	for mirror in [false, true]:
		for rot in 4:
			var cells := Grid.footprint(offsets, Vector2i.ZERO, rot, mirror)
			cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
				return a.x < b.x if a.y == b.y else a.y < b.y
			)
			form_set[_cells_sig(cells)] = cells
	var fkeys := form_set.keys()
	fkeys.sort()
	var masks: Array[int] = []
	for fk in fkeys:
		var form: Array = form_set[fk]
		var max_x := 0
		var max_y := 0
		for c in form:
			max_x = maxi(max_x, c.x)
			max_y = maxi(max_y, c.y)
		for y in range(0, h - max_y):
			for x in range(0, w - max_x):
				var m := 0
				for c in form:
					m |= 1 << ((y + c.y) * w + (x + c.x))
				masks.append(m)
	return masks


static func _shift_mask(mask: int, src_w: int, dst_w: int, dx: int, dy: int) -> int:
	var out := 0
	for b in 32:
		if (mask & (1 << b)) != 0:
			var x := (b % src_w) + dx
			var y := (b / src_w) + dy
			out |= 1 << (y * dst_w + x)
	return out


static func _mask_rim_1(mask: int, w: int, h: int) -> int:
	var out := mask
	for y in h:
		for x in w:
			var bit := y * w + x
			if (mask & (1 << bit)) == 0:
				continue
			for dy in range(-1, 2):
				var ny := y + dy
				if ny < 0 or ny >= h:
					continue
				for dx in range(-1, 2):
					var nx := x + dx
					if nx >= 0 and nx < w:
						out |= 1 << (ny * w + nx)
	return out


static func _mask_part_reachable(area_mask: int, part_mask: int, gate_mask: int, w: int, h: int) -> bool:
	if (part_mask & gate_mask) != 0 or (area_mask & gate_mask) == 0:
		return false
	var roads := _mask_flood(area_mask & ~part_mask, gate_mask, w, h)
	return (_mask_neighbors(part_mask, w, h) & roads) != 0


static func _mask_neighbors(mask: int, w: int, h: int) -> int:
	var out := 0
	for y in h:
		for x in w:
			var bit := y * w + x
			if (mask & (1 << bit)) == 0:
				continue
			if x > 0:
				out |= 1 << (bit - 1)
			if x + 1 < w:
				out |= 1 << (bit + 1)
			if y > 0:
				out |= 1 << (bit - w)
			if y + 1 < h:
				out |= 1 << (bit + w)
	return out & ~mask


static func _mask_flood(allowed: int, seeds: int, w: int, h: int) -> int:
	var reached := seeds & allowed
	var frontier := reached
	while frontier != 0:
		var next_f := _mask_neighbors(frontier, w, h) & allowed & ~reached
		reached |= next_f
		frontier = next_f
	return reached


static func _road_exits(roads: int, start_x: int, start_y: int, w: int, h: int) -> Dictionary:
	var exits := {}
	for x in w:
		if (roads & (1 << x)) != 0:
			exits[Vector2i(start_x + x, start_y - 1)] = true
		if (roads & (1 << ((h - 1) * w + x))) != 0:
			exits[Vector2i(start_x + x, start_y + h)] = true
	for y in h:
		if (roads & (1 << (y * w))) != 0:
			exits[Vector2i(start_x - 1, start_y + y)] = true
		if (roads & (1 << (y * w + w - 1))) != 0:
			exits[Vector2i(start_x + w, start_y + y)] = true
	return exits


static func _mask_to_bits(mask: int) -> Array[int]:
	var bits: Array[int] = []
	for b in 64:
		if (mask & (1 << b)) != 0:
			bits.append(b)
	return bits


static func _mask_to_local_vec(mask: int, w: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for b in 64:
		if (mask & (1 << b)) != 0:
			cells.append(Vector2i(b % w, b / w))
	return cells


static func _mask_to_world(mask: int, ox: int, oy: int, w: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for b in 64:
		if (mask & (1 << b)) != 0:
			cells.append(Vector2i(ox + b % w, oy + b / w))
	return cells


static func _popcount(mask: int) -> int:
	var c := 0
	for b in 64:
		if (mask & (1 << b)) != 0:
			c += 1
	return c


static func _cells_sig(cells: Array) -> String:
	var parts: PackedStringArray = []
	for c in cells:
		parts.append("%d:%d" % [c.x, c.y])
	return ",".join(parts)


static func _sort_cells(cells: Array) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in cells:
		out.append(c)
	out.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.x < b.x if a.y == b.y else a.y < b.y
	)
	return out


static func _shuffle(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
