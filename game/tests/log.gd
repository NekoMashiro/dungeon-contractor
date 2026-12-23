extends SceneTree

const Session = preload("res://app/session.gd")
const SEED := 49
var session: Session
var failures := 0


func _initialize() -> void:
	var rules: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	session = Session.new(rules, SEED)
	var opening_id: String = session.game_id()
	_check(opening_id.length() >= 8 and opening_id != str(SEED), "Game ID is independent of the map seed")
	_check(not session.has_uploadable_log(), "Fresh session has nothing to upload")
	_send(_place("build", "RECRUIT", Vector2i(9, 7)))
	var pending := session.upload_payload("restart")
	_check(pending.game_id == opening_id and pending.snapshot_seq == 1, "First upload snapshot is numbered")
	_check(pending.log.pending.operations.size() == 1 and pending.log.pending.operations[0].op == "build",
		"Unsettled month operations are included in the upload snapshot")
	_check(session.playtest_log().months.is_empty(), "Manual export still omits the unsettled month")
	_check(session.has_uploadable_log(), "Pending orders make the log uploadable")
	_send(_place("build", "MINE", Vector2i(13, 7)))
	var station_id: int = session.view().orders[0].id
	var mine_id: int = session.view().orders[1].id
	_send({"op": "reorder", "id": mine_id, "delta": -1})
	_send({"op": "cancel", "id": mine_id})
	_send({"op": "cancel", "id": mine_id}, false)
	_send({"op": "end"})

	var move := _place("move", "RECRUIT", Vector2i(13, 7))
	move.id = station_id
	_send(move)
	for month in range(2, 12):
		_send({"op": "end"})
	_send({"op": "recruit", "type": "GOBLIN", "count": 1})
	_send({"op": "end"})
	_send({"op": "recruit", "type": "GOBLIN", "count": 1}, false)
	_send({"op": "formation", "squads": [[5]]})
	_send({"op": "fight"})

	var log := session.playtest_log()
	_check(log.game_id == opening_id and log.seed == SEED and log.rules_version == rules.version,
		"Opening identifiers")
	var report := session.upload_payload("report")
	_check(report.snapshot_seq == 2 and report.reason == "report", "Year report upload advances the snapshot")
	_check(report.log.pending.operations.is_empty() and report.log.defenses.size() == 1,
		"Report snapshot includes the defense and no leftover month operations")
	_check(log.months.size() == 12 and log.defenses.size() == 1, "Twelve settlements and one defense")
	var first: Dictionary = log.months[0]
	var ops := []
	for operation in first.operations:
		ops.append(operation.op)
	_check(ops == ["build", "build", "reorder", "cancel"], "Only successful commands in order")
	_check(first.operations[0].created_ids == [station_id], "Planned order ID exported")
	_check(first.operations[0].params.anchor == [9, 7], "Build coordinates")
	_check(first.gold.opening == int(rules.globals.START_GOLD), "Gold opens before order costs")
	_check(first.gold.closing == first.gold.opening + first.gold.income - first.gold.spending
		+ first.gold.refunds, "Monthly income and expenses reconcile")
	_check(first.construction[0].id == station_id and first.construction[0].completed,
		"Station completion")
	_check(log.months[1].operations[0].params.anchor == [13, 7], "Move target")
	_check(log.months[2].operations.is_empty() and log.months[2].gold.has("closing"), "Idle month")
	var december: Dictionary = log.months[11]
	_check(december.month == 12 and december.recruitment[0].completed, "December recruitment")
	_check(december.population.used == 5 and december.population.reserved == 0, "Final population")
	var defense: Dictionary = log.defenses[0]
	_check(defense.squads[0].monsters[0].id == december.recruitment[0].unit_id,
		"December recruit appears in deployed squad")
	var lineup: Dictionary = session.view().hero_lineup
	_check(defense.lineup_id == lineup.id and defense.lineup_name == lineup.name and
		defense.heroes.map(func(hero: Dictionary) -> String: return hero.type) == lineup.heroes,
		"Locked lineup and ordered positions recorded")
	_check(not defense.won and defense.remaining == session.view().result.remaining
		and log.final == {"year": 1, "ending": "defeat"}, "Defeat log")
	var decoded: Dictionary = JSON.parse_string(JSON.stringify(log))
	var anchor: Array = decoded.months[0].operations[0].params.anchor
	_check(anchor.size() == 2 and anchor[0] == 9 and anchor[1] == 7, "Coordinates survive JSON")
	log.months.clear()
	_check(session.playtest_log().months.size() == 12, "Snapshot does not share mutable state")
	var fresh_session := Session.new(rules, SEED)
	var fresh := fresh_session.playtest_log()
	_check(fresh.months.is_empty() and fresh.defenses.is_empty() and fresh.final.is_empty(),
		"Fresh session has its own log")
	_check(fresh_session.game_id() != opening_id, "A new session gets a new game ID even with the same seed")
	print("Playtest log checks: %d failures" % failures)
	quit(0 if failures == 0 else 1)


func _place(op: String, type: String, anchor: Vector2i) -> Dictionary:
	return {"op": op, "type": type, "anchor": anchor, "shape": "SQUARE",
		"rotation": 0, "mirror": false}


func _send(cmd: Dictionary, expected := true) -> void:
	cmd.revision = session.view().revision
	var result := session.dispatch(cmd)
	_check(result.ok == expected, "%s returned %s" % [cmd.op, result.reason])


func _check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		push_error(label)
