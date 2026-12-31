extends RefCounted
## v0.0.3 dungeon event sites (shops, ruins, ancient camps): deterministic assignment,
const Copy = preload("res://copy.gd")
## core-road 4-neighbor reveal, live connectivity, interaction access gating, and shop trading.

const Blueprints = preload("res://domain/world/blueprints.gd")
const Army = preload("res://domain/army/army.gd")
const Oracle = preload("res://domain/combat/oracle.gd")
const DIRS := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]


static func assign_sites(state: Dictionary, rules: Dictionary) -> void:
	var sites: Array = state.get("sites", [])
	if sites.is_empty():
		return

	var rng := RandomNumberGenerator.new()
	rng.seed = ("events:%s:%d" % [str(rules.get("version", "")), int(state.get("seed", 0))]).hash()

	# 1. Gather and deterministically sort pools before shuffling (independent of JSON key order).
	var shop_relics: Array = []
	for rid in rules.get("relics", {}):
		if str(rules.relics[rid].get("pool", "")) == "SHOP":
			shop_relics.append(str(rid))
	shop_relics.sort()
	_shuffle(rng, shop_relics)

	var small_bps: Array = []
	for bpid in rules.get("blueprints", {}):
		if str(rules.blueprints[bpid].get("pool", "")) == "SMALL":
			small_bps.append(str(bpid))
	small_bps.sort()

	var ruin_ids: Array = []
	for rid in rules.get("ruins", {}):
		ruin_ids.append(str(rid))
	ruin_ids.sort()
	_shuffle(rng, ruin_ids)

	var camps_by_tier := {1: [], 2: [], 3: []}
	for cid in rules.get("camps", {}):
		var tier := int(rules.camps[cid].get("tier", 1))
		if camps_by_tier.has(tier):
			camps_by_tier[tier].append(str(cid))
	for tier in [1, 2, 3]:
		camps_by_tier[tier].sort()
		_shuffle(rng, camps_by_tier[tier])

	# 2. Build event specs per band matching baseline §3:
	#    near (3): 1 ruin + 2 tier-1 camps
	#    mid  (4): 1 shop + 1 ruin + 2 tier-2 camps
	#    far  (4): 1 shop + 1 ruin + 2 tier-3 camps
	var band_specs := {
		"near": [
			_make_ruin_spec(ruin_ids[0], rules, _pick_small_bp(rng, small_bps)),
			_make_camp_spec(camps_by_tier[1][0], rules),
			_make_camp_spec(camps_by_tier[1][1], rules),
		],
		"mid": [
			_make_shop_spec([shop_relics[0], shop_relics[1]], _pick_small_bp(rng, small_bps)),
			_make_ruin_spec(ruin_ids[1], rules, _pick_small_bp(rng, small_bps)),
			_make_camp_spec(camps_by_tier[2][0], rules),
			_make_camp_spec(camps_by_tier[2][1], rules),
		],
		"far": [
			_make_shop_spec([shop_relics[2], shop_relics[3]], _pick_small_bp(rng, small_bps)),
			_make_ruin_spec(ruin_ids[2], rules, _pick_small_bp(rng, small_bps)),
			_make_camp_spec(camps_by_tier[3][0], rules),
			_make_camp_spec(camps_by_tier[3][1], rules),
		],
	}

	var indices_by_band := {"near": [], "mid": [], "far": []}
	for i in sites.size():
		var band := str(sites[i].get("band", ""))
		if indices_by_band.has(band):
			indices_by_band[band].append(i)

	for band in ["near", "mid", "far"]:
		var idxs: Array = indices_by_band[band]
		_shuffle(rng, idxs)
		var specs: Array = band_specs[band]
		for k in mini(idxs.size(), specs.size()):
			var site: Dictionary = sites[idxs[k]]
			var spec: Dictionary = specs[k]
			site.kind = str(spec.kind)
			site.name = str(spec.name)
			site.mark = str(spec.mark)
			site.payload = spec.payload.duplicate(true)
			site.revealed = false
			site.scouted = false
			site.connected = false
			site.resolved = false


