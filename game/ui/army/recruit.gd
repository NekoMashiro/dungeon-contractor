extends RefCounted
## Management-phase recruitment list and queue. Hit targets stay on the army overlay.

const Resources = preload("res://ui/resources.gd")
const Draw = preload("res://ui/draw.gd")


static func header(host) -> void:
	host._label(32, 51, "军团管理", 28, Draw.GOLD)
	var summary := [
		[216, "金币", str(host.state.gold), Draw.GOLD, "gold"],
		[362, "人口  ·  已用 + 预留 / 上限", "%d + %d / %d" % [
			host.state.population, host.state.reserved, host.state.capacity,
		], Draw.MINT, "population"],
		[612, "招募速度", "%d 点 / 月" % host.state.recruit, Draw.VIOLET, "recruit"],
		[806, "编组人数", "%d / %d" % [host.state.units.size() - host.pool.size(), host.state.units.size()], Draw.PAPER, ""],
		[991, "经营日历", "第 %d 年   %02d 月" % [host.state.year, host.state.month], Draw.PAPER, ""],
	]
	for item in summary:
		host._box(item[0] - 18, 18, 1, 44, Draw.EDGE)
		var text_x: int = item[0]
		if item[4] != "":
			Resources.draw(host, item[4], text_x, 28)
			text_x += 32
		host._label(text_x, 29, item[1], 15, Draw.SUB)
		host._label(text_x, 60, item[2], 22, item[3])
	host._button("close", 1238, 17, 178, 46, "返回地下城", true, 18)


static func recruitment(host) -> void:
	host._box(24, 100, 480, 438, Draw.PANEL, Draw.EDGE)
	host._label(42, 133, "怪物招募", 21)
	var kinds: Array = host.rules.monsters.keys()
	host._pager("recruit_page", 334, 109, host.recruit_page, host._page_count(kinds.size(), host.RECRUITS_PER_PAGE))
	Resources.draw_inline(host, Draw.FACE, Vector2(42, 157),
		"排队时支付{gold}，并预留{population}", 16, Draw.SUB)
	var y := 167
	for i in range(host.recruit_page * host.RECRUITS_PER_PAGE,
			mini(kinds.size(), (host.recruit_page + 1) * host.RECRUITS_PER_PAGE)):
		var kind: String = kinds[i]
		var monster: Dictionary = host.rules.monsters[kind]
		var qty: int = host.counts[kind]
		host._box(36, y, 456, 88, Draw.CARD)
		host.detail_areas["recruit_detail:" + kind] = Rect2(36, y, 294, 88)
		host._portrait(kind, 44, y + 13, 52)
		host._label(104, y + 25, monster.name, 18, Draw.GOLD)
		host._label(195, y + 25, "人口 %d   指挥 %d" % [monster.population, monster.command], 15)
		host._label(104, y + 51, "生命 %d   攻击 %d   护甲 %d" % [monster.hp, monster.attack, monster.armor], 15, Draw.SUB)
		host._label(46, y + 77, "间隔 %.1f 秒   维护 %d 金   进度要求 %d" % [
			monster.interval_ms / 1000.0, monster.maintenance, monster.recruit,
		], 15, Draw.SUB)
		host._button("less:" + kind, 334, y + 7, 41, 32, "-", false, 20, qty > 1)
		host._label(375, y + 29, str(qty), 17, Draw.PAPER, 65, HORIZONTAL_ALIGNMENT_CENTER)
		host._button("more:" + kind, 440, y + 7, 41, 32, "+", false, 20)
		var price: int = int(monster.cost) * qty
		var action := "招募"
		if int(monster.population) * qty > host.state.capacity - host.state.population - host.state.reserved:
			action = "人口不足"
		elif price > maxi(0, host.state.gold):
			action = "金币不足"
		host._button("order:" + kind, 334, y + 45, 147, 36, "%s  %d 金" % [action, price], true, 16, action == "招募")
		y += 91


static func queue(host) -> void:
	var orders: Array = host.state.recruits
	host._box(24, 554, 480, 256, Draw.PANEL, Draw.EDGE)
	host._label(42, 590, "招募队列   %d" % orders.size(), 20)
	host._pager("queue", 334, 566, host.queue_page, host._page_count(orders.size(), host.ORDERS))
	if host.state.recruit == 0:
		host._label(42, 622, "没有已完工的招募站。可先排队，完工次月开始招募。", 15, Draw.GOLD)
	else:
		host._label(42, 622, "按顺序逐只招募，取消退全款并清空该笔进度。", 15, Draw.SUB)
	if orders.is_empty():
		host._label(24, 722, "暂无招募订单", 18, Draw.SUB, 480, HORIZONTAL_ALIGNMENT_CENTER)
	for row in host.ORDERS:
		var i: int = host.queue_page * host.ORDERS + row
		if i >= orders.size():
			break
		var order: Dictionary = orders[i]
		var y: int = 634 + row * 56
		host._box(42, y, 442, 1, Draw.EDGE)
		host._portrait(order.type, 42, y + 7, 40)
		host._label(92, y + 21, "%d. %s    已付 %d 金" % [i + 1, host.rules.monsters[order.type].name, order.cost], 16)
		var detail := "进度 %d/%d   剩 %d" % [order.progress, order.work, order.work - order.progress]
		var amount: int = int(host.state.forecast.assigned.get(order.id, 0))
		detail += "   本月 +%d" % amount if amount else ("   等待中" if host.state.recruit else "   等招募站")
		host._label(92, y + 44, detail, 15, Draw.MINT)
		host._button("earlier:%d" % i, 332, y + 11, 38, 34, "↑", false, 17, i > 0)
		host._button("later:%d" % i, 378, y + 11, 38, 34, "↓", false, 17, i + 1 < orders.size())
		host._button("cancel:%d" % i, 424, y + 11, 60, 34, "取消")
