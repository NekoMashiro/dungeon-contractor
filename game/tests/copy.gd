extends SceneTree
## Copy table loads in headless mode and still returns the frozen v0.0.3 sentences.

const Copy = preload("res://copy.gd")
const Catalog = preload("res://mcp/catalog.gd")

var failures := 0
var checks := 0


func _initialize() -> void:
	_check(Copy.version() == "0.0.3", "copy.json version is 0.0.3")
	_check(Copy.t(Copy.MINE_DEPLETED) == "金矿已采空", "single mine depletion notice stays frozen")
	_check(Copy.t(Copy.MINES_DEPLETED) % 2 == "2 座金矿已采空", "multi mine depletion notice stays frozen")
	_check(Copy.t(Copy.MAIN_OPENING_PICK_GIFT).begins_with("年末勇者来袭"), "opening notice stays frozen")
	_check(not Copy.has("missing.copy.id"), "missing id is reported as absent")
	_check(Catalog.GIFT_TIPS.size() == 7, "gift tips still resolve from the copy table")
	_check(str(Catalog.GIFT_TIPS["GIFT_LOAN"]).begins_with("注："), "loan tip stays frozen")
	print("Copy tests: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)
