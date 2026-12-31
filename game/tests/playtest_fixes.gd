extends SceneTree
## Acceptance tests for all 6 v0.0.3 first-playtest fixes & balance adjustments.

const MainScene = preload("res://main.tscn")
const Battle = preload("res://domain/combat/battle.gd")
const BattleUI = preload("res://ui/battle.gd")
const ArmyUI = preload("res://ui/army.gd")
const UnitsArt = preload("res://ui/units.gd")
const GameSession = preload("res://app/session.gd")

var rules: Dictionary
var failed := 0


func _init() -> void:
	rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	call_deferred("_run")


func _check(cond: bool, msg: String) -> void:
	if not cond:
		push_error("FAIL: " + msg)
		failed += 1
	else:
		print("PASS: " + msg)


func _run() -> void:
	_test_item6_workbook_values()
	await _test_item3_month12_reminder_and_item2_notice()
	await _test_item4_relics_viewers_and_snapshot()
	await _test_item5_battle_replay_relic_targets()
	if failed > 0:
		push_error("playtest_fixes: %d FAILED" % failed)
		quit(1)
	else:
		print("playtest_fixes: ALL PASSED")
		quit(0)


func _ints(arr: Array) -> Array:
	var out: Array = []
	for x in arr:
		out.append(int(x))
	return out


func _test_item6_workbook_values() -> void:
	_check(_ints(rules.relics.SHOP_STEEL_SHIELD.params) == [1, 20], "Round 2: SHOP_STEEL_SHIELD params == [1, 20]")
	_check(_ints(rules.relics.SHOP_WHETSTONE.params) == [2, 20], "Round 2: SHOP_WHETSTONE params == [2, 20]")
	_check(str(rules.relics.SHOP_ARMOR_WEDGE.name) == "破甲锥" and _ints(rules.relics.SHOP_ARMOR_WEDGE.params) == [1, 30, 50],
		"Round 2: SHOP_ARMOR_WEDGE (破甲锥) params == [1, 30, 50]")
	_check(_ints(rules.relics.CAMP_SHATTER_CANNON.params) == [2, 10, 30], "Round 2: CAMP_SHATTER_CANNON params == [2, 10, 30]")
	_check(_ints(rules.relics.SHOP_DUST_TRAP.params) == [1000], "Item 6: SHOP_DUST_TRAP params == [1000]")
	_check(_ints(rules.relics.SHOP_FIREBALL_TRAP.params) == [2, 25, 200], "Item 6: SHOP_FIREBALL_TRAP params == [2, 25, 200]")
	_check(_ints(rules.relics.SHOP_HASTE_CHARM.params) == [2, 80], "Round 2: SHOP_HASTE_CHARM params == [2, 80]")


