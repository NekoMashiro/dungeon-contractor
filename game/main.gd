extends Control
## Scene root. Owns the session, input, and overlay lifecycle.

const Session = preload("res://app/session.gd")
const LogUpload = preload("res://app/log_upload.gd")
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
var idle_recruit := 0
var state := {}
var rules := {}
var chosen := {}
var shape := ""
var tool := "select"
var notice := ""
var preview_error := ""
var warning := false
var moving := -1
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


func _redraw() -> void:
	board.mouse_default_cursor_shape = Control.CURSOR_CROSS if tool == "dig" and modal == "" else Control.CURSOR_ARROW
	board.set_hud_insets(350.0 if drawer else 38.0,
		250.0 if palette or rules.buildings.has(tool) else 120.0)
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
	session = Session.new(rules, seed_value)
	state = {}
	page = 0
	drawer = false
	_modal("")
	_tool("select")
	_sync()
	board.reset_camera()
	_center_camera()
	_notice("年末勇者来袭。先建金矿和招募站，再按 G 招募怪物、编组出战。")


func _sync() -> void:
	state = session.view()
	page = clampi(page, 0, maxi(0, (state.orders.size() - 1) / PAGE))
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
				detail.offer("building:%d" % building.id, pointer, title_of(building.type),
					_building_detail(building), dt)
				return
		for i in state.orders.size():
			var order: Dictionary = state.orders[i]
			if cursor in order.cells:
				detail.offer("order:%d" % order.id, pointer, title_of(order.type),
					_order_detail(order, i), dt)
				return
		if not state.dug.has(cursor):
			var cost: int = state.terrain[cursor]
			var description := "不可挖掘，框选时自动跳过。"
			if cost > 0:
				description = "挖掘需 %d 点{work}，挖通后可通行。" % cost
			detail.offer("rock:%s" % cursor, pointer, ["黑曜石", "松土", "硬岩"][cost], [description], dt)
			return
	detail.clear()


func _building_detail(building: Dictionary) -> Array:
	var definition: Dictionary = rules.buildings[building.type]
	if definition.labor > 0:
		var assigned: int = state.forecast.assigned.get(building.id, 0)
		return [
			"满产需 %d 点{work}，可产 %d {coin}。" % [definition.labor, definition.labor * definition.yield_per_work],
			"本月分到 %d 点{work}，预计产出 %d {coin}。" % [assigned, assigned * definition.yield_per_work],
		]
	return ["已完工 · 占地 %d 格" % building.cells.size(), _benefit(definition)]


func _order_detail(order: Dictionary, index: int) -> Array:
	var forecast: Dictionary = state.forecast
	var assigned: int = forecast.assigned.get(order.id, 0)
	var eta: int = state.eta.get(order.id, 0)
	var completion := "暂未估出完工时间"
	if eta == 1:
		completion = "预计本月末完工"
	elif eta > 1:
		completion = "预计 %d 次月末结算后完工" % eta
	var lines := [
		"队列第 %d 项 · 施工进度 %d/%d" % [index + 1, order.progress, order.work],
		"本月预计投入 %d 点{work}" % assigned,
		completion,
	]
	if assigned == 0:
		if order.id in forecast.waiting_for_access:
			lines.append("等待通路。本月会先分配给其他可施工的工程。")
		else:
			lines.append("本月劳动力已分给前面的工程。")
	return lines


func _tool(value: String) -> void:
	tool = value
	palette = rules.buildings.has(value)
	debug_building = false
	moving = -1
	selected_order = -1
	drag = INVALID
	chosen = {}
	board.set_selection([])
	rotation_index = 0
	mirror = false
	shape = state.shapes[value][0] if rules.buildings.has(value) else ""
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
		if cell in order.cells:
			_action("cancel:%d" % order.id)
			return true
	return false


func _cancel() -> void:
	if modal in ["prepare","report"]:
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
	if value == "" and not state.is_empty() and state.phase == "prepare":
		value = "prepare"
	modal = value
	menu = false
	_stop_map_gesture()
	areas.clear()
	intel.briefing_cards.clear()
	detail.clear()
	board.visible = value not in ["prepare", "army", "intel", "report"]
	_redraw()


