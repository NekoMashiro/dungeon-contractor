extends Control
## Playback reads a combat trace. Animation time never feeds back into game state.
const Copy = preload("res://copy.gd")
## Demo-minimal visual cues: clear badges, dimmed banished units, concise floating text, unified timeline log.
signal finished()

const FACE = preload("res://fonts/DungeonSC.ttf")
const Draw = preload("res://ui/draw.gd")
const Units = preload("res://ui/units.gd")
const HoverDetail = preload("res://ui/hover_detail.gd")
const RelicsPanel = preload("res://ui/relics_panel.gd")
const INK := Draw.INK
const PANEL := Draw.PANEL
const EDGE := Draw.EDGE
const PAPER := Draw.PAPER
const SUB := Draw.SUB
const GOLD := Draw.GOLD
const MINT := Draw.MINT
const RED := Draw.RED
const VIOLET := Draw.VIOLET
const ROWS := 5

var result: Dictionary
var rules: Dictionary
var icons: Dictionary
var round_index := 0
var encounter: Dictionary
var teams: Array
var timeline: Array = []
var clock := 0.0
var speed := 1
var paused := false
var ended := false
var step := 0
var log_end := 0
var hp := {}
var armor := {}
var attack := {}
var banished := {}
var expired_mirror := {}
var delays := {}
var hits := {}
var swings := {}
var last_targets := {}
var log_entries: Array = []
var dealt_damage := 0
var areas := {}
var unit_areas := {}
var hover := ""
var pointer := Vector2.ZERO
var relics_open := false
var relics_page := 0
var detail := HoverDetail.new()


func close_relics_modal() -> bool:
	if not relics_open:
		return false
	relics_open = false
	queue_redraw()
	return true


func battle_relics() -> Array:
	return result.get("player_relics", [])


func setup(outcome: Dictionary, definitions: Dictionary) -> void:
	result = outcome
	rules = definitions
	icons = Units.make_icons()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(detail)
	if result.encounters.is_empty():
		ended = true
	else:
		_start(0)
	queue_redraw()


func _build_timeline(enc: Dictionary) -> Array:
	var list: Array = []
	var seq := 0
	for oe in enc.get("opening_events", []):
		var rid := str(oe.get("relic", ""))
		# Only surface impactful opening events in log/visuals; static stat tweaks still apply silently at start.
		list.append({"time": 0, "kind": "opening", "seq": seq, "data": oe})
		seq += 1
	var p_events: Array = enc.get("periodic_events", [])
	var a_events: Array = enc.get("events", [])
	var pi := 0
	var ai := 0
	while pi < p_events.size() or ai < a_events.size():
		if pi < p_events.size() and (ai >= a_events.size() or int(p_events[pi].time) <= int(a_events[ai].time)):
			list.append({"time": int(p_events[pi].time), "kind": "periodic", "seq": seq, "data": p_events[pi]})
			pi += 1
		else:
			list.append({"time": int(a_events[ai].time), "kind": "attack", "seq": seq, "data": a_events[ai]})
			ai += 1
		seq += 1
	return list


func _start(index: int) -> void:
	if index < 0 or index >= result.encounters.size():
		return
	round_index = index
	unit_areas.clear()
	detail.clear()
	encounter = result.encounters[index]
	teams = [encounter.monsters, encounter.heroes]
	timeline = _build_timeline(encounter)
	clock = 0.0
	step = 0
	log_end = 0
	ended = false
	paused = false
	hits.clear()
	swings.clear()
	last_targets.clear()
	log_entries.clear()
	dealt_damage = 0
	hp.clear()
	armor.clear()
	attack.clear()
	banished.clear()
	expired_mirror.clear()
	delays.clear()
	for team in teams:
		for unit in team:
			hp[unit.id] = int(unit.initial)
			armor[unit.id] = int(unit.get("base_armor", unit.armor))
			attack[unit.id] = int(unit.get("base_attack", unit.attack))
			banished[unit.id] = false
			expired_mirror[unit.id] = false
	# Apply t = 0 opening events immediately so initial state & log reflect opening relics accurately.
	while step < timeline.size() and int(timeline[step].time) <= 0 and str(timeline[step].kind) == "opening":
		_apply_entry(timeline[step])
		step += 1
	log_end = log_entries.size()
	queue_redraw()


func _process(dt: float) -> void:
	if relics_open:
		detail.clear()
		return
	_update_detail(dt)
	if paused or ended or encounter.is_empty():
		return
	clock += dt * 1000.0 * speed
	while step < timeline.size() and float(timeline[step].time) <= clock:
		_apply_entry(timeline[step])
		step += 1
	log_end = log_entries.size()
	if clock >= float(encounter.duration) + 900.0:
		if round_index + 1 < result.encounters.size():
			_start(round_index + 1)
		else:
			ended = true
	queue_redraw()


func _mirror_shift(side: int) -> int:
	return 1 if (not teams[side].is_empty() and bool(teams[side][0].get("is_mirror", false))) else 0


func _relic_name(rid: String) -> String:
	return str(rules.get("relics", {}).get(rid, {}).get("name", rid))


func _mirror_seconds(event: Dictionary) -> float:
	if event.has("expire_at"):
		return float(event.expire_at) / 1000.0
	var params: Array = rules.get("relics", {}).get("RUIN_TWIN_MIRROR", {}).get("params", [])
	if not params.is_empty():
		return float(params[0]) / 1000.0
	return 0.0


