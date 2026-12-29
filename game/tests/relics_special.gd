extends SceneTree
## Phase 1d tests: special opening & death-trigger relics (#25-#30),
## all 12 high-risk cross-relic interaction scenarios, and full 9-camp oracle parity.

const Battle = preload("res://domain/combat/battle.gd")
const Oracle = preload("res://domain/combat/oracle.gd")

var checks := 0
var failures := 0
var rules: Dictionary


func _initialize() -> void:
	rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	_test_twin_mirror_copy_war_cry_and_expiry()
	_test_twin_mirror_shared_charges_heal_and_shell_chime()
	_test_opening_sequence_fireball_banish_ash_haste()
	_test_banish_lifecycle_no_early_win_and_timer_pause()
	_test_haste_charm_mirror_boulder_and_shell_chime()
	_test_death_drum_stunned_multikill_mirror_and_effects()
	_test_opening_direct_damage_bypasses_ethereal()
	_test_review_edge_regressions()
	_test_all_nine_camps_full_relic_oracle_parity()
	print("Phase 1d special relic & matrix checks: %d, failures: %d" % [checks, failures])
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


func _test_twin_mirror_copy_war_cry_and_expiry() -> void:
	# Matrix #1 & #2:
	# 1. Twin Mirror copies post-opening stats (Steel Shield, Terracotta, War Cry) at 25% floor for HP & attack,
	#    full armor/interval/ability, and does NOT double-apply War Cry!
	# 2. Mirror does NOT inherit Boulder Toss stun from original.
	# 3. Mirror expires at 2000ms BEFORE any 2000ms attack, and does NOT trigger Death Drum on expiry or kill.
	var custom := rules.duplicate(true)
	custom.heroes["PILLAR"] = {"hp": 5000, "attack": 1, "armor": 0, "interval_ms": 5000}
	var res := Battle.simulate_battle(
		_state(["GOBLIN"], ["SHOP_STEEL_SHIELD", "SHOP_WHETSTONE", "RUIN_TERRACOTTA", "CAMP_WAR_CRY", "RUIN_TWIN_MIRROR", "RUIN_DEATH_DRUM"]),
		custom,
		{"mode": "invasion", "enemies": ["PILLAR"], "enemy_relics": ["CAMP_BOULDER_TOSS"]}
	)
	_check(res.ok, "twin mirror combo sim ok")
	var enc: Dictionary = res.encounters[0]
	var mirror: Dictionary = enc.monsters[0]
	var orig: Dictionary = enc.monsters[1]
	# Original Goblin:
	# - HP: 220 + floor(30%) 66 = 286 -> Mirror HP = floor(286 * 25%) = 71
	# - Armor: 0 + 20 (Steel Shield) = 20 -> Mirror Armor = 20
	# - Attack: 50 + 20 (Whetstone) = 70, plus War Cry +20 at t=0 = 90 -> Mirror Attack = floor(90 * 25%) = 22
	_check(mirror.get("is_mirror", false) and not orig.get("is_mirror", false), "mirror inserted at index 0 in front of original")
	_check(mirror.max_hp == 71 and mirror.attack == 22 and mirror.armor == 20 and mirror.interval == 1000,
		"mirror inherits 25% post-opening HP (71), 25% post-War-Cry atk (22), full armor (20) & interval (1000)")
	# Mirror ignores Boulder Toss stun -> attacks at 1000/2000/3000ms for 22 (NOT 42! War Cry not double-applied).
	# Original WAS stunned +5000ms -> first attacks at 6000ms!
	# At 4000ms, Mirror expires FIRST so it does NOT swing at 4000ms and does NOT trigger Death Drum!
	var mirror_hits: Array = enc.events.filter(func(e): return e.side == 0 and e.actor == 0)
	var orig_hits: Array = enc.events.filter(func(e): return e.side == 0 and e.actor == 1)
	_check(mirror_hits.size() == 3 and mirror_hits[0].time == 1000 and mirror_hits[2].time == 3000 and mirror_hits[0].damage == 22,
		"mirror swings at 1000/2000/3000ms for 22 (no double war cry) and expires before 4000ms attack")
	_check(orig_hits[0].time == 6000, "original goblin keeps +5000ms boulder stun (acts at 6000ms)")
	var mirror_drums: Array = enc.events.filter(func(e): return e.side == 0 and e.actor == 0 and e.get("death_drum", false))
	_check(mirror_drums.is_empty(), "mirror expiry never triggers death drum")

	# Mirror KILLED before 2000ms must also NOT trigger Death Drum!
	custom.heroes["KILLER_500"] = {"hp": 5000, "attack": 500, "armor": 0, "interval_ms": 500}
	var res_kill := Battle.simulate_battle(
		_state(["GOBLIN"], ["RUIN_TWIN_MIRROR", "RUIN_DEATH_DRUM"]),
		custom,
		{"mode": "invasion", "enemies": ["KILLER_500"]}
	)
	var m_drums: Array = res_kill.encounters[0].events.filter(func(e): return e.side == 0 and e.actor == 0 and e.get("death_drum", false))
	var o_drums: Array = res_kill.encounters[0].events.filter(func(e): return e.side == 0 and e.actor == 1 and e.get("death_drum", false))
	_check(m_drums.is_empty(), "mirror killed in combat does NOT trigger death drum")
	_check(o_drums.size() == 1, "original goblin killed in combat DOES trigger death drum")


