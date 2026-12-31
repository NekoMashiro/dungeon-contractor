extends RefCounted
## Management-phase roster & blueprint summary panel for the army overlay.
const Copy = preload("res://copy.gd")

const Resources = preload("res://ui/resources.gd")
const Draw = preload("res://ui/draw.gd")


static func header(host) -> void:
	host._label(32, 51, Copy.t(Copy.RECRUIT_TITLE), 28, Draw.GOLD)
	var rec_n: int = host.recovering_ids.size()
	var units_str := Copy.t(Copy.RECRUIT_COUNT) % host.state.units.size() if rec_n == 0 else Copy.t(Copy.RECRUIT_COUNT_RECOVERING) % [host.state.units.size(), rec_n]
	var summary := [
		[206, Copy.t(Copy.GOLD), str(host.state.gold), Draw.GOLD, "gold"],
		[354, Copy.t(Copy.RECRUIT_MONTH_LABOR), Copy.t(Copy.RECRUIT_LABOR_PER_MONTH) % host.state.labor, Draw.MINT, "labor"],
		[558, Copy.t(Copy.RECRUIT_MONSTER_TOTAL), units_str, Draw.PAPER, "population"],
		[748, Copy.t(Copy.RECRUIT_DEPLOYED), "%d / %d" % [host.state.units.size() - host.pool.size(), host.state.units.size()], Draw.MINT, ""],
		[906, Copy.t(Copy.RECRUIT_CALENDAR), Copy.t(Copy.RECRUIT_DATE) % [host.state.year, host.state.month], Draw.PAPER, ""],
	]
	for item in summary:
		host._box(item[0] - 18, 18, 1, 44, Draw.EDGE)
		var text_x: int = item[0]
		if item[4] != "":
			Resources.draw(host, item[4], text_x, 28)
			text_x += 32
		host._label(text_x, 29, item[1], 15, Draw.SUB)
		host._label(text_x, 60, item[2], 22, item[3])
	host._button("relics", 1084, 17, 140, 46, Copy.t(Copy.PREPARE_RELIC_COUNT) % host.state.get("relics", []).size(), false, 17)
	host._button("close", 1238, 17, 178, 46, Copy.t(Copy.BACK_TO_DUNGEON), true, 18)


static func recruitment(host) -> void:
	host._box(24, 100, 480, 438, Draw.PANEL, Draw.EDGE)
	host._label(42, 133, Copy.t(Copy.RECRUIT_ROSTER), 21)
	var kinds: Array = host.rules.monsters.keys()
	host._pager("recruit_page", 334, 109, host.recruit_page, host._page_count(kinds.size(), host.RECRUITS_PER_PAGE))
	host._label(42, 159, Copy.t(Copy.RECRUIT_ROSTER_HINT), 15, Draw.SUB)
	var y := 172
	for i in range(host.recruit_page * host.RECRUITS_PER_PAGE,
			mini(kinds.size(), (host.recruit_page + 1) * host.RECRUITS_PER_PAGE)):
		var kind: String = kinds[i]
		var monster: Dictionary = host.rules.monsters[kind]
		var owned := int(host.state.roster.get(kind, 0))
		host._box(36, y, 456, 86, Draw.CARD)
		host.detail_areas["recruit_detail:" + kind] = Rect2(36, y, 456, 86)
		host._portrait(kind, 44, y + 13, 52)
		host._label(104, y + 25, monster.name, 18, Draw.GOLD if owned > 0 else Draw.PAPER)
		host._label(218, y + 25, Copy.t(Copy.RECRUIT_POP_LABOR) % [monster.population, monster.labor], 15, Draw.SUB)
		host._label(384, y + 25, Copy.t(Copy.RECRUIT_OWNED_COUNT) % owned, 16, Draw.MINT if owned > 0 else Draw.SUB, 96, HORIZONTAL_ALIGNMENT_RIGHT)
		host._label(104, y + 51, Copy.t(Copy.PREPARE_CAMP_STATS) % [
			monster.hp, monster.attack, monster.armor, monster.interval_ms / 1000.0,
		], 15, Draw.SUB)
		var note := Copy.t(Copy.RECRUIT_TARGET_FRONT)
		match str(monster.get("ability", "")):
			"corrode": note = Copy.t(Copy.RECRUIT_SKILL_CORRODE) % int(monster.get("effect", 0))
			"lowest_armor": note = Copy.t(Copy.RECRUIT_SKILL_LOW_ARMOR) % int(monster.get("target_count", 1))
			"stun": note = Copy.t(Copy.RECRUIT_SKILL_STUN) % (int(monster.get("effect", 0)) / 1000.0)
		host._label(104, y + 75, note, 14, Draw.MINT if monster.has("ability") else Draw.SUB)
		y += 89


static func queue(host) -> void:
	var owned_bps: Array = host.state.get("owned_blueprints", [])
	host._box(24, 554, 480, 256, Draw.PANEL, Draw.EDGE)
	host._label(42, 590, Copy.t(Copy.RECRUIT_BLUEPRINT_LIB) % owned_bps.size(), 20)
	host._pager("queue", 334, 566, host.queue_page, host._page_count(owned_bps.size(), host.ORDERS))
	host._label(42, 620, Copy.t(Copy.RECRUIT_BLUEPRINT_HINT), 14, Draw.SUB)
	if owned_bps.is_empty():
		host._label(24, 722, Copy.t(Copy.RECRUIT_NO_BLUEPRINTS), 18, Draw.SUB, 480, HORIZONTAL_ALIGNMENT_CENTER)
		return
	for row in host.ORDERS:
		var i: int = host.queue_page * host.ORDERS + row
		if i >= owned_bps.size():
			break
		var bp: Dictionary = owned_bps[i]
		var y: int = 634 + row * 56
		host._box(42, y, 442, 1, Draw.EDGE)
		var status_text: String = str({"available": Copy.t(Copy.BUILDABLE), "queued": Copy.t(Copy.UNDER_CONSTRUCTION), "built": Copy.t(Copy.COMPLETED)}.get(str(bp.status), str(bp.status)))
		var status_color: Color = {"available": Draw.GOLD, "queued": Draw.MINT, "built": Draw.SUB}.get(str(bp.status), Draw.PAPER)
		var cells: Array = host.rules.get("shapes", {}).get(str(bp.shape), [])
		var mw := 0
		var mh := 0
		for c in cells:
			mw = maxi(mw, int(c[0]))
			mh = maxi(mh, int(c[1]))
		host._label(44, y + 23, Copy.t(Copy.RECRUIT_BLUEPRINT_CARD) % [bp.name, mw + 1, mh + 1, bp.cost, bp.work], 16)
		host._label(392, y + 23, status_text, 15, status_color, 90, HORIZONTAL_ALIGNMENT_RIGHT)
		var parts: Array = []
		for g in bp.grants:
			var mname := str(host.rules.monsters[g.type].name)
			parts.append("%s×%d" % [mname, int(g.count)])
		host._label(44, y + 46, Copy.t(Copy.RECRUIT_GRANTS_PREFIX) + "、".join(parts), 14, Draw.MINT)
