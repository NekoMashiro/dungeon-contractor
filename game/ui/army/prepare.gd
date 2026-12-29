extends RefCounted
## Year-end preparation: locked hero lineup and crystal-ball forecast.

const HoverDetail = preload("res://ui/hover_detail.gd")
const Draw = preload("res://ui/draw.gd")


static func header(host) -> void:
	host._label(32, 51, "年末 · 防御准备", 28, Draw.GOLD)
	host._label(298, 50, "第 %d 年   /   勇者已抵达地下城" % host.state.year, 21)
	host._label(860, 50, "%d 名出战   /   %d 名未编组" % [
		host.state.units.size() - host.pool.size(), host.pool.size(),
	], 19, Draw.MINT, 366, HORIZONTAL_ALIGNMENT_RIGHT)
	host._button("relics", 1244, 17, 172, 46, "已持遗物 (%d)" % host.state.get("relics", []).size(), false, 17)


static func _hero_row_h(host, count: int) -> int:
	if count > 10:
		return 42
	if count > 8:
		return 46
	return int(host.HERO_ROW_H)


static func invaders(host) -> void:
	var wave: Array = host.state.hero_lineup.heroes
	host._box(24, 100, 480, 710, Draw.PANEL, Draw.EDGE)
	host._label(42, 137, "勇者阵容 · %s" % host.state.hero_lineup.name, 21)
	host._label(374, 136, "%d 名勇者" % wave.size(), 16, Draw.SUB)
	host._label(42, 167, "悬停查看选敌方式和技能。", 16, Draw.SUB)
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
		host._label(119, y + (32 if dense else (34 if compact else 38)), "生命 %d     攻击 %d     护甲 %d     间隔 %s 秒" % [
			hero.hp, hero.attack, hero.armor, str(hero.interval_ms / 1000.0),
		], 14 if dense else 15, Draw.SUB)
	crystal(host)


static func crystal(host) -> void:
	var wave: Array = host.state.hero_lineup.heroes
	var row_h := _hero_row_h(host, wave.size())
	var y: int = 180 + wave.size() * row_h + 8
	var h: int = mini(146, 810 - y - 8)
	host._box(36, y, 456, h, Draw.CARD, Draw.GOLD)
	host._label(48, y + 26, "水晶球", 18, Draw.GOLD)
	if host.oracle_pending or host.oracle.is_empty():
		host._label(48, y + 58, "更新中", 22, Draw.SUB)
		host._label(48, y + 86, "正在按当前编队推演。", 14, Draw.SUB)
	else:
		var title: String = str(host.oracle.get("title", "无法预测"))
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
		var note := "王城疗养院生效：本场首战将自动消耗，免除次年 1～2 月疗养。" if has_sanatorium else "战后参战单位次年 1～2 月疗养，3 月初归队（不追溯扣 12 月劳力）。"
		host._label(48, y + h - 14, note, 13, Draw.MINT if has_sanatorium else Draw.SUB, 432)


static func camp_header(host) -> void:
	var site: Dictionary = host.camp_site
	var tier := int(site.get("payload", {}).get("tier", 1))
	var tier_cn: String = str(["", "初级", "中级", "高级"][clampi(tier, 1, 3)])
	host._label(32, 51, "远古营地 · %s" % str(site.get("name", "营地")), 26, Draw.GOLD)
	host._label(384, 50, "%s营地   /   第 %d 年 %02d 月" % [tier_cn, int(host.state.year), int(host.state.month)], 19, Draw.SUB)
	var deployed_n: int = host.state.units.size() - host.pool.size()
	host._label(708, 50, "%d 名出战 · %d 名疗养" % [deployed_n, host.recovering_ids.size()], 18, Draw.MINT, 344, HORIZONTAL_ALIGNMENT_RIGHT)
	host._button("relics", 1068, 17, 156, 46, "遗物 (%d)" % host.state.get("relics", []).size(), false, 17)
	host._button("close", 1238, 17, 178, 46, "返回地下城", false, 18)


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
	host._label(42, 134, "守军阵容（从左到右站位）", 20, Draw.PAPER)
	host._label(364, 134, "共 %d 名" % garrison.size(), 16, Draw.SUB, 120, HORIZONTAL_ALIGNMENT_RIGHT)

	var y := 152
	if not connected:
		host._box(36, y, 456, 34, Color("#3a2024"), Draw.RED)
		host._label(48, y + 23, "仅已侦察，尚未与核心道路连通，挖通后才可出征。", 14, Draw.RED)
		y += 42
	elif month > max_month:
		host._box(36, y, 456, 34, Color("#3a2024"), Draw.RED)
		host._label(48, y + 23, "11～12 月禁止出征远古营地，请留力准备年末防御。", 14, Draw.RED)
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
		host._label(98, y + 49, "生命 %d   攻击 %d   护甲 %d   间隔 %.1f 秒" % [
			int(m.get("hp", 0)), int(m.get("attack", 0)), int(m.get("armor", 0)), int(m.get("interval_ms", 1000)) / 1000.0,
		], 14, Draw.SUB)
		y += 68

	# Bound Camp Skill / Reward Relic box
	y = maxi(y + 6, 392)
	host._box(36, y, 456, 128, Draw.CARD, Draw.VIOLET)
	host._label(48, y + 26, "营地技能 & 胜出奖励遗物", 15, Draw.VIOLET)
	host._label(48, y + 52, "#%02d  %s" % [int(rdef.get("order", 0)), str(rdef.get("name", relic_id))], 20, Draw.GOLD)
	Draw.wrapped_label(host, 48, y + 76, str(rdef.get("desc", "")), 432, 14, Draw.PAPER, 3)

	# Crystal Ball + Recovery / Labor Impact Preview
	var cy := y + 138
	var ch := 810 - cy - 12
	host._box(36, cy, 456, ch, Draw.CARD, Draw.GOLD)
	host._label(48, cy + 28, "水晶球预测（只读 · 仅胜可出征）", 17, Draw.GOLD)
	if host.oracle_pending or host.oracle.is_empty():
		host._label(48, cy + 62, "推演中...", 21, Draw.SUB)
	else:
		var title: String = str(host.oracle.get("title", "无法预测"))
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
			"王城疗养院生效：本场首战免除疗养，不扣当月劳力（参战单位本月仍不可二次出征）。", 432, 14, Draw.MINT, 2)
	else:
		var rec_months := int(host.rules.globals.get("RECOVERY_MONTHS", 2))
		var total_m := (int(host.state.year) - 1) * 12 + (month - 1) + rec_months
		var ret_y := total_m / 12 + 1
		var ret_m := (total_m % 12) + 1
		Draw.wrapped_label(host, 48, rec_y,
			"战后全员疗养 %d 月：预计第 %d 年 %02d 月初归队 · 当月立刻减少 %d 点可用劳力（不改金矿设置）。" % [
				rec_months, ret_y, ret_m, deployed_labor
			], 432, 14, Draw.GOLD, 2)
