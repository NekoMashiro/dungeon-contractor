extends Control
## Scene root. Owns the session, input, and overlay lifecycle.

const Session = preload("res://app/session.gd")
const LogUpload = preload("res://app/log_upload.gd")
const Mining = preload("res://domain/world/mining.gd")
const Events = preload("res://domain/world/events.gd")
const Board = preload("res://ui/board.gd")
const Army = preload("res://ui/army.gd")
const Replay = preload("res://ui/battle.gd")
const Cheats = preload("res://ui/cheats.gd")
const HoverDetail = preload("res://ui/hover_detail.gd")
const Hud = preload("res://ui/hud.gd")
const Intel = preload("res://ui/intel.gd")
const Report = preload("res://ui/report.gd")
const PAGE := Hud.PAGE

var overlay: Control
var defense: Control
const INVALID := Vector2i(-1, -1)
var session
var uploader := LogUpload.new()
var board := Board.new()
var detail := HoverDetail.new()
var hud := Hud.new()
var intel := Intel.new()
var report := Report.new()
var cursor := INVALID
var drag := INVALID
var notice_time := 0.0
var sweeping_orders := false

var icons := {}
var portraits := {}
var report_page := 0
var export_status := ""
var skip_reminders := false
var debug_building := false
var idle_work := 0
var state := {}
var rules := {}
var chosen := {}
var shape := ""
var tool := "select"
var active_blueprint_uid := -1
var active_site_id := ""
var gift_pick := ""
var blueprint_picks: Array = []
var bp_page := 0
var relics_page := 0
var notice := ""
var preview_error := ""
var preview_meta := {}
var warning := false
var selected_order := -1
var rotation_index := 0
var mirror := false
var page := 0
var over := ""
var modal := ""
var areas := {}
var palette := false
var drawer := false
var menu := false


func hit(pos: Vector2) -> String:
	for key in areas:
		if areas[key].has_point(pos):
			return key
	return ""


func title_of(kind: String) -> String:
	return hud.title_of(kind)


func _benefit(definition: Dictionary) -> String:
	return hud._benefit(definition)


func is_placing_building() -> bool:
	return tool == "MINE" or tool == "BLUEPRINT"


func active_blueprint() -> Dictionary:
	if tool != "BLUEPRINT" or active_blueprint_uid < 0 or state.is_empty():
		return {}
	for bp in state.get("owned_blueprints", []):
		if int(bp.uid) == active_blueprint_uid and str(bp.status) == "available":
			return bp
	return {}


func active_site() -> Dictionary:
	if active_site_id.is_empty() or state.is_empty():
		return {}
	return Events.find_site(state, active_site_id)


func _redraw() -> void:
	board.mouse_default_cursor_shape = Control.CURSOR_CROSS if tool == "dig" and modal == "" else Control.CURSOR_ARROW
	board.set_hud_insets(350.0 if drawer else 38.0,
		250.0 if palette or is_placing_building() else 120.0)
	hud.queue_redraw()
	intel.queue_redraw()
	report.queue_redraw()


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	hud.bind(self)
	intel.bind(self)
	report.bind(self)
	add_child(board)
	board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(hud)
	board.hovered.connect(_hover)
	board.pressed.connect(_press)
	board.released.connect(_release)
	board.cancelled.connect(_stop_map_gesture)
	board.right_clicked.connect(_right_click)
	board.right_dragged.connect(_right_drag)
	add_child(intel)
	add_child(report)
	add_child(detail)
	add_child(uploader)
	portraits = preload("res://ui/units.gd").make_icons()
	_reset()


func _upload_log(reason: String) -> void:
	if session == null or not session.has_uploadable_log():
		return
	uploader.submit(session.upload_payload(reason))


func _reset(seed_value: int = -1) -> void:
	_upload_log("restart")
	_clear_defense()
	export_status = ""
	skip_reminders = false
	report_page = 0
	gift_pick = ""
	blueprint_picks = []
	active_site_id = ""
	bp_page = 0
	session = Session.new(rules, seed_value)
	state = {}
	page = 0
	drawer = false
	_modal("")
	_tool("select")
	_sync()
	board.reset_camera()
	_center_camera()
	if state.phase == "pick_gift":
		_notice("年末勇者来袭。请先从 3 件魔王开局赠礼中选定 1 件。")
	elif state.phase == "pick_blueprints":
		_notice("年末勇者来袭。请先为第 1 年选定 2 张怪物蓝图。")
	else:
		_notice("年末勇者来袭。先在起步矿脉建金矿采金，再建蓝图获取怪物。")


func _sync() -> void:
	state = session.view()
	page = clampi(page, 0, maxi(0, (state.orders.size() - 1) / PAGE))
	if not chosen.is_empty():
		var found := {}
		for b in state.buildings:
			if int(b.id) == int(chosen.id):
				found = b
				break
		chosen = found
		board.set_selection(chosen.cells if not chosen.is_empty() else [])
	if tool == "BLUEPRINT" and active_blueprint().is_empty():
		tool = "select"
		active_blueprint_uid = -1
	if modal in ["shop", "ruin"]:
		var site := active_site()
		if site.is_empty() or bool(site.get("resolved", false)):
			modal = ""
			active_site_id = ""
	if state.phase == "pick_gift" and overlay == null and modal != "pick_gift":
		gift_pick = ""
		modal = "pick_gift"
		board.visible = true
	elif state.phase == "pick_blueprints" and overlay == null and modal != "pick_blueprints":
		blueprint_picks = []
		modal = "pick_blueprints"
		board.visible = true
	board.set_view(state, rules)
	icons = board.building_icons()
	_preview()
	_redraw()


