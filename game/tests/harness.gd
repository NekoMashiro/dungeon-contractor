extends RefCounted
class_name SessionHarness
## Shared session-test helpers. Suites own the cases; this object owns setup and assertions.

const Session = preload("res://app/session.gd")
const SEED := 49  # All three small buildings offer squares and the den offers L.

var rules: Dictionary
var game: Session
var checks := 0
var failures := 0
var finished := 0


func boot() -> bool:
	var data = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	if not data is Dictionary:
		push_error("Run tools/export_rules.py before tests")
		return false
	rules = data
	return true


func fresh(seed_value: int = SEED) -> void:
	game = Session.new(rules, seed_value)


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(label)


func place(type: String, x: int, y: int, shape := "SQUARE") -> Dictionary:
	return {"op": "build", "type": type, "anchor": Vector2i(x, y),
		"shape": shape, "rotation": 0, "mirror": false}


func submit(cmd: Dictionary, valid := true) -> Dictionary:
	var before := game.view()
	cmd.revision = before.revision
	var preview := game.preview(cmd)
	check(game.view() == before, "preview mutated state")
	var result := game.dispatch(cmd)
	check(result == preview and result.ok == valid, "%s returned %s" % [cmd, result])
	var after := game.view()
	if valid:
		check(after.revision == before.revision + 1, "revision")
	else:
		check(after == before, "invalid command mutated state")
	return result


func end_month() -> void:
	var predicted: Dictionary = game.view().forecast
	submit({"op": "end"})
	var after := game.view()
	check(predicted == after.last and predicted.balance == after.gold, "incorrect forecast")
