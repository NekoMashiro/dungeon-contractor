extends SceneTree
## Phase 1b tests: opening static & timing relics (#08-#18), dual-perspective symmetry,
## global order determinism, slime corrosion immunity to attack buffs, and oracle sync.

const Battle = preload("res://domain/combat/battle.gd")
const Oracle = preload("res://domain/combat/oracle.gd")

var checks := 0
var failures := 0
var rules: Dictionary


func _initialize() -> void:
	rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	_test_steel_shield()
	_test_whetstone()
	_test_armor_wedge_and_shatter_cannon()
	_test_dull_curse()
	_test_echo_bell()
	_test_terracotta_order()
	_test_war_cry_both_sides_and_stalemate()
	_test_dust_trap_and_boulder_toss()
	_test_acquisition_order_independence()
	_test_oracle_matches_with_opening_relics()
	print("Phase 1b opening relic checks: %d, failures: %d" % [checks, failures])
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


func _test_steel_shield() -> void:
	# #09: frontmost ally gains +20 armor; does not transfer on death.
	var res := Battle.simulate_battle(_state(["GOBLIN", "GOBLIN"], ["SHOP_STEEL_SHIELD"]), rules, {
		"mode": "invasion", "enemies": ["SCOUT"],
	})
	_check(res.ok, "steel shield: sim ok")
	var enc: Dictionary = res.encounters[0]
	_check(enc.monsters[0].armor == 20 and enc.monsters[1].armor == 0,
		"steel shield: only frontmost goblin gets +20 armor")
	# Scout atk=70: vs front goblin (20 armor) deals 50; after death, vs second goblin (0 armor) deals 70.
	var scout_hits: Array = enc.events.filter(func(e): return e.side == 1)
	_check(scout_hits[0].target == 0 and scout_hits[0].damage == 50, "steel shield: front hit reduced to 50")


func _test_whetstone() -> void:
	# #10: rear 2 allies gain +20 attack; single unit gets it once; slime still only corrodes.
	var res := Battle.simulate_battle(_state(["GOBLIN", "SKELETON", "SLIME"], ["SHOP_WHETSTONE"]), rules, {
		"mode": "invasion", "enemies": ["GUARD"],
	})
	_check(res.ok, "whetstone: sim ok")
	var enc: Dictionary = res.encounters[0]
	_check(enc.monsters[0].attack == 50, "whetstone: frontmost goblin unchanged (50)")
	_check(enc.monsters[1].attack == 70, "whetstone: second-to-last skeleton +20 (70)")
	_check(enc.monsters[2].attack == 20, "whetstone: last slime attack +20 (20)")
	# Verify slime still deals 0 HP damage and only corrodes 10 armor!
	var slime_hits: Array = enc.events.filter(func(e): return e.side == 0 and e.actor == 2)
	_check(not slime_hits.is_empty() and slime_hits[0].damage == 0 and slime_hits[0].get("armor_lost", 0) == 10,
		"whetstone: slime still corrodes with 0 HP damage despite +20 attack")

	# Only 1 unit in squad: receives +20 only once, never +40.
	var solo := Battle.simulate_battle(_state(["GOBLIN"], ["SHOP_WHETSTONE"]), rules, {
		"mode": "invasion", "enemies": ["SCOUT"],
	})
	_check(solo.ok and solo.encounters[0].monsters[0].attack == 70,
		"whetstone: single ally gets +20 once")


