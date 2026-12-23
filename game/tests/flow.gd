extends SceneTree
## Exercise screen transitions without touching the player's running session.
var errors := 0

func _initialize() -> void:
    run.call_deferred()

func expect(ok: bool, description: String) -> void:
    if not ok:
        errors += 1
        push_error(description)

func right_button(control: Control, pos: Vector2, pressed: bool) -> void:
    mouse_button(control, pos, pressed, MOUSE_BUTTON_RIGHT)

func mouse_button(control: Control, pos: Vector2, pressed: bool, button := MOUSE_BUTTON_LEFT) -> void:
    var event := InputEventMouseButton.new()
    event.position = pos
    event.button_index = button
    event.pressed = pressed
    control._gui_input(event)

func right_motion(control: Control, pos: Vector2) -> void:
    var event := InputEventMouseMotion.new()
    event.position = pos
    event.button_mask = MOUSE_BUTTON_MASK_RIGHT
    control._gui_input(event)

func check_right_gestures(ui) -> void:
    var a := Vector2i(8, 6)
    var b := Vector2i(14, 6)
    expect(ui._submit({"op":"dig","a":a,"b":b}), "queue test excavation")
    var orders: Array = ui.state.orders.duplicate(true)
    expect(orders.size() == 7, "seven excavation orders")
    if orders.size() != 7:
        return
    ui._action("next")
    var top: Dictionary = orders.pop_back()
    orders.push_front(top)
    ui._action("top:%d" % top.id)
    expect(ui.state.orders == orders, "prioritize preserves order data and relative order of other jobs")
    expect(ui.page == 0 and ui.selected_order == top.id and ui.state.forecast.assigned[top.id] > 0,
        "prioritize locates the job and updates forecast")
    expect(ui.state.forecast.spent > 0, "prioritizing a dependent excavation does not stop work")
    expect(not ui.session.preview({"op":"prioritize","id":top.id,"revision":ui.state.revision}).ok,
        "already first")
    ui._tool("dig")
    right_button(ui.board, ui.board.cell_center(a), true)
    right_motion(ui.board, ui.board.cell_center(b))
    right_button(ui.board, ui.board.cell_center(b), false)
    expect(ui.tool == "select" and ui.state.orders.size() == 7, "right tool cancel does not begin a sweep")
    right_button(ui.board, ui.board.cell_center(a), true)
    right_motion(ui.board, ui.board.cell_center(b))
    right_button(ui.board, ui.board.cell_center(b), false)
    expect(ui.state.orders.is_empty() and ui.state.gold == 120, "right sweep cancels skipped-over excavation orders")

    for x in [9, 13]:
        expect(ui._submit({"op":"build","type":"MINE","anchor":Vector2i(x, 7),
            "shape":"SQUARE","rotation":0,"mirror":false}), "queue a paid building")
    expect(ui.state.orders.size() == 2 and ui.state.gold < 120, "paid orders reserved")
    right_button(ui.board, ui.board.cell_center(Vector2i(8, 7)), true)
    right_motion(ui.board, ui.board.cell_center(Vector2i(14, 7)))
    right_motion(ui.board, ui.board.cell_center(Vector2i(8, 7)))
    right_button(ui.board, ui.board.cell_center(Vector2i(8, 7)), false)
    expect(ui.state.orders.is_empty() and ui.state.gold == 120 and ui.state.ledger.size() == 4,
        "crossing multi-cell projects twice refunds each exactly once")

    ui._action("army")
    await process_frame
    var army: Control = ui.overlay
    var first_pool := Vector2(570, 195)
    var last_pool := first_pool + Vector2(3 * 53, 0)
    right_button(army, first_pool, true)
    right_motion(army, last_pool)
    expect(ui.state.squads.is_empty(), "swept recruits stay in their visible slots until release")
    right_button(army, last_pool, false)
    expect(ui.state.squads == [[1,2,3,4]], "right sweep quickly assigns each crossed unit in order")
    await process_frame
    var first_team: Vector2 = army.areas["slot:0:0:1"].get_center()
    var last_team: Vector2 = army.areas["slot:0:3:4"].get_center()
    right_button(army, first_team, true)
    right_motion(army, last_team)
    right_motion(army, first_team)
    right_button(army, first_team, false)
    expect(ui.state.squads == [[]], "right sweep removes crossed squad members once each")
    ui._return_to_game()