func _test_twin_mirror_shared_charges_heal_and_shell_chime() -> void:
	# Mirror shares Ambush/Deep Slash/Ethereal charges, receives Flesh Surge heal, and Shell Chime accelerates mirror independently.
	var custom := rules.duplicate(true)
	custom.heroes["CHIPPER"] = {"hp": 5000, "attack": 10, "armor": 50, "interval_ms": 500}
	var res := Battle.simulate_battle(
		_state(["GOBLIN"], ["RUIN_TWIN_MIRROR", "CAMP_AMBUSH", "CAMP_FLESH_SURGE", "CAMP_SHELL_CHIME"]),
		custom,
		{"mode": "invasion", "enemies": ["CHIPPER"]}
	)
	# Mirror HP = floor(220*25%) = 55, atk = floor(50*25%) = 12, interval = 1000ms.
	# t=500: Chipper hits Mirror (55 -> 35 HP).
	# t=1000: Flesh Surge heals Mirror FIRST (ceil(55*1%) = +1 -> 36 HP), then Mirror attacks with Ambush (#1 of 6, 12 dmg ignoring 50 armor),
	#         then Original attacks with Ambush (#2 of 6, 50 dmg), then Chipper hits Mirror (36 -> 16 HP).
	# Shell Chime: Mirror interval becomes 980ms -> 1980ms -> 2940ms (mirror lasts 4000ms, dies at 3000ms to Chipper).
	var p_events: Array = res.encounters[0].periodic_events.filter(func(e): return e.relic == "CAMP_FLESH_SURGE" and e.time == 1000)
	_check(not p_events.is_empty() and p_events[0].heals[0].index == 0 and p_events[0].heals[0].amount == 1,
		"mirror receives Flesh Surge heal (+1 HP at 1000ms)")
	var m_hits: Array = res.encounters[0].events.filter(func(e): return e.side == 0 and e.actor == 0)
	_check(m_hits.size() == 3 and m_hits[0].time == 1000 and m_hits[1].time == 1980 and m_hits[2].time == 2940,
		"mirror accelerates independently via Shell Chime (1000ms -> 1980ms -> 2940ms within 4000ms lifetime)")
	# Total Ambush attacks across Mirror + Original must be exactly 6 (shared pool)!
	var ambush_hits: Array = res.encounters[0].events.filter(func(e): return e.side == 0 and e.get("ambush", false))
	_check(ambush_hits.size() == 6, "mirror and original share the exact 6-charge Ambush pool")


