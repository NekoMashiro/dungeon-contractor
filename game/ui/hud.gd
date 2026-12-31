extends Control
## Management HUD. Draws the dungeon screen and dialogs; the scene root owns input.
const Copy = preload("res://copy.gd")

const FACE = preload("res://fonts/DungeonSC.ttf")
const Draw = preload("res://ui/draw.gd")
const Resources = preload("res://ui/resources.gd")
const Mining = preload("res://domain/world/mining.gd")
const Events = preload("res://domain/world/events.gd")
const Gifts = preload("res://domain/campaign/gifts.gd")
const RelicsPanel = preload("res://ui/relics_panel.gd")
const RelicIcons = preload("res://ui/relic_icons.gd")
const PAGE := 4
const BP_PER_PAGE := 4
const BUILD_KEYS := ["MINE"]
const INK := Draw.INK
const PANEL := Draw.PANEL
const EDGE := Draw.EDGE
const CARD := Draw.CARD
const PAPER := Draw.PAPER
const SUB := Draw.SUB
const GOLD := Draw.GOLD
const MINT := Draw.MINT
const VIOLET := Draw.VIOLET
const RED := Draw.RED

const DIG_BUTTON := Rect2i(560, 832, 154, 52)
const BUILD_BUTTON := Rect2i(726, 832, 154, 52)
const ENGINEERING_PANEL := Rect2i(1124, 78, 292, 530)
const SETTINGS_PANEL := Rect2i(16, 68, 248, 174)
const ICONS := {
    "settings": ["...####...",".#.####.#.","##########","###....###","###....###",
        "###....###","###....###","##########",".#.####.#.","...####..."],
    "dig": ["..####....","..++++##..","......++#.",".....#.+#.","....#+#.+#",
        "...#+#..+#","..#+#....#",".#+#......","#+#.......","##........"],
    "build": [".#####....","##++++##..","##++++###.",".#######..","...###....",
        "...#+#....","...#+#....","...#+#....","...#+#....","...###...."],
    "orders": ["..........","##.#######","+#.+++++++","..........","##.#######",
        "+#.+++++++", "..........","##.#######","+#.+++++++",".........."],
    "army": ["...####...","...#++##..","...#++++#.","...######.","....++++..",
        "....+##+..","....+##+..",".....##...","....####..","...######."],
    "rotate": ["....###...","..##+++##.","..#....+##",".......###",".....#####",
        "..........","##........","##.....#..",".##+++##..","...###...."],
    "flip": ["....++....","....++....","..#....#..",".##....##.","###....###",
        "###....###",".##....##.","..#....#..","....++....","....++...."],
    "next": ["##........","#+##......","#+++##....","#+++++##..","#+++++++##",
        "#+++++++##","#+++++##..","#+++##....","#+##......","##........"],
}

var host


func bind(owner) -> void:
    host = owner
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
    set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    var cursor := Image.create_empty(24,24,false,Image.FORMAT_RGBA8)
    var rows: Array = ICONS.dig
    for y in rows.size():
        for x in rows[y].length():
            var pixel: String = rows[y][x]
            if pixel != ".":
                cursor.fill_rect(Rect2i(x*2,y*2,2,2),GOLD if pixel=="#" else PAPER)
    Input.set_custom_mouse_cursor(ImageTexture.create_from_image(cursor),Input.CURSOR_CROSS,Vector2(16,4))


func title_of(kind: String) -> String:
    if kind == "DIG":
        return Copy.t(Copy.DIG)
    if kind == "BLUEPRINT":
        return Copy.t(Copy.MONSTER_BLUEPRINT)
    if kind == "RUIN":
        return Copy.t(Copy.RUIN_WORK)
    if host.rules.buildings.has(kind):
        return host.rules.buildings[kind].name
    return kind


func item_title(item: Dictionary) -> String:
    var t := str(item.get("type", ""))
    if t == "BLUEPRINT":
        return str(item.get("name", Copy.t(Copy.MONSTER_BLUEPRINT)))
    if t == "RUIN":
        return str(item.get("name", Copy.t(Copy.RUIN_WORK)))
    return title_of(t)


func grants_text(grants: Array) -> String:
    var parts: Array = []
    for g in grants:
        var mname := str(host.rules.monsters.get(str(g.type), {}).get("name", str(g.type)))
        parts.append("%s×%d" % [mname, int(g.count)])
    return "、".join(parts)


func shape_dims_text(shape_id: String) -> String:
    var cells: Array = host.rules.get("shapes", {}).get(shape_id, [])
    if cells.is_empty():
        return "?"
    var max_x := 0
    var max_y := 0
    for c in cells:
        max_x = maxi(max_x, int(c[0]))
        max_y = maxi(max_y, int(c[1]))
    return "%d×%d" % [max_x + 1, max_y + 1]


func available_blueprints() -> Array:
    var list: Array = []
    for bp in host.state.get("owned_blueprints", []):
        if str(bp.get("status", "")) == "available":
            list.append(bp)
    return list


func _box(x:int, y:int, w:int, h:int, fill:Color, edge:=Color.TRANSPARENT) -> void:
    Draw.box(self, x, y, w, h, fill, edge)

func _label(x:int, y:int, msg:String, fs:=18, tint:=PAPER, width:=-1, align:=HORIZONTAL_ALIGNMENT_LEFT) -> void:
    Draw.label(self, x, y, msg, fs, tint, width, align)

func _wrapped(x:int, y:int, msg:String, width:float, fs:=16, tint:=PAPER, max_lines:=-1) -> void:
    Draw.wrapped_label(self, x, y, msg, width, fs, tint, max_lines)

func _right(x:int, y:int, msg:String, fs:=18, tint:=PAPER) -> void:
    Draw.right(self, x, y, msg, fs, tint)

func _button(key:String, x:int, y:int, w:int, h:int, msg:String, active:=false, primary:=false, fs:=17) -> void:
    Draw.hud_button(self, host.areas, host.over, key, x, y, w, h, msg, active, primary, fs)

func _disabled_button(x:int, y:int, w:int, h:int, msg:String, fs:=16) -> void:
    _box(x, y, w, h, Color("#181e2c"), Color("#2c3448"))
    _label(x, y + (h + fs) / 2 - 2, msg, fs, SUB, w, HORIZONTAL_ALIGNMENT_CENTER)

func _icon(id: String, center: Vector2i, tint: Color, scale_px := 2) -> void:
    var rows: Array = ICONS[id]
    var start := center - Vector2i(10, rows.size()) * scale_px / 2
    for y in rows.size():
        for x in rows[y].length():
            var pixel: String = rows[y][x]
            if pixel != ".":
                _box(start.x+x*scale_px,start.y+y*scale_px,scale_px,scale_px,
                    tint if pixel=="#" else Color(tint,0.58))


func _keycap(text: String, right: int, center_y: int, primary := false) -> int:
    var w := maxi(23,ceili(FACE.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x)+12)
    var x := right-w
    _box(x,center_y-11,w,22,Color("#eab563") if primary else INK,Color("#94622f") if primary else EDGE)
    _label(x,center_y+5,text,13,INK if primary else SUB,w,HORIZONTAL_ALIGNMENT_CENTER)
    return w


func _icon_button(key: String, rect: Rect2i, icon: String, text: String, shortcut: String,
        active := false, primary := false) -> void:
    var x := rect.position.x
    var y := rect.position.y
    var w := rect.size.x
    var h := rect.size.y
    var cy := y+h/2
    _button(key,x,y,w,h,"",active,primary)
    var tint := INK if primary else (GOLD if active else PAPER)
    if text == "":
        if shortcut == "":
            _icon(icon,Vector2i(x+w/2,cy),tint)
        else:
            _icon(icon,Vector2i(x+16,cy),tint)
            _keycap(shortcut,x+w-7,cy)
        return
    var slot := _keycap(shortcut,x+w-8,cy,primary)+8 if shortcut != "" else 0
    _icon(icon,Vector2i(x+16,cy),tint)
    _label(x+32,cy+6,text,17,tint,w-36-slot)