func check_formation_widths(ui) -> void:
    for month in range(1, 11):
        if month == 1:
            for pair in [["MINE", 9], ["RECRUIT", 13]]:
                expect(ui._submit({"op":"build","type":pair[0],"shape":"SQUARE",
                    "anchor":Vector2i(pair[1], 7),"rotation":0,"mirror":false}), "build formation fixture")
        if month == 3:
            expect(ui._submit({"op":"build","type":"DEN","shape":"SQUARE",
                "anchor":Vector2i(9, 11),"rotation":0,"mirror":false}), "expand formation fixture")
        if month in [4, 8]:
            expect(ui._submit({"op":"recruit","type":"TROLL" if month == 4 else "ORC","count":1}),
                "recruit wide unit")
        expect(ui._submit({"op":"end"}), "advance fixture month")
    expect(ui.state.units.size() == 6, "both wide unit types available")
    if ui.state.units.size() != 6:
        return
    ui._action("army")
    var army: Control = ui.overlay
    army.command.emit({"op":"formation","squads":[[1,5,6]]})
    await process_frame
    var single: Rect2 = army.areas["slot:0:0:1"]
    var troll: Rect2 = army.areas["slot:0:1:5"]
    var orc: Rect2 = army.areas["slot:0:2:6"]
    var empty: Rect2 = army.areas["slot:0:3:-1"]
    expect(troll.size.x == single.size.x * 4 and orc.size.x == single.size.x * 2,
        "wide units use four and two command cells")
    expect(single.end.x == troll.position.x and troll.end.x == orc.position.x and orc.end.x == empty.position.x,
        "wide units and remaining capacity pack without overlaps")
    expect(army.areas["slot:0:7:-1"].end.x == single.position.x + 12 * single.size.x,
        "team row ends at its command cap")

    mouse_button(army, single.get_center(), true)
    var destination := Vector2(troll.end.x - 8, troll.get_center().y)
    var motion := InputEventMouseMotion.new()
    motion.position = destination
    motion.button_mask = MOUSE_BUTTON_MASK_LEFT
    army._gui_input(motion)
    mouse_button(army, destination, false)
    expect(ui.state.squads == [[5,1,6]], "right half of the four-cell card inserts after the troll")
    await process_frame
    right_button(army, Vector2(troll.position.x + 25, troll.get_center().y), true)
    right_motion(army, destination - Vector2(single.size.x, 0))
    right_button(army, destination - Vector2(single.size.x, 0), false)
    expect(ui.state.squads == [[1,6]], "crossing multiple cells of one unit removes it once")

    var full_squad: Dictionary = ui.state.duplicate(true)
    full_squad.squads = [[5,7,8]]
    for id in [7,8]:
        full_squad.units.append({"id":id, "type":"TROLL"})
    army.refresh(full_squad, "")
    await process_frame
    var cards := 0
    var next_x := single.position.x
    for key in army.areas:
        if not key.begins_with("slot:0:"):
            continue
        var card: Rect2 = army.areas[key]
        expect(int(key.get_slice(":", 3)) >= 0 and card.size.x == single.size.x * 4,
            "a full troll squad has only four-cell cards")
        expect(card.position.x == next_x, "troll cards fill every command cell in order")
        next_x = card.end.x
        cards += 1
    expect(cards == 3 and next_x == single.position.x + 12 * single.size.x,
        "three trolls fill the command row with no empty slots")
    var third_year: Dictionary = ui.state.duplicate(true)
    third_year.year = 3
    third_year.units.clear()
    third_year.squads = [Array(range(1, 19))]
    for id in third_year.squads[0]:
        third_year.units.append({"id": id, "type": "GOBLIN"})
    army.refresh(third_year, "")
    await process_frame
    var last: Rect2 = army.areas.get("slot:0:17:18", Rect2())
    expect(last.has_area() and last.end.x <= 1416, "all 18 command cells fit the formation panel")
    expect(army.areas.get("slot:0:16:17", Rect2()).end.x == last.position.x,
        "the final two command cell hit targets remain adjacent")
    expect(ui._submit({"op": "debug_date", "year": 3, "month": 1}), "advance to the 18-point limit")
    expect(ui._submit({"op": "debug_units", "type": "GOBLIN", "count": 7}), "prepare a 17-point formation")
    expect(ui._submit({"op": "debug_units", "type": "ORC", "count": 1}), "add a 2-point reserve")
    expect(ui._submit({"op": "debug_units", "type": "GOBLIN", "count": 1}), "add a 1-point reserve")
    var near_full := Array(range(1, 14))
    expect(ui._submit({"op": "formation", "squads": [near_full]}), "deploy 17 command points")
    army.refresh(ui.state, "")
    army._assign_pool()
    var filled := near_full.duplicate()
    filled.append(15)
    expect(ui.state.squads == [filled], "auto-fill skips the 2-point reserve and fills the last cell")
    ui._return_to_game()

