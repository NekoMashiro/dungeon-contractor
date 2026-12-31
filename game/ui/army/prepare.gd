extends RefCounted
## Year-end preparation: locked hero lineup and crystal-ball forecast.
const Copy = preload("res://copy.gd")

const HoverDetail = preload("res://ui/hover_detail.gd")
const Draw = preload("res://ui/draw.gd")
const RelicIcons = preload("res://ui/relic_icons.gd")


static func garrison_desc(desc: String) -> String:
	var garrison := Copy.t(Copy.GARRISON)
	var out := desc
	out = out.replace(Copy.t(Copy.PREPARE_TERM_YOUR_TEAM), garrison)
	out = out.replace(Copy.t(Copy.PREPARE_TERM_TEAM), garrison)
	out = out.replace(Copy.t(Copy.PREPARE_TERM_YOUR_FRONT), Copy.t(Copy.PREPARE_TERM_GARRISON_FRONT))
	out = out.replace(Copy.t(Copy.PREPARE_TERM_YOUR_BACK), Copy.t(Copy.PREPARE_TERM_GARRISON_BACK))
	out = out.replace(Copy.t(Copy.PREPARE_TERM_YOUR_LAST), Copy.t(Copy.PREPARE_TERM_GARRISON_LAST))
	out = out.replace(Copy.t(Copy.PREPARE_TERM_YOUR_MONSTER), garrison)
	out = out.replace(Copy.t(Copy.PREPARE_TERM_EACH_TEAM_MONSTER), Copy.t(Copy.PREPARE_TERM_EACH_GARRISON))
	out = out.replace(Copy.t(Copy.PREPARE_TERM_LIVING_TEAM_MONSTER), Copy.t(Copy.PREPARE_TERM_LIVING_GARRISON))
	return out


static func header(host) -> void:
	host._label(32, 51, Copy.t(Copy.PREPARE_YEAR_END_TITLE), 28, Draw.GOLD)
	host._label(298, 50, Copy.t(Copy.PREPARE_HEROES_ARRIVED) % host.state.year, 21)
	host._label(860, 50, Copy.t(Copy.PREPARE_DEPLOY_COUNTS) % [
		host.state.units.size() - host.pool.size(), host.pool.size(),
	], 19, Draw.MINT, 366, HORIZONTAL_ALIGNMENT_RIGHT)
	host._button("relics", 1244, 17, 172, 46, Copy.t(Copy.PREPARE_OWNED_RELICS) % host.state.get("relics", []).size(), false, 17)


static func _hero_row_h(host, count: int) -> int:
	if count > 10:
		return 42
	if count > 8:
		return 46
	return int(host.HERO_ROW_H)


static func invaders(host) -> void:
	var wave: Array = host.state.hero_lineup.heroes
	host._box(24, 100, 480, 710, Draw.PANEL, Draw.EDGE)
	host._label(42, 137, Copy.t(Copy.PREPARE_HERO_LINEUP) % host.state.hero_lineup.name, 21)
	host._label(374, 136, Copy.t(Copy.PREPARE_HERO_COUNT) % wave.size(), 16, Draw.SUB)
	host._label(42, 167, Copy.t(Copy.PREPARE_HOVER_HINT), 16, Draw.SUB)
	var row_h := _hero_row_h(host, wave.size())
	var dense := row_h <= 42
	var compact := row_h < int(host.HERO_ROW_H)
	for i in wave.size():
		var kind: String = wave[i]
		var hero: Dictionary = host.rules.heroes[kind]
		var y: int = 180 + i * row_h
		host._box(36, y, 456, row_h - 4, Draw.CARD)
		host.detail_areas["hero:%d" % i] = Rect2(36, y, 456, row_h - 4)
		host._label(43, y + (25 if dense else (34 if compact else 30)), "%02d" % (i + 1), 16 if dense else 17, Draw.GOLD)
		host._portrait(kind, 74, y + (3 if dense else (2 if compact else 3)), 32 if dense else (36 if compact else 40))
		host._label(119, y + (15 if dense else (16 if compact else 18)), hero.name, 15 if dense else 17)
		host._label(208 if dense else 212, y + (15 if dense else (16 if compact else 18)), HoverDetail.ability_target(hero), 14 if dense else 15, Draw.MINT)
		host._label(119, y + (32 if dense else (34 if compact else 38)), Copy.t(Copy.PREPARE_HERO_STATS) % [
			hero.hp, hero.attack, hero.armor, str(hero.interval_ms / 1000.0),
		], 14 if dense else 15, Draw.SUB)
	crystal(host)


