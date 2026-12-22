extends SceneTree
## Legal seed-5 campaign with a recruitable corrosion / bat / stun army.

const Session = preload("res://app/session.gd")
const Battle = preload("res://domain/combat/battle.gd")
const FORMATIONS := {
	1: [[9, 10, 11, 12, 1, 2, 3, 4, 5, 6, 7, 8]],
	2: [[9, 10, 13, 14, 15, 16, 1], [11, 12, 2, 3, 4, 5, 6, 7, 8]],
	3: [[17, 9, 13, 14, 18, 19, 1, 2, 3], [20, 10, 15, 16, 22, 21, 4, 5, 6]],
}
const CAP := {1: 12, 2: 12, 3: 14}

var rules: Dictionary
var game: Session
var failures := 0


func _initialize() -> void:
	rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	game = Session.new(rules, 5)
	for year in range(1, 4):
		for month in range(1, 13):
			_plan(year * 100 + month)
			_send({"op": "end"})
		var before := game.view()
		if not _check(before.phase == "prepare", "Year ended in preparation"):
			break
		for team in FORMATIONS[year]:
			var command := 0
			for id in team:
				if _check(id <= before.units.size(), "Planned recruit arrived: %d" % id):
					command += int(rules.monsters[before.units[id - 1].type].command)
			_check(command <= CAP[year], "Planned team exceeds candidate command cap")
		_send({"op": "formation", "squads": FORMATIONS[year]})
		_send({"op": "fight"})
		var after := game.view()
		print("Military campaign Y%d: gold=%d, won=%s, hero HP=%d" % [
			year, after.gold, after.result.get("won", false), after.result.get("remaining", -1)])
		if not _check(after.result.get("won", false), "Year %d defended" % year):
			break
		if year < 3:
			_send({"op": "next_year"})
		else:
			_check(after.gold == 59 and after.ending == "victory", "Campaign ending and final balance")
			_check_effects(after.result)
			_slime_replacement_control(before, after.result)
	var log: Dictionary = game.playtest_log()
	_check(log.months.size() == 36 and log.defenses.size() == 3, "Full campaign recorded")
	_matchup_control()
	_troll_campaign()
	print("Military campaign failures: %d" % failures)
	quit(0 if failures == 0 else 1)


func _check_effects(result: Dictionary) -> void:
	var seen := {}
	for encounter in result.encounters:
		for event in encounter.events:
			var team: Array = encounter.monsters if event.side == 0 else encounter.heroes
			var type: String = team[event.actor].type
			seen[type] = true
			if event.has("armor_lost"):
				seen["armor_lost"] = true
			if event.has("delay_ms"):
				seen["delay_ms"] = true
	for item in ["BAT_SWARM", "ROGUE", "ARCHER", "armor_lost", "delay_ms"]:
		_check(seen.has(item), "Campaign exercised %s" % item)


func _slime_replacement_control(snapshot: Dictionary, original: Dictionary) -> void:
	var slime: Dictionary = rules.monsters.SLIME
	for control in [
		[["GOBLIN", "SKELETON"], false, false],
		[["SKELETON", "SKELETON"], false, false],
		[["GOBLIN", "SKELETON"], true, true],
		[["SKELETON", "SKELETON"], true, true],
	]:
		var ready := snapshot.duplicate(true)
		ready.squads = FORMATIONS[3].duplicate(true)
		var gold_delta := 0
		for i in ready.squads.size():
			var squad: Array = ready.squads[i]
			var id := 0
			for j in squad.size():
				if ready.units[squad[j] - 1].type != "SLIME":
					continue
				id = squad[j]
				ready.units[id - 1].type = control[0][i]
				var replacement: Dictionary = rules.monsters[control[0][i]]
				for key in ["population", "command", "recruit", "maintenance", "labor"]:
					_check(replacement[key] == slime[key], "Slime control matches %s" % key)
				gold_delta += int(replacement.cost) - int(slime.cost)
				if control[1]:
					squad.remove_at(j)
					squad.insert(1, id)
				break
			_check(id > 0, "One real slime was replaced per squad")
		_check(absi(gold_delta) <= 4, "Slime control costs nearly the same gold")
		var comparison := Battle.simulate(ready, rules)
		_check(comparison.ok and comparison.won == control[2], "Slime role control: %s" % [control])
		var surviving := _remaining_monster_hp(comparison)
		if comparison.won:
			_check(surviving < _remaining_monster_hp(original),
				"Retuned defense still loses more HP than the slime formation")
		print("Slime control %s regrouped=%s delta gold=%+d: hero HP=%d, monster HP=%d" % [
			control[0], control[1], gold_delta, comparison.remaining, surviving])


func _remaining_monster_hp(result: Dictionary) -> int:
	# All rounds before the last deployed squad ended with no surviving defenders.
	if result.encounters.is_empty():
		return 0
	var hp := 0
	for unit in result.encounters.back().monsters:
		hp += unit.hp
	return hp


