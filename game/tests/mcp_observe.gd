extends SceneTree
## Compact observation keeps decision text, hides unrevealed intel, and stays small.

const Session = preload("res://app/session.gd")
const Observe = preload("res://mcp/observe.gd")
const Catalog = preload("res://mcp/catalog.gd")

var failures := 0
var checks := 0


func _initialize() -> void:
	var rules: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	_check(rules is Dictionary, "rules.json missing")
	var session = Session.new(rules, 19)
	var obs: Dictionary = Observe.build(session, rules)
	_check(str(obs.phase) == "pick_gift", "opening phase is pick_gift")
	_check(obs.choices.size() == 3, "three gift cards")
	for card in obs.choices:
		_check(not str(card.name).is_empty(), "gift has name")
		_check(not str(card.desc).is_empty(), "gift has desc")
		_check(card.has("tip"), "gift has UI tip")
	_check(str(obs.do).find("赠礼") >= 0, "gift instruction")
	_check(obs.map.sites.size() > 0, "sites listed")
	_check(not obs.map.has("terrain"), "default observe omits full terrain")
	_check(obs.map.has("dug") and obs.map.dug.size() > 0, "default observe lists dug cells")
	_check(obs.map.has("start") and obs.map.start.size() == 4, "default observe includes start area")
	_check(obs.units.size() == 1 and str(obs.units[0].name) == "哥布林", "starting goblins grouped")
	_check(str(obs.units[0].status) == "可用", "starting goblins show available status")
	var saw_unusable := false
	var saw_usable := false
	for ore in obs.map.ore:
		_check(ore.has("at") and ore.has("usable") and ore.has("dug"), "ore cells include usability")
		if bool(ore.usable):
			saw_usable = true
		elif bool(ore.dug) and not bool(ore.usable):
			saw_unusable = true
	_check(saw_usable, "start ore is usable")
	_check(saw_unusable, "disconnected dug ore is marked unusable")
	for site in obs.map.sites:
		_check(str(site.mark) == "?", "opening sites stay hidden")
		_check(not site.has("kind"), "hidden site has no kind")
		_check(not site.has("summary"), "hidden site has no summary")
	_check(JSON.stringify(obs).length() < 5000, "opening observe stays compact")

	var hidden_id := str(obs.map.sites[0].id)
	var hidden: Dictionary = Observe.inspect(session, rules, {"kind": "site", "id": hidden_id})
	_check(str(hidden.title).find("未知") >= 0, "inspect hidden site stays vague")
	_check(not hidden.has("kind"), "inspect hidden site has no kind")

	var mapped: Dictionary = Observe.inspect(session, rules, {"kind": "map"})
	_check(mapped.terrain.size() == 48, "inspect map has terrain rows")
	_check(str(mapped.terrain[0]).length() == 48, "terrain row width")
	_check(mapped.has("dug"), "inspect map keeps dug cells")

	var gift_id := str(obs.choices[0].id)
	var pick: Dictionary = session.dispatch({"op": "pick_gift", "id": gift_id, "revision": session.view().revision})
	_check(pick.ok, "pick gift")
	obs = Observe.build(session, rules)
	_check(str(obs.phase) == "pick_blueprints", "then pick blueprints")
	_check(obs.choices.size() == 4, "four annual blueprints")
	_check(obs.relics.size() == 1 and not str(obs.relics[0].status).is_empty(), "owned gift shows status")
	for card in obs.choices:
		_check(not str(card.name).is_empty() and not str(card.grants).is_empty(), "blueprint card text")
		_check(card.units.size() > 0, "blueprint shows granted monsters")
		for line in card.units:
			var text := str(line)
			if text.find("史莱姆") >= 0:
				_check(text.find("护甲") >= 0, "slime blueprint shows corrode text")
			if text.find("蝙蝠群") >= 0:
				_check(text.find("最低护甲") >= 0, "bat blueprint shows targeting text")

	var ids: Array = [str(obs.choices[0].id), str(obs.choices[1].id)]
	var pick_bp: Dictionary = session.dispatch({"op": "pick_blueprints", "ids": ids, "revision": session.view().revision})
	_check(pick_bp.ok, "pick blueprints")
	obs = Observe.build(session, rules)
	_check(str(obs.phase) == "manage", "then manage")
	var hidden_before := {}
	for site in obs.map.sites:
		if str(site.id) == "SITE_02":
			hidden_before = site
			break
	_check(str(hidden_before.get("mark", "")) == "?", "SITE_02 starts hidden")
	_check(session.dispatch({"op": "debug_units", "type": "GOBLIN", "count": 8, "revision": session.view().revision}).ok, "add diggers")
	for cell in [Vector2i(19, 20), Vector2i(18, 20), Vector2i(17, 20), Vector2i(17, 19), Vector2i(17, 18), Vector2i(16, 18), Vector2i(16, 17), Vector2i(16, 16)]:
		_check(session.dispatch({"op": "dig", "a": cell, "b": cell, "revision": session.view().revision}).ok, "dig toward SITE_02")
	_check(session.dispatch({"op": "end", "revision": session.view().revision}).ok, "finish corridor month")
	obs = Observe.build(session, rules)
	var revealed := {}
	for site in obs.map.sites:
		if str(site.id) == "SITE_02":
			revealed = site
			break
	_check(str(revealed.get("mark", "?")) != "?", "SITE_02 revealed after digging to its edge")
	_check(revealed.has("kind") and revealed.has("summary"), "revealed site shows player intel")
	var revealed_inspect: Dictionary = Observe.inspect(session, rules, {"kind": "site", "id": "SITE_02"})
	_check(revealed_inspect.has("kind") and revealed_inspect.has("detail"), "inspect revealed site has detail")
	_check(obs.has("places") and obs.places.mines.size() > 0, "manage observe includes legal mine placements")
	_check(obs.now.has("debug_gold"), "manage lists cheat commands")
	var places: Dictionary = Observe.inspect(session, rules, {"kind": "places"})
	_check(places.mines.size() > 0, "inspect places returns mine anchors")

	var mine: Dictionary = obs.places.mines[0]
	var built: Dictionary = session.dispatch({
		"op": "build", "type": "MINE", "shape": str(mine.shape),
		"anchor": Vector2i(int(mine.anchor[0]), int(mine.anchor[1])),
		"rotation": int(mine.rotation), "mirror": bool(mine.mirror),
		"revision": session.view().revision,
	})
	_check(built.ok, "build mine from placement hint")
	obs = Observe.build(session, rules)
	_check(obs.orders.size() > 0 and str(obs.orders[0].title) == "金矿", "mine order titled 金矿")

	var mine_id := int(obs.orders[0].id)
	_check(session.dispatch({"op": "debug_build", "type": "MINE", "shape": str(mine.shape),
		"anchor": Vector2i(int(mine.anchor[0]), int(mine.anchor[1])),
		"rotation": int(mine.rotation), "mirror": bool(mine.mirror),
		"revision": session.view().revision}).ok == false, "queued mine blocks overlapping debug_build")
	_check(session.dispatch({"op": "cancel", "id": mine_id, "revision": session.view().revision}).ok, "cancel queued mine")
	_check(session.dispatch({"op": "debug_build", "type": "MINE", "shape": str(mine.shape),
		"anchor": Vector2i(int(mine.anchor[0]), int(mine.anchor[1])),
		"rotation": int(mine.rotation), "mirror": bool(mine.mirror),
		"revision": session.view().revision}).ok, "debug_build completes mine")
	obs = Observe.build(session, rules)
	var built_mine := {}
	for building in obs.buildings:
		if str(building.name) == "金矿":
			built_mine = building
			break
	_check(not built_mine.is_empty(), "completed mine listed")
	_check(session.dispatch({"op": "set_labor", "id": int(built_mine.id), "labor": 3, "revision": session.view().revision}).ok, "set mine labor")
	for cell in session.view().buildings.filter(func(b): return int(b.id) == int(built_mine.id))[0].cells:
		session._state.ore[cell] = 0
	obs = Observe.build(session, rules)
	var depleted := {}
	for building in obs.buildings:
		if int(building.id) == int(built_mine.id):
			depleted = building
			break
	_check(bool(depleted.get("depleted", false)), "depleted mine flagged")
	_check(int(depleted.get("labor", -1)) == 0, "depleted mine uses 0 labor")
	_check(str(depleted.get("text", "")).find("已采空") >= 0, "depleted mine text says exhausted")
	_check(not session.dispatch({"op": "set_labor", "id": int(built_mine.id), "labor": 3, "revision": session.view().revision}).ok,
		"depleted mine rejects labor assignment")
	var inspected_mine: Dictionary = Observe.inspect(session, rules, {"kind": "building", "id": int(built_mine.id)})
	_check(str(inspected_mine.lines[0]).find("已采空") >= 0, "inspect depleted mine matches UI")

	var gold_before := int(session.view().gold)
	var cheated: Dictionary = session.dispatch({"op": "debug_gold", "amount": 50, "revision": session.view().revision})
	_check(cheated.ok and int(session.view().gold) == gold_before + 50, "session accepts debug_gold")

	_check(session.dispatch({"op": "debug_units", "type": "TROLL", "count": 3, "revision": session.view().revision}).ok, "add trolls")
	_check(session.dispatch({"op": "debug_date", "year": 1, "month": 12, "revision": session.view().revision}).ok, "jump to December")
	_check(session.dispatch({"op": "end", "revision": session.view().revision}).ok, "end December")
	_check(str(session.view().phase) == "prepare", "enter prepare")
	obs = Observe.build(session, rules)
	_check(obs.has("oracle") and not obs.oracle.has("key"), "prepare oracle omits internal key")
	_check(not str(obs.oracle.get("title", "")).is_empty(), "prepare oracle keeps title")
	var pred: Dictionary = session.predict()
	_check(not str(pred.get("key", "")).is_empty(), "predict still returns key")

	var squad: Array = []
	for unit in session.view().units:
		if str(unit.type) == "TROLL":
			squad.append(int(unit.id))
	_check(session.dispatch({"op": "formation", "squads": [squad], "revision": session.view().revision}).ok, "set formation")
	_check(session.dispatch({"op": "fight", "revision": session.view().revision}).ok, "fight year defense")
	obs = Observe.build(session, rules)
	_check(str(obs.phase) == "report", "enter report")
	_check(obs.report.has("encounters") and obs.report.encounters.size() > 0, "year report includes battle summary")
	_check(str(obs.report.note).find("疗养") >= 0, "year report includes recovery note")
	if str(session.view().ending) == "continue":
		_check(session.dispatch({"op": "next_year", "revision": session.view().revision}).ok, "next year")
		obs = Observe.build(session, rules)
		var recovering := false
		for group in obs.units:
			if str(group.status).find("疗养") >= 0:
				recovering = true
		_check(recovering, "year-2 units show recovery status")
		_check(str(obs.get("labor_note", "")).find("疗养") >= 0, "year-2 labor note explains recovery")
		var recovered_id := -1
		for unit in session.view().units:
			if unit.has("recover_until"):
				recovered_id = int(unit.id)
				break
		if recovered_id > 0:
			var inspected: Dictionary = Observe.inspect(session, rules, {"kind": "unit", "id": recovered_id})
			_check(inspected.has("recover_until") and str(inspected.status).find("疗养") >= 0, "inspect unit shows recovery")

	var catalog: Dictionary = Catalog.section(rules, "monsters")
	_check(catalog.monsters.has("SLIME"), "catalog slime")
	_check(str(catalog.monsters.SLIME.ability_effect).find("护甲") >= 0, "slime hover effect")
	var blocked: Dictionary = Catalog.section(rules, "all")
	_check(blocked.has("error"), "catalog all is refused")
	var help: Dictionary = Catalog.play_guide()
	var has_cheat := false
	for cmd in help.commands:
		if str(cmd.op) == "debug_gold":
			has_cheat = true
	_check(has_cheat, "help lists cheat commands")

	print("MCP observe: %d checks, %d failures, opening_chars=%d" % [checks, failures, JSON.stringify(Observe.build(Session.new(rules, 19), rules)).length()])
	quit(0 if failures == 0 else 1)


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)