static func crystal(host) -> void:
	var wave: Array = host.state.hero_lineup.heroes
	var row_h := _hero_row_h(host, wave.size())
	var y: int = 180 + wave.size() * row_h + 8
	var h: int = mini(146, 810 - y - 8)
	host._box(36, y, 456, h, Draw.CARD, Draw.GOLD)
	host._label(48, y + 26, Copy.t(Copy.ORACLE_BALL), 18, Draw.GOLD)
	if host.oracle_pending or host.oracle.is_empty():
		host._label(48, y + 58, Copy.t(Copy.PREPARE_UPDATING), 22, Draw.SUB)
		host._label(48, y + 86, Copy.t(Copy.PREPARE_SIMULATING), 14, Draw.SUB)
	else:
		var title: String = str(host.oracle.get("title", Copy.t(Copy.CANNOT_PREDICT)))
		var tint: Color = Draw.MINT if host.oracle.get("won", false) else Draw.RED
		if host.oracle.get("status", "") in ["empty", "error", "illegal"]:
			tint = Draw.GOLD if host.oracle.status != "error" else Draw.SUB
		host._label(48, y + 58, title, 22, tint)
		var summary := str(host.oracle.get("summary", ""))
		if summary.is_empty() and host.oracle.get("status", "") == "error":
			summary = str(host.oracle.get("reason", ""))
		if not summary.is_empty():
			host._label(48, y + 84, summary, 15, Draw.SUB)
	if h >= 114:
		var has_sanatorium: bool = host.state.get("relics", []).has("GIFT_SANATORIUM") and not bool(host.state.get("relic_flags", {}).get("sanatorium_used", false))
		var note := Copy.t(Copy.PREPARE_SANATORIUM_YEAR) if has_sanatorium else Copy.t(Copy.PREPARE_RECOVERY_YEAR)
		host._label(48, y + h - 14, note, 13, Draw.MINT if has_sanatorium else Draw.SUB, 432)


static func camp_header(host) -> void:
	var site: Dictionary = host.camp_site
	var tier := int(site.get("payload", {}).get("tier", 1))
	var tier_cn: String = str(["", Copy.t(Copy.TIER_LOW), Copy.t(Copy.TIER_MID), Copy.t(Copy.TIER_HIGH)][clampi(tier, 1, 3)])
	host._label(32, 51, Copy.t(Copy.PREPARE_CAMP_TITLE) % str(site.get("name", Copy.t(Copy.CAMP))), 26, Draw.GOLD)
	host._label(384, 50, Copy.t(Copy.PREPARE_CAMP_DATE) % [tier_cn, int(host.state.year), int(host.state.month)], 19, Draw.SUB)
	var deployed_n: int = host.state.units.size() - host.pool.size()
	host._label(708, 50, Copy.t(Copy.PREPARE_CAMP_COUNTS) % [deployed_n, host.recovering_ids.size()], 18, Draw.MINT, 344, HORIZONTAL_ALIGNMENT_RIGHT)
	host._button("relics", 1068, 17, 156, 46, Copy.t(Copy.PREPARE_RELIC_COUNT) % host.state.get("relics", []).size(), false, 17)
	host._button("close", 1238, 17, 178, 46, Copy.t(Copy.BACK_TO_DUNGEON), false, 18)


static func _group_garrison(garrison: Array) -> Array:
	var runs: Array = []
	for raw in garrison:
		var mtype := str(raw)
		if not runs.is_empty() and str(runs[runs.size() - 1].type) == mtype:
			runs[runs.size() - 1].count = int(runs[runs.size() - 1].count) + 1
		else:
			runs.append({"type": mtype, "count": 1})
	return runs


