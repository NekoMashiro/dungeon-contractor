extends RefCounted
## Read-only pre-battle forecast. Uses the same combat rules as the official fight.
const Copy = preload("res://copy.gd")

const Army = preload("res://domain/army/army.gd")
const Combat = preload("res://domain/combat/battle.gd")


## 同一快照（年/月/编队/遗物/规则摘要都一样）的预测结果直接复用，省掉重复全模拟。
const CACHE_LIMIT := 256
static var _cache: Dictionary = {}


static func predict(state: Dictionary, rules: Dictionary) -> Dictionary:
	return predict_battle(state, rules)


static func predict_battle(state: Dictionary, rules: Dictionary, options: Dictionary = {}) -> Dictionary:
	var setup := Combat.resolve_setup(state, rules, options)
	var result := {
		"status": "ready", "reason": "", "title": "", "summary": "",
		"won": false, "remaining": 0, "monster_hp": 0, "monster_max": 0,
		"key": _snapshot_key_for(state, rules, setup),
	}
	var extra_cap := Army.deploy_cap_bonus(setup.player_relics, rules)
	var month := int(state.get("month", 0))
	var illegal := Army.validate_formation(state.squads, state.units, rules, int(state.get("year", 1)),
		extra_cap, month, setup.mode == "camp")
	if not illegal.is_empty():
		result.status = "illegal"
		result.reason = illegal
		result.title = illegal
		return result
	if Army.nonempty_count(state.squads) == 0:
		result.status = "empty"
		result.title = Copy.t(Copy.ORACLE_EMPTY_CANNOT_HOLD) if setup.mode == "invasion" else Copy.t(Copy.ORACLE_EMPTY_CANNOT_RAID)
		return result
	var want_detail := bool(options.get("detail", false))
	var cache_key := str(result.key)
	if _cache.has(cache_key):
		var cached: Dictionary = _cache[cache_key].duplicate(true)
		var cached_detail: Array = cached.get("_detail", [])
		cached.erase("_detail")
		if want_detail:
			cached.detail = cached_detail
		return cached
	var outcome := Combat.simulate_with_setup(state, rules, setup)
	if not outcome.ok:
		result.status = "error"
		result.reason = outcome.reason
		result.title = Copy.t(Copy.CANNOT_PREDICT)
		return result
	result.won = outcome.won
	result.remaining = outcome.remaining
	var fought := _fought_monsters(outcome)
	result.monster_hp = fought.hp
	result.monster_max = fought.max_hp
	if outcome.won:
		result.title = _win_title(fought.hp, fought.max_hp)
		result.summary = Copy.t(Copy.ORACLE_MONSTER_HP_LEFT) % fought.hp
	else:
		result.title = _loss_title(outcome.remaining, outcome.initial, setup.mode == "camp")
		var foe := Copy.t(Copy.GARRISON) if setup.mode == "camp" else Copy.t(Copy.HERO)
		result.summary = Copy.t(Copy.ORACLE_SIDE_HP_LEFT) % [foe, outcome.remaining]
	result["_detail"] = _detail_of(outcome, rules)
	if _cache.size() >= CACHE_LIMIT:
		_cache.clear()
	_cache[cache_key] = result.duplicate(true)
	var out := result.duplicate(true)
	out.erase("_detail")
	if want_detail:
		out.detail = result["_detail"]
	return out


static func snapshot_key(state: Dictionary, rules: Dictionary, options: Dictionary = {}) -> String:
	return _snapshot_key_for(state, rules, Combat.resolve_setup(state, rules, options))


static func _snapshot_key_for(state: Dictionary, rules: Dictionary, setup: Dictionary) -> String:
	return JSON.stringify({
		"year": int(state.get("year", 1)),
		"month": int(state.get("month", 1)),
		"mode": setup.mode,
		"camp_id": setup.camp_id,
		"units": state.units,
		"squads": state.squads,
		"lineup": setup.lineup,
		"enemies": setup.enemies,
		"player_relics": setup.player_relics,
		"enemy_relics": setup.enemy_relics,
		"deploy": rules.get("deploy", {}),
		"digest": rules.get("digest", ""),
	})


