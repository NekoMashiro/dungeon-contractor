extends RefCounted
## Unassigned pool, squad rows, command-cost packing, and join rules used by the overlay.
const Copy = preload("res://copy.gd")

const ArmyRules = preload("res://domain/army/army.gd")
const Resources = preload("res://ui/resources.gd")
const Draw = preload("res://ui/draw.gd")


static func command_cost(host, id: int) -> int:
	var stats: Dictionary = host.rules.monsters[host.actors[id]]
	var lim := limits(host)
	return int(stats.population if lim.get("metric", "command") == "population" else stats.command)


static func limits(host) -> Dictionary:
	var extra := ArmyRules.deploy_cap_bonus(host.state.get("relics", []), host.rules)
	return ArmyRules.deploy_limit(host.rules, int(host.state.year), extra)


static func command_cap(host) -> int:
	var lim := limits(host)
	return int(lim.population if lim.get("metric", "command") == "population" else lim.command)


static func cap_name(host) -> String:
	return Copy.t(Copy.POPULATION_CAPACITY) if limits(host).get("metric", "command") == "population" else Copy.t(Copy.COMMAND)


static func squad_cap(host) -> int:
	return int(limits(host).squads)


static func can_create_squad(host) -> bool:
	return squad_cap(host) > 1 or host.state.squads.is_empty()


static func slot_width(host) -> float:
	return minf(host.SLOT_W, float(host.SLOTS * host.SLOT_W) / command_cap(host))


static func points(host, ids: Array) -> int:
	var total := 0
	for id in ids:
		total += command_cost(host, id)
	return total


static func nonempty(teams: Array) -> int:
	return ArmyRules.nonempty_count(teams)


static func can_join(host, teams: Array, dest: int, cost: int) -> bool:
	if dest < 0:
		return false
	if dest >= teams.size():
		return nonempty(teams) < squad_cap(host) and cost <= command_cap(host)
	if points(host, teams[dest]) + cost > command_cap(host):
		return false
	if teams[dest].is_empty() and nonempty(teams) >= squad_cap(host):
		return false
	return true


static func first_joinable(host, teams: Array, cost: int) -> int:
	for dest in teams.size():
		if can_join(host, teams, dest, cost):
			return dest
	if can_join(host, teams, teams.size(), cost):
		return teams.size()
	return -1


static func draw(host) -> void:
	host._box(524, 100, 892, 177, Draw.PANEL, Draw.EDGE)
	host._label(546, 138, Copy.t(Copy.FORMATION_UNASSIGNED_COUNT) % host.pool.size(), 21, Draw.GOLD if host.pool.size() else Draw.PAPER)
	host._label(716, 137, Copy.t(Copy.FORMATION_UNASSIGNED_SKIP), 16, Draw.SUB)
	host._button("fill", 909, 113, 146, 36, Copy.t(Copy.FORMATION_AUTO_FILL), false, 16, not host.pool.is_empty())
	host._pager("pool", 1244, 115, host.pool_page, host._page_count(host.pool.size(), host.SLOTS))
	slots(host, -1, host.POOL_Y, host.pool, host.pool_page * host.SLOTS)
	host._box(524, 293, 892, 517, Draw.PANEL, Draw.EDGE)
	host._label(546, 333, Copy.t(Copy.FORMATION_TITLE) if squad_cap(host) == 1 else Copy.t(Copy.FORMATION_ORDER), 21)
	var deployed: int = ArmyRules.nonempty_count(host.state.squads)
	if squad_cap(host) == 1:
		host._label(654, 332, Copy.t(Copy.FORMATION_YEAR_LIMIT) % [cap_name(host), command_cap(host)], 15, Draw.SUB)
	else:
		host._label(654, 332, Copy.t(Copy.FORMATION_DEPLOYED_SUMMARY) % [
			deployed, squad_cap(host), command_cap(host), cap_name(host),
		], 15, Draw.SUB)
	if squad_cap(host) > 1 or host.state.squads.is_empty():
		host._button("new", 1053, 307, 158, 38, Copy.t(Copy.FORMATION_CREATE_TEAM) if squad_cap(host) == 1 else Copy.t(Copy.FORMATION_NEW_SQUAD),
			true, 17, can_create_squad(host))
	host._pager("teams", 1244, 310, host.team_page, host._page_count(host.state.squads.size(), host.TEAMS))
	if host.state.squads.is_empty():
		host._label(524, 554, Copy.t(Copy.FORMATION_NO_TEAM) if squad_cap(host) == 1 else Copy.t(Copy.FORMATION_NO_SQUAD),
			23, Draw.PAPER, 892, HORIZONTAL_ALIGNMENT_CENTER)
		host._label(524, 598, Copy.t(Copy.FORMATION_DRAG_HINT) if squad_cap(host) == 1 else Copy.t(Copy.FORMATION_NEW_THEN_DRAG),
			17, Draw.SUB, 892, HORIZONTAL_ALIGNMENT_CENTER)
		host._button("new_center", 875, 630, 190, 48, Copy.t(Copy.FORMATION_CREATE_TEAM) if squad_cap(host) == 1 else Copy.t(Copy.FORMATION_NEW_SQUAD), true, 18)
	for row in host.TEAMS:
		var i: int = host.team_page * host.TEAMS + row
		if i >= host.state.squads.size():
			break
		var y: int = host.FIRST_Y + row * host.ROW_H
		var members: Array = host.state.squads[i]
		host._box(544, y - 65, 850, 1, Draw.EDGE)
		host._label(546, y - 26, Copy.t(Copy.FORMATION_TEAM) if squad_cap(host) == 1 else Copy.t(Copy.FORMATION_SQUAD_N) % (i + 1), 19, Draw.GOLD)
		var used: int = points(host, members)
		var capacity: int = command_cap(host)
		Resources.draw(host, "population" if limits(host).get("metric", "command") == "population" else "command", 666, y - 45)
		host._label(696, y - 26, "%s  %d / %d" % [cap_name(host), used, capacity], 16, Draw.RED if used > capacity else Draw.MINT)
		if used == capacity:
			host._label(831, y - 26, Copy.t(Copy.FULL_SQUAD), 15, Draw.MINT)
		elif members.is_empty():
			host._label(831, y - 26, Copy.t(Copy.FORMATION_DROP_HINT), 15, Draw.SUB)
		if squad_cap(host) > 1:
			host._button("rise:%d" % i, 1160, y - 50, 72, 34, Copy.t(Copy.MOVE_UP), false, 16, i > 0)
			host._button("fall:%d" % i, 1241, y - 50, 72, 34, Copy.t(Copy.MOVE_DOWN), false, 16, i + 1 < host.state.squads.size())
		host._button("disband:%d" % i, 1322, y - 50, 72, 34, Copy.t(Copy.DISBAND))
		slots(host, i, y, members, 0)


