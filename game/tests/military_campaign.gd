extends SceneTree
## Legal seed-5 campaign with a recruitable corrosion / bat / stun army.

const Session = preload("res://app/session.gd")
const Battle = preload("res://domain/combat/battle.gd")
const Army = preload("res://domain/army/army.gd")
const FORMATIONS := {
	1: [[9, 10, 11, 12, 1, 2, 3, 4, 5, 6, 7, 8]],
	2: [[9, 10, 11, 12, 13, 14, 15, 1, 2, 3, 4]],
	3: [[17, 9, 10, 1, 2, 18, 11, 3, 12, 4, 5, 6, 7, 22, 13]],
}
const CAP := {1: 12, 2: 14, 3: 18}
const TROLL_FINAL := [[9, 10, 11, 17, 12, 13, 1, 14, 2, 15, 16]]
const Y2_REINFORCED := [[9, 10, 11, 12, 13, 14, 15, 16, 1, 2]]
const BAT_FINAL := [[17, 9, 11, 22, 12, 10, 2, 18, 21, 19, 3, 4]]
const ALTERNATE_FORMATIONS := {
	"Y2_ARMORED": Y2_REINFORCED,
	"Y2_ROGUES": Y2_REINFORCED,
}
# Historical two-squad fixture for isolating the effect of replacing slimes.
const SLIME_CONTROL := [[17, 9, 13, 14, 18, 19, 1, 2, 3], [20, 10, 15, 16, 22, 21, 4, 5, 6]]

var rules: Dictionary
var game: Session
var failures := 0


func _initialize() -> void:
	rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	var bundled := rules.duplicate(true)
	# Preserve the historical controls with their original opponents.
	rules.erase("wave_pools")
	game = Session.new(rules, 5)
	for year in range(1, 4):
		for month in range(1, 13):
			_plan(year * 100 + month)
			_send({"op": "end"})
		var before := game.view()
		if not _check(before.phase == "prepare", "Year ended in preparation"):
			break
		_check(Army.deploy_limit(rules, year) == {"squads": 1, "command": CAP[year]}, "Single-squad yearly limit")
		for team in FORMATIONS[year]:
			var command := 0
			for id in team:
				if _check(id <= before.units.size(), "Planned recruit arrived: %d" % id):
					command += int(rules.monsters[before.units[id - 1].type].command)
			_check(command <= CAP[year], "Planned team exceeds the command cap")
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
			_check(after.gold == 31 and after.ending == "victory", "Campaign ending and final balance")
			_slime_replacement_control(before)
	var log: Dictionary = game.playtest_log()
	_check(log.months.size() == 36 and log.defenses.size() == 3, "Full campaign recorded")
	_matchup_control()
	_troll_campaign()
	_skeleton_only_year_two(bundled)
	_pool_campaigns(bundled)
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


func _slime_replacement_control(snapshot: Dictionary) -> void:
	# Keep the original damage baseline for the historical two-squad comparison.
	var historical := rules.duplicate(true)
	historical.monsters.SKELETON.attack = 6
	var baseline := snapshot.duplicate(true)
	baseline.squads = SLIME_CONTROL
	var original := Battle.simulate(baseline, historical)
	_check(original.ok and original.won, "Historical slime control baseline")
	_check_effects(original)
	var slime: Dictionary = rules.monsters.SLIME
	for control in [
		[["GOBLIN", "SKELETON"], false, false],
		[["SKELETON", "SKELETON"], false, false],
		[["GOBLIN", "SKELETON"], true, true],
		[["SKELETON", "SKELETON"], true, true],
	]:
		var ready := snapshot.duplicate(true)
		ready.squads = SLIME_CONTROL.duplicate(true)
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
		var comparison := Battle.simulate(ready, historical)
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
	# Historical hypothetical opponent retained as a controlled matchup.
	var historical := rules.duplicate(true)
	historical.monsters.SKELETON.attack = 6
	var types := {"T": "TROLL", "O": "ORC", "S": "SKELETON", "G": "GOBLIN"}
	var units: Array = []
	var ids := {}
	for letter in "TTTOOOOSSSSGGGGGGGG":
		var id := units.size() + 1
		units.append({"id": id, "type": types[letter]})
		if not ids.has(letter):
			ids[letter] = []
		ids[letter].append(id)
	var alternate := historical.duplicate(true)
	alternate.waves["3"] = ["KNIGHT", "KNIGHT", "GUARD", "GUARD", "SCOUT",
		"EXECUTIONER", "ROGUE", "ROGUE", "SCOUT", "SCOUT"]
	var outcomes: Array = []
	for formation in ["TSSOOSGSOO", "TOSSSOOSGO"]:
		var available := ids.duplicate(true)
		var squad: Array = []
		var points := 0
		var spent := 0
		for letter in formation:
			squad.append(available[letter].pop_front())
			points += int(rules.monsters[types[letter]].command)
			spent += int(rules.monsters[types[letter]].cost)
		_check(points == 17 and spent == 234, "Matchup control: unchanged command and cost across orders")
		_check(Army.validate_formation([squad], units, rules, 3).is_empty(), "Matchup control: legal single squad")
		var state := {"year": 3, "units": units, "squads": [squad]}
		var fixed := Battle.simulate(state, historical)
		var other := Battle.simulate(state, alternate)
		_check(fixed.ok and other.ok, "Both matchups simulate successfully")
		outcomes.append([fixed, other])
		print("Matchup %s: fixed hero HP=%d, test hero HP=%d" % [formation, fixed.remaining, other.remaining])
	_check(outcomes[0][0].won and not outcomes[1][0].won,
		"The first order wins against the official wave")
	_check(outcomes[1][1].remaining < outcomes[0][1].remaining,
		"The same squad in the second order does better against the two-rogue wave")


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
		1: FORMATIONS[1],
		2: FORMATIONS[2],
		3: TROLL_FINAL,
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


