extends ColorRect
const Copy = preload("res://copy.gd")

signal closed
signal restart(seed_value: int)
signal command(cmd: Dictionary)
signal place_building(kind: String)

const HUD = preload("res://ui/hud.gd")
const Portraits = preload("res://ui/units.gd")

var _rows: VBoxContainer
var _summary: Label
var _feedback: Label


func setup(state: Dictionary, rules: Dictionary) -> void:
	color = Color("#070a13d9")
	theme = Theme.new()
	theme.default_font = HUD.FACE
	theme.default_font_size = 19
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 780
	var style := StyleBoxFlat.new()
	style.bg_color = HUD.PANEL
	style.border_color = HUD.EDGE
	style.set_border_width_all(2)
	style.content_margin_left = 30
	style.content_margin_right = 30
	style.content_margin_top = 24
	style.content_margin_bottom = 24
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 14)
	panel.add_child(_rows)

	var heading := _row()
	var title := Label.new()
	title.text = Copy.t(Copy.CHEAT_PANEL)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", HUD.GOLD)
	heading.add_child(title)
	_button(heading, "Close", Copy.t(Copy.CHEAT_CLOSE_ESC), func(): closed.emit())
	_summary = _label("", HUD.PAPER)
	_rows.add_child(HSeparator.new())

	var gold_row := _row(Copy.t(Copy.GOLD))
	var amount := _number(gold_row, "GoldAmount", 1, 10000, 100, Copy.t(Copy.CHEAT_GOLD_SUFFIX))
	var gold := _button(gold_row, "AddGold", Copy.t(Copy.CHEAT_ADD_GOLD), func():
		amount.apply()
		command.emit({"op": "debug_gold", "amount": int(amount.value)}))
	gold.disabled = state.phase == "report"

	var unit_row := _row(Copy.t(Copy.MONSTER))
	var units := _options(unit_row, rules.monsters, rules.monsters.keys(), Portraits.make_icons())
	var count := _number(unit_row, "UnitCount", 1, 20, 1, Copy.t(Copy.CHEAT_UNIT_SUFFIX))
	var add_units := _button(unit_row, "AddUnits", Copy.t(Copy.CHEAT_ADD_NOW), func():
		count.apply()
		command.emit({"op": "debug_units", "type": units.get_selected_metadata(), "count": int(count.value)}))
	add_units.disabled = state.phase == "report"
	_label(Copy.t(Copy.CHEAT_UNITS_HINT))

	var build_row := _row(Copy.t(Copy.CHEAT_BUILDING_BLUEPRINT))
	var mine_btn := _button(build_row, "PlaceMine", Copy.t(Copy.CHEAT_FREE_MINE), func():
		place_building.emit("MINE"))
	mine_btn.disabled = state.phase != "manage"
	if rules.has("blueprints"):
		var bp_keys: Array = rules.blueprints.keys()
		var bp_opts := _options(build_row, rules.blueprints, bp_keys)
		var add_bp := _button(build_row, "AddBlueprint", Copy.t(Copy.CHEAT_GRANT_BLUEPRINT), func():
			command.emit({"op": "debug_blueprint", "blueprint_id": bp_opts.get_selected_metadata()}))
		add_bp.disabled = state.phase == "report"
	_label(Copy.t(Copy.CHEAT_BUILD_HINT))

	if rules.has("relics"):
		var relic_row := _row(Copy.t(Copy.CHEAT_RELIC_GIFT))
		var r_keys: Array = rules.relics.keys()
		r_keys.sort_custom(func(a: String, b: String) -> bool:
			return int(rules.relics[a].get("order", 999)) < int(rules.relics[b].get("order", 999))
		)
		var relic_opts := _options(relic_row, rules.relics, r_keys)
		var add_relic := _button(relic_row, "AddRelic", Copy.t(Copy.CHEAT_GRANT_RELIC), func():
			command.emit({"op": "debug_relic", "relic_id": relic_opts.get_selected_metadata()}))
		add_relic.disabled = state.phase == "report"
		var reveal_btn := _button(relic_row, "RevealAll", Copy.t(Copy.CHEAT_REVEAL_ALL), func():
			command.emit({"op": "debug_reveal_all"}))
		reveal_btn.disabled = state.phase == "report"
		var clear_rec := _button(relic_row, "ClearRecovery", Copy.t(Copy.CHEAT_CLEAR_RECOVERY), func():
			command.emit({"op": "debug_clear_recovery"}))
		clear_rec.disabled = state.phase == "report"

	var date_row := _row(Copy.t(Copy.RECRUIT_CALENDAR))
	var months := int(rules.globals.MONTHS_YEAR)
	var years := int(rules.globals.WIN_YEARS)
	var can_jump: bool = state.year < years or (state.phase == "manage" and state.month < months)
	var next_year: int = state.year
	var next_month: int = state.month
	if can_jump:
		if state.phase != "manage" or state.month == months:
			next_year += 1
			next_month = 1
		else:
			next_month += 1
	var year := _number(date_row, "JumpYear", 1, years, next_year, Copy.t(Copy.CHEAT_YEAR_SUFFIX))
	var month := _number(date_row, "JumpMonth", 1, months, next_month, Copy.t(Copy.CHEAT_MONTH_SUFFIX))
	var jump := _button(date_row, "JumpDate", Copy.t(Copy.CHEAT_JUMP_DATE), func():
		year.apply()
		month.apply()
		command.emit({"op": "debug_date", "year": int(year.value), "month": int(month.value)}))
	jump.disabled = not can_jump
	_label(Copy.t(Copy.CHEAT_JUMP_HINT))
	var seed_row := _row(Copy.t(Copy.CHEAT_MAP_SEED))
	var field := LineEdit.new()
	field.name = "MapSeed"
	field.text = str(state.seed)
	field.size_flags_horizontal = SIZE_EXPAND_FILL
	seed_row.add_child(field)
	_button(seed_row, "RestartSeed", Copy.t(Copy.CHEAT_RESTART_SEED), func():
		var value := field.text.strip_edges()
		if not value.is_valid_int() or value.to_int() < 0 or str(value.to_int()) != value:
			feedback(Copy.t(Copy.CHEAT_SEED_INVALID), false)
			return
		restart.emit(value.to_int()))
	_label(Copy.t(Copy.CHEAT_RESTART_HINT))
	_feedback = _label(Copy.t(Copy.CHEAT_MARK_HINT), HUD.MINT)
	refresh(state)


