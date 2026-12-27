extends SceneTree
## Phase 4a + 4b tests: event site assignment quotas & determinism, diagonal vs 4-neighbor reveal,
## core-road connectivity, scouted-vs-connected interaction gating, resolve_site clearance,
## and shop trading (relics 80g, small blueprints 40g, single purchase, SHOP_TACTICS +1 cap).

const Session = preload("res://app/session.gd")
const Events = preload("res://domain/world/events.gd")
const Layout = preload("res://domain/world/layout.gd")
const Placement = preload("res://domain/world/placement.gd")
const Army = preload("res://domain/army/army.gd")

const DIRS := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]

var rules: Dictionary
var checks := 0
var failures := 0


func _initialize() -> void:
	rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	_test_assignment_quotas_and_determinism()
	_test_diagonal_vs_four_neighbor_and_core_connectivity()
	_test_live_session_dig_reveals_site_and_blocks_diagonal()
	_test_access_gate_scouted_vs_connected_and_resolve()
	_test_shop_buy_rules_and_session_flow()
	_test_shop_tactics_raises_deploy_cap()
	print("Phase 4a+4b events checks: %d, failures: %d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(msg)


func _test_assignment_quotas_and_determinism() -> void:
	# Determinism: same seed yields identical event sites and payloads.
	var s1 := Session.new(rules, 19)
	var s2 := Session.new(rules, 19)
	_check(s1.view().sites == s2.view().sites, "same seed produces byte-identical event site assignments")

	# Verify exact baseline §3 quotas across 30 seeds.
	var all_ok := true
	for seed_val in range(1, 31):
		var s := Session.new(rules, seed_val)
		var v := s.view()
		var sites: Array = v.sites
		if sites.size() != 11:
			all_ok = false
			_check(false, "seed %d: expected 11 sites, got %d" % [seed_val, sites.size()])
			continue

		var band_kind := {}
		var shop_relics := {}
		var ruin_ids := {}
		var camp_ids := {1: {}, 2: {}, 3: {}}
		var any_revealed := false
		var any_connected := false

		for site in sites:
			if bool(site.revealed):
				any_revealed = true
			if bool(site.connected):
				any_connected = true
			var bk := "%s:%s" % [str(site.band), str(site.kind)]
			band_kind[bk] = int(band_kind.get(bk, 0)) + 1
			var payload: Dictionary = site.payload
			match str(site.kind):
				"SHOP":
					var rlist: Array = payload.relics
					if rlist.size() != 2:
						all_ok = false
					for rid in rlist:
						if shop_relics.has(rid) or str(rules.relics[rid].pool) != "SHOP":
							all_ok = false
						shop_relics[rid] = true
					if str(rules.blueprints[payload.blueprint_id].pool) != "SMALL":
						all_ok = false
				"RUIN":
					var rid := str(payload.ruin_id)
					if ruin_ids.has(rid) or not rules.ruins.has(rid):
						all_ok = false
					ruin_ids[rid] = true
					if str(rules.blueprints[payload.blueprint_id].pool) != "SMALL":
						all_ok = false
				"CAMP":
					var cid := str(payload.camp_id)
					var tier := int(payload.tier)
					var expected_tier := 1 if site.band == "near" else (2 if site.band == "mid" else 3)
					if tier != expected_tier or camp_ids[tier].has(cid) or not rules.camps.has(cid):
						all_ok = false
					camp_ids[tier][cid] = true
				_:
					all_ok = false

		var expected_counts := {
			"near:RUIN": 1, "near:CAMP": 2,
			"mid:SHOP": 1, "mid:RUIN": 1, "mid:CAMP": 2,
			"far:SHOP": 1, "far:RUIN": 1, "far:CAMP": 2,
		}
		if band_kind != expected_counts:
			all_ok = false
			_check(false, "seed %d: band/kind mismatch %s" % [seed_val, str(band_kind)])
		if shop_relics.size() != 4 or ruin_ids.size() != 3 or camp_ids[1].size() != 2 or camp_ids[2].size() != 2 or camp_ids[3].size() != 2:
			all_ok = false
			_check(false, "seed %d: duplicate or invalid pool draws" % seed_val)
		if any_revealed or any_connected:
			all_ok = false
			_check(false, "seed %d: no site should be revealed or connected at start" % seed_val)

	_check(all_ok, "30 seeds match exact 11-site band quotas (2 shops, 3 ruins, 6 tiered camps) with disjoint draws and 0 initial reveals")


func _test_diagonal_vs_four_neighbor_and_core_connectivity() -> void:
	# Synthetic mini-map test isolating diagonal adjacency & disconnected pocket vs true core road.
	var site := {
		"id": "SITE_TEST", "kind": "SHOP", "name": "地城商店", "mark": "商",
		"anchor": Vector2i(10, 10),
		"cells": [Vector2i(10, 10), Vector2i(11, 10), Vector2i(10, 11), Vector2i(11, 11)],
		"revealed": false, "scouted": false, "connected": false, "resolved": false,
	}
	var st := {"sites": [site]}

	# 1) All 4 diagonal corners in roads -> MUST NOT connect or reveal!
	var diag_roads := {
		Vector2i(9, 9): true, Vector2i(12, 9): true,
		Vector2i(9, 12): true, Vector2i(12, 12): true,
	}
	var rev_diag := Events.refresh_connectivity_and_reveals(st, diag_roads)
	_check(rev_diag.is_empty() and not site.revealed and not site.connected,
		"diagonal-only road neighbors do NOT reveal or connect a 2x2 site")

	# 2) Dug pocket adjacent to site edge, NOT connected to core (not in roads) -> MUST NOT reveal!
	var empty_roads := {}
	var rev_unconn := Events.refresh_connectivity_and_reveals(st, empty_roads)
	_check(rev_unconn.is_empty() and not site.revealed and not site.connected,
		"disconnected pocket without core road does NOT reveal or connect a 2x2 site")

	# 3) Single 4-neighbor edge cell present in core roads -> immediately reveals and connects!
	var edge_roads := {Vector2i(9, 10): true}
	var rev_edge := Events.refresh_connectivity_and_reveals(st, edge_roads)
	_check(rev_edge == ["SITE_TEST"] and site.revealed and site.connected,
		"single 4-neighbor core road cell immediately reveals and connects the 2x2 site")

	# 4) Second refresh returns empty newly_revealed (no duplicate reveal trigger).
	var rev_again := Events.refresh_connectivity_and_reveals(st, edge_roads)
	_check(rev_again.is_empty() and site.revealed and site.connected,
		"subsequent refresh does not re-report already revealed site")

	# 5) If corridor is later blocked (cell removed from roads), revealed stays true but connected flips false!
	Events.refresh_connectivity_and_reveals(st, diag_roads)
	_check(site.revealed and not site.connected,
		"cutting road leaves site revealed (memory) but sets connected=false")


func _shortest_dig_path_to_site(v: Dictionary, target_site: Dictionary) -> Array:
	# Find shortest dig path from any dug non-core cell to a 4-neighbor edge of target_site.
	var w := int(rules.globals.MAP_W)
	var h := int(rules.globals.MAP_H)
	var site_block := {}
	for sa in v.sites:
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


func _test_live_session_dig_reveals_site_and_blocks_diagonal() -> void:
	var s := Session.new(rules, 7)
	var v := s.view()
	_check(s.dispatch({"op": "pick_blueprints", "ids": [v.annual_offers[0], v.annual_offers[1]], "revision": v.revision}).ok,
		"pick Y1 blueprints")
	# Add enough workers via debug_units so digging finishes fast.
	v = s.view()
	_check(s.dispatch({"op": "debug_units", "type": "GOBLIN", "count": 16, "revision": v.revision}).ok,
		"add diggers for reveal test")
	v = s.view()

	# Pick the nearest site.
	var target: Dictionary = v.sites[0]
	for sa in v.sites:
		if int(sa.work_cost) < int(target.work_cost):
			target = sa
	var target_id := str(target.id)
	_check(not target.revealed and not target.connected, "target near site starts unrevealed & disconnected")
	_check(not s.can_interact_site(target_id).ok, "cannot interact with unrevealed site")

	var path := _shortest_dig_path_to_site(v, target)
	_check(path.size() >= 2, "found valid dig path (%d cells) to nearest site %s" % [path.size(), target_id])

	# Dig all cells EXCEPT the final adjacent cell -> must STILL be unrevealed!
	for i in range(0, path.size() - 1):
		var c: Vector2i = path[i]
		v = s.view()
		_check(s.dispatch({"op": "dig", "a": c, "b": c, "revision": v.revision}).ok, "queue dig step %d" % i)
	# Settle until penultimate cell is dug.
	for _m in 4:
		v = s.view()
		if v.orders.is_empty():
			break
		_check(s.dispatch({"op": "end", "revision": v.revision}).ok, "end month digging toward site")

	v = s.view()
	var mid_site := Events.find_site(v, target_id)
	_check(not mid_site.revealed and not mid_site.connected,
		"stopping 1 tile short of site edge keeps site unrevealed & disconnected")
	_check(not s.can_interact_site(target_id).ok, "interaction still rejected 1 tile short")

	# Now dig the final 4-neighbor cell!
	var last_cell: Vector2i = path[path.size() - 1]
	_check(s.dispatch({"op": "dig", "a": last_cell, "b": last_cell, "revision": v.revision}).ok, "queue final touching dig")
	v = s.view()
	_check(s.dispatch({"op": "end", "revision": v.revision}).ok, "settle final touching dig")
	v = s.view()
	var final_site := Events.find_site(v, target_id)
	_check(final_site.revealed and final_site.connected,
		"completing final 4-neighbor dig immediately reveals & connects site %s" % target_id)
	_check(s.can_interact_site(target_id).ok, "interaction access granted once 4-neighbor core road connects")


func _test_access_gate_scouted_vs_connected_and_resolve() -> void:
	var st := {
		"dug": {Vector2i(5, 5): true, Vector2i(6, 5): true},
		"terrain": {
			Vector2i(7, 5): 0, Vector2i(8, 5): 0, Vector2i(7, 6): 0, Vector2i(8, 6): 0,
			Vector2i(5, 5): 1, Vector2i(6, 5): 1,
		},
		"buildings": [{"id": 1, "type": "CORE", "cells": [Vector2i(4, 4), Vector2i(5, 4), Vector2i(4, 5), Vector2i(5, 5)]}],
		"orders": [],
		"sites": [{
			"id": "SITE_SCOUT", "kind": "RUIN", "name": "和鸣大殿", "mark": "遗",
			"anchor": Vector2i(7, 5),
			"cells": [Vector2i(7, 5), Vector2i(8, 5), Vector2i(7, 6), Vector2i(8, 6)],
			"revealed": false, "scouted": true, "connected": false, "resolved": false,
		}],
	}

	# Scouted (Scout Compass) WITHOUT road connectivity -> intel visible, interaction MUST FAIL!
	_check(Events.is_intel_visible(st.sites[0]), "scouted site exposes intel")
	var gate_scouted := Events.validate_interaction_access(st, "SITE_SCOUT", {Vector2i(5, 5): true})
	_check(not gate_scouted.ok, "scouted-only site WITHOUT core road is rejected by interaction gate")

	# Connect via Vector2i(6, 5) -> interaction succeeds!
	var gate_conn := Events.validate_interaction_access(st, "SITE_SCOUT", {Vector2i(5, 5): true, Vector2i(6, 5): true})
	_check(gate_conn.ok, "connected site passes interaction gate")

	# Resolve site -> resolved=true, cells become dug floor, subsequent interaction rejected!
	_check(Events.resolve_site(st, "SITE_SCOUT"), "resolve_site marks site resolved")
	_check(st.sites[0].resolved and st.dug.has(Vector2i(7, 5)) and st.dug.has(Vector2i(8, 6)),
		"resolved site clears all 4 cells into dug floor")
	var gate_resolved := Events.validate_interaction_access(st, "SITE_SCOUT", {Vector2i(5, 5): true, Vector2i(6, 5): true})
	_check(not gate_resolved.ok, "resolved site rejects further interaction")

	# Also verify Placement allows building over resolved site cells!
	var bounds := Rect2i(0, 0, 20, 20)
	st.owned_blueprints = [{"uid": 1, "bp_id": "SM_GOBLIN", "shape": "RECT_1X2", "cost": 20, "status": "available"}]
	st.gold = 50
	var prev := Placement.preview_place(st, rules, bounds, {
		"op": "build", "type": "BLUEPRINT", "blueprint_uid": 1,
		"anchor": Vector2i(7, 5), "rotation": 0, "mirror": false,
	}, -1)
	_check(prev.ok, "resolved 2x2 site cells become valid buildable floor")


func _dig_to_site(s: Session, site_id: String) -> bool:
	var v := s.view()
	var target := Events.find_site(v, site_id)
	if target.is_empty():
		return false
	var path := _shortest_dig_path_to_site(v, target)
	if path.is_empty():
		return false
	for c: Vector2i in path:
		v = s.view()
		var r := s.dispatch({"op": "dig", "a": c, "b": c, "revision": v.revision})
		if not r.ok:
			return false
	for _m in 8:
		v = s.view()
		var cur := Events.find_site(v, site_id)
		if bool(cur.get("connected", false)):
			return true
		if v.orders.is_empty():
			break
		if not s.dispatch({"op": "end", "revision": v.revision}).ok:
			return false
	return bool(Events.find_site(s.view(), site_id).get("connected", false))


func _test_shop_buy_rules_and_session_flow() -> void:
	var s := Session.new(rules, 11)
	var v := s.view()
	_check(s.dispatch({"op": "pick_blueprints", "ids": [v.annual_offers[0], v.annual_offers[1]], "revision": v.revision}).ok,
		"shop test: pick Y1 blueprints")
	# Add plenty of goblin diggers so digging to both shops finishes in a couple months.
	v = s.view()
	_check(s.dispatch({"op": "debug_units", "type": "GOBLIN", "count": 20, "revision": v.revision}).ok,
		"shop test: add diggers")
	v = s.view()
	_check(s.dispatch({"op": "debug_units", "type": "GOBLIN", "count": 20, "revision": v.revision}).ok,
		"shop test: add diggers 2")

	v = s.view()
	var shops: Array = []
	var ruin_site := {}
	for sa in v.sites:
		if str(sa.kind) == "SHOP":
			shops.append(sa)
		elif str(sa.kind) == "RUIN" and ruin_site.is_empty():
			ruin_site = sa
	_check(shops.size() == 2, "shop test: found 2 shops on map")

	var shop0: Dictionary = shops[0]
	var shop0_id := str(shop0.id)
	var shop0_relic := str(shop0.payload.relics[0])
	var shop0_bp := str(shop0.payload.blueprint_id)

	# 1. Unconnected shop MUST reject shop_buy even if player has gold.
	var r_unconn := s.dispatch({
		"op": "shop_buy", "site_id": shop0_id, "item_kind": "blueprint", "item_id": shop0_bp, "revision": v.revision,
	})
	_check(not r_unconn.ok, "unconnected shop rejects shop_buy")

	# 2. Dig to shop 0 so it reveals & connects.
	_check(_dig_to_site(s, shop0_id), "dug core road to shop 0 (%s)" % shop0_id)

	# 3. Starting gold is 50 -> buying 80g relic fails with insufficient gold!
	v = s.view()
	_check(v.gold == 50, "player still has 50g before buying")
	var r_poor := s.dispatch({
		"op": "shop_buy", "site_id": shop0_id, "item_kind": "relic", "item_id": shop0_relic, "revision": v.revision,
	})
	_check(not r_poor.ok, "shop rejects 80g relic purchase with only 50g")

	# 4. Wrong item_id / wrong item_kind rejected.
	var r_bad_kind := s.dispatch({
		"op": "shop_buy", "site_id": shop0_id, "item_kind": "monster", "item_id": "GOBLIN", "revision": v.revision,
	})
	_check(not r_bad_kind.ok, "shop rejects invalid item_kind")
	var other_relic := str(shops[1].payload.relics[0])
	var r_wrong_relic := s.dispatch({
		"op": "shop_buy", "site_id": shop0_id, "item_kind": "relic", "item_id": other_relic, "revision": v.revision,
	})
	_check(not r_wrong_relic.ok, "shop rejects relic belonging to the other shop")

	# 5. Grant +50 gold (total 100g) and buy shop0's relic (80g -> 20g left).
	_check(s.dispatch({"op": "debug_gold", "amount": 50, "revision": v.revision}).ok, "add 50g")
	v = s.view()
	var r_buy_relic := s.dispatch({
		"op": "shop_buy", "site_id": shop0_id, "item_kind": "relic", "item_id": shop0_relic, "revision": v.revision,
	})
	_check(r_buy_relic.ok, "connected shop allows buying offered relic for 80g")
	v = s.view()
	_check(v.gold == 20, "buying relic deducts exact 80g (100 -> 20)")
	_check(v.relics.has(shop0_relic), "purchased relic is added to state.relics")
	var shop0_after := Events.find_site(v, shop0_id)
	_check(bool(shop0_after.resolved) and not bool(shop0_after.connected),
		"shop resolves and disconnects immediately after single purchase")
	for c: Vector2i in shop0_after.cells:
		_check(v.dug.has(c) and int(v.terrain[c]) == 1, "resolved shop cell %s becomes dug floor" % str(c))

	# 6. Cannot buy a second item from the resolved shop!
	var r_repeat := s.dispatch({
		"op": "shop_buy", "site_id": shop0_id, "item_kind": "blueprint", "item_id": shop0_bp, "revision": v.revision,
	})
	_check(not r_repeat.ok, "resolved shop rejects second purchase")

	# 7. Non-shop site (even if connected) rejects shop_buy.
	if not ruin_site.is_empty():
		var ruin_id := str(ruin_site.id)
		if _dig_to_site(s, ruin_id):
			v = s.view()
			var r_ruin := s.dispatch({
				"op": "shop_buy", "site_id": ruin_id, "item_kind": "blueprint", "item_id": shop0_bp, "revision": v.revision,
			})
			_check(not r_ruin.ok, "connected RUIN rejects shop_buy")

	# 8. Dig to shop 1, buy its small blueprint for 40g, then build it over shop0's cleared 2x2 floor!
	var shop1: Dictionary = shops[1]
	var shop1_id := str(shop1.id)
	var shop1_bp := str(shop1.payload.blueprint_id)
	_check(_dig_to_site(s, shop1_id), "dug core road to shop 1 (%s)" % shop1_id)
	v = s.view()
	_check(s.dispatch({"op": "debug_gold", "amount": 100, "revision": v.revision}).ok, "add 100g for blueprint + build")
	v = s.view()
	var gold_before_bp := int(v.gold)
	var bp_count_before: int = v.owned_blueprints.size()
	var r_buy_bp := s.dispatch({
		"op": "shop_buy", "site_id": shop1_id, "item_kind": "blueprint", "item_id": shop1_bp, "revision": v.revision,
	})
	_check(r_buy_bp.ok, "connected shop 1 allows buying small blueprint for 40g")
	v = s.view()
	_check(int(v.gold) == gold_before_bp - 40, "buying small blueprint deducts exact 40g (not build cost)")
	_check(v.owned_blueprints.size() == bp_count_before + 1, "bought small blueprint added to owned_blueprints")
	var new_bp: Dictionary = v.owned_blueprints[v.owned_blueprints.size() - 1]
	_check(str(new_bp.bp_id) == shop1_bp and str(new_bp.pool) == "SMALL" and str(new_bp.status) == "available",
		"bought small blueprint entry is SMALL and available")
	_check(bool(Events.find_site(v, shop1_id).resolved), "shop 1 resolves after blueprint purchase")

	# Build the bought small blueprint directly on shop 0's newly cleared 2x2 floor!
	var bp_build_cost := int(rules.blueprints[shop1_bp].cost)
	var gold_before_build := int(v.gold)
	var r_build := s.dispatch({
		"op": "build", "type": "BLUEPRINT", "blueprint_uid": int(new_bp.uid),
		"anchor": shop0_after.anchor, "rotation": 0, "mirror": false, "revision": v.revision,
	})
	_check(r_build.ok, "bought small blueprint can be placed on resolved shop 0's cleared 2x2 floor")
	v = s.view()
	_check(int(v.gold) == gold_before_build - bp_build_cost,
		"building bought small blueprint separately deducts its build cost (%d gold)" % bp_build_cost)


func _test_shop_tactics_raises_deploy_cap() -> void:
	# Find a seed whose shop offers SHOP_TACTICS, buy it, and verify 13-pop squad is accepted!
	var found_seed := -1
	var target_shop_id := ""
	for seed_val in range(1, 40):
		var probe := Session.new(rules, seed_val)
		for sa in probe.view().sites:
			if str(sa.kind) == "SHOP" and sa.payload.relics.has("SHOP_TACTICS"):
				found_seed = seed_val
				target_shop_id = str(sa.id)
				break
		if found_seed >= 0:
			break
	_check(found_seed >= 0, "found a seed with SHOP_TACTICS offered in a shop (seed=%d)" % found_seed)
	if found_seed < 0:
		return

	var s := Session.new(rules, found_seed)
	var v := s.view()
	s.dispatch({"op": "pick_blueprints", "ids": [v.annual_offers[0], v.annual_offers[1]], "revision": v.revision})
	v = s.view()
	s.dispatch({"op": "debug_units", "type": "GOBLIN", "count": 20, "revision": v.revision})
	v = s.view()
	s.dispatch({"op": "debug_units", "type": "GOBLIN", "count": 20, "revision": v.revision})
	v = s.view()
	s.dispatch({"op": "debug_gold", "amount": 100, "revision": v.revision})

	# Before buying SHOP_TACTICS: 13 goblins (13 pop) MUST be rejected by formation!
	v = s.view()
	var squad13: Array = []
	for i in 13:
		squad13.append(int(v.units[i].id))
	_check(not s.preview({"op": "formation", "squads": [squad13], "revision": v.revision}).ok,
		"13-pop squad rejected before buying SHOP_TACTICS")

	_check(_dig_to_site(s, target_shop_id), "dug to shop offering SHOP_TACTICS")
	v = s.view()
	var r_buy := s.dispatch({
		"op": "shop_buy", "site_id": target_shop_id, "item_kind": "relic", "item_id": "SHOP_TACTICS", "revision": v.revision,
	})
	_check(r_buy.ok, "bought SHOP_TACTICS from shop")
	v = s.view()
	_check(int(Army.deploy_limit(rules, v.year, Army.deploy_cap_bonus(v.relics, rules)).population) == 13,
		"deploy population limit immediately increases 12 -> 13 after buying SHOP_TACTICS")
	_check(s.dispatch({"op": "formation", "squads": [squad13], "revision": v.revision}).ok,
		"13-pop squad accepted immediately after buying SHOP_TACTICS")