func key_press(key: Key) -> void:
    var event := InputEventKey.new()
    event.keycode = key
    event.pressed = true
    root.push_input(event, true)

func click_at(pos: Vector2) -> void:
    for pressed in [true, false]:
        var event := InputEventMouseButton.new()
        event.position = pos
        event.button_index = MOUSE_BUTTON_LEFT
        event.pressed = pressed
        root.push_input(event, true)

func check_cheats(ui) -> void:
    var before: Dictionary = ui.state.duplicate(true)
    click_at(ui.areas["menu"].get_center())
    await process_frame
    expect(not ui.areas.has("center"), "settings menu has no camera reset action")
    click_at(ui.areas["cheats"].get_center())
    expect(ui.overlay != null and ui.state == before, "opening cheats from the HUD does not change the game")
    if ui.overlay == null:
        return
    key_press(KEY_ESCAPE)
    expect(ui.overlay == null and ui.state == before, "Escape closes cheats without changes")
    key_press(KEY_C)
    expect(ui.overlay == null, "C is available")
    ui._action("cheats")
    if ui.overlay == null:
        return
    key_press(KEY_SPACE)
    expect(ui.state.month == 1 and ui.modal == "", "cheat controls block the normal month shortcut")
    var panel: Control = ui.overlay
    panel.find_child("GoldAmount", true, false).get_line_edit().text = "250"
    await process_frame
    var gold_button: Button = panel.find_child("AddGold", true, false)
    click_at(gold_button.get_global_rect().get_center())
    expect(ui.state.gold == 370 and ui.state.debug_used, "clicking add gold applies the typed amount and marks the run")
    expect(ui.state.ledger.size() == 1 and ui.state.ledger[0].kind == "debug_gold", "cheat gold appears in the ledger")
    panel.find_child("PlaceBuilding", true, false).pressed.emit()
    expect(ui.overlay == null and ui.debug_building, "cheat building tool opens the map")
    ui._action("shape:SQUARE")
    var cell := Vector2i(9, 6)
    expect(ui._submit({"op":"dig","a":cell,"b":cell}), "reserve a cell for excavation")
    var reserved: Dictionary = ui.state.duplicate(true)
    ui._press(cell)
    ui._press(Vector2i(23, 19))
    expect(ui.state == reserved and ui.debug_building, "instant building rejects occupied or out-of-bounds cells")
    var rock := Vector2i(13, 5)
    ui._press(rock)
    expect(ui.state.buildings.size() == 2 and ui.state.orders == reserved.orders and ui.state.dug.has(rock),
        "instant building excavates rock and preserves the queue")
    expect(not ui.debug_building and ui.state.gold == 370 and ui.state.forecast.income > before.forecast.income,
        "instant building costs nothing and produces immediately")
    expect(ui._submit({"op":"demolish","id":ui.state.buildings.back().id}) and ui.state.gold == 370,
        "free building demolition provides no refund")

    ui._action("cheats")
    panel = ui.overlay
    panel.find_child("JumpMonth", true, false).get_line_edit().text = "1"
    var jump: Button = panel.find_child("JumpDate", true, false)
    var first_month: Dictionary = ui.state.duplicate(true)
    jump.pressed.emit()
    expect(ui.overlay == panel and ui.state == first_month, "same-month jump is rejected without mutation")
    if ui.overlay != panel:
        return
    panel.find_child("JumpMonth", true, false).get_line_edit().text = "12"
    jump.pressed.emit()
    expect(ui.overlay == null and ui.state.month == 12 and ui.state.phase == "manage", "jump opens the requested operating month")
    expect(ui.state.orders == reserved.orders and ui.state.gold == 370 and ui.state.history.is_empty(),
        "jump does not settle skipped months or create reports")
    ui._action("silence")
    expect(ui.state.phase == "prepare" and ui.state.orders.is_empty(), "normal December settlement runs once after the jump")
    ui._action("cheats")
    panel = ui.overlay
    panel.find_child("UnitCount", true, false).get_line_edit().text = "5"
    panel.find_child("AddUnits", true, false).pressed.emit()
    expect(ui.state.units.size() == 9 and ui.state.population > ui.state.capacity and ui.state.squads.is_empty(),
        "cheat units join unassigned even above capacity during preparation")
    key_press(KEY_ESCAPE)
    expect(ui.modal == "prepare" and ui.overlay == ui.defense, "Escape closes cheats and returns to preparation")
    ui._action("fight")
    if ui.overlay:
        ui.overlay.finished.emit()
    expect(ui.state.phase == "report" and ui.state.history[0].totals.debug_gold == 250,
        "annual report accounts for cheat income")
    ui._action("cheats")
    panel = ui.overlay
    expect(panel.find_child("AddGold", true, false).disabled, "report prevents changes to settled balances")
    panel.find_child("JumpYear", true, false).get_line_edit().text = "3"
    panel.find_child("JumpDate", true, false).pressed.emit()
    expect(ui.state.year == 3 and ui.state.month == 1 and ui.state.phase == "manage" and ui.state.history.size() == 1,
        "jump from a report keeps past results without fabricating the skipped year")

