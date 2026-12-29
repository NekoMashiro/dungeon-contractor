extends SceneTree
## Phase 0 regression: v0.0.3 10x combat scale equivalence & unified population deploy cap.

const Battle = preload("res://domain/combat/battle.gd")
const Army = preload("res://domain/army/army.gd")

var checks := 0
var failures := 0
var v002: Dictionary
var v003: Dictionary


func _initialize() -> void:
	v003 = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	v002 = _derive_1x_baseline(v003)
	_check_tables()
	_check_tenfold_battles()
	_check_fireball_rounding_scale()
	_check_v003_deploy_population_cap()
	_check_y1_rush_update()
	print("Phase 0 scale regression checks: %d, failures: %d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _derive_1x_baseline(src: Dictionary) -> Dictionary:
	var base := src.duplicate(true)
	base.version = "0.0.2-1x"
	for group in ["monsters", "heroes"]:
		for key in base[group]:
			var u: Dictionary = base[group][key]
			_check(int(u.hp) % 10 == 0 and int(u.attack) % 10 == 0 and int(u.armor) % 10 == 0,
				"%s.%s base stats are exact multiples of 10" % [group, key])
			u.hp = int(u.hp) / 10
			u.attack = int(u.attack) / 10
			u.armor = int(u.armor) / 10
			if str(u.get("ability", "")) in ["corrode", "priority_armor_le"]:
				_check(int(u.effect) % 10 == 0, "%s.%s %s effect is multiple of 10" % [group, key, u.ability])
				u.effect = int(u.effect) / 10
	return base


func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func _check_tables() -> void:
	_check(v003.version == "0.0.3", "rules_v003 version is 0.0.3")
	for group in ["monsters", "heroes"]:
		for key in v002[group]:
			var old: Dictionary = v002[group][key]
			var cur: Dictionary = v003[group][key]
			_check(int(cur.hp) == int(old.hp) * 10, "%s.%s hp 10x" % [group, key])
			_check(int(cur.attack) == int(old.attack) * 10, "%s.%s attack 10x" % [group, key])
			_check(int(cur.armor) == int(old.armor) * 10, "%s.%s armor 10x" % [group, key])
			_check(int(cur.interval_ms) == int(old.interval_ms), "%s.%s interval unchanged" % [group, key])
			if str(old.get("ability", "")) in ["corrode", "priority_armor_le"]:
				_check(int(cur.effect) == int(old.effect) * 10, "%s.%s %s effect 10x" % [group, key, old.ability])
			else:
				_check(int(cur.get("effect", 0)) == int(old.get("effect", 0)), "%s.%s effect unchanged" % [group, key])


func _make_state(year: int, squads_by_type: Array, heroes: Array) -> Dictionary:
	var units: Array = []
	var squads: Array = []
	var next_id := 1
	for squad_types in squads_by_type:
		var squad_ids: Array = []
		for type in squad_types:
			units.append({"id": next_id, "type": type})
			squad_ids.append(next_id)
			next_id += 1
		squads.append(squad_ids)
	return {
		"year": year,
		"units": units,
		"squads": squads,
		"hero_lineup": {"id": "TEST", "name": "test", "heroes": heroes.duplicate()},
	}


func _assert_tenfold(label: String, year: int, squads_by_type: Array, heroes: Array) -> void:
	var s2 := _make_state(year, squads_by_type, heroes)
	var s3 := _make_state(year, squads_by_type, heroes)
	var r2 := Battle.simulate(s2, v002)
	var r3 := Battle.simulate(s3, v003)
	_check(r2.ok and r3.ok, "%s: both simulate ok" % label)
	_check(r2.won == r3.won, "%s: same won (%s vs %s)" % [label, r2.won, r3.won])
	_check(r2.duration == r3.duration, "%s: same duration (%d vs %d)" % [label, r2.duration, r3.duration])
	_check(r3.initial == r2.initial * 10, "%s: initial HP 10x" % label)
	_check(r3.remaining == r2.remaining * 10, "%s: remaining HP 10x" % label)
	_check(r2.encounters.size() == r3.encounters.size(), "%s: encounter count" % label)
	for ei in mini(r2.encounters.size(), r3.encounters.size()):
		var e2: Dictionary = r2.encounters[ei]
		var e3: Dictionary = r3.encounters[ei]
		_check(e2.duration == e3.duration, "%s enc %d: duration" % [label, ei])
		_check(e3.damage == e2.damage * 10, "%s enc %d: damage 10x" % [label, ei])
		_check(e2.events.size() == e3.events.size(), "%s enc %d: event count (%d vs %d)" % [label, ei, e2.events.size(), e3.events.size()])
		for i in mini(e2.events.size(), e3.events.size()):
			var a: Dictionary = e2.events[i]
			var b: Dictionary = e3.events[i]
			var same_meta: bool = (
				a.time == b.time and a.side == b.side and a.actor == b.actor
				and a.target == b.target and a.killed == b.killed
				and int(a.get("delay_ms", 0)) == int(b.get("delay_ms", 0))
			)
			var tenfold_vals: bool = (
				int(b.damage) == int(a.damage) * 10
				and int(b.hp) == int(a.hp) * 10
				and int(b.get("armor_lost", 0)) == int(a.get("armor_lost", 0)) * 10
			)
			if not (same_meta and tenfold_vals):
				_check(false, "%s enc %d event %d mismatch: old=%s new=%s" % [label, ei, i, a, b])
				return
		_check(true, "%s enc %d: all %d events exact 10x match" % [label, ei, e2.events.size()])


func _check_tenfold_battles() -> void:
	# 1. Year 1 balanced wave with baseline & mixed squads.
	var y1_bal: Array = v002.wave_pools["1"][0].heroes
	_assert_tenfold("Y1 balanced / goblins+skeletons", 1,
		[["SKELETON", "SKELETON", "SKELETON", "GOBLIN", "GOBLIN", "GOBLIN", "GOBLIN"]], y1_bal)
	_assert_tenfold("Y1 balanced / slime+orc+bats", 1,
		[["ORC", "SKELETON", "SLIME", "BAT_SWARM", "GOBLIN", "GOBLIN"]], y1_bal)

	# 2. Year 2 all three waves (balanced, armored, double rogues) including slime corrosion & giant stun.
	for entry in v002.wave_pools["2"]:
		_assert_tenfold("Y2 %s / full mix" % entry.id, 2,
			[["SKELETON_GIANT", "ORC", "SKELETON", "SLIME", "SLIME", "BAT_SWARM", "BAT_SWARM", "GOBLIN"]],
			entry.heroes)

	# 3. Year 3 all three waves (including Executioner & Archers & Rogues).
	for entry in v002.wave_pools["3"]:
		_assert_tenfold("Y3 %s / troll+giant+slime+bats" % entry.id, 3,
			[["TROLL", "SKELETON_GIANT", "ORC", "SLIME", "BAT_SWARM", "GOBLIN"]],
			entry.heroes)

	# 4. Multi-squad carryover & armor restoration across encounters.
	_assert_tenfold("multi-squad corrode+stun carryover", 2,
		[["SLIME", "SKELETON_GIANT", "GOBLIN"], ["TROLL", "ORC", "BAT_SWARM"]],
		v002.wave_pools["2"][1].heroes)


func _check_fireball_rounding_scale() -> void:
	# v0.0.3 first-playtest balance: front 2 enemies, 25% independent integer floor, capped at 200 per target.
	var params: Array = v003.relics.SHOP_FIREBALL_TRAP.params
	var count := int(params[0])
	var pct := int(params[1])
	var cap := int(params[2])
	_check(count == 2 and pct == 25 and cap == 200, "fireball params from workbook: [2, 25, 200]")
	for pair in [[270, 67], [330, 82], [420, 105], [700, 175], [800, 200], [900, 200]]:
		var hp := int(pair[0])
		var expected := int(pair[1])
		var dmg := mini(cap, (hp * pct) / 100)
		_check(dmg == expected, "fireball hp %d -> %d (expected %d)" % [hp, dmg, expected])


func _check_v003_deploy_population_cap() -> void:
	# Bat Swarm: population=1 (was command=2 in v0.0.2). 12 Bat Swarms must fit in 12 population!
	var units: Array = []
	for i in 14:
		units.append({"id": i + 1, "type": "BAT_SWARM"})
	var twelve := Array(range(1, 13))
	var thirteen := Array(range(1, 14))
	var fourteen := Array(range(1, 15))
	for year in [1, 2, 3]:
		_check(Army.validate_formation([twelve], units, v003, year).is_empty(),
			"Y%d accepts 12 population (12 bat swarms)" % year)
		_check(not Army.validate_formation([thirteen], units, v003, year).is_empty(),
			"Y%d rejects 13 population without tactics relic" % year)
		var bonus := Army.deploy_cap_bonus(["SHOP_TACTICS"], v003)
		_check(bonus == 1, "SHOP_TACTICS grants +1 deploy capacity")
		_check(Army.validate_formation([thirteen], units, v003, year, bonus).is_empty(),
			"Y%d accepts 13 population with SHOP_TACTICS" % year)
		_check(not Army.validate_formation([fourteen], units, v003, year, bonus).is_empty(),
			"Y%d rejects 14 population even with SHOP_TACTICS" % year)
		_check(not Army.validate_formation([[1], [2]], units, v003, year).is_empty(),
			"Y%d still rejects 2 squads" % year)


func _check_y1_rush_update() -> void:
	var rush := {}
	for entry in v003.wave_pools["1"]:
		if entry.id == "Y1_RUSH":
			rush = entry
	_check(rush.get("heroes", []) == ["KNIGHT", "SCOUT", "SCOUT", "SCOUT"],
		"Y1_RUSH updated to KNIGHT + 3x SCOUT")
