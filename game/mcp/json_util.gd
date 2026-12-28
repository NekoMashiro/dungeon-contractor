extends RefCounted
## JSON-safe conversion and command coercion for the MCP host.


static func cell_array(value: Variant) -> Array:
	if value is Vector2i:
		return [value.x, value.y]
	if value is Vector2:
		return [int(value.x), int(value.y)]
	if value is Array and value.size() >= 2:
		return [as_int(value[0]), as_int(value[1])]
	if value is Dictionary and value.has("x") and value.has("y"):
		return [as_int(value.x), as_int(value.y)]
	return []


static func as_cell(value: Variant) -> Vector2i:
	var pair := cell_array(value)
	if pair.size() < 2:
		return Vector2i(-1, -1)
	return Vector2i(int(pair[0]), int(pair[1]))


static func as_int(value: Variant, fallback: int = 0) -> int:
	if value is int:
		return value
	if value is float:
		return int(value)
	if value is String and str(value).is_valid_int():
		return int(value)
	return fallback


static func as_bool(value: Variant, fallback: bool = false) -> bool:
	if value is bool:
		return value
	if value is int or value is float:
		return int(value) != 0
	if value is String:
		var text := str(value).to_lower()
		if text in ["true", "1", "yes"]:
			return true
		if text in ["false", "0", "no"]:
			return false
	return fallback


static func to_json(value: Variant) -> Variant:
	if value is Vector2i or value is Vector2:
		return cell_array(value)
	if value is Dictionary:
		var keys: Array = value.keys()
		var vector_keys := false
		for key in keys:
			if key is Vector2i or key is Vector2:
				vector_keys = true
				break
		if vector_keys:
			var rows: Array = []
			for key in keys:
				var cell := cell_array(key)
				rows.append({"x": cell[0], "y": cell[1], "value": to_json(value[key])})
			rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return a.x < b.x if a.y == b.y else a.y < b.y
			)
			return rows
		var out := {}
		for key in keys:
			out[str(key)] = to_json(value[key])
		return out
	if value is Array:
		var items: Array = []
		for item in value:
			items.append(to_json(item))
		return items
	return value


static func cells_json(cells: Array) -> Array:
	var out: Array = []
	for cell in cells:
		out.append(cell_array(cell))
	return out


static func coerce_command(raw: Dictionary) -> Dictionary:
	var cmd: Dictionary = raw.duplicate(true)
	if cmd.has("revision"):
		cmd.revision = as_int(cmd.revision)
	if cmd.has("id") and (cmd.id is int or cmd.id is float or (cmd.id is String and str(cmd.id).is_valid_int())):
		cmd.id = as_int(cmd.id)
	if cmd.has("labor"):
		cmd.labor = as_int(cmd.labor)
	if cmd.has("rotation"):
		cmd.rotation = as_int(cmd.rotation)
	if cmd.has("count"):
		cmd.count = as_int(cmd.count)
	if cmd.has("delta"):
		cmd.delta = as_int(cmd.delta)
	if cmd.has("year"):
		cmd.year = as_int(cmd.year)
	if cmd.has("month"):
		cmd.month = as_int(cmd.month)
	if cmd.has("amount"):
		cmd.amount = as_int(cmd.amount)
	if cmd.has("blueprint_uid"):
		cmd.blueprint_uid = as_int(cmd.blueprint_uid)
	if cmd.has("mirror"):
		cmd.mirror = as_bool(cmd.mirror)
	if cmd.has("paused"):
		cmd.paused = as_bool(cmd.paused)
	for key in ["a", "b", "anchor"]:
		if cmd.has(key):
			cmd[key] = as_cell(cmd[key])
	if cmd.get("ids") is Array:
		var ids: Array = []
		for item in cmd.ids:
			ids.append(str(item))
		cmd.ids = ids
	if cmd.get("squads") is Array:
		var squads: Array = []
		for squad in cmd.squads:
			var row: Array = []
			if squad is Array:
				for uid in squad:
					row.append(as_int(uid))
			squads.append(row)
		cmd.squads = squads
	return cmd