func _notice(msg: String, bad := false) -> void:
	notice = msg
	warning = bad
	notice_time = 5.0
	_redraw()


func _process(dt: float) -> void:
	if notice_time > 0:
		notice_time -= dt
		if notice_time <= 0:
			notice = ""
			_redraw()
	if modal == "" and overlay == null and drag == INVALID and not board.is_interacting():
		_move_camera(dt)
	_update_detail(dt)


func _move_camera(dt: float) -> void:
	if Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_ALT) or Input.is_key_pressed(KEY_META):
		return
	var direction := Vector2(
		int(_camera_key(KEY_D, KEY_RIGHT)) - int(_camera_key(KEY_A, KEY_LEFT)),
		int(_camera_key(KEY_S, KEY_DOWN)) - int(_camera_key(KEY_W, KEY_UP)))
	if direction != Vector2.ZERO:
		board.pan_by(-direction.normalized() * 560.0 * dt)
		board.refresh_pointer(hud.blocks_map(get_local_mouse_position()))


func _camera_key(physical: Key, arrow: Key) -> bool:
	return Input.is_physical_key_pressed(physical) or Input.is_key_pressed(arrow)


func _center_camera() -> void:
	for building in state.buildings:
		if building.type == "CORE":
			var center := Vector2.ZERO
			for cell in building.cells:
				center += Vector2(cell) + Vector2(0.5, 0.5)
			board.focus_cell(center / building.cells.size())
			break
	board.refresh_pointer(hud.blocks_map(get_local_mouse_position()))


func _stop_map_gesture() -> void:
	drag = INVALID
	sweeping_orders = false
	board.stop_map_gesture()
	_preview()


func _update_detail(dt: float) -> void:
	if overlay != null or state.is_empty() or Input.get_mouse_button_mask() != 0:
		detail.clear()
		return
	var pointer := get_local_mouse_position()
	if modal == "intel":
		var wave: Array = state.hero_lineup.get("heroes", [])
		for i in intel.briefing_cards:
			if intel.briefing_cards[i].has_point(pointer):
				var hero: Dictionary = rules.heroes[wave[i]]
				var lines := HoverDetail.combat_stats(str(int(hero.hp)), hero.attack, hero.armor, hero.interval_ms)
				lines.append_array(HoverDetail.ability_lines(hero))
				if i == 0:
					lines.append("第 1 位，多数怪物会先打这里。")
					lines.append("蝙蝠群会改打护甲最低的目标。")
				else:
					lines.append("第 %d 位，前排倒下后多数怪物才会打到这里。" % (i + 1))
					lines.append("蝙蝠群可能直接打低甲目标。")
				detail.offer("hero:%d" % i, pointer, hero.name, lines, dt)
				return
	elif modal == "" and tool == "select" and cursor != INVALID:
		for building in state.buildings:
			if cursor in building.cells:
				detail.offer("building:%d" % building.id, pointer, hud.item_title(building),
					_building_detail(building), dt)
				return
		for i in state.orders.size():
			var order: Dictionary = state.orders[i]
			if cursor in order.cells:
				detail.offer("order:%d" % order.id, pointer, hud.item_title(order),
					_order_detail(order, i), dt)
				return
		for site in state.get("sites", []):
			if not site.get("resolved", false) and cursor in site.get("cells", []):
				var info := _site_detail(site)
				detail.offer("site:%s" % str(site.get("id", cursor)), pointer, str(info.title), info.lines, dt)
				return
		if state.get("ore", {}).has(cursor):
			var rem := int(state.ore[cursor])
			detail.offer("ore:%s" % cursor, pointer, "金矿脉",
				["该格剩余可采金币：%d 金。" % rem if rem > 0 else "该矿格已采空。",
				 "在已挖开且与核心连通的矿格上建造金矿（0 金）即可开采。"], dt)
			return
		if not state.dug.has(cursor):
			var cost: int = state.terrain[cursor]
			var description := "不可挖掘，框选时自动跳过。"
			if cost > 0:
				description = "挖掘需 %d 点{work}，挖通后可通行。" % cost
			detail.offer("rock:%s" % cursor, pointer, ["黑曜石", "松土", "硬岩"][cost], [description], dt)
			return
	detail.clear()


