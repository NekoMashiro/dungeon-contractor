extends Control

signal command(cmd: Dictionary)
signal closed()
signal fight_requested()

const FACE = preload("res://fonts/DungeonSC.ttf")
const Resources = preload("res://ui/resources.gd")
const HoverDetail = preload("res://ui/hover_detail.gd")
const ArmyRules = preload("res://domain/army/army.gd")
const INK := Color("#10131d")
const PANEL := Color("#191f2d")
const EDGE := Color("#354054")
const CARD := Color("#252e40")
const PAPER := Color("#f5efdf")
const SUB := Color("#acbbd0")
const GOLD := Color("#ffcc70")
const MINT := Color("#79dfba")
const VIOLET := Color("#ceabff")
const RED := Color("#ff9089")
const SLOTS := 16
const TEAMS := 3
const ORDERS := 3
const RECRUITS_PER_PAGE := 4
const SLOT_W := 53
const START_X := 546
const POOL_Y := 172
const FIRST_Y := 425
const ROW_H := 129
const HERO_ROW_H := 50

var state: Dictionary
var rules: Dictionary
var icons: Dictionary
var actors := {}
var pool := []
var counts := {}
var areas := {}
var detail_areas := {}
var hint := ""
var team_page := 0
var pool_page := 0
var queue_page := 0
var recruit_page := 0
var pointer := Vector2.ZERO
var picked := -1
var pressed_id := -1
var press_at := Vector2.ZERO
var dragging := false
var preferred := 0
var right_targets := {}
var right_position := Vector2.ZERO
var right_source_is_pool := false
var detail := HoverDetail.new()
var oracle := {}
var oracle_pending := false
var oracle_token := 0


func setup(snapshot: Dictionary, definitions: Dictionary, art: Dictionary) -> void:
	size = Vector2(1440, 900)
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	rules = definitions
	icons = art
	team_page = 0
	pool_page = 0
	queue_page = 0
	recruit_page = 0
	counts.clear()
	for kind in rules.monsters:
		counts[kind] = 1
	get_window().focus_exited.connect(_clear_right_targets)
	add_child(detail)
	refresh(snapshot, "")


func refresh(snapshot: Dictionary, message: String) -> void:
	var previous_key := str(oracle.get("key", ""))
	state = snapshot
	hint = message
	_clear_pick()
	_clear_right_targets()
	actors.clear()
	pool.clear()
	var deployed := {}
	for squad in state.squads:
		for id in squad:
			deployed[id] = true
	for actor in state.units:
		actors[actor.id] = actor.type
		if not deployed.has(actor.id):
			pool.append(actor.id)
	_clamp_pages()
	if state.phase == "prepare":
		var next: Dictionary = state.get("oracle", {})
		if next.is_empty() or str(next.get("key", "")) != previous_key or oracle.is_empty():
			oracle_pending = true
			oracle_token += 1
			_reveal_oracle.call_deferred(oracle_token)
		else:
			oracle = next
			oracle_pending = false
	else:
		oracle = {}
		oracle_pending = false
	queue_redraw()


func _reveal_oracle(token: int) -> void:
	if token != oracle_token or state.is_empty() or state.phase != "prepare":
		return
	oracle = state.get("oracle", {})
	oracle_pending = false
	queue_redraw()


func _clear_pick() -> void:
	picked = -1
	pressed_id = -1
	dragging = false


func _page_count(count: int, per_page: int) -> int:
	return maxi(1, ceili(float(count) / per_page))


func _clamp_pages() -> void:
	team_page = clampi(team_page, 0, _page_count(state.squads.size(), TEAMS) - 1)
	pool_page = clampi(pool_page, 0, _page_count(pool.size(), SLOTS) - 1)
	queue_page = clampi(queue_page, 0, _page_count(state.recruits.size(), ORDERS) - 1)
	recruit_page = clampi(recruit_page, 0, _page_count(rules.monsters.size(), RECRUITS_PER_PAGE) - 1)