func _format_targets(target_side: int, indices: Array, allow_all_label := false) -> String:
	var side_tag := Copy.t(Copy.ALLY) if target_side == 0 else Copy.t(Copy.ENEMY)
	var valid: Array[int] = []
	for raw in indices:
		var idx := int(raw)
		if idx >= 0 and idx < teams[target_side].size() and not valid.has(idx):
			valid.append(idx)
	if valid.is_empty():
		return Copy.t(Copy.REPLAY_SIDE_TARGET) % side_tag
	if valid.size() == 1:
		return "%s%s" % [side_tag, _name_of(target_side, valid[0])]
	if allow_all_label and valid.size() >= teams[target_side].size():
		return Copy.t(Copy.REPLAY_SIDE_ALL) % [side_tag, valid.size()]
	return Copy.t(Copy.REPLAY_SIDE_MULTI) % [side_tag, _name_of(target_side, valid[0]), valid.size()]


func _flash_unit(uid: int, time_ms: int, tag: String, amount := 0, heal := 0, armor_lost := 0, delay_ms := 0) -> void:
	if not hits.has(uid) or int(hits[uid].time) != time_ms:
		hits[uid] = {"time": time_ms, "amount": 0, "heal": 0, "armor_lost": 0, "delay_ms": 0, "tag": ""}
	hits[uid].amount = int(hits[uid].amount) + amount
	hits[uid].heal = int(hits[uid].heal) + heal
	hits[uid].armor_lost = int(hits[uid].armor_lost) + armor_lost
	hits[uid].delay_ms = int(hits[uid].delay_ms) + delay_ms
	if not tag.is_empty():
		hits[uid].tag = tag


func _apply_entry(item: Dictionary) -> void:
	var kind := str(item.kind)
	var e: Dictionary = item.data
	if kind == "opening":
		_apply_opening(e)
	elif kind == "periodic":
		_apply_periodic(e)
	else:
		_apply_attack(e)