func _site_detail(site: Dictionary) -> Dictionary:
	if not Events.is_intel_visible(site):
		return {
			"title": "未知事件点（2×2）",
			"lines": [
				"未处理前不可直接覆盖或拆毁。",
				"挖通四邻接任一边并连回核心后揭示。",
			],
		}
	var band_cn: String = str({"near": "近档", "mid": "中档", "far": "远档"}.get(str(site.get("band", "")), ""))
	var conn_text := "已接通核心" if bool(site.get("connected", false)) else "未接通核心（需挖通后交互）"
	var lines: Array = ["%s · %s" % [band_cn, conn_text]]
	var payload: Dictionary = site.get("payload", {})
	match str(site.get("kind", "")):
		"SHOP":
			var rnames: Array = []
			for rid in payload.get("relics", []):
				rnames.append(str(rules.relics.get(str(rid), {}).get("name", str(rid))))
			var bp_name := str(rules.blueprints.get(str(payload.get("blueprint_id", "")), {}).get("name", ""))
			lines.append("遗物（80金）：" + "、".join(rnames))
			lines.append("小型蓝图（40金）：" + bp_name)
			lines.append("限购其中 1 件，交易完成后商店消失。")
		"RUIN":
			var relic_name := str(rules.relics.get(str(payload.get("relic_id", "")), {}).get("name", ""))
			var bp_name := str(rules.blueprints.get(str(payload.get("blueprint_id", "")), {}).get("name", ""))
			lines.append("探险（40金 · 10工）：获得遗物【%s】" % relic_name)
			lines.append("拆除（0金 · 10工）：获得蓝图【%s】" % bp_name)
		"CAMP":
			var tier := int(payload.get("tier", 1))
			var tier_cn: String = str(["", "初级", "中级", "高级"][clampi(tier, 1, 3)])
			var relic_name := str(rules.relics.get(str(payload.get("relic_id", "")), {}).get("name", ""))
			lines.append("%s远古营地 · 守军 %d 名" % [tier_cn, payload.get("garrison", []).size()])
			lines.append("胜出奖励遗物：【%s】" % relic_name)
	return {"title": str(site.get("name", "地城事件")), "lines": lines}


func _building_detail(building: Dictionary) -> Array:
	if building.type == "MINE":
		var rem := Mining.covered_remaining(state.get("ore", {}), building.cells)
		var rep: Dictionary = state.forecast.get("mine_reports", {}).get(building.id, {})
		var eff_max := int(rep.get("max_labor", Mining.effective_max_labor(state, rules, building.cells)))
		var eff_target := int(rep.get("target", mini(int(building.get("labor_target", 0)), eff_max)))
		var actual := int(rep.get("actual", 0))
		var gold := int(rep.get("income", 0))
		if rem <= 0:
			return [
				"压矿已采空 · 不再消耗劳力，可拆除释放占地。",
				"本月实分 0 点{work} · 产 0 {coin}。",
			]
		return [
			"压矿剩余 %d 金 · 选中可分配 0~%d 点{work}。" % [rem, eff_max],
			"目标 %d 点{work} · 本月实分 %d 点 · 产 %d {coin}。" % [eff_target, actual, gold],
		]
	if building.type == "BLUEPRINT":
		var bp_def: Dictionary = rules.get("blueprints", {}).get(str(building.get("bp_id", "")), {})
		return [
			"已完工 · 占地 %d 格" % building.cells.size(),
			"驻扎怪物：" + hud.grants_text(bp_def.get("grants", [])),
			"拆除后释放占地，但会同时失去这些怪物。",
		]
	var definition: Dictionary = rules.buildings[building.type]
	return ["已完工 · 占地 %d 格" % building.cells.size(), _benefit(definition)]


func _order_detail(order: Dictionary, index: int) -> Array:
	var forecast: Dictionary = state.forecast
	var assigned: int = forecast.assigned.get(order.id, 0)
	var eta: int = state.eta.get(order.id, 0)
	var completion := "暂未估出完工时间"
	if order.get("paused", false):
		completion = "工程已暂停（进度保留，恢复后继续施工）"
	elif eta == 1:
		completion = "预计本月末完工"
	elif eta > 1:
		var fin := Events.add_months(int(state.year), int(state.month), eta - 1)
		completion = "预计第 %d 年 %02d 月末完工（%d 次月结）" % [fin.x, fin.y, eta]
	var lines := [
		"队列第 %d 项 · 施工进度 %d/%d" % [index + 1, order.progress, order.work],
		"本月预计投入 %d 点{work}" % assigned,
		completion,
	]
	if str(order.get("type", "")) == "RUIN":
		lines.append("遗迹工程单月上限 %d 点 · 点击遗迹可暂停或取消改选。" % int(order.get("monthly_cap", 3)))
	if not order.get("paused", false) and assigned == 0:
		if order.id in forecast.waiting_for_access:
			lines.append("等待通路。本月会先分配给其他可施工的工程。")
		else:
			lines.append("本月劳动力已分给前面的工程。")
	return lines


func _tool(value: String, bp_uid: int = -1) -> void:
	tool = value
	active_blueprint_uid = bp_uid if value == "BLUEPRINT" else -1
	palette = value == "MINE" or value == "BLUEPRINT"
	debug_building = false
	selected_order = -1
	drag = INVALID
	chosen = {}
	board.set_selection([])
	rotation_index = 0
	mirror = false
	if value == "MINE":
		var mine_shapes: Array = state.get("mine_shapes", [])
		shape = str(mine_shapes[0]) if not mine_shapes.is_empty() else ""
	elif value == "BLUEPRINT":
		var bp := active_blueprint()
		shape = str(bp.get("shape", ""))
	else:
		shape = ""
	notice = ""
	_preview()
	_redraw()