static func slots(host, team: int, y: int, ids: Array, offset: int) -> void:
	var capacity: int = host.SLOTS if team < 0 else command_cap(host)
	var pitch: float = float(host.SLOT_W) if team < 0 else slot_width(host)
	var cell := 0
	var idx := offset
	while cell < capacity:
		var id: int = ids[idx] if idx < ids.size() else -1
		var span: int = command_cost(host, id) if team >= 0 and id >= 0 else 1
		var x: int = host.START_X + roundi(cell * pitch)
		var end_x: int = host.START_X + roundi((cell + span) * pitch)
		var area := Rect2(x, y, end_x - x, 72)
		host.areas["slot:%d:%d:%d" % [team, idx, id]] = area
		var hover: bool = area.has_point(host.pointer)
		var width: int = end_x - x - 5
		if id < 0:
			host._box(x, y, width, 70, Draw.INK, Draw.GOLD if hover else Draw.EDGE)
			host._label(x, y + 42, "+" if team < 0 else str(cell + 1), 15, Draw.SUB, width, HORIZONTAL_ALIGNMENT_CENTER)
		else:
			unit_card(host, x, y, width, id, span, team >= 0, hover or id == host.picked or host.right_targets.has(id))
		if hover and host.picked >= 0 and team >= 0 and id != host.picked:
			var after: bool = id >= 0 and host.pointer.x >= area.get_center().x
			host._box(end_x - 4 if after else x - 3, y, 3, 70, Draw.MINT)
		cell += span
		idx += 1


static func unit_card(host, x: int, y: int, width: int, id: int, span: int, in_formation: bool, active: bool) -> void:
	var kind: String = host.actors[id]
	var locked: bool = host.is_unit_locked(id)
	var recovering: bool = host.recovering_ids.has(id)
	var fill: Color = Color("#181c26") if locked else Draw.CARD
	var edge: Color = Color("#3a4254") if locked else (Draw.GOLD if active else Draw.EDGE)
	host._box(x, y, width, 70, fill, edge)
	var tint := Color(0.55, 0.58, 0.65, 0.68) if locked else Color.WHITE
	if span > 1:
		var portrait := 38 if width < 100 else 44
		var label_x := x + portrait + 6
		host._portrait(kind, x + 5, y + 9, portrait, tint)
		host._label(label_x, y + 27, host.rules.monsters[kind].name, 14 if width < 100 else 15, Draw.SUB if locked else Draw.PAPER)
		host._label(label_x, y + 48, "#%d" % id, 13, Draw.SUB)
	else:
		var portrait := mini(44, width)
		host._portrait(kind, x + (width - portrait) / 2, y + 1, portrait, tint)
		host._label(x, y + 61, "#%d" % id, 14, Draw.SUB if locked else Draw.PAPER, width, HORIZONTAL_ALIGNMENT_CENTER)
	if locked:
		var badge := Copy.t(Copy.RECOVERY) if recovering else Copy.t(Copy.FOUGHT)
		host._box(x + 2, y + 2, width - 4, 17, Color("#10131de0"))
		host._label(x + 2, y + 15, badge, 11, Draw.RED if recovering else Draw.GOLD, width - 4, HORIZONTAL_ALIGNMENT_CENTER)
		if recovering:
			var until: Vector2i = host.recovering_ids[id]
			host._box(x + 2, y + 51, width - 4, 17, Color("#10131de0"))
			host._label(x + 2, y + 64, Copy.t(Copy.FORMATION_RETURN_MONTH) % until.y, 11, Draw.SUB, width - 4, HORIZONTAL_ALIGNMENT_CENTER)
		return
	if in_formation:
		var segment := float(width) / span
		for i in span:
			var start := roundi(i * segment)
			var end := roundi((i + 1) * segment)
			host._box(x + start + 3, y + 64, end - start - 6, 3, Draw.GOLD if active else Draw.MINT)
	elif command_cost(host, id) > 1:
		host._box(x + width - 17, y + 3, 14, 18, Draw.PANEL)
		host._label(x + width - 17, y + 17, str(command_cost(host, id)), 13, Draw.GOLD, 14, HORIZONTAL_ALIGNMENT_CENTER)


static func assign_pool(host) -> void:
	# Keep existing ranks intact and append each available unit to the first team with space.
	var teams: Array = host.state.squads.duplicate(true)
	for id in host.pool:
		if host.is_unit_locked(id):
			continue
		var dest: int = first_joinable(host, teams, command_cost(host, id))
		if dest < 0:
			continue
		if dest == teams.size():
			teams.append([])
		teams[dest].append(id)
	host._commit(teams)