func _chosen_panel() -> Rect2i:
    if host.chosen.is_empty():
        return Rect2i()
    if str(host.chosen.type) == "MINE":
        return Rect2i(18, 558, 286, 170)
    if str(host.chosen.type) == "BLUEPRINT":
        return Rect2i(18, 594, 286, 134)
    return Rect2i(18, 610, 286, 116)


# These regions also block map input in the gaps between their buttons.
func blocks_map(pos: Vector2) -> bool:
    if host.modal != "":
        return true
    if Rect2(0,0,1440,62).has_point(pos) or Rect2(18,735,176,150).has_point(pos):
        return true
    if (Rect2(DIG_BUTTON).has_point(pos) or Rect2(BUILD_BUTTON).has_point(pos)) or Rect2(1152,798,272,86).has_point(pos):
        return true
    if host.drawer and Rect2(ENGINEERING_PANEL).has_point(pos):
        return true
    if host.menu and Rect2(SETTINGS_PANEL).has_point(pos):
        return true
    if host.palette and Rect2(214,752,922,74).has_point(pos):
        return true
    if host.is_placing_building() and _shape_panel().has_point(pos):
        return true
    if not host.drawer and Rect2(1170,752,254,40).has_point(pos):
        return true
    if host.notice != "" and Rect2(240,72,868 if host.drawer else 960,36).has_point(pos):
        return true
    return not host.chosen.is_empty() and Rect2(_chosen_panel()).has_point(pos)


func _draw() -> void:
    if host == null or host.state.is_empty():
        return
    if host.modal in ["intel", "report"]:
        return
    host.areas.clear()
    if host.modal in ["prepare","army","camp"]:
        _box(0,0,1440,900,INK)
        return
    _header()
    _tools()
    _footer()
    if host.drawer:
        _box(1124,78,292,530,PANEL,EDGE)
        _label(1142,113,Copy.t(Copy.WORKS),22,GOLD)
        _button("drawer",1358,89,40,28,"×")
        _labor()
        _queue()
    if host.menu:
        _box(16,68,248,174,PANEL,EDGE)
        _label(32,98,Copy.t(Copy.SETTINGS),20,GOLD)
        _label(32,127,Copy.t(Copy.HUD_SEED) % host.state.seed,15,SUB)
        _button("cheats",32,142,216,34,Copy.t(Copy.CHEAT_PANEL),host.state.debug_used)
        _button("reset",32,186,216,34,Copy.t(Copy.RESTART))
    if host.modal != "":
        _dialog()


func _header() -> void:
    _box(0,0,1440,62,PANEL,EDGE)
    _icon_button("menu",Rect2i(16,12,44,38),"settings","","",host.menu)
    draw_texture_rect(host.icons.CORE,Rect2(72,9,44,44),false)
    _label(124,40,Copy.t(Copy.GAME_TITLE),23,GOLD)
    for x in [276,634,918,1132]:
        _box(x,14,1,34,EDGE)
    var f: Dictionary = host.state.forecast
    host.areas["gold_details"] = Rect2(290,10,330,42)
    if host.over == "gold_details":
        _box(290,10,330,42,CARD,EDGE)
    Resources.draw(self,"gold",298,19)
    var gold := Copy.t(Copy.HUD_GOLD) % host.state.gold
    _label(330,39,gold,21,RED if host.state.gold < 0 else GOLD)
    var forecast_x := 344 + ceili(FACE.get_string_size(gold,HORIZONTAL_ALIGNMENT_LEFT,-1,21).x)
    var forecast := Copy.t(Copy.HUD_FORECAST_NET) % f.net
    _label(forecast_x,39,forecast,17,RED if f.balance < 0 or f.net < 0 else MINT)
    Resources.draw(self,"population",650,19)
    var rec_cnt := 0
    for u in host.state.get("units", []):
        var ru: Variant = u.get("recover_until", null)
        if ru is Vector2i and (int(host.state.year) < ru.x or (int(host.state.year) == ru.x and int(host.state.month) < ru.y)):
            rec_cnt += 1
    var temp_l := int(f.get("temp_labor", 0))
    var labor_suffix := Copy.t(Copy.HUD_LABOR_WITH_TEMP) % [host.state.labor, temp_l] if temp_l > 0 else "%d" % host.state.labor
    var pop_text := Copy.t(Copy.HUD_MONSTER_LABOR) % [host.state.units.size(), labor_suffix] if rec_cnt == 0 else Copy.t(Copy.HUD_MONSTER_LABOR_RECOVERY) % [host.state.units.size(), rec_cnt, labor_suffix]
    _label(684,39,pop_text,16 if (rec_cnt > 0 and temp_l > 0) else (17 if (rec_cnt > 0 or temp_l > 0) else 19),MINT, 240)
    Resources.draw(self,"labor",934,19)
    _label(966,39,Copy.t(Copy.HUD_BUILD_LABOR) % f.available,19)
    _label(1148,39,Copy.t(Copy.HUD_DATE) % [host.state.year,host.state.month],20)
    var relic_n: int = host.state.get("relics", []).size()
    _button("relics", 1316, 12, 108, 38, Copy.t(Copy.HUD_RELIC_COUNT) % relic_n, relic_n > 0, false, 16)


func _benefit(b: Dictionary) -> String:
    if int(b.get("labor", 0)) > 0:
        return Copy.t(Copy.HUD_MINE_YIELD_HINT) % int(b.get("yield_per_work", 3))
    if int(b.get("income", 0)) > 0:
        return Copy.t(Copy.HUD_CORE_INCOME) % int(b.income)
    return Copy.t(Copy.HUD_CORE_NO_DEMOLISH)


func _shape_icon(id: String, x: int, y: int, step: int, tint: Color) -> void:
    if not host.rules.shapes.has(id):
        return
    var extent := Vector2i.ZERO
    for c in host.rules.shapes[id]:
        extent = extent.max(Vector2i(c[0],c[1]))
    var start := Vector2i(x,y) - (extent + Vector2i.ONE) * step / 2
    for c in host.rules.shapes[id]:
        var p := start + Vector2i(c[0],c[1]) * step
        _box(p.x,p.y,step-1,step-1,tint)


func _shape_panel() -> Rect2i:
    if host.tool == "BLUEPRINT":
        return Rect2i(400, 676, 360, 72)
    return Rect2i(218, 676, 300, 72)