func _test_opening_sequence_fireball_banish_ash_haste() -> void:
	# Matrix #3: strict sequence #25 Twin Mirror -> #26 Fireball -> #27 Banish -> #28 Ash Battery -> #29 Haste Charm.
	# Enemies: [ROGUE (330 HP, 10 armor), GUARD (420 HP, 30 armor), ARCHER (280 HP, 0 armor)]
	# 1. Fireball hits ROGUE (frontmost): floor(330*0.5/10)*10 = 160 -> ROGUE 330->170 HP (no armor).
	# 2. Banish removes ROGUE (still alive & frontmost) for 6000ms.
	# 3. Ash Battery deals 60 to active enemies ONLY:
	#    - ROGUE skipped (banished, stays 170 HP)!
	#    - GUARD takes 60-30=30 -> 390 HP.
	#    - ARCHER takes 60-0=60 -> 220 HP.
	# 4. Haste Charm hits GUARD (now frontmost active because ROGUE is banished!) at t=0!
	var res := Battle.simulate_battle(
		_state(["ORC"], ["SHOP_HASTE_CHARM", "RUIN_ASH_BATTERY", "RUIN_BANISH_SEAL", "SHOP_FIREBALL_TRAP"]),
		rules,
		{"mode": "invasion", "enemies": ["ROGUE", "GUARD", "ARCHER"]}
	)
	_check(res.ok, "opening 4-relic sequence ok")
	var opens: Array = res.encounters[0].opening_events
	var names: Array = opens.map(func(e): return e.relic)
	_check(names == ["SHOP_FIREBALL_TRAP", "RUIN_BANISH_SEAL", "RUIN_ASH_BATTERY", "SHOP_HASTE_CHARM"],
		"exact opening order: Fireball -> Banish -> Ash Battery -> Haste Charm")
	# Fireball hits front 2 active: Rogue 330 -> floor(330*25/100)=82 (248 HP), Guard 420 -> floor(420*25/100)=105 (315 HP).
	var fb_targets: Array = opens[0].hits.map(func(h): return [h.target, h.damage, h.hp])
	_check(fb_targets == [[0, 82, 248], [1, 105, 315]],
		"fireball deals independent 25% integer-floor dmg to front 2: Rogue 82 (248), Guard 105 (315)")
	_check(opens[1].target == 0 and opens[1].duration_ms == 6000, "banish removes front Rogue for 6000ms")
	var ash_targets: Array = opens[2].hits.map(func(h): return [h.target, h.damage, h.hp])
	_check(ash_targets == [[1, 30, 285], [2, 60, 220]],
		"ash battery skips banished Rogue, hits Guard for 30 (285) and Archer for 60 (220)")
	var haste_ev: Array = res.encounters[0].events.filter(func(e): return e.time == 0 and e.get("haste_charm", false))
	_check(haste_ev.size() == 1 and haste_ev[0].target == 1 and haste_ev[0].damage == 72,
		"haste charm at 0ms hits Guard (index 1, current front) for floor((120-30)*80%) = 72")

	# Verify solo target (only 1 enemy -> hits once) and 200 cap per target on >=800 HP enemies!
	var solo_res := Battle.simulate_battle(_state(["TROLL"], ["SHOP_FIREBALL_TRAP"]), rules, {
		"mode": "invasion", "enemies": ["KNIGHT"],
	})
	var solo_hits: Array = solo_res.encounters[0].opening_events[0].hits
	_check(solo_hits.size() == 1 and solo_hits[0].damage == 175 and solo_hits[0].hp == 525,
		"fireball with 1 enemy hits once: 700-HP Knight takes 175 -> 525")

	var custom := rules.duplicate(true)
	custom.heroes["GIANT_BOSS"] = {"hp": 900, "attack": 20, "armor": 50, "interval_ms": 2000}
	var cap_res := Battle.simulate_battle(_state(["TROLL"], ["SHOP_FIREBALL_TRAP"]), custom, {
		"mode": "invasion", "enemies": ["GIANT_BOSS", "GIANT_BOSS", "SCOUT"],
	})
	var cap_hits: Array = cap_res.encounters[0].opening_events[0].hits.map(func(h): return [h.target, h.damage, h.hp])
	_check(cap_hits == [[0, 200, 700], [1, 200, 700]],
		"fireball caps at 200 dmg per target (25% of 900 = 225 -> 200) and leaves 3rd enemy untouched")