func _apply_opening(e: Dictionary) -> void:
	var rid := str(e.get("relic", ""))
	var side := int(e.get("side", 0))
	var foe := 1 - side
	var rname := _relic_name(rid)
	var side_label := Copy.t(Copy.ALLY) if side == 0 else Copy.t(Copy.ENEMY)
	match rid:
		"SHOP_STEEL_SHIELD":
			var sh := _mirror_shift(side)
			var delta := int(e.get("armor_delta", 0))
			for idx in e.get("targets", []):
				var ti := int(idx) + sh
				if ti < teams[side].size():
					var uid: int = teams[side][ti].id
					armor[uid] = int(armor[uid]) + delta
		"SHOP_ARMOR_WEDGE":
			var sh := _mirror_shift(foe)
			var delta := int(e.get("armor_delta", 0))
			var hit_indices: Array = []
			for idx in e.get("targets", []):
				var ti := int(idx) + sh
				if ti < teams[foe].size():
					var uid: int = teams[foe][ti].id
					var lost := mini(int(armor[uid]), maxi(0, -delta))
					armor[uid] = maxi(0, int(armor[uid]) + delta)
					if lost > 0:
						_flash_unit(uid, 0, Copy.t(Copy.ARMOR_BREAK), 0, 0, lost)
					hit_indices.append(ti)
			var ally_sh := _mirror_shift(side)
			var atk_delta := int(e.get("attack_delta", 0))
			var ally_indices: Array = []
			for idx in e.get("ally_targets", []):
				var ti := int(idx) + ally_sh
				if ti < teams[side].size():
					var uid: int = teams[side][ti].id
					attack[uid] = int(attack[uid]) + atk_delta
					ally_indices.append(ti)
			var note := Copy.t(Copy.REPLAY_WEDGE_NOTE) % [delta, _format_targets(side, ally_indices, false), atk_delta] if (atk_delta > 0 and not ally_indices.is_empty()) else Copy.t(Copy.REPLAY_OPENING_ARMOR) % delta
			log_entries.append({
				"time": 0, "side": side, "actor": "%s【%s】" % [side_label, rname],
				"target": _format_targets(foe, hit_indices, false),
				"dmg": "-", "hp": "-", "note": note, "killed": false,
			})
		"CAMP_SHATTER_CANNON":
			var sh := _mirror_shift(foe)
			var delta := int(e.get("armor_delta", 0))
			var hit_indices: Array = []
			for idx in e.get("targets", []):
				var ti := int(idx) + sh
				if ti < teams[foe].size():
					var uid: int = teams[foe][ti].id
					armor[uid] = maxi(0, int(armor[uid]) + delta)
					hit_indices.append(ti)
			var cannon_hits: Array = e.get("hits", [])
			var total_dmg := 0
			var kills := 0
			for h in cannon_hits:
				var ti := int(h.get("target", 0)) + sh
				if ti < teams[foe].size():
					var uid: int = teams[foe][ti].id
					var dmg := int(h.get("damage", 0))
					var alost := int(h.get("armor_lost", 0))
					if side == 0:
						dealt_damage += dmg
					hp[uid] = int(h.get("hp", hp[uid]))
					total_dmg += dmg
					if bool(h.get("killed", false)):
						kills += 1
					_flash_unit(uid, 0, Copy.t(Copy.REPLAY_SHATTER), dmg, 0, alost)
			var direct_dmg := int(e.get("direct_damage", 0))
			log_entries.append({
				"time": 0, "side": side, "actor": "%s【%s】" % [side_label, rname],
				"target": _format_targets(foe, hit_indices, false),
				"dmg": str(total_dmg) if not cannon_hits.is_empty() else "-",
				"hp": "-",
				"note": Copy.t(Copy.REPLAY_SHATTER_NOTE) % [delta, direct_dmg] if direct_dmg > 0 else Copy.t(Copy.REPLAY_OPENING_ARMOR) % delta,
				"killed": kills > 0,
			})
		"SHOP_WHETSTONE", "RUIN_ECHO_BELL":
			var sh := _mirror_shift(side)
			var delta := int(e.get("attack_delta", 0))
			for idx in e.get("targets", []):
				var ti := int(idx) + sh
				if ti < teams[side].size():
					var uid: int = teams[side][ti].id
					attack[uid] = int(attack[uid]) + delta
		"SHOP_DULL_CURSE":
			var sh := _mirror_shift(foe)
			var delta := int(e.get("attack_delta", 0))
			for idx in e.get("targets", []):
				var ti := int(idx) + sh
				if ti < teams[foe].size():
					var uid: int = teams[foe][ti].id
					attack[uid] = maxi(0, int(attack[uid]) + delta)
		"CAMP_WAR_CRY":
			var dur_ms := int(e.get("duration_ms", 2000))
			var bonus := int(e.get("attack_delta", 20))
			log_entries.append({"time": 0, "side": side, "actor": "%s【%s】" % [side_label, rname], "target": Copy.t(Copy.REPLAY_SIDE_TEAM) % side_label, "dmg": "-", "hp": "-", "note": Copy.t(Copy.REPLAY_WARCRY_NOTE) % [float(dur_ms) / 1000.0, bonus], "killed": false})
		"SHOP_DUST_TRAP":
			var sh := _mirror_shift(foe)
			var delay := int(e.get("delay_ms", 0))
			var hit_indices: Array = []
			for idx in e.get("targets", []):
				var ti := int(idx) + sh
				if ti < teams[foe].size():
					var uid: int = teams[foe][ti].id
					delays[uid] = int(delays.get(uid, 0)) + delay
					_flash_unit(uid, 0, Copy.t(Copy.REPLAY_DUST), 0, 0, 0, delay)
					hit_indices.append(ti)
			log_entries.append({
				"time": 0, "side": side, "actor": "%s【%s】" % [side_label, rname],
				"target": _format_targets(foe, hit_indices, true),
				"dmg": "-", "hp": "-", "note": Copy.t(Copy.REPLAY_FIRST_HIT_DELAY) % HoverDetail.seconds_text(delay), "killed": false,
			})
		"CAMP_BOULDER_TOSS":
			var sh := _mirror_shift(foe)
			var delay := int(e.get("delay_ms", 0))
			var hit_indices: Array = []
			for idx in e.get("targets", []):
				var ti := int(idx) + sh
				if ti < teams[foe].size():
					var uid: int = teams[foe][ti].id
					delays[uid] = int(delays.get(uid, 0)) + delay
					_flash_unit(uid, 0, Copy.t(Copy.STUN), 0, 0, 0, delay)
					hit_indices.append(ti)
			log_entries.append({
				"time": 0, "side": side, "actor": "%s【%s】" % [side_label, rname],
				"target": _format_targets(foe, hit_indices, false),
				"dmg": "-", "hp": "-", "note": Copy.t(Copy.REPLAY_STUN_SECONDS) % HoverDetail.seconds_text(delay), "killed": false,
			})
		"RUIN_TWIN_MIRROR":
			log_entries.append({
				"time": 0, "side": side, "actor": "%s【%s】" % [side_label, rname],
				"target": _format_targets(side, [0], false),
				"dmg": "-", "hp": str(int(e.get("hp", 0))),
				"note": Copy.t(Copy.REPLAY_MIRROR_SPAWN) % (_mirror_seconds(e)), "killed": false,
			})
		"SHOP_FIREBALL_TRAP":
			var fb_hits: Array = e.get("hits", [])
			if fb_hits.is_empty() and e.has("target"):
				fb_hits = [{"target": int(e.get("target", 0)), "damage": int(e.get("damage", 0)), "hp": int(e.get("hp", 0)), "killed": bool(e.get("killed", false))}]
			var total_dmg := 0
			var kills := 0
			var hit_indices: Array = []
			var dmg_parts := PackedStringArray()
			for h in fb_hits:
				var tidx := int(h.get("target", 0))
				if tidx < teams[foe].size():
					var uid: int = teams[foe][tidx].id
					var dmg := int(h.get("damage", 0))
					if side == 0:
						dealt_damage += dmg
					hp[uid] = int(h.get("hp", 0))
					total_dmg += dmg
					if bool(h.get("killed", false)):
						kills += 1
					hit_indices.append(tidx)
					dmg_parts.append(str(dmg))
					_flash_unit(uid, 0, Copy.t(Copy.REPLAY_FIREBALL), dmg)
			if not hit_indices.is_empty():
				var hp_str := str(hp[teams[foe][hit_indices[0]].id]) if hit_indices.size() == 1 else "-"
				var note_str := Copy.t(Copy.REPLAY_OPENING_TRUE_DAMAGE) if hit_indices.size() == 1 else Copy.t(Copy.REPLAY_FIREBALL_NOTE) % "/".join(dmg_parts)
				log_entries.append({
					"time": 0, "side": side, "actor": "%s【%s】" % [side_label, rname],
					"target": _format_targets(foe, hit_indices, false),
					"dmg": str(total_dmg), "hp": hp_str, "note": note_str, "killed": kills > 0,
				})
		"RUIN_BANISH_SEAL":
			var tidx := int(e.get("target", 0))
			if tidx < teams[foe].size():
				var uid: int = teams[foe][tidx].id
				banished[uid] = true
				_flash_unit(uid, 0, Copy.t(Copy.REPLAY_BANISH))
				log_entries.append({
					"time": 0, "side": side, "actor": "%s【%s】" % [side_label, rname],
					"target": _format_targets(foe, [tidx], false),
					"dmg": "-", "hp": str(hp[uid]),
					"note": Copy.t(Copy.REPLAY_BANISH_NOTE) % (float(e.get("duration_ms", 6000)) / 1000.0), "killed": false,
				})
		"RUIN_ASH_BATTERY":
			var ash_hits: Array = e.get("hits", [])
			var total_dmg := 0
			var kills := 0
			var hit_indices: Array = []
			for h in ash_hits:
				var tidx := int(h.get("target", 0))
				if tidx < teams[foe].size():
					var uid: int = teams[foe][tidx].id
					var dmg := int(h.get("damage", 0))
					if side == 0:
						dealt_damage += dmg
					hp[uid] = int(h.get("hp", 0))
					total_dmg += dmg
					if bool(h.get("killed", false)):
						kills += 1
					hit_indices.append(tidx)
					_flash_unit(uid, 0, Copy.t(Copy.REPLAY_CANNON), dmg)
			log_entries.append({
				"time": 0, "side": side, "actor": "%s【%s】" % [side_label, rname],
				"target": _format_targets(foe, hit_indices, true),
				"dmg": str(total_dmg), "hp": "-", "note": Copy.t(Copy.REPLAY_CANNON_NOTE), "killed": kills > 0,
			})
		"SHOP_HASTE_CHARM":
			var haste_actors: Array = e.get("actors", [])
			var dmg_pct := int(e.get("damage_pct", 100))
			var haste_note := Copy.t(Copy.REPLAY_ZERO_FIRST_HIT) % dmg_pct if dmg_pct != 100 else Copy.t(Copy.REPLAY_ZERO_TRIGGER)
			log_entries.append({
				"time": 0, "side": side, "actor": "%s【%s】" % [side_label, rname],
				"target": _format_targets(side, haste_actors, false),
				"dmg": "-", "hp": "-", "note": haste_note, "killed": false,
			})