func check_hover_detail(ui) -> void:
    var detail: Control = ui.detail
    var edge: Vector2 = ui.size - Vector2(20, 20)
    detail.offer("unit:1", edge, "怪物", ["生命值 22 / 22"], 0.0)
    detail.offer("unit:1", edge, "怪物", ["生命值 22 / 22"], 0.2)
    expect(not detail.visible, "passing over a target does not immediately show its detail")
    detail.offer("unit:1", edge, "怪物", ["生命值 22 / 22"], 0.2)
    expect(detail.visible and Rect2(Vector2.ZERO, ui.size).encloses(detail.get_rect()),
        "hover detail appears within the screen at a corner")
    expect(detail.mouse_filter == Control.MOUSE_FILTER_IGNORE, "hover detail does not intercept the mouse")
    var origin := detail.position
    detail.offer("unit:1", edge - Vector2(10, 10), "怪物", ["生命值 14 / 22"], 0.1)
    expect(detail.visible and detail.position == origin and detail._lines == ["生命值 14 / 22"],
        "live stats update without moving the detail")
    detail.offer("unit:2", edge, "勇者", ["生命值 42 / 42"], 0.1)
    expect(not detail.visible, "changing targets restarts the hover delay")
    ui._modal("intel")
    expect(not detail.visible and detail._key.is_empty(), "switching screens clears the previous hover")
    ui._modal("")

func check_seed(ui) -> void:
    var initial: Dictionary = ui.state.duplicate(true)
    ui._action("cheats")
    var field: LineEdit = ui.overlay.find_child("MapSeed", true, false)
    expect(field.text == str(initial.seed), "debug panel shows the current seed")
    var restart: Button = ui.overlay.find_child("RestartSeed", true, false)
    field.text = "-1"
    restart.pressed.emit()
    expect(ui.overlay != null and ui.state == initial, "invalid seed does not restart the run")
    field.text = str(initial.seed)
    restart.pressed.emit()
    expect(ui.overlay == null and ui.state == initial, "restarting with the current seed restores the layout")
    for kind in ["MINE", "DEN", "RECRUIT"]:
        ui._tool(kind)
        await process_frame
        var choices: Array = ui.state.shapes[kind]
        expect(ui.shape == choices[0] and choices.size() == 2, "first available shape selected")
        for id in ui.rules.buildings[kind].shapes:
            expect(ui.areas.has("shape:" + id) == choices.has(id), "only this run's shapes are visible")
        key_press(KEY_TAB)
        expect(ui.shape == choices[1], "Tab selects the second shape")
        key_press(KEY_TAB)
        expect(ui.shape == choices[0], "Tab wraps to the first shape")
    ui._tool("select")
    ui._action("cheats")
    ui.overlay.find_child("MapSeed", true, false).text = "2"
    ui.overlay.find_child("RestartSeed", true, false).pressed.emit()
    expect(ui.state.seed == 2, "explicit seed applied")
    await process_frame