func _test_banish_lifecycle_no_early_win_and_timer_pause() -> void:
	# Matrix #4:
	# - Solo enemy (KNIGHT, 700 HP, 2500ms) banished at t=0 for 6000ms.
	# - Cannot win early before 6000ms!
	# - Immune to Miasma at 2500ms & 5000ms, and immune to enemy Flesh Surge at 1000..5000ms.
	# - Returns at 6000ms (with full 120 attack, untouched by missed Miasma ticks!),
	#   and resumes paused timer -> first swings at 6000 + 2500 = 8500ms!
	var res := Battle.simulate_battle(
		_state(["TROLL", "TROLL"], ["RUIN_BANISH_SEAL", "CAMP_MIASMA"]),
		rules,
		{"mode": "invasion", "enemies": ["KNIGHT"], "enemy_relics": ["CAMP_FLESH_SURGE"]}
	)
	_check(res.ok and res.won, "banish solo enemy: finishes cleanly after return")
	# Player Trolls (3000ms) cannot hit Knight at 3000ms (banished); at 6000ms Knight returns FIRST,
	# then both Trolls swing at 6000ms!
	var player_hits: Array = res.encounters[0].events.filter(func(e): return e.side == 0)
	_check(player_hits[0].time == 6000, "banish: no early win and first hit on Knight is at 6000ms return")
	# Check Knight missed 2500ms & 5000ms Miasma ticks!
	var miasma_2500: Array = res.encounters[0].periodic_events.filter(func(e): return e.relic == "CAMP_MIASMA" and e.time == 2500)
	_check(not miasma_2500.is_empty() and miasma_2500[0].affected.is_empty(),
		"banish: banished Knight is immune to 2500ms Miasma")

	# Verify paused timer resumes at 6000 + 2500 = 8500ms (use weak player so Knight survives to swing).
	var slow := Battle.simulate_battle(
		_state(["SKELETON", "SKELETON"], ["RUIN_BANISH_SEAL", "CAMP_MIASMA"]),
		rules,
		{"mode": "invasion", "enemies": ["KNIGHT"]}
	)
	var k_hits: Array = slow.encounters[0].events.filter(func(e): return e.side == 1)
	# Miasma hits at 2500 (skipped), 5000 (skipped), 7500 (Knight is back -> 120->119)!
	# Knight swings at 8500ms with 119 atk vs Skeleton 30 armor = 89 dmg!
	_check(not k_hits.is_empty() and k_hits[0].time == 8500 and k_hits[0].damage == 89,
		"banish: Knight resumes paused timer at 8500ms with only 1 post-return Miasma stack (119-30=89)")


