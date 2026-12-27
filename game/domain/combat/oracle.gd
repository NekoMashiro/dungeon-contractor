extends RefCounted
## Read-only pre-battle forecast. Uses the same combat rules as the official fight.

const Army = preload("res://domain/army/army.gd")
const Combat = preload("res://domain/combat/battle.gd")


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
	return result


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
