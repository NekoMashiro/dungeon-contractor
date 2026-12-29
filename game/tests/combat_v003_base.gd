extends SceneTree
## Phase 1a tests: generic invasion/camp combat interface, 3 new camp abilities,
## all 9 ancient camps base simulation, and dual-context oracle.

const Battle = preload("res://domain/combat/battle.gd")
const Oracle = preload("res://domain/combat/oracle.gd")

var checks := 0
var failures := 0
var rules: Dictionary


func _initialize() -> void:
	rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	_test_rightmost_targeting()
	_test_archer_priority_armor_le()
	_test_front_armor_break_order_and_floor()
	_test_front_armor_break_unlocks_damage()
	_test_pulsing_flesh_front_three()
	_test_all_nine_camps_base_simulation()
	_test_oracle_dual_context_and_tactics_cap()
	_test_relic_order_normalization()
	print("Phase 1a combat base checks: %d, failures: %d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func _make_state(squad_types: Array, relics: Array = [], year: int = 1) -> Dictionary:
	var units: Array = []
	var ids: Array = []
	for i in squad_types.size():
		units.append({"id": i + 1, "type": squad_types[i]})
		ids.append(i + 1)
	return {
		"year": year,
		"units": units,
		"squads": [ids] if not ids.is_empty() else [],
		"relics": relics.duplicate(),
		"hero_lineup": rules.wave_pools[str(year)][0].duplicate(true),
	}


func _test_rightmost_targeting() -> void:
	# Murloc Hook attacks rightmost alive unit; when rightmost dies, switches to next rightmost.
	var custom := rules.duplicate(true)
	custom.monsters["TANK"] = {"hp": 1000, "attack": 100, "armor": 0, "interval_ms": 2000, "population": 1}
	custom.monsters["MID"] = {"hp": 150, "attack": 10, "armor": 0, "interval_ms": 2000, "population": 1}
	custom.monsters["TAIL"] = {"hp": 90, "attack": 10, "armor": 0, "interval_ms": 2000, "population": 1}
	custom.camp_monsters["HOOK_TEST"] = {
		"hp": 1000, "attack": 90, "armor": 0, "interval_ms": 1000, "ability": "rightmost",
	}
	var state := _make_state(["TANK", "MID", "TAIL"])
	var res := Battle.simulate_battle(state, custom, {
		"mode": "camp", "camp_id": "TEST_HOOK", "enemies": ["HOOK_TEST"], "enemy_relics": [],
	})
	_check(res.ok and res.mode == "camp", "rightmost: camp sim ok")
	var evs: Array = res.encounters[0].events
	# t=1000: HOOK_TEST hits TAIL (idx 2) for 90 -> kills TAIL
	# t=2000: TANK hits enemy, MID hits enemy, HOOK_TEST hits MID (idx 1) for 90 -> MID hp=60
	# t=3000: HOOK_TEST hits MID (idx 1) for 60 -> kills MID
	# t=4000: TANK hits enemy, HOOK_TEST hits TANK (idx 0) for 90
	var hook_hits: Array = []
	for e in evs:
		if e.side == 1:
			hook_hits.append([e.time, e.target, e.damage, e.killed])
	_check(hook_hits.size() >= 4, "rightmost: at least 4 hook hits")
	_check(hook_hits[0] == [1000, 2, 90, true], "rightmost: first hit kills index 2")
	_check(hook_hits[1] == [2000, 1, 90, false], "rightmost: second hit retargets index 1")
	_check(hook_hits[2] == [3000, 1, 60, true], "rightmost: third hit kills index 1")
	_check(hook_hits[3] == [4000, 0, 90, false], "rightmost: fourth hit retargets index 0")


func _test_archer_priority_armor_le() -> void:
	# Global Archer rule (Round 2): 1200ms interval, priority_armor_le (<=20 armor front-to-back, no re-sort, fallback front-to-back, no duplicates).
	_check(int(rules.heroes.ARCHER.interval_ms) == 1200 and str(rules.heroes.ARCHER.ability) == "priority_armor_le"
		and int(rules.heroes.ARCHER.target_count) == 3 and int(rules.heroes.ARCHER.effect) == 20,
		"archer global config: 1200ms, priority_armor_le, target_count=3, effect=20")
	# 1. Mixed armor [40 (TROLL), 20 (ORC), 0 (GOBLIN), 10 (M10), 0 (GOBLIN)]:
	#    Must pick indices 1 (20), 2 (0), 3 (10) in front-to-back order (NOT re-sorted to 2,4,3; includes ==20!).
	var custom_a := rules.duplicate(true)
	custom_a.monsters["M10"] = {"hp": 300, "attack": 10, "armor": 10, "interval_ms": 5000, "population": 1}
	var res1 := Battle.simulate_battle(_make_state(["TROLL", "ORC", "GOBLIN", "M10", "GOBLIN"]), custom_a, {
		"mode": "invasion", "enemies": ["ARCHER"],
	})
	var a1: Array = res1.encounters[0].events.filter(func(e): return e.side == 1 and e.time == 1200)
	_check(a1.size() == 3 and a1.map(func(e): return e.target) == [1, 2, 3],
		"archer priority_armor_le: picks <=20 front-to-back [1(20), 2(0), 3(10)] without re-sorting")
	_check(a1[0].damage == 20 and a1[1].damage == 40 and a1[2].damage == 30,
		"archer priority_armor_le damages: 40-20=20, 40-0=40, 40-10=30")

	# 2. Fewer than 3 low-armor units [40 (TROLL), 30 (SKELETON), 10 (BAT_SWARM), 40 (TROLL)]:
	#    Pass 1 picks [2 (armor 10)]; Pass 2 fills front-to-back from >20 -> [0, 1] => final [2, 0, 1].
	var res2 := Battle.simulate_battle(_make_state(["TROLL", "SKELETON", "BAT_SWARM", "TROLL"]), rules, {
		"mode": "invasion", "enemies": ["ARCHER"],
	})
	var a2: Array = res2.encounters[0].events.filter(func(e): return e.side == 1 and e.time == 1200)
	_check(a2.size() == 3 and a2.map(func(e): return e.target) == [2, 0, 1],
		"archer priority_armor_le fallback: picks [2] then fills front-to-back [0, 1] without duplicates")

	# 3. Fewer than 3 total enemies [40 (TROLL), 30 (SKELETON)]: only 2 distinct hits, no double-hit.
	var res3 := Battle.simulate_battle(_make_state(["TROLL", "SKELETON"]), rules, {
		"mode": "invasion", "enemies": ["ARCHER"],
	})
	var a3: Array = res3.encounters[0].events.filter(func(e): return e.side == 1 and e.time == 1200)
	_check(a3.size() == 2 and a3.map(func(e): return e.target) == [0, 1],
		"archer priority_armor_le with 2 enemies: hits [0, 1] once each")

	# 4. Dynamic armor drop: enemy Shatter Cannon strips front Skeleton (30->20) -> now <=20 so Archer prioritizes index 0!
	var res4 := Battle.simulate_battle(_make_state(["SKELETON", "GOBLIN", "GOBLIN", "GOBLIN"]), rules, {
		"mode": "invasion", "enemies": ["ARCHER"], "enemy_relics": ["CAMP_SHATTER_CANNON"],
	})
	var a4: Array = res4.encounters[0].events.filter(func(e): return e.side == 1 and e.time == 1200)
	_check(a4.size() == 3 and a4.map(func(e): return e.target) == [0, 1, 2],
		"archer priority_armor_le reacts dynamically after armor drops to 20")

	# 5. Y3_VOLLEY wave has 11 heroes with 5 archers.
	var y3_volley := {}
	for w in rules.wave_pools["3"]:
		if w.id == "Y3_VOLLEY":
			y3_volley = w
	_check(y3_volley.get("heroes", []).size() == 11 and y3_volley.get("heroes", []).count("ARCHER") == 5,
		"Y3_VOLLEY has 11 heroes including 5 ARCHER units")


func _test_front_armor_break_order_and_floor() -> void:
	# Blast Miner: attacks front 3, deals HP damage BEFORE reducing each target's armor by 10 (min 0).
	var custom := rules.duplicate(true)
	custom.monsters["A"] = {"hp": 200, "attack": 10, "armor": 25, "interval_ms": 5000, "population": 1}
	custom.monsters["B"] = {"hp": 200, "attack": 10, "armor": 5, "interval_ms": 5000, "population": 1}
	custom.monsters["C"] = {"hp": 200, "attack": 10, "armor": 0, "interval_ms": 5000, "population": 1}
	custom.monsters["D"] = {"hp": 200, "attack": 10, "armor": 40, "interval_ms": 5000, "population": 1}
	var state := _make_state(["A", "B", "C", "D"])
	var res := Battle.simulate_battle(state, custom, {
		"mode": "camp", "camp_id": "TEST_MINER", "enemies": ["BLAST_MINER"], "enemy_relics": [],
	})
	_check(res.ok, "blast miner: sim ok")
	var evs: Array = res.encounters[0].events
	# BLAST_MINER: attack=55, interval=1800, target_count=3, effect=10
	# First volley at 1800ms:
	# - A (armor 25): dmg = 55-25 = 30, then armor 25->15 (armor_lost=10)
	# - B (armor 5):  dmg = 55-5 = 50, then armor 5->0 (armor_lost=5)
	# - C (armor 0):  dmg = 55-0 = 55, armor stays 0 (no armor_lost)
	# - D (index 3):  not hit!
	_check(evs[0].time == 1800 and evs[0].target == 0 and evs[0].damage == 30 and evs[0].get("armor_lost", 0) == 10,
		"blast miner hit 1 on A: damage before break (30), armor_lost=10")
	_check(evs[1].time == 1800 and evs[1].target == 1 and evs[1].damage == 50 and evs[1].get("armor_lost", 0) == 5,
		"blast miner hit 1 on B: damage 50, armor floored at 0 (armor_lost=5)")
	_check(evs[2].time == 1800 and evs[2].target == 2 and evs[2].damage == 55 and not evs[2].has("armor_lost"),
		"blast miner hit 1 on C: damage 55, no armor_lost when already 0")
	# Second volley at 3600ms:
	# - A now has armor 15 -> dmg = 55-15 = 40, then armor 15->5 (armor_lost=10)
	# - B now has armor 0 -> dmg = 55
	_check(evs[3].time == 3600 and evs[3].target == 0 and evs[3].damage == 40 and evs[3].get("armor_lost", 0) == 10,
		"blast miner hit 2 on A: uses broken armor (40 dmg), armor_lost=10")
	_check(evs[4].time == 3600 and evs[4].target == 1 and evs[4].damage == 55 and not evs[4].has("armor_lost"),
		"blast miner hit 2 on B: 0 armor -> 55 dmg")
	# Verify fewer than 3 targets works cleanly.
	var two := _make_state(["A", "B"])
	var res2 := Battle.simulate_battle(two, custom, {
		"mode": "camp", "camp_id": "TEST_MINER2", "enemies": ["BLAST_MINER"], "enemy_relics": [],
	})
	_check(res2.ok and res2.encounters[0].events[0].target == 0 and res2.encounters[0].events[1].target == 1
		and res2.encounters[0].events[2].time == 3600,
		"blast miner with only 2 targets hits both without error")


func _test_front_armor_break_unlocks_damage() -> void:
	# Initially Blast Miner (55 atk) deals 0 to 60-armor target, and target deals 0 to miner (10 armor).
	# Must NOT trigger stalemate because armor break reduces 60->50 and unlocks damage!
	var custom := rules.duplicate(true)
	custom.monsters["WALL"] = {"hp": 100, "attack": 5, "armor": 60, "interval_ms": 2000, "population": 1}
	var state := _make_state(["WALL"])
	var res := Battle.simulate_battle(state, custom, {
		"mode": "camp", "camp_id": "TEST_UNLOCK", "enemies": ["BLAST_MINER"], "enemy_relics": [],
	})
	_check(res.ok and not res.won, "front_armor_break breaks through 60 armor instead of false stalemate")
	var miner_events: Array = res.encounters[0].events.filter(func(e): return e.side == 1)
	_check(miner_events[0].damage == 0 and miner_events[0].get("armor_lost", 0) == 10,
		"first miner hit does 0 dmg but strips 10 armor")
	_check(miner_events[1].damage == 5 and miner_events[1].get("armor_lost", 0) == 10,
		"second miner hit deals 5 dmg and strips another 10 armor")


func _test_pulsing_flesh_front_three() -> void:
	# Pulsing Flesh (7200 HP, 90 atk, 1800ms, front 3) hits front 3 monsters simultaneously.
	var state := _make_state(["SKELETON", "SKELETON", "GOBLIN", "GOBLIN"])
	var res := Battle.simulate_battle(state, rules, {
		"mode": "camp", "camp_id": "CAMP_FLESH", "enemy_relics": [],
	})
	_check(res.ok, "pulsing flesh camp sim ok")
	var boss_first: Array = res.encounters[0].events.filter(func(e): return e.side == 1 and e.time == 1800)
	_check(boss_first.size() == 3, "pulsing flesh hits 3 targets at 1800ms")
	_check(boss_first[0].target == 0 and boss_first[0].damage == 60, "front skeleton takes 90-30=60")
	_check(boss_first[1].target == 1 and boss_first[1].damage == 60, "second skeleton takes 90-30=60")
	_check(boss_first[2].target == 2 and boss_first[2].damage == 90, "third goblin takes 90")


func _test_all_nine_camps_base_simulation() -> void:
	_check(rules.camps.size() == 9, "rules_v003 has 9 ancient camps")
	var squad := ["TROLL", "SKELETON_GIANT", "ORC", "SLIME", "BAT_SWARM", "GOBLIN"] # 4+3+2+1+1+1 = 12 pop
	var state := _make_state(squad)
	var before := state.duplicate(true)
	for camp_id in rules.camps:
		var camp: Dictionary = rules.camps[camp_id]
		var res := Battle.simulate_battle(state, rules, {"mode": "camp", "camp_id": camp_id})
		var replay := Battle.simulate_battle(state, rules, {"mode": "camp", "camp_id": camp_id})
		_check(res.ok, "camp %s simulates cleanly" % camp_id)
		_check(res == replay, "camp %s deterministic replay" % camp_id)
		_check(res.mode == "camp" and res.camp_id == camp_id, "camp %s metadata" % camp_id)
		_check(res.enemy_relics == [camp.relic], "camp %s records its bound relic" % camp_id)
		_check(res.encounters[0].heroes.size() == camp.garrison.size(), "camp %s garrison size" % camp_id)
		var expected_hp := 0
		for u in camp.garrison:
			expected_hp += int(rules.camp_monsters[u].hp)
		_check(res.initial == expected_hp, "camp %s initial HP sum (%d)" % [camp_id, expected_hp])
	_check(state == before, "camp simulations do not mutate input state")


func _test_oracle_dual_context_and_tactics_cap() -> void:
	# 1. Camp oracle matches official battle & produces distinct keys per camp / relic / order.
	var squad := ["TROLL", "ORC", "SKELETON", "SLIME", "BAT_SWARM", "GOBLIN", "GOBLIN", "GOBLIN"] # 4+2+1+1+1+3=12
	var state := _make_state(squad)
	var wolf_opt := {"mode": "camp", "camp_id": "CAMP_WOLVES"}
	var rock_opt := {"mode": "camp", "camp_id": "CAMP_ROCKS"}
	var pred_wolf := Oracle.predict_battle(state, rules, wolf_opt)
	var fight_wolf := Battle.simulate_battle(state, rules, wolf_opt)
	_check(pred_wolf.status == "ready", "oracle camp ready")
	_check(pred_wolf.won == fight_wolf.won and pred_wolf.remaining == fight_wolf.remaining,
		"oracle camp matches official fight")
	if not pred_wolf.won:
		_check(pred_wolf.summary.begins_with("守军剩余"), "camp defeat summary mentions 守军")

	var pred_rock := Oracle.predict_battle(state, rules, rock_opt)
	_check(pred_rock.key != pred_wolf.key, "different camp changes snapshot_key")

	var inv_pred := Oracle.predict_battle(state, rules)
	_check(inv_pred.key != pred_wolf.key, "invasion vs camp changes snapshot_key")

	var with_relic := state.duplicate(true)
	with_relic.relics = ["SHOP_STEEL_SHIELD"]
	var pred_relic := Oracle.predict_battle(with_relic, rules, wolf_opt)
	_check(pred_relic.key != pred_wolf.key, "adding relic changes snapshot_key")

	# 2. Invalid camp ID -> error; empty squad -> empty.
	var bad_camp := Oracle.predict_battle(state, rules, {"mode": "camp", "camp_id": "NO_SUCH_CAMP"})
	_check(bad_camp.status == "error" and bad_camp.title == "无法预测", "unknown camp returns error status")
	var empty_state := _make_state([])
	var empty_pred := Oracle.predict_battle(empty_state, rules, wolf_opt)
	_check(empty_pred.status == "empty", "empty squad on camp returns empty status")

	# 3. SHOP_TACTICS grants +1 population cap (12 -> 13) for BOTH invasion AND camp!
	var thirteen: Array = []
	for i in 13:
		thirteen.append("GOBLIN")
	var s13 := _make_state(thirteen, [])
	_check(Oracle.predict_battle(s13, rules).status == "illegal", "13 pop illegal on invasion without tactics")
	_check(Oracle.predict_battle(s13, rules, wolf_opt).status == "illegal", "13 pop illegal on camp without tactics")
	s13.relics = ["SHOP_TACTICS"]
	_check(Oracle.predict_battle(s13, rules).status == "ready", "13 pop legal on invasion with SHOP_TACTICS")
	_check(Oracle.predict_battle(s13, rules, wolf_opt).status == "ready", "13 pop legal on camp with SHOP_TACTICS")


func _test_relic_order_normalization() -> void:
	# Regardless of input acquisition order, relics normalize to fixed global order 01..30 without duplicates.
	var normalized := Battle.normalize_relics(
		["RUIN_DEATH_DRUM", "SHOP_STEEL_SHIELD", "RUIN_TWIN_MIRROR", "SHOP_STEEL_SHIELD", "GIFT_LOAN"],
		rules
	)
	_check(normalized == ["GIFT_LOAN", "SHOP_STEEL_SHIELD", "RUIN_TWIN_MIRROR", "RUIN_DEATH_DRUM"],
		"relics deduplicate and sort by fixed global order (1, 9, 25, 30)")