func _tools() -> void:
    _icon_button("dig",DIG_BUTTON,"dig",Copy.t(Copy.DIG),"Q",host.tool=="dig")
    _icon_button("palette",BUILD_BUTTON,"build",Copy.t(Copy.BUILD),"B",host.palette)
    if host.palette:
        # Card 0: MINE
        var mine_def: Dictionary = host.rules.buildings["MINE"]
        var mx := 218
        _button("tool:MINE",mx,756,178,67,"",host.tool=="MINE")
        draw_texture_rect(host.icons["MINE"],Rect2(mx+8,767,44,44),false)
        _label(mx+58,782,mine_def.name,17)
        _keycap("1",mx+170,801)
        _label(mx+58,808,Copy.t(Copy.HUD_MINE_COST) % int(mine_def.work) if not host.debug_building else Copy.t(Copy.FREE),15,GOLD)

        # Cards 1..4: available owned blueprints
        var bps := available_blueprints()
        var total_pages := maxi(1, ceili(float(bps.size()) / BP_PER_PAGE))
        host.bp_page = clampi(host.bp_page, 0, total_pages - 1)
        var start_idx: int = host.bp_page * BP_PER_PAGE
        for slot in BP_PER_PAGE:
            var idx := start_idx + slot
            var x := 218 + (slot + 1) * 184
            if idx >= bps.size():
                _box(x,756,178,67,Color("#101522b0"),Color("#2c3448"))
                if slot == 0 and bps.is_empty():
                    _label(x,796,Copy.t(Copy.HUD_NO_BLUEPRINTS),14,SUB,178,HORIZONTAL_ALIGNMENT_CENTER)
                continue
            var bp: Dictionary = bps[idx]
            var active: bool = host.tool == "BLUEPRINT" and host.active_blueprint_uid == int(bp.uid)
            _button("tool_bp:%d" % int(bp.uid),x,756,178,67,"",active)
            draw_texture_rect(host.icons.get("BLUEPRINT", host.icons.DEN),Rect2(x+6,767,40,40),false)
            _label(x+50,781,str(bp.name),15,GOLD if active else PAPER,122)
            _keycap(str(slot+2),x+170,803)
            var affordable: bool = int(bp.cost) <= int(host.state.gold)
            _label(x+50,806,Copy.t(Copy.HUD_COST_SHAPE) % [int(bp.cost), shape_dims_text(str(bp.shape))],
                14,GOLD if affordable else RED)
        if total_pages > 1:
            _button("bp_prev",968,722,76,28,Copy.t(Copy.PREV_PAGE),false,false,13)
            _button("bp_next",1050,722,76,28,Copy.t(Copy.NEXT_PAGE),false,false,13)

    if host.tool == "MINE":
        var panel := _shape_panel()
        var x := panel.position.x
        _box(x,676,panel.size.x,panel.size.y,PANEL,EDGE)
        _label(x+10,697,Copy.t(Copy.HUD_MINE_SHAPES_LOCKED),14,SUB)
        var options: Array = host.state.get("mine_shapes", [])
        if options.size() > 1:
            _right(x+panel.size.x-10,697,Copy.t(Copy.HUD_TAB_SWITCH),14,SUB)
        for i in options.size():
            var option: String = options[i]
            var bx := x+10+i*44
            _button("shape:"+option,bx,702,40,37,"",host.shape==option)
            _shape_icon(option,bx+20,720,7,GOLD if option==host.shape else SUB)
        _icon_button("rotate",Rect2i(x+150,702,64,37),"rotate","","R")
        _icon_button("flip",Rect2i(x+220,702,68,37),"flip","","F",host.mirror)
    elif host.tool == "BLUEPRINT":
        var bp: Dictionary = host.active_blueprint()
        if not bp.is_empty():
            var panel := _shape_panel()
            var x := panel.position.x
            _box(x,676,panel.size.x,panel.size.y,PANEL,EDGE)
            _label(x+12,698,Copy.t(Copy.HUD_BLUEPRINT_CARD) % [
                str(bp.name), shape_dims_text(str(bp.shape)), int(bp.cost), int(bp.work)
            ],15,GOLD)
            _label(x+12,728,Copy.t(Copy.HUD_GRANTS_PREFIX) + grants_text(bp.grants),14,MINT,256)
            _icon_button("rotate",Rect2i(x+panel.size.x-78,702,66,37),"rotate","","R")

    if not host.chosen.is_empty():
        var rect := _chosen_panel()
        _box(rect.position.x, rect.position.y, rect.size.x, rect.size.y, PANEL, EDGE)
        var bx := rect.position.x + 12
        var by := rect.position.y
        if host.chosen.type == "MINE":
            var rem := Mining.covered_remaining(host.state.get("ore", {}), host.chosen.cells)
            var rep: Dictionary = host.state.forecast.get("mine_reports", {}).get(host.chosen.id, {})
            var base_max := int(host.rules.buildings.MINE.get("labor", 3))
            var eff_max := int(rep.get("max_labor", Mining.effective_max_labor(host.state, host.rules, host.chosen.cells)))
            var eff_target := mini(int(host.chosen.get("labor_target", 0)), eff_max)
            var actual := int(rep.get("actual", 0))
            var out_gold := int(rep.get("income", 0))
            _label(bx, by+28, Copy.t(Copy.MINE), 20, GOLD)
            var rem_text := Copy.t(Copy.DEPLETED) if rem <= 0 else (Copy.t(Copy.HUD_MINE_LEFT_CAP) % [rem, eff_max] if eff_max < base_max else Copy.t(Copy.HUD_MINE_LEFT) % rem)
            _right(rect.position.x + rect.size.x - 12, by+28, rem_text, 14 if eff_max < base_max and rem > 0 else 16, MINT if rem > 0 else RED)
            var sub_text := Copy.t(Copy.HUD_MINE_DEPLETED_DETAIL) if rem <= 0 else Copy.t(Copy.HUD_MINE_MONTH_YIELD) % [out_gold, actual, eff_target]
            _label(bx, by+56, sub_text, 14, SUB)
            _label(bx, by+84, Copy.t(Copy.HUD_ASSIGN_LABOR), 15, PAPER)
            for lvl in base_max + 1:
                if lvl <= eff_max:
                    _button("set_labor:%d:%d" % [host.chosen.id, lvl], bx + 78 + lvl * 46, by + 64, 40, 34, str(lvl), eff_target == lvl, false, 16)
                else:
                    _disabled_button(bx + 78 + lvl * 46, by + 64, 40, 34, str(lvl), 16)
            _button("remove", bx, by+124, rect.size.x - 24, 34, Copy.t(Copy.HUD_DEMOLISH_MINE))
        elif host.chosen.type == "BLUEPRINT":
            _label(bx, by+28, item_title(host.chosen), 19, GOLD, rect.size.x - 24)
            var bp_def: Dictionary = host.rules.get("blueprints", {}).get(str(host.chosen.get("bp_id", "")), {})
            var gtext := grants_text(bp_def.get("grants", []))
            _label(bx, by+56, Copy.t(Copy.HUD_GARRISON_PREFIX) + gtext, 14, MINT, rect.size.x - 24)
            _label(bx, by+78, Copy.t(Copy.HUD_DEMOLISH_LOSES_MONSTERS), 13, RED)
            _button("remove", bx, by+88, rect.size.x - 24, 34, Copy.t(Copy.HUD_DEMOLISH_BUILDING))
        else:
            _label(bx, by+29, title_of(host.chosen.type), 20, GOLD)
            Resources.draw_inline(self, FACE, Vector2(bx, by+62), _benefit(host.rules.buildings[host.chosen.type]), 15, SUB)


func _labor() -> void:
    var f: Dictionary = host.state.forecast
    Resources.draw(self,"labor",1142,133)
    _label(1172,153,Copy.t(Copy.HUD_LABOR_PANEL),17,PAPER)
    _right(1398,153,Copy.t(Copy.HUD_BUILD_LABOR_SHORT) % f.available,16,SUB)
    _box(1142,166,256,10,EDGE)
    var total_labor := maxi(1, int(host.state.labor))
    var unit: float = 256.0 / total_labor
    var used := int(unit * f.production)
    _box(1142,166,used,10,GOLD)
    _box(1142+used,166,int(unit * f.spent),10,MINT)
    _label(1142,197,Copy.t(Copy.HUD_MINE_GOLD) % f.production,16,GOLD)
    _label(1234,197,Copy.t(Copy.HUD_BUILD_WORK) % f.spent,16,MINT)
    _right(1398,197,Copy.t(Copy.HUD_IDLE_LABOR) % (f.available - f.spent),16,SUB)
    _box(1125,216,290,2,EDGE)


