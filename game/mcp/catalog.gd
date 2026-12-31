extends RefCounted
## Player-facing rulebook text: names, stats, and the same explanations the UI shows.
const Copy = preload("res://copy.gd")

const HoverDetail = preload("res://ui/hover_detail.gd")
const JsonUtil = preload("res://mcp/json_util.gd")
const Resources = preload("res://ui/resources.gd")

static var GIFT_TIPS := {
	"GIFT_LOAN": Copy.t(Copy.GIFT_TIP_LOAN),
	"GIFT_TEMP_LABOR": Copy.t(Copy.GIFT_TIP_TEMP_LABOR),
	"GIFT_EXTRA_BP": Copy.t(Copy.GIFT_TIP_EXTRA_BP),
	"GIFT_COMPASS": Copy.t(Copy.GIFT_TIP_COMPASS),
	"GIFT_PICKAXE": Copy.t(Copy.GIFT_TIP_PICKAXE),
	"GIFT_VOUCHER": Copy.t(Copy.GIFT_TIP_VOUCHER),
	"GIFT_SANATORIUM": Copy.t(Copy.GIFT_TIP_SANATORIUM),
}

static var BAND_CN := {"near": Copy.t(Copy.BAND_NEAR), "mid": Copy.t(Copy.BAND_MID), "far": Copy.t(Copy.BAND_FAR)}
static var TERRAIN_CN := {0: Copy.t(Copy.OBSIDIAN), 1: Copy.t(Copy.SOIL), 2: Copy.t(Copy.ROCK)}
static var KIND_CN := {"SHOP": Copy.t(Copy.DUNGEON_SHOP), "RUIN": Copy.t(Copy.ANCIENT_RUIN), "CAMP": Copy.t(Copy.ANCIENT_CAMP)}


static func shape_dims_text(rules: Dictionary, shape_id: String) -> String:
	var cells: Array = rules.get("shapes", {}).get(shape_id, [])
	if cells.is_empty():
		return "?"
	var max_x := 0
	var max_y := 0
	for c in cells:
		max_x = maxi(max_x, int(c[0]))
		max_y = maxi(max_y, int(c[1]))
	return "%d×%d" % [max_x + 1, max_y + 1]


static func grants_text(rules: Dictionary, grants: Array) -> String:
	var parts: Array = []
	for g in grants:
		var mname := str(rules.monsters.get(str(g.type), {}).get("name", str(g.type)))
		parts.append("%s×%d" % [mname, int(g.count)])
	return "、".join(parts)


static func unit_card(def: Dictionary, type_id: String = "") -> Dictionary:
	var card := {
		"id": type_id,
		"name": str(def.get("name", type_id)),
		"hp": int(def.get("hp", 0)),
		"attack": int(def.get("attack", 0)),
		"armor": int(def.get("armor", 0)),
		"interval_ms": int(def.get("interval_ms", 0)),
		"interval_seconds": float(int(def.get("interval_ms", 0))) / 1000.0,
		"population": int(def.get("population", 0)),
		"labor": int(def.get("labor", 0)),
		"ability": str(def.get("ability", "")),
		"target_count": int(def.get("target_count", 1)),
		"effect": int(def.get("effect", 0)),
		"stats_text": Copy.t(Copy.CATALOG_UNIT_STATS) % [
			int(def.get("hp", 0)), int(def.get("attack", 0)), int(def.get("armor", 0)),
			str(int(def.get("interval_ms", 0)) / 1000.0),
		],
		"ability_lines": _plain_lines(HoverDetail.ability_lines(def)),
		"ability_target": Resources.plain(HoverDetail.ability_target(def)),
		"ability_effect": Resources.plain(HoverDetail.ability_effect(def)),
	}
	return card


static func relic_card(rules: Dictionary, relic_id: String) -> Dictionary:
	var def: Dictionary = rules.get("relics", {}).get(relic_id, {})
	var card := {
		"id": relic_id,
		"order": int(def.get("order", 0)),
		"name": str(def.get("name", relic_id)),
		"pool": str(def.get("pool", "")),
		"desc": Resources.plain(str(def.get("desc", ""))),
		"params": JsonUtil.to_json(def.get("params", [])),
	}
	if GIFT_TIPS.has(relic_id):
		card.tip = Resources.plain(GIFT_TIPS[relic_id])
	return card


