extends Control
## Year report. Draws annual totals and defense results; input stays on the scene root.
const Copy = preload("res://copy.gd")

const Draw = preload("res://ui/draw.gd")

var host


func bind(owner) -> void:
	host = owner
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)


func _draw() -> void:
	if host == null or host.state.is_empty() or host.modal != "report":
		return
	host.areas.clear()
	Draw.box(self, 0, 0, 1440, 900, Draw.INK)
	var result: Dictionary = host.state.result
	var annual: Dictionary = host.state.history.back()
	var totals: Dictionary = annual.totals
	Draw.label(self, 92, 79, Copy.t(Copy.REPORT_TITLE) % host.state.year, 21, Draw.GOLD)
	var titles := {"continue": Copy.t(Copy.OBSERVE_REPORT_HELD), "defeat": Copy.t(Copy.OBSERVE_REPORT_FALLEN), "victory": Copy.t(Copy.OBSERVE_REPORT_VICTORY)}
	if host.state.debug_used:
		titles.victory = Copy.t(Copy.REPORT_TEST_CLEAR)
	Draw.label(self, 92, 150, titles[host.state.ending], 40, Draw.MINT if result.won else Draw.RED)
	for entry in host.state.history:
		var x: int = 600 + (int(entry.year) - 1) * 258
		Draw.label(self, x, 78, Copy.t(Copy.REPORT_YEAR_LINE) % [entry.year, Copy.t(Copy.HELD) if entry.won else Copy.t(Copy.FALLEN), entry.gold],
			17, Draw.MINT if entry.won else Draw.RED)
	Draw.right(self, 1344, 146, Copy.t(Copy.REPORT_HERO_HP_LEFT) % result.remaining, 21)
	Draw.box(self, 92, 200, 470, 512, Draw.PANEL, Draw.EDGE)
	Draw.label(self, 124, 251, Copy.t(Copy.REPORT_YEAR_BALANCE), 24, Draw.GOLD)
	var event_spend: int = int(totals.get("shop_buy", 0)) + int(totals.get("ruin_start", 0))
	var loan_net: int = int(totals.get("gift_loan", 0)) + int(totals.get("loan_repay", 0))
	var rows := [
		[Copy.t(Copy.REPORT_PRODUCTION), totals.get("income", 0)],
		[Copy.t(Copy.REPORT_BUILD_SPEND), totals.get("build", 0)],
		[Copy.t(Copy.REPORT_REFUNDS), totals.get("cancel", 0) + totals.get("cancel_recruit", 0) + totals.get("demolish", 0)],
		[Copy.t(Copy.REPORT_YEAR_END_GOLD), host.state.gold],
		[Copy.t(Copy.RECRUIT_MONSTER_TOTAL), host.state.units.size()],
		[Copy.t(Copy.RECRUIT_MONTH_LABOR), host.state.labor],
	]
	if event_spend != 0:
		rows.insert(2, [Copy.t(Copy.REPORT_EVENT_SPEND), event_spend])
	if loan_net != 0:
		rows.insert(1, [Copy.t(Copy.REPORT_LOAN), loan_net])
	if int(totals.get("upkeep", 0)) != 0:
		rows.insert(1, [Copy.t(Copy.REPORT_UPKEEP), totals.upkeep])
	if totals.has("debug_gold"):
		rows.insert(3, [Copy.t(Copy.REPORT_CHEAT_GOLD), totals.debug_gold])
	var row_height: int = 46 if rows.size() > 8 else 52
	for i in rows.size():
		Draw.label(self, 124, 306 + i * row_height, rows[i][0], 19, Draw.SUB)
		Draw.right(self, 523, 306 + i * row_height, str(rows[i][1]), 20)
	Draw.box(self, 588, 200, 756, 512, Draw.PANEL, Draw.EDGE)
	Draw.label(self, 620, 251, Copy.t(Copy.REPORT_DEFENSE), 24, Draw.GOLD)
	Draw.right(self, 1306, 251, Copy.t(Copy.PREPARE_HERO_LINEUP) % annual.hero_lineup.name, 19, Draw.SUB)
	var encounters: Array = result.encounters
	if encounters.is_empty():
		Draw.label(self, 620, 370, Copy.t(Copy.REPORT_NO_DEFENDERS), 21, Draw.RED)
	for i in 6:
		var n: int = host.report_page * 6 + i
		if n >= encounters.size():
			break
		var row: Dictionary = encounters[n]
		Draw.label(self, 620, 314 + i * 43, Copy.t(Copy.REPORT_FIGHT_TIME_DAMAGE) % [row.duration / 1000.0, row.damage], 19)
		Draw.right(self, 1306, 314 + i * 43, Copy.t(Copy.REPORT_HERO_HP_LEFT_SHORT) % row.remaining, 18, Draw.SUB)
	var wave: Array = annual.hero_lineup.heroes
	for i in wave.size():
		Draw.label(self, 620 + (i % 6) * 114, 582 + (i / 6) * 29,
			"%02d  %s" % [i + 1, host.rules.heroes[wave[i]].name], 16, Draw.SUB)
	if host.report_page > 0:
		Draw.hud_button(self, host.areas, host.over, "earlier", 620, 644, 126, 42, Copy.t(Copy.PREV_PAGE))
	if encounters.size() > (host.report_page + 1) * 6:
		Draw.hud_button(self, host.areas, host.over, "later", 1180, 644, 126, 42, Copy.t(Copy.NEXT_PAGE))
	var advancing: bool = str(host.state.ending) == "continue"
	var san_waived := bool(host.state.get("last_recovery", {}).get("waived", false))
	var notes := {
		"continue": Copy.t(Copy.REPORT_SANATORIUM_NOTE) if san_waived else Copy.t(Copy.REPORT_RECOVERY_NOTE),
		"victory": Copy.t(Copy.OBSERVE_VICTORY_NOTE),
		"defeat": Copy.t(Copy.REPORT_DEFEAT_NOTE) % host.state.year,
	}
	if host.state.debug_used and host.state.ending == "victory":
		notes.victory = Copy.t(Copy.REPORT_VICTORY_CHEAT)
	Draw.label(self, 92, 796, notes[host.state.ending], 19, Draw.SUB)
	Draw.hud_button(self, host.areas, host.over, "cheats", 92, 834, 122, 42,
		Copy.t(Copy.INTEL_CHEAT_USED) if host.state.debug_used else Copy.t(Copy.CHEAT_PANEL), host.state.debug_used, false, 15)
	Draw.hud_button(self, host.areas, host.over, "export_log", 234, 834, 176, 42, Copy.t(Copy.REPORT_EXPORT_LOG))
	Draw.label(self, 430, 862, host.export_status, 16, Draw.MINT)
	Draw.hud_button(self, host.areas, host.over, "replay", 786, 754, 250, 70, Copy.t(Copy.REPORT_REPLAY), true, false, 21)
	Draw.hud_button(self, host.areas, host.over, "next_year" if advancing else "yes", 1064, 754, 280, 70,
		Copy.t(Copy.REPORT_NEXT_YEAR) if advancing else Copy.t(Copy.RESTART), false, true, 21)
