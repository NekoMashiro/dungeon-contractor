extends RefCounted
## Player-facing rulebook text: names, stats, and the same explanations the UI shows.

const HoverDetail = preload("res://ui/hover_detail.gd")
const JsonUtil = preload("res://mcp/json_util.gd")

const GIFT_TIPS := {
	"GIFT_LOAN": "注：第 2、3 年 1 月初自动各扣 50 金，余额不足会扣为负数。",
	"GIFT_TEMP_LABOR": "注：第 1 年 1~12 月可用，第 2 年 1 月起到期。",
	"GIFT_EXTRA_BP": "注：小型蓝图占地 1×2、4 工，仍需支付建造费并施工。",
	"GIFT_COMPASS": "注：仅提前显示最近 3 处问号的情报，不挖通道路，仍需挖通后交互。",
	"GIFT_PICKAXE": "注：第 1 年生效，1/2/3 劳力月产变为 4/8/12 金，第 2 年到期。",
	"GIFT_VOUCHER": "注：仅限第 1 年首座年度怪物建筑，付费后秒完工（怪物次月供劳力）。",
	"GIFT_SANATORIUM": "注：对本局首场营地战或年末防御自动消耗，免疗养但仍不可同月重战。",
}

const BAND_CN := {"near": "近档", "mid": "中档", "far": "远档"}
const TERRAIN_CN := {0: "黑曜石", 1: "松土", 2: "硬岩"}
const KIND_CN := {"SHOP": "地城商店", "RUIN": "古代遗迹", "CAMP": "远古营地"}


static func shape_dims_text(rules: Dictionary, shape_id: String) -> String:
	var cells: Array = rules.get("shapes", {}).get(shape_id, [])
	if cells.is_empty():
		return "?"
	var max_x := 0
	var max_y := 0
	for c in cells:
		max_x = maxi(max_x, int(c[0]))
		max_y = maxi(max_y, int(c[1]))
	return "%d×%d" % [max_x + 1, max_y + 1]


static func grants_text(rules: Dictionary, grants: Array) -> String:
	var parts: Array = []
	for g in grants:
		var mname := str(rules.monsters.get(str(g.type), {}).get("name", str(g.type)))
		parts.append("%s×%d" % [mname, int(g.count)])
	return "、".join(parts)


static func unit_card(def: Dictionary, type_id: String = "") -> Dictionary:
	var card := {
		"id": type_id,
		"name": str(def.get("name", type_id)),
		"hp": int(def.get("hp", 0)),
		"attack": int(def.get("attack", 0)),
		"armor": int(def.get("armor", 0)),
		"interval_ms": int(def.get("interval_ms", 0)),
		"interval_seconds": float(int(def.get("interval_ms", 0))) / 1000.0,
		"population": int(def.get("population", 0)),
		"labor": int(def.get("labor", 0)),
		"ability": str(def.get("ability", "")),
		"target_count": int(def.get("target_count", 1)),
		"effect": int(def.get("effect", 0)),
		"stats_text": "生命 %d    攻击 %d    护甲 %d    间隔 %s 秒" % [
			int(def.get("hp", 0)), int(def.get("attack", 0)), int(def.get("armor", 0)),
			str(int(def.get("interval_ms", 0)) / 1000.0),
		],
		"ability_lines": HoverDetail.ability_lines(def),
		"ability_target": HoverDetail.ability_target(def),
		"ability_effect": HoverDetail.ability_effect(def),
	}
	return card


static func relic_card(rules: Dictionary, relic_id: String) -> Dictionary:
	var def: Dictionary = rules.get("relics", {}).get(relic_id, {})
	var card := {
		"id": relic_id,
		"order": int(def.get("order", 0)),
		"name": str(def.get("name", relic_id)),
		"pool": str(def.get("pool", "")),
		"desc": str(def.get("desc", "")),
		"params": JsonUtil.to_json(def.get("params", [])),
	}
	if GIFT_TIPS.has(relic_id):
		card.tip = GIFT_TIPS[relic_id]
	return card