func _queue() -> void:
    var orders: Array = host.state.orders
    var f: Dictionary = host.state.forecast
    _label(1142,249,Copy.t(Copy.HUD_QUEUE_COUNT) % orders.size(),20)
    _right(1398,248,Copy.t(Copy.HUD_ETA_MONTHS) % f.completed.size(),15,MINT)
    if orders.is_empty():
        _label(1124,359,Copy.t(Copy.HUD_NO_ORDERS),19,SUB,292,HORIZONTAL_ALIGNMENT_CENTER)
        _label(1124,396,Copy.t(Copy.HUD_PICK_DIG_OR_BUILD),16,SUB,292,HORIZONTAL_ALIGNMENT_CENTER)
        return
    for row in PAGE:
        var i: int = int(host.page)*PAGE+row
        if i>=orders.size(): break
        var o: Dictionary = orders[i]
        var y := 264+row*68
        var suffix := ":%d" % o.id
        var key := "locate"+suffix
        var is_ruin := str(o.get("type", "")) == "RUIN"
        var locate_w := 92 if is_ruin else 137
        host.areas[key] = Rect2(1132,y,locate_w,58)
        if host.over == key or host.selected_order == o.id:
            _box(1132,y,locate_w,58,CARD)
            _box(1132,y,3,58,GOLD)
        var desc := item_title(o)
        if o.type=="DIG":
            desc += " (%d, %d)" % [o.cells[0].x,o.cells[0].y]
        _label(1142,y+22,"%d. %s" % [i+1,desc],15,PAPER,locate_w - 12)
        var amount:int = f.assigned.get(o.id, 0)
        if is_ruin and bool(o.get("paused", false)):
            _label(1142,y+47,Copy.t(Copy.HUD_QUEUE_PAUSED) % [o.progress,o.work],13,GOLD)
        elif o.id in f.waiting_for_access:
            _label(1142,y+47,Copy.t(Copy.HUD_QUEUE_WAITING_PATH) % [o.progress,o.work],14,RED)
        elif is_ruin:
            _label(1142,y+47,"%d/%d +%d" % [o.progress,o.work,amount],13,MINT if amount else SUB)
        else:
            _label(1142,y+47,Copy.t(Copy.HUD_QUEUE_PROGRESS_PAID) % [o.progress,o.work,amount,o.cost],13,MINT if amount else SUB)
        if is_ruin:
            var paused := bool(o.get("paused", false))
            _button("ruin_pause"+suffix,1226,y+13,42,30,Copy.t(Copy.CONTINUE_ACTION) if paused else Copy.t(Copy.PAUSE),paused,false,13)
        if i>0:
            _button("top"+suffix,1272,y+9,45,37,Copy.t(Copy.PRIORITIZE),false,false,15)
            _button("up"+suffix,1321,y+9,23,37,"↑")
        if i<orders.size()-1: _button("down"+suffix,1348,y+9,23,37,"↓")
        _button("cancel"+suffix,1375,y+9,23,37,"×",false,false,21)
        _box(1142,y+60,256,1,EDGE)
    if host.page>0: _button("prev",1142,549,72,34,Copy.t(Copy.PREV_PAGE),false,false,15)
    if orders.size()>(host.page+1)*PAGE: _button("next",1326,549,72,34,Copy.t(Copy.NEXT_PAGE),false,false,15)
    _label(1124,572,"%d / %d" % [host.page+1,ceili(orders.size()/float(PAGE))],16,SUB,292,HORIZONTAL_ALIGNMENT_CENTER)


func _footer() -> void:
    _icon_button("drawer:orders",Rect2i(18,790,176,43),"orders",Copy.t(Copy.HUD_WORKS_COUNT) % host.state.orders.size(),
        "" if host.palette else "Tab",host.drawer)
    _icon_button("army",Rect2i(18,841,176,43),"army",Copy.t(Copy.RECRUIT_TITLE),"G")
    if not host.state.hero_lineup.is_empty():
        _button("intel",18,739,176,43,Copy.t(Copy.HUD_HERO_INTEL),true)
    if not host.drawer:
        _button("center:map",1170,752,254,40,Copy.t(Copy.HUD_CAMERA_HINT),false,false,15)
    var remaining: int = int(host.rules.globals.MONTHS_YEAR) - int(host.state.month) + 1
    if host.state.month >= host.rules.globals.WARNING_MONTH:
        _box(1152,798,272,26,PANEL)
        _label(1152,817,Copy.t(Copy.HUD_MONTHS_TO_INVASION) % remaining,16,GOLD,272,HORIZONTAL_ALIGNMENT_CENTER)
    _icon_button("end",Rect2i(1152,832,272,52),"next",Copy.t(Copy.HUD_END_MONTH) if remaining == 1 else Copy.t(Copy.NEXT_MONTH),Copy.t(Copy.KEY_SPACE),false,true)
    _feedback()


func _feedback() -> void:
    if host.preview_error != "" or (host.is_placing_building() and host.cursor != host.INVALID):
        var text: String = host.preview_error
        if text == "":
            if host.tool == "BLUEPRINT":
                var bp: Dictionary = host.active_blueprint()
                text = Copy.t(Copy.HUD_NAME_GOLD) % [str(bp.get("name", Copy.t(Copy.BLUEPRINT_LABEL))), int(bp.get("cost", 0))]
            elif host.tool == "MINE" and host.preview_meta.get("ok", false):
                var ore_cells: Array = host.preview_meta.get("ore_cells", [])
                var extractable := int(host.preview_meta.get("extractable", 0))
                text = Copy.t(Copy.HUD_MINE_COVERAGE) % [ore_cells.size(), extractable]
            else:
                var price: int = host.rules.buildings[host.tool].cost
                text = title_of(host.tool) + (Copy.t(Copy.HUD_FREE_SUFFIX) if host.debug_building else Copy.t(Copy.HUD_GOLD_SUFFIX) % price)
        var pointer: Vector2 = get_local_mouse_position()
        var width := mini(550,ceili(Resources.measure(FACE, text, 16))+20)
        var x := clampi(int(pointer.x)+16, 12, (1110 if host.drawer else 1428)-width)
        var y := clampi(int(pointer.y)-42, 68, 640)
        _box(x,y,width,32,PANEL,EDGE)
        _label(x+10,y+22,text,16,RED if host.preview_error != "" else GOLD,width-20)
    elif host.tool == "dig" and host.cursor != host.INVALID and not host.state.dug.has(host.cursor):
        var work: int = host.state.terrain[host.cursor]
        var pointer: Vector2 = get_local_mouse_position()
        var x := clampi(int(pointer.x)+16,12,960 if host.drawer else 1280)
        var y := clampi(int(pointer.y)-42,68,640)
        _box(x,y,196,32,PANEL,EDGE)
        _label(x+10,y+22,Copy.t(Copy.HUD_DIG_COST) % work if work else Copy.t(Copy.HUD_OBSIDIAN_SHORT),16,SUB)
    elif host.notice != "":
        _box(240,72,960 if not host.drawer else 868,36,PANEL,EDGE)
        _label(254,96,host.notice,16,RED if host.warning else PAPER,840)