func _apply_periodic(e: Dictionary) -> void:
	var t := int(e.get("time", 0))
	var rid := str(e.get("relic", ""))
	var side := int(e.get("side", 0))
	var foe := 1 - side
	var side_label := Copy.t(Copy.ALLY) if side == 0 else Copy.t(Copy.ENEMY)
	match rid:
		"RUIN_TWIN_MIRROR":
			var idx := int(e.get("index", 0))
			if idx < teams[side].size():
				var uid: int = teams[side][idx].id
				hp[uid] = 0
				expired_mirror[uid] = true
				_flash_unit(uid, t, Copy.t(Copy.REPLAY_MIRROR_FADE))
				log_entries.append({"time": t, "side": side, "actor": Copy.t(Copy.REPLAY_TWIN_MIRROR) % side_label, "target": _format_targets(side, [idx], false), "dmg": "-", "hp": "0", "note": Copy.t(Copy.REPLAY_MIRROR_EXPIRE), "killed": false})
		"RUIN_BANISH_SEAL":
			var idx := int(e.get("index", 0))
			if idx < teams[side].size():
				var uid: int = teams[side][idx].id
				banished[uid] = false
				_flash_unit(uid, t, Copy.t(Copy.REPLAY_RETURN_SLOT))
				log_entries.append({"time": t, "side": side, "actor": Copy.t(Copy.REPLAY_BANISH_MARK), "target": _format_targets(side, [idx], false), "dmg": "-", "hp": str(hp[uid]), "note": Copy.t(Copy.REPLAY_BANISH_RETURN), "killed": false})
		"CAMP_FLESH_SURGE":
			var heals: Array = e.get("heals", [])
			if not heals.is_empty():
				var total_h := 0
				var heal_indices: Array = []
				for h in heals:
					var idx := int(h.get("index", 0))
					if idx < teams[side].size():
						var uid: int = teams[side][idx].id
						var amt := int(h.get("amount", 0))
						hp[uid] = int(h.get("hp", hp[uid]))
						total_h += amt
						heal_indices.append(idx)
						_flash_unit(uid, t, "", 0, amt)
				if total_h > 0:
					log_entries.append({"time": t, "side": side, "actor": Copy.t(Copy.REPLAY_FLESH_SURGE) % side_label, "target": _format_targets(side, heal_indices, true), "dmg": "+%d" % total_h, "hp": "-", "note": Copy.t(Copy.REPLAY_REGEN_NOTE), "killed": false})
		"CAMP_MIASMA":
			var affected: Array = e.get("affected", [])
			if not affected.is_empty():
				var aff_indices: Array = []
				for a in affected:
					var idx := int(a.get("index", 0))
					if idx < teams[foe].size():
						var uid: int = teams[foe][idx].id
						attack[uid] = int(a.get("attack", attack[uid]))
						aff_indices.append(idx)
						_flash_unit(uid, t, Copy.t(Copy.REPLAY_ATTACK_MINUS_ONE))
				log_entries.append({"time": t, "side": side, "actor": Copy.t(Copy.REPLAY_MIASMA) % side_label, "target": _format_targets(foe, aff_indices, true), "dmg": "-", "hp": "-", "note": Copy.t(Copy.REPLAY_TEAM_ATTACK_DOWN), "killed": false})