static func blueprint_card(rules: Dictionary, bp_id: String) -> Dictionary:
	var def: Dictionary = rules.get("blueprints", {}).get(bp_id, {})
	var grants: Array = def.get("grants", [])
	var grant_cards: Array = []
	var total_units := 0
	var total_pop := 0
	var total_labor := 0
	for g in grants:
		var mtype := str(g.type)
		var cnt := int(g.count)
		var monster: Dictionary = rules.get("monsters", {}).get(mtype, {})
		total_units += cnt
		total_pop += int(monster.get("population", 0)) * cnt
		total_labor += int(monster.get("labor", 0)) * cnt
		var unit := unit_card(monster, mtype)
		unit.count = cnt
		grant_cards.append(unit)
	return {
		"id": bp_id,
		"name": str(def.get("name", bp_id)),
		"pool": str(def.get("pool", "")),
		"cost": int(def.get("cost", 0)),
		"work": int(def.get("work", 0)),
		"shape": str(def.get("shape", "")),
		"shape_dims": shape_dims_text(rules, str(def.get("shape", ""))),
		"area": int(def.get("area", 0)),
		"grants": JsonUtil.to_json(grants),
		"grants_text": grants_text(rules, grants),
		"grant_units": grant_cards,
		"total_units": total_units,
		"total_population": total_pop,
		"total_labor": total_labor,
		"summary": "%s · 造价 %d 金 · 占地 %s · 施工 %d 点 · 完工获得 %s" % [
			str(def.get("name", bp_id)), int(def.get("cost", 0)),
			shape_dims_text(rules, str(def.get("shape", ""))), int(def.get("work", 0)),
			grants_text(rules, grants),
		],
	}


static func camp_card(rules: Dictionary, camp_id: String) -> Dictionary:
	var def: Dictionary = rules.get("camps", {}).get(camp_id, {})
	var garrison: Array = def.get("garrison", [])
	var enemies: Array = []
	for kind in garrison:
		var enemy: Dictionary = rules.get("camp_monsters", {}).get(str(kind), {})
		enemies.append(unit_card(enemy, str(kind)))
	var relic_id := str(def.get("relic", ""))
	return {
		"id": camp_id,
		"name": str(def.get("name", camp_id)),
		"tier": int(def.get("tier", 1)),
		"garrison": JsonUtil.to_json(garrison),
		"garrison_count": garrison.size(),
		"enemies": enemies,
		"relic": relic_card(rules, relic_id) if not relic_id.is_empty() else {},
	}


static func ruin_card(rules: Dictionary, ruin_id: String) -> Dictionary:
	var def: Dictionary = rules.get("ruins", {}).get(ruin_id, {})
	var relic_id := str(def.get("relic", ""))
	return {
		"id": ruin_id,
		"name": str(def.get("name", ruin_id)),
		"relic": relic_card(rules, relic_id) if not relic_id.is_empty() else {},
	}