func _test_armor_wedge_and_shatter_cannon() -> void:
	# #11 Armor Awl (破甲锥, SHOP_ARMOR_WEDGE): frontmost enemy -30 armor (min 0) AND frontmost ally +50 attack.
	var res1 := Battle.simulate_battle(_state(["GOBLIN", "ORC"], ["SHOP_ARMOR_WEDGE"]), rules, {
		"mode": "invasion", "enemies": ["SCOUT", "GUARD"],
	})
	_check(res1.ok and res1.encounters[0].heroes[0].armor == 0 and res1.encounters[0].heroes[1].armor == 30,
		"armor awl: front scout 10->0 (clamped), guard unchanged (30)")
	_check(res1.encounters[0].monsters[0].attack == 100 and res1.encounters[0].monsters[1].attack == 120,
		"armor awl: front goblin +50 attack (50->100), second orc unchanged (120)")

	var res_k := Battle.simulate_battle(_state(["TROLL"], ["SHOP_ARMOR_WEDGE"]), rules, {
		"mode": "invasion", "enemies": ["KNIGHT", "GUARD"],
	})
	_check(res_k.ok and res_k.encounters[0].heroes[0].armor == 10 and res_k.encounters[0].heroes[1].armor == 30
		and res_k.encounters[0].monsters[0].attack == 310,
		"armor awl: front knight 40->10 (-30), guard unchanged (30), front troll 260->310 (+50)")

	# Front Slime still only corrodes with 0 HP damage despite +50 attack!
	var res_slime := Battle.simulate_battle(_state(["SLIME", "ORC"], ["SHOP_ARMOR_WEDGE"]), rules, {
		"mode": "invasion", "enemies": ["KNIGHT"],
	})
	var slime_ev: Array = res_slime.encounters[0].events.filter(func(e): return e.side == 0 and e.actor == 0)
	_check(res_slime.encounters[0].monsters[0].attack == 50 and not slime_ev.is_empty()
		and slime_ev[0].damage == 0 and slime_ev[0].get("armor_lost", 0) == 10,
		"armor awl: front slime gets +50 attack stat but still deals 0 HP dmg and corrodes 10 armor")

	# #11 before #25 Twin Mirror: mirror inherits 25% of front ally's +50 attack!
	var res_mir := Battle.simulate_battle(_state(["GOBLIN"], ["SHOP_ARMOR_WEDGE", "RUIN_TWIN_MIRROR"]), rules, {
		"mode": "invasion", "enemies": ["SCOUT"],
	})
	_check(res_mir.encounters[0].monsters[0].get("is_mirror", false) and res_mir.encounters[0].monsters[0].attack == 25,
		"armor awl + twin mirror: mirror inherits floor((50+50)*25%) = 25 attack")

	# #16 Shatter Cannon (player side): front 2 enemies -10 armor (min 0) AND 30 direct HP damage (ignores armor), 3rd unchanged.
	var res2 := Battle.simulate_battle(_state(["TROLL"], ["CAMP_SHATTER_CANNON"]), rules, {
		"mode": "invasion", "enemies": ["KNIGHT", "SCOUT", "GUARD"],
	})
	var h2: Array = res2.encounters[0].heroes
	var sc_ev: Dictionary = res2.encounters[0].opening_events[0]
	_check(h2[0].armor == 30 and h2[1].armor == 0 and h2[2].armor == 30,
		"shatter cannon (player): front 2 stripped (40->30, 10->0), 3rd untouched (30)")
	_check(sc_ev.hits.size() == 2 and sc_ev.hits[0].damage == 30 and sc_ev.hits[0].hp == 670
		and sc_ev.hits[1].damage == 30 and sc_ev.hits[1].hp == 240,
		"shatter cannon (player): deals 30 direct HP dmg ignoring armor to Knight (700->670) and Scout (270->240)")

	# Stack #11 (-30) + #16 (-10 + 30 direct dmg): frontmost Knight 40->0, Guard1 30->20, Guard2 30.
	var stacked := Battle.simulate_battle(_state(["TROLL"], ["CAMP_SHATTER_CANNON", "SHOP_ARMOR_WEDGE"]), rules, {
		"mode": "invasion", "enemies": ["KNIGHT", "GUARD", "GUARD"],
	})
	var hs: Array = stacked.encounters[0].heroes
	_check(hs[0].armor == 0 and hs[1].armor == 20 and hs[2].armor == 30,
		"awl + shatter cannon stack: knight 40->0, guard1 30->20, guard2 30")
	_check(stacked.encounters[0].opening_events[0].relic == "SHOP_ARMOR_WEDGE"
		and stacked.encounters[0].opening_events[1].relic == "CAMP_SHATTER_CANNON",
		"awl (#11) resolves before shatter cannon (#16)")

	# #16 Shatter Cannon kill triggers #30 RUIN_DEATH_DRUM even though #16 runs in opening_static!
	var custom_sc := rules.duplicate(true)
	custom_sc.heroes["FRAGILE"] = {"hp": 25, "attack": 100, "armor": 50, "interval_ms": 2000}
	var sc_drum := Battle.simulate_battle(_state(["TROLL"], ["CAMP_SHATTER_CANNON"]), custom_sc, {
		"mode": "invasion", "enemies": ["FRAGILE"], "enemy_relics": ["RUIN_DEATH_DRUM"],
	})
	var sc_drum_ev: Array = sc_drum.encounters[0].events.filter(func(e): return e.get("death_drum", false))
	_check(sc_drum.ok and sc_drum.won and sc_drum_ev.size() == 1 and int(sc_drum_ev[0].damage) == 48,
		"shatter cannon opening kill triggers enemy Death Drum (floor((100-40)*80%) = 48 dmg)")

	# #16 Shatter Cannon (camp garrison side: CAMP_DWARVES): front 2 player units -10 armor AND 30 direct HP dmg.
	var camp := Battle.simulate_battle(_state(["SKELETON", "ORC", "TROLL"], []), rules, {
		"mode": "camp", "camp_id": "CAMP_DWARVES",
	})
	var first_dwarf: Array = camp.encounters[0].events.filter(func(e): return e.side == 1 and e.time == 1600)
	_check(camp.encounters[0].opening_events[0].relic == "CAMP_SHATTER_CANNON"
		and camp.encounters[0].opening_events[0].side == 1
		and camp.encounters[0].opening_events[0].targets == [0, 1]
		and camp.encounters[0].opening_events[0].hits[0].damage == 30
		and camp.encounters[0].opening_events[0].hits[1].damage == 30,
		"shatter cannon (camp enemy): logs -10 armor & 30 direct dmg on player front 2")
	_check(not first_dwarf.is_empty() and first_dwarf[0].damage == 50,
		"shatter cannon (camp enemy): dwarf at 1600ms deals 70-20=50 to front skeleton")
	var camp_pure := Battle.simulate_battle(_state(["SKELETON", "ORC", "TROLL"], []), rules, {
		"mode": "camp", "camp_id": "TEST_SHATTER", "enemies": ["DWARF"], "enemy_relics": ["CAMP_SHATTER_CANNON"],
	})
	var pm: Array = camp_pure.encounters[0].monsters
	_check(pm[0].armor == 20 and pm[1].armor == 10 and pm[2].armor == 40,
		"shatter cannon (camp enemy): front 2 player units -10 armor (30->20, 20->10), 3rd unchanged (40)")


