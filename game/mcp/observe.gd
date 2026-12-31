extends RefCounted
## Compact player observation for small context windows.
const Copy = preload("res://copy.gd")
## Full hover text and map details are fetched with inspect().

const JsonUtil = preload("res://mcp/json_util.gd")
const Catalog = preload("res://mcp/catalog.gd")
const Events = preload("res://domain/world/events.gd")
const Mining = preload("res://domain/world/mining.gd")
const Army = preload("res://domain/army/army.gd")
const Month = preload("res://domain/economy/month.gd")
const Gifts = preload("res://domain/campaign/gifts.gd")
const Layout = preload("res://domain/world/layout.gd")


static func build(session, rules: Dictionary) -> Dictionary:
	var view: Dictionary = session.view()
	var extra_cap := Army.deploy_cap_bonus(view.get("relics", []), rules)
	var limit: Dictionary = Army.deploy_limit(rules, int(view.year), extra_cap)
	var forecast: Dictionary = view.get("forecast", {})
	var observation := {
		"revision": int(view.revision),
		"phase": str(view.phase),
		"year": int(view.year),
		"month": int(view.month),
		"gold": int(view.gold),
		"labor": int(view.get("labor", 0)),
		"hud": Copy.t(Copy.OBSERVE_HUD_LINE) % [
			int(view.gold), int(view.get("labor", 0)), int(forecast.get("production", 0)),
			int(forecast.get("available", 0)),
			int(forecast.get("available", 0)) - int(forecast.get("spent", 0)),
		],
		"do": _do_now(view, rules, limit),
		"now": _available_commands(view),
		"units": _unit_groups(view, rules),
		"buildings": _buildings(view, rules),
		"orders": _orders(view, rules),
		"relics": _owned_relics(view, rules),
		"blueprints": _owned_blueprints(view, rules),
		"mine_shapes": JsonUtil.to_json(view.get("mine_shapes", [])),
		"map": _map(view, rules),
		"look": Copy.t(Copy.OBSERVE_LOOK_INSPECT),
	}
	var labor_note := _labor_note(view)
	if not labor_note.is_empty():
		observation.labor_note = labor_note
	var mine_notice := _mine_notice_text(forecast.get("mine_notices", []))
	if not mine_notice.is_empty():
		observation.mine_notice = mine_notice
	var last_notice := _mine_notice_text(view.get("last", {}).get("mine_notices", []))
	if not last_notice.is_empty():
		observation.last_mine_notice = last_notice
	if str(view.phase) == "manage":
		observation.places = _places(session, view, rules)
	if str(view.phase) == "pick_gift":
		observation.choices = _gift_choices(view, rules)
	elif str(view.phase) == "pick_blueprints":
		observation.choices = _blueprint_choices(view, rules)
		var loan_paid := int(view.get("last_loan_repaid", 0))
		if loan_paid > 0:
			observation.loan = Copy.t(Copy.OBSERVE_LOAN_PAID) % loan_paid
	if not view.get("hero_lineup", {}).is_empty():
		observation.heroes = _hero_brief(view, rules, limit)
	if str(view.phase) == "prepare":
		var pred: Dictionary = session.predict()
		observation.oracle = {
			"title": str(pred.get("title", "")),
			"summary": str(pred.get("summary", "")),
			"won": bool(pred.get("won", false)),
			"look": Copy.t(Copy.OBSERVE_LOOK_PREDICT),
		}
	if str(view.phase) == "report":
		observation.report = _year_report(view)
		observation.ending = str(view.get("ending", ""))
	if view.get("squads", []) != []:
		observation.squads = JsonUtil.to_json(view.squads)
	return observation