func check_road_preview(ui) -> void:
    var corner := Vector2i(9,7)
    for anchor in [corner, Vector2i(11,7)]:
        ui._tool("DEN")
        ui._action("shape:SQUARE")
        ui._press(anchor)
    ui._tool("DEN")
    ui._action("shape:SQUARE")
    ui._hover(Vector2i(9,9))
    expect(corner in ui.board._affected and "切断" in ui.preview_error, "preview highlights the cut-off reservation")
    ui._hover(Vector2i(13,11))
    expect(ui.board._affected.is_empty() and ui.preview_error == "", "valid preview removes road warning")
    ui._tool("dig")
    ui._press(Vector2i(15,11))
    ui._release(Vector2i(16,11))
    expect(ui.preview_error == "" and "已安排挖掘 2 格" in ui.notice, "drag success is visible on release")

func check_map_camera(ui) -> void:
    ui._reset(2)
    key_press(KEY_1)
    expect(ui.tool == "select", "number keys are available outside the palette")
    key_press(KEY_TAB)
    expect(ui.drawer, "Tab opens engineering outside the palette")
    key_press(KEY_TAB)
    expect(not ui.drawer, "Tab closes engineering outside the palette")
    key_press(KEY_B)
    expect(ui.palette and ui.tool == "select", "B opens the building palette")
    key_press(KEY_1)
    await process_frame
    expect(ui.tool == "MINE", "building palette selects a building")
    var options: Array = ui.state.shapes.MINE
    if options.size() > 1:
        click_at(ui.areas["shape:" + options[1]].get_center())
        expect(ui.shape == options[1], "shape thumbnails choose the active footprint")
    ui._action("drawer")
    await process_frame
    var revision: int = ui.state.revision
    click_at(Vector2(1140, 390))
    expect(ui.state.revision == revision, "drawer background blocks map input")
    expect(not ui.areas.has("history"), "engineering does not expose a ledger")
    var income: Dictionary = ui.hud._income_sources()
    expect(income.get("CORE", 0) == ui.state.forecast.income and ui.state.forecast.income > 0,
        "the core appears as an income source and totals match the opening forecast")
    click_at(ui.areas["gold_details"].get_center())
    expect(ui.modal == "gold_details" and ui.drawer and ui.state.revision == revision,
        "gold opens income and maintenance details without changing the game or the engineering drawer")
    await process_frame
    key_press(KEY_ESCAPE)
    expect(ui.modal == "" and ui.drawer, "closing maintenance returns to engineering")
    await process_frame
    var board: Control = ui.board
    var last: Vector2i = board._grid - Vector2i.ONE
    for zoom in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
        for i in 14:
            mouse_button(board, Vector2(650, 390), true, zoom)
        for corner in [Vector2i.ZERO, Vector2i(last.x, 0), Vector2i(0, last.y), last]:
            board.pan_by(Vector2(1 if corner.x == 0 else -1, 1 if corner.y == 0 else -1) * 10000)
            var pointer: Vector2 = board.cell_center(corner)
            expect(Rect2(Vector2.ZERO, board.size).has_point(pointer)
                and not ui.hud.blocks_map(pointer) and board.cell_at(pointer) == corner,
                "camera can expose corner %s with the drawer and shape chooser open" % corner)
    var origin: Vector2 = board._origin
    mouse_button(board, Vector2(500, 400), true, MOUSE_BUTTON_MIDDLE)
    var motion := InputEventMouseMotion.new()
    motion.position = Vector2(560, 440)
    motion.relative = Vector2(60, 40)
    board._gui_input(motion)
    mouse_button(board, motion.position, false, MOUSE_BUTTON_MIDDLE)
    expect(board._origin != origin and ui.state.revision == revision, "middle drag pans without editing the map")
    ui._center_camera()
    origin = board._origin
    var movement := InputEventKey.new()
    movement.physical_keycode = KEY_D
    movement.pressed = true
    Input.parse_input_event(movement)
    Input.flush_buffered_events()
    ui._move_camera(0.1)
    expect(board._origin.x < origin.x and ui.tool == "MINE", "D pans while placing a building")
    var release := InputEventKey.new()
    release.physical_keycode = KEY_D
    Input.parse_input_event(release)
    Input.flush_buffered_events()
    origin = board._origin
    ui._move_camera(0.1)
    expect(board._origin == origin, "releasing D stops keyboard panning")
    key_press(KEY_Q)
    expect(ui.tool == "dig" and not ui.palette, "Q switches from building to excavation")
    key_press(KEY_E)
    expect(ui.tool == "dig", "E is available")
    key_press(KEY_B)
    expect(ui.tool == "select" and ui.palette, "B switches from excavation to building")
    key_press(KEY_1)
    expect(ui.tool == "MINE", "building stays available after switching tools")
    key_press(KEY_B)
    expect(ui.tool == "select" and not ui.palette, "pressing B again returns to inspection")
    key_press(KEY_Q)
    expect(ui.tool == "dig", "Q opens excavation")
    key_press(KEY_Q)
    expect(ui.tool == "select", "pressing Q again returns to inspection")
    await process_frame
    click_at(ui.areas["dig"].get_center())
    expect(ui.tool == "dig", "clicking excavation activates it")
    click_at(ui.areas["dig"].get_center())
    expect(ui.tool == "select", "clicking excavation again returns to inspection")
    key_press(KEY_G)
    expect(ui.overlay != null and ui.modal == "army", "G opens the army panel")
    key_press(KEY_ESCAPE)


