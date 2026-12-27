extends SceneTree
## Phase 3 tests: annual monster blueprints (4-pick-2), small blueprint inventory,
## build/cancel/complete/demolish semantics, 12th-month defense eligibility, and Y1->Y2->Y3 deck isolation.

const GameSession = preload("res://app/session.gd")
const Blueprints = preload("res://domain/world/blueprints.gd")
const Placement = preload("res://domain/world/placement.gd")
const Oracle = preload("res://domain/combat/oracle.gd")

var checks := 0
var failures := 0
var rules: Dictionary


func _initialize() -> void:
	rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	_test_y1_offer_and_pick_validation()
	_test_y2_y3_deck_disjoint_and_deterministic()
	_test_blueprint_build_cancel_complete_demolish()
	_test_small_blueprint_multi_copies()
	_test_december_completion_joins_annual_defense_and_next_year_offer()
	print("Phase 3 blueprints checks: %d, failures: %d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func _find_bp_cmd(v: Dictionary, uid: int) -> Dictionary:
	var bounds := Rect2i(0, 0, int(rules.globals.MAP_W), int(rules.globals.MAP_H))
	for y in range(20, 28):
		for x in range(20, 28):
			for rot in 4:
				var cmd := {
					"op": "build", "type": "BLUEPRINT", "blueprint_uid": uid,
					"anchor": Vector2i(x, y), "rotation": rot, "mirror": false,
					"revision": v.revision,
				}
				if Placement.preview_place(v, rules, bounds, cmd, -1).ok:
					return cmd
	return {}


func _pick_neutral_gift(s: GameSession) -> void:
	var v := s.view()
	if v.phase != "pick_gift":
		return
	var pick := str(v.gift_offers[0])
	for g in ["GIFT_SANATORIUM", "GIFT_PICKAXE", "GIFT_COMPASS", "GIFT_TEMP_LABOR"]:
		if v.gift_offers.has(g):
			pick = g
			break
	s.dispatch({"op": "pick_gift", "id": pick, "revision": v.revision})


func _test_y1_offer_and_pick_validation() -> void:
	var s := GameSession.new(rules, 17)
	_pick_neutral_gift(s)
	var v := s.view()
	_check(v.phase == "pick_blueprints", "after gift pick enters pick_blueprints phase")
	_check(v.annual_offers.size() == 4, "Y1 offers exactly 4 blueprints")
	for expected in ["BP_WORKSHOP", "BP_BONE_PILE", "BP_IRON_POST", "BP_OOZE_BONES"]:
		_check(v.annual_offers.has(expected), "Y1 fixed pool contains %s" % expected)

	# Management commands blocked before picking.
	_check(not s.dispatch({"op": "end", "revision": v.revision}).ok,
		"cannot end month before picking annual blueprints")
	# Invalid picks rejected.
	_check(not s.dispatch({"op": "pick_blueprints", "ids": ["BP_WORKSHOP"], "revision": v.revision}).ok,
		"pick 1 blueprint rejected")
	_check(not s.dispatch({"op": "pick_blueprints", "ids": ["BP_WORKSHOP", "BP_WORKSHOP"], "revision": v.revision}).ok,
		"duplicate blueprint pick rejected")
	_check(not s.dispatch({"op": "pick_blueprints", "ids": ["BP_WORKSHOP", "BP_CAULDRON"], "revision": v.revision}).ok,
		"picking non-offered Y2_3 blueprint in Y1 rejected")

	# Valid 2-blueprint pick enters manage phase and adds to owned_blueprints.
	var ok := s.dispatch({"op": "pick_blueprints", "ids": ["BP_WORKSHOP", "BP_IRON_POST"], "revision": v.revision})
	_check(ok.ok, "valid 2-blueprint pick succeeds")
	v = s.view()
	_check(v.phase == "manage" and v.annual_offers.is_empty() and v.owned_blueprints.size() == 2,
		"after pick: phase=manage, offers cleared, 2 owned blueprints")
	_check(v.owned_blueprints[0].status == "available" and v.owned_blueprints[1].status == "available",
		"picked blueprints start available")


func _test_y2_y3_deck_disjoint_and_deterministic() -> void:
	var s1 := GameSession.new(rules, 99)
	var s2 := GameSession.new(rules, 99)
	var v1 := s1.view()
	var v2 := s2.view()
	_check(v1.annual_decks == v2.annual_decks, "Y2/Y3 blueprint split is deterministic per seed")

	var y2: Array = v1.annual_decks["2"]
	var y3: Array = v1.annual_decks["3"]
	_check(y2.size() == 4 and y3.size() == 4, "Y2 and Y3 each get 4 blueprints")
	var union_set := {}
	var overlap := false
	for id in y2:
		union_set[id] = true
	for id in y3:
		if union_set.has(id):
			overlap = true
		union_set[id] = true
	_check(not overlap and union_set.size() == 8,
		"Y2 and Y3 decks partition all 8 Y2_3 blueprints with zero overlap (unpicked Y2 never reappear in Y3)")


func _test_blueprint_build_cancel_complete_demolish() -> void:
	var s := GameSession.new(rules, 23)
	_pick_neutral_gift(s)
	var v := s.view()
	_check(s.dispatch({"op": "pick_blueprints", "ids": ["BP_WORKSHOP", "BP_BONE_PILE"], "revision": v.revision}).ok,
		"pick Workshop (2x3, 40g, 6w -> 4 Goblins) + Bone Pile (2x2, 39g, 4w -> 3 Skeletons)")
	v = s.view()
	var ws_uid: int = v.owned_blueprints[0].uid

	# Build Workshop (40g -> gold 50->10, status queued).
	var cmd := _find_bp_cmd(v, ws_uid)
	_check(not cmd.is_empty(), "2x3 Workshop finds legal placement in 8x8 start area")
	_check(s.dispatch(cmd).ok, "Workshop build order placed")
	v = s.view()
	_check(v.gold == 10 and v.owned_blueprints[0].status == "queued",
		"Workshop build deducts 40g (50->10) and marks blueprint queued")

	# Cannot build the same uid a second time while queued.
	var dup_cmd := _find_bp_cmd(v, ws_uid)
	_check(dup_cmd.is_empty(), "cannot place a queued blueprint uid again")

	# Cancel order -> full 40g refund + blueprint restored to available!
	var order_id: int = v.orders[0].id
	_check(s.dispatch({"op": "cancel", "id": order_id, "revision": v.revision}).ok, "cancel Workshop order")
	v = s.view()
	_check(v.gold == 50 and v.owned_blueprints[0].status == "available",
		"cancel refunds 40g (10->50) and restores blueprint to available")

	# Re-place Workshop and advance 2 months (4 labor/month -> month 1: 4/6, month 2: 6/6 done!).
	cmd = _find_bp_cmd(v, ws_uid)
	_check(s.dispatch(cmd).ok, "re-place Workshop after cancel")
	v = s.view()
	_check(s.dispatch({"op": "end", "revision": v.revision}).ok, "end month 1 (Workshop 4/6)")
	v = s.view()
	_check(v.units.size() == 4 and v.orders.size() == 1 and v.orders[0].progress == 4,
		"month 2: still 4 goblins, Workshop at 4/6")
	_check(s.dispatch({"op": "end", "revision": v.revision}).ok, "end month 2 (Workshop completes 6/6)")
	v = s.view()
	_check(v.units.size() == 8 and v.roster.GOBLIN == 8 and v.labor == 8 and v.owned_blueprints[0].status == "built",
		"month 3: Workshop granted 4 goblins (total 8, labor=8 next month) and status=built")
	_check(v.last.labor == 4, "newly granted monsters did NOT retroactively add labor to completion month")

	# Put both starter goblins (1,2) and Workshop goblins (5,6) into a squad before demolishing Workshop.
	_check(s.dispatch({"op": "formation", "squads": [[1, 2, 5, 6]], "revision": v.revision}).ok,
		"assign starter + Workshop goblins to squad")
	v = s.view()
	var ws_bid: int = v.buildings[1].id
	_check(v.buildings[1].unit_ids == [5, 6, 7, 8], "built Workshop records exact granted unit_ids [5,6,7,8]")

	# Demolish built Workshop -> 0 refund, removes its 4 goblins (back to 4), strips them from squads,
	# reduces labor immediately, and blueprint stays built (NOT refunded).
	_check(s.dispatch({"op": "demolish", "id": ws_bid, "revision": v.revision}).ok, "demolish Workshop")
	v = s.view()
	_check(v.gold == 10 and v.units.size() == 4 and v.roster.GOBLIN == 4 and v.labor == 4 and v.owned_blueprints[0].status == "built",
		"demolish built blueprint: 0 refund, removes its 4 goblins, labor drops to 4, blueprint NOT refunded")
	_check(v.squads == [[1, 2]], "demolish strips removed barracks units from squads while keeping starter units")

	# Subsequent units get strictly monotonic IDs (> 8) and validate cleanly in formation!
	_check(s.dispatch({"op": "debug_units", "type": "ORC", "count": 1, "revision": v.revision}).ok,
		"add new unit after barracks demolition")
	v = s.view()
	var new_id := int(v.units.back().id)
	_check(new_id == 9, "new unit gets monotonic non-colliding id=9 after removing [5..8]")
	_check(s.dispatch({"op": "formation", "squads": [[1, 2, new_id]], "revision": v.revision}).ok,
		"formation validates cleanly with sparse unit IDs [1, 2, 9]")
	_check(not s.dispatch({"op": "formation", "squads": [[1, 5]], "revision": v.revision}).ok,
		"formation rejects removed unit id=5")


func _test_small_blueprint_multi_copies() -> void:
	var st := {"owned_blueprints": [], "next_bp_uid": 1}
	var a := Blueprints.grant_blueprint(st, rules, "SM_GOBLIN")
	var b := Blueprints.grant_blueprint(st, rules, "SM_GOBLIN")
	_check(a.uid != b.uid and a.shape == "RECT_1X2" and a.work == 4 and a.cost == 20,
		"can own two distinct copies of same small blueprint (1x2, 4 work, 20g)")
	var sum := Blueprints.summary(rules.blueprints.BP_IRON_POST, rules)
	_check(sum.labor == 2 and sum.population == 3 and sum.dims == "2×2",
		"Blueprints.summary computes exact labor/pop/dims for mixed blueprint BP_IRON_POST")


func _test_december_completion_joins_annual_defense_and_next_year_offer() -> void:
	var s := GameSession.new(rules, 31)
	_pick_neutral_gift(s)
	var v := s.view()
	_check(s.dispatch({"op": "pick_blueprints", "ids": ["BP_WORKSHOP", "BP_BONE_PILE"], "revision": v.revision}).ok,
		"pick Y1 blueprints for Dec completion test")
	v = s.view()
	# Jump to Y1 M12 with enough gold; queue Bone Pile (4 work -> completes on Dec settlement with 4 goblins!).
	_check(s.dispatch({"op": "debug_date", "year": 1, "month": 12, "revision": v.revision}).ok, "jump to Y1 M12")
	v = s.view()
	var bone_uid: int = v.owned_blueprints[1].uid
	var cmd := _find_bp_cmd(v, bone_uid)
	_check(not cmd.is_empty() and s.dispatch(cmd).ok, "place Bone Pile in Dec (4 work)")
	v = s.view()
	_check(s.dispatch({"op": "end", "revision": v.revision}).ok, "settle Dec -> enters prepare phase")
	v = s.view()
	_check(v.phase == "prepare" and v.units.size() == 7 and v.roster.get("SKELETON", 0) == 3,
		"Dec completion grants 3 skeletons immediately eligible for Year 1 defense")

	# Add enough units to guarantee Y1 win, fight, then advance to Year 2 -> must auto-open Year 2 pick_blueprints!
	_check(s.dispatch({"op": "debug_units", "type": "ORC", "count": 2, "revision": v.revision}).ok, "add 2 orcs for win")
	v = s.view()
	# Build a legal <=12 pop squad including the newly completed skeletons (ids 5,6,7) + 2 orcs (8,9) + 4 goblins (1..4) = 11 pop!
	var squad := [8, 9, 5, 6, 7, 1, 2, 3, 4]
	_check(s.dispatch({"op": "formation", "squads": [squad], "revision": v.revision}).ok, "set formation using Dec-completed skeletons")
	v = s.view()
	var pred := Oracle.predict(v, rules)
	_check(pred.status == "ready" and pred.won, "oracle predicts Y1 victory with Dec-completed skeletons")
	_check(s.dispatch({"op": "fight", "revision": v.revision}).ok, "fight Y1 invasion")
	v = s.view()
	_check(v.phase == "report" and v.ending == "continue", "Y1 won -> ending=continue")
	_check(s.dispatch({"op": "next_year", "revision": v.revision}).ok, "advance to Year 2")
	v = s.view()
	_check(v.year == 2 and v.month == 1 and v.phase == "pick_blueprints" and v.annual_offers == v.annual_decks["2"],
		"Year 2 Jan automatically opens Year 2 pick_blueprints with 4 Y2_3 offers")
