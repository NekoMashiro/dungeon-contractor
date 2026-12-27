extends SceneTree
## Exercise v0.0.3 screen transitions, HUD drawing, modals, and overlays end-to-end.
var errors := 0


func _initialize() -> void:
	run.call_deferred()


func expect(ok: bool, description: String) -> void:
	if not ok:
		errors += 1
		push_error(description)


func right_button(control: Control, pos: Vector2, pressed: bool) -> void:
	mouse_button(control, pos, pressed, MOUSE_BUTTON_RIGHT)


func mouse_button(control: Control, pos: Vector2, pressed: bool, button := MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.position = pos
	event.button_index = button
	event.pressed = pressed
	control._gui_input(event)


func right_motion(control: Control, pos: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = pos
	event.button_mask = MOUSE_BUTTON_MASK_RIGHT
	control._gui_input(event)


func _find_mine_placement(ui) -> Dictionary:
	for s in ui.state.mine_shapes:
		for y in range(20, 28):
			for x in range(20, 28):
				for mirror in [false, true]:
					for rot in 4:
						var cmd := {
							"op": "build", "type": "MINE", "shape": s,
							"anchor": Vector2i(x, y), "rotation": rot, "mirror": mirror,
							"revision": ui.state.revision,
						}
						if ui.session.preview(cmd).ok:
							return cmd
	return {}


func _find_bp_placement(ui, uid: int) -> Dictionary:
	for y in range(18, 30):
		for x in range(18, 30):
			for rot in 4:
				var cmd := {
					"op": "build", "type": "BLUEPRINT", "blueprint_uid": uid,
					"anchor": Vector2i(x, y), "rotation": rot, "mirror": false,
					"revision": ui.state.revision,
				}
				if ui.session.preview(cmd).ok:
					return cmd
	return {}


func _shortest_dig_path(v: Dictionary, target_site: Dictionary) -> Array:
	var dirs := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]
	var site_block := {}
	for sa in v.sites:
		if not bool(sa.get("resolved", false)):
			for c in sa.cells:
				site_block[c] = true
	for b in v.get("buildings", []):
		for c in b.cells:
			site_block[c] = true
	for o in v.get("orders", []):
		if str(o.get("type", "")) != "DIG":
			for c in o.cells:
				site_block[c] = true
	var goals := {}
	for c in target_site.cells:
		for d: Vector2i in dirs:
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
		for d: Vector2i in dirs:
			var n: Vector2i = cur + d
			if n.x < 0 or n.x >= 48 or n.y < 0 or n.y >= 48 or dist.has(n) or site_block.has(n):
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
	while not v.roads.has(p):
		if not v.dug.has(p):
			path.push_front(p)
		p = prev[p]
	return path


func run() -> void:
	var ui := preload("res://main.tscn").instantiate()
	root.add_child(ui)
	ui.size = Vector2(1440, 900)
	ui._reset(7)
	await process_frame
	await process_frame

	# 0. Start in Year 1 pick_gift modal (3-pick-1)
	expect(ui.state.phase == "pick_gift" and ui.modal == "pick_gift",
		"Y1 starts in pick_gift modal")
	var gift_offers: Array = ui.state.gift_offers
	expect(gift_offers.size() == 3, "3 opening gift offers displayed")
	var pick_gid := str(gift_offers[0])
	for g in ["GIFT_PICKAXE", "GIFT_TEMP_LABOR", "GIFT_LOAN", "GIFT_COMPASS", "GIFT_SANATORIUM"]:
		if gift_offers.has(g):
			pick_gid = g
			break
	expect(ui.areas.has("gift_select:" + pick_gid) and ui.areas.has("gift_confirm"),
		"gift modal renders card hitboxes and confirm button")
	ui._action("gift_select:" + pick_gid)
	expect(ui.gift_pick == pick_gid, "clicking gift card selects it")
	ui._action("gift_confirm")
	await process_frame

	# 1. Transition cleanly into Year 1 pick_blueprints modal
	expect(ui.state.phase == "pick_blueprints" and ui.modal == "pick_blueprints",
		"after gift confirm transitions to Y1 pick_blueprints modal")
	var offers: Array = ui.state.annual_offers
	expect(offers.size() == 4, "4 annual blueprint offers displayed")
	expect(ui.areas.has("bp_toggle:" + str(offers[0])) and ui.areas.has("bp_confirm"),
		"blueprint modal renders card hitboxes and confirm button")

	# Toggle 2 blueprints and confirm
	ui._action("bp_toggle:" + str(offers[0]))
	ui._action("bp_toggle:" + str(offers[1]))
	expect(ui.blueprint_picks.size() == 2, "two blueprints toggled")
	ui._action("bp_confirm")
	await process_frame
	expect(ui.state.phase == "manage" and ui.modal == "", "confirm exits pick_blueprints into manage")
	expect(ui.state.owned_blueprints.size() == 2, "2 owned blueprints granted")

	# 2. Build palette shows MINE + owned blueprints; test MINE placement & manual labor UI
	ui._action("palette")
	await process_frame
	expect(ui.palette and ui.areas.has("tool:MINE"), "build palette renders MINE card")
	var bp0_uid := int(ui.state.owned_blueprints[0].uid)
	expect(ui.areas.has("tool_bp:%d" % bp0_uid), "build palette renders owned blueprint card")

	var mine_cmd := _find_mine_placement(ui)
	expect(not mine_cmd.is_empty(), "found valid starter mine placement")
	expect(ui._submit(mine_cmd), "queue starter mine")
	ui._action("continue_month") # M1 -> completes 4-work mine with 4 goblin labor
	await process_frame
	var mine_b := {}
	for b in ui.state.buildings:
		if b.type == "MINE":
			mine_b = b
			break
	expect(not mine_b.is_empty(), "mine completed after M1 settlement")

	# Select completed mine and test set_labor button
	ui._press(mine_b.cells[0])
	await process_frame
	expect(not ui.chosen.is_empty() and ui.chosen.id == mine_b.id, "clicking mine selects it")
	expect(ui.areas.has("set_labor:%d:2" % mine_b.id), "mine panel renders 0..3 labor buttons")
	expect(not ui.areas.has("relocate"), "relocate button is removed in v0.0.3")
	ui._action("set_labor:%d:2" % mine_b.id)
	await process_frame
	expect(int(ui.chosen.labor_target) == 2, "set_labor updates chosen mine labor_target")
	var sources: Array = ui.hud._income_sources()
	expect(not sources.is_empty() and int(sources[0][1]) > 0, "active mine reports non-zero income in gold details")
	var mine_tip: Array = ui._building_detail(ui.chosen)
	expect(not ("产 0 {coin}" in str(mine_tip[1])), "active mine hover detail displays real expected gold (>0)")
	var hidden_site_info: Dictionary = ui._site_detail(ui.state.sites[0])
	expect(str(hidden_site_info.title).contains("未知"), "unrevealed site tooltip hides event identity")
	var revealed_mock: Dictionary = ui.state.sites[0].duplicate(true)
	revealed_mock.revealed = true
	revealed_mock.connected = true
	var shown_site_info: Dictionary = ui._site_detail(revealed_mock)
	expect(str(shown_site_info.title) == str(revealed_mock.name), "revealed site tooltip exposes event name and details")

	# 3. Build an owned blueprint, verify BLUEPRINT icon & queue render without error, then cancel & rebuild
	var bp_cmd := _find_bp_placement(ui, bp0_uid)
	expect(not bp_cmd.is_empty(), "found valid blueprint placement")
	var gold_before: int = ui.state.gold
	expect(ui._submit(bp_cmd), "queue blueprint order")
	ui._action("drawer")
	await process_frame
	expect(ui.drawer and ui.state.orders.size() == 1, "engineering drawer renders blueprint order")
	var ord_id := int(ui.state.orders[0].id)
	ui._action("cancel:%d" % ord_id)
	await process_frame
	expect(ui.state.gold == gold_before and ui.state.owned_blueprints[0].status == "available",
		"cancelling blueprint order refunds gold and restores blueprint")

	# Re-queue blueprint and advance month so it completes and grants monsters
	expect(ui._submit(_find_bp_placement(ui, bp0_uid)), "re-queue blueprint order")
	var units_before: int = ui.state.units.size()
	for _m in 4:
		ui._action("continue_month")
		await process_frame
	expect(ui.state.units.size() > units_before, "completed blueprint grants monsters")

	# 4. Gold details & Relics modals + Shop modal preview/buy flow
	ui._action("gold_details")
	await process_frame
	expect(ui.modal == "gold_details", "gold details dialog opens and draws cleanly")
	ui._action("close")
	await process_frame

	ui._action("relics")
	await process_frame
	expect(ui.modal == "relics", "relics dialog opens and draws cleanly when empty")
	ui._action("close")
	await process_frame

	# Connect a shop via session state for UI dialog rendering & buy test (using a fresh throwaway state copy? No, let's test preview + close on scouted shop, and leave main run clean).
	var first_shop := {}
	for sa in ui.state.sites:
		if str(sa.kind) == "SHOP":
			first_shop = sa
			break
	expect(not first_shop.is_empty(), "found a SHOP site in flow UI")
	if not first_shop.is_empty():
		ui.active_site_id = str(first_shop.id)
		ui._modal("shop")
		await process_frame
		expect(ui.modal == "shop" and ui.areas.has("close"), "shop modal opens and draws cleanly (read-only when unconnected)")
		expect(not ui.areas.has("shop_buy:blueprint:" + str(first_shop.payload.blueprint_id)),
			"unconnected shop modal disables buy buttons")
		ui._action("close")
		await process_frame
		expect(ui.modal == "" and ui.active_site_id == "", "closing shop modal clears active_site_id")

	# 5. Army overlay (management phase): roster, blueprint library, formation right-sweep
	ui._action("army")
	await process_frame
	var army: Control = ui.overlay
	expect(army != null and ui.modal == "army", "army overlay opens in manage phase")
	var first_pool := Vector2(570, 195)
	var last_pool := first_pool + Vector2(3 * 53, 0)
	right_button(army, first_pool, true)
	right_motion(army, last_pool)
	right_button(army, last_pool, false)
	await process_frame
	expect(ui.state.squads == [[1, 2, 3, 4]], "right sweep assigns units into squad")
	ui._return_to_game()
	await process_frame

	# 6. Cheats overlay: test debug_gold, debug_units, debug_blueprint
	ui._action("cheats")
	await process_frame
	expect(ui.overlay != null, "cheats overlay opens")
	ui._debug_command({"op": "debug_gold", "amount": 200})
	ui._debug_command({"op": "debug_units", "type": "TROLL", "count": 2})
	ui._debug_command({"op": "debug_units", "type": "GOBLIN", "count": 20})
	ui._debug_command({"op": "debug_blueprint", "blueprint_id": "SM_GOBLIN"})
	await process_frame
	expect(ui.state.owned_blueprints.size() == 3, "debug_blueprint grants small blueprint into inventory")
	ui._close_cheats()
	await process_frame

	# 6b. Dig to the mid SHOP, click it on the board, buy a relic via HUD action, and open Relics dialog
	var mid_shop := {}
	for sa in ui.state.sites:
		if str(sa.kind) == "SHOP" and str(sa.band) == "mid":
			mid_shop = sa
			break
	if not mid_shop.is_empty():
		var shop_id := str(mid_shop.id)
		var path := _shortest_dig_path(ui.state, mid_shop)
		expect(not path.is_empty(), "found dig path to mid shop in flow test")
		for c: Vector2i in path:
			ui._submit({"op": "dig", "a": c, "b": c})
		for _m in 4:
			if bool(preload("res://domain/world/events.gd").find_site(ui.state, shop_id).get("connected", false)):
				break
			ui._action("continue_month")
			await process_frame
		var live_shop := preload("res://domain/world/events.gd").find_site(ui.state, shop_id)
		expect(bool(live_shop.get("connected", false)), "mid shop connected in live UI flow")
		ui._press(live_shop.cells[0])
		await process_frame
		expect(ui.modal == "shop" and ui.active_site_id == shop_id, "clicking connected shop opens shop modal")
		var rid := str(live_shop.payload.relics[0])
		expect(ui.areas.has("shop_buy:relic:" + rid), "connected affordable shop renders relic buy button")
		ui._action("shop_buy:relic:" + rid)
		await process_frame
		expect(ui.modal == "" and ui.state.relics.has(rid), "shop_buy action grants relic and closes shop modal")
		expect(bool(preload("res://domain/world/events.gd").find_site(ui.state, shop_id).get("resolved", false)),
			"shop marked resolved after UI purchase")
		ui._action("relics")
		await process_frame
		expect(ui.modal == "relics", "relics modal renders owned shop relic cleanly")
		ui._action("close")
		await process_frame

	# 6c. Dig to the near RUIN, click it on board, test ruin modal explore -> pause -> cancel refund -> dismantle
	var near_ruin := {}
	for sa in ui.state.sites:
		if str(sa.kind) == "RUIN" and str(sa.band) == "near":
			near_ruin = sa
			break
	if not near_ruin.is_empty():
		var ruin_id := str(near_ruin.id)
		if not bool(near_ruin.get("connected", false)):
			var rpath := _shortest_dig_path(ui.state, near_ruin)
			expect(not rpath.is_empty(), "found dig path to near ruin in flow test")
			for c: Vector2i in rpath:
				ui._submit({"op": "dig", "a": c, "b": c})
			for _m in 4:
				if bool(preload("res://domain/world/events.gd").find_site(ui.state, ruin_id).get("connected", false)):
					break
				ui._action("continue_month")
				await process_frame
		var live_ruin := preload("res://domain/world/events.gd").find_site(ui.state, ruin_id)
		expect(bool(live_ruin.get("connected", false)), "near ruin connected in live UI flow")
		ui._press(live_ruin.cells[0])
		await process_frame
		expect(ui.modal == "ruin" and ui.active_site_id == ruin_id, "clicking connected ruin opens ruin modal")
		expect(ui.areas.has("ruin_start:explore") and ui.areas.has("ruin_start:dismantle"),
			"ruin modal renders both explore and dismantle buttons")
		var gold_before_ruin: int = ui.state.gold
		ui._action("ruin_start:explore")
		await process_frame
		expect(ui.modal == "" and ui.state.gold == gold_before_ruin - 40, "ruin_start:explore deducts 40g and closes modal")
		# Clicking active ruin order re-opens ruin modal with pause & cancel buttons
		ui._press(live_ruin.cells[0])
		await process_frame
		var ruin_ord := preload("res://domain/world/events.gd").find_ruin_order(ui.state, ruin_id)
		expect(ui.modal == "ruin" and not ruin_ord.is_empty(), "clicking active ruin reopens ruin modal")
		if not ruin_ord.is_empty():
			expect(ui.areas.has("ruin_pause:%d" % ruin_ord.id) and ui.areas.has("ruin_cancel:%d" % ruin_ord.id),
				"active ruin modal renders pause and cancel buttons")
			ui._action("ruin_pause:%d" % ruin_ord.id)
			await process_frame
			expect(bool(preload("res://domain/world/events.gd").find_ruin_order(ui.state, ruin_id).paused),
				"ruin_pause toggles ruin order paused state")
			ui._action("ruin_cancel:%d" % ruin_ord.id)
			await process_frame
			expect(ui.state.gold == gold_before_ruin and ui.modal == "ruin",
				"ruin_cancel refunds 40g and keeps ruin modal open for re-selection")
			ui._action("ruin_start:dismantle")
			await process_frame
			expect(ui.modal == "" and str(preload("res://domain/world/events.gd").find_ruin_order(ui.state, ruin_id).mode) == "dismantle",
				"can switch directly to dismantle after cancelling explore")

	# 6d. Dig to a near CAMP (ensure month <= 10), click on board -> Camp Expedition screen -> fight -> replay -> recovering units!
	var near_camp := {}
	for sa in ui.state.sites:
		if str(sa.kind) == "CAMP" and str(sa.band) == "near":
			near_camp = sa
			break
	if not near_camp.is_empty():
		var camp_id := str(near_camp.id)
		if not bool(near_camp.get("connected", false)):
			var cpath := _shortest_dig_path(ui.state, near_camp)
			for c: Vector2i in cpath:
				ui._submit({"op": "dig", "a": c, "b": c})
			for _m in 4:
				if bool(preload("res://domain/world/events.gd").find_site(ui.state, camp_id).get("connected", false)):
					break
				ui._action("continue_month")
				await process_frame
				if ui.modal == "intel":
					ui._action("close")
					await process_frame
		var live_camp := preload("res://domain/world/events.gd").find_site(ui.state, camp_id)
		if bool(live_camp.get("connected", false)) and int(ui.state.month) <= 10:
			# Ensure winning squad (add giants + bats + skeletons + slimes)
			ui._action("cheats")
			await process_frame
			ui._debug_command({"op": "debug_units", "type": "SKELETON_GIANT", "count": 2})
			ui._debug_command({"op": "debug_units", "type": "BAT_SWARM", "count": 8})
			ui._debug_command({"op": "debug_units", "type": "SKELETON", "count": 4})
			ui._debug_command({"op": "debug_units", "type": "SLIME", "count": 2})
			ui._close_cheats()
			await process_frame
			ui._press(live_camp.cells[0])
			await process_frame
			expect(ui.modal == "camp" and ui.overlay != null and ui.overlay.is_camp_mode(),
				"clicking connected camp opens Camp Expedition overlay")
			var pred := {}
			for recipe in [[["TROLL", 3]], [["SKELETON_GIANT", 2], ["BAT_SWARM", 6]], [["SKELETON", 4], ["BAT_SWARM", 8]], [["TROLL", 1], ["SKELETON", 3], ["SLIME", 2], ["BAT_SWARM", 3]]]:
				var camp_sq: Array = []
				for item in recipe:
					var got := 0
					for u in ui.state.units:
						if str(u.type) == str(item[0]) and got < int(item[1]):
							camp_sq.append(int(u.id))
							got += 1
				ui._camp_command({"op": "formation", "squads": [camp_sq]})
				await process_frame
				pred = ui.session.predict_camp(camp_id)
				if bool(pred.get("won", false)):
					break
			expect(bool(pred.get("won", false)) and ui.overlay.areas.has("camp_fight"),
				"winning camp squad enables camp_fight button in expedition screen")
			ui._camp_fight(camp_id, str(pred.key))
			await process_frame
			expect(ui.overlay != null and bool(preload("res://domain/world/events.gd").find_site(ui.state, camp_id).get("resolved", false)),
				"camp_fight resolves camp and launches camp battle replay")
			ui._return_to_game()
			await process_frame
			expect(ui.modal == "" and ui.state.relics.has(str(live_camp.payload.relic_id)),
				"returning from camp replay returns to manage with camp relic owned")
			# Open Army overlay to verify greyed-out recovering units draw cleanly!
			ui._action("army")
			await process_frame
			expect(ui.overlay != null and not ui.overlay.recovering_ids.is_empty(),
				"army overlay displays greyed-out recovering units cleanly")
			ui._return_to_game()
			await process_frame

	# 7. Advance to Month 10 (intel briefing) -> Month 12 (prepare) -> fight -> replay -> report -> next_year -> Y2 pick_blueprints
	while ui.state.phase == "manage":
		ui._action("continue_month")
		await process_frame
		if ui.modal == "intel":
			expect(not ui.intel.briefing_cards.is_empty(), "M10 intel briefing renders hero cards")
			ui._action("close")
			await process_frame
	expect(ui.state.phase == "prepare" and ui.modal == "prepare" and ui.defense != null,
		"M12 end opens prepare defense screen")
	# Put all Trolls + units up to 12 pop into squad so Y1 wins
	var squad: Array = []
	var used_pop := 0
	for idx in range(ui.state.units.size() - 1, -1, -1):
		var u: Dictionary = ui.state.units[idx]
		var p := int(ui.rules.monsters[u.type].population)
		if used_pop + p <= 12:
			squad.append(int(u.id))
			used_pop += p
	ui._army_command({"op": "formation", "squads": [squad]})
	await process_frame
	ui._action("fight")
	await process_frame
	expect(ui.modal == "report" and ui.overlay != null, "fight opens battle replay over report")
	ui._return_to_game()
	await process_frame
	expect(ui.modal == "report" and ui.state.ending == "continue", "Y1 victory shows report with next_year")
	ui._action("next_year")
	await process_frame
	expect(ui.state.year == 2 and ui.state.phase == "pick_blueprints" and ui.modal == "pick_blueprints",
		"next_year enters Y2 pick_blueprints modal automatically")

	print("v0.0.3 UI flow test finished with %d errors" % errors)
	quit(1 if errors > 0 else 0)