func _test_dull_curse() -> void:
	# #12: rear 2 enemies -8 attack (min 0).
	var custom := rules.duplicate(true)
	custom.heroes["WEAK"] = {"hp": 100, "attack": 5, "armor": 0, "interval_ms": 1000}
	var res := Battle.simulate_battle(_state(["TROLL"], ["SHOP_DULL_CURSE"]), custom, {
		"mode": "invasion", "enemies": ["KNIGHT", "SCOUT", "WEAK"],
	})
	var hs: Array = res.encounters[0].heroes
	_check(hs[0].attack == 120 and hs[1].attack == 62 and hs[2].attack == 0,
		"dull curse: knight untouched (120), scout 70->62, weak 5->0")

	# Single enemy: only debuffed once.
	var solo := Battle.simulate_battle(_state(["TROLL"], ["SHOP_DULL_CURSE"]), custom, {
		"mode": "invasion", "enemies": ["SCOUT"],
	})
	_check(solo.encounters[0].heroes[0].attack == 62, "dull curse: single enemy debuffed once (70->62)")


func _test_echo_bell() -> void:
	# #13: leftmost member of each distinct monster type gets +6 attack.
	var res := Battle.simulate_battle(
		_state(["GOBLIN", "SKELETON", "GOBLIN", "SKELETON", "SLIME"], ["RUIN_ECHO_BELL"]),
		rules,
		{"mode": "invasion", "enemies": ["GUARD"]}
	)
	var ms: Array = res.encounters[0].monsters
	_check(ms[0].attack == 56 and ms[1].attack == 56 and ms[2].attack == 50
		and ms[3].attack == 50 and ms[4].attack == 6,
		"echo bell: leftmost of each type +6 (indices 0, 1, 4), duplicates untouched")
	var slime_ev: Array = res.encounters[0].events.filter(func(e): return e.side == 0 and e.actor == 4)
	_check(not slime_ev.is_empty() and slime_ev[0].damage == 0 and slime_ev[0].get("armor_lost", 0) == 10,
		"echo bell: slime still corrodes without HP damage")


