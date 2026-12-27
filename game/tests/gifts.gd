extends SceneTree
## Phase 5 & Phase 6 verification:
## - All 7 Demon Lord opening gifts (7-draw-3-pick-1) and every §0.2 / §5.2 edge case
## - v0.0.3 cheats (debug_relic, debug_reveal_all, debug_clear_recovery) & PlaytestLog
## - Demo-minimal combat replay (ui/battle.gd) with opening + periodic + special relic events

const Session = preload("res://app/session.gd")
const Gifts = preload("res://domain/campaign/gifts.gd")
const Events = preload("res://domain/world/events.gd")
const Blueprints = preload("res://domain/world/blueprints.gd")
const Mining = preload("res://domain/world/mining.gd")
const Combat = preload("res://domain/combat/battle.gd")
const Replay = preload("res://ui/battle.gd")

var rules: Dictionary
var checks := 0
var failures := 0


func _init() -> void:
	rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	_test_pool_and_flow()
	_test_loan()
	_test_temp_labor_and_pickaxe()
	_test_extra_bp()
	_test_compass()
	_test_voucher()
	_test_sanatorium_branches()
	_test_cheats_log_and_replay()
	print("Phase 5+6 gifts/cheats/replay checks: %d, failures: %d" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		push_error("FAIL: " + msg)


func _find_seed_offering(gift_id: String) -> int:
	for seed_val in range(1, 300):
		var s := Session.new(rules, seed_val)
		if s.view().get("gift_offers", []).has(gift_id):
			return seed_val
	return -1


func _pick_gift_and_bps(s: Session, gift_id: String) -> void:
	var v := s.view()
	_check(s.dispatch({"op": "pick_gift", "id": gift_id, "revision": v.revision}).ok,
		"pick_gift %s succeeds" % gift_id)
	v = s.view()
	_check(v.phase == "pick_blueprints", "after pick_gift transitions to pick_blueprints")
	_check(s.dispatch({"op": "pick_blueprints", "ids": [v.annual_offers[0], v.annual_offers[1]], "revision": v.revision}).ok,
		"pick_blueprints after %s succeeds" % gift_id)


func _find_mine_place(s: Session) -> Dictionary:
	var v := s.view()
	for shape in v.mine_shapes:
		for rot in 4:
			for mir in [false, true]:
				for y in range(18, 30):
					for x in range(18, 30):
						var cmd := {
							"op": "build", "type": "MINE", "shape": shape,
							"rotation": rot, "mirror": mir, "anchor": Vector2i(x, y),
							"revision": v.revision,
						}
						if s.preview(cmd).ok:
							return cmd
	return {}


func _find_bp_place(s: Session, bp_uid: int) -> Dictionary:
	var v := s.view()
	for rot in 4:
		for y in range(18, 30):
			for x in range(18, 30):
				var cmd := {
					"op": "build", "type": "BLUEPRINT", "blueprint_uid": bp_uid,
					"rotation": rot, "mirror": false, "anchor": Vector2i(x, y),
					"revision": v.revision,
				}
				if s.preview(cmd).ok:
					return cmd
	return {}


func _advance_to_next_year(s: Session) -> void:
	# Ensure player wins year-end defense cleanly via debug units, then advance to Y+1 M1.
	var v := s.view()
	if v.phase == "manage":
		s.dispatch({"op": "debug_units", "type": "TROLL", "count": 3, "revision": v.revision})
		v = s.view()
		if not v.relics.has("SHOP_STEEL_SHIELD"):
			s.dispatch({"op": "debug_relic", "relic_id": "SHOP_STEEL_SHIELD", "revision": v.revision})
		v = s.view()
		if not v.relics.has("SHOP_WHETSTONE"):
			s.dispatch({"op": "debug_relic", "relic_id": "SHOP_WHETSTONE", "revision": v.revision})
	while s.view().phase == "manage":
		v = s.view()
		s.dispatch({"op": "end", "revision": v.revision})
	v = s.view()
	var sq: Array = []
	var pop := 0
	for u in v.units:
		if u.type == "TROLL":
			var upop := int(rules.monsters[u.type].population)
			if pop + upop <= 12:
				sq.append(int(u.id))
				pop += upop
	s.dispatch({"op": "formation", "squads": [sq], "revision": v.revision})
	v = s.view()
	s.dispatch({"op": "fight", "revision": v.revision})
	v = s.view()
	_check(v.phase == "report" and v.ending == "continue", "won year-end defense before advancing year")
	s.dispatch({"op": "next_year", "revision": v.revision})


func _test_pool_and_flow() -> void:
	var all_gifts := Gifts.all_gift_ids(rules)
	_check(all_gifts.size() == 7, "exactly 7 opening gifts in rules.relics")
	var s1 := Session.new(rules, 42)
	var s2 := Session.new(rules, 42)
	var v1 := s1.view()
	var v2 := s2.view()
	_check(v1.phase == "pick_gift", "new v0.0.3 session starts in pick_gift phase")
	_check(v1.gift_offers.size() == 3, "3 gift offers drawn at opening")
	_check(v1.gift_offers == v2.gift_offers, "gift offers deterministic by seed")
	var uniq := {}
	for g in v1.gift_offers:
		uniq[g] = true
	_check(uniq.size() == 3, "3 gift offers are distinct")

	# Reject non-gift operations during pick_gift
	_check(not s1.dispatch({"op": "end", "revision": v1.revision}).ok, "cannot end month during pick_gift")
	_check(not s1.dispatch({"op": "pick_blueprints", "ids": ["BP_WORKSHOP", "BP_BONE_PILE"], "revision": v1.revision}).ok,
		"cannot pick_blueprints before pick_gift")

	# Find a gift NOT in offers and verify rejection
	var unoffered := ""
	for g in all_gifts:
		if not v1.gift_offers.has(g):
			unoffered = g
			break
	_check(not s1.dispatch({"op": "pick_gift", "id": unoffered, "revision": v1.revision}).ok,
		"unoffered gift rejected")
	_check(not s1.dispatch({"op": "pick_gift", "id": "INVALID", "revision": v1.revision}).ok,
		"invalid gift ID rejected")

	# Pick valid gift -> enters pick_blueprints -> cannot pick_gift twice
	var chosen := str(v1.gift_offers[0])
	_check(s1.dispatch({"op": "pick_gift", "id": chosen, "revision": v1.revision}).ok, "valid pick_gift succeeds")
	v1 = s1.view()
	_check(v1.phase == "pick_blueprints" and v1.gift_picked == chosen and v1.relics.has(chosen),
		"pick_gift grants relic, records gift_picked, opens pick_blueprints")
	_check(not s1.dispatch({"op": "pick_gift", "id": chosen, "revision": v1.revision}).ok,
		"cannot pick_gift twice")


func _test_loan() -> void:
	var seed_val := _find_seed_offering("GIFT_LOAN")
	_check(seed_val > 0, "found seed offering GIFT_LOAN")
	var s := Session.new(rules, seed_val)
	_check(s.view().gold == 50, "starts with 50 gold before GIFT_LOAN")
	_pick_gift_and_bps(s, "GIFT_LOAN")
	var v := s.view()
	_check(v.gold == 150, "GIFT_LOAN grants +100 gold immediately (50 -> 150)")

	# Spend down to 30 gold before Year 2 to verify negative balance (-20g) repayment!
	s._state.gold = 30
	_advance_to_next_year(s)
	v = s.view()
	_check(v.year == 2 and v.month == 1 and v.gold == -20 and int(v.get("last_loan_repaid", 0)) == 50,
		"Y2M1 loan repayment deducts 50g into negative balance (30 -> -20)")
	_check(s.dispatch({"op": "pick_blueprints", "ids": [v.annual_offers[0], v.annual_offers[1]], "revision": v.revision}).ok,
		"Y2 pick_blueprints works even under negative gold")

	# 0-gold MINE placement MUST still work under negative gold (-20g) and subsequent income adds back!
	var mine_cmd := _find_mine_place(s)
	_check(not mine_cmd.is_empty(), "0-gold mine build allowed when gold is -20")
	_check(s.dispatch(mine_cmd).ok, "can build 0-gold mine under negative gold")
	# Wait for mine to finish (debug_clear_recovery so workers can build right away)
	v = s.view()
	s.dispatch({"op": "debug_clear_recovery", "revision": v.revision})
	v = s.view()
	s.dispatch({"op": "end", "revision": v.revision})
	v = s.view()
	var mine_id := -1
	for b in v.buildings:
		if b.type == "MINE":
			mine_id = int(b.id)
			break
	_check(mine_id > 0, "mine completed under negative gold")
	s.dispatch({"op": "set_labor", "id": mine_id, "labor": 3, "revision": v.revision})
	v = s.view()
	s.dispatch({"op": "end", "revision": v.revision})
	v = s.view()
	_check(v.gold == -11, "subsequent mining income (+9g) adds normally to negative balance (-20 -> -11)")

	# Advance to Year 3 -> second -50g repayment!
	_advance_to_next_year(s)
	v = s.view()
	_check(v.year == 3 and v.month == 1 and int(v.get("last_loan_repaid", 0)) == 50,
		"Y3M1 deducts second 50g loan repayment")
	var y3_repay_found := false
	for le in v.ledger:
		if int(le.year) == 3 and int(le.month) == 1 and str(le.kind) == "loan_repay" and int(le.amount) == -50:
			y3_repay_found = true
			break
	_check(y3_repay_found, "Y3M1 loan_repay ledger entry (-50g) recorded accurately")


func _test_temp_labor_and_pickaxe() -> void:
	# 1. GIFT_TEMP_LABOR: +2 in Y1, expires Y2
	var s_lab := Session.new(rules, _find_seed_offering("GIFT_TEMP_LABOR"))
	_pick_gift_and_bps(s_lab, "GIFT_TEMP_LABOR")
	var v := s_lab.view()
	_check(v.labor == 6 and int(v.forecast.temp_labor) == 2,
		"GIFT_TEMP_LABOR gives +2 labor in Y1 (4 goblins + 2 = 6)")
	_advance_to_next_year(s_lab)
	v = s_lab.view()
	s_lab.dispatch({"op": "pick_blueprints", "ids": [v.annual_offers[0], v.annual_offers[1]], "revision": v.revision})
	v = s_lab.view()
	_check(int(v.forecast.temp_labor) == 0, "GIFT_TEMP_LABOR expires in Y2M1")

	# 2. GIFT_PICKAXE: 4/8/12 gold in Y1, deducts full ore, expires Y2 (3/6/9)
	var s_pick := Session.new(rules, _find_seed_offering("GIFT_PICKAXE"))
	_pick_gift_and_bps(s_pick, "GIFT_PICKAXE")
	var mine_cmd := _find_mine_place(s_pick)
	_check(s_pick.dispatch(mine_cmd).ok, "build mine with GIFT_PICKAXE")
	v = s_pick.view()
	s_pick.dispatch({"op": "end", "revision": v.revision}) # completes 4-work mine in M1 with 4 goblins
	v = s_pick.view()
	var mine_b := {}
	for b in v.buildings:
		if b.type == "MINE":
			mine_b = b
			break
	_check(not mine_b.is_empty(), "mine completed in Y1M1")
	var expected_y1 := {1: 4, 2: 8, 3: 12}
	for lvl in [1, 2, 3]:
		v = s_pick.view()
		s_pick.dispatch({"op": "set_labor", "id": int(mine_b.id), "labor": lvl, "revision": v.revision})
		v = s_pick.view()
		_check(int(v.forecast.mine_reports[mine_b.id].income) == expected_y1[lvl],
			"GIFT_PICKAXE Y1 labor %d yields %d gold" % [lvl, expected_y1[lvl]])
	var ore_before := Mining.covered_remaining(v.ore, mine_b.cells)
	s_pick.dispatch({"op": "end", "revision": v.revision}) # settles with labor=3 -> 12 gold extracted!
	v = s_pick.view()
	var ore_after := Mining.covered_remaining(v.ore, mine_b.cells)
	_check(ore_before - ore_after == 12, "GIFT_PICKAXE deducts full 12 gold from covered ore cells")

	# Advance to Year 2 -> pickaxe expires (back to 3/6/9)!
	_advance_to_next_year(s_pick)
	v = s_pick.view()
	s_pick.dispatch({"op": "pick_blueprints", "ids": [v.annual_offers[0], v.annual_offers[1]], "revision": v.revision})
	v = s_pick.view()
	s_pick.dispatch({"op": "debug_clear_recovery", "revision": v.revision})
	v = s_pick.view()
	_check(int(v.forecast.pickaxe_bonus) == 0, "GIFT_PICKAXE expires in Y2M1")
	if Mining.covered_remaining(v.ore, mine_b.cells) >= 9:
		_check(int(v.forecast.mine_reports[mine_b.id].income) == 9, "Y2 labor 3 yields 9 gold after pickaxe expires")


func _test_extra_bp() -> void:
	var s := Session.new(rules, _find_seed_offering("GIFT_EXTRA_BP"))
	var units_before: int = s.view().units.size()
	_pick_gift_and_bps(s, "GIFT_EXTRA_BP")
	var v := s.view()
	_check(v.units.size() == units_before, "GIFT_EXTRA_BP does NOT grant monsters directly")
	var small_owned: Array = []
	for bp in v.owned_blueprints:
		if str(bp.pool) == "SMALL":
			small_owned.append(bp)
	_check(small_owned.size() == 1 and str(small_owned[0].status) == "available",
		"GIFT_EXTRA_BP grants 1 available SMALL blueprint")
	_check(str(v.relic_flags.get("extra_bp_id", "")) == str(small_owned[0].bp_id),
		"extra_bp_id recorded in relic_flags")


func _test_compass() -> void:
	var s := Session.new(rules, _find_seed_offering("GIFT_COMPASS"))
	_pick_gift_and_bps(s, "GIFT_COMPASS")
	var v := s.view()
	var scouted: Array = []
	for site in v.sites:
		if bool(site.get("scouted", false)):
			scouted.append(site)
	_check(scouted.size() == 3, "GIFT_COMPASS scouts exactly 3 sites")
	var sorted_all: Array = v.sites.duplicate()
	sorted_all.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var wa := int(a.get("work_cost", 9999))
		var wb := int(b.get("work_cost", 9999))
		return wa < wb if wa != wb else str(a.id) < str(b.id)
	)
	var expected_ids := [str(sorted_all[0].id), str(sorted_all[1].id), str(sorted_all[2].id)]
	for sid in expected_ids:
		var st := Events.find_site(v, sid)
		_check(bool(st.scouted) and not bool(st.revealed) and not bool(st.connected),
			"compass site %s is scouted only (not revealed, not connected)" % sid)
		_check(not s.can_interact_site(sid).ok,
			"compass-scouted site %s cannot be interacted with before digging road" % sid)