func _right_click(cell: Vector2i) -> void:
	sweeping_orders = tool == "select" and modal == ""
	if not sweeping_orders or not _cancel_order_at(cell):
		_cancel()


func _right_drag(cell: Vector2i) -> void:
	if sweeping_orders and tool == "select" and modal == "":
		_cancel_order_at(cell)


func _cancel_order_at(cell: Vector2i) -> bool:
	for order in state.orders:
		if str(order.get("type", "")) == "RUIN":
			continue
		if cell in order.cells:
			_action("cancel:%d" % order.id)
			return true
	return false


func _cancel() -> void:
	if modal in ["prepare", "report", "pick_gift", "pick_blueprints"]:
		return
	if modal != "":
		_modal("")
	elif menu:
		menu = false
		_redraw()
	elif tool == "select" and not palette and drawer:
		drawer = false
		_redraw()
	else:
		_tool("select")


func _modal(value: String) -> void:
	if value == "" and not state.is_empty():
		if state.phase == "prepare":
			value = "prepare"
		elif state.phase == "pick_gift":
			value = "pick_gift"
		elif state.phase == "pick_blueprints":
			value = "pick_blueprints"
	modal = value
	if value not in ["shop", "ruin", "camp"]:
		active_site_id = ""
	menu = false
	_stop_map_gesture()
	areas.clear()
	intel.briefing_cards.clear()
	detail.clear()
	board.visible = value not in ["prepare", "army", "camp", "intel", "report"]
	_redraw()


func _input(event: InputEvent) -> void:
	if overlay is Cheats and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		_close_cheats()
		get_viewport().set_input_as_handled()
		return
	if overlay != null:
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			if overlay.has_method("close_relics_modal") and overlay.close_relics_modal():
				get_viewport().set_input_as_handled()
				return
			if modal in ["army", "camp"]:
				_return_to_game()
				get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			_cancel()
		elif modal == "reminder" and event.keycode == KEY_SPACE:
			_action("continue_month")
			get_viewport().set_input_as_handled()
		elif modal == "" and drag == INVALID and not event.is_command_or_control_pressed() and not event.alt_pressed:
			match event.keycode:
				KEY_R: _action("rotate")
				KEY_F: _action("flip")
				KEY_Q: _action("dig")
				KEY_G: _action("army")
				KEY_SPACE: _action("end")
				KEY_TAB:
					if not palette:
						_action("drawer")
					elif tool == "MINE":
						var options: Array = state.get("mine_shapes", [])
						if not options.is_empty():
							_action("shape:" + str(options[(options.find(shape) + 1) % options.size()]))
				KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_KP_1, KEY_KP_2, KEY_KP_3, KEY_KP_4, KEY_KP_5:
					if not palette:
						return
					var first := KEY_KP_1 if event.keycode >= KEY_KP_1 else KEY_1
					var slot: int = event.keycode - first
					if slot == 0:
						_tool("MINE")
					else:
						var bps: Array = hud.available_blueprints()
						var idx: int = bp_page * Hud.BP_PER_PAGE + (slot - 1)
						if idx < bps.size():
							_tool("BLUEPRINT", int(bps[idx].uid))
				KEY_B: _action("palette")
				_: return
			get_viewport().set_input_as_handled()
	if not (event is InputEventMouseMotion or event is InputEventMouseButton):
		return
	var pointer: Vector2 = make_input_local(event).position
	var key := hit(pointer)
	var blocked := hud.blocks_map(pointer) or key != ""
	board.mouse_default_cursor_shape = Control.CURSOR_CROSS if tool == "dig" and not blocked else Control.CURSOR_ARROW
	if event is InputEventMouseMotion:
		if over != key:
			over = key
			_redraw()
		elif tool != "select":
			hud.queue_redraw()
	# Middle-button capture stays with the map until release.
	if board.is_panning():
		return
	if blocked:
		if modal == "":
			_stop_map_gesture()
		if event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_LEFT and key != "":
				_action(key)
			elif modal == "" and drawer and Rect2(Hud.ENGINEERING_PANEL).has_point(pointer):
				if event.button_index == MOUSE_BUTTON_WHEEL_UP:
					_action("prev")
				elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
					_action("next")
		get_viewport().set_input_as_handled()


