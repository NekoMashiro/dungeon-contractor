extends RefCounted
## Read-only pre-battle forecast. Uses the same combat rules as the official fight.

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
		result.title = "尚未编组 · 当前无法守住" if setup.mode == "invasion" else "尚未编组 · 无法出征"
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
		result.title = "无法预测"
		return result
	result.won = outcome.won
	result.remaining = outcome.remaining
	var fought := _fought_monsters(outcome)
	result.monster_hp = fought.hp
	result.monster_max = fought.max_hp
	if outcome.won:
		result.title = _win_title(fought.hp, fought.max_hp)
		result.summary = "怪物剩余 %d 生命" % fought.hp
	else:
		result.title = _loss_title(outcome.remaining, outcome.initial)
		var foe := "守军" if setup.mode == "camp" else "勇者"
		result.summary = "%s剩余 %d 生命" % [foe, outcome.remaining]
	result["_detail"] = _detail_of(outcome)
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


## 简版战斗过程：每场战斗里谁先倒、谁打了谁。给 predict 的 detail 用。
## 注意：战斗事件里的 actor / target 是「该方队伍里的下标」，不是单位 id。
static func _detail_of(outcome: Dictionary) -> Array:
	var out: Array = []
	for encounter in outcome.get("encounters", []):
		var roster: Array = [[], []]
		for monster in encounter.get("monsters", []):
			roster[0].append(str(monster.get("type", "")))
		for enemy in encounter.get("heroes", []):
			roster[1].append(str(enemy.get("type", "")))
		var kills: Array = []
		var hits: Array = []
		for event in encounter.get("events", []):
			var by := _name_at(roster, int(event.get("side", 0)), int(event.get("actor", -1)))
			var on := _name_at(roster, 1 - int(event.get("side", 0)), int(event.get("target", -1)))
			if bool(event.get("killed", false)):
				kills.append({
					"time": int(event.get("time", 0)),
					"side": 1 - int(event.get("side", 0)),
					"type": on,
				})
			if hits.size() < 40:
				hits.append({
					"time": int(event.get("time", 0)),
					"by": by,
					"on": on,
					"damage": int(event.get("damage", 0)),
					"left": int(event.get("hp", 0)),
				})
		out.append({
			"index": int(encounter.get("index", 0)),
			"duration": int(encounter.get("duration", 0)),
			"damage": int(encounter.get("damage", 0)),
			"remaining": int(encounter.get("remaining", 0)),
			"won": bool(encounter.get("won", false)),
			"kills": kills,
			"hits": hits,
		})
	return out


static func _name_at(roster: Array, side: int, index: int) -> String:
	if side < 0 or side > 1 or index < 0:
		return ""
	var row: Array = roster[side]
	if index >= row.size():
		return ""
	return str(row[index])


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
		return "取得胜利"
	if hp * 5 >= max_hp * 3:
		return "压倒性胜利"
	if hp * 4 <= max_hp:
		return "惨烈胜利"
	return "取得胜利"


static func _loss_title(remaining: int, initial: int) -> String:
	if initial <= 0:
		return "防守失败"
	if remaining * 5 <= initial:
		return "血战惜败"
	if remaining * 5 >= initial * 3:
		return "一败涂地"
	return "防守失败"