func _apply_attack(event: Dictionary) -> void:
	var t := int(event.time)
	var side := int(event.side)
	var actor_idx := int(event.actor)
	var target_idx := int(event.target)
	var source: int = teams[side][actor_idx].id
	var target: int = teams[1 - side][target_idx].id
	if swings.get(source, -1) != t:
		swings[source] = t
		last_targets[source] = PackedStringArray()
	var targets: PackedStringArray = last_targets[source]
	targets.append(str(target_idx + 1))
	last_targets[source] = targets
	if side == 0:
		dealt_damage += int(event.damage)
	hp[target] = int(event.hp)
	var lost := int(event.get("armor_lost", 0))
	var delay := int(event.get("delay_ms", 0))
	var armor_rem := int(armor[target])
	if lost > 0:
		armor_rem = maxi(0, armor_rem - lost)
		armor[target] = armor_rem
	if delay > 0:
		delays[target] = int(delays.get(target, 0)) + delay

	var tags := PackedStringArray()
	var flash_tag := ""
	if bool(event.get("haste_charm", false)):
		tags.append(Copy.t(Copy.REPLAY_HASTE_FIRST))
	if bool(event.get("death_drum", false)):
		tags.append(Copy.t(Copy.REPLAY_LAST_WORD))
		flash_tag = Copy.t(Copy.REPLAY_LAST_WORD)
	if bool(event.get("ambush", false)):
		tags.append(Copy.t(Copy.REPLAY_AMBUSH_BREAK))
		if flash_tag.is_empty(): flash_tag = Copy.t(Copy.REPLAY_AMBUSH)
	if bool(event.get("crit", false)):
		tags.append(Copy.t(Copy.REPLAY_DEEP_CRIT))
		if flash_tag.is_empty(): flash_tag = Copy.t(Copy.CRIT)
	if bool(event.get("ethereal_blocked", false)):
		tags.append(Copy.t(Copy.REPLAY_ETHEREAL))
		flash_tag = Copy.t(Copy.REPLAY_IMMUNE)
	if lost > 0:
		tags.append(Copy.t(Copy.REPLAY_ARMOR_DELTA) % [lost, armor_rem + lost, armor_rem])
	if delay > 0:
		tags.append(Copy.t(Copy.REPLAY_DELAY_SECONDS) % HoverDetail.seconds_text(delay))

	_flash_unit(target, t, flash_tag, int(event.damage), 0, lost, delay)
	log_entries.append({
		"time": t,
		"side": side,
		"actor": "%d  %s" % [actor_idx + 1, _name_of(side, actor_idx)],
		"target": "%d  %s" % [target_idx + 1, _name_of(1 - side, target_idx)],
		"dmg": str(int(event.damage)),
		"hp": str(int(event.hp)),
		"note": " · ".join(tags),
		"killed": bool(event.killed),
	})


func _update_detail(dt: float) -> void:
	if not is_inside_tree() or get_viewport() == null:
		return
	var mouse := get_local_mouse_position()
	if Input.get_mouse_button_mask() == 0:
		for slot in unit_areas:
			if unit_areas[slot].has_point(mouse):
				var side: int = slot.x
				var index: int = slot.y
				var unit: Dictionary = teams[side][index]
				var current: int = int(hp[unit.id])
				var health := "%d / %d" % [current, int(unit.max_hp)]
				var lines := HoverDetail.combat_stats(health, int(attack[unit.id]), int(armor[unit.id]), int(unit.interval))
				var definition: Dictionary = rules.monsters.get(unit.type, unit) if side == 0 else _enemy_def(unit.type)
				lines.append_array(HoverDetail.ability_lines(definition))
				if bool(unit.get("is_mirror", false)):
					lines.append(Copy.t(Copy.REPLAY_MIRROR_NO_LAST_WORD))
				if bool(banished.get(unit.id, false)):
					lines.append(Copy.t(Copy.REPLAY_BANISHED_HINT))
				if side == 1 and int(unit.initial) < int(unit.max_hp):
					lines.append(Copy.t(Copy.REPLAY_ENTRY_HP) % int(unit.initial))
				var base_armor := int(unit.get("base_armor", unit.armor))
				if int(armor[unit.id]) != base_armor:
					lines.append(Copy.t(Copy.REPLAY_ARMOR_CHANGE) % [base_armor, int(armor[unit.id])])
				if delays.has(unit.id):
					lines.append(Copy.t(Copy.REPLAY_TOTAL_DELAY) % HoverDetail.seconds_text(delays[unit.id]))
				if last_targets.has(unit.id):
					lines.append(Copy.t(Copy.REPLAY_LAST_HIT_SLOT) % "、".join(last_targets[unit.id]))
				if bool(expired_mirror.get(unit.id, false)):
					lines.append(Copy.t(Copy.REPLAY_MIRROR_GONE))
				elif current == 0:
					lines.append(Copy.t(Copy.REPLAY_ALREADY_DEAD))
				elif clock >= float(encounter.duration):
					lines.append(Copy.t(Copy.REPLAY_BATTLE_OVER))
				detail.offer("unit:%d" % unit.id, mouse, Copy.t(Copy.REPLAY_SIDE_SLOT) % [_name_of(side, index), index + 1], lines, dt)
				return
	detail.clear()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		pointer = event.position
		hover = ""
		for key in areas:
			if areas[key].has_point(event.position):
				hover = key
				break
		queue_redraw()
	if event is InputEventMouseButton and event.pressed:
		if relics_open:
			if event.button_index == MOUSE_BUTTON_LEFT:
				_act(hover)
			elif event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
				var dir := -1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1
				relics_page = clampi(relics_page + dir, 0, RelicsPanel.page_count(battle_relics().size()) - 1)
				queue_redraw()
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			_act(hover)
		elif event.position.y >= 595:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				_scroll(-1)
			if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_scroll(1)


