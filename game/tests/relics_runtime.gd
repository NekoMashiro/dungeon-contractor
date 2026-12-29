extends SceneTree
## Phase 1c tests: runtime attack modifiers & periodic relics (#19-#24),
## stacking rules, slime corrosion exclusions, same-tick priority, and stalemate guards.

const Battle = preload("res://domain/combat/battle.gd")
const Oracle = preload("res://domain/combat/oracle.gd")

var checks := 0
var failures := 0
var rules: Dictionary


func _initialize() -> void:
	rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	_test_ambush_both_sides_and_slime()
	_test_deep_slash_both_sides_and_multi_target()
	_test_ambush_plus_deep_slash_plus_ethereal()
	_test_ethereal_both_sides()
	_test_shell_chime_interval_and_floor()
	_test_flesh_surge_rounding_and_same_tick()
	_test_miasma_same_tick_and_zero_floor()
	_test_high_tier_camps_with_oracle()
	print("Phase 1c runtime relic checks: %d, failures: %d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func _state(squad: Array, relics: Array = [], year: int = 1) -> Dictionary:
	var units: Array = []
	var ids: Array = []
	for i in squad.size():
		units.append({"id": i + 1, "type": squad[i]})
		ids.append(i + 1)
	return {
		"year": year,
		"units": units,
		"squads": [ids],
		"relics": relics.duplicate(),
		"hero_lineup": rules.wave_pools[str(year)][0].duplicate(true),
	}


func _test_ambush_both_sides_and_slime() -> void:
	# #19 Ambush: first 6 HP-damaging attacks ignore armor; Slime corrode does NOT consume a charge.
	# Goblin (50 atk, 1000ms) + Slime (corrode 10, 1500ms) vs 70-armor Shell Beetle (400 HP).
	# Without ambush Goblin deals 0 until armor < 50; WITH ambush first 6 Goblin hits deal full 50 (ignoring armor)!
	var custom := rules.duplicate(true)
	custom.camp_monsters["TANK_BEETLE"] = {"hp": 1000, "attack": 10, "armor": 70, "interval_ms": 5000}
	var res := Battle.simulate_battle(_state(["GOBLIN", "SLIME"], ["CAMP_AMBUSH"]), custom, {
		"mode": "camp", "camp_id": "T_AMBUSH", "enemies": ["TANK_BEETLE"], "enemy_relics": [],
	})
	_check(res.ok, "ambush: breaks 70 armor without stalemate")
	var gob_hits: Array = res.encounters[0].events.filter(func(e): return e.side == 0 and e.actor == 0)
	var slime_hits: Array = res.encounters[0].events.filter(func(e): return e.side == 0 and e.actor == 1)
	_check(not slime_hits.is_empty() and not slime_hits[0].get("ambush", false),
		"ambush: slime corrode does not consume or trigger ambush")
	for i in 6:
		_check(gob_hits[i].damage == 50 and gob_hits[i].get("ambush", false),
			"ambush: goblin hit %d ignores armor (50 dmg)" % (i + 1))
	# 7th goblin hit at 7000ms: slime corroded 4 times (1500,3000,4500,6000 -> armor 70->30), so 7th hit is normal 50-30=20!
	_check(not gob_hits[6].get("ambush", false) and gob_hits[6].damage == 20,
		"ambush: 7th hit uses normal armor (50-30=20) after 6 charges spent")

	# Camp enemy side (CAMP_BANDITS): first 6 bandit attacks ignore player's armor (Troll has 40 armor).
	var bandits := Battle.simulate_battle(_state(["TROLL", "TROLL"], []), rules, {
		"mode": "camp", "camp_id": "CAMP_BANDITS",
	})
	var b_hits: Array = bandits.encounters[0].events.filter(func(e): return e.side == 1)
	# All 9 bandits swing at 1100ms: first 6 deal full 80 (ignoring Troll's 40 armor), 7th-9th deal 80-40=40!
	_check(b_hits[0].damage == 80 and b_hits[5].damage == 80, "camp bandits: first 6 hits ignore armor (80 dmg)")
	_check(b_hits[6].damage == 40 and not b_hits[6].get("ambush", false), "camp bandits: 7th hit reduced by armor (40 dmg)")


func _test_deep_slash_both_sides_and_multi_target() -> void:
	# #20 Deep Slash: first 4 HP-damaging attacks boost attack to 180% floor BEFORE armor.
	# Multi-target (Bat Swarm, 40 atk -> floor(40*1.8)=72 crit vs 3 enemies) consumes only 1 charge for all 3 targets!
	# Put a slow pacifist tank in front so Bat Swarm survives past 1000ms to fire its 1300ms volley.
	var custom_t := rules.duplicate(true)
	custom_t.monsters["SHIELD_WALL"] = {"hp": 2000, "attack": 1, "armor": 0, "interval_ms": 9000, "population": 1}
	var res := Battle.simulate_battle(_state(["SHIELD_WALL", "BAT_SWARM"], ["CAMP_DEEP_SLASH"]), custom_t, {
		"mode": "invasion", "enemies": ["SCOUT", "SCOUT", "SCOUT"],
	})
	var evs: Array = res.encounters[0].events.filter(func(e): return e.side == 0 and e.actor == 1)
	# Volley 1 at 1300ms: all 3 scouts (10 armor) take 72 - 10 = 62 each, all marked crit, only 1 charge used.
	_check(evs.size() >= 3 and evs[0].time == 1300 and evs[0].damage == 62 and evs[0].get("crit", false), "deep slash multi-target hit 1")
	_check(evs.size() >= 3 and evs[1].time == 1300 and evs[1].damage == 62 and evs[1].get("crit", false), "deep slash multi-target hit 2")
	_check(evs.size() >= 3 and evs[2].time == 1300 and evs[2].damage == 62 and evs[2].get("crit", false), "deep slash multi-target hit 3")
	# Check exact 4 volleys crit and 5th volley normal using tanky dummies.
	var custom := rules.duplicate(true)
	custom.heroes["DUMMY"] = {"hp": 2000, "attack": 1, "armor": 10, "interval_ms": 5000}
	var res2 := Battle.simulate_battle(_state(["BAT_SWARM", "SLIME"], ["CAMP_DEEP_SLASH"]), custom, {
		"mode": "invasion", "enemies": ["DUMMY", "DUMMY", "DUMMY"],
	})
	var bat_hits: Array = res2.encounters[0].events.filter(func(e): return e.side == 0 and e.actor == 0)
	# 4 volleys × 3 targets = 12 crit events; Slime corrodes all three 10-armor dummies by 4500ms!
	# So at 5200ms (4th volley), dummies have 0 armor -> 72 crit dmg; at 6500ms (5th volley) -> 40 normal dmg!
	_check(bat_hits[11].damage == 72 and bat_hits[11].get("crit", false), "deep slash: 4th volley still crits (72 vs 0 armor)")
	_check(bat_hits[12].damage == 40 and not bat_hits[12].get("crit", false), "deep slash: 5th volley normal (40, slime did not spend charge)")

	# Camp enemy side (CAMP_MURLOCS): first 4 attacks crit (floor(90*1.8) = 162 before armor).
	var murlocs := Battle.simulate_battle(_state(["TROLL", "TROLL"], []), rules, {
		"mode": "camp", "camp_id": "CAMP_MURLOCS",
	})
	var m_hits: Array = murlocs.encounters[0].events.filter(func(e): return e.side == 1)
	# 5 sword murlocs swing at 1200ms vs Troll (40 armor): first 4 deal 162-40=122, 5th deals 90-40=50!
	_check(m_hits[0].damage == 122 and m_hits[3].damage == 122, "camp murlocs: first 4 attacks crit (122 dmg)")
	_check(m_hits[4].damage == 50 and not m_hits[4].get("crit", false), "camp murlocs: 5th attack normal (50 dmg)")


func _test_ambush_plus_deep_slash_plus_ethereal() -> void:
	# §4.2: Ambush + Deep Slash trigger together = armor-ignoring crit (each spends 1 charge).
	# Against Ethereal: attacker STILL spends Ambush & Deep Slash, defender spends Ethereal, HP damage = 0!
	var custom := rules.duplicate(true)
	custom.camp_monsters["SPIRIT"] = {"hp": 2000, "attack": 10, "armor": 40, "interval_ms": 5000}
	var res := Battle.simulate_battle(_state(["ORC"], ["CAMP_AMBUSH", "CAMP_DEEP_SLASH"]), custom, {
		"mode": "camp", "camp_id": "T_COMBO", "enemies": ["SPIRIT"], "enemy_relics": ["CAMP_ETHEREAL"],
	})
	var hits: Array = res.encounters[0].events.filter(func(e): return e.side == 0)
	# Orc atk=120, Spirit armor=40.
	# Hits 1..4: blocked by Ethereal (0 dmg), AND consume all 4 Deep Slash charges + 4 of 6 Ambush charges!
	for i in 4:
		_check(hits[i].damage == 0 and hits[i].get("ethereal_blocked", false)
			and hits[i].get("ambush", false) and hits[i].get("crit", false),
			"combo hit %d: blocked by ethereal (0 dmg) while spending ambush & deep slash" % (i + 1))
	# Hits 5..6: Ethereal & Deep Slash are BOTH gone, Ambush has 2 charges left -> armor-ignoring 120 dmg!
	_check(hits[4].damage == 120 and hits[4].get("ambush", false) and not hits[4].get("crit", false),
		"combo hit 5: only ambush remains -> 120 dmg")
	_check(hits[5].damage == 120 and hits[5].get("ambush", false) and not hits[5].get("crit", false),
		"combo hit 6: last ambush charge -> 120 dmg")
	# Hit 7: all charges exhausted -> normal 120 - 40 = 80 dmg!
	_check(hits[6].damage == 80 and not hits[6].get("ambush", false),
		"combo hit 7: normal armor applies -> 80 dmg")

	# Without Ethereal: Ambush + Deep Slash = armor-ignoring 180% crit (floor(120*1.8) = 216 dmg)!
	var no_eth := Battle.simulate_battle(_state(["ORC"], ["CAMP_AMBUSH", "CAMP_DEEP_SLASH"]), custom, {
		"mode": "camp", "camp_id": "T_COMBO2", "enemies": ["SPIRIT"], "enemy_relics": [],
	})
	var h2: Array = no_eth.encounters[0].events.filter(func(e): return e.side == 0)
	_check(h2[0].damage == 216 and h2[0].get("ambush", false) and h2[0].get("crit", false),
		"ambush + deep slash without ethereal: floor(120*1.8) = 216 armor-ignoring crit")
	_check(h2[4].damage == 120 and h2[4].get("ambush", false) and not h2[4].get("crit", false),
		"after 4 crits spent, 5th hit still has ambush (120)")


func _test_ethereal_both_sides() -> void:
	# #21 Camp side (CAMP_GHOSTS): 1 multi-target volley (Bat Swarm) blocked in 1 charge, all 3 targets take 0.
	# Put a slow tank in front so Goblin & Bat Swarm survive past 3000ms.
	var custom_g := rules.duplicate(true)
	custom_g.monsters["SLOW_TANK"] = {"hp": 5000, "attack": 10, "armor": 0, "interval_ms": 9000, "population": 1}
	var res := Battle.simulate_battle(_state(["SLOW_TANK", "BAT_SWARM", "GOBLIN"], []), custom_g, {
		"mode": "camp", "camp_id": "CAMP_GHOSTS",
	})
	# t=1000: Goblin hits Ghost -> blocked (#1).
	# t=1300: Bat Swarm hits 3 Ghosts -> all 3 blocked in ONE charge (#2).
	# t=2000: Goblin hits Ghost -> blocked (#3).
	# t=2600: Bat Swarm hits 3 Ghosts -> all 3 blocked in ONE charge (#4).
	# t=3000: Goblin hits Ghost -> deals full 50 damage!
	var p_hits: Array = res.encounters[0].events.filter(func(e): return e.side == 0)
	_check(p_hits.size() >= 9, "ghosts: enough player hits recorded")
	_check(p_hits[0].time == 1000 and p_hits[0].damage == 0 and p_hits[0].get("ethereal_blocked", false), "ghosts block #1 (goblin)")
	_check(p_hits[1].time == 1300 and p_hits[1].damage == 0 and p_hits[3].time == 1300 and p_hits[3].damage == 0,
		"ghosts block #2 (entire 3-target bat volley in 1 charge)")
	_check(p_hits[4].time == 2000 and p_hits[4].damage == 0, "ghosts block #3 (goblin)")
	_check(p_hits[5].time == 2600 and p_hits[5].damage == 0 and p_hits[7].time == 2600 and p_hits[7].damage == 0,
		"ghosts block #4 (second 3-target bat volley)")
	var t3000: Array = p_hits.filter(func(e): return e.time == 3000)
	_check(not t3000.is_empty() and t3000[0].damage == 50 and not t3000[0].get("ethereal_blocked", false),
		"ghosts: 5th player action at 3000ms deals full 50 dmg")

	# Player side Ethereal vs Archer (front 3 volley): entire 3-target volley consumes 1 charge.
	var p_eth := Battle.simulate_battle(_state(["GOBLIN", "GOBLIN", "GOBLIN"], ["CAMP_ETHEREAL"]), rules, {
		"mode": "invasion", "enemies": ["ARCHER"],
	})
	var a_hits: Array = p_eth.encounters[0].events.filter(func(e): return e.side == 1)
	_check(a_hits.size() >= 3 and a_hits[0].damage == 0 and a_hits[1].damage == 0 and a_hits[2].damage == 0,
		"player ethereal: blocks all 3 hits of archer volley at 1100ms")


func _test_shell_chime_interval_and_floor() -> void:
	# #22 Shell Chime: -20ms per attack (applies to NEXT attack), min 100ms; slime also accelerates.
	var custom := rules.duplicate(true)
	custom.monsters["FAST"] = {"hp": 5000, "attack": 10, "armor": 0, "interval_ms": 130, "population": 1}
	custom.heroes["PUNCHBAG"] = {"hp": 5000, "attack": 1, "armor": 0, "interval_ms": 5000}
	var res := Battle.simulate_battle(_state(["GOBLIN", "SLIME"], ["CAMP_SHELL_CHIME"]), custom, {
		"mode": "invasion", "enemies": ["PUNCHBAG"],
	})
	# Goblin: 1000, 1980 (+980), 2940 (+960), 3880 (+940).
	var g_times: Array = res.encounters[0].events.filter(func(e): return e.side == 0 and e.actor == 0).map(func(e): return e.time)
	_check(g_times.slice(0, 4) == [1000, 1980, 2940, 3880],
		"shell chime: goblin attacks at 1000, 1980, 2940, 3880")
	# Slime: 1500, 2980 (+1480), 4440 (+1460) — even when target has 0 armor, slime still swings & shortens interval!
	# Verify Slime with armored target so events are emitted:
	custom.heroes["ARMORED_BAG"] = {"hp": 5000, "attack": 1, "armor": 100, "interval_ms": 5000}
	var res_slime := Battle.simulate_battle(_state(["SLIME", "TROLL"], ["CAMP_SHELL_CHIME"]), custom, {
		"mode": "invasion", "enemies": ["ARMORED_BAG"],
	})
	var s_times: Array = res_slime.encounters[0].events.filter(func(e): return e.side == 0 and e.actor == 0).map(func(e): return e.time)
	_check(s_times.slice(0, 3) == [1500, 2980, 4440], "shell chime: slime also accelerates (1500, 2980, 4440)")

	# Floor at 100ms: unit starting at 130ms -> 130, 240 (+110), 340 (+100), 440 (+100).
	var res_floor := Battle.simulate_battle(_state(["FAST"], ["CAMP_SHELL_CHIME"]), custom, {
		"mode": "invasion", "enemies": ["PUNCHBAG"],
	})
	var f_times: Array = res_floor.encounters[0].events.filter(func(e): return e.side == 0).map(func(e): return e.time)
	_check(f_times.slice(0, 4) == [130, 240, 340, 440], "shell chime: interval floors cleanly at 100ms")


func _test_flesh_surge_rounding_and_same_tick() -> void:
	# #23 Flesh Surge: every 1000ms heal ceil(1% * max_hp), capped at missing HP.
	# Example from spec: Goblin 220 -> +3 HP; Troll 1250 -> +13 HP.
	# Same-tick priority: if heal and attack both occur at 1000ms, HEAL RESOLVES FIRST!
	var custom := rules.duplicate(true)
	custom.heroes["SNIPER_500"] = {"hp": 5000, "attack": 218, "armor": 0, "interval_ms": 500}
	# Goblin (220 HP) takes 218 at 500ms -> 2 HP left.
	# At 1000ms: Flesh Surge heals FIRST (+3 HP -> 5 HP), THEN Sniper hits for 218 -> Goblin dies with 5 dmg (not 2)!
	# Better yet: let Sniper deal 219 at 500ms (1 HP left) and a 3-dmg hitter at 1000ms:
	# Heal FIRST (+3 -> 4 HP), then 3 dmg -> Goblin SURVIVES with 1 HP instead of dying!
	custom.heroes["CHIP_500"] = {"hp": 5000, "attack": 219, "armor": 0, "interval_ms": 5000}
	custom.heroes["TAP_1000"] = {"hp": 5000, "attack": 3, "armor": 0, "interval_ms": 1000}
	# Wait: CHIP_500 interval=500ms so it hits at 500ms, let's give it interval 600ms so only TAP_1000 hits at 1000ms!
	custom.heroes["CHIP_600"] = {"hp": 5000, "attack": 219, "armor": 0, "interval_ms": 600}
	var res := Battle.simulate_battle(_state(["GOBLIN", "TROLL"], ["CAMP_FLESH_SURGE"]), custom, {
		"mode": "invasion", "enemies": ["CHIP_600", "TAP_1000"],
	})
	# At 600ms: CHIP_600 hits Goblin (220 -> 1 HP).
	# At 1000ms: Flesh Surge resolves FIRST -> Goblin heals ceil(220*1%) = 3 (1 -> 4 HP), Troll full -> 0 heal!
	# Then at 1000ms: TAP_1000 deals 3 to Goblin -> Goblin survives at 1 HP!
	var tap_at_1000: Array = res.encounters[0].events.filter(func(e): return e.side == 1 and e.actor == 1 and e.time == 1000)
	_check(not tap_at_1000.is_empty() and tap_at_1000[0].hp == 1 and not tap_at_1000[0].killed,
		"flesh surge same-tick: heal (+3, 1->4 HP) happens BEFORE 1000ms attack (-3 -> survives at 1 HP)")

	# Verify Troll heals ceil(1250*1%) = 13 HP and enemy-side Flesh Surge updates encounter.remaining accurately.
	var camp := Battle.simulate_battle(_state(["ORC", "ORC"], ["CAMP_FLESH_SURGE"]), rules, {
		"mode": "camp", "camp_id": "CAMP_FLESH",
	})
	var enemy_hp_sum := 0
	for e in camp.encounters[0].heroes:
		enemy_hp_sum += int(e.hp)
	_check(camp.ok and camp.remaining == enemy_hp_sum,
		"flesh surge on enemy boss: result.remaining exactly matches final enemy HP sum (%d)" % enemy_hp_sum)
	# Verify Troll +13 heal directly.
	var t_res := Battle.simulate_battle(_state(["TROLL"], ["CAMP_FLESH_SURGE"]), custom, {
		"mode": "invasion", "enemies": ["CHIP_600"],
	})
	var first_heal: Dictionary = t_res.encounters[0].periodic_events[0]
	_check(first_heal.time == 1000 and first_heal.heals[0].amount == 13,
		"flesh surge: troll 1250 HP heals ceil(12.5) = 13 HP at 1000ms")


func _test_miasma_same_tick_and_zero_floor() -> void:
	# #24 Miasma: every 2500ms all alive enemies lose 1 attack (min 0).
	# Same-tick priority: Knight (120 atk, 2500ms) acts at 2500ms -> Miasma reduces 120->119 BEFORE Knight swings!
	var res := Battle.simulate_battle(_state(["TROLL", "TROLL"], ["CAMP_MIASMA"]), rules, {
		"mode": "invasion", "enemies": ["KNIGHT"],
	})
	var k_hits: Array = res.encounters[0].events.filter(func(e): return e.side == 1)
	# Troll armor=40. At 2500ms Knight atk 120->119 -> damage = 119 - 40 = 79 (not 80)!
	# At 5000ms Knight atk 119->118 -> damage = 118 - 40 = 78!
	_check(k_hits[0].time == 2500 and k_hits[0].damage == 79,
		"miasma same-tick at 2500ms: knight reduced 120->119 BEFORE swinging (79 dmg)")
	_check(k_hits[1].time == 5000 and k_hits[1].damage == 78,
		"miasma same-tick at 5000ms: knight reduced 119->118 BEFORE swinging (78 dmg)")

	# Floor at 0: 1-attack enemy reduced to 0 still swings at its interval for 0 dmg (never negative).
	var custom := rules.duplicate(true)
	custom.heroes["GNAT"] = {"hp": 200, "attack": 1, "armor": 0, "interval_ms": 2500}
	var res0 := Battle.simulate_battle(_state(["SKELETON"], ["CAMP_MIASMA"]), custom, {
		"mode": "invasion", "enemies": ["GNAT"],
	})
	var gnat_hits: Array = res0.encounters[0].events.filter(func(e): return e.side == 1)
	_check(not gnat_hits.is_empty() and gnat_hits[0].time == 2500 and gnat_hits[0].damage == 0
		and res0.encounters[0].heroes[0].attack == 0,
		"miasma: enemy attack floors at 0 and still acts for 0 damage")

	# Camp enemy side (CAMP_VINES): player goblin reduced at 2500ms -> 3000ms hit deals 49 (not 50) to 0-armor foe.
	var custom2 := rules.duplicate(true)
	custom2.camp_monsters["VINE_0"] = {"hp": 1000, "attack": 10, "armor": 0, "interval_ms": 2000}
	var v_res := Battle.simulate_battle(_state(["GOBLIN"], []), custom2, {
		"mode": "camp", "camp_id": "T_MIASMA", "enemies": ["VINE_0"], "enemy_relics": ["CAMP_MIASMA"],
	})
	var g_hits: Array = v_res.encounters[0].events.filter(func(e): return e.side == 0)
	_check(g_hits[1].time == 2000 and g_hits[1].damage == 50, "enemy miasma: goblin hits 50 at 2000ms")
	_check(g_hits[2].time == 3000 and g_hits[2].damage == 49, "enemy miasma: goblin hits 49 at 3000ms after 2500ms debuff")


func _test_high_tier_camps_with_oracle() -> void:
	# Smoke-test all 6 mid/high camps with their actual runtime relics + Oracle exact agreement.
	var squad := ["TROLL", "SKELETON_GIANT", "ORC", "SLIME", "BAT_SWARM", "GOBLIN"] # 12 pop
	var relics := ["CAMP_AMBUSH", "CAMP_DEEP_SLASH", "CAMP_ETHEREAL", "CAMP_SHELL_CHIME", "CAMP_FLESH_SURGE", "CAMP_MIASMA"]
	var s := _state(squad, relics, 3)
	for camp_id in ["CAMP_BANDITS", "CAMP_MURLOCS", "CAMP_GHOSTS", "CAMP_BEETLES", "CAMP_FLESH", "CAMP_VINES"]:
		var opt := {"mode": "camp", "camp_id": camp_id}
		var pred := Oracle.predict_battle(s, rules, opt)
		var fight := Battle.simulate_battle(s, rules, opt)
		_check(pred.status == "ready" and fight.ok, "oracle+fight ok for %s" % camp_id)
		_check(pred.won == fight.won and pred.remaining == fight.remaining,
			"oracle matches official fight for %s" % camp_id)
