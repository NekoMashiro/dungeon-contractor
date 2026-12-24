extends SceneTree

const Session = preload("res://app/session.gd")
const SEED := 5

var rules: Dictionary
var failures := 0


func _initialize() -> void:
	rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	if not rules.has("wave_pools"):
		_check(false, "Production rules include the annual lineup pools")
	else:
		_test_draws()
		_test_campaign()
	print("Invasion lineup checks: %d failures" % failures)
	quit(int(failures > 0))


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _submit(game: Session, cmd: Dictionary) -> void:
	cmd.revision = game.view().revision
	var result := game.dispatch(cmd)
	_check(result.ok, "%s failed: %s" % [cmd.op, result.reason])


func _test_draws() -> void:
	for year in range(1, 4):
		var pool: Array = rules.wave_pools[str(year)]
		_check(pool.size() == (2 if year == 1 else 3), "Annual pool size")
		var seen := {}
		for seed_value in 72:
			var game := Session.new(rules, seed_value)
			_submit(game, {"op": "debug_date", "year": year, "month": 10})
			var lineup: Dictionary = game.view().hero_lineup
			_check(lineup in pool, "Only a full preset from the corresponding year can be drawn")
			seen[lineup.id] = seen.get(lineup.id, 0) + 1
			if seed_value == SEED:
				var repeated := Session.new(rules, seed_value)
				_submit(repeated, {"op": "debug_date", "year": year, "month": 12})
				_check(repeated.view().hero_lineup == lineup, "Skipping ahead reproduces the same draw")
		_check(seen.size() == pool.size(), "Every preset is drawn across seeds")
		for count in seen.values():
			_check(count > 8 and count < 55, "No preset dominates the seed sample")


func _test_campaign() -> void:
	# Strengthen this fixture's starting monsters to cover all three years with no recruitment.
	var fixture := rules.duplicate(true)
	fixture.monsters.GOBLIN.hp = 100000
	fixture.monsters.GOBLIN.attack = 9999
	var game := Session.new(fixture, SEED)
	for year in range(1, 4):
		for month in range(1, 10):
			_check(game.view().hero_lineup.is_empty(), "Lineup stays private through September")
			_submit(game, {"op": "end"})
		var intel: Dictionary = game.view()
		var lineup: Dictionary = intel.hero_lineup.duplicate(true)
		_check(intel.month == 10 and lineup in rules.wave_pools[str(year)], "October locks and reveals the lineup")
		intel.hero_lineup.heroes.clear()
		_check(game.view().hero_lineup == lineup, "Exposed snapshots cannot change the session lineup")
		for month in range(10, 13):
			_submit(game, {"op": "end"})
			_check(game.view().hero_lineup == lineup, "Settling the month preserves the lineup")
		_submit(game, {"op": "formation", "squads": [[1, 2, 3, 4]]})
		var prediction := game.predict()
		_check(game.view().hero_lineup == lineup and prediction.status == "ready", "Formation and reading the forecast preserve the lineup")
		_check(game.playtest_log().defenses.size() == year - 1, "Forecast does not create a battle log")
		_submit(game, {"op": "fight"})
		var report := game.view()
		var outcome: Dictionary = report.result
		_check(outcome.won and outcome.won == prediction.won and outcome.remaining == prediction.remaining,
			"Forecast matches the official battle")
		_check(report.history.back().hero_lineup == lineup and outcome.hero_lineup == lineup,
			"Official battle and report keep October's preset")
		var log := game.playtest_log()
		_check(log.rules_digest == fixture.digest, "Export identifies the exact rule set")
		var defense: Dictionary = log.defenses.back()
		_check(defense.lineup_id == lineup.id and defense.lineup_name == lineup.name
			and defense.heroes.map(func(hero): return hero.type) == lineup.heroes,
			"Defenses log the preset identity and hero order")
		var heroes: Array = outcome.encounters[0].heroes
		_check(heroes.map(func(hero): return hero.type) == lineup.heroes, "Battle uses the preset's ordered heroes")
		if year < 3:
			_submit(game, {"op": "next_year"})
	_check(game.playtest_log().months.size() == 36, "Three years still contain 36 monthly settlements")