func _test_item3_month12_reminder_and_item2_notice() -> void:
	var ui = MainScene.instantiate()
	root.add_child(ui)
	await process_frame

	# Pick gift + 2 blueprints to enter Y1 M1 manage phase.
	var gift_id: String = str(ui.state.gift_offers[0])
	ui._action("gift_select:" + gift_id)
	ui._action("gift_confirm")
	await process_frame
	var bp_offers: Array = ui.state.annual_offers
	ui._action("bp_toggle:" + str(bp_offers[0]))
	ui._action("bp_toggle:" + str(bp_offers[1]))
	ui._action("bp_confirm")
	await process_frame
	_check(ui.state.phase == "manage" and ui.state.month == 1, "UI entered Y1 M1 manage phase")

	# Item 2: Verify dynamic max labor cap in set_labor, HUD buttons, and depletion / unused-labor notices.
	var fmt1: String = ui._format_mine_notices([{"depleted_now": true}])
	_check(fmt1 == "金矿已采空", "Item 2: single mine depletion notice without unused labor: " + fmt1)
	var fmt1u: String = ui._format_mine_notices([{"depleted_now": true, "unused": 1}])
	_check(fmt1u == "金矿已采空，本月少用 1 点{work}。", "Item 2: single mine depletion reports unused labor: " + fmt1u)
	var fmt2: String = ui._format_mine_notices([{"depleted_now": true}, {"depleted_now": true}])
	_check(fmt2 == "2 座金矿已采空", "Item 2: multi mine depletion notice without unused labor: " + fmt2)
	var fmt2u: String = ui._format_mine_notices([{"depleted_now": true, "unused": 1}, {"depleted_now": true, "unused": 2}])
	_check(fmt2u == "2 座金矿已采空，本月共少用 3 点{work}。", "Item 2: multi mine depletion reports total unused labor: " + fmt2u)
	var fmt_short: String = ui._format_mine_notices([{"unused": 1}])
	_check(fmt_short == "金矿储量不足，本月少用 1 点{work}。", "Item 2: single mine ore-short notice: " + fmt_short)
	var fmt_short2: String = ui._format_mine_notices([{"unused": 1}, {"unused": 2}])
	_check(fmt_short2 == "2 座金矿储量不足，本月共少用 3 点{work}。", "Item 2: multi mine ore-short notice: " + fmt_short2)

	# Place a test mine with rem=5 (no pickaxe -> max=2) and check set_labor & HUD buttons!
	var dep0: Dictionary = ui.session._state.deposits[0]
	var c0: Vector2i = dep0.cells[0]
	ui.session._state.dug[c0] = true
	ui.session._state.ore[c0] = 5
	ui.session._state.relics.erase("GIFT_PICKAXE")
	var test_mine := {"id": 888, "type": "MINE", "cells": [c0], "deposit_id": str(dep0.id), "labor_target": 0, "work": 4, "progress": 4}
	ui.session._state.buildings.append(test_mine)
	ui.state = ui.session.view()
	ui.chosen = test_mine
	ui._redraw()
	await process_frame
	_check(ui.areas.has("set_labor:888:2") and not ui.areas.has("set_labor:888:3"),
		"Item 2: rem=5 (yield=3) enables labor 0..2 and disables 3 in HUD")
	_check(not ui.session.dispatch({"op": "set_labor", "id": 888, "labor": 3, "revision": ui.state.revision}).ok,
		"Item 2: set_labor=3 rejected when rem=5 (yield=3)")
	_check(ui.session.dispatch({"op": "set_labor", "id": 888, "labor": 2, "revision": ui.state.revision}).ok,
		"Item 2: set_labor=2 accepted when rem=5 (yield=3)")

	# With GIFT_PICKAXE in Y1 (yield=4) and rem=4 -> max labor is 1!
	ui.session._state.relics.append("GIFT_PICKAXE")
	ui.session._state.ore[c0] = 4
	ui.state = ui.session.view()
	ui._redraw()
	await process_frame
	_check(ui.areas.has("set_labor:888:1") and not ui.areas.has("set_labor:888:2") and not ui.areas.has("set_labor:888:3"),
		"Item 2: GIFT_PICKAXE Y1 + rem=4 enables labor 0..1 and disables 2..3 in HUD")
	_check(not ui.session.dispatch({"op": "set_labor", "id": 888, "labor": 2, "revision": ui.state.revision}).ok,
		"Item 2: GIFT_PICKAXE Y1 + rem=4 rejects set_labor=2")
	# Remove temporary test mine before continuing M12 test.
	ui.session._state.buildings.pop_back()
	ui.chosen = {}
	ui.state = ui.session.view()

	# Advance to Month 12 directly via continue_month.
	while ui.state.month < 12:
		ui._action("continue_month")
		if ui.modal == "intel":
			ui._action("close")
	_check(ui.state.month == 12 and ui.state.phase == "manage", "Reached Year 1 Month 12")

	# Even with skip_reminders=true AND 0 idle_work, clicking 'end' in Month 12 MUST open reminder modal!
	ui.skip_reminders = true
	ui.state.forecast.spent = ui.state.forecast.available
	ui._action("end")
	_check(ui.modal == "reminder" and ui.state.month == 12 and ui.state.phase == "manage",
		"Item 3: Month 12 'end' opens reminder modal even with 0 idle work & skip_reminders=true")

	# Closing returns to M12 without settling.
	ui._action("close")
	_check(ui.modal == "" and ui.state.month == 12 and ui.state.phase == "manage",
		"Item 3: closing Month 12 reminder stays in M12")

	# Confirming via continue_month settles M12 and enters Defense Prepare!
	ui._action("continue_month")
	await process_frame
	_check(ui.state.phase == "prepare", "Item 3: confirming Month 12 reminder enters Defense Prepare")

	# Item 4a: Defense Prepare overlay has read-only relics viewer!
	_check(ui.overlay != null and ui.overlay is ArmyUI, "Item 4a: Defense Prepare overlay active")
	var squads_before: Array = ui.state.squads.duplicate(true)
	var relics_before: Array = ui.state.relics.duplicate(true)
	ui.overlay._activate("relics")
	_check(ui.overlay.relics_open, "Item 4a: Defense Prepare relics modal opens")
	_check(ui.overlay.close_relics_modal(), "Item 4a: Defense Prepare relics modal closes cleanly")
	_check(not ui.overlay.relics_open, "Item 4a: Defense Prepare relics modal is closed")
	_check(ui.state.squads == squads_before and ui.state.relics == relics_before,
		"Item 4a: viewing relics in Defense Prepare does not mutate formation or relics")

	ui.queue_free()
	await process_frame


