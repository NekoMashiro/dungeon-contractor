extends SceneTree
## v0.0.3 session regression suite covering snapshot isolation, revision locks,
## mining & manual labor, blueprint build/cancel/demolish, queue ops, digging, formation, and cheats.

const Session = preload("res://app/session.gd")
const Mining = preload("res://domain/world/mining.gd")

const SEED := 19

var rules: Dictionary
var game: Session
var checks := 0
var failures := 0
var suites := 0


func _initialize() -> void:
	rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	_suite_snapshot_and_revision_locks()
	_suite_digging_and_site_barriers()
	_suite_mine_labor_and_eta()
	_suite_order_queue_and_blueprints()
	_suite_formation_defense_and_cheats()
	print("Session tests: %d/5 suites, %d checks, %d failures" % [suites, checks, failures])
	quit(0 if failures == 0 and suites == 5 else 1)


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func _fresh(seed_val: int = SEED, auto_pick := true) -> void:
	game = Session.new(rules, seed_val)
	if auto_pick:
		var offers: Array = game.view().gift_offers
		var chosen := str(offers[0])
		for g in ["GIFT_SANATORIUM", "GIFT_COMPASS", "GIFT_EXTRA_BP", "GIFT_VOUCHER"]:
			if offers.has(g):
				chosen = g
				break
		_submit({"op": "pick_gift", "id": chosen})
		_submit({"op": "pick_blueprints", "ids": ["BP_WORKSHOP", "BP_IRON_POST"]})


func _submit(cmd: Dictionary, valid := true) -> Dictionary:
	var before := game.view()
	cmd.revision = before.revision
	var prev := game.preview(cmd)
	_check(game.view() == before, "preview must not mutate state")
	var res := game.dispatch(cmd)
	_check(res == prev and res.ok == valid, "%s -> %s" % [str(cmd.op), res.reason])
	var after := game.view()
	if valid:
		_check(after.revision == before.revision + 1, "revision increments on valid command")
	else:
		_check(after == before, "invalid command must not mutate state")
	return res


func _find_mine(dep_id: String) -> Dictionary:
	var v := game.view()
	for bp in v.mine_shapes:
		for y in range(20, 28):
			for x in range(20, 28):
				for mirror in [false, true]:
					for rot in 4:
						var cmd := {"op": "build", "type": "MINE", "shape": bp,
							"anchor": Vector2i(x, y), "rotation": rot, "mirror": mirror,
							"revision": v.revision}
						var prev := game.preview(cmd)
						if prev.ok and str(prev.get("deposit_id", "")) == dep_id:
							return cmd
	return {}


func _find_bp(uid: int) -> Dictionary:
	var v := game.view()
	for y in range(20, 28):
		for x in range(20, 28):
			for rot in 4:
				var cmd := {"op": "build", "type": "BLUEPRINT", "blueprint_uid": uid,
					"anchor": Vector2i(x, y), "rotation": rot, "mirror": false,
					"revision": v.revision}
				if game.preview(cmd).ok:
					return cmd
	return {}


func _suite_snapshot_and_revision_locks() -> void:
	_fresh(SEED, false)
	var snap := game.view()
	_check(snap.phase == "pick_gift" and snap.gold == 50 and snap.labor == 4, "v0.0.3 opening snapshot")
	snap.orders.append({"fake": true})
	snap.ore.clear()
	_check(game.view().orders.is_empty() and game.view().ore.size() == 19, "view snapshot is deeply isolated")

	# Stale revision rejected.
	var stale := game.dispatch({"op": "pick_gift", "id": str(snap.gift_offers[0]), "revision": 999})
	_check(not stale.ok, "stale revision rejected")

	_submit({"op": "pick_gift", "id": str(snap.gift_offers[0])})
	_submit({"op": "pick_blueprints", "ids": ["BP_WORKSHOP", "BP_IRON_POST"]})
	_submit({"op": "recruit", "type": "GOBLIN", "count": 1}, false)
	_submit({"op": "move", "id": 1, "type": "CORE", "shape": "SQUARE", "anchor": Vector2i(20, 20), "rotation": 0, "mirror": false}, false)
	suites += 1