static func inspect(session, rules: Dictionary, params: Dictionary) -> Dictionary:
	var view: Dictionary = session.view()
	var kind := str(params.get("kind", params.get("what", ""))).strip_edges().to_lower()
	match kind:
		"map":
			return _map(view, rules, true)
		"cell":
			return _inspect_cell(view, rules, params)
		"site":
			return _inspect_site(view, rules, str(params.get("id", params.get("site_id", ""))))
		"unit":
			return _inspect_unit(view, rules, params)
		"building":
			return _inspect_building(view, rules, JsonUtil.as_int(params.get("id", -1), -1))
		"blueprint":
			return _inspect_blueprint(view, rules, params)
		"relic":
			var relic := Catalog.relic_card(rules, str(params.get("id", "")))
			if view.get("relics", []).has(str(params.get("id", ""))):
				relic.status = Gifts.relic_status_text(view, rules, str(params.get("id", "")))
			return relic
		"forecast":
			return _inspect_forecast(view)
		"heroes":
			return _hero_detail(view, rules)
		"places":
			return _places(session, view, rules, 12)
		_:
			return {
				"error": Copy.t(Copy.OBSERVE_KIND_REQUIRED),
				"kinds": ["map", "cell", "site", "unit", "building", "blueprint", "relic", "forecast", "heroes", "places"],
			}


static func _do_now(view: Dictionary, rules: Dictionary, limit: Dictionary) -> String:
	match str(view.phase):
		"pick_gift":
			return Copy.t(Copy.OBSERVE_DO_PICK_GIFT)
		"pick_blueprints":
			return Copy.t(Copy.OBSERVE_DO_PICK_BLUEPRINTS)
		"manage":
			var text := Copy.t(Copy.OBSERVE_DO_MANAGE)
			if int(view.month) >= int(rules.globals.WARNING_MONTH):
				text += Copy.t(Copy.OBSERVE_MONTHS_TO_INVASION) % (int(rules.globals.MONTHS_YEAR) - int(view.month) + 1)
			if int(view.month) > int(rules.globals.get("CAMP_MAX_MONTH", 10)):
				text += Copy.t(Copy.OBSERVE_CAMP_LOCKED_MONTHS)
			return text
		"prepare":
			return Copy.t(Copy.OBSERVE_DO_PREPARE) % [
				int(limit.squads), int(limit.get("population", limit.command)),
			]
		"report":
			if str(view.get("ending", "")) == "continue":
				return Copy.t(Copy.OBSERVE_DO_NEXT_YEAR)
			if str(view.get("ending", "")) == "victory":
				return Copy.t(Copy.OBSERVE_DO_VICTORY)
			return Copy.t(Copy.OBSERVE_DO_DEFEAT)
		_:
			return str(view.phase)


static func _gift_choices(view: Dictionary, rules: Dictionary) -> Array:
	var out: Array = []
	for gid in view.get("gift_offers", []):
		var card := Catalog.relic_card(rules, str(gid))
		out.append({
			"id": card.id,
			"name": card.name,
			"desc": card.desc,
			"tip": str(card.get("tip", "")),
		})
	return out


static func _blueprint_choices(view: Dictionary, rules: Dictionary) -> Array:
	var out: Array = []
	for bp_id in view.get("annual_offers", []):
		out.append(_blueprint_brief(rules, str(bp_id)))
	return out


static func _blueprint_brief(rules: Dictionary, bp_id: String) -> Dictionary:
	var card := Catalog.blueprint_card(rules, bp_id)
	var units: Array = []
	for unit in card.grant_units:
		var line := Copy.t(Copy.OBSERVE_UNIT_GROUP) % [
			unit.name, int(unit.count), int(unit.hp), int(unit.attack), int(unit.armor), int(unit.population),
		]
		var target := str(unit.get("ability_target", ""))
		var effect := str(unit.get("ability_effect", ""))
		if not target.is_empty() and target != Copy.t(Copy.OBSERVE_TARGET_FRONT):
			line += " · " + target
		if not effect.is_empty():
			line += " · " + effect
		units.append(line)
	return {
		"id": card.id,
		"name": card.name,
		"cost": card.cost,
		"work": card.work,
		"shape": card.shape_dims,
		"grants": card.grants_text,
		"units": units,
		"labor": card.total_labor,
	}


static func _mine_notice_text(notices: Array) -> String:
	var depleted_count := 0
	for notice in notices:
		if bool(notice.get("depleted_now", false)):
			depleted_count += 1
	if depleted_count == 1:
		return Copy.t(Copy.MINE_DEPLETED)
	if depleted_count > 1:
		return Copy.t(Copy.MINES_DEPLETED) % depleted_count
	return ""


