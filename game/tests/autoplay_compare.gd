extends SceneTree
## Offline Year-3 comparison: same final squad and relics vs the three locked hero teams.
## Does not start a campaign and does not feed results back into autoplay.

const Battle = preload("res://domain/combat/battle.gd")
const Oracle = preload("res://domain/combat/oracle.gd")


func _initialize() -> void:
	var rules: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	var input_path := _arg_value("--input")
	if input_path.is_empty():
		push_error("missing --input")
		quit(1)
		return
	var payload: Variant = JSON.parse_string(FileAccess.get_file_as_string(input_path))
	if not payload is Dictionary:
		push_error("input is not a JSON object")
		quit(1)
		return
	var squad_types: Array = payload.get("squad_types", [])
	var relics: Array = payload.get("relics", [])
	var units: Array = []
	var ids: Array = []
	for i in squad_types.size():
		units.append({"id": i + 1, "type": str(squad_types[i])})
		ids.append(i + 1)
	var state := {
		"year": 3,
		"month": 12,
		"units": units,
		"squads": [ids] if not ids.is_empty() else [],
		"relics": relics.duplicate(),
	}
	var rows: Array = []
	var wins := 0
	for lineup in rules.get("wave_pools", {}).get("3", []):
		state.hero_lineup = lineup.duplicate(true)
		var outcome: Dictionary = Battle.simulate(state, rules)
		var pred: Dictionary = Oracle.predict(state, rules)
		var won := bool(outcome.get("won", false))
		if won:
			wins += 1
		rows.append({
			"id": str(lineup.get("id", "")),
			"name": str(lineup.get("name", "")),
			"ok": bool(outcome.get("ok", false)),
			"won": won,
			"remaining_hero_hp": int(outcome.get("remaining", 0)),
			"monster_hp": int(pred.get("monster_hp", 0)),
			"monster_max": int(pred.get("monster_max", 0)),
			"title": str(pred.get("title", "")),
			"reason": str(outcome.get("reason", "")),
		})
	var report := {
		"squad_types": squad_types,
		"relics": relics,
		"wins": wins,
		"fights": rows.size(),
		"lineups": rows,
	}
	print("AUTOPLAY_COMPARE " + JSON.stringify(report))
	quit(0)


func _arg_value(flag: String) -> String:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if str(args[i]) == flag and i + 1 < args.size():
			return str(args[i + 1])
		if str(args[i]).begins_with(flag + "="):
			return str(args[i]).substr(flag.length() + 1)
	return ""