func _test_voucher() -> void:
	var s := Session.new(rules, _find_seed_offering("GIFT_VOUCHER"))
	_pick_gift_and_bps(s, "GIFT_VOUCHER")
	var v := s.view()
	# Give extra gold and a SMALL blueprint so we can verify voucher ignores MINE & SMALL!
	s.dispatch({"op": "debug_gold", "amount": 200, "revision": v.revision})
	v = s.view()
	var small_pool := Blueprints.small_pool_ids(rules)
	small_pool.sort()
	s.dispatch({"op": "debug_blueprint", "blueprint_id": str(small_pool[0]), "revision": v.revision})

	# 1. MINE does NOT consume voucher
	var mine_cmd := _find_mine_place(s)
	_check(s.dispatch(mine_cmd).ok, "build mine with voucher held")
	v = s.view()
	_check(not bool(v.relic_flags.get("voucher_used", false)) and v.orders.size() == 1,
		"MINE goes into orders and does NOT consume GIFT_VOUCHER")

	# 2. SMALL blueprint does NOT consume voucher
	var small_uid := -1
	var annual_uids: Array = []
	for bp in v.owned_blueprints:
		if str(bp.pool) == "SMALL":
			small_uid = int(bp.uid)
		else:
			annual_uids.append(int(bp.uid))
	var small_cmd := _find_bp_place(s, small_uid)
	_check(not small_cmd.is_empty() and s.dispatch(small_cmd).ok, "build small blueprint with voucher held")
	v = s.view()
	_check(not bool(v.relic_flags.get("voucher_used", false)) and v.orders.size() == 2,
		"SMALL blueprint goes into orders and does NOT consume GIFT_VOUCHER")

	# 3. First Y1 annual monster blueprint pays normal cost & completes INSTANTLY, monsters give labor NEXT month!
	var gold_before := int(v.gold)
	var units_before: int = v.units.size()
	var labor_before := int(v.labor)
	var bp0_def := Blueprints.find_owned(v, annual_uids[0])
	var bp0_cmd := _find_bp_place(s, annual_uids[0])
	_check(not bp0_cmd.is_empty() and s.dispatch(bp0_cmd).ok, "build first Y1 annual blueprint with voucher")
	v = s.view()
	_check(bool(v.relic_flags.get("voucher_used", false)) and bool(v.get("last_voucher_used", false)),
		"GIFT_VOUCHER consumed on first Y1 annual blueprint")
	_check(v.gold == gold_before - int(bp0_def.cost), "voucher still pays full build gold cost")
	_check(v.orders.size() == 2, "voucher-built annual blueprint does NOT enter orders queue")
	_check(v.units.size() > units_before, "voucher-built annual blueprint grants units immediately")
	_check(v.labor == labor_before, "voucher-granted units do NOT provide labor in current month (M1)")

	# 4. Second Y1 annual blueprint does NOT trigger voucher (single-use)
	var bp1_cmd := _find_bp_place(s, annual_uids[1])
	_check(not bp1_cmd.is_empty() and s.dispatch(bp1_cmd).ok, "build second Y1 annual blueprint")
	v = s.view()
	_check(not bool(v.get("last_voucher_used", false)) and v.orders.size() == 3,
		"second annual blueprint enters normal orders queue (voucher only works once)")

	# 5. Next month (M2): voucher-granted units NOW provide labor!
	s.dispatch({"op": "end", "revision": v.revision})
	v = s.view()
	var added_labor := 0
	for g in bp0_def.grants:
		added_labor += int(rules.monsters[g.type].labor) * int(g.count)
	_check(v.month == 2 and v.labor >= labor_before + added_labor,
		"voucher-granted units start providing labor in next month (M2)")

	# 6. Unused voucher expires in Year 2!
	var s2 := Session.new(rules, _find_seed_offering("GIFT_VOUCHER"))
	_pick_gift_and_bps(s2, "GIFT_VOUCHER")
	_advance_to_next_year(s2)
	var v2 := s2.view()
	s2.dispatch({"op": "pick_blueprints", "ids": [v2.annual_offers[0], v2.annual_offers[1]], "revision": v2.revision})
	v2 = s2.view()
	s2.dispatch({"op": "debug_gold", "amount": 200, "revision": v2.revision})
	v2 = s2.view()
	var y2_uid := int(v2.owned_blueprints[0].uid)
	var y2_cmd := _find_bp_place(s2, y2_uid)
	_check(not y2_cmd.is_empty() and s2.dispatch(y2_cmd).ok, "build annual blueprint in Y2 with unused voucher")
	v2 = s2.view()
	_check(not bool(v2.relic_flags.get("voucher_used", false)) and v2.orders.size() == 1,
		"unused GIFT_VOUCHER expires in Y2 and does NOT instant-build")


