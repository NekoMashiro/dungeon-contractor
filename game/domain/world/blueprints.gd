extends RefCounted
## Annual monster blueprints (4-pick-2) and unified small-blueprint inventory (v0.0.3 §2).
const Copy = preload("res://copy.gd")

const Army = preload("res://domain/army/army.gd")


static func init_decks(state: Dictionary, rules: Dictionary) -> void:
	var y1: Array = []
	var y23: Array = []
	var defs: Dictionary = rules.get("blueprints", {})
	for id in defs:
		var pool := str(defs[id].get("pool", ""))
		if pool == "Y1":
			y1.append(id)
		elif pool == "Y2_3":
			y23.append(id)
	y1.sort()
	y23.sort()

	var rng := RandomNumberGenerator.new()
	rng.seed = ("blueprints:%s:%d" % [str(rules.get("version", "")), int(state.get("seed", 0))]).hash()
	for i in range(y23.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = y23[i]
		y23[i] = y23[j]
		y23[j] = tmp

	state.annual_decks = {
		"1": y1,
		"2": y23.slice(0, mini(4, y23.size())),
		"3": y23.slice(mini(4, y23.size()), mini(8, y23.size())),
	}
	state.annual_offers = []
	state.annual_picked = {}
	state.owned_blueprints = []
	state.next_bp_uid = 1


static func open_year_offer(state: Dictionary, rules: Dictionary) -> void:
	if not rules.has("blueprints"):
		return
	var ykey := str(state.get("year", 1))
	if state.get("annual_picked", {}).has(ykey):
		return
	var deck: Array = state.get("annual_decks", {}).get(ykey, [])
	if deck.is_empty():
		return
	state.annual_offers = deck.duplicate()
	state.phase = "pick_blueprints"


static func validate_pick(state: Dictionary, rules: Dictionary, ids: Variant) -> String:
	if state.get("phase", "") != "pick_blueprints":
		return Copy.t(Copy.BLUEPRINT_WRONG_PHASE)
	if not ids is Array or ids.size() != 2:
		return Copy.t(Copy.BLUEPRINT_PICK_TWO_DISTINCT)
	var offers: Array = state.get("annual_offers", [])
	var seen := {}
	for raw in ids:
		if not raw is String:
			return Copy.t(Copy.BLUEPRINT_ID_INVALID)
		var id: String = raw
		if seen.has(id):
			return Copy.t(Copy.BLUEPRINT_DUPLICATE_PICK)
		if not offers.has(id) or not rules.get("blueprints", {}).has(id):
			return Copy.t(Copy.BLUEPRINT_NOT_IN_OFFERS)
		seen[id] = true
	return ""


static func commit_pick(state: Dictionary, rules: Dictionary, ids: Array) -> void:
	for id in ids:
		grant_blueprint(state, rules, str(id))
	state.annual_picked[str(state.year)] = ids.duplicate()
	state.annual_offers = []
	state.phase = "manage"


static func grant_blueprint(state: Dictionary, rules: Dictionary, bp_id: String) -> Dictionary:
	var defs: Dictionary = rules.get("blueprints", {})
	if not defs.has(bp_id):
		return {}
	var def: Dictionary = defs[bp_id]
	var uid := int(state.get("next_bp_uid", 1))
	state.next_bp_uid = uid + 1
	var entry := {
		"uid": uid,
		"bp_id": bp_id,
		"name": str(def.name),
		"pool": str(def.pool),
		"cost": int(def.cost),
		"shape": str(def.shape),
		"area": int(def.area),
		"work": int(def.work),
		"grants": def.grants.duplicate(true),
		"status": "available",
	}
	if not state.has("owned_blueprints"):
		state.owned_blueprints = []
	state.owned_blueprints.append(entry)
	return entry


static func find_owned(state: Dictionary, uid: int) -> Dictionary:
	for item in state.get("owned_blueprints", []):
		if int(item.uid) == uid:
			return item
	return {}


static func set_status(state: Dictionary, uid: int, status: String) -> void:
	for item in state.get("owned_blueprints", []):
		if int(item.uid) == uid:
			item.status = status
			return


static func available_list(state: Dictionary) -> Array:
	var out: Array = []
	for item in state.get("owned_blueprints", []):
		if str(item.get("status", "")) == "available":
			out.append(item)
	return out


static func small_pool_ids(rules: Dictionary) -> Array:
	var ids: Array = []
	var defs: Dictionary = rules.get("blueprints", {})
	for id in defs:
		if str(defs[id].get("pool", "")) == "SMALL":
			ids.append(id)
	return ids


static func grant_units(state: Dictionary, rules: Dictionary, bp_id: String) -> Array:
	var defs: Dictionary = rules.get("blueprints", {})
	if not defs.has(bp_id):
		return []
	var added_ids: Array = []
	for g in defs[bp_id].grants:
		var mtype := str(g.type)
		var count := int(g.count)
		for _i in count:
			added_ids.append(Army.add_unit(state, mtype))
	return added_ids


static func summary(def: Dictionary, rules: Dictionary) -> Dictionary:
	var labor := 0
	var population := 0
	var parts: PackedStringArray = []
	for g in def.get("grants", []):
		var mtype := str(g.type)
		var count := int(g.count)
		var mdef: Dictionary = rules.monsters.get(mtype, {})
		labor += int(mdef.get("labor", 0)) * count
		population += int(mdef.get("population", 0)) * count
		parts.append("%s×%d" % [str(mdef.get("name", mtype)), count])
	var dims := "2×2"
	var shape := str(def.get("shape", "SQUARE"))
	if shape == "RECT_2X3":
		dims = "2×3"
	elif shape == "RECT_1X2":
		dims = "1×2"
	return {
		"labor": labor,
		"population": population,
		"dims": dims,
		"grants_text": "、".join(parts),
	}