func _test_terracotta_order() -> void:
	# #14: most numerous type gains floor(30% * max_hp) to both max_hp and hp.
	# Example from spec: Goblin 220 -> +66 = 286; Troll 1250 -> +375 = 1625.
	var res_gob := Battle.simulate_battle(_state(["ORC", "GOBLIN", "GOBLIN"], ["RUIN_TERRACOTTA"]), rules, {
		"mode": "invasion", "enemies": ["SCOUT"],
	})
	var mg: Array = res_gob.encounters[0].monsters
	_check(mg[0].max_hp == 550 and mg[1].max_hp == 286 and mg[1].initial == 286 and mg[2].max_hp == 286,
		"terracotta: goblin 220 -> 286 (+66), orc unchanged")

	var res_troll := Battle.simulate_battle(_state(["TROLL"], ["RUIN_TERRACOTTA"]), rules, {
		"mode": "invasion", "enemies": ["SCOUT"],
	})
	_check(res_troll.encounters[0].monsters[0].max_hp == 1625 and res_troll.encounters[0].monsters[0].initial == 1625,
		"terracotta: troll 1250 -> 1625 (+375)")

	# Tie-break: equal count chooses the type whose leftmost member is furthest left!
	var tie1 := Battle.simulate_battle(_state(["ORC", "GOBLIN", "GOBLIN", "ORC"], ["RUIN_TERRACOTTA"]), rules, {
		"mode": "invasion", "enemies": ["SCOUT"],
	})
	_check(tie1.encounters[0].monsters[0].max_hp == 715 and tie1.encounters[0].monsters[1].max_hp == 220
		and tie1.encounters[0].monsters[3].max_hp == 715,
		"terracotta tie-break 1: ORC (leftmost idx 0) wins over GOBLIN (idx 1), 550->715")

	var tie2 := Battle.simulate_battle(_state(["GOBLIN", "ORC", "ORC", "GOBLIN"], ["RUIN_TERRACOTTA"]), rules, {
		"mode": "invasion", "enemies": ["SCOUT"],
	})
	_check(tie2.encounters[0].monsters[0].max_hp == 286 and tie2.encounters[0].monsters[1].max_hp == 550,
		"terracotta tie-break 2: GOBLIN (leftmost idx 0) wins over ORC (idx 1)")


