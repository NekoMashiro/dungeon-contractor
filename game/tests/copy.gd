extends SceneTree
## Copy table loads in headless mode and still returns the frozen v0.0.3 sentences.

const Copy = preload("res://copy.gd")
const Catalog = preload("res://mcp/catalog.gd")

var failures := 0
var checks := 0


func _initialize() -> void:
	_check(Copy.version() == "0.0.3", "copy.json version is 0.0.3")
	_check(Copy.t(Copy.MINE_DEPLETED) == "金矿已采空", "single mine depletion notice stays available")
	_check(Copy.t(Copy.MINE_DEPLETED_UNUSED) % 1 == "金矿已采空，本月少用 1 点劳力。", "single mine unused-labor notice")
	_check(Copy.t(Copy.MINES_DEPLETED) % 2 == "2 座金矿已采空", "multi mine depletion notice stays available")
	_check(Copy.t(Copy.MINES_DEPLETED_UNUSED) % [2, 3] == "2 座金矿已采空，本月共少用 3 点劳力。", "multi mine unused-labor notice")
	_check(Copy.t(Copy.MINE_ORE_SHORT) % 1 == "金矿储量不足，本月少用 1 点劳力。", "single mine ore-short notice")
	_check(Copy.t(Copy.MINES_ORE_SHORT) % [2, 3] == "2 座金矿储量不足，本月共少用 3 点劳力。", "multi mine ore-short notice")
	_check(Copy.t(Copy.MAIN_OPENING_PICK_GIFT) == "先从 3 件魔王赠礼中选定 1 件。", "opening notice no longer claims year-end invasion")
	_check(Copy.t(Copy.MAIN_SITE_CONNECTED_PLACEHOLDER) == "该地点暂时无法交互。", "connected unknown site no longer uses a development placeholder")
	_check(not Copy.has("missing.copy.id"), "missing id is reported as absent")
	_check(Catalog.GIFT_TIPS.size() == 7, "gift tips still resolve from the copy table")
	_check(str(Catalog.GIFT_TIPS["GIFT_LOAN"]).begins_with("注："), "loan tip stays available")
	print("Copy tests: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)