static func is_intel_visible(site: Dictionary) -> bool:
	return bool(site.get("revealed", false)) or bool(site.get("scouted", false))


static func is_site_connected(site: Dictionary, roads: Dictionary) -> bool:
	if site.is_empty() or bool(site.get("resolved", false)):
		return false
	for cell in site.get("cells", []):
		for dir: Vector2i in DIRS:
			if roads.has(cell + dir):
				return true
	return false


static func refresh_connectivity_and_reveals(state: Dictionary, roads: Dictionary) -> Array:
	var newly_revealed: Array = []
	for site in state.get("sites", []):
		if bool(site.get("resolved", false)):
			site.connected = false
			continue
		var conn := is_site_connected(site, roads)
		site.connected = conn
		if conn and not bool(site.get("revealed", false)):
			site.revealed = true
			newly_revealed.append(str(site.id))
	return newly_revealed


static func find_site(state: Dictionary, site_id: String) -> Dictionary:
	for site in state.get("sites", []):
		if str(site.get("id", "")) == site_id:
			return site
	return {}


static func site_at(state: Dictionary, cell: Vector2i, include_resolved := false) -> Dictionary:
	for site in state.get("sites", []):
		if not include_resolved and bool(site.get("resolved", false)):
			continue
		if cell in site.get("cells", []):
			return site
	return {}


static func validate_interaction_access(state: Dictionary, site_id: String, roads: Dictionary) -> Dictionary:
	var site := find_site(state, site_id)
	if site.is_empty():
		return {"ok": false, "reason": Copy.t(Copy.EVENT_SITE_MISSING)}
	if bool(site.get("resolved", false)):
		return {"ok": false, "reason": Copy.t(Copy.EVENT_ALREADY_DONE)}
	if not is_site_connected(site, roads):
		return {"ok": false, "reason": Copy.t(Copy.EVENT_NOT_CONNECTED)}
	return {"ok": true, "site": site, "reason": ""}


static func resolve_site(state: Dictionary, site_id: String) -> bool:
	var site := find_site(state, site_id)
	if site.is_empty() or bool(site.get("resolved", false)):
		return false
	site.resolved = true
	site.connected = false
	for cell in site.get("cells", []):
		state.dug[cell] = true
		state.terrain[cell] = 1
	return true


static func grant_relic(state: Dictionary, rules: Dictionary, relic_id: String) -> bool:
	var defs: Dictionary = rules.get("relics", {})
	if not defs.has(relic_id):
		return false
	if not state.has("relics"):
		state.relics = []
	if state.relics.has(relic_id):
		return false
	state.relics.append(relic_id)
	state.relics.sort_custom(func(a: Variant, b: Variant) -> bool:
		var oa := int(defs.get(str(a), {}).get("order", 999))
		var ob := int(defs.get(str(b), {}).get("order", 999))
		return oa < ob if oa != ob else str(a) < str(b)
	)
	return true


static func shop_cost(rules: Dictionary, item_kind: String) -> int:
	var g: Dictionary = rules.get("globals", {})
	if item_kind == "relic":
		return int(g.get("SHOP_RELIC_COST", 80))
	if item_kind == "blueprint":
		return int(g.get("SHOP_BLUEPRINT_COST", 40))
	return -1


