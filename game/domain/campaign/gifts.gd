extends RefCounted
## v0.0.3 Demon Lord opening gifts (7-draw-3-pick-1) and lifecycle helpers (§0.2).
const Copy = preload("res://copy.gd")

const Blueprints = preload("res://domain/world/blueprints.gd")
const Events = preload("res://domain/world/events.gd")


static func _relic_param(rules: Dictionary, id: String, index: int, fallback: int) -> int:
	var params: Array = rules.get("relics", {}).get(id, {}).get("params", [])
	return int(params[index]) if index < params.size() else fallback


static func all_gift_ids(rules: Dictionary) -> Array:
	var ids: Array = []
	var defs: Dictionary = rules.get("relics", {})
	for rid in defs:
		if str(defs[rid].get("pool", "")) == "GIFT":
			ids.append(str(rid))
	ids.sort_custom(func(a: String, b: String) -> bool:
		var oa := int(defs.get(a, {}).get("order", 999))
		var ob := int(defs.get(b, {}).get("order", 999))
		return oa < ob if oa != ob else a < b
	)
	return ids


static func init_offers(state: Dictionary, rules: Dictionary) -> void:
	var pool := all_gift_ids(rules)
	if pool.is_empty():
		state.gift_offers = []
		state.gift_picked = ""
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = ("gifts:%s:%d" % [str(rules.get("version", "")), int(state.get("seed", 0))]).hash()
	for i in range(pool.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = pool[i]
		pool[i] = pool[j]
		pool[j] = tmp
	var offer_count := mini(3, pool.size())
	state.gift_offers = pool.slice(0, offer_count)
	state.gift_picked = ""
	state.phase = "pick_gift"


static func validate_pick(state: Dictionary, rules: Dictionary, gift_id: Variant) -> String:
	if str(state.get("phase", "")) != "pick_gift":
		return Copy.t(Copy.GIFT_WRONG_PHASE)
	if not gift_id is String or str(gift_id).is_empty():
		return Copy.t(Copy.GIFT_PICK_ONE)
	var id := str(gift_id)
	var offers: Array = state.get("gift_offers", [])
	if not offers.has(id) or not rules.get("relics", {}).has(id):
		return Copy.t(Copy.GIFT_NOT_IN_OFFERS)
	return ""


static func apply_immediate_effect(state: Dictionary, rules: Dictionary, gift_id: String) -> Dictionary:
	var out := {"gold_delta": 0, "extra_bp": {}, "scouted_sites": []}
	if not state.has("relic_flags"):
		state.relic_flags = {}
	match gift_id:
		"GIFT_LOAN":
			out.gold_delta = _relic_param(rules, "GIFT_LOAN", 0, 100)
		"GIFT_EXTRA_BP":
			var small_ids := Blueprints.small_pool_ids(rules)
			small_ids.sort()
			if not small_ids.is_empty():
				var rng := RandomNumberGenerator.new()
				rng.seed = ("gift_extra_bp:%s:%d" % [str(rules.get("version", "")), int(state.get("seed", 0))]).hash()
				var bp_id := str(small_ids[rng.randi_range(0, small_ids.size() - 1)])
				var granted := Blueprints.grant_blueprint(state, rules, bp_id)
				state.relic_flags.extra_bp_id = bp_id
				out.extra_bp = granted
		"GIFT_COMPASS":
			var count := _relic_param(rules, "GIFT_COMPASS", 0, 3)
			var candidates: Array = []
			for site in state.get("sites", []):
				if not bool(site.get("resolved", false)):
					candidates.append(site)
			candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				var wa := int(a.get("work_cost", 9999))
				var wb := int(b.get("work_cost", 9999))
				return wa < wb if wa != wb else str(a.get("id", "")) < str(b.get("id", ""))
			)
			var scouted_ids: Array = []
			for i in mini(count, candidates.size()):
				var site: Dictionary = candidates[i]
				site.scouted = true
				scouted_ids.append(str(site.get("id", "")))
			state.relic_flags.compass_sites = scouted_ids
			out.scouted_sites = scouted_ids
	return out