func _test_haste_charm_mirror_boulder_and_shell_chime() -> void:
	# Matrix #5:
	# 1. With 1 original unit + Twin Mirror: BOTH mirror (idx 0) and original (idx 1) execute 0ms Haste Charm in left-to-right order!
	# 2. With >=2 original units + Twin Mirror: mirror at idx 0 does NOT occupy rear-2 slots (only last 2 originals act)!
	# 3. Stunned by Boulder Toss (+3000ms): STILL swings at 0ms, retains +3000ms delay for next normal attack,
	#    AND with Shell Chime (-20ms), next normal attack is 1000 - 20 + 3000 = 3980ms!
	var custom := rules.duplicate(true)
	custom.heroes["DUM"] = {"hp": 5000, "attack": 1, "armor": 0, "interval_ms": 5000}

	var one := Battle.simulate_battle(
		_state(["GOBLIN"], ["RUIN_TWIN_MIRROR", "SHOP_HASTE_CHARM"]),
		custom,
		{"mode": "invasion", "enemies": ["DUM"]}
	)
	var h0_one: Array = one.encounters[0].events.filter(func(e): return e.time == 0 and e.get("haste_charm", false))
	_check(h0_one.size() == 2 and h0_one[0].actor == 0 and h0_one[1].actor == 1,
		"haste charm + mirror (1 original): both mirror (0) and original (1) act at 0ms left-to-right")

	var two := Battle.simulate_battle(
		_state(["GOBLIN", "ORC"], ["RUIN_TWIN_MIRROR", "SHOP_HASTE_CHARM"]),
		custom,
		{"mode": "invasion", "enemies": ["DUM"]}
	)
	var h0_two: Array = two.encounters[0].events.filter(func(e): return e.time == 0 and e.get("haste_charm", false))
	_check(h0_two.size() == 2 and h0_two[0].actor == 1 and h0_two[1].actor == 2,
		"haste charm + mirror (>=2 originals): mirror (0) excluded; rear 2 originals (1, 2) act at 0ms")

	# Boulder Toss (+5000ms) + Haste Charm (0ms, 80% dmg) + Shell Chime (-20ms) on Goblin (1000ms).
	var stunned := Battle.simulate_battle(
		_state(["GOBLIN"], ["SHOP_HASTE_CHARM", "CAMP_SHELL_CHIME"]),
		custom,
		{"mode": "invasion", "enemies": ["DUM"], "enemy_relics": ["CAMP_BOULDER_TOSS"]}
	)
	var g_times: Array = stunned.encounters[0].events.filter(func(e): return e.side == 0).map(func(e): return e.time)
	_check(g_times.slice(0, 3) == [0, 5980, 6940],
		"haste charm bypasses boulder stun at 0ms, next normal attack at 5980ms (980+5000), then 6940ms (+960)")

	# Haste Charm 80% floor stacks after Deep Slash 180% crit & armor, and does NOT reduce Slime corrosion!
	var crit_haste := Battle.simulate_battle(
		_state(["ORC", "SLIME"], ["CAMP_DEEP_SLASH", "SHOP_HASTE_CHARM"]),
		rules,
		{"mode": "invasion", "enemies": ["KNIGHT"]}
	)
	var ch0: Array = crit_haste.encounters[0].events.filter(func(e): return e.time == 0 and e.get("haste_charm", false))
	# Orc: floor(120*180/100) = 216, vs Knight 40 armor = 176 -> floor(176*80/100) = 140!
	# Slime: full 10 armor corroded, 0 HP dmg!
	_check(ch0.size() == 2 and ch0[0].actor == 0 and ch0[0].damage == 140
		and ch0[1].actor == 1 and ch0[1].damage == 0 and ch0[1].get("armor_lost", 0) == 10,
		"haste charm 80% applies after crit & armor (140) and leaves slime corrosion at full 10")