func refresh(state: Dictionary) -> void:
	_summary.text = Copy.t(Copy.CHEAT_STATUS_LINE) % [
		state.year, state.month, state.gold, state.units.size(), state.labor]


func feedback(message: String, ok: bool) -> void:
	_feedback.text = message
	_feedback.add_theme_color_override("font_color", HUD.MINT if ok else HUD.RED)


func _row(caption := "") -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_rows.add_child(row)
	if caption != "":
		var label := Label.new()
		label.text = caption
		label.custom_minimum_size.x = 112
		row.add_child(label)
	return row


func _label(message: String, tint := HUD.SUB) -> Label:
	var label := Label.new()
	label.text = message
	label.add_theme_color_override("font_color", tint)
	_rows.add_child(label)
	return label


func _number(row: HBoxContainer, id: String, low: int, high: int, initial: int, suffix: String) -> SpinBox:
	var field := SpinBox.new()
	field.name = id
	field.min_value = low
	field.max_value = high
	field.value = initial
	field.suffix = suffix
	field.custom_minimum_size.x = 120
	row.add_child(field)
	return field


func _options(row: HBoxContainer, definitions: Dictionary, kinds: Array, portraits := {}) -> OptionButton:
	var field := OptionButton.new()
	field.custom_minimum_size.x = 168
	for kind in kinds:
		if portraits.has(kind):
			field.add_icon_item(portraits[kind], definitions[kind].name)
		else:
			field.add_item(definitions[kind].name)
		field.set_item_metadata(field.item_count - 1, kind)
	field.select(0)
	row.add_child(field)
	return field


func _button(row: HBoxContainer, id: String, caption: String, apply: Callable) -> Button:
	var button := Button.new()
	button.name = id
	button.text = caption
	button.custom_minimum_size = Vector2(132, 42)
	button.pressed.connect(apply)
	row.add_child(button)
	return button
