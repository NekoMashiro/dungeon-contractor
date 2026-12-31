extends SceneTree

const Session = preload("res://app/session.gd")
const Battle = preload("res://domain/combat/battle.gd")
const Oracle = preload("res://domain/combat/oracle.gd")
const SEED := 49

var rules: Dictionary
var game: Session
var checks := 0
var failures := 0


func _initialize() -> void:
	rules = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	# The scenarios below exercise particular matchups and failure bands.
	rules.erase("wave_pools")
	_bands()
	_session_flow()
	_third_year_limit()
	_backup_squad()
	_detail_and_cache()
	print("Oracle checks: %d, failures: %d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func _submit(cmd: Dictionary, valid := true) -> Dictionary:
	cmd.revision = game.view().revision
	var result := game.dispatch(cmd)
	_check(result.ok == valid, "%s -> %s" % [cmd.op, result.reason])
	return result


func _prepare_year1() -> void:
	game = Session.new(rules, SEED)
	var g0 := game.view()
	var pick_g := str(g0.gift_offers[0])
	for g in ["GIFT_SANATORIUM", "GIFT_PICKAXE", "GIFT_COMPASS", "GIFT_TEMP_LABOR"]:
		if g0.gift_offers.has(g):
			pick_g = g
			break
	_submit({"op": "pick_gift", "id": pick_g})
	_submit({"op": "pick_blueprints", "ids": ["BP_WORKSHOP", "BP_IRON_POST"]})
	var v := game.view()
	var bounds := Rect2i(0, 0, int(rules.globals.MAP_W), int(rules.globals.MAP_H))
	var bp_uid: int = v.owned_blueprints[1].uid # BP_IRON_POST (36g, 4w -> Orc + Skeleton)
	var placed := false
	for month in 11:
		_submit({"op": "end"})
	v = game.view()
	for y in range(20, 28):
		for x in range(20, 28):
			var cmd := {"op": "build", "type": "BLUEPRINT", "blueprint_uid": bp_uid,
				"anchor": Vector2i(x, y), "rotation": 0, "mirror": false, "revision": v.revision}
			if game.preview(cmd).ok:
				_submit(cmd)
				placed = true
				break
		if placed:
			break
	_check(placed, "placed Y1 blueprint in December")
	_submit({"op": "end"})
	_check(game.view().phase == "prepare" and game.view().units.size() == 6, "December blueprint units are available")


func _bands() -> void:
	_check(Oracle._win_title(60, 100) == "压倒性胜利", "win band 60%")
	_check(Oracle._win_title(59, 100) == "取得胜利", "win band mid")
	_check(Oracle._win_title(25, 100) == "惨烈胜利", "win band 25%")
	_check(Oracle._win_title(90, 150) == "压倒性胜利", "win band 60% of 150")
	_check(Oracle._win_title(37, 150) == "惨烈胜利", "win band 25% of 150")
	_check(Oracle._loss_title(20, 100) == "血战惜败", "loss band 20%")
	_check(Oracle._loss_title(21, 100) == "防守失败", "loss band mid")
	_check(Oracle._loss_title(60, 100) == "一败涂地", "loss band 60%")
	_check(Oracle._loss_title(36, 181) == "血战惜败", "loss band 20% of 181")
	_check(Oracle._loss_title(109, 181) == "一败涂地", "loss band 60% of 181")


func _session_flow() -> void:
	_prepare_year1()
	var empty := game.predict()
	_check(empty.status == "empty" and empty.title == "尚未编组 · 当前无法守住", "empty formation copy")
	var before := game.view()
	_check(before.oracle.status == "empty", "prepare view includes the oracle")
	_submit({"op": "formation", "squads": [[5, 1, 2, 3, 4]]})
	var ready := game.view()
	var predicted := game.predict()
	var fought := Battle.simulate(ready, rules)
	_check(predicted.status == "ready" and predicted.won == fought.won and predicted.remaining == fought.remaining,
		"prediction matches official combat")
	var fought_hp := 0
	var fought_max := 0
	for encounter in fought.encounters:
		for monster in encounter.monsters:
			fought_hp += int(monster.hp)
			fought_max += int(monster.initial)
	_check(predicted.monster_hp == fought_hp and predicted.monster_max == fought_max,
		"win bands use remaining HP of squads that actually fought")
	_check(ready.gold == before.gold and ready.squads == [[5, 1, 2, 3, 4]], "prediction does not spend or rewrite")
	_check(game.playtest_log().defenses.is_empty(), "prediction is not logged as a defense")
	_submit({"op": "formation", "squads": [[1, 2, 3, 4, 5]]})
	var swapped := game.predict()
	_check(swapped.key != predicted.key, "standing order changes the snapshot key")
	_submit({"op": "formation", "squads": [[5, 1, 2, 3, 4], []]}, true)
	_submit({"op": "formation", "squads": [[1], [2]]}, false)
	_check(game.view().squads == [[5, 1, 2, 3, 4], []], "illegal second squad is rejected")
	_check(game.predict().status == "ready", "illegal candidate does not replace the legal forecast")

	var stalled := rules.duplicate(true)
	stalled.heroes.KNIGHT.armor = 999
	stalled.heroes.GUARD.armor = 999
	stalled.heroes.SCOUT.armor = 999
	stalled.monsters.GOBLIN.attack = 1
	stalled.monsters.GOBLIN.armor = 999
	stalled.heroes.KNIGHT.attack = 1
	stalled.heroes.GUARD.attack = 1
	stalled.heroes.SCOUT.attack = 1
	var broken := Session.new(stalled, SEED)
	var bv := broken.view()
	broken.dispatch({"op": "pick_gift", "id": str(bv.gift_offers[0]), "revision": bv.revision})
	broken.dispatch({"op": "pick_blueprints", "ids": ["BP_WORKSHOP", "BP_IRON_POST"], "revision": broken.view().revision})
	for month in 12:
		broken.dispatch({"op": "end", "revision": broken.view().revision})
	broken.dispatch({"op": "formation", "squads": [[1, 2, 3, 4]], "revision": broken.view().revision})
	var error := broken.predict()
	_check(error.status == "error" and error.title == "无法预测", "simulation errors stay distinct from defeat")

	_submit({"op": "fight"})
	_check(game.view().result.won == fought.won and game.view().result.remaining == fought.remaining,
		"official fight matches the earlier prediction")
	_check(game.playtest_log().defenses.size() == 1, "only the official fight is logged")
	_check(not game.view().has("oracle"), "oracle leaves the prepare snapshot after combat")


func _third_year_limit() -> void:
	game = Session.new(rules, SEED)
	_submit({"op": "debug_date", "year": 3, "month": 12})
	_submit({"op": "debug_units", "type": "GOBLIN", "count": 10})
	_submit({"op": "end"})
	var squad := Array(range(1, 13)) # 12 population cap in v0.0.3
	_submit({"op": "formation", "squads": [squad]})
	var predicted := game.predict()
	_submit({"op": "formation", "squads": [Array(range(1, 14))]}, false)
	_submit({"op": "formation", "squads": [squad, [13]]}, false)
	_check(predicted.status == "ready" and game.predict() == predicted,
		"an over-cap candidate or second squad preserves the 12-population prediction")
	_submit({"op": "fight"})
	_check(game.view().result.won == predicted.won and game.view().result.remaining == predicted.remaining,
		"the year-three single-squad prediction matches the official fight")


func _backup_squad() -> void:
	# Keep coverage for the simulator's multi-squad format using explicit test rules.
	var multi := rules.duplicate(true)
	multi.deploy["2"].squads = 2
	game = Session.new(multi, SEED)
	_submit({"op": "debug_date", "year": 2, "month": 12})
	_submit({"op": "debug_units", "type": "TROLL", "count": 2})
	_submit({"op": "debug_units", "type": "ORC", "count": 2})
	_submit({"op": "end"})
	_check(game.view().phase == "prepare" and game.view().year == 2, "year 2 prepare for backup squad")
	_submit({"op": "formation", "squads": [[5, 6, 7, 8], [1, 2, 3, 4]]})
	var predicted := game.predict()
	var fought := Battle.simulate(game.view(), multi)
	_check(fought.ok and fought.won and fought.encounters.size() == 1,
		"year 2 first squad can win without the backup")
	var fought_max := 0
	for monster in fought.encounters[0].monsters:
		fought_max += int(monster.initial)
	var deployed_max := 0
	for squad in game.view().squads:
		for id in squad:
			deployed_max += int(rules.monsters[game.view().units[id - 1].type].hp)
	_check(predicted.monster_max == fought_max and fought_max < deployed_max,
		"unused backup squad is excluded from the win-band denominator")
	_check(predicted.won == fought.won and predicted.remaining == fought.remaining,
		"backup-squad prediction still matches official combat")


func _detail_and_cache() -> void:
	game = Session.new(rules, SEED)
	_submit({"op": "debug_date", "year": 3, "month": 12})
	_submit({"op": "debug_units", "type": "GOBLIN", "count": 10})
	_submit({"op": "end"})
	_submit({"op": "formation", "squads": [Array(range(1, 13))]})
	var plain := game.predict()
	_check(not plain.has("detail") and not plain.has("_detail"),
		"predict without detail keeps the payload small")
	var detailed := game.predict({"detail": true})
	_check(detailed.won == plain.won and detailed.remaining == plain.remaining,
		"detail does not change the verdict")
	var detail: Array = detailed.get("detail", [])
	_check(detail.size() == 1 and detail[0].get("kills", []).size() > 0,
		"detail reports the kill order of the single encounter")
	var first_hit: Dictionary = detail[0].hits[0] if detail[0].hits.size() > 0 else {}
	_check(str(first_hit.get("by", "")) != "" and str(first_hit.get("on", "")) != "",
		"detail resolves attacker and target names")
	var log: Array = detail[0].get("log", []) if detail.size() > 0 else []
	_check(log.size() > 0 and str(log[0].get("text", "")).contains("秒"),
		"detail carries a readable battle log")
	var lost := int(detail[0].get("lost", -1)) if detail.size() > 0 else -1
	var counted := 0
	for kill in detail[0].get("kills", []) if detail.size() > 0 else []:
		if int(kill.get("side", -1)) == 0:
			counted += 1
	_check(lost == counted, "detail reports how many of our units died")

	var again := game.predict({"detail": true})
	_check(again.get("detail", []) == detail, "cached prediction replays the same detail")
	var squads: Array = game.view().squads.duplicate(true)
	squads[0] = squads[0].duplicate()
	squads[0].reverse()
	_submit({"op": "formation", "squads": squads})
	var reordered := game.predict()
	_check(reordered.key != plain.key, "reordering the squad produces a different snapshot key")
