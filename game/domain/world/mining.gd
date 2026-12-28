extends RefCounted
## Finite gold deposit placement checks and round-robin ore extraction (v0.0.3 §1.3).


static func sort_cells(cells: Array) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in cells:
		out.append(c)
	out.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return a.x < b.x if a.y == b.y else a.y < b.y
	)
	return out


static func deposit_index(state: Dictionary) -> Dictionary:
	var cell_to_deposit := {}
	for deposit in state.get("deposits", []):
		for cell in deposit.cells:
			cell_to_deposit[cell] = str(deposit.id)
	return cell_to_deposit


static func active_mine_deposits(state: Dictionary, except_id: int = -1) -> Dictionary:
	var cell_to_dep := deposit_index(state)
	var used := {}
	for item in state.get("buildings", []) + state.get("orders", []):
		if item.type != "MINE" or int(item.get("id", -1)) == except_id:
			continue
		var dep_id := str(item.get("deposit_id", ""))
		if dep_id.is_empty():
			for cell in item.cells:
				if cell_to_dep.has(cell):
					dep_id = str(cell_to_dep[cell])
					break
		if not dep_id.is_empty():
			used[dep_id] = int(item.get("id", 0))
	return used


static func validate_mine_cells(state: Dictionary, cells: Array, except_id: int = -1) -> Dictionary:
	var ore: Dictionary = state.get("ore", {})
	var cell_to_dep := deposit_index(state)
	var sorted := sort_cells(cells)
	var covered_ore: Array[Vector2i] = []
	var total_ore := 0
	var deposit_id := ""

	for cell in sorted:
		var dep: String = str(cell_to_dep.get(cell, ""))
		if not dep.is_empty():
			if deposit_id.is_empty():
				deposit_id = dep
			elif deposit_id != dep:
				return {
					"ok": false, "reason": "单座金矿不能同时跨越两处矿床",
					"deposit_id": "", "ore_cells": [], "extractable": 0,
				}
		var rem := int(ore.get(cell, 0))
		if rem > 0:
			covered_ore.append(cell)
			total_ore += rem

	if covered_ore.is_empty() or total_ore <= 0:
		return {
			"ok": false, "reason": "金矿须至少覆盖一格仍有储量的矿格",
			"deposit_id": deposit_id, "ore_cells": [], "extractable": 0,
		}

	return {
		"ok": true, "reason": "",
		"deposit_id": deposit_id, "ore_cells": covered_ore, "extractable": total_ore,
	}


static func covered_remaining(ore: Dictionary, cells: Array) -> int:
	var total := 0
	for cell in cells:
		total += maxi(0, int(ore.get(cell, 0)))
	return total


## Current gold yield per 1 actual mining labor (accounts for Year-1 GIFT_PICKAXE +1 bonus).
static func yield_per_labor(state: Dictionary, rules: Dictionary) -> int:
	var definition: Dictionary = rules.get("buildings", {}).get("MINE", {})
	var base_yield := int(definition.get("yield_per_work", 3))
	var bonus := 0
	var relics: Array = state.get("relics", [])
	if relics.has("GIFT_PICKAXE"):
		var params: Array = rules.get("relics", {}).get("GIFT_PICKAXE", {}).get("params", [])
		var max_year := int(params[1]) if params.size() > 1 else 1
		if int(state.get("year", 1)) <= max_year:
			bonus = int(params[0]) if params.size() > 0 else 1
	return maxi(1, base_yield + bonus)


## Dynamic maximum assignable labor (0..3) for a mine given remaining covered ore and current yield per labor.
static func effective_max_labor(state: Dictionary, rules: Dictionary, cells: Array) -> int:
	var definition: Dictionary = rules.get("buildings", {}).get("MINE", {})
	var base_max := int(definition.get("labor", 3))
	var rem_ore := covered_remaining(state.get("ore", {}), cells)
	if rem_ore <= 0:
		return 0
	var ypl := yield_per_labor(state, rules)
	var ore_cap := (rem_ore + ypl - 1) / ypl
	return mini(base_max, ore_cap)


## Round-robin extraction across covered cells with remaining ore in top-to-bottom, left-to-right order.
## Shared by both monthly forecast preview and actual monthly settlement.
static func preview_extraction(ore: Dictionary, cells: Array, target_output: int) -> Dictionary:
	var sorted := sort_cells(cells)
	var live: Array[Vector2i] = []
	var pool := {}
	var total_avail := 0
	for cell in sorted:
		var rem := maxi(0, int(ore.get(cell, 0)))
		if rem > 0:
			live.append(cell)
			pool[cell] = rem
			total_avail += rem

	var deductions := {}
	var wanted := maxi(0, target_output)
	var extracted := 0
	if wanted > 0 and total_avail > 0:
		var left := mini(wanted, total_avail)
		while left > 0:
			var progressed := false
			for cell in live:
				if left == 0:
					break
				var cur: int = pool[cell]
				if cur > 0:
					pool[cell] = cur - 1
					deductions[cell] = int(deductions.get(cell, 0)) + 1
					extracted += 1
					left -= 1
					progressed = true
			if not progressed:
				break

	return {
		"extracted": extracted,
		"deductions": deductions,
		"remaining_before": total_avail,
		"remaining_after": total_avail - extracted,
		"depleted": total_avail - extracted <= 0,
	}


static func apply_deductions(ore: Dictionary, deductions: Dictionary) -> void:
	for cell in deductions:
		var cur := maxi(0, int(ore.get(cell, 0)))
		ore[cell] = maxi(0, cur - int(deductions[cell]))