static func validate_shop_buy(state: Dictionary, rules: Dictionary, roads: Dictionary, cmd: Dictionary) -> Dictionary:
	if str(state.get("phase", "")) != "manage":
		return {"ok": false, "reason": Copy.t(Copy.EVENT_SHOP_MANAGE_ONLY)}
	var site_id := str(cmd.get("site_id", ""))
	if site_id.is_empty():
		return {"ok": false, "reason": Copy.t(Copy.EVENT_SHOP_ID_REQUIRED)}
	var access := validate_interaction_access(state, site_id, roads)
	if not access.ok:
		return access
	var site: Dictionary = access.site
	if str(site.get("kind", "")) != "SHOP":
		return {"ok": false, "reason": Copy.t(Copy.EVENT_NOT_A_SHOP)}

	var item_kind := str(cmd.get("item_kind", ""))
	var item_id := str(cmd.get("item_id", ""))
	var payload: Dictionary = site.get("payload", {})
	var cost := shop_cost(rules, item_kind)
	if cost < 0:
		return {"ok": false, "reason": Copy.t(Copy.EVENT_ITEM_KIND_INVALID)}

	if item_kind == "relic":
		var offers: Array = payload.get("relics", [])
		if item_id.is_empty() or not offers.has(item_id):
			return {"ok": false, "reason": Copy.t(Copy.EVENT_SHOP_NO_RELIC)}
		if not rules.get("relics", {}).has(item_id):
			return {"ok": false, "reason": Copy.t(Copy.EVENT_RELIC_DEF_MISSING)}
		if state.get("relics", []).has(item_id):
			return {"ok": false, "reason": Copy.t(Copy.RELIC_ALREADY_OWNED)}
	elif item_kind == "blueprint":
		var offered_bp := str(payload.get("blueprint_id", ""))
		if item_id.is_empty() or item_id != offered_bp:
			return {"ok": false, "reason": Copy.t(Copy.EVENT_SHOP_NO_BLUEPRINT)}
		if not rules.get("blueprints", {}).has(item_id):
			return {"ok": false, "reason": Copy.t(Copy.EVENT_BLUEPRINT_DEF_MISSING)}

	if int(state.get("gold", 0)) < cost:
		return {"ok": false, "reason": Copy.t(Copy.EVENT_GOLD_SHORT) % cost}

	return {
		"ok": true,
		"reason": "",
		"site": site,
		"site_id": site_id,
		"item_kind": item_kind,
		"item_id": item_id,
		"cost": cost,
	}


static func commit_shop_buy(state: Dictionary, rules: Dictionary, checked: Dictionary) -> Dictionary:
	var site: Dictionary = checked.site
	var item_kind := str(checked.item_kind)
	var item_id := str(checked.item_id)
	var cost := int(checked.cost)
	var out := {
		"site_id": str(site.id),
		"item_kind": item_kind,
		"item_id": item_id,
		"cost": cost,
	}
	if item_kind == "relic":
		grant_relic(state, rules, item_id)
	elif item_kind == "blueprint":
		out.blueprint = Blueprints.grant_blueprint(state, rules, item_id)
	site.purchased = {"kind": item_kind, "id": item_id, "cost": cost}
	resolve_site(state, str(site.id))
	return out


static func add_months(year: int, month: int, delta: int) -> Vector2i:
	var total := (year - 1) * 12 + (month - 1) + delta
	return Vector2i(total / 12 + 1, (total % 12) + 1)


static func find_ruin_order(state: Dictionary, site_id: String) -> Dictionary:
	for order in state.get("orders", []):
		if str(order.get("type", "")) == "RUIN" and str(order.get("site_id", "")) == site_id:
			return order
	return {}


static func ruin_cost(rules: Dictionary, mode: String) -> int:
	if mode == "explore":
		return int(rules.get("globals", {}).get("RUIN_EXPLORE_COST", 40))
	if mode == "dismantle":
		return 0
	return -1


