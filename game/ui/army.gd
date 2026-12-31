extends Control
## Army overlay. Coordinates recruit, formation, and year-end preparation screens.
const Copy = preload("res://copy.gd")

signal command(cmd: Dictionary)
signal closed()
signal fight_requested()
signal camp_fight_requested(site_id: String, oracle_key: String)

const ArmyRules = preload("res://domain/army/army.gd")
const Draw = preload("res://ui/draw.gd")
const HoverDetail = preload("res://ui/hover_detail.gd")
const RelicsPanel = preload("res://ui/relics_panel.gd")
const Recruit = preload("res://ui/army/recruit.gd")
const Formation = preload("res://ui/army/formation.gd")
const Prepare = preload("res://ui/army/prepare.gd")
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
var camp_site: Dictionary = {}
var actors := {}
var unit_by_id := {}
var recovering_ids := {}
var fought_this_month_ids := {}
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
var relics_open := false
var relics_page := 0


func close_relics_modal() -> bool:
	if not relics_open:
		return false
	relics_open = false
	queue_redraw()
	return true


func is_camp_mode() -> bool:
	return not camp_site.is_empty()


func is_unit_locked(id: int) -> bool:
	return recovering_ids.has(id) or (is_camp_mode() and fought_this_month_ids.has(id))


func _locked_reason(id: int) -> String:
	if recovering_ids.has(id):
		var until: Vector2i = recovering_ids[id]
		return Copy.t(Copy.ARMY_UNIT_RECOVERING) % [id, until.x, until.y]
	if is_camp_mode() and fought_this_month_ids.has(id):
		return Copy.t(Copy.ARMY_UI_UNIT_FOUGHT_CAMP) % id
	return ""


func setup(snapshot: Dictionary, definitions: Dictionary, art: Dictionary) -> void:
	camp_site = {}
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


func setup_camp(snapshot: Dictionary, definitions: Dictionary, art: Dictionary,
		site: Dictionary, camp_oracle: Dictionary) -> void:
	size = Vector2(1440, 900)
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	rules = definitions
	icons = art
	camp_site = site.duplicate(true)
	team_page = 0
	pool_page = 0
	queue_page = 0
	recruit_page = 0
	counts.clear()
	for kind in rules.monsters:
		counts[kind] = 1
	get_window().focus_exited.connect(_clear_right_targets)
	add_child(detail)
	refresh_camp(snapshot, "", site, camp_oracle)


func refresh_camp(snapshot: Dictionary, message: String, site: Dictionary, camp_oracle: Dictionary) -> void:
	camp_site = site.duplicate(true)
	oracle = camp_oracle.duplicate(true)
	oracle_pending = false
	refresh(snapshot, message)


func refresh(snapshot: Dictionary, message: String) -> void:
	var previous_key := str(oracle.get("key", ""))
	state = snapshot
	hint = message
	_clear_pick()
	_clear_right_targets()
	actors.clear()
	unit_by_id.clear()
	recovering_ids.clear()
	fought_this_month_ids.clear()
	pool.clear()
	var deployed := {}
	for squad in state.squads:
		for id in squad:
			deployed[id] = true
	var year := int(state.get("year", 1))
	var month := int(state.get("month", 1))
	var active_pool: Array = []
	var locked_pool: Array = []
	for actor in state.units:
		var uid := int(actor.id)
		actors[uid] = actor.type
		unit_by_id[uid] = actor
		if not ArmyRules.is_unit_available(actor, year, month):
			recovering_ids[uid] = actor.recover_until
		if ArmyRules.fought_this_month(actor, year, month):
			fought_this_month_ids[uid] = true
		if not deployed.has(uid):
			if is_unit_locked(uid):
				locked_pool.append(uid)
			else:
				active_pool.append(uid)
	pool.append_array(active_pool)
	pool.append_array(locked_pool)
	_clamp_pages()
	if is_camp_mode():
		oracle_pending = false
	elif state.phase == "prepare":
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
	queue_page = clampi(queue_page, 0, _page_count(state.get("owned_blueprints", state.get("recruits", [])).size(), ORDERS) - 1)
	recruit_page = clampi(recruit_page, 0, _page_count(rules.monsters.size(), RECRUITS_PER_PAGE) - 1)