static func camp_panel(host) -> void:
	var site: Dictionary = host.camp_site
	var payload: Dictionary = site.get("payload", {})
	var garrison: Array = payload.get("garrison", [])
	var relic_id := str(payload.get("relic_id", ""))
	var rdef: Dictionary = host.rules.relics.get(relic_id, {})
	var connected := bool(site.get("connected", false))
	var month := int(host.state.month)
	var max_month := int(host.rules.globals.get("CAMP_MAX_MONTH", 10))

	host._box(24, 100, 480, 710, Draw.PANEL, Draw.EDGE)
	host._label(42, 134, Copy.t(Copy.PREPARE_GARRISON_LINEUP), 20, Draw.PAPER)
	host._label(364, 134, Copy.t(Copy.PREPARE_TOTAL_COUNT) % garrison.size(), 16, Draw.SUB, 120, HORIZONTAL_ALIGNMENT_RIGHT)

	var y := 152
	if not connected:
		host._box(36, y, 456, 34, Color("#3a2024"), Draw.RED)
		host._label(48, y + 23, Copy.t(Copy.PREPARE_CAMP_SCOUTED_ONLY), 14, Draw.RED)
		y += 42
	elif month > max_month:
		host._box(36, y, 456, 34, Color("#3a2024"), Draw.RED)
		host._label(48, y + 23, Copy.t(Copy.PREPARE_CAMP_MONTH_LOCKED), 14, Draw.RED)
		y += 42

	var runs := _group_garrison(garrison)
	for i in runs.size():
		var run: Dictionary = runs[i]
		var mtype := str(run.type)
		var cnt := int(run.count)
		var m: Dictionary = host.rules.get("camp_monsters", {}).get(mtype, {})
		host._box(36, y, 456, 62, Draw.CARD, Draw.EDGE)
		host.detail_areas["camp_enemy:" + mtype] = Rect2(36, y, 456, 62)
		host._box(44, y + 9, 44, 44, Color("#4a1f2b"), Draw.RED)
		host._label(44, y + 39, str(m.get("name", mtype)).left(1), 22, Draw.PAPER, 44, HORIZONTAL_ALIGNMENT_CENTER)
		host._label(98, y + 25, "%s  ×  %d" % [str(m.get("name", mtype)), cnt], 18, Draw.GOLD)
		host._label(270, y + 25, HoverDetail.ability_target(m), 14, Draw.MINT, 210, HORIZONTAL_ALIGNMENT_RIGHT)
		host._label(98, y + 49, Copy.t(Copy.PREPARE_CAMP_STATS) % [
			int(m.get("hp", 0)), int(m.get("attack", 0)), int(m.get("armor", 0)), int(m.get("interval_ms", 1000)) / 1000.0,
		], 14, Draw.SUB)
		y += 68

	# Bound Camp Skill / Reward Relic box
	y = maxi(y + 6, 392)
	host._box(36, y, 456, 180, Draw.CARD, Draw.VIOLET)
	RelicIcons.draw_framed(host, relic_id, 48, y + 12, 48, 4, Draw.VIOLET)
	host._label(116, y + 30, Copy.t(Copy.PREPARE_CAMP_SKILL_REWARD), 15, Draw.VIOLET, 364)
	host._label(116, y + 58, "#%02d  %s" % [int(rdef.get("order", 0)), str(rdef.get("name", relic_id))], 20, Draw.GOLD, 364)
	Draw.wrapped_label(host, 48, y + 86, Copy.t(Copy.PREPARE_CAMP_GARRISON_DESC) % garrison_desc(str(rdef.get("desc", ""))), 432, 14, Draw.PAPER, 3)
	Draw.wrapped_label(host, 48, y + 150, Copy.t(Copy.PREPARE_CAMP_AFTER_WIN), 432, 13, Draw.SUB, 2)

	# Crystal Ball + Recovery / Labor Impact Preview
	var cy := y + 190
	var ch := 810 - cy - 12
	host._box(36, cy, 456, ch, Draw.CARD, Draw.GOLD)
	host._label(48, cy + 28, Copy.t(Copy.PREPARE_ORACLE_CAMP), 17, Draw.GOLD)
	if host.oracle_pending or host.oracle.is_empty():
		host._label(48, cy + 58, Copy.t(Copy.PREPARE_UPDATING), 22, Draw.SUB)
		host._label(48, cy + 86, Copy.t(Copy.PREPARE_SIMULATING), 14, Draw.SUB)
	else:
		var title: String = str(host.oracle.get("title", Copy.t(Copy.CANNOT_PREDICT)))
		var tint: Color = Draw.MINT if host.oracle.get("won", false) else Draw.RED
		if host.oracle.get("status", "") in ["empty", "error", "illegal"]:
			tint = Draw.GOLD if host.oracle.status != "error" else Draw.SUB
		host._label(48, cy + 62, title, 22, tint)
		var summary := str(host.oracle.get("summary", ""))
		if summary.is_empty():
			summary = str(host.oracle.get("reason", ""))
		if not summary.is_empty():
			host._label(48, cy + 90, summary, 14, Draw.SUB)

	# Pre-battle recovery & labor impact line (baseline §4.1)
	var Month := preload("res://domain/economy/month.gd")
	var deployed_labor := 0
	var cur_y := int(host.state.year)
	for sq in host.state.squads:
		for uid in sq:
			var uobj: Dictionary = host.unit_by_id.get(uid, {})
			if Month.is_unit_working(uobj, cur_y, month):
				var mtype: String = host.actors.get(uid, "")
				deployed_labor += int(host.rules.monsters.get(mtype, {}).get("labor", 0))
	var has_sanatorium: bool = host.state.get("relics", []).has("GIFT_SANATORIUM") and not bool(host.state.get("relic_flags", {}).get("sanatorium_used", false))
	var rec_y := cy + 120
	if has_sanatorium:
		Draw.wrapped_label(host, 48, rec_y,
			Copy.t(Copy.PREPARE_SANATORIUM_CAMP), 432, 14, Draw.MINT, 2)
	else:
		var rec_months := int(host.rules.globals.get("RECOVERY_MONTHS", 2))
		var total_m := (int(host.state.year) - 1) * 12 + (month - 1) + rec_months
		var ret_y := total_m / 12 + 1
		var ret_m := (total_m % 12) + 1
		Draw.wrapped_label(host, 48, rec_y,
			Copy.t(Copy.PREPARE_RECOVERY_CAMP) % [
				rec_months, ret_y, ret_m, deployed_labor
			], 432, 14, Draw.GOLD, 2)