func _action(key: String) -> void:
	var parts := key.split(":")
	var arg := parts[1] if parts.size() > 1 else ""
	match parts[0]:
		"menu":
			menu = not menu
		"center":
			_center_camera()
		"drawer":
			drawer = not drawer
		"palette":
			var open := not palette
			_tool("select")
			palette = open
		"gift_select":
			gift_pick = arg
		"gift_confirm":
			if not gift_pick.is_empty():
				var chosen_gid := gift_pick
				if _submit({"op": "pick_gift", "id": chosen_gid}):
					gift_pick = ""
					var gname := str(rules.relics.get(chosen_gid, {}).get("name", chosen_gid))
					var eff: Dictionary = state.get("last_gift_effect", {})
					var extra := ""
					if int(eff.get("gold_delta", 0)) > 0:
						extra = "（+%d 金）" % int(eff.gold_delta)
					elif not eff.get("extra_bp", {}).is_empty():
						extra = "（获得小型蓝图【%s】）" % str(eff.extra_bp.name)
					elif not eff.get("scouted_sites", []).is_empty():
						extra = "（已侦察最近 %d 处问号）" % eff.scouted_sites.size()
					_modal("pick_blueprints" if state.phase == "pick_blueprints" else "")
					_notice("已选定开局赠礼【%s】%s。请继续选定第 1 年 2 张怪物蓝图。" % [gname, extra])
		"bp_toggle":
			if blueprint_picks.has(arg):
				blueprint_picks.erase(arg)
			elif blueprint_picks.size() < 2:
				blueprint_picks.append(arg)
		"bp_confirm":
			if blueprint_picks.size() == 2:
				if _submit({"op": "pick_blueprints", "ids": blueprint_picks.duplicate()}):
					blueprint_picks = []
					_modal("")
					_notice("已选定本年 2 张蓝图！按 B 打开建造栏建造金矿和蓝图。")
		"bp_prev":
			bp_page = maxi(0, bp_page - 1)
		"bp_next":
			bp_page += 1
		"set_labor":
			var b_id := int(parts[1])
			var lvl := int(parts[2]) if parts.size() > 2 else 0
			if _submit({"op": "set_labor", "id": b_id, "labor": lvl}):
				_notice("已将金矿目标劳力设为 %d。" % lvl)
		"cheats":
			_open_cheats()
			return
		"army":
			if overlay != null:
				return
			_tool("select")
			_modal("prepare" if state.phase == "prepare" else "army")
			var army := Army.new()
			overlay = army
			army.size = size
			add_child(army)
			if state.phase == "prepare":
				defense = army
				army.fight_requested.connect(_action.bind("fight"))
			else:
				army.closed.connect(_return_to_game)
			army.command.connect(_army_command)
			army.setup(state, rules, portraits)
			return
		"intel":
			if not state.hero_lineup.is_empty():
				_modal("intel")
		"export_log": _export_log()
		"next_year":
			if _submit({"op":"next_year"}):
				report_page = 0
				export_status = ""
				page = 0
				_tool("select")
				_modal("pick_blueprints" if state.phase == "pick_blueprints" else "")
				var loan_paid := int(state.get("last_loan_repaid", 0))
				var loan_msg := "（地城发展贷款自动偿还 -%d 金，当前余额 %d 金）" % [loan_paid, state.gold] if loan_paid > 0 else ""
				var rec_hint := "（王城疗养院已免除疗养，全员可直接开工）" if bool(state.get("last_recovery", {}).get("waived", false)) else "（年末参战单位 3 月初归队）"
				_notice("第 %d 年开始%s。请先选定本年 2 张怪物蓝图%s。" % [state.year, loan_msg, rec_hint])
		"fight":
			var outcome: Dictionary = session.dispatch({"op":"fight","revision":state.revision})
			if not outcome.ok:
				if defense:
					defense.call("refresh", state, outcome.reason)
			else:
				_clear_defense()
				_sync()
				_upload_log("report")
				_replay()
		"replay": _replay()
		"earlier": report_page -= 1
		"later": report_page += 1
		"dig": _tool("select" if tool == "dig" else "dig")
		"tool": _tool(arg)
		"tool_bp": _tool("BLUEPRINT", int(arg))
		"shape":
			var options: Array = state.get("mine_shapes", [])
			if shape != arg and tool == "MINE" and arg in options:
				shape = arg
				rotation_index = 0
				mirror = false
		"rotate":
			rotation_index = (rotation_index + 1) % 4
		"flip":
			if tool == "MINE":
				# Grid stores local reflection before rotation. F R(a) = R(-a) F.
				rotation_index = posmod(-rotation_index, 4)
				mirror = not mirror
		"reset": _modal("reset")
		"yes": _reset()
		"close": _cancel()
		"gold_details": _modal("gold_details")
		"relics":
			relics_page = 0
			_modal("relics")
		"relics_page":
			var owned_n: int = state.get("relics", []).size()
			var max_p := maxi(0, ceili(float(owned_n) / 12.0) - 1)
			relics_page = clampi(relics_page + int(arg), 0, max_p)
		"shop_buy":
			var item_kind := parts[1] if parts.size() > 1 else ""
			var item_id := parts[2] if parts.size() > 2 else ""
			var sid := active_site_id
			var cost := Events.shop_cost(rules, item_kind)
			if _submit({"op": "shop_buy", "site_id": sid, "item_kind": item_kind, "item_id": item_id}):
				_modal("")
				if item_kind == "relic":
					var rname := str(rules.relics.get(item_id, {}).get("name", item_id))
					var extra := " 单队出战人口上限已提升至 13！" if item_id == "SHOP_TACTICS" else ""
					_notice("已购得遗物【%s】（-%d 金），商店已关闭并释放 2×2 空地。%s" % [rname, cost, extra])
				else:
					var bname := str(rules.blueprints.get(item_id, {}).get("name", item_id))
					_notice("已购得小型蓝图【%s】（-%d 金），已加入建造栏，商店已关闭。" % [bname, cost])
		"ruin_start":
			var mode := arg
			var sid := active_site_id
			var site := active_site()
			var sname := str(site.get("name", "遗迹"))
			if _submit({"op": "ruin_start", "site_id": sid, "mode": mode}):
				_modal("")
				if mode == "explore":
					_notice("已开始探险【%s】（-40 金，共 10 点施工，每月最多 3 点）。" % sname)
				else:
					_notice("已开始拆除【%s】（0 金，共 10 点施工，每月最多 3 点）。" % sname)
		"ruin_pause":
			var oid := int(arg)
			if _submit({"op": "ruin_pause", "id": oid}):
				var paused_now := false
				for o in state.orders:
					if int(o.id) == oid:
						paused_now = bool(o.get("paused", false))
						break
				_notice("已暂停遗迹工程（进度已保留）。" if paused_now else "已继续遗迹工程。")
		"ruin_cancel":
			var oid := int(arg)
			var before_g: int = state.gold
			if _submit({"op": "cancel", "id": oid}):
				if state.gold > before_g:
					_notice("已取消遗迹探险，退回 %d 金；进度已清零，可重新选择处理方式。" % (state.gold - before_g))
				else:
					_notice("已取消遗迹拆除；进度已清零，可重新选择处理方式。")
		"locate":
			_tool("select")
			_locate(int(arg))
		"end", "continue_month", "silence":
			var is_final_month: bool = int(state.month) >= int(rules.globals.MONTHS_YEAR)
			if parts[0] == "end":
				var f: Dictionary = state.forecast
				idle_work = int(f.available) - int(f.spent)
				if is_final_month or (not skip_reminders and idle_work > 0):
					_modal("reminder")
					return
			if parts[0] == "silence":
				skip_reminders = true
			_modal("")
			_tool("select")
			if _submit({"op":"end"}):
				var f: Dictionary = state.last
				if state.phase == "prepare":
					_action("army")
				elif state.month == int(rules.globals.WARNING_MONTH):
					_modal("intel")
				var granted_n: int = f.get("granted", []).size()
				var msg := "%d 年 %d 月已结算    净收入 %+d    完工 %d 项    新怪 %d 名    剩余金币 %d" % [
					f.year, f.month, f.net, f.completed.size(), granted_n, state.gold
				]
				var mine_summary := _format_mine_notices(f.get("mine_notices", []))
				if not mine_summary.is_empty():
					msg += "    |    " + mine_summary
				_notice(msg)
		"prev": page = maxi(0, page - 1)
		"next":
			if (page + 1) * PAGE < state.orders.size():
				page += 1
		"cancel", "up", "down", "top":
			var cmd := {"op":"reorder", "id":int(arg), "delta":-1 if parts[0]=="up" else 1}
			if parts[0] == "cancel":
				cmd.op = "cancel"
			elif parts[0] == "top":
				cmd.op = "prioritize"
			var before: int = state.gold
			if _submit(cmd):
				if cmd.op == "cancel":
					if selected_order == cmd.id:
						selected_order = -1
						board.set_selection([])
				else:
					_tool("select")
					_locate(cmd.id)
				if cmd.op == "cancel":
					_notice("已取消工程，退回 %d 金。" % (state.gold - before) if state.gold > before else "已取消工程。")
				else:
					_notice("已置顶工程。" if cmd.op == "prioritize" else "已调整施工顺序。")
		"remove": _modal("remove")
		"confirm":
			_modal("")
			var was_bp := str(chosen.get("type", "")) == "BLUEPRINT"
			if _submit({"op":"demolish", "id":chosen.id}):
				_tool("select")
				_notice("已拆除兵营，驻扎怪物已离队。" if was_bp else "已拆除建筑，占地已释放。")
	_preview()
	_redraw()