func _scroll(amount: int) -> void:
	if log_entries.size() <= ROWS:
		return
	log_end = clampi(log_end + amount, ROWS, log_entries.size())
	if not ended:
		paused = true
	queue_redraw()


func _act(key: String) -> void:
	if key.begins_with("relics_page:"):
		var delta := int(key.get_slice(":", 1))
		relics_page = clampi(relics_page + delta, 0, RelicsPanel.page_count(battle_relics().size()) - 1)
		queue_redraw()
		return
	match key:
		"relics":
			relics_page = 0
			relics_open = true
			detail.clear()
		"close_relics":
			relics_open = false
		"skip":
			finished.emit()
			return
		"prev": _start(round_index - 1)
		"again": _start(round_index)
		"next": _start(round_index + 1)
		"pause": paused = not paused
		"earlier": _scroll(-ROWS)
		"later": _scroll(ROWS)
		"1", "2", "4": speed = int(key)
	queue_redraw()


func _box(x: float, y: float, w: float, h: float, tint: Color) -> void:
	Draw.box(self, x, y, w, h, tint)


func _text(x: float, y: float, msg: String, fs := 18, tint := PAPER, width := -1.0) -> void:
	var align := HORIZONTAL_ALIGNMENT_CENTER if width > 0 else HORIZONTAL_ALIGNMENT_LEFT
	Draw.label(self, x, y, msg, fs, tint, width, align)


func _button(key: String, x: int, y: int, w: int, msg: String, active := false) -> void:
	var color := GOLD if active else Color("#293349")
	areas[key] = Rect2(x, y, w, 42)
	_box(x, y, w, 42, color.lightened(0.13) if hover == key else color)
	draw_rect(areas[key], GOLD if active or hover == key else EDGE, false, 2)
	_text(x, y + 28, msg, 17, INK if active else PAPER, w)


func _draw() -> void:
	if result.is_empty():
		return
	areas.clear()
	unit_areas.clear()
	_box(0, 0, 1440, 900, INK)
	_box(0, 0, 1440, 88, PANEL)
	var is_camp := str(result.get("mode", "invasion")) == "camp"
	var title_str := ""
	if is_camp:
		var camp_name := str(rules.get("camps", {}).get(str(result.get("camp_id", "")), {}).get("name", Copy.t(Copy.ANCIENT_CAMP)))
		title_str = Copy.t(Copy.REPLAY_CAMP_TITLE) % camp_name
		_text(32, 53, title_str, 25, GOLD)
		_button("skip", 1236, 23, 172, Copy.t(Copy.BACK_TO_DUNGEON) if ended else Copy.t(Copy.REPLAY_SKIP), true)
	else:
		title_str = Copy.t(Copy.REPLAY_INVASION_TITLE) % result.year
		_text(32, 53, title_str, 25, GOLD)
		_button("skip", 1236, 23, 172, Copy.t(Copy.REPLAY_VIEW_REPORT) if ended else Copy.t(Copy.REPLAY_SKIP), true)
	var sub_x := maxi(352, 64 + ceili(FACE.get_string_size(title_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 25).x))
	var p_relics := battle_relics()
	_button("relics", 726, 23, 126, Copy.t(Copy.PREPARE_RELIC_COUNT) % p_relics.size(), relics_open)
	if encounter.is_empty():
		_text(0, 432, Copy.t(Copy.REPLAY_NO_SQUAD), 36, RED, 1440)
		_text(0, 480, Copy.t(Copy.REPLAY_UNASSIGNED_SKIP), 20, SUB, 1440)
	else:
		if result.encounters.size() == 1:
			_text(sub_x, 51, Copy.t(Copy.REPLAY_CAMP_FIGHT) if is_camp else Copy.t(Copy.REPLAY_THIS_DEFENSE), 20)
		else:
			_text(sub_x, 51, Copy.t(Copy.REPLAY_FIGHT_INDEX) % [round_index + 1, result.encounters.size(), encounter.index + 1], 20)
		if not ended:
			_button("pause", 866, 23, 92, Copy.t(Copy.CONTINUE_ACTION) if paused else Copy.t(Copy.PAUSE))
		for i in 3:
			var rate := 1 << i
			_button(str(rate), 973 + 80 * i, 23, 66, "%dx" % rate, speed == rate)
		_arena()
		_team(1)
		_team(0)
		_log()
	if relics_open:
		areas.clear()
		unit_areas.clear()
		var e_relics: Array = result.get("enemy_relics", [])
		var sub := Copy.t(Copy.REPLAY_RELIC_HINT)
		if not e_relics.is_empty():
			var enames: Array = []
			for erid in e_relics:
				enames.append("【%s】" % _relic_name(str(erid)))
			sub = Copy.t(Copy.REPLAY_RELIC_HEADER) + "、".join(enames)
		RelicsPanel.draw_modal(
			self, p_relics, rules, areas, pointer, relics_page, {},
			Copy.t(Copy.REPLAY_ALLY_RELICS) % p_relics.size(), sub, "close_relics", "relics_page"
		)