static func command_help() -> Array:
	return [
		{"op": "pick_gift", "when": "开局赠礼 3 选 1", "fields": {"id": "赠礼 ID，必须来自当前 choices"}, "example": {"op": "pick_gift", "id": "当前 choices 中的赠礼 ID"}},
		{"op": "pick_blueprints", "when": "每年蓝图 4 选 2", "fields": {"ids": "恰好 2 个当前 choices 中的蓝图 ID"}, "example": {"op": "pick_blueprints", "ids": ["当前 choices 中的两个蓝图 ID"]}},
		{"op": "dig", "when": "经营阶段框选挖掘", "fields": {"a": "[x,y] 起点", "b": "[x,y] 终点，单格时与 a 相同"}, "example": {"op": "dig", "a": [19, 24], "b": [19, 24]}},
		{"op": "build", "when": "经营阶段放置金矿或蓝图建筑", "fields": {"type": "MINE 或 BLUEPRINT", "shape": "金矿形状，来自本局 mine_shapes", "blueprint_uid": "建造蓝图时的库存 uid", "anchor": "[x,y]", "rotation": "0-3", "mirror": "true/false"}, "example": {"op": "build", "type": "MINE", "shape": "SQUARE", "anchor": [20, 20], "rotation": 0, "mirror": false}},
		{"op": "set_labor", "when": "给已完工金矿分配本月劳力", "fields": {"id": "建筑 ID", "labor": "0 到该矿当前上限"}, "example": {"op": "set_labor", "id": 2, "labor": 3}},
		{"op": "cancel", "when": "取消工程队列中的一项", "fields": {"id": "订单 ID"}, "example": {"op": "cancel", "id": 5}},
		{"op": "reorder", "when": "工程上移或下移", "fields": {"id": "订单 ID", "delta": "-1 上移，1 下移"}, "example": {"op": "reorder", "id": 5, "delta": -1}},
		{"op": "prioritize", "when": "把工程置顶", "fields": {"id": "订单 ID"}, "example": {"op": "prioritize", "id": 5}},
		{"op": "demolish", "when": "拆除已完工建筑。拆蓝图建筑会失去对应怪物，不退金币", "fields": {"id": "建筑 ID"}, "example": {"op": "demolish", "id": 3}},
		{"op": "shop_buy", "when": "在已接通商店限购 1 件", "fields": {"site_id": "商店 ID", "item_kind": "relic 或 blueprint", "item_id": "商品 ID"}, "example": {"op": "shop_buy", "site_id": "S1", "item_kind": "relic", "item_id": "SHOP_WHETSTONE"}},
		{"op": "ruin_start", "when": "在已接通遗迹开工", "fields": {"site_id": "遗迹 ID", "mode": "explore 探险得遗物，dismantle 拆除得小型蓝图"}, "example": {"op": "ruin_start", "site_id": "R1", "mode": "explore"}},
		{"op": "ruin_pause", "when": "暂停或继续遗迹工程", "fields": {"id": "遗迹订单 ID", "paused": "true 暂停，false 继续"}, "example": {"op": "ruin_pause", "id": 8, "paused": true}},
		{"op": "formation", "when": "经营或战前调整编队。营地战与年防共用一份编队", "fields": {"squads": "二维数组，元素为单位 ID。外层每个数组是一队（本版每年通常 1 队），内层数组的顺序就是站位：从前排到后排，双方都按前排优先互相攻击，所以谁放前面谁先挨打"}, "example": {"op": "formation", "squads": [[1, 2, 3, 4]]}},
		{"op": "camp_fight", "when": "1～10 月对已接通营地出征。必须先 predict 且预测获胜，并带上 oracle_key", "fields": {"site_id": "营地 ID", "oracle_key": "predict 返回的 key"}, "example": {"op": "camp_fight", "site_id": "C1", "oracle_key": "..."}},
		{"op": "end", "when": "结束本月经营并月结", "fields": {}, "example": {"op": "end"}},
		{"op": "fight", "when": "战前确认后开始年末防御", "fields": {}, "example": {"op": "fight"}},
		{"op": "next_year", "when": "年报阶段且本年守住后进入下一年", "fields": {}, "example": {"op": "next_year"}},
		{"op": "debug_gold", "when": "作弊：增加金币。卡住或需要布置局面时使用", "fields": {"amount": "1 到 10000"}, "example": {"op": "debug_gold", "amount": 200}},
		{"op": "debug_units", "when": "作弊：直接获得怪物", "fields": {"type": "怪物类型，如 GOBLIN", "count": "1 到 20"}, "example": {"op": "debug_units", "type": "TROLL", "count": 2}},
		{"op": "debug_blueprint", "when": "作弊：发放一张蓝图到库存", "fields": {"blueprint_id": "蓝图 ID"}, "example": {"op": "debug_blueprint", "blueprint_id": "SM_GOBLIN"}},
		{"op": "debug_relic", "when": "作弊：获得一件遗物或赠礼", "fields": {"relic_id": "遗物 ID"}, "example": {"op": "debug_relic", "relic_id": "SHOP_WHETSTONE"}},
		{"op": "debug_reveal_all", "when": "作弊：侦察全部未处理问号，仍需挖通后交互", "fields": {}, "example": {"op": "debug_reveal_all"}},
		{"op": "debug_clear_recovery", "when": "作弊：立刻结束疗养和新兵劳力等待", "fields": {}, "example": {"op": "debug_clear_recovery"}},
		{"op": "debug_date", "when": "作弊：跳到之后的未结算经营月份", "fields": {"year": "1-3", "month": "1-12"}, "example": {"op": "debug_date", "year": 1, "month": 12}},
		{"op": "debug_build", "when": "作弊：免费并立即完工放置建筑", "fields": {"type": "MINE 或 BLUEPRINT", "shape": "金矿形状", "blueprint_uid": "蓝图 uid", "anchor": "[x,y]", "rotation": "0-3", "mirror": "true/false"}, "example": {"op": "debug_build", "type": "MINE", "shape": "SQUARE", "anchor": [20, 20], "rotation": 0, "mirror": false}},
	]