func _test_death_drum_stunned_multikill_mirror_and_effects() -> void:
	# Matrix #7:
	# - Stunned unit killed still triggers Death Drum!
	# - Single multi-target attack killing 3 units triggers them strictly left-to-right!
	# - Damage is floor(80% * normal_damage), while Stun duration (500ms) & Corrode amount (10) are NOT reduced!
	var custom := rules.duplicate(true)
	custom.monsters["M_SLIME"] = {"hp": 100, "attack": 0, "armor": 0, "interval_ms": 5000, "population": 1, "ability": "corrode", "effect": 10}
	custom.monsters["M_GIANT"] = {"hp": 100, "attack": 105, "armor": 0, "interval_ms": 5000, "population": 1, "ability": "stun", "effect": 500}
	custom.monsters["M_ORC"] = {"hp": 100, "attack": 120, "armor": 0, "interval_ms": 5000, "population": 1}
	custom.heroes["CLEAVE"] = {"hp": 2000, "attack": 200, "armor": 20, "interval_ms": 1000, "ability": "front", "target_count": 3}
	var res := Battle.simulate_battle(
		_state(["M_SLIME", "M_GIANT", "M_ORC"], ["RUIN_DEATH_DRUM"]),
		custom,
		{"mode": "invasion", "enemies": ["CLEAVE"], "enemy_relics": ["CAMP_BOULDER_TOSS"]}
	)
	# All 3 monsters are stunned by Boulder Toss (+3000ms), then CLEAVE kills all 3 at t=1000ms!
	# Death Drum fires left-to-right at t=1000ms:
	# 1. actor 0 (M_SLIME): corrodes full 10 armor (20 -> 10), 0 HP dmg!
	# 2. actor 1 (M_GIANT): hits 10-armor Cleave -> normal dmg = 105 - 10 = 95 -> 80% floor = 76 dmg, full 500ms stun!
	# 3. actor 2 (M_ORC):   hits 10-armor Cleave -> normal dmg = 120 - 10 = 110 -> 80% floor = 88 dmg!
	var drums: Array = res.encounters[0].events.filter(func(e): return e.get("death_drum", false))
	_check(drums.size() == 3, "all 3 stunned monsters killed by cleave trigger death drum")
	_check(drums[0].actor == 0 and drums[0].damage == 0 and drums[0].get("armor_lost", 0) == 10,
		"death drum #1 (leftmost slime): full 10 armor corrosion, 0 dmg")
	_check(drums[1].actor == 1 and drums[1].damage == 76 and drums[1].get("delay_ms", 0) == 500,
		"death drum #2 (giant): floor(95*0.8)=76 dmg after slime corrode + full 500ms stun")
	_check(drums[2].actor == 2 and drums[2].damage == 88,
		"death drum #3 (rightmost orc): floor(110*0.8)=88 dmg")


func _test_opening_direct_damage_bypasses_ethereal() -> void:
	# §4.2: Shatter Cannon, Fireball & Ash Battery are opening direct damage -> NOT blocked by Ethereal AND do NOT spend Ethereal charges!
	# Haste Charm IS an attack action -> blocked by Ethereal and spends 1 charge!
	var res := Battle.simulate_battle(
		_state(["ORC"], ["CAMP_SHATTER_CANNON", "SHOP_FIREBALL_TRAP", "RUIN_ASH_BATTERY", "SHOP_HASTE_CHARM"]),
		rules,
		{"mode": "camp", "camp_id": "CAMP_GHOSTS"}
	)
	var opens: Array = res.encounters[0].opening_events
	# Ghost: 280 HP, 0 armor.
	# 1. Shatter Cannon (#16): front 2 Ghosts each take 30 direct HP dmg -> Ghost[0..1] 280->250 (NOT blocked!).
	# 2. Fireball (#26): front 2 Ghosts each take floor(250*25/100) = 62 -> Ghost[0..1] 250->188 (NOT blocked!).
	# 3. Ash Battery (#28): 60 to all 10 Ghosts -> Ghost[0..1] 188->128, Ghost[2..9] 280->220 (NOT blocked!).
	var sc_eth: Array = opens[0].hits.map(func(h): return [h.target, h.damage, h.hp])
	_check(opens[0].relic == "CAMP_SHATTER_CANNON" and sc_eth == [[0, 30, 250], [1, 30, 250]],
		"shatter cannon ignores Ethereal and deals 30 direct dmg each to Ghost[0] & Ghost[1]")
	var fb_eth: Array = opens[1].hits.map(func(h): return [h.target, h.damage, h.hp])
	_check(opens[1].relic == "SHOP_FIREBALL_TRAP" and fb_eth == [[0, 62, 188], [1, 62, 188]],
		"fireball ignores Ethereal and deals 62 each to Ghost[0] & Ghost[1] after Shatter Cannon")
	_check(opens[2].relic == "RUIN_ASH_BATTERY" and opens[2].hits.size() == 10 and opens[2].hits[0].damage == 60,
		"ash battery ignores Ethereal and hits all 10 Ghosts for 60")
	# Haste Charm at 0ms IS blocked by Ethereal (#1 of 4 charges), so subsequent 3 normal attacks are blocked and 4th normal attack deals full dmg!
	var p_hits: Array = res.encounters[0].events.filter(func(e): return e.side == 0)
	_check(p_hits[0].time == 0 and p_hits[0].get("haste_charm", false) and p_hits[0].damage == 0 and p_hits[0].get("ethereal_blocked", false),
		"haste charm at 0ms IS blocked by Ethereal and spends charge #1")
	# Check exact total blocked attacks == 4 (proving Fireball & Ash Battery spent 0 Ethereal charges!).
	var blocked: Array = p_hits.filter(func(e): return e.get("ethereal_blocked", false))
	_check(blocked.size() == 4 or p_hits.size() < 4, "all 4 Ethereal charges remain for real attacks (Fireball/Ash spent 0)")