func _arena() -> void:
	_box(24, 106, 1392, 467, Color("#121624"))
	for y in 10:
		for x in 26:
			var dx := 28 + x * 53 + 25 * (y % 2)
			if dx > 1360: continue
			var light := 0.008 * ((x * 3 + y * 5) % 7)
			_box(dx, 113 + y * 45, 51, 42, Color("#1c1d2c").lightened(light))
	_box(24, 107, 1392, 182, Color("#31172965"))
	_box(24, 389, 1392, 184, Color("#0a38396b"))
	_box(24, 288, 1392, 102, Color("#111422ed"))
	var time := minf(clock, float(encounter.duration))
	_box(24, 337, 1392, 4, EDGE)
	_box(24, 337, 1392 * time / maxf(1.0, float(encounter.duration)), 4, GOLD)
	_box(555, 313, 330, 51, INK)
	var is_camp := str(result.get("mode", "invasion")) == "camp"
	var status := Copy.t(Copy.PAUSE) if paused else Copy.t(Copy.REPLAY_FIGHTING)
	if time >= float(encounter.duration):
		if is_camp:
			status = Copy.t(Copy.REPLAY_CAMP_WON) if encounter.won else Copy.t(Copy.REPLAY_CAMP_LOST)
		else:
			status = Copy.t(Copy.REPLAY_DEFENSE_WON) if encounter.won else (Copy.t(Copy.ORACLE_LOSS) if ended or result.encounters.size() == 1 else Copy.t(Copy.REPLAY_SQUAD_WIPED))
	_text(555, 346, Copy.t(Copy.REPLAY_RESULT_TIME) % [status, time / 1000.0], 20, GOLD, 330)
	_text(40, 130, Copy.t(Copy.REPLAY_CAMP_ENEMY_LABEL) if is_camp else Copy.t(Copy.REPLAY_HERO_INVADER_LABEL), 17, RED)
	_text(40, 413, Copy.t(Copy.REPLAY_RAID_ALLY_LABEL) if is_camp else Copy.t(Copy.REPLAY_DEFENDER_LABEL), 17, MINT)
	_text(1066, 130, Copy.t(Copy.REPLAY_TARGET_HINT), 16, SUB)
	_text(1115, 413, Copy.t(Copy.REPLAY_FORMATION_HINT), 16, SUB)


func _enemy_def(type: String) -> Dictionary:
	if rules.heroes.has(type):
		return rules.heroes[type]
	return rules.get("camp_monsters", {}).get(type, {"name": type})


func _name_of(side: int, i: int) -> String:
	if side < 0 or side >= teams.size() or i < 0 or i >= teams[side].size():
		return Copy.t(Copy.EFFECT)
	var unit: Dictionary = teams[side][i]
	var type: String = unit.type
	var base := str(rules.monsters.get(type, {"name": type}).name) if side == 0 else str(_enemy_def(type).get("name", type))
	return (base + Copy.t(Copy.REPLAY_MIRROR_TAG)) if bool(unit.get("is_mirror", false)) else base