static func validate_ruin_start(state: Dictionary, rules: Dictionary, roads: Dictionary, cmd: Dictionary) -> Dictionary:
	if str(state.get("phase", "")) != "manage":
		return {"ok": false, "reason": Copy.t(Copy.EVENT_RUIN_MANAGE_ONLY)}
	var site_id := str(cmd.get("site_id", ""))
	if site_id.is_empty():
		return {"ok": false, "reason": Copy.t(Copy.EVENT_RUIN_ID_REQUIRED)}
	var access := validate_interaction_access(state, site_id, roads)
	if not access.ok:
		return access
	var site: Dictionary = access.site
	if str(site.get("kind", "")) != "RUIN":
		return {"ok": false, "reason": Copy.t(Copy.EVENT_NOT_A_RUIN)}
	if not find_ruin_order(state, site_id).is_empty():
		return {"ok": false, "reason": Copy.t(Copy.EVENT_RUIN_BUSY)}

	var mode := str(cmd.get("mode", ""))
	var cost := ruin_cost(rules, mode)
	if cost < 0:
		return {"ok": false, "reason": Copy.t(Copy.EVENT_RUIN_MODE_INVALID)}
	if cost > 0 and int(state.get("gold", 0)) < cost:
		return {"ok": false, "reason": Copy.t(Copy.EVENT_RUIN_EXPLORE_GOLD_SHORT) % cost}

	var g: Dictionary = rules.get("globals", {})
	var work := int(g.get("RUIN_WORK", 10))
	var cap := int(g.get("RUIN_WORK_PER_MONTH", 3))
	var label_prefix := Copy.t(Copy.EXPLORE) if mode == "explore" else Copy.t(Copy.DEMOLISH)
	return {
		"ok": true,
		"reason": "",
		"site": site,
		"site_id": site_id,
		"mode": mode,
		"cost": cost,
		"work": work,
		"monthly_cap": cap,
		"name": "%s·%s" % [label_prefix, str(site.get("name", Copy.t(Copy.RUIN)))],
	}


static func validate_ruin_pause(state: Dictionary, cmd: Dictionary) -> Dictionary:
	if str(state.get("phase", "")) != "manage":
		return {"ok": false, "reason": Copy.t(Copy.EVENT_WORK_MANAGE_ONLY)}
	if not cmd.get("id") is int:
		return {"ok": false, "reason": Copy.t(Copy.EVENT_RUIN_ORDER_REQUIRED)}
	var order_id: int = cmd.id
	var target := {}
	for order in state.get("orders", []):
		if int(order.id) == order_id:
			target = order
			break
	if target.is_empty():
		return {"ok": false, "reason": Copy.t(Copy.EVENT_RUIN_ORDER_MISSING)}
	if str(target.get("type", "")) != "RUIN":
		return {"ok": false, "reason": Copy.t(Copy.EVENT_RUIN_PAUSE_ONLY)}
	var next_paused: bool = not bool(target.get("paused", false))
	if cmd.has("paused"):
		if not cmd.get("paused") is bool:
			return {"ok": false, "reason": Copy.t(Copy.EVENT_PAUSE_FLAG_INVALID)}
		next_paused = bool(cmd.paused)
	return {"ok": true, "reason": "", "order": target, "paused": next_paused}


static func complete_ruin_order(state: Dictionary, rules: Dictionary, order: Dictionary) -> Dictionary:
	var site_id := str(order.get("site_id", ""))
	var site := find_site(state, site_id)
	if site.is_empty() or bool(site.get("resolved", false)):
		return {}
	var mode := str(order.get("mode", ""))
	var payload: Dictionary = site.get("payload", {})
	var out := {"site_id": site_id, "mode": mode}
	if mode == "explore":
		var rid := str(payload.get("relic_id", ""))
		grant_relic(state, rules, rid)
		out.relic_id = rid
	elif mode == "dismantle":
		var bp_id := str(payload.get("blueprint_id", ""))
		out.blueprint = Blueprints.grant_blueprint(state, rules, bp_id)
		out.blueprint_id = bp_id
	site.completed_mode = mode
	resolve_site(state, site_id)
	return out