func _test_sanatorium_branches() -> void:
	# Branch A: Year-End Defense first battle -> waives Y2M1-2 recovery!
	var s_def := Session.new(rules, _find_seed_offering("GIFT_SANATORIUM"))
	_pick_gift_and_bps(s_def, "GIFT_SANATORIUM")
	_advance_to_next_year(s_def)
	var v := s_def.view()
	_check(bool(v.relic_flags.get("sanatorium_used", false)),
		"GIFT_SANATORIUM consumed automatically on Y1 year-end defense")
	s_def.dispatch({"op": "pick_blueprints", "ids": [v.annual_offers[0], v.annual_offers[1]], "revision": v.revision})
	v = s_def.view()
	_check(v.labor > 0, "defense veterans work immediately in Y2M1 after GIFT_SANATORIUM")

	# Branch B: Camp battle first -> waives recovery (still work this month), STILL blocks same-month double-fight!
	var s_camp := Session.new(rules, _find_seed_offering("GIFT_SANATORIUM"))
	_pick_gift_and_bps(s_camp, "GIFT_SANATORIUM")
	v = s_camp.view()
	s_camp.dispatch({"op": "debug_units", "type": "TROLL", "count": 2, "revision": v.revision})
	v = s_camp.view()
	s_camp.dispatch({"op": "debug_units", "type": "ORC", "count": 2, "revision": v.revision})
	v = s_camp.view()
	s_camp.dispatch({"op": "debug_relic", "relic_id": "SHOP_FIREBALL_TRAP", "revision": v.revision})
	v = s_camp.view()
	s_camp.dispatch({"op": "debug_relic", "relic_id": "RUIN_ASH_BATTERY", "revision": v.revision})
	v = s_camp.view()
	s_camp.dispatch({"op": "debug_relic", "relic_id": "SHOP_WHETSTONE", "revision": v.revision})
	# Connect 2 near camps cleanly by digging path in state for deterministic test
	var camps: Array = []
	for site in s_camp._state.sites:
		if str(site.kind) == "CAMP" and int(site.payload.tier) == 1:
			camps.append(site)
			var target_edge: Vector2i = site.cells[0] + Vector2i.LEFT
			var cur := Vector2i(22, 23)
			while cur.x != target_edge.x:
				cur.x += 1 if target_edge.x > cur.x else -1
				s_camp._state.dug[cur] = true
			while cur.y != target_edge.y:
				cur.y += 1 if target_edge.y > cur.y else -1
				s_camp._state.dug[cur] = true
	s_camp._refresh_sites()
	v = s_camp.view()
	var squad_ids: Array = []
	for u in v.units:
		if u.type == "TROLL":
			squad_ids.append(int(u.id))
	for u in v.units:
		if u.type == "ORC":
			squad_ids.append(int(u.id))
	_check(s_camp.dispatch({"op": "formation", "squads": [squad_ids], "revision": v.revision}).ok,
		"form 2-troll 2-orc camp squad")
	var c0_id := str(camps[0].id)
	var pred0 := s_camp.predict_camp(c0_id)
	_check(pred0.won, "3 trolls predicted to win tier-1 camp")
	var labor_before := int(s_camp.view().labor)
	v = s_camp.view()
	_check(s_camp.dispatch({"op": "camp_fight", "site_id": c0_id, "oracle_key": pred0.key, "revision": v.revision}).ok,
		"camp_fight #1 succeeds with GIFT_SANATORIUM")
	v = s_camp.view()
	_check(bool(v.relic_flags.get("sanatorium_used", false)) and bool(v.last_recovery.waived),
		"GIFT_SANATORIUM consumed on camp_fight #1")
	_check(v.labor == labor_before, "trolls keep full labor in same month after sanatorium")
	# Attempt 2nd camp fight in SAME month with same trolls -> MUST be blocked!
	if camps.size() >= 2:
		var c1_id := str(camps[1].id)
		var pred1 := s_camp.predict_camp(c1_id)
		_check(not pred1.won, "same-month second camp battle blocked for trolls even after sanatorium")
		v = s_camp.view()
		_check(not s_camp.dispatch({"op": "camp_fight", "site_id": c1_id, "oracle_key": pred1.key, "revision": v.revision}).ok,
			"server rejects same-month second camp_fight after sanatorium")