static func _labor_note(view: Dictionary) -> String:
	var year := int(view.year)
	var month := int(view.month)
	var recovering := 0
	var waiting := 0
	for unit in view.get("units", []):
		if not Month.is_unit_available(unit, year, month):
			recovering += 1
		elif not Month.is_unit_working(unit, year, month):
			waiting += 1
	var parts: Array = []
	if recovering > 0:
		parts.append(Copy.t(Copy.OBSERVE_RECOVERING_LABOR) % recovering)
	if waiting > 0:
		parts.append(Copy.t(Copy.OBSERVE_NEW_UNIT_LABOR) % waiting)
	return "；".join(parts)


static func _unit_status(unit: Dictionary, year: int, month: int) -> String:
	if not Month.is_unit_available(unit, year, month) and unit.has("recover_until"):
		var until := JsonUtil.cell_array(unit.recover_until)
		return Copy.t(Copy.OBSERVE_RECOVERY_UNTIL) % [int(until[0]), int(until[1])]
	if Month.is_unit_available(unit, year, month) and not Month.is_unit_working(unit, year, month) and unit.has("labor_from"):
		var start := JsonUtil.cell_array(unit.labor_from)
		return Copy.t(Copy.OBSERVE_LABOR_FROM) % [int(start[0]), int(start[1])]
	if Month.is_unit_available(unit, year, month):
		return Copy.t(Copy.AVAILABLE)
	return Copy.t(Copy.UNAVAILABLE)


static func _unit_groups(view: Dictionary, rules: Dictionary) -> Array:
	var groups := {}
	var year := int(view.year)
	var month := int(view.month)
	for unit in view.get("units", []):
		var type_id := str(unit.type)
		var status := _unit_status(unit, year, month)
		var key := "%s|%s" % [type_id, status]
		if not groups.has(key):
			var def: Dictionary = rules.monsters.get(type_id, {})
			groups[key] = {
				"type": type_id,
				"name": str(def.get("name", type_id)),
				"ids": [],
				"available": 0,
				"status": status,
				"text": Copy.t(Copy.OBSERVE_UNIT_CARD) % [
					str(def.get("name", type_id)), int(def.get("hp", 0)), int(def.get("attack", 0)),
					int(def.get("armor", 0)), str(int(def.get("interval_ms", 0)) / 1000.0), status,
				],
			}
		groups[key].ids.append(int(unit.id))
		if Month.is_unit_available(unit, year, month):
			groups[key].available += 1
	var out: Array = []
	for key in groups:
		var row: Dictionary = groups[key]
		row.count = row.ids.size()
		out.append(row)
	return out


static func _buildings(view: Dictionary, rules: Dictionary) -> Array:
	var out: Array = []
	for building in view.get("buildings", []):
		var card := {
			"id": int(building.id),
			"name": _building_name(building, rules),
			"at": JsonUtil.cell_array(building.cells[0]) if not building.get("cells", []).is_empty() else [],
		}
		if str(building.type) == "MINE":
			var rem := Mining.covered_remaining(view.get("ore", {}), building.cells)
			var rep: Dictionary = view.get("forecast", {}).get("mine_reports", {}).get(building.id, {})
			var labor_target := int(building.get("labor_target", 0))
			var actual := int(rep.get("actual", 0))
			var max_labor := int(rep.get("max_labor", Mining.effective_max_labor(view, rules, building.cells)))
			card.ore = rem
			card.labor_target = labor_target
			card.labor = actual
			card.max_labor = max_labor
			card.income = int(rep.get("income", 0))
			card.depleted = rem <= 0
			if rem <= 0:
				card.text = Copy.t(Copy.OBSERVE_MINE_DEPLETED_CARD)
			else:
				card.text = Copy.t(Copy.OBSERVE_MINE_STATUS_CARD) % [
					rem, actual, labor_target, max_labor, int(card.income),
				]
		elif str(building.type) == "BLUEPRINT":
			card.text = Copy.t(Copy.OBSERVE_GARRISON_PREFIX) + Catalog.grants_text(rules, rules.blueprints.get(str(building.get("bp_id", "")), {}).get("grants", []))
		out.append(card)
	return out


static func _building_name(building: Dictionary, rules: Dictionary) -> String:
	if str(building.type) == "BLUEPRINT":
		return str(building.get("name", Copy.t(Copy.MONSTER_BLUEPRINT)))
	if rules.buildings.has(building.type):
		return str(rules.buildings[building.type].name)
	return str(building.type)