func _format_mine_notices(notices: Array) -> String:
	if notices.is_empty():
		return ""
	var depleted_count := 0
	for n in notices:
		if bool(n.get("depleted_now", false)):
			depleted_count += 1
	if depleted_count == 1:
		return "金矿已采空"
	if depleted_count > 1:
		return "%d 座金矿已采空" % depleted_count
	return ""


func _clear_defense() -> void:
	if defense:
		if overlay == defense:
			overlay = null
		defense.hide()
		defense.queue_free()
		defense = null


func _export_log() -> void:
	var filename := "dungeon-%d-Y%d-%d.json" % [state.seed, state.year, int(Time.get_unix_time_from_system())]
	var payload := JSON.stringify(session.playtest_log(), "  ").to_utf8_buffer()
	if OS.has_feature("web"):
		JavaScriptBridge.download_buffer(payload, filename, "application/json")
		export_status = "已请求下载，请查看浏览器下载列表。"
	else:
		var path := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS).path_join(filename)
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file:
			var written := file.store_buffer(payload)
			file.close()
			export_status = "已保存至下载目录：" + filename if written else "写入失败，请检查磁盘空间。"
		else:
			export_status = "无法写入下载目录，请检查权限。"
	_redraw()


func _open_cheats() -> void:
	menu = false
	_stop_map_gesture()
	_tool("select")
	sweeping_orders = false
	areas.clear()
	if defense:
		defense.hide()
	var cheats := Cheats.new()
	overlay = cheats
	add_child(cheats)
	cheats.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	cheats.closed.connect(_close_cheats)
	cheats.command.connect(_debug_command)
	cheats.place_building.connect(_debug_place_building)
	cheats.restart.connect(func(seed_value: int):
		_close_cheats()
		_reset(seed_value))
	cheats.setup(state, rules)


