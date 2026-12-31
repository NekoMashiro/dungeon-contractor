extends SceneTree
## Phase 2 tests: finite gold mine placement, round-robin ore extraction,
## manual labor 0..3, shortfall & depletion handling, and v0.0.3 monthly settlement.

const MapGen = preload("res://domain/world/map_gen.gd")
const Mining = preload("res://domain/world/mining.gd")
const Placement = preload("res://domain/world/placement.gd")
const Month = preload("res://domain/economy/month.gd")
const GameSession = preload("res://app/session.gd")

var checks := 0
var failures := 0
var rules: Dictionary
var bounds: Rect2i


func _initialize() -> void:
	rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	bounds = Rect2i(0, 0, int(rules.globals.MAP_W), int(rules.globals.MAP_H))
	_test_round_robin_extraction_exact()
	_test_mine_placement_and_no_move()
	_test_manual_labor_shortfall_and_depletion()
	_test_v003_month_no_core_no_lord_no_upkeep_and_hooks()
	_test_session_v003_end_to_end()
	print("Phase 2 mining_economy checks: %d, failures: %d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func _base_state(seed_val: int = 7) -> Dictionary:
	var m := MapGen.generate(rules, seed_val)
	var cx := int(rules.globals.CORE_X)
	var cy := int(rules.globals.CORE_Y)
	var core := {
		"id": 1, "type": "CORE", "shape": "SQUARE",
		"cells": [Vector2i(cx, cy), Vector2i(cx + 1, cy), Vector2i(cx, cy + 1), Vector2i(cx + 1, cy + 1)],
	}
	return {
		"year": 1, "month": 1, "gold": 50, "lord_used": false,
		"units": [
			{"id": 1, "type": "GOBLIN"},
			{"id": 2, "type": "GOBLIN"},
			{"id": 3, "type": "GOBLIN"},
			{"id": 4, "type": "GOBLIN"},
		],
		"roster": {"GOBLIN": 4},
		"relics": [],
		"shapes": m.shapes,
		"mine_shapes": m.mine_shapes,
		"terrain": m.terrain,
		"dug": m.dug,
		"ore": m.ore,
		"deposits": m.deposits,
		"sites": m.sites,
		"buildings": [core],
		"orders": [],
		"recruits": [],
	}


func _test_round_robin_extraction_exact() -> void:
	# Baseline §1.3 exact example: covered cells have [1, 10, 10] gold -> 9 gold extracts [1, 4, 4] = 9!
	var c0 := Vector2i(20, 20)
	var c1 := Vector2i(21, 20)
	var c2 := Vector2i(20, 21)
	var c_uncovered := Vector2i(21, 21)
	var ore := {c0: 1, c1: 10, c2: 10, c_uncovered: 50}
	# Pass cells unsorted to verify top-to-bottom, left-to-right sorting!
	var prev := Mining.preview_extraction(ore, [c2, c1, c0], 9)
	_check(prev.extracted == 9 and prev.deductions.get(c0, 0) == 1 and prev.deductions.get(c1, 0) == 4 and prev.deductions.get(c2, 0) == 4,
		"round-robin [1,10,10] target 9 -> deducts [1,4,4] (got %s)" % str(prev.deductions))
	_check(not prev.deductions.has(c_uncovered) and not prev.depleted,
		"round-robin never touches uncovered ore cell")

	# Apply deductions and verify exact remaining amounts.
	Mining.apply_deductions(ore, prev.deductions)
	_check(ore[c0] == 0 and ore[c1] == 6 and ore[c2] == 6 and ore[c_uncovered] == 50,
		"apply_deductions updates covered cells to [0, 6, 6] and leaves uncovered at 50")

	# Partial depletion example from §1.3: remaining total 5 -> target 9 yields 5 and marks depleted!
	var ore2 := {c0: 1, c1: 2, c2: 2}
	var prev2 := Mining.preview_extraction(ore2, [c0, c1, c2], 9)
	_check(prev2.extracted == 5 and prev2.remaining_after == 0 and prev2.depleted,
		"round-robin [1,2,2] target 9 -> yields 5 and marks depleted")

	# Order tie-break: 7 gold across 3 cells [10, 10, 10] -> top-left gets 3, others get 2, 2!
	var ore3 := {c0: 10, c1: 10, c2: 10}
	var prev3 := Mining.preview_extraction(ore3, [c2, c1, c0], 7)
	_check(prev3.extracted == 7 and prev3.deductions[c0] == 3 and prev3.deductions[c1] == 2 and prev3.deductions[c2] == 2,
		"round-robin tie-break order is top-to-bottom then left-to-right (3, 2, 2)")


func _test_mine_placement_and_no_move() -> void:
	var s := _base_state(7)
	var bp: String = s.mine_shapes[0]

	# 1. Move is disabled in v0.0.3 for all buildings.
	var mv := Placement.preview_place(s, rules, bounds, {
		"op": "move", "type": "MINE", "shape": bp, "anchor": Vector2i(20, 20), "rotation": 0, "mirror": false,
	}, 2)
	_check(not mv.ok and mv.reason.contains("搬迁"), "move operation rejected in v0.0.3")

	# 2. Direct digging of an unresolved 2x2 site cell is rejected.
	var site_cell: Vector2i = s.sites[0].cells[0]
	var dig_site := Placement.preview_dig(s, bounds, {"a": site_cell, "b": site_cell})
	_check(not dig_site.ok, "cannot dig unresolved site cell directly")

	# 3. Mine cannot be built on empty dug ground with no ore.
	var empty_anchor := Vector2i(-1, -1)
	for y in range(20, 27):
		for x in range(20, 27):
			var p := Placement.preview_place(s, rules, bounds, {
				"op": "build", "type": "MINE", "shape": bp, "anchor": Vector2i(x, y), "rotation": 0, "mirror": false,
			}, -1)
			if not p.ok and p.reason.contains("至少覆盖一格"):
				empty_anchor = Vector2i(x, y)
				break
		if empty_anchor.x >= 0:
			break
	_check(empty_anchor.x >= 0, "mine on non-ore dug ground rejected with ore requirement reason")

	# 4. Legal placement on START_1 succeeds and reports deposit_id + extractable ore.
	var valid_cmd := _find_valid_mine_cmd(s, bp, "START_1")
	_check(not valid_cmd.is_empty(), "found legal mine placement covering START_1")
	var ok_prev := Placement.preview_place(s, rules, bounds, valid_cmd, -1)
	_check(ok_prev.ok and ok_prev.deposit_id == "START_1" and int(ok_prev.extractable) > 0,
		"mine preview succeeds with deposit_id=START_1 and extractable=%d" % int(ok_prev.get("extractable", 0)))

	# 5. Multiple non-overlapping mines ARE allowed on the same deposit; overlapping cells remain blocked!
	var dep0_cells: Array = s.deposits[0].cells
	s.orders.append({"id": 10, "type": "MINE", "cells": [dep0_cells[0]], "deposit_id": "START_1", "work": 4, "progress": 0})
	var second_on_same := Mining.validate_mine_cells(s, [dep0_cells[1]])
	_check(second_on_same.ok and second_on_same.deposit_id == "START_1",
		"Mining.validate_mine_cells allows a second non-overlapping mine on the same deposit")
	# Overlapping a queued mine order's occupied cells is still rejected by Layout/Placement!
	s.orders.clear()
	s.orders.append({"id": 10, "type": "MINE", "cells": ok_prev.cells, "deposit_id": "START_1", "work": 4, "progress": 0})
	var overlap_prev := Placement.preview_place(s, rules, bounds, valid_cmd, -1)
	_check(not overlap_prev.ok, "overlapping an already-queued mine on the same deposit is still rejected")
	# Two completed non-overlapping mines on the same deposit mine simultaneously without interfering!
	s.orders.clear()
	s.buildings.append({"id": 11, "type": "MINE", "cells": [dep0_cells[0]], "deposit_id": "START_1", "labor_target": 1})
	s.buildings.append({"id": 12, "type": "MINE", "cells": [dep0_cells[1]], "deposit_id": "START_1", "labor_target": 1})
	var dual_rep := Month.resolve(s, rules)
	_check(dual_rep.mine_reports[11].actual == 1 and dual_rep.mine_reports[12].actual == 1 and dual_rep.income == 6,
		"two non-overlapping mines on the same deposit both mine simultaneously (income=6)")
	s.buildings.pop_back()
	s.buildings.pop_back()

	# 6. Removing the order / demolishing allows rebuilding on remaining ore cells.
	s.orders.clear()
	var rebuild := Placement.preview_place(s, rules, bounds, valid_cmd, -1)
	_check(rebuild.ok, "after canceling/demolishing, deposit can be mined again")

	# 7. Single mine may cover ore from two deposits; overlap is still rejected by placement.
	var cross_a: Vector2i = s.deposits[0].cells[0]
	var cross_b: Vector2i = s.deposits[1].cells[0]
	var cross_check := Mining.validate_mine_cells(s, [cross_a, cross_b])
	_check(cross_check.ok and int(cross_check.extractable) == int(s.ore[cross_a]) + int(s.ore[cross_b]),
		"single mine spanning two deposits is allowed and extracts covered ore from both")

	# 8. Fully depleted deposit cannot have a new mine placed on it.
	for c in s.deposits[0].cells:
		s.ore[c] = 0
	var dep_check := Mining.validate_mine_cells(s, s.deposits[0].cells)
	_check(not dep_check.ok, "cannot place mine on fully depleted deposit")


func _test_manual_labor_shortfall_and_depletion() -> void:
	var s := _base_state(7)
	# Give 6 goblins (6 labor).
	s.units.append({"id": 5, "type": "GOBLIN"})
	s.units.append({"id": 6, "type": "GOBLIN"})
	s.roster.GOBLIN = 6

	var m1_cells: Array = s.deposits[0].cells # 3 cells x 33 = 99 gold
	var m2_cells: Array = s.deposits[1].cells # 3 cells x 33 = 99 gold
	# New completed mines default to labor_target = 0 (do not auto-grab labor!).
	s.buildings.append({"id": 2, "type": "MINE", "cells": m1_cells, "labor_target": 0})
	s.buildings.append({"id": 3, "type": "MINE", "cells": m2_cells, "labor_target": 0})

	var r0 := Month.resolve(s, rules)
	_check(r0.income == 0 and r0.production == 0 and r0.available == 6,
		"labor_target=0: 0 income, 0 production labor, all 6 labor available for engineering")

	# Check 1 / 2 / 3 labor -> 3 / 6 / 9 gold.
	for target in [1, 2, 3]:
		s.buildings[1].labor_target = target
		var rt := Month.resolve(s, rules)
		_check(rt.income == target * 3 and rt.mine_reports[2].actual == target,
			"single mine target=%d -> income=%d" % [target, target * 3])

	# Baseline §5.2 test: 2 mines with 6 labor, switching both from 3->2 reduces income by 6 and frees 2 eng labor!
	s.buildings[1].labor_target = 3
	s.buildings[2].labor_target = 3
	var r_full := Month.resolve(s, rules)
	_check(r_full.income == 18 and r_full.production == 6 and r_full.available == 0,
		"2 mines at 3+3 with 6 labor -> 18 gold, 0 engineering labor")
	s.buildings[1].labor_target = 2
	s.buildings[2].labor_target = 2
	var r_two := Month.resolve(s, rules)
	_check(r_two.income == 12 and r_two.production == 4 and r_two.available == 2,
		"2 mines lowered to 2+2 -> 12 gold (-6) and +2 engineering labor")

	# Shortfall test: put 3 goblins in recovery (only 3 labor available while targets are 3+3).
	# Must allocate by completion order (mine 2 gets 3, mine 3 gets 0) and NEVER overwrite labor_target!
	s.buildings[1].labor_target = 3
	s.buildings[2].labor_target = 3
	s.units[3].recover_until = Vector2i(1, 3)
	s.units[4].recover_until = Vector2i(1, 3)
	s.units[5].recover_until = Vector2i(1, 3)
	var r_short := Month.resolve(s, rules)
	_check(r_short.labor == 3 and r_short.mine_reports[2].actual == 3 and r_short.mine_reports[3].actual == 0,
		"shortfall: 3 labor goes to earlier-completed mine 2 (3) then mine 3 (0)")
	_check(s.buildings[1].labor_target == 3 and s.buildings[2].labor_target == 3,
		"shortfall NEVER mutates building.labor_target")
	_check(r_short.mine_notices.is_empty(),
		"labor-pool shortage alone does not emit mine notices")

	# Depletion frees labor automatically for subsequent mines/orders without mutating labor_target!
	for c in m1_cells:
		s.ore[c] = 0
	var r_dep := Month.resolve(s, rules)
	_check(r_dep.mine_reports[2].actual == 0 and r_dep.mine_reports[2].depleted and r_dep.mine_reports[3].actual == 3 and r_dep.income == 9,
		"depleted mine 2 frees its 3 labor to mine 3 (income=9) while preserving labor_target")
	_check(s.buildings[1].labor_target == 3, "depleted mine preserves labor_target")

	# Verify apply_extractions matches preview 100%.
	var ore_before := Mining.covered_remaining(s.ore, m2_cells)
	Month.apply_extractions(s, r_dep)
	var ore_after := Mining.covered_remaining(s.ore, m2_cells)
	_check(ore_before - ore_after == r_dep.income,
		"apply_extractions deducts exact previewed income (%d -> %d, income=%d)" % [ore_before, ore_after, r_dep.income])

	# Dynamic max labor cap by remaining ore & GIFT_PICKAXE:
	# target=3, yield_per=3, rem_ore=5 -> max_labor=2, actual=2, income=5, freed 1 flows to orders!
	for u in s.units:
		u.erase("recover_until")
	s.ore[m1_cells[0]] = 5
	s.ore[m1_cells[1]] = 0
	s.ore[m1_cells[2]] = 0
	s.buildings[1].labor_target = 3
	s.buildings[2].labor_target = 0
	s.orders = [{"id": 99, "type": "MINE", "cells": [], "work": 10, "progress": 0}]
	var r_cap5 := Month.resolve(s, rules)
	var rep1: Dictionary = r_cap5.mine_reports[2]
	_check(rep1.max_labor == 2 and rep1.target == 2 and rep1.actual == 2 and rep1.income == 5 and rep1.depleted_now,
		"ore cap (rem=5, yield=3): max_labor=2, eff_target=2, actual=2, income=5, depleted_now=true")
	_check(r_cap5.available == 4 and r_cap5.assigned[99] == 4,
		"unused 1 labor flows to engineering orders (6 - 2 = 4 available)")
	_check(s.buildings[1].labor_target == 3, "ore cap NEVER mutates building.labor_target during forecast")
	_check(r_cap5.mine_notices.size() == 1 and r_cap5.mine_notices[0].depleted_now,
		"monthly report emits mine_notices on depletion")
	_check(int(r_cap5.mine_notices[0].get("unused", 0)) == 1,
		"ore cap reports 1 unused labor when target=3 and rem=5")
	# Mixed shortage: rem=5 caps labor at 2, but only 1 labor is available.
	# Unused must stay ore-caused (1), not raw_target - actual (2).
	s.ore[m1_cells[0]] = 5
	s.buildings[1].labor_target = 3
	s.buildings[2].labor_target = 0
	for i in range(1, s.units.size()):
		s.units[i].recover_until = Vector2i(1, 3)
	var r_mix := Month.resolve(s, rules)
	_check(r_mix.labor == 1 and r_mix.mine_reports[2].actual == 1 and not r_mix.mine_reports[2].depleted_now,
		"mixed shortage: rem=5, target=3, 1 labor -> actual=1 and mine stays open")
	_check(r_mix.mine_notices.size() == 1 and int(r_mix.mine_notices[0].get("unused", 0)) == 1,
		"mixed shortage reports only ore-caused unused labor")
	_check(Month.format_mine_notices(r_mix.mine_notices) == "金矿储量不足，本月少用 1 点{work}。",
		"mixed shortage notice uses ore-short copy")
	for u in s.units:
		u.erase("recover_until")
	# After applying extraction, next month rem_ore=0 -> max_labor=0, actual=0, no repeated notice!
	Month.apply_extractions(s, r_cap5)
	var r_next := Month.resolve(s, rules)
	_check(r_next.mine_reports[2].max_labor == 0 and r_next.mine_reports[2].actual == 0 and r_next.mine_notices.is_empty(),
		"next month after depletion: max_labor=0, actual=0, no duplicate notice")

	# Dynamic max labor with GIFT_PICKAXE in Y1 (yield_per=4): rem=4 -> max_labor=1; rem=5 -> max_labor=2; Y2 rem=4 -> max_labor=2!
	s.relics = ["GIFT_PICKAXE"]
	s.year = 1
	s.ore[m1_cells[0]] = 4
	var r_pick4 := Month.resolve(s, rules)
	_check(r_pick4.mine_reports[2].max_labor == 1 and r_pick4.mine_reports[2].actual == 1 and r_pick4.mine_reports[2].income == 4,
		"pickaxe Y1 (yield=4, rem=4): max_labor=1, actual=1, income=4")
	s.ore[m1_cells[0]] = 5
	var r_pick5 := Month.resolve(s, rules)
	_check(r_pick5.mine_reports[2].max_labor == 2 and r_pick5.mine_reports[2].actual == 2 and r_pick5.mine_reports[2].income == 5,
		"pickaxe Y1 (yield=4, rem=5): max_labor=2, actual=2, income=5")
	_check(r_pick5.mine_notices.size() == 1 and int(r_pick5.mine_notices[0].get("unused", 0)) == 1,
		"pickaxe Y1 rem=5 target=3 reports 1 unused labor")
	s.year = 2
	s.ore[m1_cells[0]] = 4
	var r_pick_y2 := Month.resolve(s, rules)
	_check(r_pick_y2.mine_reports[2].max_labor == 2 and r_pick_y2.mine_reports[2].actual == 2 and r_pick_y2.mine_reports[2].income == 4,
		"pickaxe expired in Y2 (yield=3, rem=4): max_labor=2, actual=2, income=4")


func _test_v003_month_no_core_no_lord_no_upkeep_and_hooks() -> void:
	var s := _base_state(7)
	# Put all 4 goblins in recovery -> 0 available labor!
	for u in s.units:
		u.recover_until = Vector2i(1, 3)
	s.orders.append({"id": 20, "type": "MINE", "cells": [Vector2i(20, 20)], "work": 4, "progress": 0})
	var r_zero := Month.resolve(s, rules)
	_check(r_zero.income == 0 and r_zero.upkeep == 0 and r_zero.lord == 0 and r_zero.available == 0 and r_zero.assigned[20] == 0,
		"0 labor: no core fixed income, no upkeep, NO 1-point lord fallback labor")

	# Restore goblins; test GIFT_TEMP_LABOR (+2 in Y1, 0 in Y2) & GIFT_PICKAXE (+1 gold/labor in Y1, still deducted from ore).
	for u in s.units:
		u.erase("recover_until")
	s.orders.clear()
	s.relics = ["GIFT_TEMP_LABOR", "GIFT_PICKAXE"]
	var m1_cells: Array = s.deposits[0].cells # 99 gold
	s.buildings.append({"id": 2, "type": "MINE", "cells": m1_cells, "labor_target": 3})
	var r_y1 := Month.resolve(s, rules)
	# 4 goblins + 2 temp = 6 labor; mine uses 3 -> 3 * (3 + 1) = 12 gold! Remaining 3 labor for orders.
	_check(r_y1.labor == 6 and r_y1.income == 12 and r_y1.mine_reports[2].remaining_after == 99 - 12 and r_y1.available == 3,
		"Y1 gifts: temp labor (+2 -> 6) & pickaxe (+1/labor -> 12 gold, ore 99->87)")

	# In Year 2, both Y1 gifts expire!
	s.year = 2
	var r_y2 := Month.resolve(s, rules)
	_check(r_y2.labor == 4 and r_y2.income == 9 and r_y2.available == 1,
		"Y2: temp labor & pickaxe expired (4 labor, 9 gold, 1 engineering)")

	# Monthly cap + pause hook (for Phase 4c ruins): 5 engineering labor with ruin capped at 3 -> 3 to ruin, 2 spills to next order!
	s.year = 1
	s.buildings[1].labor_target = 0 # all 6 labor -> engineering
	s.orders = [
		{"id": 30, "type": "RUIN", "cells": [], "work": 10, "progress": 0, "monthly_cap": 3, "paused": true},
		{"id": 31, "type": "RUIN", "cells": [], "work": 10, "progress": 0, "monthly_cap": 3, "paused": false},
		{"id": 32, "type": "MINE", "cells": [], "work": 4, "progress": 0},
	]
	var r_cap := Month.resolve(s, rules)
	_check(r_cap.assigned[30] == 0 and r_cap.assigned[31] == 3 and r_cap.assigned[32] == 3,
		"order hooks: paused skipped, monthly_cap=3 respected, leftover 3 labor spills to next order")


func _test_session_v003_end_to_end() -> void:
	var session := GameSession.new(rules, 11)
	var v := session.view()
	_check(v.phase == "pick_gift" and v.gold == 50 and v.mine_shapes.size() == 3 and v.deposits.size() == 4 and v.sites.size() == 11,
		"GameSession v0.0.3 init: pick_gift, 50 gold, 3 mine shapes, 4 deposits, 11 sites")
	var pick_g := str(v.gift_offers[0])
	for g in ["GIFT_SANATORIUM", "GIFT_COMPASS", "GIFT_VOUCHER", "GIFT_EXTRA_BP"]:
		if v.gift_offers.has(g):
			pick_g = g
			break
	_check(session.dispatch({"op": "pick_gift", "id": pick_g, "revision": v.revision}).ok,
		"GameSession v0.0.3 pick opening gift")
	v = session.view()
	_check(session.dispatch({"op": "pick_blueprints", "ids": ["BP_WORKSHOP", "BP_BONE_PILE"], "revision": v.revision}).ok,
		"GameSession v0.0.3 pick initial Y1 blueprints")
	v = session.view()

	# Build a mine on START_1 (costs 0 gold, 4 work -> finishes in 1 month with 4 goblins!).
	var bp: String = v.mine_shapes[0]
	var cmd := _find_valid_mine_cmd(v, bp, "START_1")
	_check(not cmd.is_empty(), "GameSession v0.0.3 found legal START_1 mine placement")
	cmd.revision = v.revision
	var res := session.dispatch(cmd)
	_check(res.ok, "GameSession v0.0.3 build MINE dispatched")
	v = session.view()
	_check(v.gold == 50 and v.orders.size() == 1 and v.orders[0].deposit_id == "START_1",
		"GameSession v0.0.3 build MINE costs 0 gold and records deposit_id")

	# End month 1 -> mine finishes (4 goblins = 4 work), gold stays 50 (no core income!).
	_check(session.dispatch({"op": "end", "revision": v.revision}).ok, "GameSession end month 1")
	v = session.view()
	_check(v.month == 2 and v.gold == 50 and v.buildings.size() == 2 and v.buildings[1].labor_target == 0,
		"month 2: mine completed with default labor_target=0 and 0 core income")

	# Move is rejected through GameSession.
	var mine_id: int = v.buildings[1].id
	var mv := session.dispatch({
		"op": "move", "id": mine_id, "type": "MINE", "shape": bp,
		"anchor": Vector2i(20, 20), "rotation": 0, "mirror": false, "revision": v.revision,
	})
	_check(not mv.ok, "GameSession v0.0.3 rejects move command")

	# Set labor to 3 -> forecast shows 9 gold income and 1 remaining engineering labor.
	_check(session.dispatch({"op": "set_labor", "id": mine_id, "labor": 3, "revision": v.revision}).ok,
		"GameSession set_labor=3 succeeds")
	v = session.view()
	var ore_before := Mining.covered_remaining(v.ore, v.buildings[1].cells)
	_check(v.forecast.income == 9 and v.forecast.available == 1,
		"GameSession set_labor=3 forecast: 9 income, 1 engineering labor")

	# End month 2 -> gold becomes 59, ore reduced by exactly 9!
	_check(session.dispatch({"op": "end", "revision": v.revision}).ok, "GameSession end month 2")
	v = session.view()
	var ore_after := Mining.covered_remaining(v.ore, v.buildings[1].cells)
	_check(v.gold == 59 and ore_before - ore_after == 9,
		"GameSession month 2 settled: gold=59 and covered ore deducted by 9")

	# Demolish mine -> 0 refund, deposit freed for rebuild!
	_check(session.dispatch({"op": "demolish", "id": mine_id, "revision": v.revision}).ok,
		"GameSession demolish mine succeeds")
	v = session.view()
	_check(v.gold == 59 and v.buildings.size() == 1,
		"GameSession demolish refunds 0 gold and removes mine")
	cmd.revision = v.revision
	_check(session.dispatch(cmd).ok, "GameSession can rebuild mine on same deposit after demolish")


func _find_valid_mine_cmd(state: Dictionary, shape: String, target_dep_id: String) -> Dictionary:
	for y in range(20, 28):
		for x in range(20, 28):
			for mirror in [false, true]:
				for rot in 4:
					var cmd := {
						"op": "build", "type": "MINE", "shape": shape,
						"anchor": Vector2i(x, y), "rotation": rot, "mirror": mirror,
					}
					var p := Placement.preview_place(state, rules, bounds, cmd, -1)
					if p.ok and p.get("deposit_id", "") == target_dep_id:
						return cmd
	return {}