func _label(x: int, y: int, text: String, fs := 17, tint := PAPER,
			width := -1, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(FACE, Vector2(x, y), text, align, width, fs, tint)


func _box(x: int, y: int, w: int, h: int, fill: Color, edge := Color.TRANSPARENT) -> void:
	var rect := Rect2(x, y, w, h)
	draw_rect(rect, fill)
	if edge.a:
		draw_rect(rect, edge, false, 2)


func _button(key: String, x: int, y: int, w: int, h: int, title: String,
			 primary := false, fs := 16, enabled := true) -> void:
	var rect := Rect2(x, y, w, h)
	var hover := enabled and rect.has_point(pointer)
	var fill := GOLD if primary else CARD
	if enabled:
		areas[key] = rect
	_box(x, y, w, h, fill.lightened(0.12) if hover else (fill if enabled else PANEL),
		GOLD if primary and enabled or hover else EDGE)
	_label(x, y + (h + fs) / 2 - 2, title, fs, (INK if primary else PAPER) if enabled else SUB,
		w, HORIZONTAL_ALIGNMENT_CENTER)


func _pager(key: String, x: int, y: int, page: int, total: int) -> void:
	if total <= 1:
		return
	_button(key + ":-1", x, y, 34, 32, "<", false, 17, page > 0)
	_label(x + 34, y + 21, "%d / %d" % [page + 1, total], 15, SUB, 82, HORIZONTAL_ALIGNMENT_CENTER)
	_button(key + ":1", x + 116, y, 34, 32, ">", false, 17, page + 1 < total)


func _portrait(kind: String, x: int, y: int, side: int) -> void:
	if icons.has(kind):
		draw_texture_rect(icons[kind], Rect2(x, y, side, side), false)
	else:
		var unit: Dictionary = rules.monsters.get(kind, rules.heroes.get(kind, {}))
		_label(x, y + side * 3 / 4, str(unit.get("name", "?")).left(1),
			side / 2, VIOLET, side, HORIZONTAL_ALIGNMENT_CENTER)


func _draw() -> void:
	if state.is_empty():
		return
	areas.clear()
	detail_areas.clear()
	_box(0, 0, 1440, 900, INK)
	_box(0, 0, 1440, 80, PANEL)
	_box(0, 78, 1440, 2, EDGE)
	if state.phase == "prepare":
		_label(32, 51, "年末 · 防御准备", 28, GOLD)
		_label(298, 50, "第 %d 年   /   勇者已抵达地下城" % state.year, 21)
		_label(1000, 50, "%d 名出战   /   %d 名未编组" % [
			state.units.size() - pool.size(), pool.size(),
		], 19, MINT, 392, HORIZONTAL_ALIGNMENT_RIGHT)
		_invaders()
	else:
		_management_header()
		_recruitment()
		_queue()
	_formation()
	_footer()
	if dragging and picked != -1:
		var span := _command_cost(picked)
		var width := roundi(span * _formation_slot_width()) - 5
		var x := clampi(roundi(pointer.x - width * 0.5), 0, int(size.x) - width)
		_unit_card(x, maxi(0, int(pointer.y) - 82), width, picked, span, true, true)


func _management_header() -> void:
	_label(32, 51, "军团管理", 28, GOLD)
	var summary := [
		[216, "金币", str(state.gold), GOLD, "gold"],
		[362, "人口  ·  已用 + 预留 / 上限", "%d + %d / %d" % [state.population, state.reserved, state.capacity], MINT, "population"],
		[612, "招募速度", "%d 点 / 月" % state.recruit, VIOLET, "recruit"],
		[806, "编组人数", "%d / %d" % [state.units.size() - pool.size(), state.units.size()], PAPER, ""],
		[991, "经营日历", "第 %d 年   %02d 月" % [state.year, state.month], PAPER, ""],
	]
	for item in summary:
		_box(item[0] - 18, 18, 1, 44, EDGE)
		var text_x: int = item[0]
		if item[4] != "":
			Resources.draw(self, item[4], text_x, 28)
			text_x += 32
		_label(text_x, 29, item[1], 15, SUB)
		_label(text_x, 60, item[2], 22, item[3])
	_button("close", 1238, 17, 178, 46, "返回地下城", true, 18)


func _invaders() -> void:
	var wave: Array = state.hero_lineup.heroes
	_box(24, 100, 480, 710, PANEL, EDGE)
	_label(42, 137, "勇者阵容 · %s" % state.hero_lineup.name, 21)
	_label(374, 136, "%d 名勇者" % wave.size(), 16, SUB)
	_label(42, 167, "悬停查看选敌方式和技能。", 16, SUB)
	var row_h := 46 if wave.size() > 8 else HERO_ROW_H
	for i in wave.size():
		var kind: String = wave[i]
		var hero: Dictionary = rules.heroes[kind]
		var y := 180 + i * row_h
		_box(36, y, 456, row_h - 4, CARD)
		detail_areas["hero:%d" % i] = Rect2(36, y, 456, row_h - 4)
		var compact := row_h < HERO_ROW_H
		_label(43, y + (34 if compact else 30), "%02d" % (i + 1), 17, GOLD)
		_portrait(kind, 74, y + (2 if compact else 3), 36 if compact else 40)
		_label(119, y + (16 if compact else 18), hero.name, 17)
		_label(212, y + (16 if compact else 18), HoverDetail.ability_target(hero), 15, MINT)
		_label(119, y + (34 if compact else 38), "生命 %d     攻击 %d     护甲 %d     间隔 %s 秒" % [
			hero.hp, hero.attack, hero.armor, str(hero.interval_ms / 1000.0),
		], 15, SUB)
	_crystal()


func _recruitment() -> void:
	_box(24, 100, 480, 438, PANEL, EDGE)
	_label(42, 133, "怪物招募", 21)
	var kinds: Array = rules.monsters.keys()
	_pager("recruit_page", 334, 109, recruit_page, _page_count(kinds.size(), RECRUITS_PER_PAGE))
	Resources.draw_inline(self, FACE, Vector2(42, 157),
		"排队时支付{gold}，并预留{population}", 16, SUB)
	var y := 167
	for i in range(recruit_page * RECRUITS_PER_PAGE, mini(kinds.size(), (recruit_page + 1) * RECRUITS_PER_PAGE)):
		var kind: String = kinds[i]
		var m: Dictionary = rules.monsters[kind]
		var qty: int = counts[kind]
		_box(36, y, 456, 88, CARD)
		detail_areas["recruit_detail:" + kind] = Rect2(36, y, 294, 88)
		_portrait(kind, 44, y + 13, 52)
		_label(104, y + 25, m.name, 18, GOLD)
		_label(195, y + 25, "人口 %d   指挥 %d" % [m.population, m.command], 15)
		_label(104, y + 51, "生命 %d   攻击 %d   护甲 %d" % [m.hp, m.attack, m.armor], 15, SUB)
		_label(46, y + 77, "间隔 %.1f 秒   维护 %d 金   进度要求 %d" % [m.interval_ms / 1000.0, m.maintenance, m.recruit], 15, SUB)
		_button("less:" + kind, 334, y + 7, 41, 32, "-", false, 20, qty > 1)
		_label(375, y + 29, str(qty), 17, PAPER, 65, HORIZONTAL_ALIGNMENT_CENTER)
		_button("more:" + kind, 440, y + 7, 41, 32, "+", false, 20)
		var price := int(m.cost) * qty
		var action := "招募"
		if int(m.population) * qty > state.capacity - state.population - state.reserved:
			action = "人口不足"
		elif price > maxi(0, state.gold):
			action = "金币不足"
		_button("order:" + kind, 334, y + 45, 147, 36, "%s  %d 金" % [action, price], true, 16, action == "招募")
		y += 91


func _queue() -> void:
	var orders: Array = state.recruits
	_box(24, 554, 480, 256, PANEL, EDGE)
	_label(42, 590, "招募队列   %d" % orders.size(), 20)
	_pager("queue", 334, 566, queue_page, _page_count(orders.size(), ORDERS))
	if state.recruit == 0:
		_label(42, 622, "没有已完工的招募站。可先排队，完工次月开始招募。", 15, GOLD)
	else:
		_label(42, 622, "按顺序逐只招募，取消退全款并清空该笔进度。", 15, SUB)
	if orders.is_empty():
		_label(24, 722, "暂无招募订单", 18, SUB, 480, HORIZONTAL_ALIGNMENT_CENTER)
	for row in ORDERS:
		var i := queue_page * ORDERS + row
		if i >= orders.size():
			break
		var order: Dictionary = orders[i]
		var y := 634 + row * 56
		_box(42, y, 442, 1, EDGE)
		_portrait(order.type, 42, y + 7, 40)
		_label(92, y + 21, "%d. %s    已付 %d 金" % [i + 1, rules.monsters[order.type].name, order.cost], 16)
		var detail := "进度 %d/%d   剩 %d" % [order.progress, order.work, order.work - order.progress]
		var amount: int = state.forecast.assigned.get(order.id, 0)
		detail += "   本月 +%d" % amount if amount else ("   等待中" if state.recruit else "   等招募站")
		_label(92, y + 44, detail, 15, MINT)
		_button("earlier:%d" % i, 332, y + 11, 38, 34, "↑", false, 17, i > 0)
		_button("later:%d" % i, 378, y + 11, 38, 34, "↓", false, 17, i + 1 < orders.size())
		_button("cancel:%d" % i, 424, y + 11, 60, 34, "取消")


func _command_cost(id: int) -> int:
	return int(rules.monsters[actors[id]].command)


func _limits() -> Dictionary:
	return ArmyRules.deploy_limit(rules, int(state.year))


func _command_cap() -> int:
	return int(_limits().command)


func _squad_cap() -> int:
	return int(_limits().squads)


func _can_create_squad() -> bool:
	return _squad_cap() > 1 or state.squads.is_empty()


func _formation_slot_width() -> float:
	return minf(SLOT_W, float(SLOTS * SLOT_W) / _command_cap())


func _points(ids: Array) -> int:
	var total := 0
	for id in ids:
		total += _command_cost(id)
	return total


func _formation() -> void:
	_box(524, 100, 892, 177, PANEL, EDGE)
	_label(546, 138, "未编组  %d" % pool.size(), 21, GOLD if pool.size() else PAPER)
	_label(716, 137, "未编组不会参战", 16, SUB)
	_button("fill", 909, 113, 146, 36, "自动分配余兵", false, 16, not pool.is_empty())
	_pager("pool", 1244, 115, pool_page, _page_count(pool.size(), SLOTS))
	_slots(-1, POOL_Y, pool, pool_page * SLOTS)
	_box(524, 293, 892, 517, PANEL, EDGE)
	_label(546, 333, "出战编成" if _squad_cap() == 1 else "出战顺序", 21)
	var deployed := ArmyRules.nonempty_count(state.squads)
	if _squad_cap() == 1:
		_label(654, 332, "本年 1 队 · 指挥点上限 %d" % _command_cap(), 15, SUB)
	else:
		_label(654, 332, "已出战 %d / %d 队 · 每队 %d 指挥 · 空队跳过" % [
			deployed, _squad_cap(), _command_cap(),
		], 15, SUB)
	if _squad_cap() > 1 or state.squads.is_empty():
		_button("new", 1053, 307, 158, 38, "建立出战队伍" if _squad_cap() == 1 else "+  新建小队", true, 17, _can_create_squad())
	_pager("teams", 1244, 310, team_page, _page_count(state.squads.size(), TEAMS))
	if state.squads.is_empty():
		_label(524, 554, "尚未建立出战队伍" if _squad_cap() == 1 else "尚未建立小队", 23, PAPER, 892, HORIZONTAL_ALIGNMENT_CENTER)
		_label(524, 598, "将上方怪物拖入站位，左侧为前排。" if _squad_cap() == 1 else "新建小队后，将上方怪物拖入目标站位。", 17, SUB, 892, HORIZONTAL_ALIGNMENT_CENTER)
		_button("new_center", 875, 630, 190, 48, "建立出战队伍" if _squad_cap() == 1 else "+  新建小队", true, 18)
	for row in TEAMS:
		var i := team_page * TEAMS + row
		if i >= state.squads.size():
			break
		var y := FIRST_Y + row * ROW_H
		var members: Array = state.squads[i]
		_box(544, y - 65, 850, 1, EDGE)
		_label(546, y - 26, "出战队伍" if _squad_cap() == 1 else "第 %d 队" % (i + 1), 19, GOLD)
		var points := _points(members)
		var capacity := _command_cap()
		Resources.draw(self, "command", 666, y - 45)
		_label(696, y - 26, "指挥点  %d / %d" % [points, capacity], 16, RED if points > capacity else MINT)
		if points == capacity:
			_label(831, y - 26, "满编", 15, MINT)
		elif members.is_empty():
			_label(831, y - 26, "拖到下方空位加入", 15, SUB)
		if _squad_cap() > 1:
			_button("rise:%d" % i, 1160, y - 50, 72, 34, "上移", false, 16, i > 0)
			_button("fall:%d" % i, 1241, y - 50, 72, 34, "下移", false, 16, i + 1 < state.squads.size())
		_button("disband:%d" % i, 1322, y - 50, 72, 34, "解散")
		_slots(i, y, members, 0)


func _slots(team: int, y: int, ids: Array, offset: int) -> void:
	var capacity := SLOTS if team < 0 else _command_cap()
	var pitch := float(SLOT_W) if team < 0 else _formation_slot_width()
	var cell := 0
	var idx := offset
	while cell < capacity:
		var id: int = ids[idx] if idx < ids.size() else -1
		var span := _command_cost(id) if team >= 0 and id >= 0 else 1
		var x := START_X + roundi(cell * pitch)
		var end_x := START_X + roundi((cell + span) * pitch)
		var area := Rect2(x, y, end_x - x, 72)
		areas["slot:%d:%d:%d" % [team, idx, id]] = area
		var hover := area.has_point(pointer)
		var width := end_x - x - 5
		if id < 0:
			_box(x, y, width, 70, INK, GOLD if hover else EDGE)
			_label(x, y + 42, "+" if team < 0 else str(cell + 1), 15, SUB, width, HORIZONTAL_ALIGNMENT_CENTER)
		else:
			_unit_card(x, y, width, id, span, team >= 0, hover or id == picked or right_targets.has(id))
		if hover and picked >= 0 and team >= 0 and id != picked:
			var after := id >= 0 and pointer.x >= area.get_center().x
			_box(end_x - 4 if after else x - 3, y, 3, 70, MINT)
		cell += span
		idx += 1


func _unit_card(x: int, y: int, width: int, id: int, span: int, in_formation: bool, active: bool) -> void:
	var kind: String = actors[id]
	_box(x, y, width, 70, CARD, GOLD if active else EDGE)
	if span > 1:
		var portrait := 38 if width < 100 else 44
		var label_x := x + portrait + 6
		_portrait(kind, x + 5, y + 9, portrait)
		_label(label_x, y + 27, rules.monsters[kind].name, 14 if width < 100 else 15)
		_label(label_x, y + 48, "#%d" % id, 13, SUB)
	else:
		var portrait := mini(44, width)
		_portrait(kind, x + (width - portrait) / 2, y + 1, portrait)
		_label(x, y + 61, "#%d" % id, 14, PAPER, width, HORIZONTAL_ALIGNMENT_CENTER)
	if in_formation:
		var segment := float(width) / span
		for i in span:
			var start := roundi(i * segment)
			var end := roundi((i + 1) * segment)
			_box(x + start + 3, y + 64, end - start - 6, 3, GOLD if active else MINT)
	elif _command_cost(id) > 1:
		_box(x + width - 17, y + 3, 14, 18, PANEL)
		_label(x + width - 17, y + 17, str(_command_cost(id)), 13, GOLD, 14, HORIZONTAL_ALIGNMENT_CENTER)


func _footer() -> void:
	_box(24, 826, 1392, 58, PANEL, EDGE)
	var message := "左键拖动调整站位。右键点击或划过多个怪物，松开后批量入队或退队。"
	var tint := SUB
	if state.phase == "prepare" and pool.size() == state.units.size():
		message = "当前没有怪物出战。可以先把未编组的怪物编入小队。"
		tint = RED
	if hint != "":
		message = hint
		tint = GOLD
	if not right_targets.is_empty():
		message = "松开右键，%s %d 名怪物" % ["编入" if right_source_is_pool else "移出", right_targets.size()]
		tint = MINT
	if picked >= 0:
		message = "已选中 %s #%d    放在怪物左半边插在它之前，右半边插在它之后。右键取消。" % [
			rules.monsters[actors[picked]].name, picked]
		tint = MINT
	_label(46, 861, message, 17, tint)
	if state.phase == "prepare":
		_button("fight", 1142, 835, 252, 40, "开始战斗", true, 20)
	else:
		_label(1174, 861, "编组更改即时生效", 16, MINT, 218, HORIZONTAL_ALIGNMENT_RIGHT)


func _process(dt: float) -> void:
	if picked >= 0 or not right_targets.is_empty() or Input.get_mouse_button_mask() != 0:
		detail.clear()
		return
	var mouse := get_local_mouse_position()
	for area_key in detail_areas:
		if detail_areas[area_key].has_point(mouse):
			var arg: String = area_key.get_slice(":", 1)
			var definition: Dictionary
			if area_key.begins_with("hero:"):
				var wave: Array = state.hero_lineup.heroes
				definition = rules.heroes[wave[int(arg)]]
			else:
				definition = rules.monsters[arg]
			var roster_lines := _stats_and_ability(definition)
			detail.offer(area_key, mouse, definition.name, roster_lines, dt)
			return
	var key := _hit(mouse)
	if not key.begins_with("slot:"):
		detail.clear()
		return
	var id := int(key.get_slice(":", 3))
	if id < 0:
		detail.clear()
		return
	var unit: Dictionary = rules.monsters[actors[id]]
	var team := int(key.get_slice(":", 1))
	var lines := _stats_and_ability(unit)
	lines.append("占 %d 点{command} · 提供 %d 点{work}/月" % [unit.command, unit.labor])
	if team < 0:
		lines.append("未编组，不会出战。拖入小队或右键加入。")
	else:
		var slot := int(key.get_slice(":", 2))
		if _squad_cap() == 1:
			lines.append("第 %d 位" % (slot + 1))
		else:
			lines.append("第 %d 队 · 第 %d 位" % [team + 1, slot + 1])
		if slot == 0:
			lines.append("多数勇者会先打这里。")
			lines.append("盗贼会改打生命最低的目标。")
		else:
			lines.append("弓箭手可能打到前排多名。")
			lines.append("盗贼会打生命最低的目标。")
	detail.offer(key, mouse, "%s #%d" % [unit.name, id], lines, dt)


func _stats_and_ability(unit: Dictionary) -> Array:
	var lines := HoverDetail.combat_stats(str(int(unit.hp)), unit.attack, unit.armor, unit.interval_ms)
	lines.append_array(HoverDetail.ability_lines(unit))
	return lines


func _hit(pos: Vector2) -> String:
	for key in areas:
		if areas[key].has_point(pos):
			return key
	return ""


func _gui_input(event: InputEvent) -> void:
	if not event is InputEventMouse:
		return
	pointer = event.position
	queue_redraw()
	if event is InputEventMouseMotion:
		if not right_targets.is_empty():
			if event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
				_mark_right_targets(pointer)
			else:
				_clear_right_targets()
			return
		if pressed_id >= 0 and pointer.distance_to(press_at) > 5:
			dragging = true
		return
	if not event is InputEventMouseButton:
		return
	var key := _hit(pointer)
	var slot := key.begins_with("slot:")
	var id := int(key.get_slice(":", 3)) if slot else -1
	if event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed:
			if picked < 0 and id >= 0:
				right_position = pointer
				var source := int(key.get_slice(":", 1))
				right_source_is_pool = source < 0
				right_targets[id] = source
			else:
				_clear_pick()
		elif not right_targets.is_empty():
			_mark_right_targets(pointer)
			_commit_right_targets()
		return
	if not right_targets.is_empty():
		return
	if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var delta := -1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1
		if pointer.x < 524:
			if state.phase == "manage":
				if pointer.y < 538:
					recruit_page += delta
				else:
					queue_page += delta
		elif pointer.y < 293:
			pool_page += delta
		else:
			team_page += delta
		_clamp_pages()
		return
	if event.button_index != MOUSE_BUTTON_LEFT:
		return
	if event.pressed:
		if not slot:
			_activate(key)
		elif picked < 0 and id >= 0:
			press_at = pointer
			pressed_id = id
			picked = id
			hint = ""
		elif picked >= 0:
			_drop(key)
	elif pressed_id >= 0:
		if dragging:
			if slot:
				_drop(key)
			else:
				_clear_pick()
		dragging = false
		pressed_id = -1


func _clear_right_targets() -> void:
	right_targets.clear()
	queue_redraw()


func _mark_right_targets(pos: Vector2) -> void:
	var steps := ceili(right_position.distance_to(pos) / 12.0)
	for i in range(1, steps + 1):
		var key := _hit(right_position.lerp(pos, float(i) / steps))
		if not key.begins_with("slot:"):
			continue
		var source := int(key.get_slice(":", 1))
		var id := int(key.get_slice(":", 3))
		if id >= 0 and (source < 0) == right_source_is_pool:
			right_targets[id] = source
	right_position = pos


func _commit_right_targets() -> void:
	var teams: Array = state.squads.duplicate(true)
	for id in right_targets:
		if right_source_is_pool:
			_quick_add_to(teams, id)
		else:
			preferred = right_targets[id]
			teams[preferred].erase(id)
	_clear_right_targets()
	_commit(teams)


func _quick_add_to(teams: Array, id: int) -> void:
	var cost := _command_cost(id)
	var dst := preferred
	if dst >= teams.size() or not _can_join(teams, dst, cost):
		dst = _first_joinable(teams, cost)
	if dst < 0:
		hint = "指挥点不足，无法再编入"
		return
	if dst == teams.size():
		teams.append([])
	teams[dst].append(id)
	preferred = dst
	team_page = dst / TEAMS


func _drop(key: String) -> void:
	var team := int(key.get_slice(":", 1))
	var index := int(key.get_slice(":", 2))
	var target := int(key.get_slice(":", 3))
	if target == picked:
		_clear_pick()
		return
	if target >= 0 and pointer.x >= areas[key].get_center().x:
		index += 1
	_place(team, index)


func _place(team: int, index: int) -> void:
	var teams: Array = state.squads.duplicate(true)
	for n in teams.size():
		var old: int = teams[n].find(picked)
		if old >= 0:
			teams[n].remove_at(old)
			if n == team and old < index:
				index -= 1
			break
	if team >= 0:
		preferred = team
		teams[team].insert(mini(index, teams[team].size()), picked)
	_commit(teams)


func _commit(teams: Array) -> void:
	_clear_pick()
	if teams != state.squads:
		command.emit({"op": "formation", "squads": teams})


func _activate(key: String) -> void:
	var op := key.get_slice(":", 0)
	var arg := key.get_slice(":", 1)
	var i := int(arg)
	if op not in ["pool", "teams", "queue", "recruit_page"]:
		_clear_pick()
		hint = ""
	match op:
		"close": closed.emit()
		"fight": fight_requested.emit()
		"pool": pool_page += i
		"teams": team_page += i
		"queue": queue_page += i
		"recruit_page": recruit_page += i
		"new", "new_center":
			if not _can_create_squad():
				return
			var teams: Array = state.squads.duplicate(true)
			team_page = teams.size() / TEAMS
			preferred = teams.size()
			teams.append([])
			_commit(teams)
		"rise", "fall", "disband":
			var teams: Array = state.squads.duplicate(true)
			var removed: Array = teams.pop_at(i)
			if op != "disband":
				var dest := i + (-1 if op == "rise" else 1)
				team_page = dest / TEAMS
				preferred = dest
				teams.insert(dest, removed)
			else:
				preferred = maxi(0, mini(i, teams.size()-1))
			_commit(teams)
		"fill":
			_assign_pool()
		"less", "more":
			counts[arg] = clampi(counts[arg] + (-1 if op == "less" else 1), 1, maxi(1, state.capacity))
		"order":
			queue_page = (state.recruits.size() + counts[arg] - 1) / ORDERS
			command.emit({"op": "recruit", "type": arg, "count": counts[arg]})
		"earlier", "later":
			var delta := -1 if op == "earlier" else 1
			queue_page = (i + delta) / ORDERS
			command.emit({"op": "reorder_recruit", "id": state.recruits[i].id, "delta": delta})
		"cancel":
			command.emit({"op": "cancel_recruit", "id": state.recruits[i].id})
	_clamp_pages()


func _assign_pool() -> void:
	# Keep existing ranks intact and append each available unit to the first team with space.
	var teams: Array = state.squads.duplicate(true)
	for id in pool:
		var dest := _first_joinable(teams, _command_cost(id))
		if dest < 0:
			continue
		if dest == teams.size():
			teams.append([])
		teams[dest].append(id)
	_commit(teams)


func _nonempty(teams: Array) -> int:
	return ArmyRules.nonempty_count(teams)


func _can_join(teams: Array, dest: int, cost: int) -> bool:
	if dest < 0:
		return false
	if dest >= teams.size():
		return _nonempty(teams) < _squad_cap() and cost <= _command_cap()
	if _points(teams[dest]) + cost > _command_cap():
		return false
	if teams[dest].is_empty() and _nonempty(teams) >= _squad_cap():
		return false
	return true


func _first_joinable(teams: Array, cost: int) -> int:
	for dest in teams.size():
		if _can_join(teams, dest, cost):
			return dest
	if _can_join(teams, teams.size(), cost):
		return teams.size()
	return -1


func _crystal() -> void:
	var wave: Array = state.hero_lineup.heroes
	var row_h := 46 if wave.size() > 8 else HERO_ROW_H
	var y := 180 + wave.size() * row_h + 8
	_box(36, y, 456, 118, CARD, GOLD)
	_label(48, y + 28, "水晶球", 18, GOLD)
	if oracle_pending or oracle.is_empty():
		_label(48, y + 62, "更新中", 22, SUB)
		_label(48, y + 92, "正在按当前编队推演。", 14, SUB)
		return
	var title: String = str(oracle.get("title", "无法预测"))
	var tint := MINT if oracle.get("won", false) else RED
	if oracle.get("status", "") in ["empty", "error", "illegal"]:
		tint = GOLD if oracle.status != "error" else SUB
	_label(48, y + 62, title, 22, tint)
	var summary := str(oracle.get("summary", ""))
	if summary.is_empty() and oracle.get("status", "") == "error":
		summary = str(oracle.get("reason", ""))
	if not summary.is_empty():
		_label(48, y + 92, summary, 15, SUB)