static func validate_camp_fight(state: Dictionary, rules: Dictionary, roads: Dictionary, cmd: Dictionary) -> Dictionary:
	if str(state.get("phase", "")) != "manage":
		return {"ok": false, "reason": Copy.t(Copy.EVENT_CAMP_MANAGE_ONLY)}
	var max_month := int(rules.get("globals", {}).get("CAMP_MAX_MONTH", 10))
	var month := int(state.get("month", 1))
	if month > max_month:
		return {"ok": false, "reason": Copy.t(Copy.EVENT_CAMP_MONTH_LOCKED)}
	var site_id := str(cmd.get("site_id", ""))
	if site_id.is_empty():
		return {"ok": false, "reason": Copy.t(Copy.EVENT_CAMP_ID_REQUIRED)}
	var access := validate_interaction_access(state, site_id, roads)
	if not access.ok:
		return access
	var site: Dictionary = access.site
	if str(site.get("kind", "")) != "CAMP":
		return {"ok": false, "reason": Copy.t(Copy.EVENT_NOT_A_CAMP)}

	var camp_id := str(site.get("payload", {}).get("camp_id", ""))
	if not rules.get("camps", {}).has(camp_id):
		return {"ok": false, "reason": Copy.t(Copy.EVENT_CAMP_DEF_UNKNOWN)}

	var extra_cap := Army.deploy_cap_bonus(state.get("relics", []), rules)
	var illegal := Army.validate_formation(state.get("squads", []), state.get("units", []), rules,
		int(state.get("year", 1)), extra_cap, month, true)
	if not illegal.is_empty():
		return {"ok": false, "reason": illegal}
	if Army.nonempty_count(state.get("squads", [])) == 0:
		return {"ok": false, "reason": Copy.t(Copy.EVENT_NEED_FORMATION)}

	var oracle := Oracle.predict_battle(state, rules, {"mode": "camp", "camp_id": camp_id})
	var given_key := str(cmd.get("oracle_key", ""))
	if given_key.is_empty() or given_key != str(oracle.key):
		return {"ok": false, "reason": Copy.t(Copy.EVENT_ORACLE_STALE)}
	if str(oracle.status) != "ready" or not bool(oracle.won):
		return {"ok": false, "reason": Copy.t(Copy.EVENT_ORACLE_NOT_WIN)}

	return {
		"ok": true,
		"reason": "",
		"site": site,
		"site_id": site_id,
		"camp_id": camp_id,
		"relic_id": str(site.get("payload", {}).get("relic_id", "")),
		"oracle": oracle,
	}


static func commit_camp_victory(state: Dictionary, rules: Dictionary, checked: Dictionary) -> Dictionary:
	var site_id := str(checked.site_id)
	var relic_id := str(checked.relic_id)
	var deployed := Army.deployed_unit_ids(state.get("squads", []))
	grant_relic(state, rules, relic_id)
	resolve_site(state, site_id)
	var recovery := Army.apply_post_battle_recovery(state, rules, deployed, false)
	return {
		"site_id": site_id,
		"camp_id": str(checked.camp_id),
		"relic_id": relic_id,
		"recovery": recovery,
	}


static func _make_shop_spec(relics: Array, small_bp: String) -> Dictionary:
	return {
		"kind": "SHOP",
		"name": Copy.t(Copy.DUNGEON_SHOP),
		"mark": Copy.t(Copy.MARK_SHOP),
		"payload": {
			"relics": relics.duplicate(),
			"blueprint_id": small_bp,
		},
	}


static func _make_ruin_spec(ruin_id: String, rules: Dictionary, small_bp: String) -> Dictionary:
	var rdef: Dictionary = rules.ruins[ruin_id]
	return {
		"kind": "RUIN",
		"name": str(rdef.name),
		"mark": Copy.t(Copy.MARK_RUIN),
		"payload": {
			"ruin_id": ruin_id,
			"relic_id": str(rdef.relic),
			"blueprint_id": small_bp,
		},
	}


static func _make_camp_spec(camp_id: String, rules: Dictionary) -> Dictionary:
	var cdef: Dictionary = rules.camps[camp_id]
	return {
		"kind": "CAMP",
		"name": str(cdef.name),
		"mark": Copy.t(Copy.MARK_CAMP),
		"payload": {
			"camp_id": camp_id,
			"tier": int(cdef.tier),
			"relic_id": str(cdef.relic),
			"garrison": cdef.garrison.duplicate(),
		},
	}


static func _pick_small_bp(rng: RandomNumberGenerator, small_bps: Array) -> String:
	if small_bps.is_empty():
		return ""
	return str(small_bps[rng.randi_range(0, small_bps.size() - 1)])


static func _shuffle(rng: RandomNumberGenerator, arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