func _dialog() -> void:
    host.areas.clear()
    _box(0,0,1440,900,Color("#070a13d9"))
    if host.modal == "pick_gift":
        _pick_gift_dialog()
        return
    if host.modal == "pick_blueprints":
        _pick_blueprints_dialog()
        return
    if host.modal == "shop":
        _shop_dialog()
        return
    if host.modal == "ruin":
        _ruin_dialog()
        return
    if host.modal == "relics":
        _relics_dialog()
        return
    if host.modal == "reminder":
        var is_final_month: bool = int(host.state.month) >= int(host.rules.globals.MONTHS_YEAR)
        _box(382,272,676,320,PANEL,EDGE)
        if is_final_month:
            _label(420,330,Copy.t(Copy.HUD_LAST_MANAGE_MONTH) % int(host.state.year),26,GOLD)
            _label(420,384,Copy.t(Copy.HUD_LAST_MONTH_WARNING),21,RED)
            if host.idle_work > 0:
                Resources.draw_inline(self,FACE,Vector2(420,428),
                    Copy.t(Copy.HUD_UNUSED_LABOR_EXTRA) % host.idle_work,18,MINT)
            else:
                _label(420,428,Copy.t(Copy.HUD_LAST_MONTH_CONFIRM),17,SUB)
            _label(420,466,Copy.t(Copy.HUD_RETURN_TO_SHOP),16,SUB)
            _button("close",420,500,264,54,Copy.t(Copy.HUD_BACK_ESC))
            _button("continue_month",712,500,308,54,Copy.t(Copy.HUD_END_AND_FIGHT),false,true)
        else:
            _label(420,330,Copy.t(Copy.HUD_BEFORE_END_MONTH),26,GOLD)
            if host.idle_work > 0:
                Resources.draw_inline(self,FACE,Vector2(420,392),
                    Copy.t(Copy.HUD_UNUSED_LABOR) % host.idle_work,20,MINT)
            _label(420,452,Copy.t(Copy.HUD_LABOR_NO_CARRY),17,SUB)
            _button("close",420,500,164,54,Copy.t(Copy.HUD_BACK_ESC))
            _button("silence",598,500,202,54,Copy.t(Copy.HUD_END_DONT_REMIND))
            _button("continue_month",814,500,206,54,Copy.t(Copy.HUD_END_ANYWAY),false,true)
        return
    if host.modal == "gold_details":
        _gold_details()
        return
    _box(484,325,472,250,PANEL,EDGE)
    var reset: bool = host.modal=="reset"
    _label(520,388,Copy.t(Copy.HUD_RESTART_CONFIRM) if reset else Copy.t(Copy.HUD_DEMOLISH_CONFIRM) % item_title(host.chosen),24,GOLD)
    var body := Copy.t(Copy.HUD_RESTART_HINT)
    if not reset:
        if str(host.chosen.get("type", "")) == "BLUEPRINT":
            var bp_def: Dictionary = host.rules.get("blueprints", {}).get(str(host.chosen.get("bp_id", "")), {})
            body = Copy.t(Copy.HUD_DEMOLISH_BARRACKS_HINT) % grants_text(bp_def.get("grants", []))
        else:
            body = Copy.t(Copy.HUD_DEMOLISH_MINE_HINT)
    _label(520,432,body,16,RED if not reset and str(host.chosen.get("type", "")) == "BLUEPRINT" else PAPER,400)
    _button("close",520,483,186,52,Copy.t(Copy.CANCEL))
    _button("yes" if reset else "confirm",734,483,186,52,Copy.t(Copy.CONFIRM),false,true)


func _pick_gift_dialog() -> void:
    _box(124, 118, 1192, 664, PANEL, EDGE)
    _label(160, 176, Copy.t(Copy.HUD_GIFT_TITLE), 30, GOLD)
    _label(160, 210, Copy.t(Copy.HUD_GIFT_HINT), 17, SUB)
    var offers: Array = host.state.get("gift_offers", [])
    var card_w := 356
    var card_h := 412
    var card_y := 240
    for i in offers.size():
        var gid := str(offers[i])
        var gdef: Dictionary = host.rules.relics.get(gid, {})
        var selected: bool = host.gift_pick == gid
        var x := 160 + i * 382
        var key := "gift_select:" + gid
        host.areas[key] = Rect2(x, card_y, card_w, card_h)
        var hover: bool = host.over == key
        var fill: Color = Color("#243347") if selected else (CARD.lightened(0.08) if hover else CARD)
        var edge: Color = GOLD if selected else (PAPER if hover else EDGE)
        _box(x, card_y, card_w, card_h, fill, edge)
        _box(x + 18, card_y + 18, 118, 28, Color("#453928"), GOLD)
        _label(x + 18, card_y + 38, Copy.t(Copy.HUD_GIFT_INDEX), 14, GOLD, 118, HORIZONTAL_ALIGNMENT_CENTER)
        if selected:
            _box(x + card_w - 76, card_y + 18, 58, 28, GOLD)
            _label(x + card_w - 76, card_y + 38, Copy.t(Copy.SELECTED), 15, INK, 58, HORIZONTAL_ALIGNMENT_CENTER)
        RelicIcons.draw_framed(self, gid, x + 18, card_y + 54, 72, 4, GOLD if selected else RelicIcons.pool_edge("GIFT"))
        _label(x + 110, card_y + 102, str(gdef.get("name", gid)), 24, GOLD if selected else PAPER, card_w - 128)
        _box(x + 18, card_y + 146, card_w - 36, 1, EDGE)
        _wrapped(x + 18, card_y + 178, str(gdef.get("desc", "")), card_w - 36, 18, PAPER)
        var tip := ""
        match gid:
            "GIFT_LOAN": tip = Copy.t(Copy.GIFT_TIP_LOAN)
            "GIFT_TEMP_LABOR": tip = Copy.t(Copy.GIFT_TIP_TEMP_LABOR)
            "GIFT_EXTRA_BP": tip = Copy.t(Copy.GIFT_TIP_EXTRA_BP)
            "GIFT_COMPASS": tip = Copy.t(Copy.GIFT_TIP_COMPASS)
            "GIFT_PICKAXE": tip = Copy.t(Copy.GIFT_TIP_PICKAXE)
            "GIFT_VOUCHER": tip = Copy.t(Copy.GIFT_TIP_VOUCHER)
            "GIFT_SANATORIUM": tip = Copy.t(Copy.GIFT_TIP_SANATORIUM)
        if not tip.is_empty():
            _wrapped(x + 18, card_y + card_h - 92, tip, card_w - 36, 14, SUB)
    var ready: bool = not host.gift_pick.is_empty() and offers.has(host.gift_pick)
    var picked_name := str(host.rules.relics.get(host.gift_pick, {}).get("name", "")) if ready else ""
    _label(160, 728, (Copy.t(Copy.HUD_GIFT_CHOSEN) % picked_name) if ready else Copy.t(Copy.HUD_GIFT_CLICK_HINT), 20, GOLD if ready else SUB)
    _button("gift_confirm", 1004, 692, 276, 62, Copy.t(Copy.HUD_CONFIRM_GIFT) if ready else Copy.t(Copy.HUD_PICK_GIFT_FIRST), ready, ready, 20)


func _pick_blueprints_dialog() -> void:
    _box(84, 78, 1272, 744, PANEL, EDGE)
    _label(120, 134, Copy.t(Copy.HUD_BLUEPRINT_TITLE) % int(host.state.year), 30, GOLD)
    var loan_paid := int(host.state.get("last_loan_repaid", 0))
    if loan_paid > 0 and int(host.state.year) >= 2:
        _right(1316, 134, Copy.t(Copy.HUD_LOAN_PAID) % [loan_paid, int(host.state.gold)], 17, RED if int(host.state.gold) < 0 else GOLD)
    _label(120, 168, Copy.t(Copy.HUD_BLUEPRINT_HINT), 17, SUB)
    var offers: Array = host.state.get("annual_offers", [])
    for i in offers.size():
        var bp_id := str(offers[i])
        var def: Dictionary = host.rules.blueprints[bp_id]
        var selected: bool = host.blueprint_picks.has(bp_id)
        var x := 114 + i * 306
        var y := 196
        var w := 292
        var h := 492
        var key := "bp_toggle:" + bp_id
        host.areas[key] = Rect2(x, y, w, h)
        var hover: bool = host.over == key
        var fill: Color = Color("#243347") if selected else (CARD.lightened(0.08) if hover else CARD)
        var edge: Color = GOLD if selected else (PAPER if hover else EDGE)
        _box(x, y, w, h, fill, edge)
        if selected:
            _box(x + w - 70, y + 12, 58, 26, GOLD)
            _label(x + w - 70, y + 31, Copy.t(Copy.SELECTED), 15, INK, 58, HORIZONTAL_ALIGNMENT_CENTER)
        _label(x + 18, y + 40, str(def.name), 22, GOLD if selected else PAPER, w - 92)
        _label(x + 18, y + 72, Copy.t(Copy.HUD_COST_FOOTPRINT) % [int(def.cost), shape_dims_text(str(def.shape))], 16, GOLD)
        _label(x + 18, y + 98, Copy.t(Copy.HUD_BUILD_WORK_POINTS) % int(def.work), 15, SUB)
        _box(x + 16, y + 116, w - 32, 1, EDGE)
        _label(x + 18, y + 144, Copy.t(Copy.HUD_GRANTS_MONSTERS), 16, MINT)
        var gy := y + 160
        var total_pop := 0
        var total_labor := 0
        var total_units := 0
        for g in def.grants:
            var mtype := str(g.type)
            var cnt := int(g.count)
            var m: Dictionary = host.rules.monsters[mtype]
            total_units += cnt
            total_pop += int(m.population) * cnt
            total_labor += int(m.labor) * cnt
            if host.portraits.has(mtype):
                draw_texture_rect(host.portraits[mtype], Rect2(x + 18, gy, 44, 44), false)
            _label(x + 70, gy + 20, "%s × %d" % [m.name, cnt], 17, PAPER)
            _label(x + 70, gy + 42, Copy.t(Copy.HUD_UNIT_STATS_COMPACT) % [m.hp, m.attack, m.armor, m.population], 13, SUB)
            var ab := str(m.get("ability", ""))
            if ab != "":
                var ab_line := ""
                match ab:
                    "corrode": ab_line = Copy.t(Copy.HUD_SKILL_CORRODE) % int(m.get("effect", 0))
                    "lowest_armor": ab_line = Copy.t(Copy.HUD_SKILL_LOW_ARMOR) % int(m.get("target_count", 1))
                    "stun": ab_line = Copy.t(Copy.HUD_SKILL_STUN) % (int(m.get("effect", 0)) / 1000.0)
                _label(x + 70, gy + 61, ab_line, 13, MINT)
                gy += 74
            else:
                gy += 58
        _box(x + 16, y + h - 94, w - 32, 1, EDGE)
        _label(x + 18, y + h - 64, Copy.t(Copy.HUD_GRANT_TOTALS) % [total_units, total_pop], 15, PAPER)
        _label(x + 18, y + h - 36, Copy.t(Copy.HUD_GRANT_LABOR) % total_labor, 15, MINT)

    var picked_n: int = host.blueprint_picks.size()
    var ready := picked_n == 2
    _label(120, 756, Copy.t(Copy.HUD_BLUEPRINTS_CHOSEN) % picked_n, 20, GOLD if ready else SUB)
    _button("bp_confirm", 1044, 720, 276, 62, Copy.t(Copy.HUD_CONFIRM_BLUEPRINTS) % picked_n, ready, ready, 20)


