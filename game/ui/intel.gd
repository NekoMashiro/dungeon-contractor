extends Control
## October briefing. Draws the locked hero lineup; input stays on the scene root.
const Copy = preload("res://copy.gd")

const Draw = preload("res://ui/draw.gd")
const UnitDetail = preload("res://ui/hover_detail.gd")
const ArmyRules = preload("res://domain/army/army.gd")

var host
var briefing_cards := {}


func bind(owner) -> void:
	host = owner
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)


func _draw() -> void:
	if host == null or host.state.is_empty() or host.modal != "intel":
		return
	briefing_cards.clear()
	host.areas.clear()
	var wave: Array = host.state.hero_lineup.heroes
	Draw.box(self, 0, 0, 1440, 900, Draw.INK)
	Draw.label(self, 100, 90, Copy.t(Copy.INTEL_TITLE) % [host.state.year, host.state.month], 20, Draw.GOLD)
	Draw.hud_button(self, host.areas, host.over, "cheats", 1218, 53, 122, 42,
		Copy.t(Copy.INTEL_CHEAT_USED) if host.state.debug_used else Copy.t(Copy.CHEAT_PANEL), host.state.debug_used, false, 15)
	Draw.label(self, 100, 160, Copy.t(Copy.INTEL_INVASION_WARNING) % host.state.hero_lineup.name, 40)
	var extra_cap := ArmyRules.deploy_cap_bonus(host.state.get("relics", []), host.rules)
	var limit: Dictionary = ArmyRules.deploy_limit(host.rules, int(host.state.year), extra_cap)
	var cap_label := Copy.t(Copy.INTEL_POP_CAP) if limit.get("metric", "command") == "population" else Copy.t(Copy.INTEL_COMMAND_CAP)
	var defense_hint: String = Copy.t(Copy.INTEL_YEAR_SQUAD_LIMIT) % [cap_label, limit.command] if limit.squads == 1 \
		else Copy.t(Copy.INTEL_HERO_HP_CARRY)
	Draw.label(self, 100, 210, Copy.t(Copy.INTEL_TARGET_HINT) + defense_hint, 20, Draw.SUB)
	var columns: int = clampi(wave.size(), 1, 6)
	var w: int = 1240 / columns
	for i in wave.size():
		var x: int = 100 + w * (i % columns)
		var hero: Dictionary = host.rules.heroes[wave[i]]
		if wave.size() > 6:
			var y: int = 246 + (i / columns) * 154
			briefing_cards[i] = Rect2(x, y, w - 10, 142)
			Draw.box(self, x, y, w - 10, 142, Draw.PANEL, Draw.EDGE)
			draw_texture_rect(host.portraits[wave[i]], Rect2(x + 8, y + 6, 54, 54), false)
			Draw.label(self, x + 65, y + 39, "%02d  %s" % [i + 1, hero.name], 18, Draw.GOLD)
			Draw.label(self, x + 14, y + 72, Copy.t(Copy.INTEL_HP_ARMOR) % [hero.hp, hero.armor], 16)
			Draw.label(self, x + 14, y + 93, Copy.t(Copy.INTEL_ATTACK_INTERVAL) % [hero.attack, str(hero.interval_ms / 1000.0)], 16, Draw.SUB)
			Draw.label(self, x + 14, y + 115, UnitDetail.ability_target(hero), 14, Draw.MINT)
			Draw.label(self, x + 14, y + 134, UnitDetail.ability_effect(hero), 14, Draw.MINT)
			continue
		briefing_cards[i] = Rect2(x, 250, w - 14, 335)
		Draw.box(self, x, 250, w - 14, 335, Draw.PANEL, Draw.EDGE)
		Draw.label(self, x + 20, 285, "%02d" % (i + 1), 18, Draw.SUB)
		draw_texture_rect(host.portraits[wave[i]], Rect2(x + w / 2 - 55, 271, 96, 96), false)
		Draw.label(self, x, 405, hero.name, 24, Draw.GOLD, w - 14, HORIZONTAL_ALIGNMENT_CENTER)
		Draw.label(self, x, 454, Copy.t(Copy.INTEL_HP_ARMOR) % [hero.hp, hero.armor], 18, Draw.PAPER, w - 14, HORIZONTAL_ALIGNMENT_CENTER)
		Draw.label(self, x, 494, Copy.t(Copy.INTEL_ATTACK_INTERVAL) % [hero.attack, str(hero.interval_ms / 1000.0)], 18, Draw.SUB, w - 14, HORIZONTAL_ALIGNMENT_CENTER)
		Draw.label(self, x, 537, UnitDetail.ability_target(hero), 15, Draw.MINT, w - 14, HORIZONTAL_ALIGNMENT_CENTER)
		Draw.label(self, x, 564, UnitDetail.ability_effect(hero), 15, Draw.MINT, w - 14, HORIZONTAL_ALIGNMENT_CENTER)
	var count := 0
	var teams := 0
	for squad in host.state.squads:
		count += squad.size()
		if not squad.is_empty():
			teams += 1
	if limit.squads == 1:
		Draw.label(self, 100, 617, Copy.t(Copy.INTEL_DEFENSE_ONE_SQUAD) % [count, host.state.units.size() - count], 24, Draw.MINT)
	else:
		Draw.label(self, 100, 617, Copy.t(Copy.INTEL_DEFENSE_MULTI_SQUAD) % [teams, count, host.state.units.size() - count], 24, Draw.MINT)
	var note := Copy.t(Copy.INTEL_UNASSIGNED_SKIP)
	if count == 0:
		note = Copy.t(Copy.INTEL_NO_DEFENDERS)
	Draw.label(self, 100, 664, note + Copy.t(Copy.INTEL_MANAGE_UNTIL_DEC), 20, Draw.RED if count == 0 else Draw.SUB)
	Draw.hud_button(self, host.areas, host.over, "army", 100, 745, 300, 72, Copy.t(Copy.RECRUIT_TITLE), true, false, 22)
	Draw.hud_button(self, host.areas, host.over, "close", 1020, 745, 320, 72, Copy.t(Copy.INTEL_KEEP_MANAGING), false, true, 22)