static func commit_pick(state: Dictionary, rules: Dictionary, gift_id: String) -> Dictionary:
	Events.grant_relic(state, rules, gift_id)
	state.gift_picked = gift_id
	state.gift_offers = []
	var effect := apply_immediate_effect(state, rules, gift_id)
	if rules.has("blueprints"):
		Blueprints.open_year_offer(state, rules)
	else:
		state.phase = "manage"
	return effect


static func apply_loan_repayment(state: Dictionary, rules: Dictionary) -> int:
	state.last_loan_repaid = 0
	var relics: Array = state.get("relics", [])
	if not relics.has("GIFT_LOAN"):
		return 0
	var repay := _relic_param(rules, "GIFT_LOAN", 1, 50)
	var installments := _relic_param(rules, "GIFT_LOAN", 2, 2)
	var year := int(state.get("year", 1))
	if repay <= 0 or year < 2 or year > 1 + installments:
		return 0
	state.gold = int(state.get("gold", 0)) - repay
	if not state.has("ledger"):
		state.ledger = []
	state.ledger.append({
		"year": year,
		"month": int(state.get("month", 1)),
		"kind": "loan_repay",
		"amount": -repay,
		"balance": int(state.gold),
		"id": 0,
	})
	state.last_loan_repaid = repay
	return repay


static func can_use_voucher(state: Dictionary, rules: Dictionary, bp_item: Dictionary) -> bool:
	var relics: Array = state.get("relics", [])
	if not relics.has("GIFT_VOUCHER"):
		return false
	if bool(state.get("relic_flags", {}).get("voucher_used", false)):
		return false
	var max_year := _relic_param(rules, "GIFT_VOUCHER", 1, 1)
	if int(state.get("year", 1)) > max_year:
		return false
	var pool := str(bp_item.get("pool", ""))
	return pool == "Y1" or pool == "Y2_3"


static func relic_status_text(state: Dictionary, rules: Dictionary, relic_id: String) -> String:
	var year := int(state.get("year", 1))
	var flags: Dictionary = state.get("relic_flags", {})
	match relic_id:
		"GIFT_LOAN":
			var installments := _relic_param(rules, "GIFT_LOAN", 2, 2)
			if year == 1:
				return Copy.t(Copy.GIFT_LOAN_TAKEN)
			if year <= installments:
				return Copy.t(Copy.GIFT_LOAN_YEAR2_PAID)
			return Copy.t(Copy.GIFT_LOAN_CLEARED)
		"GIFT_TEMP_LABOR":
			var max_year := _relic_param(rules, "GIFT_TEMP_LABOR", 1, 1)
			return Copy.t(Copy.GIFT_TEMP_LABOR_ACTIVE) if year <= max_year else Copy.t(Copy.GIFT_EXPIRED_FROM_YEAR2)
		"GIFT_EXTRA_BP":
			var bp_id := str(flags.get("extra_bp_id", ""))
			var bname := str(rules.get("blueprints", {}).get(bp_id, {}).get("name", ""))
			return (Copy.t(Copy.GIFT_EXTRA_BP_GRANTED) % bname) if not bname.is_empty() else Copy.t(Copy.ACTIVE)
		"GIFT_COMPASS":
			var n: int = flags.get("compass_sites", []).size()
			return Copy.t(Copy.GIFT_COMPASS_SCOUTED) % n if n > 0 else Copy.t(Copy.ACTIVE)
		"GIFT_PICKAXE":
			var max_year := _relic_param(rules, "GIFT_PICKAXE", 1, 1)
			return Copy.t(Copy.GIFT_PICKAXE_ACTIVE) if year <= max_year else Copy.t(Copy.GIFT_EXPIRED_FROM_YEAR2)
		"GIFT_VOUCHER":
			if bool(flags.get("voucher_used", false)):
				return Copy.t(Copy.CONSUMED)
			var max_year := _relic_param(rules, "GIFT_VOUCHER", 1, 1)
			return Copy.t(Copy.GIFT_VOUCHER_PENDING) if year <= max_year else Copy.t(Copy.GIFT_EXPIRED_FROM_YEAR2)
		"GIFT_SANATORIUM":
			return Copy.t(Copy.CONSUMED) if bool(flags.get("sanatorium_used", false)) else Copy.t(Copy.GIFT_SANATORIUM_PENDING)
	return Copy.t(Copy.GIFT_AUTO_ACTIVE)