static func play_guide() -> Dictionary:
	return {
		"goal": "守住三年年末勇者入侵。任一年失守即终局，守住第三年即胜利。",
		"loop": [
			"开局先选 1 件魔王赠礼，再选 2 张年度怪物蓝图。",
			"经营月可挖矿、建金矿、建蓝图建筑、分配采矿劳力、处理已接通事件。",
			"金矿必须盖在矿格上，0 金、4 点施工；完工次月才能分配 0～3 点劳力采金。",
			"怪物来自蓝图建筑完工，不通过招募站。新怪物次月才提供劳力。",
			"10 月公开并锁定当年勇者阵容。12 月月结后进入防御准备。",
			"1～10 月可对已接通远古营地出征；须水晶球预测获胜。战后参战怪物疗养。",
			"未揭示事件只显示问号。挖到四邻接一边并连回核心后才揭示类型和内容。",
			"经营阶段观察里的 places 给出当前合法落位；更多位置用 inspect kind=places。",
			"predict 可带 detail=true，额外返回 log（照着界面战斗日志写的可读行：开场遗物、每一击、周期效果）、lost（我方阵亡数）和 kills（阵亡顺序）。界面玩家能看战斗动画和日志，MCP 只能靠这个复盘。",
			"predict 结果按快照缓存：编队、遗物、年月都没变时重复调用直接复用，不再重算。",
			"卡住或需要布置局面时可用 debug_ 作弊指令。",
		],
		"hidden_information": [
			"未侦察且未揭示的问号不显示类型、名称和奖励。",
			"地图无战争迷雾：地形、矿格和外围矿洞开局可见。",
		],
		"commands": command_help(),
	}


static func section(rules: Dictionary, name: String) -> Dictionary:
	var key := name.strip_edges().to_lower()
	if key.is_empty() or key == "index":
		return index()
	if key == "all":
		return {
			"error": "全量图鉴过大，请按分类查询。",
			"index": index(),
		}
	match key:
		"guide", "help":
			return play_guide()
		"globals":
			return {"globals": JsonUtil.to_json(rules.get("globals", {})), "notes": _global_notes()}
		"buildings":
			return {"buildings": JsonUtil.to_json(rules.get("buildings", {})), "shapes": JsonUtil.to_json(rules.get("shapes", {}))}
		"monsters":
			return {"monsters": _unit_map(rules.get("monsters", {}))}
		"heroes":
			return {"heroes": _unit_map(rules.get("heroes", {}))}
		"camp_monsters":
			return {"camp_monsters": _unit_map(rules.get("camp_monsters", {}))}
		"blueprints":
			return {"blueprints": _blueprint_brief_map(rules)}
		"relics", "gifts":
			return {"relics": _relic_brief_map(rules)}
		"camps":
			return {"camps": _camp_brief_map(rules)}
		"ruins":
			return {"ruins": _ruin_map(rules)}
		"commands":
			return {"commands": command_help()}
		_:
			return {"error": "未知图鉴分类", "index": index()}


