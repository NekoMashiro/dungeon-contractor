extends Control
## Year report. Draws annual totals and defense results; input stays on the scene root.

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
	Draw.label(self, 92, 79, "地城承包商    /    第 %d 年年报" % host.state.year, 21, Draw.GOLD)
	var titles := {"continue": "成功守住地下城", "defeat": "地下城失守", "victory": "三年防御成功 · 通关"}
	if host.state.debug_used:
		titles.victory = "最后一年防御成功 · 测试通关"
	Draw.label(self, 92, 150, titles[host.state.ending], 40, Draw.MINT if result.won else Draw.RED)
	for entry in host.state.history:
		var x: int = 600 + (int(entry.year) - 1) * 258
		Draw.label(self, x, 78, "第 %d 年   %s   %d 金" % [entry.year, "守住" if entry.won else "失守", entry.gold],
			17, Draw.MINT if entry.won else Draw.RED)
	Draw.right(self, 1344, 146, "勇者剩余生命   %d" % result.remaining, 21)
	Draw.box(self, 92, 200, 470, 512, Draw.PANEL, Draw.EDGE)
	Draw.label(self, 124, 251, "年度收支", 24, Draw.GOLD)
	var event_spend: int = int(totals.get("shop_buy", 0)) + int(totals.get("ruin_start", 0))
	var loan_net: int = int(totals.get("gift_loan", 0)) + int(totals.get("loan_repay", 0))
	var rows := [
		["生产收入", totals.get("income", 0)],
		["建造支出", totals.get("build", 0)],
		["取消与拆除退款", totals.get("cancel", 0) + totals.get("cancel_recruit", 0) + totals.get("demolish", 0)],
		["年末金币", host.state.gold],
		["怪物总数", host.state.units.size()],
		["月度总劳动力", host.state.labor],
	]
	if event_spend != 0:
		rows.insert(2, ["事件消费", event_spend])
	if loan_net != 0:
		rows.insert(1, ["贷款借入/偿还", loan_net])
	if int(totals.get("upkeep", 0)) != 0:
		rows.insert(1, ["怪物维护", totals.upkeep])
	if totals.has("debug_gold"):
		rows.insert(3, ["作弊金币", totals.debug_gold])
	var row_height: int = 46 if rows.size() > 8 else 52
	for i in rows.size():
		Draw.label(self, 124, 306 + i * row_height, rows[i][0], 19, Draw.SUB)
		Draw.right(self, 523, 306 + i * row_height, str(rows[i][1]), 20)
	Draw.box(self, 588, 200, 756, 512, Draw.PANEL, Draw.EDGE)
	Draw.label(self, 620, 251, "防御战况", 24, Draw.GOLD)
	Draw.right(self, 1306, 251, "勇者阵容 · %s" % annual.hero_lineup.name, 19, Draw.SUB)
	var encounters: Array = result.encounters
	if encounters.is_empty():
		Draw.label(self, 620, 370, "没有编组出战的怪物。", 21, Draw.RED)
	for i in 6:
		var n: int = host.report_page * 6 + i
		if n >= encounters.size():
			break
		var row: Dictionary = encounters[n]
		Draw.label(self, 620, 314 + i * 43, "战斗用时 %.2f 秒      造成伤害 %d" % [row.duration / 1000.0, row.damage], 19)
		Draw.right(self, 1306, 314 + i * 43, "勇者剩余生命 %d" % row.remaining, 18, Draw.SUB)
	var wave: Array = annual.hero_lineup.heroes
	for i in wave.size():
		Draw.label(self, 620 + (i % 6) * 114, 582 + (i / 6) * 29,
			"%02d  %s" % [i + 1, host.rules.heroes[wave[i]].name], 16, Draw.SUB)
	if host.report_page > 0:
		Draw.hud_button(self, host.areas, host.over, "earlier", 620, 644, 126, 42, "上一页")
	if encounters.size() > (host.report_page + 1) * 6:
		Draw.hud_button(self, host.areas, host.over, "later", 1180, 644, 126, 42, "下一页")
	var advancing: bool = str(host.state.ending) == "continue"
	var san_waived := bool(host.state.get("last_recovery", {}).get("waived", false))
	var notes := {
		"continue": "王城疗养院已生效：参战怪物免除疗养，次年 1 月即可开工（保留金币、建筑、遗物与在途订单）。" if san_waived else "参战怪物次年 1～2 月疗养、3 月初归队（保留金币、建筑、遗物与在途订单）。",
		"victory": "连续三年击退全部勇者，地下城已完成防御任务。",
		"defeat": "第 %d 年防御失败，本局结束。可回看战斗或重新开局。" % host.state.year,
	}
	if host.state.debug_used and host.state.ending == "victory":
		notes.victory = "已击退最后一年的勇者。本局使用过作弊面板。"
	Draw.label(self, 92, 796, notes[host.state.ending], 19, Draw.SUB)
	Draw.hud_button(self, host.areas, host.over, "cheats", 92, 834, 122, 42,
		"作弊已用" if host.state.debug_used else "作弊面板", host.state.debug_used, false, 15)
	Draw.hud_button(self, host.areas, host.over, "export_log", 234, 834, 176, 42, "导出试玩日志")
	Draw.label(self, 430, 862, host.export_status, 16, Draw.MINT)
	Draw.hud_button(self, host.areas, host.over, "replay", 786, 754, 250, 70, "回看战斗", true, false, 21)
	Draw.hud_button(self, host.areas, host.over, "next_year" if advancing else "yes", 1064, 754, 280, 70,
		"进入下一年" if advancing else "重新开局", false, true, 21)