static func blueprint_card(rules: Dictionary, bp_id: String) -> Dictionary:
	var def: Dictionary = rules.get("blueprints", {}).get(bp_id, {})
	var grants: Array = def.get("grants", [])
	var grant_cards: Array = []
	var total_units := 0
	var total_pop := 0
	var total_labor := 0
	for g in grants:
		var mtype := str(g.type)
		var cnt := int(g.count)
		var monster: Dictionary = rules.get("monsters", {}).get(mtype, {})
		total_units += cnt
		total_pop += int(monster.get("population", 0)) * cnt
		total_labor += int(monster.get("labor", 0)) * cnt
		var unit := unit_card(monster, mtype)
		unit.count = cnt
		grant_cards.append(unit)
	return {
		"id": bp_id,
		"name": str(def.get("name", bp_id)),
		"pool": str(def.get("pool", "")),
		"cost": int(def.get("cost", 0)),
		"work": int(def.get("work", 0)),
		"shape": str(def.get("shape", "")),
		"shape_dims": shape_dims_text(rules, str(def.get("shape", ""))),
		"area": int(def.get("area", 0)),
		"grants": JsonUtil.to_json(grants),
		"grants_text": grants_text(rules, grants),
		"grant_units": grant_cards,
		"total_units": total_units,
		"total_population": total_pop,
		"total_labor": total_labor,
		"summary": Copy.t(Copy.CATALOG_BLUEPRINT_SUMMARY) % [
			str(def.get("name", bp_id)), int(def.get("cost", 0)),
			shape_dims_text(rules, str(def.get("shape", ""))), int(def.get("work", 0)),
			grants_text(rules, grants),
		],
	}


static func camp_card(rules: Dictionary, camp_id: String) -> Dictionary:
	var def: Dictionary = rules.get("camps", {}).get(camp_id, {})
	var garrison: Array = def.get("garrison", [])
	var enemies: Array = []
	for kind in garrison:
		var enemy: Dictionary = rules.get("camp_monsters", {}).get(str(kind), {})
		enemies.append(unit_card(enemy, str(kind)))
	var relic_id := str(def.get("relic", ""))
	return {
		"id": camp_id,
		"name": str(def.get("name", camp_id)),
		"tier": int(def.get("tier", 1)),
		"garrison": JsonUtil.to_json(garrison),
		"garrison_count": garrison.size(),
		"enemies": enemies,
		"relic": relic_card(rules, relic_id) if not relic_id.is_empty() else {},
	}


static func ruin_card(rules: Dictionary, ruin_id: String) -> Dictionary:
	var def: Dictionary = rules.get("ruins", {}).get(ruin_id, {})
	var relic_id := str(def.get("relic", ""))
	return {
		"id": ruin_id,
		"name": str(def.get("name", ruin_id)),
		"relic": relic_card(rules, relic_id) if not relic_id.is_empty() else {},
	}