static func _order_title(order: Dictionary, rules: Dictionary) -> String:
	if str(order.type) == "DIG" and not order.get("cells", []).is_empty():
		return Copy.t(Copy.OBSERVE_DIG_ORDER) % [order.cells[0].x, order.cells[0].y]
	if str(order.type) == "MINE":
		return Copy.t(Copy.MINE)
	if str(order.type) == "BLUEPRINT":
		return str(order.get("name", Copy.t(Copy.MONSTER_BLUEPRINT)))
	if str(order.type) == "RUIN":
		return str(order.get("name", Copy.t(Copy.RUIN_WORK)))
	if rules.buildings.has(order.type):
		return str(rules.buildings[order.type].name)
	return str(order.get("name", order.get("type", "")))


static func _orders(view: Dictionary, rules: Dictionary) -> Array:
	var out: Array = []
	var forecast: Dictionary = view.get("forecast", {})
	for order in view.get("orders", []):
		var title := _order_title(order, rules)
		var cells: Array = []
		for cell in order.get("cells", []):
			cells.append([int(cell.x), int(cell.y)])
		out.append({
			"id": int(order.id),
			"title": title,
			"status": "%d/%d +%d" % [int(order.progress), int(order.work), int(forecast.get("assigned", {}).get(order.id, 0))],
			"cells": cells,
		})
	return out


static func _owned_blueprints(view: Dictionary, rules: Dictionary) -> Array:
	var out: Array = []
	for item in view.get("owned_blueprints", []):
		var brief := _blueprint_brief(rules, str(item.get("bp_id", item.get("id", ""))))
		brief.uid = int(item.get("uid", -1))
		brief.status = str(item.get("status", ""))
		out.append(brief)
	return out


static func _owned_relics(view: Dictionary, rules: Dictionary) -> Array:
	var out: Array = []
	for rid in view.get("relics", []):
		var card := Catalog.relic_card(rules, str(rid))
		out.append({
			"id": card.id,
			"name": card.name,
			"desc": card.desc,
			"status": Gifts.relic_status_text(view, rules, str(rid)),
		})
	return out


static func _map(view: Dictionary, rules: Dictionary, detailed := false) -> Dictionary:
	var width := int(rules.globals.MAP_W)
	var height := int(rules.globals.MAP_H)
	var sites: Array = []
	for site in view.get("sites", []):
		if bool(site.get("resolved", false)):
			continue
		var anchor := JsonUtil.cell_array(site.get("anchor", Vector2i.ZERO))
		var card := {"id": str(site.get("id", "")), "at": anchor, "mark": "?"}
		if Events.is_intel_visible(site):
			card.mark = str(site.get("mark", "!"))
			card.kind = str(site.get("kind", ""))
			card.name = str(site.get("name", ""))
			card.connected = bool(site.get("connected", false))
			card.summary = "；".join(_site_lines(site, rules))
		sites.append(card)
	var roads: Dictionary = view.get("roads", {})
	if roads.is_empty():
		roads = Layout.roads(view.get("dug", {}), view.get("buildings", []), view.get("orders", []))
	var dug: Array = []
	for cell in view.get("dug", {}):
		dug.append(JsonUtil.cell_array(cell))
	dug.sort_custom(func(a: Array, b: Array) -> bool:
		return a[0] < b[0] if a[1] == b[1] else a[1] < b[1]
	)
	var ore: Array = []
	for cell in view.get("ore", {}):
		var dug_here: bool = view.get("dug", {}).has(cell)
		var connected: bool = roads.has(cell) or Layout.adjacent(cell, roads)
		ore.append({
			"at": [cell.x, cell.y],
			"rem": int(view.ore[cell]),
			"dug": dug_here,
			"usable": dug_here and connected and int(view.ore[cell]) > 0,
		})
	ore.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.at[0] < b.at[0] if a.at[1] == b.at[1] else a.at[1] < b.at[1]
	)
	var out := {
		"core": [int(rules.globals.CORE_X), int(rules.globals.CORE_Y)],
		"start": [
			int(rules.globals.START_DUG_X), int(rules.globals.START_DUG_Y),
			int(rules.globals.START_DUG_W), int(rules.globals.START_DUG_H),
		],
		"legend": Copy.t(Copy.OBSERVE_MAP_LEGEND_USABLE),
		"dug": dug,
		"sites": sites,
		"ore": ore,
	}
	if detailed:
		var rows: Array = []
		for y in height:
			var terrain_row := ""
			for x in width:
				terrain_row += str(int(view.get("terrain", {}).get(Vector2i(x, y), 1)))
			rows.append(terrain_row)
		out.terrain = rows
		out.size = [width, height]
		out.legend = Copy.t(Copy.OBSERVE_MAP_LEGEND_TERRAIN)
	else:
		out.note = Copy.t(Copy.OBSERVE_MAP_NOTE)
	return out