func _income_sources() -> Array:
    var rows: Array = []
    var reports: Dictionary = host.state.forecast.get("mine_reports", {})
    var mine_total := 0
    var active_mines := 0
    for building in host.state.buildings:
        if building.type == "MINE":
            var g := int(reports.get(building.id, {}).get("income", 0))
            if g > 0:
                mine_total += g
                active_mines += 1
        elif host.rules.buildings.has(building.type):
            var def: Dictionary = host.rules.buildings[building.type]
            if int(def.get("income", 0)) > 0:
                rows.append([def.name, int(def.income)])
    if mine_total > 0:
        var pb := int(host.state.forecast.get("pickaxe_bonus", 0))
        var mine_label := Copy.t(Copy.HUD_MINE_INCOME_PICKAXE) % [active_mines, pb] if pb > 0 else Copy.t(Copy.HUD_MINE_INCOME) % active_mines
        rows.append([mine_label, mine_total])
    return rows


func _gold_details() -> void:
    var sources := _income_sources()
    var height := 280 + maxi(1, sources.size()) * 43
    var top := (900 - height) / 2
    var total_line := top + height - 26
    _box(320, top, 800, height, PANEL, EDGE)
    _label(352, top + 51, Copy.t(Copy.HUD_GOLD_DETAIL), 25, GOLD)
    _button("close", 996, top + 22, 89, 40, Copy.t(Copy.CLOSE))
    _label(352, top + 86, Copy.t(Copy.HUD_FORECAST_TITLE) % [host.state.year, host.state.month], 15, SUB)
    _box(352, top + 104, 736, 1, EDGE)
    _label(352, top + 143, Copy.t(Copy.HUD_FORECAST_INCOME), 21, MINT)
    var y := top + 174
    if sources.is_empty():
        _label(352, y + 36, Copy.t(Copy.HUD_FORECAST_NO_MINE), 17, SUB)
    for row in sources:
        y += 43
        _label(352, y, row[0], 19)
        _right(1088, y, Copy.t(Copy.HUD_GOLD_AMOUNT) % row[1], 19, MINT)
    _box(352, top + height - 65, 736, 1, EDGE)
    _label(352, total_line, Copy.t(Copy.HUD_NET_INCOME), 18, PAPER)
    _right(1088, total_line, Copy.t(Copy.HUD_SIGNED_GOLD) % host.state.forecast.net, 24, MINT if host.state.forecast.net >= 0 else RED)