static func command_help() -> Array:
	return [
		{"op": "pick_gift", "when": Copy.t(Copy.CATALOG_OP_PICK_GIFT), "fields": {"id": Copy.t(Copy.CATALOG_FIELD_GIFT_ID)}, "example": {"op": "pick_gift", "id": Copy.t(Copy.CATALOG_EXAMPLE_GIFT_ID)}},
		{"op": "pick_blueprints", "when": Copy.t(Copy.CATALOG_OP_PICK_BLUEPRINTS), "fields": {"ids": Copy.t(Copy.CATALOG_FIELD_BLUEPRINT_IDS)}, "example": {"op": "pick_blueprints", "ids": [Copy.t(Copy.CATALOG_EXAMPLE_BLUEPRINT_IDS)]}},
		{"op": "dig", "when": Copy.t(Copy.CATALOG_OP_DIG), "fields": {"a": Copy.t(Copy.CATALOG_FIELD_DIG_START), "b": Copy.t(Copy.CATALOG_FIELD_DIG_END)}, "example": {"op": "dig", "a": [19, 24], "b": [19, 24]}},
		{"op": "build", "when": Copy.t(Copy.CATALOG_OP_BUILD), "fields": {"type": Copy.t(Copy.CATALOG_FIELD_BUILD_TYPE), "shape": Copy.t(Copy.CATALOG_FIELD_MINE_SHAPE), "blueprint_uid": Copy.t(Copy.CATALOG_FIELD_BLUEPRINT_UID), "anchor": "[x,y]", "rotation": "0-3", "mirror": "true/false"}, "example": {"op": "build", "type": "MINE", "shape": "SQUARE", "anchor": [20, 20], "rotation": 0, "mirror": false}},
		{"op": "set_labor", "when": Copy.t(Copy.CATALOG_OP_SET_LABOR), "fields": {"id": Copy.t(Copy.CATALOG_FIELD_BUILDING_ID), "labor": Copy.t(Copy.CATALOG_FIELD_LABOR_RANGE)}, "example": {"op": "set_labor", "id": 2, "labor": 3}},
		{"op": "cancel", "when": Copy.t(Copy.CATALOG_OP_CANCEL), "fields": {"id": Copy.t(Copy.CATALOG_FIELD_ORDER_ID)}, "example": {"op": "cancel", "id": 5}},
		{"op": "reorder", "when": Copy.t(Copy.CATALOG_OP_REORDER), "fields": {"id": Copy.t(Copy.CATALOG_FIELD_ORDER_ID), "delta": Copy.t(Copy.CATALOG_FIELD_REORDER_DELTA)}, "example": {"op": "reorder", "id": 5, "delta": -1}},
		{"op": "prioritize", "when": Copy.t(Copy.CATALOG_OP_PRIORITIZE), "fields": {"id": Copy.t(Copy.CATALOG_FIELD_ORDER_ID)}, "example": {"op": "prioritize", "id": 5}},
		{"op": "demolish", "when": Copy.t(Copy.CATALOG_OP_DEMOLISH), "fields": {"id": Copy.t(Copy.CATALOG_FIELD_BUILDING_ID)}, "example": {"op": "demolish", "id": 3}},
		{"op": "shop_buy", "when": Copy.t(Copy.CATALOG_OP_SHOP_BUY), "fields": {"site_id": Copy.t(Copy.CATALOG_FIELD_SHOP_ID), "item_kind": Copy.t(Copy.CATALOG_FIELD_ITEM_KIND), "item_id": Copy.t(Copy.CATALOG_FIELD_ITEM_ID)}, "example": {"op": "shop_buy", "site_id": "S1", "item_kind": "relic", "item_id": "SHOP_WHETSTONE"}},
		{"op": "ruin_start", "when": Copy.t(Copy.CATALOG_OP_RUIN_START), "fields": {"site_id": Copy.t(Copy.CATALOG_FIELD_RUIN_ID), "mode": Copy.t(Copy.CATALOG_FIELD_RUIN_MODE)}, "example": {"op": "ruin_start", "site_id": "R1", "mode": "explore"}},
		{"op": "ruin_pause", "when": Copy.t(Copy.CATALOG_OP_RUIN_PAUSE), "fields": {"id": Copy.t(Copy.CATALOG_FIELD_RUIN_ORDER_ID), "paused": Copy.t(Copy.CATALOG_FIELD_RUIN_PAUSED)}, "example": {"op": "ruin_pause", "id": 8, "paused": true}},
		{"op": "formation", "when": Copy.t(Copy.CATALOG_OP_FORMATION), "fields": {"squads": Copy.t(Copy.CATALOG_FIELD_SQUADS)}, "example": {"op": "formation", "squads": [[1, 2, 3, 4]]}},
		{"op": "camp_fight", "when": Copy.t(Copy.CATALOG_OP_CAMP_FIGHT), "fields": {"site_id": Copy.t(Copy.CATALOG_FIELD_CAMP_ID), "oracle_key": Copy.t(Copy.CATALOG_FIELD_ORACLE_KEY)}, "example": {"op": "camp_fight", "site_id": "C1", "oracle_key": "..."}},
		{"op": "end", "when": Copy.t(Copy.CATALOG_OP_END), "fields": {}, "example": {"op": "end"}},
		{"op": "fight", "when": Copy.t(Copy.CATALOG_OP_FIGHT), "fields": {}, "example": {"op": "fight"}},
		{"op": "next_year", "when": Copy.t(Copy.CATALOG_OP_NEXT_YEAR), "fields": {}, "example": {"op": "next_year"}},
		{"op": "debug_gold", "when": Copy.t(Copy.CATALOG_OP_DEBUG_GOLD), "fields": {"amount": Copy.t(Copy.CATALOG_FIELD_GOLD_RANGE)}, "example": {"op": "debug_gold", "amount": 200}},
		{"op": "debug_units", "when": Copy.t(Copy.CATALOG_OP_DEBUG_UNITS), "fields": {"type": Copy.t(Copy.CATALOG_FIELD_MONSTER_TYPE), "count": Copy.t(Copy.CATALOG_FIELD_UNIT_RANGE)}, "example": {"op": "debug_units", "type": "TROLL", "count": 2}},
		{"op": "debug_blueprint", "when": Copy.t(Copy.CATALOG_OP_DEBUG_BLUEPRINT), "fields": {"blueprint_id": Copy.t(Copy.CATALOG_FIELD_BLUEPRINT_ID)}, "example": {"op": "debug_blueprint", "blueprint_id": "SM_GOBLIN"}},
		{"op": "debug_relic", "when": Copy.t(Copy.CATALOG_OP_DEBUG_RELIC), "fields": {"relic_id": Copy.t(Copy.CATALOG_FIELD_RELIC_ID)}, "example": {"op": "debug_relic", "relic_id": "SHOP_WHETSTONE"}},
		{"op": "debug_reveal_all", "when": Copy.t(Copy.CATALOG_OP_DEBUG_REVEAL), "fields": {}, "example": {"op": "debug_reveal_all"}},
		{"op": "debug_clear_recovery", "when": Copy.t(Copy.CATALOG_OP_DEBUG_RECOVERY), "fields": {}, "example": {"op": "debug_clear_recovery"}},
		{"op": "debug_date", "when": Copy.t(Copy.CATALOG_OP_DEBUG_DATE), "fields": {"year": "1-3", "month": "1-12"}, "example": {"op": "debug_date", "year": 1, "month": 12}},
		{"op": "debug_build", "when": Copy.t(Copy.CATALOG_OP_DEBUG_BUILD), "fields": {"type": Copy.t(Copy.CATALOG_FIELD_BUILD_TYPE), "shape": Copy.t(Copy.CATALOG_FIELD_DEBUG_SHAPE), "blueprint_uid": Copy.t(Copy.CATALOG_FIELD_DEBUG_BP_UID), "anchor": "[x,y]", "rotation": "0-3", "mirror": "true/false"}, "example": {"op": "debug_build", "type": "MINE", "shape": "SQUARE", "anchor": [20, 20], "rotation": 0, "mirror": false}},
	]