static func _site_lines(site: Dictionary, rules: Dictionary) -> Array:
	var band_cn: String = str(Catalog.BAND_CN.get(str(site.get("band", "")), ""))
	var conn_text := Copy.t(Copy.CONNECTED) if bool(site.get("connected", false)) else Copy.t(Copy.DISCONNECTED)
	var lines: Array = ["%s · %s" % [band_cn, conn_text]]
	var payload: Dictionary = site.get("payload", {})
	match str(site.get("kind", "")):
		"SHOP":
			var rnames: Array = []
			for rid in payload.get("relics", []):
				rnames.append(str(rules.relics.get(str(rid), {}).get("name", str(rid))))
			var bp_name := str(rules.blueprints.get(str(payload.get("blueprint_id", "")), {}).get("name", ""))
			lines.append(Copy.t(Copy.OBSERVE_SHOP_RELICS) + "、".join(rnames))
			lines.append(Copy.t(Copy.OBSERVE_SHOP_BLUEPRINT) + bp_name)
		"RUIN":
			lines.append(Copy.t(Copy.OBSERVE_RUIN_REWARDS) % [
				str(rules.relics.get(str(payload.get("relic_id", "")), {}).get("name", "")),
				str(rules.blueprints.get(str(payload.get("blueprint_id", "")), {}).get("name", "")),
			])
		"CAMP":
			var relic_name := str(rules.relics.get(str(payload.get("relic_id", "")), {}).get("name", ""))
			var counts := {}
			for kind in payload.get("garrison", []):
				var enemy_name := str(rules.get("camp_monsters", {}).get(str(kind), {}).get("name", kind))
				counts[enemy_name] = int(counts.get(enemy_name, 0)) + 1
			var parts: Array = []
			for enemy_name in counts:
				parts.append("%s×%d" % [enemy_name, int(counts[enemy_name])])
			lines.append(Copy.t(Copy.OBSERVE_CAMP_REWARD) % ["、".join(parts), relic_name])
	return lines


static func _inspect_cell(view: Dictionary, rules: Dictionary, params: Dictionary) -> Dictionary:
	var cell := JsonUtil.as_cell(params.get("at", params.get("cell", [])))
	var width := int(rules.globals.MAP_W)
	var height := int(rules.globals.MAP_H)
	if cell.x < 0 or cell.y < 0 or cell.x >= width or cell.y >= height:
		return {"error": Copy.t(Copy.OBSERVE_CELL_OUT_OF_MAP)}
	var terrain := int(view.get("terrain", {}).get(cell, 1))
	var out := {
		"at": [cell.x, cell.y],
		"terrain": str(Catalog.TERRAIN_CN.get(terrain, terrain)),
		"dug": view.get("dug", {}).has(cell),
		"road": view.get("roads", {}).has(cell),
	}
	if view.get("ore", {}).has(cell):
		var rem := int(view.ore[cell])
		out.ore = rem
		out.ore_text = Copy.t(Copy.MAIN_ORE_REMAINING) % rem if rem > 0 else Copy.t(Copy.MAIN_ORE_CELL_DEPLETED)
	if not out.dug:
		out.dig_text = Copy.t(Copy.OBSERVE_CANNOT_DIG) if terrain == 0 else Copy.t(Copy.OBSERVE_DIG_WORK) % terrain
	for site in view.get("sites", []):
		if not bool(site.get("resolved", false)) and cell in site.get("cells", []):
			out.site = _inspect_site(view, rules, str(site.id))
			break
	for building in view.get("buildings", []):
		if cell in building.get("cells", []):
			out.building = {"id": int(building.id), "name": _building_name(building, rules)}
			break
	return out