func _shop_dialog() -> void:
    var site: Dictionary = host.active_site()
    if site.is_empty():
        return
    var payload: Dictionary = site.get("payload", {})
    var relics: Array = payload.get("relics", [])
    var bp_id := str(payload.get("blueprint_id", ""))
    var connected := bool(site.get("connected", false))
    var gold := int(host.state.get("gold", 0))
    var relic_cost := int(host.rules.globals.get("SHOP_RELIC_COST", 80))
    var bp_cost := int(host.rules.globals.get("SHOP_BLUEPRINT_COST", 40))
    var band_cn: String = str({"near": Copy.t(Copy.BAND_NEAR), "mid": Copy.t(Copy.BAND_MID), "far": Copy.t(Copy.BAND_FAR)}.get(str(site.get("band", "")), ""))

    _box(124, 96, 1192, 708, PANEL, EDGE)
    _label(160, 152, Copy.t(Copy.HUD_SHOP_TITLE) % band_cn, 30, GOLD)
    _button("close", 1184, 120, 96, 42, Copy.t(Copy.CLOSE))
    _label(160, 186, Copy.t(Copy.HUD_SHOP_HINT), 16, SUB)
    _right(1162, 152, Copy.t(Copy.HUD_CURRENT_GOLD) % gold, 21, RED if gold < 0 else GOLD)

    if not connected:
        _box(160, 204, 1120, 36, Color("#3a2024"), RED)
        _label(176, 228, Copy.t(Copy.HUD_SHOP_SCOUTED_ONLY), 16, RED)

    var card_y := 254 if not connected else 214
    var card_h := 450 if not connected else 490
    var card_w := 356

    # Cards 0..1: Shop relics (80 gold each)
    for i in mini(2, relics.size()):
        var rid := str(relics[i])
        var rdef: Dictionary = host.rules.relics.get(rid, {})
        var x := 160 + i * 382
        _box(x, card_y, card_w, card_h, CARD, EDGE)
        _box(x + 18, card_y + 18, 92, 26, Color("#453928"), GOLD)
        _label(x + 18, card_y + 36, Copy.t(Copy.SHOP_RELIC), 14, GOLD, 92, HORIZONTAL_ALIGNMENT_CENTER)
        _right(x + card_w - 18, card_y + 38, Copy.t(Copy.HUD_GOLD_AMOUNT) % relic_cost, 21, GOLD if gold >= relic_cost else RED)
        RelicIcons.draw_framed(self, rid, x + 18, card_y + 54, 72, 4, RelicIcons.pool_edge("SHOP"))
        _label(x + 110, card_y + 88, str(rdef.get("name", rid)), 23, GOLD, card_w - 128)
        _label(x + 110, card_y + 116, Copy.t(Copy.HUD_RELIC_ORDER_AUTO), 14, SUB, card_w - 128)
        _box(x + 18, card_y + 146, card_w - 36, 1, EDGE)
        _wrapped(x + 18, card_y + 178, str(rdef.get("desc", "")), card_w - 36, 17, PAPER)
        _wrapped(x + 18, card_y + card_h - 118, Copy.t(Copy.HUD_RELIC_PERMANENT), card_w - 36, 14, SUB)
        var owned: bool = host.state.get("relics", []).has(rid)
        if owned:
            _disabled_button(x + 18, card_y + card_h - 68, card_w - 36, 48, Copy.t(Copy.RELIC_ALREADY_OWNED))
        elif not connected:
            _disabled_button(x + 18, card_y + card_h - 68, card_w - 36, 48, Copy.t(Copy.HUD_SHOP_NEED_PATH))
        elif gold < relic_cost:
            _disabled_button(x + 18, card_y + card_h - 68, card_w - 36, 48, Copy.t(Copy.HUD_GOLD_SHORT) % relic_cost)
        else:
            _button("shop_buy:relic:" + rid, x + 18, card_y + card_h - 68, card_w - 36, 48,
                Copy.t(Copy.HUD_BUY_RELIC) % relic_cost, false, true, 18)

    # Card 2: Small blueprint (40 gold)
    var bx := 160 + 2 * 382
    var bp_def: Dictionary = host.rules.blueprints.get(bp_id, {})
    _box(bx, card_y, card_w, card_h, CARD, EDGE)
    _box(bx + 18, card_y + 18, 92, 26, Color("#1d3a36"), MINT)
    _label(bx + 18, card_y + 36, Copy.t(Copy.SMALL_BLUEPRINT), 14, MINT, 92, HORIZONTAL_ALIGNMENT_CENTER)
    _right(bx + card_w - 18, card_y + 38, Copy.t(Copy.HUD_GOLD_AMOUNT) % bp_cost, 21, GOLD if gold >= bp_cost else RED)
    RelicIcons.draw_framed(self, "SMALL_BLUEPRINT", bx + 18, card_y + 54, 72, 4, RelicIcons.pool_edge("SMALL_BLUEPRINT"))
    _label(bx + 110, card_y + 84, str(bp_def.get("name", bp_id)), 23, MINT, card_w - 128)
    _wrapped(bx + 110, card_y + 106, Copy.t(Copy.HUD_SMALL_BP_STATS) % [
        shape_dims_text(str(bp_def.get("shape", "RECT_1X2"))),
        int(bp_def.get("work", 4)),
        int(bp_def.get("cost", 0)),
    ], card_w - 128, 13, SUB, 2)
    _box(bx + 18, card_y + 146, card_w - 36, 1, EDGE)
    _label(bx + 18, card_y + 172, Copy.t(Copy.HUD_BUILD_GRANTS_MONSTERS), 16, MINT)
    var gy := card_y + 190
    var total_pop := 0
    var total_labor := 0
    for g in bp_def.get("grants", []):
        var mtype := str(g.type)
        var cnt := int(g.count)
        var m: Dictionary = host.rules.monsters.get(mtype, {})
        total_pop += int(m.get("population", 0)) * cnt
        total_labor += int(m.get("labor", 0)) * cnt
        if host.portraits.has(mtype):
            draw_texture_rect(host.portraits[mtype], Rect2(bx + 18, gy, 44, 44), false)
        _label(bx + 72, gy + 20, "%s × %d" % [str(m.get("name", mtype)), cnt], 17, PAPER)
        _label(bx + 72, gy + 42, Copy.t(Copy.HUD_UNIT_STATS_COMPACT) % [
            int(m.get("hp", 0)), int(m.get("attack", 0)), int(m.get("armor", 0)), int(m.get("population", 0))
        ], 13, SUB)
        gy += 58
    _wrapped(bx + 18, card_y + card_h - 144,
        Copy.t(Copy.HUD_BUY_BP_HINT) % [total_labor, total_pop],
        card_w - 36, 14, SUB)
    if not connected:
        _disabled_button(bx + 18, card_y + card_h - 68, card_w - 36, 48, Copy.t(Copy.HUD_SHOP_NEED_PATH))
    elif gold < bp_cost:
        _disabled_button(bx + 18, card_y + card_h - 68, card_w - 36, 48, Copy.t(Copy.HUD_GOLD_SHORT) % bp_cost)
    else:
        _button("shop_buy:blueprint:" + bp_id, bx + 18, card_y + card_h - 68, card_w - 36, 48,
            Copy.t(Copy.HUD_BUY_BLUEPRINT) % bp_cost, false, true, 18)

    _button("close", 580, 728, 280, 50, Copy.t(Copy.HUD_SHOP_SKIP))


func _ruin_eta_text(active_order: Dictionary, work: int, cap: int) -> String:
    var y := int(host.state.year)
    var m := int(host.state.month)
    var rem_work := work
    if not active_order.is_empty():
        rem_work = maxi(1, int(active_order.work) - int(active_order.progress))
        if bool(active_order.get("paused", false)):
            var min_m := ceili(float(rem_work) / float(maxi(1, cap)))
            return Copy.t(Copy.HUD_RUIN_PAUSED_ETA) % min_m
        var eta: int = host.state.eta.get(active_order.id, 0)
        if eta > 0:
            var fin := Events.add_months(y, m, eta - 1)
            return Copy.t(Copy.MAIN_ETA_LATER) % [fin.x, fin.y, eta]
    var fastest := ceili(float(rem_work) / float(maxi(1, cap)))
    var fin_fast := Events.add_months(y, m, fastest - 1)
    return Copy.t(Copy.HUD_RUIN_ETA) % [fastest, fin_fast.x, fin_fast.y]