func _team(side: int) -> void:
	var team: Array = teams[side]
	if team.is_empty():
		return
	var tint := RED if side == 1 else MINT
	var spacing := minf(142.0, 1376.0 / team.size())
	var left := (1440.0 - spacing * team.size()) / 2.0
	var y := 143 if side == 1 else 426
	var front := true
	for i in team.size():
		var unit: Dictionary = team[i]
		var x := roundf(left + spacing * i)
		var w := floorf(spacing)
		unit_areas[Vector2i(side, i)] = Rect2(x + 3, y, w - 6, 136)
		var cx := x + w * 0.5
		var current: int = int(hp[unit.id])
		var alive := current > 0
		var is_banished := bool(banished.get(unit.id, false))
		var is_mirror := bool(unit.get("is_mirror", false))
		var hit: Dictionary = hits.get(unit.id, {})
		var elapsed := (clock - float(hit.get("time", -10000))) / speed
		var swing := (clock - float(swings.get(unit.id, -10000))) / speed
		var motion := sin(PI * clampf(swing / 250.0, 0.0, 1.0)) * (14.0 if side == 1 else -14.0)
		var shake := sin(elapsed / 13.0) * 4.0 if (elapsed < 140.0 and int(hit.get("amount", 0)) > 0) else 0.0
		var bg := Color("#161b28")
		if is_banished:
			bg = Color("#1b172c")
		elif elapsed < 135.0 and int(hit.get("amount", 0)) > 0:
			bg = bg.lerp(RED, 0.43)
		elif elapsed < 135.0 and int(hit.get("heal", 0)) > 0:
			bg = bg.lerp(MINT, 0.30)
		_box(x + 3, y, w - 6, 136, bg)
		_box(x + 3, y, w - 6, 3, VIOLET if is_banished else (tint if front and alive else EDGE))
		if alive and not is_banished:
			front = false
		_text(x, y + 19, "%d  %s" % [i + 1, _name_of(side, i)], 13 if w < 100 else 16, PAPER if alive else SUB, w)
		_box(cx - 28, y + 92, 56, 6, INK)
		var idle := sin(clock * 0.004 + i) * 1.5 if (alive and not is_banished) else 0.0
		var entry := maxf(0.0, 1.0 - clock / 450.0) if side == 0 else 0.0
		var fade := 0.0 if alive else clampf(elapsed / 340.0, 0.0, 1.0)
		var alpha := (1.0 - entry) * (1.0 - fade) * (0.35 if is_banished else (0.78 if is_mirror else 1.0))
		var pos := Vector2(cx - 36 + shake - entry * 28.0, y + 22 + motion + idle + fade * 6.0).round()
		var modulate_color := Color(0.85, 0.9, 1.0, alpha) if is_mirror else Color(1, 1, 1, alpha)
		if icons.has(unit.type):
			draw_texture_rect(icons[unit.type], Rect2(pos, Vector2(72, 72)), false, modulate_color)
		else:
			var badge_fill := Color(0.38, 0.16, 0.22, alpha) if side == 1 else Color(0.14, 0.34, 0.32, alpha)
			_box(pos.x + 8, pos.y + 8, 56, 56, badge_fill)
			draw_rect(Rect2(pos.x + 8, pos.y + 8, 56, 56), Color(tint.r, tint.g, tint.b, alpha), false, 2)
			_text(pos.x + 8, pos.y + 47, _name_of(side, i).left(1), 28, Color(PAPER.r, PAPER.g, PAPER.b, alpha), 56)
		if is_banished and alive:
			_box(x + 12, y + 48, w - 24, 24, Color("#2a1e44e6"))
			_text(x, y + 66, Copy.t(Copy.REPLAY_BANISHED), 14, VIOLET, w)
		_box(x + 10, y + 101, w - 20, 6, EDGE)
		_box(x + 10, y + 101, (w - 20) * current / maxf(1.0, float(unit.max_hp)), 6, VIOLET if is_banished else tint)
		var state_txt := "%d / %d" % [current, int(unit.max_hp)] if alive else (Copy.t(Copy.REPLAY_FADED) if bool(expired_mirror.get(unit.id, false)) else Copy.t(Copy.KILLED))
		_text(x, y + 126, state_txt, 14, (VIOLET if is_banished else tint) if alive else SUB, w)
		if elapsed < 520.0 and not hit.is_empty():
			var offset := elapsed / 50.0
			var hit_y := 312.0 - offset if side == 1 else 386.0 - offset
			var amt := int(hit.get("amount", 0))
			var heal_amt := int(hit.get("heal", 0))
			var tag := str(hit.get("tag", ""))
			if amt > 0:
				_text(x, hit_y, "-%d" % amt, 21, GOLD, w)
			elif heal_amt > 0:
				_text(x, hit_y, "+%d" % heal_amt, 20, MINT, w)
			elif not tag.is_empty():
				_text(x, hit_y, tag, 17, VIOLET, w)
			var sub_parts := PackedStringArray()
			if amt > 0 and heal_amt > 0:
				sub_parts.append("+%d" % heal_amt)
			if not tag.is_empty() and (amt > 0 or heal_amt > 0):
				sub_parts.append(tag)
			if int(hit.get("armor_lost", 0)) > 0:
				sub_parts.append(Copy.t(Copy.REPLAY_ARMOR_MINUS) % int(hit.armor_lost))
			if int(hit.get("delay_ms", 0)) > 0:
				sub_parts.append(Copy.t(Copy.REPLAY_DELAY_SHORT) % HoverDetail.seconds_text(int(hit.delay_ms)))
			if not sub_parts.is_empty():
				_text(x, hit_y - 19.0, " ".join(sub_parts), 13, VIOLET, w)


func _log() -> void:
	_box(24, 589, 1392, 210, PANEL)
	_text(45, 626, Copy.t(Copy.BATTLE_LOG), 20, GOLD)
	_text(180, 625, Copy.t(Copy.REPLAY_ACTOR), 16, SUB)
	_text(388, 625, Copy.t(Copy.TARGET), 16, SUB)
	_text(596, 625, Copy.t(Copy.REPLAY_DAMAGE_HEAL), 16, SUB)
	_text(713, 625, Copy.t(Copy.REPLAY_HP_LEFT), 16, SUB)
	_text(830, 625, Copy.t(Copy.REPLAY_EFFECT_RELIC), 16, SUB)
	_text(1120, 625, Copy.t(Copy.REPLAY_LOG_COUNT) % [log_end, log_entries.size()], 16, SUB)
	if log_end > ROWS:
		_button("earlier", 1280, 599, 52, "↑")
	if log_end < log_entries.size():
		_button("later", 1344, 599, 52, "↓")
	if log_end == 0:
		_text(44, 675, Copy.t(Copy.REPLAY_WAIT_FIRST), 16, SUB)
	var y := 663
	for i in range(maxi(0, log_end - ROWS), log_end):
		var row: Dictionary = log_entries[i]
		_text(45, y, Copy.t(Copy.REPLAY_SECONDS) % (float(row.time) / 1000.0), 16, SUB)
		_text(180, y, str(row.actor), 16, RED if int(row.side) == 1 else MINT)
		_text(388, y, str(row.target), 16)
		var dmg_str := str(row.dmg)
		_text(596, y, dmg_str, 16, MINT if dmg_str.begins_with("+") else GOLD)
		_text(713, y, str(row.hp), 16)
		_text(830, y, str(row.note), 15, VIOLET)
		if bool(row.killed):
			_text(1300, y, Copy.t(Copy.REPLAY_DEFEATED), 16, RED)
		y += 29
	if round_index > 0:
		_button("prev", 26, 825, 124, Copy.t(Copy.PREV_BATTLE))
	_button("again", 166, 825, 124, Copy.t(Copy.REPLAY_AGAIN))
	if round_index + 1 < result.encounters.size():
		_button("next", 306, 825, 124, Copy.t(Copy.NEXT_BATTLE))
	_text(520, 852, Copy.t(Copy.REPLAY_SCROLL_HINT), 17, SUB)
	_text(1116, 852, Copy.t(Copy.REPLAY_DAMAGE_TOTAL) % _damage(), 19, MINT)


func _damage() -> int:
	return dealt_damage