## 简版战斗日志：照着界面上那份战斗日志的样子，给 MCP 也补一份。
## 注意：战斗事件里的 actor / target 是「该方队伍里的下标」，不是单位 id。
static func _detail_of(outcome: Dictionary, rules: Dictionary) -> Array:
	var out: Array = []
	for encounter in outcome.get("encounters", []):
		var roster: Array = [[], []]
		for monster in encounter.get("monsters", []):
			roster[0].append(str(monster.get("type", "")))
		for enemy in encounter.get("heroes", []):
			roster[1].append(str(enemy.get("type", "")))
		var kills: Array = []
		var hits: Array = []
		var log: Array = []
		for event in encounter.get("opening_events", []):
			log.append({"time": 0, "kind": "opening", "text": _opening_text(event, rules)})
		var merged: Array = []
		for event in encounter.get("events", []):
			merged.append({"t": int(event.get("time", 0)), "k": 0, "e": event})
		for event in encounter.get("periodic_events", []):
			merged.append({"t": int(event.get("time", 0)), "k": 1, "e": event})
		merged.sort_custom(func(a, b): return int(a.t) < int(b.t) if int(a.t) != int(b.t) else int(a.k) < int(b.k))
		for item in merged:
			var event: Dictionary = item.e
			if int(item.k) == 1:
				log.append({"time": int(item.t), "kind": "periodic", "text": _periodic_text(event, rules)})
				continue
			var side := int(event.get("side", 0))
			var by := _name_at(roster, side, int(event.get("actor", -1)), rules)
			var on := _name_at(roster, 1 - side, int(event.get("target", -1)), rules)
			var damage := int(event.get("damage", 0))
			var left := int(event.get("hp", 0))
			var tags: Array = []
			if bool(event.get("ambush", false)):
				tags.append(Copy.t(Copy.AMBUSH))
			if bool(event.get("crit", false)):
				tags.append(Copy.t(Copy.CRIT))
			if bool(event.get("ethereal_blocked", false)):
				tags.append(Copy.t(Copy.ORACLE_ETHEREAL_IMMUNE))
			if int(event.get("armor_lost", 0)) > 0:
				tags.append(Copy.t(Copy.ORACLE_ARMOR_BREAK) % int(event.get("armor_lost", 0)))
			if int(event.get("delay_ms", 0)) > 0:
				tags.append(Copy.t(Copy.ORACLE_STUN_DELAY) % (float(event.get("delay_ms", 0)) / 1000.0))
			if bool(event.get("death_drum", false)):
				tags.append(Copy.t(Copy.ORACLE_WAR_DRUM))
			var text := Copy.t(Copy.ORACLE_HIT_LINE) % [float(event.get("time", 0)) / 1000.0, by, on, damage, left]
			if not tags.is_empty():
				text += " · " + "、".join(tags)
			if bool(event.get("killed", false)):
				text += Copy.t(Copy.ORACLE_HIT_KILL) % on
				kills.append({"time": int(event.get("time", 0)), "side": 1 - side, "type": on})
			log.append({"time": int(event.get("time", 0)), "kind": "attack", "text": text})
			if hits.size() < 40:
				hits.append({
					"time": int(event.get("time", 0)),
					"by": by,
					"on": on,
					"damage": damage,
					"left": left,
				})
		var lost := 0
		for kill in kills:
			if int(kill.get("side", -1)) == 0:
				lost += 1
		out.append({
			"index": int(encounter.get("index", 0)),
			"duration": int(encounter.get("duration", 0)),
			"damage": int(encounter.get("damage", 0)),
			"remaining": int(encounter.get("remaining", 0)),
			"won": bool(encounter.get("won", false)),
			"lost": lost,
			"kills": kills,
			"hits": hits,
			"log": log,
		})
	return out


static func _relic_name(relic_id: String, rules: Dictionary) -> String:
	var relic: Dictionary = rules.get("relics", {}).get(relic_id, {})
	return str(relic.get("name", relic_id))