func _test_war_cry_both_sides_and_stalemate() -> void:
	# #15 Player side: +20 attack for attacks at time <= 2000ms; normal attack after 2000ms.
	var res := Battle.simulate_battle(_state(["GOBLIN", "SLIME"], ["CAMP_WAR_CRY"]), rules, {
		"mode": "invasion", "enemies": ["KNIGHT"],
	})
	var gob_hits: Array = res.encounters[0].events.filter(func(e): return e.side == 0 and e.actor == 0)
	# Knight armor=40; Slime corrodes at 1500ms (40->30) and 3000ms (30->20).
	# Goblin attacks at 1000ms (atk 70 vs 40 = 30), 2000ms (atk 70 vs 30 = 40), 3000ms (atk 50 vs 30 = 20 because goblin acts before slime at 3000ms!)
	_check(gob_hits[0].time == 1000 and gob_hits[0].damage == 30, "war cry at 1000ms: 50+20-40=30")
	_check(gob_hits[1].time == 2000 and gob_hits[1].damage == 40, "war cry at 2000ms (inclusive): 50+20-30=40")
	_check(gob_hits[2].time == 3000 and gob_hits[2].damage == 20, "war cry expired at 3000ms: 50-30=20")
	var slime_hits: Array = res.encounters[0].events.filter(func(e): return e.side == 0 and e.actor == 1)
	_check(slime_hits[0].damage == 0 and slime_hits[0].get("armor_lost", 0) == 10,
		"war cry: slime still corrodes with 0 HP damage")

	# #15 Enemy camp side (CAMP_WOLVES): Dire Wolf (120 atk, 1300ms) and Wolf (70 atk, 900ms).
	var wolf_fight := Battle.simulate_battle(_state(["TROLL", "TROLL"], []), rules, {
		"mode": "camp", "camp_id": "CAMP_WOLVES",
	})
	# Troll armor=40. Wolf (idx 3) hits at 900ms (70+20-40=50), 1800ms (50), 2700ms (70-40=30).
	# Dire Wolf (idx 0) hits at 1300ms (120+20-40=100), 2600ms (120-40=80).
	var w_hits: Array = wolf_fight.encounters[0].events.filter(func(e): return e.side == 1 and e.actor == 3)
	var dw_hits: Array = wolf_fight.encounters[0].events.filter(func(e): return e.side == 1 and e.actor == 0)
	_check(w_hits[0].time == 900 and w_hits[0].damage == 50, "wolf war cry at 900ms: 90-40=50")
	_check(w_hits[1].time == 1800 and w_hits[1].damage == 50, "wolf war cry at 1800ms: 90-40=50")
	_check(w_hits[2].time == 2700 and w_hits[2].damage == 30, "wolf war cry expired at 2700ms: 70-40=30")
	_check(dw_hits[0].time == 1300 and dw_hits[0].damage == 100, "dire wolf war cry at 1300ms: 140-40=100")
	_check(dw_hits[1].time == 2600 and dw_hits[1].damage == 80, "dire wolf war cry expired at 2600ms: 120-40=80")

	# Stalemate boundary: Goblin (50 atk) vs 60-armor pacifist wall.
	# With War Cry (70 atk <=2000ms), Goblin deals 10 at 1000ms & 2000ms, then stalemates after 2000ms!
	var custom := rules.duplicate(true)
	custom.heroes["WALL"] = {"hp": 50, "attack": 0, "armor": 60, "interval_ms": 2000}
	var st := Battle.simulate_battle(_state(["GOBLIN"], ["CAMP_WAR_CRY"]), custom, {
		"mode": "invasion", "enemies": ["WALL"],
	})
	_check(not st.ok and st.remaining == 30 and st.encounters[0].events.size() == 2,
		"war cry: deals 20 dmg during 0..2000ms window then cleanly detects stalemate after expiry")