static func _inspect_site(view: Dictionary, rules: Dictionary, site_id: String) -> Dictionary:
	var site := Events.find_site(view, site_id)
	if site.is_empty() or bool(site.get("resolved", false)):
		return {"error": Copy.t(Copy.OBSERVE_SITE_GONE)}
	if not Events.is_intel_visible(site):
		return {
			"id": site_id,
			"title": Copy.t(Copy.MAIN_UNKNOWN_SITE),
			"at": JsonUtil.cell_array(site.get("anchor", Vector2i.ZERO)),
			"lines": [Copy.t(Copy.MAIN_SITE_PROTECTED), Copy.t(Copy.MAIN_SITE_REVEAL_RULE)],
		}
	return {
		"id": site_id,
		"name": str(site.get("name", "")),
		"kind": str(site.get("kind", "")),
		"connected": bool(site.get("connected", false)),
		"lines": _site_lines(site, rules),
		"detail": _site_detail(site, rules, view),
	}


static func _site_detail(site: Dictionary, rules: Dictionary, view: Dictionary) -> Dictionary:
	var payload: Dictionary = site.get("payload", {})
	match str(site.get("kind", "")):
		"SHOP":
			var goods: Array = []
			for rid in payload.get("relics", []):
				var relic := Catalog.relic_card(rules, str(rid))
				goods.append({"id": relic.id, "name": relic.name, "desc": relic.desc, "cost": 80, "owned": view.get("relics", []).has(str(rid))})
			return {
				"prompt": Copy.t(Copy.OBSERVE_SHOP_LIMIT),
				"relics": goods,
				"blueprint": _blueprint_brief(rules, str(payload.get("blueprint_id", ""))),
			}
		"RUIN":
			var relic := Catalog.relic_card(rules, str(payload.get("relic_id", "")))
			return {
				"explore": {"cost": 40, "work": 10, "relic": {"id": relic.id, "name": relic.name, "desc": relic.desc}},
				"dismantle": {"cost": 0, "work": 10, "blueprint": _blueprint_brief(rules, str(payload.get("blueprint_id", "")))},
			}
		"CAMP":
			var camp := Catalog.camp_card(rules, str(payload.get("camp_id", "")))
			var enemies: Array = []
			for enemy in camp.enemies:
				enemies.append(Copy.t(Copy.CATALOG_ENEMY_LINE) % [enemy.name, enemy.hp, enemy.attack, enemy.armor])
			return {"enemies": enemies, "relic": camp.relic}
	return {}


static func _inspect_unit(view: Dictionary, rules: Dictionary, params: Dictionary) -> Dictionary:
	var unit_id := JsonUtil.as_int(params.get("id", -1), -1)
	var type_id := str(params.get("type", ""))
	if unit_id > 0:
		for unit in view.get("units", []):
			if int(unit.id) == unit_id:
				type_id = str(unit.type)
				var card := Catalog.unit_card(rules.monsters.get(type_id, {}), type_id)
				card.unit_id = unit_id
				card.available = Month.is_unit_available(unit, int(view.year), int(view.month))
				card.working = Month.is_unit_working(unit, int(view.year), int(view.month))
				card.status = _unit_status(unit, int(view.year), int(view.month))
				if unit.has("recover_until"):
					card.recover_until = JsonUtil.cell_array(unit.recover_until)
				if unit.has("labor_from"):
					card.labor_from = JsonUtil.cell_array(unit.labor_from)
				return card
		return {"error": Copy.t(Copy.UNIT_MISSING)}
	if rules.monsters.has(type_id):
		return Catalog.unit_card(rules.monsters[type_id], type_id)
	if rules.heroes.has(type_id):
		return Catalog.unit_card(rules.heroes[type_id], type_id)
	return {"error": Copy.t(Copy.OBSERVE_UNIT_QUERY_REQUIRED)}