func _test_item4_relics_viewers_and_snapshot() -> void:
	# Build a session, win a camp battle, and verify Battle Replay uses combat-start player_relics snapshot!
	var session := GameSession.new(rules, 17)
	var v := session.view()
	session.dispatch({"op": "pick_gift", "id": str(v.gift_offers[0]), "revision": v.revision})
	v = session.view()
	session.dispatch({"op": "pick_blueprints", "ids": [str(v.annual_offers[0]), str(v.annual_offers[1])], "revision": v.revision})
	v = session.view()
	session.dispatch({"op": "debug_relic", "relic_id": "SHOP_WHETSTONE", "revision": v.revision})
	v = session.view()
	var pre_relics: Array = v.relics.duplicate()

	# Find a tier-1 camp site and simulate a camp battle where player has pre_relics.
	var camp_site: Dictionary = {}
	for s in v.sites:
		if str(s.get("kind", "")) == "CAMP":
			camp_site = s
			break
	_check(not camp_site.is_empty(), "Item 4b: found camp site for camp expedition viewer test")

	# Item 4b: Camp Expedition ArmyUI read-only relics viewer.
	var camp_ui := ArmyUI.new()
	root.add_child(camp_ui)
	camp_ui.setup_camp(v, rules, UnitsArt.make_icons(), camp_site, {"status": "ready", "won": false, "key": "test"})
	camp_ui._activate("relics")
	_check(camp_ui.relics_open, "Item 4b: Camp Expedition relics modal opens")
	_check(camp_ui.close_relics_modal() and not camp_ui.relics_open, "Item 4b: Camp Expedition relics modal closes")
	camp_ui.queue_free()
	await process_frame

	# Item 4c: Battle Replay snapshot isolation + playback freeze while modal open!
	var camp_reward := str(camp_site.payload.get("relic_id", ""))
	var sim_state := {
		"year": 1,
		"units": [{"id": 1, "type": "TROLL"}, {"id": 2, "type": "TROLL"}, {"id": 3, "type": "TROLL"}],
		"squads": [[1, 2, 3]],
		"relics": pre_relics.duplicate(),
	}
	var outcome := Battle.simulate_battle(sim_state, rules, {
		"mode": "camp",
		"camp_id": str(camp_site.payload.get("camp_id", "CAMP_WOLVES")),
	})
	# Simulate post-combat reward grant into live state AFTER battle simulation!
	if not camp_reward.is_empty() and not sim_state.relics.has(camp_reward):
		sim_state.relics.append(camp_reward)

	var replay := BattleUI.new()
	root.add_child(replay)
	replay.setup(outcome, rules)
	await process_frame
	var shown: Array = replay.battle_relics()
	_check(shown == pre_relics and (camp_reward.is_empty() or not shown.has(camp_reward)),
		"Item 4c: Battle Replay shows combat-start relic snapshot only (excludes post-win camp reward)")

	# Opening relics modal freezes playback clock; closing resumes without mutating paused flag.
	replay.paused = false
	replay._act("relics")
	_check(replay.relics_open, "Item 4c: Battle Replay relics modal opens")
	var clock_before: float = replay.clock
	replay._process(0.5)
	_check(is_equal_approx(replay.clock, clock_before), "Item 4c: Battle Replay clock frozen while relics modal is open")
	_check(replay.close_relics_modal() and not replay.relics_open and not replay.paused,
		"Item 4c: closing Battle Replay relics modal restores playback cleanly")
	replay._process(0.25)
	_check(replay.clock > clock_before, "Item 4c: Battle Replay clock advances after closing relics modal")

	replay.queue_free()
	await process_frame