static func _opening_text(event: Dictionary, rules: Dictionary) -> String:
	var rid := str(event.get("relic", ""))
	var side := int(event.get("side", 0))
	var who := Copy.t(Copy.ALLY) if side == 0 else Copy.t(Copy.ENEMY)
	var head := "%s【%s】" % [who, _relic_name(rid, rules)]
	var parts: Array = []
	if event.has("delay_ms"):
		parts.append(Copy.t(Copy.ORACLE_STUN_TARGETS) % [event.get("targets", []).size(), float(event.get("delay_ms", 0)) / 1000.0])
	for key in ["armor_delta", "attack_delta"]:
		if int(event.get(key, 0)) != 0:
			var label := Copy.t(Copy.ARMOR) if key == "armor_delta" else Copy.t(Copy.ATTACK)
			parts.append(Copy.t(Copy.ORACLE_STAT_DELTA) % [label, int(event.get(key, 0)), event.get("targets", []).size()])
	if event.has("hp_pct"):
		parts.append(Copy.t(Copy.ORACLE_MIRROR_SPAWN) % [int(event.get("hp_pct", 0)), str(event.get("type", ""))])
	if event.has("damage_pct") and event.has("actors"):
		parts.append(Copy.t(Copy.ORACLE_BACKLINE_VOLLEY) % [event.get("actors", []).size(), int(event.get("damage_pct", 0))])
	if event.has("hits"):
		var total := 0
		var killed := 0
		for hit in event.get("hits", []):
			total += int(hit.get("damage", 0))
			if bool(hit.get("killed", false)):
				killed += 1
		parts.append(Copy.t(Copy.ORACLE_MULTI_HIT) % [event.get("hits", []).size(), total, (Copy.t(Copy.ORACLE_KILLED_COUNT) % killed) if killed > 0 else ""])
	if event.has("target") and event.has("duration_ms"):
		parts.append(Copy.t(Copy.ORACLE_BANISH_ONE) % (float(event.get("duration_ms", 0)) / 1000.0))
	if event.has("expire_at"):
		parts.append(Copy.t(Copy.ORACLE_MIRROR_STATS) % [str(event.get("type", "")), int(event.get("hp", 0)), int(event.get("attack", 0)), float(event.get("expire_at", 0)) / 1000.0])
	if parts.is_empty():
		return head + Copy.t(Copy.ORACLE_OPENING_TRIGGER)
	return head + "：" + "，".join(parts)


static func _periodic_text(event: Dictionary, rules: Dictionary) -> String:
	var rid := str(event.get("relic", ""))
	var side := int(event.get("side", 0))
	var who := Copy.t(Copy.ALLY) if side == 0 else Copy.t(Copy.ENEMY)
	var name := _relic_name(rid, rules)
	var what := str(event.get("event", ""))
	if what == "expire":
		return Copy.t(Copy.ORACLE_MIRROR_EXPIRE) % [who, name]
	if what == "return":
		return Copy.t(Copy.ORACLE_BANISH_RETURN) % [who, name]
	if event.has("heals"):
		var total := 0
		for heal in event.get("heals", []):
			total += int(heal.get("amount", 0))
		return Copy.t(Copy.ORACLE_HEAL) % [who, name, total]
	if event.has("affected"):
		return Copy.t(Copy.ORACLE_WEAKEN) % [who, name, event.get("affected", []).size()]
	return Copy.t(Copy.ORACLE_TRIGGER) % [who, name]


static func _name_at(roster: Array, side: int, index: int, rules: Dictionary = {}) -> String:
	if side < 0 or side > 1 or index < 0:
		return ""
	var row: Array = roster[side]
	if index >= row.size():
		return ""
	var type_id := str(row[index])
	var table: Dictionary = rules.get("heroes", {}) if side == 1 else rules.get("monsters", {})
	var definition: Dictionary = table.get(type_id, {})
	return str(definition.get("name", type_id))


static func _fought_monsters(outcome: Dictionary) -> Dictionary:
	var hp := 0
	var max_hp := 0
	for encounter in outcome.encounters:
		for monster in encounter.monsters:
			if monster.get("is_mirror", false):
				continue
			hp += int(monster.hp)
			max_hp += int(monster.initial)
	return {"hp": hp, "max_hp": max_hp}


static func _win_title(hp: int, max_hp: int) -> String:
	if max_hp <= 0:
		return Copy.t(Copy.ORACLE_WIN)
	if hp * 5 >= max_hp * 3:
		return Copy.t(Copy.ORACLE_WIN_OVERWHELMING)
	if hp * 4 <= max_hp:
		return Copy.t(Copy.ORACLE_WIN_COSTLY)
	return Copy.t(Copy.ORACLE_WIN)


static func _loss_title(remaining: int, initial: int, camp: bool = false) -> String:
	if camp:
		if initial <= 0:
			return Copy.t(Copy.ORACLE_CAMP_LOSS)
		if remaining * 5 <= initial:
			return Copy.t(Copy.ORACLE_CAMP_LOSS_NARROW)
		if remaining * 5 >= initial * 3:
			return Copy.t(Copy.ORACLE_CAMP_LOSS_ROUT)
		return Copy.t(Copy.ORACLE_CAMP_LOSS)
	if initial <= 0:
		return Copy.t(Copy.ORACLE_LOSS)
	if remaining * 5 <= initial:
		return Copy.t(Copy.ORACLE_LOSS_NARROW)
	if remaining * 5 >= initial * 3:
		return Copy.t(Copy.ORACLE_LOSS_ROUT)
	return Copy.t(Copy.ORACLE_LOSS)