func _label(x: int, y: int, text: String, fs := 17, tint := Draw.PAPER,
			width := -1, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	Draw.label(self, x, y, text, fs, tint, width, align)


func _box(x: int, y: int, w: int, h: int, fill: Color, edge := Color.TRANSPARENT) -> void:
	Draw.box(self, x, y, w, h, fill, edge)


func _button(key: String, x: int, y: int, w: int, h: int, title: String,
			 primary := false, fs := 16, enabled := true) -> void:
	var rect := Rect2(x, y, w, h)
	var hover := enabled and rect.has_point(pointer)
	var fill := Draw.GOLD if primary else Draw.CARD
	if enabled:
		areas[key] = rect
	_box(x, y, w, h, fill.lightened(0.12) if hover else (fill if enabled else Draw.PANEL),
		Draw.GOLD if primary and enabled or hover else Draw.EDGE)
	_label(x, y + (h + fs) / 2 - 2, title, fs, (Draw.INK if primary else Draw.PAPER) if enabled else Draw.SUB,
		w, HORIZONTAL_ALIGNMENT_CENTER)


func _pager(key: String, x: int, y: int, page: int, total: int) -> void:
	if total <= 1:
		return
	_button(key + ":-1", x, y, 34, 32, "<", false, 17, page > 0)
	_label(x + 34, y + 21, "%d / %d" % [page + 1, total], 15, Draw.SUB, 82, HORIZONTAL_ALIGNMENT_CENTER)
	_button(key + ":1", x + 116, y, 34, 32, ">", false, 17, page + 1 < total)


func _portrait(kind: String, x: int, y: int, side: int, tint := Color.WHITE) -> void:
	if icons.has(kind):
		draw_texture_rect(icons[kind], Rect2(x, y, side, side), false, tint)
	else:
		var unit: Dictionary = rules.monsters.get(kind, rules.heroes.get(kind, rules.get("camp_monsters", {}).get(kind, {})))
		_label(x, y + side * 3 / 4, str(unit.get("name", "?")).left(1),
			side / 2, Draw.VIOLET, side, HORIZONTAL_ALIGNMENT_CENTER)


func _draw() -> void:
	if state.is_empty():
		return
	areas.clear()
	detail_areas.clear()
	_box(0, 0, 1440, 900, Draw.INK)
	_box(0, 0, 1440, 80, Draw.PANEL)
	_box(0, 78, 1440, 2, Draw.EDGE)
	if is_camp_mode():
		Prepare.camp_header(self)
		Prepare.camp_panel(self)
	elif state.phase == "prepare":
		Prepare.header(self)
		Prepare.invaders(self)
	else:
		Recruit.header(self)
		Recruit.recruitment(self)
		Recruit.queue(self)
	Formation.draw(self)
	_footer()
	if dragging and picked != -1 and not relics_open:
		var span := _command_cost(picked)
		var width := roundi(span * _formation_slot_width()) - 5
		var x := clampi(roundi(pointer.x - width * 0.5), 0, int(size.x) - width)
		Formation.unit_card(self, x, maxi(0, int(pointer.y) - 82), width, picked, span, true, true)
	if relics_open:
		areas.clear()
		detail_areas.clear()
		RelicsPanel.draw_modal(
			self, state.get("relics", []), rules, areas, pointer,
			relics_page, state, "", "", "close_relics", "relics_page"
		)


func _command_cost(id: int) -> int:
	return Formation.command_cost(self, id)


func _limits() -> Dictionary:
	return Formation.limits(self)


func _command_cap() -> int:
	return Formation.command_cap(self)


func _squad_cap() -> int:
	return Formation.squad_cap(self)


func _can_create_squad() -> bool:
	return Formation.can_create_squad(self)


func _formation_slot_width() -> float:
	return Formation.slot_width(self)


func _points(ids: Array) -> int:
	return Formation.points(self, ids)


func _footer() -> void:
	_box(24, 826, 1392, 58, Draw.PANEL, Draw.EDGE)
	var message := Copy.t(Copy.ARMY_UI_DRAG_HINT)
	var tint := Draw.SUB
	if state.phase == "prepare" and pool.size() == state.units.size():
		message = Copy.t(Copy.ARMY_UI_NO_DEPLOYED)
		tint = Draw.RED
	if hint != "":
		message = hint
		tint = Draw.GOLD
	if not right_targets.is_empty():
		message = Copy.t(Copy.ARMY_UI_RELEASE_BATCH) % [Copy.t(Copy.ENLIST) if right_source_is_pool else Copy.t(Copy.REMOVE_FROM_SQUAD), right_targets.size()]
		tint = Draw.MINT
	if picked >= 0:
		message = Copy.t(Copy.ARMY_UI_INSERT_HINT) % [
			rules.monsters[actors[picked]].name, picked]
		tint = Draw.MINT
	_label(46, 861, message, 17, tint)
	if is_camp_mode():
		var max_month := int(rules.globals.get("CAMP_MAX_MONTH", 10))
		var can_launch: bool = bool(camp_site.get("connected", false)) \
			and int(state.month) <= max_month \
			and not oracle_pending \
			and str(oracle.get("status", "")) == "ready" \
			and bool(oracle.get("won", false))
		_button("camp_fight", 1118, 835, 276, 40, Copy.t(Copy.ARMY_UI_CONFIRM_CAMP), true, 18, can_launch)
	elif state.phase == "prepare":
		_button("fight", 1142, 835, 252, 40, Copy.t(Copy.START_BATTLE), true, 20)
	else:
		_label(1174, 861, Copy.t(Copy.ARMY_UI_FORMATION_LIVE), 16, Draw.MINT, 218, HORIZONTAL_ALIGNMENT_RIGHT)


func _process(dt: float) -> void:
	if relics_open or picked >= 0 or not right_targets.is_empty() or Input.get_mouse_button_mask() != 0:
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
			elif area_key.begins_with("camp_enemy:"):
				definition = rules.get("camp_monsters", {}).get(arg, {})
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
	var cost_val := _command_cost(id)
	var cost_tag := Copy.t(Copy.POPULATION) if Formation.limits(self).get("metric", "command") == "population" else "{command}"
	lines.append(Copy.t(Copy.ARMY_UI_UNIT_POP_LABOR) % [cost_val, cost_tag, unit.labor])
	if recovering_ids.has(id):
		var until: Vector2i = recovering_ids[id]
		lines.append(Copy.t(Copy.ARMY_UI_RECOVERING) % [until.x, until.y])
	elif fought_this_month_ids.has(id):
		lines.append(Copy.t(Copy.ARMY_UI_FOUGHT_THIS_MONTH))
	elif team < 0:
		lines.append(Copy.t(Copy.ARMY_UI_UNASSIGNED))
	else:
		var slot := int(key.get_slice(":", 2))
		if _squad_cap() == 1:
			lines.append(Copy.t(Copy.ARMY_UI_SLOT_N) % (slot + 1))
		else:
			lines.append(Copy.t(Copy.ARMY_UI_SQUAD_SLOT) % [team + 1, slot + 1])
		if slot == 0:
			lines.append(Copy.t(Copy.ARMY_UI_HEROES_HIT_FRONT))
			lines.append(Copy.t(Copy.ARMY_UI_THIEF_LOW_HP))
		else:
			lines.append(Copy.t(Copy.ARMY_UI_ARCHER_MULTI))
			lines.append(Copy.t(Copy.ARMY_UI_THIEF_LOWEST_HP))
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
	if relics_open:
		if event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_activate(key)
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var step_dir := -1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1
			relics_page = clampi(relics_page + step_dir, 0, RelicsPanel.page_count(state.get("relics", []).size()) - 1)
		return
	var slot := key.begins_with("slot:")
	var id := int(key.get_slice(":", 3)) if slot else -1
	if event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed:
			if picked < 0 and id >= 0:
				var source := int(key.get_slice(":", 1))
				if source < 0 and is_unit_locked(id):
					hint = _locked_reason(id)
					return
				right_position = pointer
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
			var source := int(key.get_slice(":", 1))
			if source < 0 and is_unit_locked(id):
				hint = _locked_reason(id)
				return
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
			if source < 0 and is_unit_locked(id):
				continue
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
		hint = Copy.t(Copy.ARMY_UI_CAP_FULL) % Formation.cap_name(self)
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
		"relics":
			_clear_pick()
			_clear_right_targets()
			relics_page = 0
			relics_open = true
			detail.clear()
		"close_relics":
			relics_open = false
		"relics_page":
			relics_page = clampi(relics_page + i, 0, RelicsPanel.page_count(state.get("relics", []).size()) - 1)
		"close": closed.emit()
		"fight": fight_requested.emit()
		"camp_fight": camp_fight_requested.emit(str(camp_site.get("id", "")), str(oracle.get("key", "")))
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
			counts[arg] = clampi(counts[arg] + (-1 if op == "less" else 1), 1, maxi(1, int(state.get("capacity", 12))))
		"order":
			queue_page = (state.get("recruits", []).size() + counts[arg] - 1) / ORDERS
			command.emit({"op": "recruit", "type": arg, "count": counts[arg]})
		"earlier", "later":
			var delta := -1 if op == "earlier" else 1
			queue_page = (i + delta) / ORDERS
			command.emit({"op": "reorder_recruit", "id": state.recruits[i].id, "delta": delta})
		"cancel":
			command.emit({"op": "cancel_recruit", "id": state.recruits[i].id})
	_clamp_pages()


func _assign_pool() -> void:
	Formation.assign_pool(self)


func _nonempty(teams: Array) -> int:
	return Formation.nonempty(teams)


func _can_join(teams: Array, dest: int, cost: int) -> bool:
	return Formation.can_join(self, teams, dest, cost)


func _first_joinable(teams: Array, cost: int) -> int:
	return Formation.first_joinable(self, teams, cost)