func _test_cheats_log_and_replay() -> void:
	var s := Session.new(rules, 17)
	_pick_gift_and_bps(s, str(s.view().gift_offers[0]))
	var v := s.view()
	_check(s.dispatch({"op": "debug_relic", "relic_id": "SHOP_TACTICS", "revision": v.revision}).ok,
		"debug_relic grants SHOP_TACTICS")
	_check(not s.dispatch({"op": "debug_relic", "relic_id": "SHOP_TACTICS", "revision": s.view().revision}).ok,
		"debug_relic rejects duplicate relic")
	v = s.view()
	_check(s.dispatch({"op": "debug_reveal_all", "revision": v.revision}).ok, "debug_reveal_all succeeds")
	v = s.view()
	var all_scouted := true
	for site in v.sites:
		if not bool(site.get("resolved", false)) and not bool(site.get("scouted", false)):
			all_scouted = false
	_check(all_scouted, "debug_reveal_all scouts all unresolved sites")
	var log := s.playtest_log()
	_check(not str(log.get("gift_picked", "")).is_empty() and log.get("relics", []).has("SHOP_TACTICS"),
		"playtest_log tracks gift_picked and relics")

	# Smoke test Replay (ui/battle.gd) with heavy relic combination (Mirror + Fireball + Banish + Ash + Haste + Ethereal + Flesh + Miasma + Drum)
	var mock_state := {
		"year": 2, "month": 5, "seed": 1,
		"units": [
			{"id": 1, "type": "TROLL"},
			{"id": 2, "type": "ORC"},
			{"id": 3, "type": "SLIME"},
			{"id": 4, "type": "SKELETON"},
		],
		"squads": [[1, 2, 3, 4]],
		"relics": ["SHOP_DUST_TRAP", "CAMP_WAR_CRY", "RUIN_TWIN_MIRROR", "SHOP_FIREBALL_TRAP", "RUIN_BANISH_SEAL", "RUIN_ASH_BATTERY", "SHOP_HASTE_CHARM", "RUIN_DEATH_DRUM", "CAMP_FLESH_SURGE", "CAMP_MIASMA"],
	}
	var ethereal_camp := str(rules.camps.keys()[0])
	for cid in rules.camps:
		if str(rules.camps[cid].get("relic", "")) == "CAMP_ETHEREAL":
			ethereal_camp = str(cid)
			break
	var outcome := Combat.simulate_battle(mock_state, rules, {"mode": "camp", "camp_id": ethereal_camp})
	_check(outcome.ok and outcome.encounters.size() == 1, "multi-relic combat simulation succeeded")
	var replay := Replay.new()
	root.add_child(replay)
	replay.setup(outcome, rules)
	_check(replay.log_entries.size() >= 6, "replay populated opening relic log entries at t=0 (incl. Dust Trap & War Cry)")
	# Step replay clock forward to completion
	for _tick in 250:
		if replay.ended:
			break
		replay._process(0.25)
	_check(replay.ended and replay.log_entries.size() > 7, "replay played full relic timeline to completion cleanly")
	_check(replay._damage() == int(outcome.encounters[0].damage), "replay _damage() matches exact simulated encounter.damage")
	replay.queue_free()