func _ruin_dialog() -> void:
    var site: Dictionary = host.active_site()
    if site.is_empty():
        return
    var payload: Dictionary = site.get("payload", {})
    var relic_id := str(payload.get("relic_id", ""))
    var bp_id := str(payload.get("blueprint_id", ""))
    var rdef: Dictionary = host.rules.relics.get(relic_id, {})
    var bp_def: Dictionary = host.rules.blueprints.get(bp_id, {})
    var connected := bool(site.get("connected", false))
    var gold := int(host.state.get("gold", 0))
    var explore_cost := int(host.rules.globals.get("RUIN_EXPLORE_COST", 40))
    var ruin_work := int(host.rules.globals.get("RUIN_WORK", 10))
    var ruin_cap := int(host.rules.globals.get("RUIN_WORK_PER_MONTH", 3))
    var active_order := Events.find_ruin_order(host.state, str(site.id))
    var active_mode := str(active_order.get("mode", ""))
    var band_cn: String = str({"near": Copy.t(Copy.BAND_NEAR), "mid": Copy.t(Copy.BAND_MID), "far": Copy.t(Copy.BAND_FAR)}.get(str(site.get("band", "")), ""))

    _box(164, 92, 1112, 716, PANEL, EDGE)
    _label(200, 148, Copy.t(Copy.HUD_RUIN_TITLE) % [str(site.get("name", Copy.t(Copy.ANCIENT_RUIN))), band_cn], 30, GOLD)
    _button("close", 1144, 116, 96, 42, Copy.t(Copy.CLOSE))
    _right(1122, 148, Copy.t(Copy.HUD_CURRENT_GOLD) % gold, 21, RED if gold < 0 else GOLD)
    _label(200, 182, Copy.t(Copy.HUD_RUIN_HINT) % ruin_cap, 15, SUB)

    if not connected:
        _box(200, 198, 1040, 36, Color("#3a2024"), RED)
        _label(216, 222, Copy.t(Copy.HUD_RUIN_SCOUTED_ONLY), 16, RED)

    var card_y := 248 if not connected else 210
    var card_h := 460 if not connected else 498
    var card_w := 504

    # Left Card: Explore (40 gold, 10 work -> Relic)
    var lx := 200
    var exploring := active_mode == "explore"
    _box(lx, card_y, card_w, card_h, Color("#243347") if exploring else CARD, GOLD if exploring else EDGE)
    _box(lx + 20, card_y + 18, 96, 26, Color("#453928"), GOLD)
    _label(lx + 20, card_y + 36, Copy.t(Copy.HUD_RUIN_EXPLORE), 14, GOLD, 96, HORIZONTAL_ALIGNMENT_CENTER)
    _right(lx + card_w - 20, card_y + 38, Copy.t(Copy.HUD_GOLD_AND_WORK) % [explore_cost, ruin_work], 19,
        GOLD if (exploring or gold >= explore_cost) else RED)
    RelicIcons.draw_framed(self, relic_id, lx + 20, card_y + 54, 72, 4, GOLD if exploring else RelicIcons.pool_edge("RUIN"))
    _label(lx + 114, card_y + 84, Copy.t(Copy.HUD_REWARD_RELIC) % str(rdef.get("name", relic_id)), 22, GOLD, card_w - 134)
    _wrapped(lx + 114, card_y + 110, Copy.t(Copy.HUD_RUIN_RELIC_ORDER), card_w - 134, 14, SUB, 2)
    _box(lx + 20, card_y + 146, card_w - 40, 1, EDGE)
    _wrapped(lx + 20, card_y + 176, str(rdef.get("desc", "")), card_w - 40, 17, PAPER)
    var explore_eta := _ruin_eta_text(active_order if exploring else {}, ruin_work, ruin_cap)
    _label(lx + 20, card_y + card_h - 156, explore_eta, 15, MINT if exploring else SUB)

    if exploring:
        var prog := int(active_order.progress)
        var paused := bool(active_order.get("paused", false))
        var this_m := int(host.state.forecast.assigned.get(active_order.id, 0))
        _label(lx + 20, card_y + card_h - 124, Copy.t(Copy.HUD_RUIN_PROGRESS) % [
            prog, ruin_work, Copy.t(Copy.HUD_PAUSED_PAREN) if paused else (Copy.t(Copy.HUD_MONTH_GAIN) % this_m)
        ], 16, GOLD if paused else MINT)
        _button("ruin_pause:%d" % active_order.id, lx + 20, card_y + card_h - 108, 224, 42,
            Copy.t(Copy.HUD_RESUME_EXPLORE) if paused else Copy.t(Copy.HUD_PAUSE_EXPLORE), paused, false, 15)
        _button("ruin_cancel:%d" % active_order.id, lx + 256, card_y + card_h - 108, 228, 42,
            Copy.t(Copy.HUD_CANCEL_REFUND) % explore_cost, false, false, 15)
        _label(lx + 20, card_y + card_h - 46, Copy.t(Copy.HUD_CANCEL_EXPLORE_HINT) % explore_cost, 13, SUB)
    elif not active_order.is_empty():
        _disabled_button(lx + 20, card_y + card_h - 72, card_w - 40, 48, Copy.t(Copy.HUD_DISMANTLING_SWITCH))
    elif not connected:
        _disabled_button(lx + 20, card_y + card_h - 72, card_w - 40, 48, Copy.t(Copy.HUD_RUIN_NEED_PATH))
    elif gold < explore_cost:
        _disabled_button(lx + 20, card_y + card_h - 72, card_w - 40, 48, Copy.t(Copy.HUD_EXPLORE_GOLD_SHORT) % explore_cost)
    else:
        _button("ruin_start:explore", lx + 20, card_y + card_h - 72, card_w - 40, 48,
            Copy.t(Copy.HUD_START_EXPLORE) % [explore_cost, ruin_work], false, true, 18)

    # Right Card: Dismantle (0 gold, 10 work -> Small Blueprint)
    var rx := 200 + card_w + 32
    var dismantling := active_mode == "dismantle"
    _box(rx, card_y, card_w, card_h, Color("#1f393c") if dismantling else CARD, MINT if dismantling else EDGE)
    _box(rx + 20, card_y + 18, 96, 26, Color("#1d3a36"), MINT)
    _label(rx + 20, card_y + 36, Copy.t(Copy.HUD_RUIN_DISMANTLE), 14, MINT, 96, HORIZONTAL_ALIGNMENT_CENTER)
    _right(rx + card_w - 20, card_y + 38, Copy.t(Copy.HUD_FREE_AND_WORK) % ruin_work, 19, MINT)
    RelicIcons.draw_framed(self, "SMALL_BLUEPRINT", rx + 20, card_y + 54, 72, 4, MINT if dismantling else RelicIcons.pool_edge("SMALL_BLUEPRINT"))
    _label(rx + 114, card_y + 84, Copy.t(Copy.HUD_REWARD_SMALL_BP) % str(bp_def.get("name", bp_id)), 22, MINT, card_w - 134)
    _wrapped(rx + 114, card_y + 108, Copy.t(Copy.HUD_DISMANTLE_BP_STATS) % [
        shape_dims_text(str(bp_def.get("shape", "RECT_1X2"))),
        int(bp_def.get("work", 4)),
        int(bp_def.get("cost", 0)),
    ], card_w - 134, 13, SUB, 2)
    _box(rx + 20, card_y + 146, card_w - 40, 1, EDGE)
    var gy := card_y + 164
    var total_pop := 0
    var total_labor := 0
    for g in bp_def.get("grants", []):
        var mtype := str(g.type)
        var cnt := int(g.count)
        var m: Dictionary = host.rules.monsters.get(mtype, {})
        total_pop += int(m.get("population", 0)) * cnt
        total_labor += int(m.get("labor", 0)) * cnt
        if host.portraits.has(mtype):
            draw_texture_rect(host.portraits[mtype], Rect2(rx + 20, gy, 44, 44), false)
        _label(rx + 74, gy + 20, "%s × %d" % [str(m.get("name", mtype)), cnt], 17, PAPER)
        _label(rx + 74, gy + 42, Copy.t(Copy.HUD_UNIT_STATS_LABOR) % [
            int(m.get("hp", 0)), int(m.get("attack", 0)), int(m.get("armor", 0)),
            int(m.get("population", 0)), int(m.get("labor", 0)) * cnt,
        ], 13, SUB)
        gy += 58
    _wrapped(rx + 20, gy + 8,
        Copy.t(Copy.HUD_DISMANTLE_HINT) % [total_labor, total_pop],
        card_w - 40, 14, SUB)
    var dismantle_eta := _ruin_eta_text(active_order if dismantling else {}, ruin_work, ruin_cap)
    _label(rx + 20, card_y + card_h - 156, dismantle_eta, 15, MINT if dismantling else SUB)

    if dismantling:
        var prog := int(active_order.progress)
        var paused := bool(active_order.get("paused", false))
        var this_m := int(host.state.forecast.assigned.get(active_order.id, 0))
        _label(rx + 20, card_y + card_h - 124, Copy.t(Copy.HUD_RUIN_PROGRESS) % [
            prog, ruin_work, Copy.t(Copy.HUD_PAUSED_PAREN) if paused else (Copy.t(Copy.HUD_MONTH_GAIN) % this_m)
        ], 16, GOLD if paused else MINT)
        _button("ruin_pause:%d" % active_order.id, rx + 20, card_y + card_h - 108, 224, 42,
            Copy.t(Copy.HUD_RESUME_DISMANTLE) if paused else Copy.t(Copy.HUD_PAUSE_DISMANTLE), paused, false, 15)
        _button("ruin_cancel:%d" % active_order.id, rx + 256, card_y + card_h - 108, 228, 42,
            Copy.t(Copy.HUD_CANCEL_DISMANTLE), false, false, 15)
        _label(rx + 20, card_y + card_h - 46, Copy.t(Copy.HUD_CANCEL_DISMANTLE_HINT), 13, SUB)
    elif not active_order.is_empty():
        _disabled_button(rx + 20, card_y + card_h - 72, card_w - 40, 48, Copy.t(Copy.HUD_EXPLORING_SWITCH))
    elif not connected:
        _disabled_button(rx + 20, card_y + card_h - 72, card_w - 40, 48, Copy.t(Copy.HUD_RUIN_NEED_PATH))
    else:
        _button("ruin_start:dismantle", rx + 20, card_y + card_h - 72, card_w - 40, 48,
            Copy.t(Copy.HUD_START_DISMANTLE) % ruin_work, false, true, 18)

    _button("close", 580, 728, 280, 50, Copy.t(Copy.HUD_CLOSE_ESC))


func _relics_dialog() -> void:
    var owned: Array = host.state.get("relics", [])
    RelicsPanel.draw_modal(
        self, owned, host.rules, host.areas, get_local_mouse_position(),
        host.relics_page, host.state, "", "", "close", "relics_page"
    )