func _suite_digging_and_site_barriers() -> void:
	_fresh()
	var v := game.view()
	# Adjacent soil outside 8x8 start area is diggable (buffer rings 1..3 are 100% soil!).
	var edge := Vector2i(19, 23)
	_submit({"op": "dig", "a": edge, "b": Vector2i(18, 23)})
	v = game.view()
	_check(v.orders.size() == 2 and v.orders[0].cells[0] == edge, "BFS dig queues adjacent cell before deeper cell")
	# Disconnected cell far from roads rejected.
	_submit({"op": "dig", "a": Vector2i(5, 5), "b": Vector2i(5, 5)}, false)
	# Direct dig on unresolved 2x2 site rejected.
	var site_cell: Vector2i = v.sites[0].cells[0]
	_submit({"op": "dig", "a": site_cell, "b": site_cell}, false)
	# End month -> both 1-work soil cells complete and expand dug!
	_submit({"op": "end"})
	v = game.view()
	_check(v.dug.has(edge) and v.dug.has(Vector2i(18, 23)), "dig completion adds cells to dug")
	suites += 1


func _suite_mine_labor_and_eta() -> void:
	_fresh()
	var m1 := _find_mine("START_1")
	_check(not m1.is_empty(), "found START_1 placement")
	_submit(m1)
	var v := game.view()
	var m1_id: int = v.orders[0].id
	_check(v.eta.get(m1_id, 0) == 1, "4-work mine with 4 goblins has ETA=1")
	_submit({"op": "end"})
	v = game.view()
	_check(v.buildings.size() == 2 and v.buildings[1].labor_target == 0, "completed mine defaults to labor_target=0")
	var bid: int = v.buildings[1].id
	_submit({"op": "set_labor", "id": bid, "labor": -1}, false)
	_submit({"op": "set_labor", "id": bid, "labor": 4}, false)
	_submit({"op": "set_labor", "id": bid, "labor": 2})
	v = game.view()
	_check(v.forecast.income == 6 and v.forecast.available == 2, "set_labor=2 yields 6g and leaves 2 eng labor")
	var ore_before := Mining.covered_remaining(v.ore, v.buildings[1].cells)
	_submit({"op": "end"})
	v = game.view()
	_check(v.gold == 56 and ore_before - Mining.covered_remaining(v.ore, v.buildings[1].cells) == 6,
		"month settlement adds 6g and deducts 6 ore")
	suites += 1


func _suite_order_queue_and_blueprints() -> void:
	_fresh()
	var v := game.view()
	var bp_uid: int = v.owned_blueprints[1].uid # BP_IRON_POST (36g, 4w)
	var bp_cmd := _find_bp(bp_uid)
	_check(not bp_cmd.is_empty(), "found blueprint placement")
	_submit(bp_cmd)
	_submit({"op": "dig", "a": Vector2i(19, 24), "b": Vector2i(19, 24)})
	v = game.view()
	var dig_id: int = v.orders[1].id
	var bp_oid: int = v.orders[0].id
	_submit({"op": "prioritize", "id": dig_id})
	_check(game.view().orders[0].id == dig_id, "prioritize moves order to front")
	_submit({"op": "reorder", "id": dig_id, "delta": 1})
	_check(game.view().orders[0].id == bp_oid, "reorder swaps adjacent orders")
	_submit({"op": "cancel", "id": bp_oid})
	v = game.view()
	_check(v.gold == 50 and v.owned_blueprints[1].status == "available", "cancel blueprint refunds gold and availability")
	suites += 1


func _suite_formation_defense_and_cheats() -> void:
	_fresh()
	_submit({"op": "debug_gold", "amount": 500})
	_submit({"op": "debug_units", "type": "ORC", "count": 4})
	_submit({"op": "debug_date", "year": 1, "month": 12})
	_check(game.view().debug_used and game.view().gold == 550 and game.view().units.size() == 8, "debug commands work")
	_submit({"op": "end"})
	var v := game.view()
	_check(v.phase == "prepare", "Dec settlement enters prepare")
	# 4 Orcs (8 pop) + 4 Goblins (4 pop) = 12 pop (exact limit).
	_submit({"op": "formation", "squads": [[5, 6, 7, 8, 1, 2, 3, 4]]})
	var pred := game.predict()
	_check(pred.status == "ready" and pred.won, "12-pop squad predicts Y1 win")
	_submit({"op": "fight"})
	v = game.view()
	_check(v.phase == "report" and v.result.won and v.ending == "continue", "fight resolves Y1 victory")
	_submit({"op": "next_year"})
	v = game.view()
	_check(v.year == 2 and v.month == 1 and v.phase == "pick_blueprints", "next_year opens Y2 blueprint pick")
	suites += 1