static func play_guide() -> Dictionary:
	return {
		"goal": Copy.t(Copy.CATALOG_GOAL),
		"loop": [
			Copy.t(Copy.CATALOG_RULE_OPENING),
			Copy.t(Copy.CATALOG_RULE_MANAGE),
			Copy.t(Copy.CATALOG_RULE_MINE),
			Copy.t(Copy.CATALOG_RULE_MONSTERS),
			Copy.t(Copy.CATALOG_RULE_HEROES),
			Copy.t(Copy.CATALOG_RULE_CAMPS),
			Copy.t(Copy.CATALOG_RULE_SITES),
			Copy.t(Copy.CATALOG_RULE_PLACES),
			Copy.t(Copy.CATALOG_RULE_PREDICT_DETAIL),
			Copy.t(Copy.CATALOG_RULE_PREDICT_CACHE),
			Copy.t(Copy.CATALOG_RULE_DEBUG),
		],
		"hidden_information": [
			Copy.t(Copy.CATALOG_FOG_SITES),
			Copy.t(Copy.CATALOG_NO_FOG_MAP),
		],
		"commands": command_help(),
	}


static func section(rules: Dictionary, name: String) -> Dictionary:
	var key := name.strip_edges().to_lower()
	if key.is_empty() or key == "index":
		return index()
	if key == "all":
		return {
			"error": Copy.t(Copy.CATALOG_TOO_LARGE),
			"index": index(),
		}
	match key:
		"guide", "help":
			return play_guide()
		"globals":
			return {"globals": JsonUtil.to_json(rules.get("globals", {})), "notes": _global_notes()}
		"buildings":
			return {"buildings": JsonUtil.to_json(rules.get("buildings", {})), "shapes": JsonUtil.to_json(rules.get("shapes", {}))}
		"monsters":
			return {"monsters": _unit_map(rules.get("monsters", {}))}
		"heroes":
			return {"heroes": _unit_map(rules.get("heroes", {}))}
		"camp_monsters":
			return {"camp_monsters": _unit_map(rules.get("camp_monsters", {}))}
		"blueprints":
			return {"blueprints": _blueprint_brief_map(rules)}
		"relics", "gifts":
			return {"relics": _relic_brief_map(rules)}
		"camps":
			return {"camps": _camp_brief_map(rules)}
		"ruins":
			return {"ruins": _ruin_map(rules)}
		"commands":
			return {"commands": command_help()}
		_:
			return {"error": Copy.t(Copy.CATALOG_UNKNOWN_SECTION), "index": index()}


