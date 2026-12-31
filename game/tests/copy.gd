extends SceneTree
## Copy table loads in headless mode and still returns the frozen v0.0.3 sentences.

const Copy = preload("res://copy.gd")
const Catalog = preload("res://mcp/catalog.gd")
const Resources = preload("res://ui/resources.gd")
const RelicIcons = preload("res://ui/relic_icons.gd")

var failures := 0
var checks := 0


func _initialize() -> void:
	_check(Copy.version() == "0.0.3", "copy.json version is 0.0.3")
	_check(Copy.t(Copy.MINE_DEPLETED) == "金矿已采空", "single mine depletion notice stays available")
	_check(Copy.t(Copy.MINE_DEPLETED_UNUSED) % 1 == "金矿已采空，本月少用 1 点{work}。", "single mine unused-labor notice")
	_check(Copy.t(Copy.MINES_DEPLETED) % 2 == "2 座金矿已采空", "multi mine depletion notice stays available")
	_check(Copy.t(Copy.MINES_DEPLETED_UNUSED) % [2, 3] == "2 座金矿已采空，本月共少用 3 点{work}。", "multi mine unused-labor notice")
	_check(Copy.t(Copy.MINE_ORE_SHORT) % 1 == "金矿储量不足，本月少用 1 点{work}。", "single mine ore-short notice")
	_check(Copy.t(Copy.MINES_ORE_SHORT) % [2, 3] == "2 座金矿储量不足，本月共少用 3 点{work}。", "multi mine ore-short notice")
	_check(Copy.t(Copy.MAIN_OPENING_PICK_GIFT) == "先从 3 件魔王赠礼中选定 1 件。", "opening notice no longer claims year-end invasion")
	_check(Copy.t(Copy.MAIN_SITE_CONNECTED_PLACEHOLDER) == "该地点暂时无法交互。", "connected unknown site no longer uses a development placeholder")
	_check(not Copy.has("missing.copy.id"), "missing id is reported as absent")
	_check(Catalog.GIFT_TIPS.size() == 7, "gift tips still resolve from the copy table")
	_check(str(Catalog.GIFT_TIPS["GIFT_LOAN"]).begins_with("注："), "loan tip stays available")
	_check(Resources.plain("本场{armor} +20") == "本场护甲 +20", "icon placeholders expand back to words for MCP")
	_check(Resources.plain("{hp_icon}80") == "生命值80", "icon-only placeholders expand back to words for MCP")
	_check(Resources.plain("开场{stun}敌方") == "开场眩晕敌方", "stun placeholder expands for MCP")
	_check(Resources.plain("30 点{damage}") == "30 点伤害", "damage placeholder expands for MCP")
	_check(Resources.plain("{regen}最大生命") == "回复最大生命", "regen placeholder expands for MCP")
	_check(Resources.plain("开场{banish}最前") == "开场放逐最前", "banish placeholder expands for MCP")
	_check(not str(Catalog.relic_card({"relics": {"SHOP_STEEL_SHIELD": {"desc": "本场{armor} +20", "name": "巨大钢盾", "pool": "SHOP", "order": 9, "params": [1, 20]}}}, "SHOP_STEEL_SHIELD").desc).contains("{"), "MCP relic desc stays readable")
	var rules: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))
	for relic_id in rules.relics:
		var desc := Resources.plain(str(rules.relics[relic_id].get("desc", "")))
		_check(not desc.contains("{"), "relic desc placeholders expand: %s" % relic_id)
		_check_icon(str(relic_id))
	_check_icon("SMALL_BLUEPRINT")
	_check(RelicIcons.get_icon("GIFT_EXTRA_BP") == RelicIcons.get_icon("SMALL_BLUEPRINT"), "GIFT_EXTRA_BP shares icon with SMALL_BLUEPRINT")
	_check(RelicIcons.all_ids().size() == rules.relics.size() + 1, "RelicIcons covers all 30 relics + SMALL_BLUEPRINT")
	print("Copy tests: %d checks, %d failures" % [checks, failures])
	quit(0 if failures == 0 else 1)


func _check_icon(id: String) -> void:
	var tex := RelicIcons.get_icon(id)
	_check(tex != null and tex.get_width() == 24 and tex.get_height() == 24, "icon exists and is 24x24: %s" % id)
	if tex != null:
		var img := tex.get_image()
		var opaque := 0
		for y in img.get_height():
			for x in img.get_width():
				if img.get_pixel(x, y).a > 0.0:
					opaque += 1
		_check(opaque >= 80, "icon has visible silhouette (%d px): %s" % [opaque, id])


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)