func _test_item5_battle_replay_relic_targets() -> void:
	# 1. Enemy CAMP_DWARVES casts CAMP_SHATTER_CANNON on player's Skeleton + Orc -> "我方骷髅战士等 2 名"
	var dwarves := Battle.simulate_battle({
		"year": 1,
		"units": [{"id": 1, "type": "SKELETON"}, {"id": 2, "type": "ORC"}, {"id": 3, "type": "TROLL"}],
		"squads": [[1, 2, 3]],
		"relics": [],
	}, rules, {"mode": "camp", "camp_id": "CAMP_DWARVES"})
	var ui1 := BattleUI.new()
	root.add_child(ui1)
	ui1.setup(dwarves, rules)
	var shatter_logs: Array = ui1.log_entries.filter(func(r): return str(r.actor).contains("碎甲炮"))
	_check(shatter_logs.size() == 1 and str(shatter_logs[0].target) == "我方骷髅战士等 2 名"
		and str(shatter_logs[0].dmg) == "60" and str(shatter_logs[0].note).contains("直伤 30"),
		"Item 5: enemy CAMP_SHATTER_CANNON target is '我方骷髅战士等 2 名', dmg=60, direct dmg 30 (got: %s)" % str(shatter_logs[0] if not shatter_logs.is_empty() else {}))
	ui1.queue_free()

	# 2. Enemy CAMP_ROCKS casts CAMP_BOULDER_TOSS on player's Troll + Skeleton + Skeleton + Goblin -> "我方巨魔等 3 名"
	var rocks := Battle.simulate_battle({
		"year": 1,
		"units": [{"id": 1, "type": "TROLL"}, {"id": 2, "type": "SKELETON"}, {"id": 3, "type": "SKELETON"}, {"id": 4, "type": "GOBLIN"}],
		"squads": [[1, 2, 3, 4]],
		"relics": [],
	}, rules, {"mode": "camp", "camp_id": "CAMP_ROCKS"})
	var ui2 := BattleUI.new()
	root.add_child(ui2)
	ui2.setup(rocks, rules)
	var boulder_logs: Array = ui2.log_entries.filter(func(r): return str(r.actor).contains("巨石投掷"))
	_check(boulder_logs.size() == 1 and str(boulder_logs[0].target) == "我方巨魔等 3 名",
		"Item 5: enemy CAMP_BOULDER_TOSS target is '我方巨魔等 3 名' (got: %s)" % str(boulder_logs[0].target if not boulder_logs.is_empty() else "NONE"))
	ui2.queue_free()

	# 3. Player casts SHOP_FIREBALL_TRAP (new 2-target 25%) + SHOP_ARMOR_WEDGE (破甲锥) + SHOP_HASTE_CHARM on Rogue + Guard + Archer
	var player_fx := Battle.simulate_battle({
		"year": 1,
		"units": [{"id": 1, "type": "ORC"}],
		"squads": [[1]],
		"relics": ["SHOP_ARMOR_WEDGE", "SHOP_FIREBALL_TRAP", "SHOP_HASTE_CHARM"],
	}, rules, {"mode": "invasion", "enemies": ["ROGUE", "GUARD", "ARCHER"]})
	var ui3 := BattleUI.new()
	root.add_child(ui3)
	ui3.setup(player_fx, rules)
	var wedge_logs: Array = ui3.log_entries.filter(func(r): return str(r.actor).contains("破甲锥"))
	var fb_logs: Array = ui3.log_entries.filter(func(r): return str(r.actor).contains("火球陷阱"))
	var haste_logs: Array = ui3.log_entries.filter(func(r): return str(r.actor).contains("加速护符"))
	_check(wedge_logs.size() == 1 and str(wedge_logs[0].target) == "敌方盗贼" and str(wedge_logs[0].note).contains("+50"),
		"Item 5: player SHOP_ARMOR_WEDGE (破甲锥) single target is '敌方盗贼' with +50 ally attack (got: %s)" % str(wedge_logs[0] if not wedge_logs.is_empty() else {}))
	_check(int(ui3.attack[1]) == 170, "Item 5: BattleUI applies +50 ally attack from 破甲锥 to front Orc (120->170)")
	_check(fb_logs.size() == 1 and str(fb_logs[0].target) == "敌方盗贼等 2 名" and str(fb_logs[0].dmg) == "187" and str(fb_logs[0].note).contains("82/105"),
		"Item 5: player SHOP_FIREBALL_TRAP multi-target log is '敌方盗贼等 2 名', dmg=187 (82/105) (got: %s)" % str(fb_logs[0] if not fb_logs.is_empty() else {}))
	_check(haste_logs.size() == 1 and str(haste_logs[0].note).contains("80%"),
		"Item 5: player SHOP_HASTE_CHARM log notes 80% HP damage (got: %s)" % str(haste_logs[0] if not haste_logs.is_empty() else {}))
	ui3.queue_free()

	# 4. Enemy casts periodic CAMP_MIASMA on player -> target starts with "我方" (never "敌方全体"!)
	var miasma_sim := Battle.simulate_battle({
		"year": 1,
		"units": [{"id": 1, "type": "TROLL"}, {"id": 2, "type": "TROLL"}, {"id": 3, "type": "TROLL"}],
		"squads": [[1, 2, 3]],
		"relics": [],
	}, rules, {"mode": "invasion", "enemies": ["KNIGHT", "KNIGHT"], "enemy_relics": ["CAMP_MIASMA"]})
	var ui4 := BattleUI.new()
	root.add_child(ui4)
	ui4.setup(miasma_sim, rules)
	# Advance past first 2500ms Miasma tick.
	ui4._process(3.0)
	var miasma_logs: Array = ui4.log_entries.filter(func(r): return str(r.actor).contains("蚀力瘴毒"))
	_check(not miasma_logs.is_empty() and str(miasma_logs[0].target).begins_with("我方"),
		"Item 5: enemy CAMP_MIASMA periodic target references player side ('我方...'), got: %s" % str(miasma_logs[0].target if not miasma_logs.is_empty() else "NONE"))
	ui4.queue_free()
	await process_frame