func _skeleton_only_year_two(bundled: Dictionary) -> void:
	var squad := Array(range(1, CAP[2] + 1))
	var units: Array = squad.map(func(id): return {"id": id, "type": "SKELETON"})
	_check(Army.validate_formation([squad], units, bundled, 2).is_empty(), "Full skeleton squad is a legal deployment")
	for lineup in bundled.wave_pools["2"]:
		var result := Battle.simulate({
			"year": 2, "units": units, "squads": [squad], "hero_lineup": lineup,
		}, bundled)
		_check(result.ok and not result.won, "Pure skeletons do not beat %s" % lineup.id)


func _pool_campaigns(bundled: Dictionary) -> void:
	var pools: Dictionary = bundled.wave_pools
	for troll in [false, true]:
		var september := {}
		# First run production rules, then force each pool entry in a normal rematch.
		for pick in [-1, 0, 1, 2]:
			rules = bundled.duplicate(true)
			if pick >= 0:
				for year in pools:
					rules.wave_pools[year] = [pools[year][pick % pools[year].size()]]
			game = Session.new(rules, 5)
			for year in range(1, 4):
				var locked := {}
				for month in range(1, 13):
					if troll:
						_troll_plan(year * 100 + month)
					else:
						_plan(year * 100 + month)
					if month == 9:
						var before := game.view()
						var economy := [before.gold, before.units, before.orders, before.recruits, before.buildings]
						if pick == -1:
							september[year] = economy
						_check(before.hero_lineup.is_empty() and economy == september[year],
							"Each candidate starts with the same September economy")
					_send({"op": "end"})
					if month == 9:
						locked = game.view().hero_lineup
				var pool: Array = pools[str(year)]
				var index := pool.find(locked)
				if not _check(index >= 0 and (pick < 0 or index == pick % pool.size())
						and game.view().hero_lineup == locked, "Revealed candidate stays locked"):
					break
				var standard: Array = TROLL_FINAL if year == 3 and troll else FORMATIONS[year]
				var team: Array = standard if year == 3 and troll else ALTERNATE_FORMATIONS.get(locked.id, standard)
				var before := game.view()
				if not troll and locked.id == "Y3_VOLLEY":
					var with_bats := before.duplicate(true)
					with_bats.squads = BAT_FINAL
					var bat_result := Battle.simulate(with_bats, rules)
					_check(bat_result.ok and bat_result.won, "Bat lineup still beats the volley with 5-attack skeletons")
				before.squads = standard
				var unadapted := Battle.simulate(before, rules)
				_send({"op": "formation", "squads": team})
				var prediction: Dictionary = game.view().oracle
				_send({"op": "fight"})
				var after := game.view()
				var log := game.playtest_log()
				if not _check(after.phase == "report" and after.result.won, "Defended every candidate legally"):
					break
				var defense: Dictionary = log.defenses.back()
				_check(after.result.hero_lineup == locked and after.history.back().hero_lineup == locked
					and defense.lineup_id == locked.id and prediction.won == after.result.won
					and prediction.remaining == after.result.remaining, "Prediction, battle, report and log agree")
				print("Pool troll=%s pick=%d Y%d %s gold=%d before_hero_HP=%d after_hero_HP=%d monster_HP=%d" % [
					troll, pick, year, locked.id, after.gold, unadapted.remaining, after.result.remaining,
					_remaining_monster_hp(after.result)])
				if year < 3:
					_send({"op": "next_year"})
				else:
					_check(after.ending == "victory" and log.months.size() == 36 and log.defenses.size() == 3
						and not after.debug_used, "Full unassisted three-year defense")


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
		# A third Troll was never deployed and no longer fits the October budget.
		305, 308:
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