func _matchup_control() -> void:
	# Same affordable roster, comparable deployments, and no alternate wave in the shipped pool.
	var types := {"T": "TROLL", "O": "ORC", "S": "SKELETON", "G": "GOBLIN"}
	var units: Array = []
	var ids := {}
	for letter in "TTTOOOOSSSSGGGGGGGG":
		var id := units.size() + 1
		units.append({"id": id, "type": types[letter]})
		if not ids.has(letter):
			ids[letter] = []
		ids[letter].append(id)
	var alternate := rules.duplicate(true)
	alternate.waves["3"] = ["KNIGHT", "KNIGHT", "GUARD", "GUARD", "SCOUT",
		"EXECUTIONER", "ROGUE", "ROGUE", "SCOUT", "SCOUT"]
	for formation in [["TSSOOGGGG", "TSSOOGGGG"], ["SSOTTGG", "SSOTGGGGGG"]]:
		var available := ids.duplicate(true)
		var squads: Array = []
		var spent := 0
		for row in formation:
			var squad: Array = []
			var points := 0
			for letter in row:
				squad.append(available[letter].pop_front())
				points += int(rules.monsters[types[letter]].command)
				spent += int(rules.monsters[types[letter]].cost)
			_check(points == 14, "Matchup control: 14 points per squad")
			squads.append(squad)
		_check(spent == 316, "Matchup control: comparable deployment cost")
		var state := {"year": 3, "units": units, "squads": squads}
		var fixed := Battle.simulate(state, rules)
		var other := Battle.simulate(state, alternate)
		var expects_fixed: bool = formation[0].begins_with("T")
		_check(fixed.ok and other.ok and fixed.won == expects_fixed and other.won != expects_fixed,
			"The same roster changes deployment between the two year-three threats")
		print("Matchup %s: fixed hero HP=%d, test hero HP=%d" % [formation, fixed.remaining, other.remaining])


func _check(ok: bool, label: String) -> bool:
	if not ok:
		failures += 1
		push_error(label)
	return ok


func _send(cmd: Dictionary) -> void:
	var before := game.view()
	cmd.revision = before.revision
	var result := game.dispatch(cmd)
	_check(result.ok, "Y%d M%d %s: %s" % [before.year, before.month, cmd.op, result.reason])


func _build(type: String, x: int, y: int) -> void:
	_send({"op": "build", "type": type, "shape": "DEN8" if type == "DEN_L" else "SQUARE",
		"anchor": Vector2i(x, y), "rotation": 0, "mirror": false})


func _dig(x1: int, y1: int, x2: int, y2: int) -> void:
	_send({"op": "dig", "a": Vector2i(x1, y1), "b": Vector2i(x2, y2)})


func _recruit(type: String, quantity := 1) -> void:
	_send({"op": "recruit", "type": type, "count": quantity})


func _troll_campaign() -> void:
	game = Session.new(rules, 5)
	var formations := {
		1: [[9, 10, 11, 12, 1, 2, 3, 4, 5, 6, 7, 8]],
		2: [[9, 10, 13, 14, 15, 16, 1], [11, 12, 2, 3, 4, 5, 6, 7, 8]],
		3: [[19, 17, 15, 13, 11, 9], [18, 16, 14, 12, 10, 8, 7, 6, 5]],
	}
	for year in range(1, 4):
		for month in range(1, 13):
			_troll_plan(year * 100 + month)
			_send({"op": "end"})
		var before := game.view()
		if not _check(before.phase == "prepare", "Troll year ended in preparation"):
			return
		for team in formations[year]:
			var command := 0
			for id in team:
				if _check(id <= before.units.size(), "Troll recruit arrived: %d" % id):
					command += int(rules.monsters[before.units[id - 1].type].command)
			_check(command <= CAP[year], "Troll team exceeds yearly command cap")
		_send({"op": "formation", "squads": formations[year]})
		_send({"op": "fight"})
		var after := game.view()
		print("Troll campaign Y%d: gold=%d, won=%s, hero HP=%d" % [
			year, after.gold, after.result.get("won", false), after.result.get("remaining", -1)])
		if not _check(after.result.get("won", false), "Troll year %d defended" % year):
			return
		if year < 3:
			_send({"op": "next_year"})
		else:
			_check(after.ending == "victory", "Troll campaign ending")
	var log: Dictionary = game.playtest_log()
	_check(log.months.size() == 36 and log.defenses.size() == 3, "Troll campaign recorded")


func _troll_plan(date: int) -> void:
	match date:
		101:
			_build("MINE", 9, 7)
			_build("RECRUIT", 9, 11)
			_recruit("GOBLIN", 2)
		102:
			_build("MINE", 13, 7)
			_recruit("GOBLIN", 2)
		104: _build("DEN", 13, 11)
		108: _recruit("SKELETON", 4)
		110: _dig(15, 8, 16, 11)
		201: _dig(15, 7, 18, 12)
		203:
			_build("DEN", 15, 8)
			_build("RECRUIT", 15, 11)
		204, 208: _recruit("ORC", 2)
		206: _build("DEN", 17, 8)
		210: _dig(9, 13, 14, 15)
		301:
			_dig(9, 4, 16, 6)
			_dig(17, 7, 20, 12)
		302:
			_build("DEN", 17, 11)
		303:
			_build("DEN_L", 9, 4)
			_build("RECRUIT", 13, 4)
		305, 308, 310:
			_recruit("TROLL")


func _plan(date: int) -> void:
	match date:
		101:
			_build("MINE", 9, 7)
			_build("RECRUIT", 9, 11)
			_recruit("GOBLIN", 2)
		102:
			_build("MINE", 13, 7)
			_recruit("GOBLIN", 2)
		104: _build("DEN", 13, 11)
		108: _recruit("SKELETON", 4)
		110: _dig(15, 8, 16, 11)
		201: _dig(15, 7, 18, 12)
		203:
			_build("DEN", 15, 8)
			_build("RECRUIT", 15, 11)
		204, 208: _recruit("ORC", 2)
		206: _build("DEN", 17, 8)
		210: _dig(9, 13, 14, 15)
		301:
			_dig(9, 4, 16, 6)
			_dig(17, 7, 20, 12)
		303:
			_build("DEN_L", 9, 4)
			_build("RECRUIT", 13, 4)
		305, 308: _recruit("SKELETON_GIANT")
		306, 310: _recruit("SLIME")
		307, 309: _recruit("BAT_SWARM")
