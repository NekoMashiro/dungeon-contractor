extends SceneTree
## Session regression entry. Suites live beside this file; the command stays the same.

const Harness = preload("res://tests/harness.gd")
const Economy = preload("res://tests/economy.gd")
const World = preload("res://tests/world.gd")
const Army = preload("res://tests/army.gd")


func _initialize() -> void:
	var harness := Harness.new()
	if not harness.boot():
		quit(1)
		return
	Economy.new().run(harness)
	World.new().run(harness)
	Army.new().run(harness)
	print("Session tests: %d/%d suites, %d checks, %d failures" % [
		harness.finished, 17, harness.checks, harness.failures,
	])
	quit(0 if harness.failures == 0 and harness.finished == 17 else 1)
