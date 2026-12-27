extends SceneTree
## Phase 4d tests: 2-month recovery timeline (M9->M11, M10->M12, year-end->Y+1 M3),
## knocked-out units recovery, immediate labor/forecast drop without mutating mine.labor_target,
## recovering-unit formation lock, and GIFT_SANATORIUM waiver + same-month no-double-fight.

const Session = preload("res://app/session.gd")
const Events = preload("res://domain/world/events.gd")
const Army = preload("res://domain/army/army.gd")

const DIRS := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]

var rules: Dictionary
var checks := 0
var failures := 0


func _initialize() -> void:
	rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	_test_m9_and_m10_camp_recovery_and_mine_labor_preservation()
	_test_year_end_defense_recovery_to_y2_m3()
	_test_sanatorium_camp_waiver_and_same_month_lock()
	_test_sanatorium_year_end_defense_waiver()
	print("Phase 4d recovery checks: %d, failures: %d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(msg)


func _shortest_dig_path(v: Dictionary, target_site: Dictionary) -> Array:
	var w := int(rules.globals.MAP_W)
	var h := int(rules.globals.MAP_H)
	var site_block := {}
	for sa in v.sites:
		if not bool(sa.get("resolved", false)):
			for c in sa.cells:
				site_block[c] = true
	var goals := {}
	for c in target_site.cells:
		for d: Vector2i in DIRS:
			var n: Vector2i = c + d
			if not site_block.has(n) and int(v.terrain.get(n, 0)) > 0:
				goals[n] = true
	var dist := {}
	var prev := {}
	var queue: Array = []
	for cell in v.roads:
		dist[cell] = 0
		queue.append(cell)
	var found := Vector2i(-1, -1)
	var head := 0
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		if goals.has(cur):
			found = cur
			break
		for d: Vector2i in DIRS:
			var n: Vector2i = cur + d
			if n.x < 0 or n.x >= w or n.y < 0 or n.y >= h or dist.has(n) or site_block.has(n):
				continue
			if not v.dug.has(n) and int(v.terrain.get(n, 0)) == 0:
				continue
			dist[n] = int(dist[cur]) + 1
			prev[n] = cur
			queue.append(n)
	if found == Vector2i(-1, -1):
		return []
	var path: Array = []
	var p := found
	while not v.dug.has(p):
		path.push_front(p)
		p = prev[p]
	return path


func _dig_to_site(s: Session, site_id: String) -> bool:
	var v := s.view()
	var target := Events.find_site(v, site_id)
	if target.is_empty():
		return false
	if bool(target.get("connected", false)):
		return true
	var path := _shortest_dig_path(v, target)
	if path.is_empty():
		return false
	for c: Vector2i in path:
		v = s.view()
		if not s.dispatch({"op": "dig", "a": c, "b": c, "revision": v.revision}).ok:
			return false
	for _m in 6:
		v = s.view()
		if bool(Events.find_site(v, site_id).get("connected", false)):
			return true
		if v.orders.is_empty():
			break
		if not s.dispatch({"op": "end", "revision": v.revision}).ok:
			return false
	return bool(Events.find_site(s.view(), site_id).get("connected", false))


func _build_starter_mine(s: Session) -> int:
	var v := s.view()
	for sh in v.mine_shapes:
		for y in range(20, 28):
			for x in range(20, 28):
				for mir in [false, true]:
					for rot in 4:
						var cmd := {
							"op": "debug_build", "type": "MINE", "shape": sh,
							"anchor": Vector2i(x, y), "rotation": rot, "mirror": mir, "revision": v.revision,
						}
						if s.preview(cmd).ok:
							if s.dispatch(cmd).ok:
								var nv := s.view()
								return int(nv.buildings[nv.buildings.size() - 1].id)
	return -1


func _pick_squad_of_type(v: Dictionary, mtype: String, count: int) -> Array:
	var sq: Array = []
	for u in v.units:
		if str(u.type) == mtype and Army.can_unit_fight(u, int(v.year), int(v.month)):
			sq.append(int(u.id))
			if sq.size() >= count:
				break
	return sq


func _find_winning_camp_squad(s: Session, site_id: String) -> Dictionary:
	var recipes := [
		[["TROLL", 3]],
		[["SKELETON_GIANT", 2], ["BAT_SWARM", 6]],
		[["TROLL", 1], ["SKELETON_GIANT", 1], ["BAT_SWARM", 5]],
		[["TROLL", 2], ["BAT_SWARM", 4]],
		[["SKELETON", 2], ["TROLL", 1], ["BAT_SWARM", 6]],
		[["SKELETON", 4], ["BAT_SWARM", 8]],
		[["TROLL", 1], ["SKELETON", 3], ["SLIME", 2], ["BAT_SWARM", 3]],
		[["TROLL", 2], ["ORC", 2]],
		[["SKELETON", 2], ["TROLL", 2], ["SLIME", 2]],
		[["TROLL", 1], ["ORC", 3], ["SLIME", 2]],
	]
	for recipe in recipes:
		var v := s.view()
		var sq: Array = []
		var ok_recipe := true
		for item in recipe:
			var picked := _pick_squad_of_type(v, str(item[0]), int(item[1]))
			if picked.size() < int(item[1]):
				ok_recipe = false
				break
			sq.append_array(picked)
		if not ok_recipe:
			continue
		if not s.dispatch({"op": "formation", "squads": [sq], "revision": v.revision}).ok:
			continue
		var pred := s.predict_camp(site_id)
		if pred.status == "ready" and bool(pred.won):
			return {"squad": sq, "oracle": pred}
	return {"squad": [], "oracle": {}}


func _pick_neutral_gift(s: Session) -> void:
	var v := s.view()
	if v.phase != "pick_gift":
		return
	var pick := str(v.gift_offers[0])
	for g in ["GIFT_PICKAXE", "GIFT_VOUCHER", "GIFT_COMPASS", "GIFT_EXTRA_BP"]:
		if v.gift_offers.has(g):
			pick = g
			break
	s.dispatch({"op": "pick_gift", "id": pick, "revision": v.revision})


func _test_m9_and_m10_camp_recovery_and_mine_labor_preservation() -> void:
	var s := Session.new(rules, 17)
	_pick_neutral_gift(s)
	var v := s.view()
	s.dispatch({"op": "pick_blueprints", "ids": [v.annual_offers[0], v.annual_offers[1]], "revision": v.revision})
	# Build a starter mine & set labor_target = 3.
	var mine_id := _build_starter_mine(s)
	_check(mine_id > 0, "built starter mine for recovery labor test")
	v = s.view()
	_check(s.dispatch({"op": "set_labor", "id": mine_id, "labor": 3, "revision": v.revision}).ok,
		"set starter mine labor_target=3")

	# Add diverse roster so we have 2 distinct winning teams for any tier-1 camp pair!
	for pair in [["TROLL", 4], ["SKELETON_GIANT", 4], ["BAT_SWARM", 12], ["SLIME", 4], ["SKELETON", 4]]:
		v = s.view()
		s.dispatch({"op": "debug_units", "type": pair[0], "count": pair[1], "revision": v.revision})

	# Find the 2 near tier-1 camps and dig to both early.
	v = s.view()
	var near_camps: Array = []
	for sa in v.sites:
		if str(sa.kind) == "CAMP" and str(sa.band) == "near":
			near_camps.append(sa)
	_check(near_camps.size() == 2, "found 2 near tier-1 camps")
	var camp_a_id := str(near_camps[0].id)
	var camp_b_id := str(near_camps[1].id)
	_check(_dig_to_site(s, camp_a_id), "dug to near camp A")
	_check(_dig_to_site(s, camp_b_id), "dug to near camp B")

	# Jump to Year 1 Month 9!
	v = s.view()
	_check(s.dispatch({"op": "debug_date", "year": 1, "month": 9, "revision": v.revision}).ok, "jump to Y1 M9")
	v = s.view()
	var labor_before_m9: int = int(v.labor) # 4 goblins + 4+4+12+4+4 = 32
	_check(labor_before_m9 == 32, "Y1 M9 starts with 32 labor (got %d)" % labor_before_m9)

	# Find a winning team and fight camp A in M9!
	var win_a := _find_winning_camp_squad(s, camp_a_id)
	var team_a: Array = win_a.squad
	var oracle_a: Dictionary = win_a.oracle
	_check(not team_a.is_empty() and bool(oracle_a.get("won", false)), "M9 team predicted to win camp A")
	var team_a_labor: int = team_a.size()
	v = s.view()
	var units_count_before: int = v.units.size()
	_check(s.dispatch({"op": "camp_fight", "site_id": camp_a_id, "oracle_key": oracle_a.key, "revision": v.revision}).ok,
		"M9 camp_fight succeeds")

	# Verify IMMEDIATE post-battle effects in M9:
	v = s.view()
	_check(v.units.size() == units_count_before, "no permanent unit loss after camp fight (even if units fell)")
	_check(int(v.labor) == labor_before_m9 - team_a_labor, "M9 labor immediately drops by deployed labor upon camp victory")
	_check(v.squads.is_empty(), "recovering units stripped from squads immediately after camp victory")
	var mine_after := {}
	for b in v.buildings:
		if int(b.id) == mine_id:
			mine_after = b
	_check(int(mine_after.labor_target) == 3, "mine labor_target strictly preserved (3) after camp battle")
	for uid in team_a:
		var u := {}
		for item in v.units:
			if int(item.id) == int(uid):
				u = item
				break
		_check(u.get("recover_until", Vector2i.ZERO) == Vector2i(1, 11),
			"M9 fighter #%d has recover_until=(1, 11)" % uid)
		_check(not Army.is_unit_available(u, 1, 9) and not Army.is_unit_available(u, 1, 10) and Army.is_unit_available(u, 1, 11),
			"M9 fighter #%d recovering in M9 & M10, available at start of M11" % uid)
	# Attempting to place recovering unit into formation MUST fail!
	_check(not s.dispatch({"op": "formation", "squads": [[team_a[0]]], "revision": v.revision}).ok,
		"cannot place recovering unit into formation during M9")

	# End M9 -> enter M10: team_a STILL recovering; fight camp B with remaining healthy units!
	_check(s.dispatch({"op": "end", "revision": v.revision}).ok, "settle M9 -> M10")
	v = s.view()
	_check(int(v.month) == 10 and int(v.labor) == labor_before_m9 - team_a_labor,
		"in M10, M9 fighters are still recovering")

	var win_b := _find_winning_camp_squad(s, camp_b_id)
	var team_b: Array = win_b.squad
	var oracle_b: Dictionary = win_b.oracle
	_check(not team_b.is_empty() and bool(oracle_b.get("won", false)), "M10 team B predicted to win camp B")
	v = s.view()
	var labor_before_m10_fight := int(v.labor)
	var team_b_labor: int = team_b.size()
	_check(s.dispatch({"op": "camp_fight", "site_id": camp_b_id, "oracle_key": oracle_b.key, "revision": v.revision}).ok,
		"M10 camp_fight succeeds")
	v = s.view()
	_check(int(v.labor) == labor_before_m10_fight - team_b_labor,
		"M10 labor drops immediately by deployed labor (%d -> %d)" % [labor_before_m10_fight, int(v.labor)])
	for uid in team_b:
		var u := {}
		for item in v.units:
			if int(item.id) == int(uid):
				u = item
				break
		_check(u.get("recover_until", Vector2i.ZERO) == Vector2i(1, 12),
			"M10 fighter #%d has recover_until=(1, 12)" % uid)

	# End M10 -> enter M11: team_a RETURNS (+team_a_labor), team_b STILL recovering!
	_check(s.dispatch({"op": "end", "revision": v.revision}).ok, "settle M10 -> M11")
	v = s.view()
	_check(int(v.month) == 11 and int(v.labor) == labor_before_m10_fight - team_b_labor + team_a_labor,
		"at start of M11, M9 team A returned while M10 team B still recovers")
	_check(s.dispatch({"op": "formation", "squads": [[team_a[0]]], "revision": v.revision}).ok,
		"M9 team A unit is selectable again at start of M11")
	v = s.view()
	_check(not s.dispatch({"op": "formation", "squads": [[team_b[0]]], "revision": v.revision}).ok,
		"M10 team B unit is STILL locked during M11")

	# End M11 -> enter M12: team_b RETURNS! Everyone available for M12 & Year-End Defense!
	_check(s.dispatch({"op": "end", "revision": v.revision}).ok, "settle M11 -> M12")
	v = s.view()
	_check(int(v.month) == 12 and int(v.labor) == v.units.size(),
		"at start of M12, M10 team B returned — full roster (%d) available for Dec defense" % v.units.size())


func _test_year_end_defense_recovery_to_y2_m3() -> void:
	var s := Session.new(rules, 23)
	_pick_neutral_gift(s)
	var v := s.view()
	s.dispatch({"op": "pick_blueprints", "ids": [v.annual_offers[0], v.annual_offers[1]], "revision": v.revision})
	var mine_id := _build_starter_mine(s)
	v = s.view()
	s.dispatch({"op": "set_labor", "id": mine_id, "labor": 3, "revision": v.revision})
	v = s.view()
	s.dispatch({"op": "debug_units", "type": "TROLL", "count": 3, "revision": v.revision})
	v = s.view()
	# Jump to Y1 M12 and settle into prepare.
	s.dispatch({"op": "debug_date", "year": 1, "month": 12, "revision": v.revision})
	v = s.view()
	s.dispatch({"op": "end", "revision": v.revision})
	v = s.view()
	_check(v.phase == "prepare", "entered Y1 prepare phase")

	# Deploy 3 Trolls (12 pop), leave 4 Goblins at home!
	var trolls := _pick_squad_of_type(v, "TROLL", 3)
	_check(s.dispatch({"op": "formation", "squads": [trolls], "revision": v.revision}).ok, "deploy 3 trolls for Y1 defense")
	v = s.view()
	_check(s.dispatch({"op": "fight", "revision": v.revision}).ok, "fight Y1 defense")
	v = s.view()
	_check(v.phase == "report" and v.ending == "continue", "Y1 defense won")
	# Defenders immediately marked recover_until = (2, 3)!
	for uid in trolls:
		for u in v.units:
			if int(u.id) == uid:
				_check(u.get("recover_until", Vector2i.ZERO) == Vector2i(2, 3),
					"Y1 defender #%d immediately has recover_until=(2, 3)" % uid)

	# Enter Y2 M1 -> pick blueprints -> verify defenders unavailable in Y2 M1 & Y2 M2, return in Y2 M3!
	_check(s.dispatch({"op": "next_year", "revision": v.revision}).ok, "advance to Y2")
	v = s.view()
	_check(s.dispatch({"op": "pick_blueprints", "ids": [v.annual_offers[0], v.annual_offers[1]], "revision": v.revision}).ok,
		"pick Y2 blueprints")
	v = s.view()
	_check(int(v.year) == 2 and int(v.month) == 1 and int(v.labor) == 4,
		"Y2 M1: 3 defending trolls recovering, only 4 non-fighting goblins provide labor (got %d)" % int(v.labor))
	_check(not s.dispatch({"op": "formation", "squads": [[trolls[0]]], "revision": v.revision}).ok,
		"Y2 M1: Y1 defender cannot enter formation")
	# Mine labor_target still 3!
	for b in v.buildings:
		if int(b.id) == mine_id:
			_check(int(b.labor_target) == 3, "mine labor_target still 3 across year boundary")

	_check(s.dispatch({"op": "end", "revision": v.revision}).ok, "settle Y2 M1 -> Y2 M2")
	v = s.view()
	_check(int(v.month) == 2 and int(v.labor) == 4, "Y2 M2: defenders STILL recovering (labor=4)")
	_check(not s.dispatch({"op": "formation", "squads": [[trolls[0]]], "revision": v.revision}).ok,
		"Y2 M2: Y1 defender still locked")

	_check(s.dispatch({"op": "end", "revision": v.revision}).ok, "settle Y2 M2 -> Y2 M3")
	v = s.view()
	_check(int(v.month) == 3 and int(v.labor) == 7, "Y2 M3: defenders returned at start of March (labor=7)")
	_check(s.dispatch({"op": "formation", "squads": [trolls], "revision": v.revision}).ok,
		"Y2 M3: defenders selectable for formation again")


func _test_sanatorium_camp_waiver_and_same_month_lock() -> void:
	var s := Session.new(rules, 19)
	_pick_neutral_gift(s)
	var v := s.view()
	s.dispatch({"op": "pick_blueprints", "ids": [v.annual_offers[0], v.annual_offers[1]], "revision": v.revision})
	for pair in [["TROLL", 3], ["SKELETON_GIANT", 2], ["BAT_SWARM", 8], ["SLIME", 2], ["SKELETON", 4]]:
		v = s.view()
		s.dispatch({"op": "debug_units", "type": pair[0], "count": pair[1], "revision": v.revision})
	# Grant GIFT_SANATORIUM directly to state via internal reference for isolated 4d test.
	Events.grant_relic(s._state, rules, "GIFT_SANATORIUM")

	v = s.view()
	var near_camps: Array = []
	for sa in v.sites:
		if str(sa.kind) == "CAMP" and str(sa.band) == "near":
			near_camps.append(sa)
	var camp0_id := str(near_camps[0].id)
	var camp1_id := str(near_camps[1].id)
	_check(_dig_to_site(s, camp0_id), "sanatorium test: dug to camp 0")
	_check(_dig_to_site(s, camp1_id), "sanatorium test: dug to camp 1")

	v = s.view()
	var labor_before := int(v.labor)
	var win0 := _find_winning_camp_squad(s, camp0_id)
	var team: Array = win0.squad
	var o0: Dictionary = win0.oracle
	_check(not team.is_empty() and bool(o0.get("won", false)), "sanatorium test: team wins camp 0")
	v = s.view()
	_check(s.dispatch({"op": "camp_fight", "site_id": camp0_id, "oracle_key": o0.key, "revision": v.revision}).ok,
		"sanatorium test: first camp fight succeeds")

	v = s.view()
	_check(bool(v.relic_flags.get("sanatorium_used", false)), "GIFT_SANATORIUM consumed after first camp battle")
	_check(int(v.labor) == labor_before, "GIFT_SANATORIUM waives recovery — 0 labor lost!")
	for uid in team:
		for u in v.units:
			if int(u.id) == uid:
				_check(not u.has("recover_until"), "waived unit #%d has no recover_until" % uid)

	# CRITICAL: Same-month no-double-fight MUST still reject fighting camp 1 in the SAME month!
	var o1_same := s.predict_camp(camp1_id)
	_check(o1_same.status == "illegal", "same-month second camp oracle rejects units that already fought this month")
	_check(not s.dispatch({"op": "camp_fight", "site_id": camp1_id, "oracle_key": o1_same.key, "revision": v.revision}).ok,
		"same-month second camp_fight rejected even after GIFT_SANATORIUM waiver")

	# Next month: waived units CAN fight camp 1, and now (sanatorium already spent) they enter normal 2-month recovery!
	_check(s.dispatch({"op": "end", "revision": v.revision}).ok, "advance to next month")
	var win1 := _find_winning_camp_squad(s, camp1_id)
	var team1: Array = win1.squad
	var o1_next: Dictionary = win1.oracle
	_check(not team1.is_empty() and o1_next.status == "ready" and bool(o1_next.won),
		"next month waived team is eligible & predicted to win camp 1")
	v = s.view()
	var m_fight := int(v.month)
	_check(s.dispatch({"op": "camp_fight", "site_id": camp1_id, "oracle_key": o1_next.key, "revision": v.revision}).ok,
		"second camp fight in next month succeeds")
	v = s.view()
	var expected_until := Army.add_months(int(v.year), m_fight, 2)
	_check(int(v.labor) == labor_before - team1.size(),
		"second battle (after sanatorium spent) applies normal 2-month recovery & labor drop")
	for uid in team1:
		for u in v.units:
			if int(u.id) == uid:
				_check(u.get("recover_until", Vector2i.ZERO) == expected_until,
					"second battle fighter #%d recovers until %s" % [uid, str(expected_until)])


func _test_sanatorium_year_end_defense_waiver() -> void:
	var s := Session.new(rules, 29)
	_pick_neutral_gift(s)
	var v := s.view()
	s.dispatch({"op": "pick_blueprints", "ids": [v.annual_offers[0], v.annual_offers[1]], "revision": v.revision})
	v = s.view()
	s.dispatch({"op": "debug_units", "type": "TROLL", "count": 3, "revision": v.revision})
	Events.grant_relic(s._state, rules, "GIFT_SANATORIUM")
	v = s.view()
	s.dispatch({"op": "debug_date", "year": 1, "month": 12, "revision": v.revision})
	v = s.view()
	s.dispatch({"op": "end", "revision": v.revision})
	v = s.view()
	var trolls := _pick_squad_of_type(v, "TROLL", 3)
	s.dispatch({"op": "formation", "squads": [trolls], "revision": v.revision})
	v = s.view()
	_check(s.dispatch({"op": "fight", "revision": v.revision}).ok, "Y1 defense with GIFT_SANATORIUM succeeds")
	v = s.view()
	_check(bool(v.relic_flags.get("sanatorium_used", false)), "GIFT_SANATORIUM consumed by Y1 defense")
	s.dispatch({"op": "next_year", "revision": v.revision})
	v = s.view()
	s.dispatch({"op": "pick_blueprints", "ids": [v.annual_offers[0], v.annual_offers[1]], "revision": v.revision})
	v = s.view()
	_check(int(v.year) == 2 and int(v.month) == 1 and int(v.labor) == 7,
		"Y2 M1 has full 7 labor when Y1 defense recovery was waived by GIFT_SANATORIUM")
