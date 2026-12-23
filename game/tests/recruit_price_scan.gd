extends SceneTree
## Manual balance scan: mono-unit and two-unit-type squads, on a fresh Y3 battlefield.

const Battle = preload("res://domain/combat/battle.gd")
const Army = preload("res://domain/army/army.gd")
const BUDGET := 230

var rules: Dictionary
var lineups: Array
var cheapest: Dictionary
var budget_best: Dictionary
var heavy_best: Dictionary
var other_best: Dictionary
var seen := {}


func _initialize() -> void:
	rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	lineups = rules.wave_pools["3"]
	var cap := int(Army.deploy_limit(rules, 3).command)
	var types: Array = rules.monsters.keys()
	for i in types.size():
		var a: String = types[i]
		var ca := int(rules.monsters[a].command)
		for na in range(1, floori(cap / float(ca)) + 1):
			_test(_order(a, na, "", 0, false))
			for j in range(i + 1, types.size()):
				var b: String = types[j]
				var cb := int(rules.monsters[b].command)
				for nb in range(1, floori((cap - na * ca) / float(cb)) + 1):
					_test(_order(a, na, b, nb, false))
					_test(_order(b, nb, a, na, false))
					_test(_order(a, na, b, nb, true))
					_test(_order(b, nb, a, na, true))
	print("Y3: %d squads, %d simulations; hire budget %d" % [seen.size(), seen.size() * lineups.size(), BUDGET])
	for lineup in lineups:
		var id: String = lineup.id
		print("%s: cheapest win %s; budget best %s; no-budget Troll %s; no-budget without Troll %s" % [
			id, cheapest.get(id, {}), budget_best.get(id, {}), heavy_best.get(id, {}), other_best.get(id, {})])
	quit()


func _order(a: String, na: int, b: String, nb: int, interleave: bool) -> Array:
	var order: Array = []
	for i in (maxi(na, nb) if interleave else na):
		if i < na:
			order.append(a)
		if interleave and i < nb:
			order.append(b)
	if not interleave:
		for i in nb:
			order.append(b)
	return order


func _test(order: Array) -> void:
	if seen.has(order):
		return
	seen[order] = true
	var units: Array = []
	var squad: Array = []
	var gold := 0
	var points := 0
	var counts := {}
	for type in order:
		var id := units.size() + 1
		units.append({"id": id, "type": type})
		squad.append(id)
		gold += int(rules.monsters[type].cost)
		points += int(rules.monsters[type].command)
		counts[type] = int(counts.get(type, 0)) + 1
	for lineup in lineups:
		var id: String = lineup.id
		var result := Battle.simulate({
			"year": 3, "units": units, "squads": [squad], "hero_lineup": lineup,
		}, rules)
		assert(result.ok)
		var hp := 0
		if result.won:
			for unit in result.encounters.back().monsters:
				hp += int(unit.hp)
		var score := hp if result.won else -int(result.remaining)
		var row := {"gold": gold, "command": points, "counts": counts, "margin": score}
		if result.won and (not cheapest.has(id) or gold < cheapest[id].gold
				or (gold == cheapest[id].gold and hp > cheapest[id].margin)):
			cheapest[id] = row
		if gold <= BUDGET:
			_record_best(budget_best, id, row)
		_record_best(heavy_best if counts.has("TROLL") else other_best, id, row)


func _record_best(best: Dictionary, id: String, row: Dictionary) -> void:
	if not best.has(id) or row.margin > best[id].margin or (row.margin == best[id].margin and row.gold < best[id].gold):
		best[id] = row