static func _inspect_building(view: Dictionary, rules: Dictionary, building_id: int) -> Dictionary:
	for building in view.get("buildings", []):
		if int(building.id) != building_id:
			continue
		var card := {
			"id": building_id,
			"name": _building_name(building, rules),
			"cells": JsonUtil.cells_json(building.get("cells", [])),
		}
		if str(building.type) == "MINE":
			var rem := Mining.covered_remaining(view.get("ore", {}), building.cells)
			var rep: Dictionary = view.get("forecast", {}).get("mine_reports", {}).get(building.id, {})
			var labor_target := int(building.get("labor_target", 0))
			var actual := int(rep.get("actual", 0))
			var max_labor := int(rep.get("max_labor", Mining.effective_max_labor(view, rules, building.cells)))
			var gold := int(rep.get("income", 0))
			if rem <= 0:
				card.lines = [
					Copy.t(Copy.MAIN_MINE_DEPLETED_DETAIL),
					Copy.t(Copy.OBSERVE_MINE_ZERO_LABOR),
				]
			else:
				card.lines = [
					Copy.t(Copy.OBSERVE_MINE_REMAINING_ASSIGN) % [rem, max_labor],
					Copy.t(Copy.OBSERVE_MINE_LABOR_STATUS) % [labor_target, actual, gold],
				]
			card.depleted = rem <= 0
			card.max_labor = max_labor
		elif str(building.type) == "BLUEPRINT":
			card.lines = [
				Copy.t(Copy.MAIN_GARRISON_LABEL) + Catalog.grants_text(rules, rules.blueprints.get(str(building.get("bp_id", "")), {}).get("grants", [])),
				Copy.t(Copy.MAIN_DEMOLISH_LOSES_MONSTERS),
			]
		return card
	return {"error": Copy.t(Copy.BUILDING_MISSING)}


static func _inspect_blueprint(view: Dictionary, rules: Dictionary, params: Dictionary) -> Dictionary:
	var bp_id := str(params.get("id", ""))
	var uid := JsonUtil.as_int(params.get("uid", -1), -1)
	if uid > 0:
		for item in view.get("owned_blueprints", []):
			if int(item.get("uid", -1)) == uid:
				bp_id = str(item.get("bp_id", ""))
				break
	if bp_id.is_empty() or not rules.get("blueprints", {}).has(bp_id):
		return {"error": Copy.t(Copy.BLUEPRINT_MISSING)}
	return Catalog.blueprint_card(rules, bp_id)


static func _inspect_forecast(view: Dictionary) -> Dictionary:
	var forecast: Dictionary = view.get("forecast", {})
	return {
		"income": int(forecast.get("income", 0)),
		"balance": int(forecast.get("balance", 0)),
		"labor": int(forecast.get("labor", 0)),
		"production": int(forecast.get("production", 0)),
		"available": int(forecast.get("available", 0)),
		"spent": int(forecast.get("spent", 0)),
		"completed": JsonUtil.to_json(forecast.get("completed", [])),
		"waiting_for_access": JsonUtil.to_json(forecast.get("waiting_for_access", [])),
		"mine_notices": JsonUtil.to_json(forecast.get("mine_notices", [])),
	}


static func _hero_brief(view: Dictionary, rules: Dictionary, limit: Dictionary) -> Dictionary:
	var names: Array = []
	for kind in view.hero_lineup.get("heroes", []):
		names.append(str(rules.heroes.get(str(kind), {}).get("name", kind)))
	return {
		"name": str(view.hero_lineup.get("name", "")),
		"list": names,
		"limit": Copy.t(Copy.OBSERVE_DEPLOY_LIMIT) % [int(limit.squads), int(limit.get("population", limit.command))],
		"look": Copy.t(Copy.OBSERVE_LOOK_HEROES),
	}


static func _hero_detail(view: Dictionary, rules: Dictionary) -> Dictionary:
	if view.get("hero_lineup", {}).is_empty():
		return {"visible": false, "reason": Copy.t(Copy.OBSERVE_HEROES_HIDDEN)}
	var heroes: Array = []
	for i in view.hero_lineup.get("heroes", []).size():
		var kind := str(view.hero_lineup.heroes[i])
		var hero := Catalog.unit_card(rules.heroes.get(kind, {}), kind)
		heroes.append({
			"slot": i + 1,
			"name": hero.name,
			"stats": hero.stats_text,
			"ability": hero.ability_lines,
		})
	return {"name": str(view.hero_lineup.get("name", "")), "heroes": heroes, "hint": Copy.t(Copy.OBSERVE_HERO_TARGET_HINT)}


