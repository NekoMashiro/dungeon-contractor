extends RefCounted
## Year-end preparation: locked hero lineup and crystal-ball forecast.

const HoverDetail = preload("res://ui/hover_detail.gd")
const Draw = preload("res://ui/draw.gd")


static func header(host) -> void:
	host._label(32, 51, "年末 · 防御准备", 28, Draw.GOLD)
	host._label(298, 50, "第 %d 年   /   勇者已抵达地下城" % host.state.year, 21)
	host._label(1000, 50, "%d 名出战   /   %d 名未编组" % [
		host.state.units.size() - host.pool.size(), host.pool.size(),
	], 19, Draw.MINT, 392, HORIZONTAL_ALIGNMENT_RIGHT)


static func invaders(host) -> void:
	var wave: Array = host.state.hero_lineup.heroes
	host._box(24, 100, 480, 710, Draw.PANEL, Draw.EDGE)
	host._label(42, 137, "勇者阵容 · %s" % host.state.hero_lineup.name, 21)
	host._label(374, 136, "%d 名勇者" % wave.size(), 16, Draw.SUB)
	host._label(42, 167, "悬停查看选敌方式和技能。", 16, Draw.SUB)
	var row_h: int = 46 if wave.size() > 8 else host.HERO_ROW_H
	for i in wave.size():
		var kind: String = wave[i]
		var hero: Dictionary = host.rules.heroes[kind]
		var y: int = 180 + i * row_h
		host._box(36, y, 456, row_h - 4, Draw.CARD)
		host.detail_areas["hero:%d" % i] = Rect2(36, y, 456, row_h - 4)
		var compact: bool = row_h < int(host.HERO_ROW_H)
		host._label(43, y + (34 if compact else 30), "%02d" % (i + 1), 17, Draw.GOLD)
		host._portrait(kind, 74, y + (2 if compact else 3), 36 if compact else 40)
		host._label(119, y + (16 if compact else 18), hero.name, 17)
		host._label(212, y + (16 if compact else 18), HoverDetail.ability_target(hero), 15, Draw.MINT)
		host._label(119, y + (34 if compact else 38), "生命 %d     攻击 %d     护甲 %d     间隔 %s 秒" % [
			hero.hp, hero.attack, hero.armor, str(hero.interval_ms / 1000.0),
		], 15, Draw.SUB)
	crystal(host)


static func crystal(host) -> void:
	var wave: Array = host.state.hero_lineup.heroes
	var row_h: int = 46 if wave.size() > 8 else host.HERO_ROW_H
	var y: int = 180 + wave.size() * row_h + 8
	host._box(36, y, 456, 118, Draw.CARD, Draw.GOLD)
	host._label(48, y + 28, "水晶球", 18, Draw.GOLD)
	if host.oracle_pending or host.oracle.is_empty():
		host._label(48, y + 62, "更新中", 22, Draw.SUB)
		host._label(48, y + 92, "正在按当前编队推演。", 14, Draw.SUB)
		return
	var title: String = str(host.oracle.get("title", "无法预测"))
	var tint: Color = Draw.MINT if host.oracle.get("won", false) else Draw.RED
	if host.oracle.get("status", "") in ["empty", "error", "illegal"]:
		tint = Draw.GOLD if host.oracle.status != "error" else Draw.SUB
	host._label(48, y + 62, title, 22, tint)
	var summary := str(host.oracle.get("summary", ""))
	if summary.is_empty() and host.oracle.get("status", "") == "error":
		summary = str(host.oracle.get("reason", ""))
	if not summary.is_empty():
		host._label(48, y + 92, summary, 15, Draw.SUB)