func _test_dust_trap_and_boulder_toss() -> void:
	# #17 Dust Trap: all enemies delayed +1000ms on first action only.
	var dust := Battle.simulate_battle(_state(["TROLL"], ["SHOP_DUST_TRAP"]), rules, {
		"mode": "invasion", "enemies": ["SCOUT"],
	})
	var s_hits: Array = dust.encounters[0].events.filter(func(e): return e.side == 1)
	_check(s_hits[0].time == 2000 and s_hits[1].time == 3000,
		"dust trap: scout acts at 2000ms then 3000ms (normal 1000ms interval)")

	# #18 Boulder Toss (player side): front 3 enemies delayed +5000ms, 4th normal.
	# Use 4 Guards (420 HP, 2000ms) vs 1 slow tank so all 4 Guards survive to take their first action.
	var custom_b := rules.duplicate(true)
	custom_b.monsters["SLOW_WALL"] = {"hp": 3000, "attack": 10, "armor": 40, "interval_ms": 9000, "population": 1}
	var boulder := Battle.simulate_battle(_state(["SLOW_WALL"], ["CAMP_BOULDER_TOSS"]), custom_b, {
		"mode": "invasion", "enemies": ["GUARD", "GUARD", "GUARD", "GUARD"],
	})
	var first_times := {}
	for e in boulder.encounters[0].events:
		if e.side == 1 and not first_times.has(e.actor):
			first_times[e.actor] = e.time
	_check(first_times.get(0) == 7000 and first_times.get(1) == 7000 and first_times.get(2) == 7000 and first_times.get(3) == 2000,
		"boulder toss (player): front 3 guards delayed to 7000ms, 4th acts at 2000ms")

	# #17 + #18 combined: front 3 delayed +6000ms (8000ms), 4th delayed +1000ms (3000ms).
	var both := Battle.simulate_battle(_state(["SLOW_WALL"], ["CAMP_BOULDER_TOSS", "SHOP_DUST_TRAP"]), custom_b, {
		"mode": "invasion", "enemies": ["GUARD", "GUARD", "GUARD", "GUARD"],
	})
	var both_times := {}
	for e in both.encounters[0].events:
		if e.side == 1 and not both_times.has(e.actor):
			both_times[e.actor] = e.time
	_check(both_times.get(0) == 8000 and both_times.get(1) == 8000 and both_times.get(2) == 8000 and both_times.get(3) == 3000,
		"dust trap + boulder toss stack: front 3 guards at 8000ms, 4th at 3000ms")

	# #18 Boulder Toss (enemy camp side: CAMP_ROCKS). Use tanky front so all 4 survive past 8000ms.
	var rocks := Battle.simulate_battle(_state(["TROLL", "SKELETON", "SKELETON", "GOBLIN"], []), rules, {
		"mode": "camp", "camp_id": "CAMP_ROCKS",
	})
	var p_first := {}
	for e in rocks.encounters[0].events:
		if e.side == 0 and not p_first.has(e.actor):
			p_first[e.actor] = e.time
	# Troll (3000+5000=8000), Skeleton (2000+5000=7000), Skeleton (7000), 4th Goblin unstunned (1000).
	_check(p_first.get(0) == 8000 and p_first.get(1) == 7000 and p_first.get(2) == 7000 and p_first.get(3) == 1000,
		"boulder toss (camp enemy): front 3 stunned +5000ms (8000/7000/7000), 4th goblin acts at 1000ms")


func _test_acquisition_order_independence() -> void:
	var a := [
		"SHOP_STEEL_SHIELD", "SHOP_WHETSTONE", "SHOP_ARMOR_WEDGE", "SHOP_DULL_CURSE",
		"RUIN_ECHO_BELL", "RUIN_TERRACOTTA", "CAMP_WAR_CRY", "CAMP_SHATTER_CANNON",
		"SHOP_DUST_TRAP", "CAMP_BOULDER_TOSS",
	]
	var b := a.duplicate()
	b.reverse()
	var squad := ["SKELETON", "ORC", "GOBLIN", "GOBLIN", "SLIME", "BAT_SWARM"]
	var r1 := Battle.simulate_battle(_state(squad, a, 2), rules)
	var r2 := Battle.simulate_battle(_state(squad, b, 2), rules)
	_check(r1.ok and r1 == r2, "reversed relic acquisition order yields bit-identical battle trace")
	var orders: Array = []
	for ev in r1.encounters[0].opening_events:
		orders.append(int(rules.relics[ev.relic].order))
	var sorted_orders := orders.duplicate()
	sorted_orders.sort()
	_check(orders == sorted_orders, "opening_events execute strictly in global relic order 09..18")


func _test_oracle_matches_with_opening_relics() -> void:
	var relics := ["SHOP_STEEL_SHIELD", "SHOP_WHETSTONE", "RUIN_TERRACOTTA", "CAMP_WAR_CRY", "SHOP_DUST_TRAP"]
	var s := _state(["SKELETON", "ORC", "GOBLIN", "GOBLIN", "SLIME", "BAT_SWARM"], relics, 2)
	for opt in [{}, {"mode": "camp", "camp_id": "CAMP_WOLVES"}, {"mode": "camp", "camp_id": "CAMP_DWARVES"}]:
		var pred := Oracle.predict_battle(s, rules, opt)
		var fight := Battle.simulate_battle(s, rules, opt)
		_check(pred.status == "ready" and pred.won == fight.won and pred.remaining == fight.remaining,
			"oracle matches official fight with opening relics (%s)" % str(opt))