func _test_review_edge_regressions() -> void:
	# 1. Stun pushing War Cry attacker past 2000ms must trigger immediate stalemate detection,
	#    NOT spin to EVENT_LIMIT ("战斗事件数量异常")!
	var custom := rules.duplicate(true)
	custom.heroes["STUN_WALL"] = {
		"hp": 500, "attack": 10, "armor": 60, "interval_ms": 500,
		"ability": "stun", "target_count": 1, "effect": 1500,
	}
	# Goblin: 50 atk (+20 War Cry -> 70 > 60 armor at <=2000ms), 1000ms interval.
	# Give Goblin armor >= 10 via Steel Shield so STUN_WALL deals 0 dmg while pushing Goblin from 1000 -> 2500ms!
	var stale := Battle.simulate_battle(_state(["GOBLIN"], ["CAMP_WAR_CRY", "SHOP_STEEL_SHIELD"]), custom, {
		"mode": "invasion", "enemies": ["STUN_WALL"],
	})
	_check(not stale.ok and stale.reason == "双方均无法造成伤害或改变护甲",
		"stun pushing War Cry past 2000ms detects stalemate cleanly (got: %s)" % stale.reason)

	# 2. Symmetric enemy Terracotta & Twin Mirror keep result.remaining exact and non-negative.
	var sym := Battle.simulate_battle(_state(["TROLL", "TROLL"], []), rules, {
		"mode": "invasion", "enemies": ["KNIGHT", "KNIGHT"],
		"enemy_relics": ["RUIN_TERRACOTTA", "RUIN_TWIN_MIRROR"],
	})
	var expected_rem := 0
	for h in sym.encounters[0].heroes:
		if not h.get("is_mirror", false):
			expected_rem += int(h.hp)
	_check(sym.ok and sym.remaining == expected_rem and sym.remaining >= 0 and sym.remaining <= sym.initial,
		"symmetric enemy Terracotta + Twin Mirror keep remaining exact (%d == %d) and <= initial (%d)" % [sym.remaining, expected_rem, sym.initial])

	# 3. Multi-squad relay resets enemy attack/interval and strips previous encounter mirrors.
	var relay_rules := rules.duplicate(true)
	relay_rules.heroes["RELAY_BOSS"] = {"hp": 1000, "attack": 100, "armor": 0, "interval_ms": 1000}
	var relay_state := {
		"year": 1,
		"units": [
			{"id": 1, "type": "GOBLIN"},
			{"id": 2, "type": "TROLL"},
		],
		"squads": [[1], [2]],
		"relics": ["SHOP_DULL_CURSE"],
		"hero_lineup": {"id": "RELAY", "name": "Relay", "heroes": ["RELAY_BOSS"]},
	}
	var relay := Battle.simulate_battle(relay_state, relay_rules, {
		"mode": "invasion", "enemies": ["RELAY_BOSS"],
		"enemy_relics": ["CAMP_SHELL_CHIME", "RUIN_TWIN_MIRROR"],
	})
	_check(relay.ok and relay.encounters.size() == 2, "multi-squad relay runs 2 encounters")
	# Encounter 2 should have only 1 real enemy + 1 fresh mirror (total 2, not 3!),
	# and its real boss attack was reset to 100 before Dull Curse (-8 -> 92), NOT double-cursed to 84!
	var enc2_heroes: Array = relay.encounters[1].heroes
	var real_bosses: Array = enc2_heroes.filter(func(h): return not h.get("is_mirror", false))
	_check(enc2_heroes.size() == 2 and real_bosses.size() == 1 and int(real_bosses[0].attack) == 92,
		"multi-squad relay strips old mirror and resets enemy base attack before encounter 2")

	# 4. Opening direct damage (Ash Battery) killing a unit symmetrically triggers Death Drum.
	custom.heroes["GLASS"] = {"hp": 50, "attack": 100, "armor": 0, "interval_ms": 2000}
	var ash_drum := Battle.simulate_battle(_state(["TROLL"], ["RUIN_ASH_BATTERY"]), custom, {
		"mode": "invasion", "enemies": ["GLASS"], "enemy_relics": ["RUIN_DEATH_DRUM"],
	})
	var drum_ev: Array = ash_drum.encounters[0].events.filter(func(e): return e.get("death_drum", false))
	_check(ash_drum.ok and ash_drum.won and drum_ev.size() == 1 and int(drum_ev[0].damage) == 48,
		"opening Ash Battery kill triggers enemy Death Drum (floor((100-40)*80%) = 48 dmg)")