func _close_cheats() -> void:
	overlay.hide()
	overlay.queue_free()
	overlay = null
	if defense:
		if state.phase == "prepare":
			overlay = defense
			defense.show()
			defense.call("refresh", state, "")
		else:
			_clear_defense()
	_redraw()


func _debug_command(cmd: Dictionary) -> void:
	cmd.revision = state.revision
	var result: Dictionary = session.dispatch(cmd)
	if not result.ok:
		overlay.feedback(result.reason, false)
		return
	_sync()
	match cmd.op:
		"debug_date":
			_close_cheats()
			_modal("")
			report_page = 0
			_notice("已跳到第 %d 年 %02d 月。跳过的月份未结算。" % [state.year, state.month])
		"debug_gold":
			overlay.refresh(state)
			overlay.feedback("已增加 %d 金。" % cmd.amount, true)
		"debug_units":
			overlay.refresh(state)
			overlay.feedback("已加入 %d 只%s，可在军团页编组。" % [cmd.count, rules.monsters[cmd.type].name], true)
		"debug_blueprint":
			overlay.refresh(state)
			overlay.feedback("已获得蓝图【%s】，可在建造栏放置。" % rules.blueprints[cmd.blueprint_id].name, true)
		"debug_relic":
			overlay.refresh(state)
			overlay.feedback("已获得遗物【%s】。" % rules.relics[cmd.relic_id].name, true)
		"debug_reveal_all":
			overlay.refresh(state)
			overlay.feedback("已侦察全图全部未解决事件（仅情报，需挖通后交互）。", true)
		"debug_clear_recovery":
			overlay.refresh(state)
			overlay.feedback("已解除全部单位疗养与同月限制，可用劳力已刷新。", true)


func _debug_place_building(kind: String) -> void:
	_close_cheats()
	_modal("")
	_tool(kind)
	debug_building = true
	_preview()
	_redraw()


func _return_to_game() -> void:
	overlay.hide()
	overlay.queue_free()
	overlay = null
	_modal("report" if state.phase == "report" else "")


func _open_camp(site: Dictionary) -> void:
	if overlay != null:
		return
	_tool("select")
	active_site_id = str(site.id)
	_modal("camp")
	var army := Army.new()
	overlay = army
	army.size = size
	add_child(army)
	army.closed.connect(_return_to_game)
	army.command.connect(_camp_command)
	army.camp_fight_requested.connect(_camp_fight)
	army.setup_camp(state, rules, portraits, site, session.predict_camp(active_site_id))


func _camp_command(cmd: Dictionary) -> void:
	cmd.revision = state.revision
	var response: Dictionary = session.dispatch(cmd)
	if response.ok:
		_sync()
	if overlay != null:
		overlay.call("refresh_camp", state, response.reason, active_site(), session.predict_camp(active_site_id))


func _camp_fight(site_id: String, oracle_key: String) -> void:
	var site := Events.find_site(state, site_id)
	var rname := str(rules.relics.get(str(site.get("payload", {}).get("relic_id", "")), {}).get("name", ""))
	var response: Dictionary = session.dispatch({
		"op": "camp_fight", "site_id": site_id, "oracle_key": oracle_key, "revision": state.revision,
	})
	if not response.ok:
		if overlay != null:
			overlay.call("refresh_camp", state, response.reason, active_site(), session.predict_camp(site_id))
		return
	if overlay != null:
		overlay.hide()
		overlay.queue_free()
		overlay = null
	_sync()
	var rec: Dictionary = state.get("last_recovery", {})
	var rec_msg := "王城疗养院已免除本次疗养！" if bool(rec.get("waived", false)) else (
		"参战怪物已进入疗养（第 %d 年 %02d 月初归队），当月可用劳力已刷新。" % [rec.recover_until.x, rec.recover_until.y]
		if rec.get("recover_until", Vector2i.ZERO) != Vector2i.ZERO else ""
	)
	_notice("成功清理【%s】，获得遗物【%s】！%s" % [str(site.get("name", "营地")), rname, rec_msg])
	_replay_camp()


func _replay_camp() -> void:
	_modal("")
	var replay := Replay.new()
	overlay = replay
	replay.size = size
	add_child(replay)
	replay.finished.connect(_return_to_game)
	replay.setup(state.camp_result.duplicate(true), rules)


func _army_command(cmd: Dictionary) -> void:
	cmd.revision = state.revision
	var response: Dictionary = session.dispatch(cmd)
	if response.ok:
		_sync()
	overlay.call("refresh", state, response.reason)