static func _year_report(view: Dictionary) -> Dictionary:
	var result: Dictionary = view.get("result", {})
	var titles := {"continue": Copy.t(Copy.OBSERVE_REPORT_HELD), "defeat": Copy.t(Copy.OBSERVE_REPORT_FALLEN), "victory": Copy.t(Copy.OBSERVE_REPORT_VICTORY)}
	var encounters: Array = []
	for row in result.get("encounters", []):
		encounters.append(Copy.t(Copy.OBSERVE_FIGHT_SUMMARY) % [
			float(row.get("duration", 0)) / 1000.0, int(row.get("damage", 0)), int(row.get("remaining", 0)),
		])
	var san_waived := bool(view.get("last_recovery", {}).get("waived", false))
	var note := ""
	match str(view.get("ending", "")):
		"continue":
			note = Copy.t(Copy.OBSERVE_SANATORIUM_NOTE) if san_waived else Copy.t(Copy.OBSERVE_RECOVERY_NOTE)
		"victory":
			note = Copy.t(Copy.OBSERVE_VICTORY_NOTE)
		"defeat":
			note = Copy.t(Copy.OBSERVE_DEFEAT_NOTE) % int(view.year)
	return {
		"title": str(titles.get(str(view.get("ending", "")), "")),
		"won": bool(result.get("won", false)),
		"remaining_hero_hp": int(result.get("remaining", 0)),
		"gold": int(view.gold),
		"labor": int(view.get("labor", 0)),
		"encounters": encounters,
		"note": note,
	}


static func _places(session, view: Dictionary, rules: Dictionary, limit: int = 4) -> Dictionary:
	var mines: Array = []
	var blueprints: Array = []
	if str(view.phase) != "manage":
		return {"mines": mines, "blueprints": blueprints, "note": Copy.t(Copy.OBSERVE_PLACES_MANAGE_ONLY)}
	var dug_cells: Array = view.get("dug", {}).keys()
	for shape in view.get("mine_shapes", []):
		for anchor in dug_cells:
			for mirror in [false, true]:
				for rot in 4:
					var cmd := {
						"op": "build", "type": "MINE", "shape": str(shape),
						"anchor": anchor, "rotation": rot, "mirror": mirror,
						"revision": int(view.revision),
					}
					var prev: Dictionary = session.preview(cmd)
					if prev.ok:
						mines.append({
							"shape": str(shape),
							"anchor": JsonUtil.cell_array(anchor),
							"rotation": rot,
							"mirror": mirror,
							"extractable": int(prev.get("extractable", 0)),
						})
						if mines.size() >= limit:
							break
				if mines.size() >= limit:
					break
			if mines.size() >= limit:
				break
		if mines.size() >= limit:
			break
	for item in view.get("owned_blueprints", []):
		if str(item.get("status", "")) != "available":
			continue
		var found := 0
		for anchor in dug_cells:
			for rot in 4:
				var cmd := {
					"op": "build", "type": "BLUEPRINT", "blueprint_uid": int(item.get("uid", -1)),
					"anchor": anchor, "rotation": rot, "mirror": false,
					"revision": int(view.revision),
				}
				var prev: Dictionary = session.preview(cmd)
				if prev.ok:
					blueprints.append({
						"uid": int(item.get("uid", -1)),
						"name": str(item.get("name", "")),
						"anchor": JsonUtil.cell_array(anchor),
						"rotation": rot,
						"mirror": false,
					})
					found += 1
					if found >= 2 or blueprints.size() >= limit:
						break
			if found >= 2 or blueprints.size() >= limit:
				break
		if blueprints.size() >= limit:
			break
	return {
		"mines": mines,
		"blueprints": blueprints,
		"note": Copy.t(Copy.OBSERVE_PLACES_NOTE),
	}


static func _available_commands(view: Dictionary) -> Array:
	match str(view.phase):
		"pick_gift":
			return ["pick_gift"]
		"pick_blueprints":
			return ["pick_blueprints"]
		"manage":
			return ["dig", "build", "set_labor", "cancel", "reorder", "prioritize", "demolish",
				"shop_buy", "ruin_start", "ruin_pause", "formation", "camp_fight", "end",
				"debug_gold", "debug_units", "debug_blueprint", "debug_relic", "debug_reveal_all",
				"debug_clear_recovery", "debug_date", "debug_build"]
		"prepare":
			return ["formation", "fight", "debug_gold", "debug_units", "debug_clear_recovery"]
		"report":
			var cmds: Array = ["debug_date"]
			if str(view.get("ending", "")) == "continue":
				cmds.push_front("next_year")
			return cmds
		_:
			return []