func _input(event: InputEvent) -> void:
	if overlay is Cheats and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		_close_cheats()
		get_viewport().set_input_as_handled()
		return
	if overlay != null:
		if modal == "army" and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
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
					elif moving < 0 and rules.buildings.has(tool):
						var options: Array = state.shapes[tool]
						_action("shape:" + options[(options.find(shape)+1) % options.size()])
				KEY_1, KEY_2, KEY_3, KEY_4, KEY_KP_1, KEY_KP_2, KEY_KP_3, KEY_KP_4:
					if not palette:
						return
					var first := KEY_KP_1 if event.keycode >= KEY_KP_1 else KEY_1
					_tool(Hud.BUILD_KEYS[event.keycode - first])
				KEY_B: _action("palette")
				KEY_M:
					if not chosen.is_empty() and chosen.type != "CORE":
						_action("relocate")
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
				_modal("")
				_tool("select")
				_notice("第 %d 年开始。全员已免费恢复，编队、建筑和订单进度均已保留。" % state.year)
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
		"shape":
			if shape != arg and moving < 0 and rules.buildings.has(tool) and arg in state.shapes[tool]:
				shape = arg
				rotation_index = 0
				mirror = false
		"rotate": rotation_index = (rotation_index + 1) % 4
		"flip":
			# Grid stores local reflection before rotation. F R(a) = R(-a) F.
			rotation_index = posmod(-rotation_index, 4)
			mirror = not mirror
		"reset": _modal("reset")
		"yes": _reset()
		"close": _cancel()
		"gold_details": _modal("gold_details")
		"locate":
			_tool("select")
			_locate(int(arg))
		"end", "continue_month", "silence":
			if parts[0] == "end" and not skip_reminders:
				var f: Dictionary = state.forecast
				idle_work = f.available - f.spent
				idle_recruit = state.recruit
				for order in state.recruits:
					idle_recruit -= f.assigned[order.id]
				if idle_recruit > 0:
					var eligible := false
					for kind in rules.monsters:
						var check: Dictionary = session.preview({"op":"recruit","type":kind,"count":1,"revision":state.revision})
						if check.ok:
							eligible = true
							break
					if not eligible:
						idle_recruit = 0
				if idle_work > 0 or idle_recruit > 0:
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
				_notice("%d 年 %d 月已结算    净收入 %+d    完工 %d 项    新兵 %d 名    剩余金币 %d" % [f.year, f.month, f.net, f.completed.size(), f.recruited.size(), state.gold])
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
					_notice("已取消工程，退回 %d 金。" % (state.gold-before) if state.gold > before else "已取消工程。")
				else:
					_notice("已置顶工程。" if cmd.op == "prioritize" else "已调整施工顺序。")
		"relocate":
			var b := chosen
			_tool(b.type)
			moving = b.id
			shape = b.shape
			rotation_index = b.rotation
			mirror = b.mirror
			board.set_selection(b.cells)
			_notice("正在搬迁，点击有效空地放下。右键取消。")
		"remove": _modal("remove")
		"confirm":
			_modal("")
			if _submit({"op":"demolish", "id":chosen.id}):
				_tool("select")
				_notice("已拆除建筑，退款已计入余额。")
	_preview()
	_redraw()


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
			elif state.forecast.assigned[id] == 0:
				why = "    本月劳动力已分给前面的工程。"
			_notice("第 %d 项   %s   施工进度 %d/%d%s" % [i+1, title_of(order.type), order.progress, order.work, why])
			return


func _cmd() -> Dictionary:
	if tool == "dig":
		return {"op":"dig","a":cursor if drag == INVALID else drag,"b":cursor,"revision":state.revision}
	var op := "debug_build" if debug_building else ("move" if moving >= 0 else "build")
	return {"op":op,"id":moving,"type":tool,"shape":shape,
		"rotation":rotation_index,"mirror":mirror,"anchor":cursor,"revision":state.revision}


func _preview() -> void:
	if preview_error != "":
		preview_error = ""
		_redraw()
	if cursor == INVALID or tool == "select" or state.is_empty():
		board.set_preview([], true)
		return
	var result: Dictionary = session.preview(_cmd())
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
				_locate(o.id)
				return
		if state.dug.has(cell):
			_notice("核心通路，放置建筑后请保留通路。" if state.roads.has(cell) else "此空地与核心不通。")
		else:
			_notice(["黑曜石不可挖掘。","松土需 1 点工作量，按 Q 开始挖掘。","硬岩需 2 点工作量，按 Q 开始挖掘。"][state.terrain[cell]])
	elif _submit(_cmd()):
		var moved := moving >= 0
		var instant := debug_building
		_tool("select")
		if instant:
			_notice("建筑已免费完工。")
		else:
			_notice("搬迁完成。" if moved else "已支付造价并预留地块。结束月份以推进施工。")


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