func _replay() -> void:
	_modal("report")
	var replay := Replay.new()
	overlay = replay
	replay.size = size
	add_child(replay)
	replay.finished.connect(_return_to_game)
	replay.setup(state.result.duplicate(true), rules)


func _submit(cmd: Dictionary) -> bool:
	cmd.revision = state.revision
	var result: Dictionary = session.dispatch(cmd)
	if not result.ok:
		_notice(result.reason, true)
		return false
	_sync()
	return true


func _hover(cell: Vector2i) -> void:
	cursor = cell
	_preview()
	if tool != "select":
		hud.queue_redraw()


func _locate(id: int) -> void:
	for i in state.orders.size():
		var order: Dictionary = state.orders[i]
		if order.id == id:
			page = i / PAGE
			selected_order = id
			board.set_selection(order.cells)
			var why := ""
			if id in state.forecast.waiting_for_access:
				why = "    等待通路。"
			elif state.forecast.assigned.get(id, 0) == 0:
				why = "    本月劳动力已分给前面的工程。"
			_notice("第 %d 项   %s   施工进度 %d/%d%s" % [i+1, hud.item_title(order), order.progress, order.work, why])
			return


func _cmd() -> Dictionary:
	if tool == "dig":
		return {"op":"dig","a":cursor if drag == INVALID else drag,"b":cursor,"revision":state.revision}
	var op := "debug_build" if debug_building else "build"
	if tool == "BLUEPRINT":
		return {
			"op": op, "type": "BLUEPRINT", "blueprint_uid": active_blueprint_uid,
			"rotation": rotation_index, "mirror": false, "anchor": cursor, "revision": state.revision,
		}
	return {
		"op": op, "type": tool, "shape": shape,
		"rotation": rotation_index, "mirror": mirror, "anchor": cursor, "revision": state.revision,
	}


func _preview() -> void:
	if preview_error != "":
		preview_error = ""
		_redraw()
	preview_meta = {}
	if cursor == INVALID or tool == "select" or state.is_empty():
		board.set_preview([], true)
		return
	var result: Dictionary = session.preview(_cmd())
	preview_meta = result
	board.set_preview(result.cells, result.ok, result.get("affected", []))
	if not result.ok:
		preview_error = result.reason
		_redraw()


func _press(cell: Vector2i) -> void:
	cursor = cell
	if tool == "dig":
		drag = cell
		_preview()
	elif tool == "select":
		_tool("select")
		for b in state.buildings:
			if cell in b.cells:
				chosen = b
				board.set_selection(b.cells)
				_redraw()
				return
		for i in state.orders.size():
			var o: Dictionary = state.orders[i]
			if cell in o.cells:
				if str(o.get("type", "")) == "RUIN":
					active_site_id = str(o.get("site_id", ""))
					_modal("ruin")
				else:
					_locate(o.id)
				return
		if state.dug.has(cell):
			if state.get("ore", {}).has(cell):
				_notice("金矿脉（剩余 %d 金）。按 B 选择金矿建造并分配劳力开采。" % int(state.ore[cell]))
			else:
				_notice("核心通路，放置建筑后请保留通路。" if state.roads.has(cell) else "此空地与核心不通。")
		else:
			var hit_site := false
			for site in state.get("sites", []):
				if not site.get("resolved", false) and cell in site.get("cells", []):
					if not Events.is_intel_visible(site):
						_notice("未知事件点（2×2），挖通四邻接任一边并连回核心后揭示。")
					elif str(site.get("kind", "")) == "SHOP":
						active_site_id = str(site.id)
						_modal("shop")
					elif str(site.get("kind", "")) == "RUIN":
						active_site_id = str(site.id)
						_modal("ruin")
					elif str(site.get("kind", "")) == "CAMP":
						_open_camp(site)
					elif not bool(site.get("connected", false)):
						_notice("【%s】仅已侦察，尚未与核心道路连通，挖通后才可交互。" % str(site.get("name", "事件")))
					else:
						_notice("【%s】已接通核心（交互窗口将在后续子阶段开放）。" % str(site.get("name", "事件")))
					hit_site = true
					break
			if not hit_site:
				_notice(["黑曜石不可挖掘。","松土需 1 点工作量，按 Q 开始挖掘。","硬岩需 2 点工作量，按 Q 开始挖掘。"][state.terrain[cell]])
	elif _submit(_cmd()):
		var instant := debug_building
		var voucher_hit := bool(state.get("last_voucher_used", false))
		_tool("select")
		if instant:
			_notice("建筑已免费完工。")
		elif voucher_hit:
			_notice("工匠奖券已生效！本座年度怪物建筑立即完工，获得怪物（次月起提供劳力）。")
		else:
			_notice("已支付造价并预留地块。结束月份以推进施工。")


func _release(cell: Vector2i) -> void:
	if tool != "dig" or drag == INVALID:
		return
	cursor = cell
	var before: int = state.orders.size()
	var cmd := _cmd()
	drag = INVALID
	if _submit(cmd):
		# The pointer is now over a reservation. Keep the success notice until it moves.
		preview_error = ""
		board.set_preview([], true)
		_notice("已安排挖掘 %d 格。可继续框选，右键退出。" % (state.orders.size() - before))
	else:
		_preview()