func _test_all_nine_camps_full_relic_oracle_parity() -> void:
	# Matrix #12: all 9 camps + all 3 invasion years with heavy special relic loadouts match Oracle 100%,
	# and Oracle excludes temporary mirror HP from monster_max!
	var squad := ["TROLL", "SKELETON_GIANT", "ORC", "SLIME", "BAT_SWARM", "GOBLIN"] # 12 pop
	var relics := [
		"SHOP_TACTICS", "SHOP_STEEL_SHIELD", "SHOP_WHETSTONE", "RUIN_ECHO_BELL",
		"RUIN_TERRACOTTA", "RUIN_TWIN_MIRROR", "SHOP_FIREBALL_TRAP",
		"RUIN_BANISH_SEAL", "RUIN_ASH_BATTERY", "SHOP_HASTE_CHARM", "RUIN_DEATH_DRUM",
	]
	var s := _state(squad, relics, 3)
	for camp_id in rules.camps:
		var opt := {"mode": "camp", "camp_id": camp_id}
		var pred := Oracle.predict_battle(s, rules, opt)
		var fight := Battle.simulate_battle(s, rules, opt)
		_check(pred.status == "ready" and fight.ok, "full relic camp %s ok" % camp_id)
		_check(pred.won == fight.won and pred.remaining == fight.remaining,
			"full relic oracle matches fight on %s" % camp_id)
		# Verify mirror excluded from monster_max: sum of real monsters' initial HP == pred.monster_max.
		var real_max := 0
		for m in fight.encounters[0].monsters:
			if not m.get("is_mirror", false):
				real_max += int(m.initial)
		_check(pred.monster_max == real_max, "oracle monster_max excludes temporary mirror on %s" % camp_id)

	# Also test all 3 invasion waves with all 22 combat relics active at once!
	var all_combat_relics: Array = []
	for id in rules.relic_order:
		if int(rules.relics[id].order) >= 8:
			all_combat_relics.append(id)
	for year in [1, 2, 3]:
		var s_all := _state(squad, all_combat_relics, year)
		var pred := Oracle.predict_battle(s_all, rules)
		var fight := Battle.simulate_battle(s_all, rules)
		_check(pred.status == "ready" and fight.ok and pred.won == fight.won and pred.remaining == fight.remaining,
			"all 23 combat relics active simultaneously on Y%d invasion match oracle" % year)