static func index() -> Dictionary:
	return {
		"sections": ["guide", "globals", "buildings", "monsters", "heroes", "camp_monsters", "blueprints", "relics", "camps", "ruins", "commands"],
		"hint": "catalog 一次只查一个 section。对局细节用 inspect。",
	}


static func full(rules: Dictionary) -> Dictionary:
	return {
		"version": str(rules.get("version", "")),
		"guide": play_guide(),
		"globals": JsonUtil.to_json(rules.get("globals", {})),
		"global_notes": _global_notes(),
		"buildings": JsonUtil.to_json(rules.get("buildings", {})),
		"shapes": JsonUtil.to_json(rules.get("shapes", {})),
		"monsters": _unit_map(rules.get("monsters", {})),
		"heroes": _unit_map(rules.get("heroes", {})),
		"camp_monsters": _unit_map(rules.get("camp_monsters", {})),
		"blueprints": _blueprint_map(rules),
		"relics": _relic_map(rules),
		"camps": _camp_map(rules),
		"ruins": _ruin_map(rules),
		"deploy": JsonUtil.to_json(rules.get("deploy", {})),
	}


static func _unit_map(defs: Dictionary) -> Dictionary:
	var out := {}
	for id in defs:
		out[str(id)] = unit_card(defs[id], str(id))
	return out


static func _blueprint_map(rules: Dictionary) -> Dictionary:
	var out := {}
	for id in rules.get("blueprints", {}):
		out[str(id)] = blueprint_card(rules, str(id))
	return out


static func _blueprint_brief_map(rules: Dictionary) -> Dictionary:
	var out := {}
	for id in rules.get("blueprints", {}):
		var card := blueprint_card(rules, str(id))
		out[str(id)] = {
			"name": card.name,
			"cost": card.cost,
			"work": card.work,
			"shape": card.shape_dims,
			"grants": card.grants_text,
			"labor": card.total_labor,
			"summary": card.summary,
		}
	return out


static func _relic_map(rules: Dictionary) -> Dictionary:
	var out := {}
	for id in rules.get("relics", {}):
		out[str(id)] = relic_card(rules, str(id))
	return out


static func _relic_brief_map(rules: Dictionary) -> Dictionary:
	var out := {}
	for id in rules.get("relics", {}):
		var card := relic_card(rules, str(id))
		var row := {"name": card.name, "pool": card.pool, "desc": card.desc}
		if card.has("tip"):
			row.tip = card.tip
		out[str(id)] = row
	return out


static func _camp_map(rules: Dictionary) -> Dictionary:
	var out := {}
	for id in rules.get("camps", {}):
		out[str(id)] = camp_card(rules, str(id))
	return out


static func _camp_brief_map(rules: Dictionary) -> Dictionary:
	var out := {}
	for id in rules.get("camps", {}):
		var card := camp_card(rules, str(id))
		var enemies: Array = []
		for enemy in card.enemies:
			enemies.append("%s 生命%d 攻%d 甲%d" % [enemy.name, enemy.hp, enemy.attack, enemy.armor])
		out[str(id)] = {
			"name": card.name,
			"tier": card.tier,
			"enemies": enemies,
			"relic": str(card.relic.get("name", "")),
			"relic_desc": str(card.relic.get("desc", "")),
		}
	return out


static func _ruin_map(rules: Dictionary) -> Dictionary:
	var out := {}
	for id in rules.get("ruins", {}):
		out[str(id)] = ruin_card(rules, str(id))
	return out


static func _global_notes() -> Array:
	return [
		"地图 48×48，起步开挖区 8×8。松土 1 点工作量，硬岩 2 点，黑曜石不可挖。",
		"开局 50 金、4 只哥布林。本版无核心固定收入、无怪物维护费。",
		"金矿每月最多 3 点劳力，每点产 3 金，产量不超过覆盖矿格剩余储量。",
		"商店遗物 80 金，小型蓝图 40 金，每店限购 1 件。遗迹探险 40 金、10 工，拆除 0 金、10 工，每月最多投入 3 点。",
		"疗养 2 个月。营地出征最晚 10 月。每年通常只能出战 1 队。",
	]