func run() -> void:
    var ui = load("res://main.tscn").instantiate()
    root.add_child(ui)
    ui.uploader.enabled = false
    await process_frame
    check_hover_detail(ui)
    await process_frame
    await check_seed(ui)
    await check_cheats(ui)
    await check_map_camera(ui)
    ui._reset(2)
    expect(not ui.state.debug_used and ui.state.gold == 120 and ui.state.units.size() == 4, "new game clears cheats")
    check_road_preview(ui)
    ui._reset(2)
    await check_right_gestures(ui)
    ui._reset(2)
    await check_formation_widths(ui)
    ui._reset()
    await process_frame
    for attempt in 2:
        expect(ui.state.month == 1 and ui.state.gold == 120, "fresh start")
        ui._action("army")
        expect(ui.overlay != null, "open roster")
        await process_frame
        right_button(ui.overlay, Vector2(570, 195), true)
        right_button(ui.overlay, Vector2(570, 195), false)
        expect(ui.state.squads == [[1]], "quick join creates team")
        ui.overlay._activate("new")
        await process_frame
        await process_frame
        right_button(ui.overlay, ui.overlay.areas["slot:-1:0:2"].get_center(), true)
        right_button(ui.overlay, ui.overlay.areas["slot:-1:0:2"].get_center(), false)
        expect(ui.state.squads == [[1, 2]], "single-squad UI does not create a redundant empty squad")
        ui.overlay.command.emit({"op":"formation","squads":[]})
        ui.overlay.closed.emit()
        ui._action("end")
        expect(ui.modal == "reminder" and ui.state.month == 1, "idle work warning")
        ui._action("close")
        ui._action("end")
        ui._action("silence")
        for i in 8:
            ui._action("end")
        expect(ui.modal == "intel" and ui.state.month == 10, "warning")
        ui._action("close")
        for i in 3:
            ui._action("end")
        expect(ui.modal == "prepare" and ui.state.phase == "prepare", "preparation")
        expect(ui.overlay != null and ui.overlay == ui.defense, "automatic formation screen")
        await process_frame
        await process_frame
        expect(ui.state.has("oracle") and ui.overlay.oracle_pending == false
            and str(ui.overlay.oracle.get("title", "")) == "尚未编组 · 当前无法守住",
            "crystal ball shows a current prediction")
        key_press(KEY_ESCAPE)
        expect(ui.overlay == ui.defense, "cannot return to management")
        if attempt:
            ui.overlay.command.emit({"op":"formation","squads":[[1,2,3,4]]})
        await process_frame
        await process_frame
        mouse_button(ui.overlay, Vector2(1273, 855), true)
        if ui.overlay == ui.defense:
            mouse_button(ui.overlay, Vector2(1273, 855), false)
        await process_frame
        expect(ui.state.phase == "report", "fight locked")
        expect(ui.state.result.encounters.size() == attempt, "encounter count")
        var after: Dictionary = ui.state.duplicate(true)
        if ui.overlay: ui.overlay.finished.emit()
        await process_frame
        ui._action("replay")
        await process_frame
        if ui.overlay: ui.overlay.finished.emit()
        expect(ui.state == after, "replay did not mutate session")
        ui._action("yes")
        await process_frame
    print("Screen flow errors: ", errors)
    quit(1 if errors else 0)