static func index() -> Dictionary:
	return {
		"sections": ["guide", "globals", "buildings", "monsters", "heroes", "camp_monsters", "blueprints", "relics", "camps", "ruins", "commands"],
		"hint": Copy.t(Copy.CATALOG_SECTION_HINT),
	}


static func full(rules: Dictionary) -> Dictionary:
	return {
		"version": str(rules.get("version", "")),
		"guide": play_guide(),
		"globals": JsonUtil.to_json(rules.get("globals", {})),
		"global_notes": _global_notes(),
		"buildings": JsonUtil.to_json(rules.get("buildings", {})),
		"shapes": JsonUtil.to_json(rules.get("shapes", {})),
		"monsters": _unit_map(rules.get("monsters", {})),
		"heroes": _unit_map(rules.get("heroes", {})),
		"camp_monsters": _unit_map(rules.get("camp_monsters", {})),
		"blueprints": _blueprint_map(rules),
		"relics": _relic_map(rules),
		"camps": _camp_map(rules),
		"ruins": _ruin_map(rules),
		"deploy": JsonUtil.to_json(rules.get("deploy", {})),
	}


static func _unit_map(defs: Dictionary) -> Dictionary:
	var out := {}
	for id in defs:
		out[str(id)] = unit_card(defs[id], str(id))
	return out


static func _blueprint_map(rules: Dictionary) -> Dictionary:
	var out := {}
	for id in rules.get("blueprints", {}):
		out[str(id)] = blueprint_card(rules, str(id))
	return out


static func _blueprint_brief_map(rules: Dictionary) -> Dictionary:
	var out := {}
	for id in rules.get("blueprints", {}):
		var card := blueprint_card(rules, str(id))
		out[str(id)] = {
			"name": card.name,
			"cost": card.cost,
			"work": card.work,
			"shape": card.shape_dims,
			"grants": card.grants_text,
			"labor": card.total_labor,
			"summary": card.summary,
		}
	return out


static func _relic_map(rules: Dictionary) -> Dictionary:
	var out := {}
	for id in rules.get("relics", {}):
		out[str(id)] = relic_card(rules, str(id))
	return out


static func _relic_brief_map(rules: Dictionary) -> Dictionary:
	var out := {}
	for id in rules.get("relics", {}):
		var card := relic_card(rules, str(id))
		var row := {"name": card.name, "pool": card.pool, "desc": card.desc}
		if card.has("tip"):
			row.tip = card.tip
		out[str(id)] = row
	return out


static func _camp_map(rules: Dictionary) -> Dictionary:
	var out := {}
	for id in rules.get("camps", {}):
		out[str(id)] = camp_card(rules, str(id))
	return out


static func _camp_brief_map(rules: Dictionary) -> Dictionary:
	var out := {}
	for id in rules.get("camps", {}):
		var card := camp_card(rules, str(id))
		var enemies: Array = []
		for enemy in card.enemies:
			enemies.append(Copy.t(Copy.CATALOG_ENEMY_LINE) % [enemy.name, enemy.hp, enemy.attack, enemy.armor])
		out[str(id)] = {
			"name": card.name,
			"tier": card.tier,
			"enemies": enemies,
			"relic": str(card.relic.get("name", "")),
			"relic_desc": str(card.relic.get("desc", "")),
		}
	return out


static func _ruin_map(rules: Dictionary) -> Dictionary:
	var out := {}
	for id in rules.get("ruins", {}):
		out[str(id)] = ruin_card(rules, str(id))
	return out


static func _plain_lines(lines: Array) -> Array:
	var out: Array = []
	for line in lines:
		out.append(Resources.plain(str(line)))
	return out


static func _global_notes() -> Array:
	return [
		Copy.t(Copy.CATALOG_MAP_RULES),
		Copy.t(Copy.CATALOG_START_RULES),
		Copy.t(Copy.CATALOG_MINE_RULES),
		Copy.t(Copy.CATALOG_EVENT_RULES),
		Copy.t(Copy.CATALOG_RECOVERY_RULES),
	]
