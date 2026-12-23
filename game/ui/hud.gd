extends Control
## Management HUD. Draws the dungeon screen and dialogs; the scene root owns input.

const FACE = preload("res://fonts/DungeonSC.ttf")
const Draw = preload("res://ui/draw.gd")
const Resources = preload("res://ui/resources.gd")
const PAGE := 4
const BUILD_KEYS := ["MINE","DEN","DEN_L","RECRUIT"]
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
    return "挖掘" if kind == "DIG" else host.rules.buildings[kind].name

func _box(x:int, y:int, w:int, h:int, fill:Color, edge:=Color.TRANSPARENT) -> void:
    Draw.box(self, x, y, w, h, fill, edge)

func _label(x:int, y:int, msg:String, fs:=18, tint:=PAPER, width:=-1, align:=HORIZONTAL_ALIGNMENT_LEFT) -> void:
    Draw.label(self, x, y, msg, fs, tint, width, align)

func _right(x:int, y:int, msg:String, fs:=18, tint:=PAPER) -> void:
    Draw.right(self, x, y, msg, fs, tint)

func _button(key:String, x:int, y:int, w:int, h:int, msg:String, active:=false, primary:=false, fs:=17) -> void:
    Draw.hud_button(self, host.areas, host.over, key, x, y, w, h, msg, active, primary, fs)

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
    if host.palette and Rect2(350,756,740,67).has_point(pos):
        return true
    if host.rules.buildings.has(host.tool) and _shape_panel().has_point(pos):
        return true
    if not host.drawer and Rect2(1170,752,254,40).has_point(pos):
        return true
    if host.notice != "" and Rect2(240,72,868 if host.drawer else 960,36).has_point(pos):
        return true
    return not host.chosen.is_empty() and Rect2(18,610,264,116).has_point(pos)


func _draw() -> void:
    if host == null or host.state.is_empty():
        return
    if host.modal in ["intel", "report"]:
        return
    host.areas.clear()
    if host.modal in ["prepare","army"]:
        _box(0,0,1440,900,INK)
        return
    _header()
    _tools()
    _footer()
    if host.drawer:
        _box(1124,78,292,530,PANEL,EDGE)
        _label(1142,113,"工程",22,GOLD)
        _button("drawer",1358,89,40,28,"×")
        _labor()
        _queue()
    if host.menu:
        _box(16,68,248,174,PANEL,EDGE)
        _label(32,98,"设置",20,GOLD)
        _label(32,127,"种子 %d" % host.state.seed,15,SUB)
        _button("cheats",32,142,216,34,"作弊面板",host.state.debug_used)
        _button("reset",32,186,216,34,"重新开局")
    if host.modal != "":
        _dialog()


func _header() -> void:
    _box(0,0,1440,62,PANEL,EDGE)
    _icon_button("menu",Rect2i(16,12,44,38),"settings","","",host.menu)
    draw_texture_rect(host.icons.CORE,Rect2(72,9,44,44),false)
    _label(124,40,"地城承包商",23,GOLD)
    for x in [276,642,888,1116]:
        _box(x,14,1,34,EDGE)
    var f: Dictionary = host.state.forecast
    host.areas["gold_details"] = Rect2(290,10,336,42)
    if host.over == "gold_details":
        _box(290,10,336,42,CARD,EDGE)
    Resources.draw(self,"gold",298,19)
    var gold := "金币  %d" % host.state.gold
    _label(330,39,gold,21,GOLD)
    var forecast_x := 344 + ceili(FACE.get_string_size(gold,HORIZONTAL_ALIGNMENT_LEFT,-1,21).x)
    var forecast := "预计 %+d" % f.net
    _label(forecast_x,39,forecast,17,RED if f.balance < 0 or f.net < 0 else MINT)
    Resources.draw(self,"population",660,19)
    var population := "%d / %d" % [host.state.population,host.state.capacity]
    if host.state.reserved:
        population = "%d + %d / %d" % [host.state.population,host.state.reserved,host.state.capacity]
    _label(694,39,"人口  " + population,20,MINT)
    Resources.draw(self,"labor",906,19)
    _label(938,39,"施工可用  %d" % f.available,19)
    _label(1140,39,"第 %d 年   %02d 月" % [host.state.year,host.state.month],22)


func _benefit(b: Dictionary) -> String:
    if b.labor:
        return "%d {work}产 %d {coin}" % [b.labor,b.labor*b.yield_per_work]
    if b.recruit:
        return "{recruit_speed} +%d 点/月" % b.recruit
    if b.income:
        return "月产 %d {coin} · {population_cap} +%d" % [b.income,b.capacity]
    return "{population_cap} +%d" % b.capacity

func _shape_icon(id: String, x: int, y: int, step: int, tint: Color) -> void:
    var extent := Vector2i.ZERO
    for c in host.rules.shapes[id]:
        extent = extent.max(Vector2i(c[0],c[1]))
    var start := Vector2i(x,y) - (extent + Vector2i.ONE) * step / 2
    for c in host.rules.shapes[id]:
        var p := start + Vector2i(c[0],c[1]) * step
        _box(p.x,p.y,step-1,step-1,tint)

func _shape_panel() -> Rect2i:
    var index := maxi(0, BUILD_KEYS.find(host.tool))
    var x := mini(350 + index * 186, 802)
    return Rect2i(x,676,288,72)


func _tools() -> void:
    _icon_button("dig",DIG_BUTTON,"dig","挖掘","Q",host.tool=="dig")
    _icon_button("palette",BUILD_BUTTON,"build","建造","B",host.palette)
    if host.palette:
        for i in BUILD_KEYS.size():
            var kind: String = BUILD_KEYS[i]
            var b: Dictionary = host.rules.buildings[kind]
            var x := 350 + i * 186
            _button("tool:"+kind,x,756,182,67,"",kind==host.tool)
            draw_texture_rect(host.icons[kind],Rect2(x+9,767,44,44),false)
            _label(x+60,782,b.name,17)
            _keycap(str(i+1),x+174,801)
            _label(x+60,808,"免费" if kind==host.tool and host.debug_building else "%d 金" % b.cost,
                16,GOLD if b.cost<=host.state.gold else RED)
    if host.rules.buildings.has(host.tool):
        var panel := _shape_panel()
        var x := panel.position.x
        _box(x,676,panel.size.x,panel.size.y,PANEL,EDGE)
        _label(x+10,697,"搬迁占地" if host.moving>=0 else "占地形状",14,SUB)
        var options: Array = [host.shape] if host.moving>=0 else host.state.shapes[host.tool]
        if options.size() > 1:
            _right(x+278,697,"[Tab] 切换形状",14,SUB)
        for i in options.size():
            var option: String = options[i]
            var bx := x+10+i*44
            _button("shape:"+option,bx,702,40,37,"",host.shape==option)
            _shape_icon(option,bx+20,720,7,GOLD if option==host.shape else SUB)
        _icon_button("rotate",Rect2i(x+144,702,62,37),"rotate","","R")
        _icon_button("flip",Rect2i(x+212,702,66,37),"flip","","F",host.mirror)
    if not host.chosen.is_empty():
        _box(18,610,264,116,PANEL,EDGE)
        _label(30,639,title_of(host.chosen.type),20,GOLD)
        Resources.draw_inline(self,FACE,Vector2(30,670),_benefit(host.rules.buildings[host.chosen.type]),15,SUB)
        if host.chosen.type != "CORE":
            _button("relocate",30,681,110,34,"搬迁  M")
            _button("remove",152,681,110,34,"拆除")


func _labor() -> void:
    var f: Dictionary = host.state.forecast
    Resources.draw(self,"labor",1142,133)
    _label(1172,153,"城主施工 +1" if f.lord else "劳动力分配",17,GOLD if f.lord else PAPER)
    _right(1398,153,"施工可用 %d" % f.available,16,SUB)
    _box(1142,166,256,10,EDGE)
    var unit: float = 256.0/maxi(1,int(host.state.labor)+int(f.lord))
    var used := int(unit*f.production)
    _box(1142,166,used,10,GOLD)
    _box(1142+used,166,int(unit*f.spent),10,MINT)
    _label(1142,197,"采金 %d" % f.production,16,GOLD)
    _label(1234,197,"施工 %d" % f.spent,16,MINT)
    _right(1398,197,"空闲 %d" % (f.available-f.spent),16,SUB)
    _box(1125,216,290,2,EDGE)

func _queue() -> void:
    var orders: Array = host.state.orders
    var f: Dictionary = host.state.forecast
    _label(1142,249,"工程队列  %d" % orders.size(),20)
    _right(1398,248,"预计完成 %d" % f.completed.size(),15,MINT)
    if orders.is_empty():
        _label(1124,359,"暂无工程",19,SUB,292,HORIZONTAL_ALIGNMENT_CENTER)
        _label(1124,396,"从底部选择挖掘或建造",16,SUB,292,HORIZONTAL_ALIGNMENT_CENTER)
        return
    for row in PAGE:
        var i: int = int(host.page)*PAGE+row
        if i>=orders.size(): break
        var o: Dictionary = orders[i]
        var y := 264+row*68
        var suffix := ":%d" % o.id
        var key := "locate"+suffix
        host.areas[key] = Rect2(1132,y,137,58)
        if host.over == key or host.selected_order == o.id:
            _box(1132,y,137,58,CARD)
            _box(1132,y,3,58,GOLD)
        var desc := title_of(o.type)
        if o.type=="DIG":
            desc += " (%d, %d)" % [o.cells[0].x,o.cells[0].y]
        _label(1142,y+22,"%d. %s" % [i+1,desc],15)
        var amount:int = f.assigned[o.id]
        if o.id in f.waiting_for_access:
            _label(1142,y+47,"%d/%d   等待通路" % [o.progress,o.work],14,RED)
        else:
            _label(1142,y+47,"%d/%d  +%d   已付%d金" % [o.progress,o.work,amount,o.cost],13,MINT if amount else SUB)
        if i>0:
            _button("top"+suffix,1272,y+9,45,37,"置顶",false,false,15)
            _button("up"+suffix,1321,y+9,23,37,"↑")
        if i<orders.size()-1: _button("down"+suffix,1348,y+9,23,37,"↓")
        _button("cancel"+suffix,1375,y+9,23,37,"×",false,false,21)
        _box(1142,y+60,256,1,EDGE)
    if host.page>0: _button("prev",1142,549,72,34,"上一页",false,false,15)
    if orders.size()>(host.page+1)*PAGE: _button("next",1326,549,72,34,"下一页",false,false,15)
    _label(1124,572,"%d / %d" % [host.page+1,ceili(orders.size()/float(PAGE))],16,SUB,292,HORIZONTAL_ALIGNMENT_CENTER)

func _footer() -> void:
    _icon_button("drawer:orders",Rect2i(18,790,176,43),"orders","工程 %d 项" % host.state.orders.size(),
        "" if host.palette else "Tab",host.drawer)
    _icon_button("army",Rect2i(18,841,176,43),"army","招募与军团","G")
    if not host.state.hero_lineup.is_empty():
        _button("intel",18,739,176,43,"勇者情报",true)
    if not host.drawer:
        _button("center:map",1170,752,254,40,"WASD / 方向键 · 回到核心",false,false,15)
    var remaining: int = int(host.rules.globals.MONTHS_YEAR) - int(host.state.month) + 1
    if host.state.month >= host.rules.globals.WARNING_MONTH:
        _box(1152,798,272,26,PANEL)
        _label(1152,817,"距离入侵还有 %d 个经营回合" % remaining,16,GOLD,272,HORIZONTAL_ALIGNMENT_CENTER)
    _icon_button("end",Rect2i(1152,832,272,52),"next","结束经营" if remaining == 1 else "下个月","空格",false,true)
    _feedback()


func _feedback() -> void:
    if host.preview_error != "" or (host.rules.buildings.has(host.tool) and host.cursor != host.INVALID):
        var text: String = host.preview_error
        if text == "":
            var price: int = host.rules.buildings[host.tool].cost
            text = title_of(host.tool)
            if host.moving < 0:
                text += " · 免费" if host.debug_building else " · %d 金" % price
        var pointer: Vector2 = get_local_mouse_position()
        var width := mini(550,ceili(FACE.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x)+20)
        var x := clampi(int(pointer.x)+16, 12, (1110 if host.drawer else 1428)-width)
        var y := clampi(int(pointer.y)-42, 68, 640)
        _box(x,y,width,32,PANEL,EDGE)
        _label(x+10,y+22,text,16,RED if host.preview_error != "" else GOLD,width-20)
    elif host.tool == "dig" and host.cursor != host.INVALID and not host.state.dug.has(host.cursor):
        var work: int = host.state.terrain[host.cursor]
        var pointer: Vector2 = get_local_mouse_position()
        var x := clampi(int(pointer.x)+16,12,960 if host.drawer else 1280)
        var y := clampi(int(pointer.y)-42,68,640)
        _box(x,y,146,32,PANEL,EDGE)
        _label(x+10,y+22,"挖掘 · %d 点" % work if work else "黑曜石不可挖",16,SUB)
    elif host.notice != "":
        _box(240,72,960 if not host.drawer else 868,36,PANEL,EDGE)
        _label(254,96,host.notice,16,RED if host.warning else PAPER,840)


func _dialog() -> void:
    host.areas.clear()
    _box(0,0,1440,900,Color("#070a13d9"))
    if host.modal == "reminder":
        _box(382,272,676,356,PANEL,EDGE)
        _label(420,330,"结束本月前",26,GOLD)
        var y := 386
        if host.idle_recruit > 0:
            Resources.draw_inline(self,FACE,Vector2(420,y),
                "本月还可投入 %d 点{recruit}。" % host.idle_recruit,20,VIOLET)
            y += 44
        if host.idle_work > 0:
            Resources.draw_inline(self,FACE,Vector2(420,y),
                "还有 %d 点{work}可用于挖掘或建造。" % host.idle_work,20,MINT)
        _label(420,483,"未用的劳动力和招募额度不会结转，已累积的进度会保留。",17,SUB)
        _button("close",420,531,164,54,"返回安排  Esc")
        _button("silence",598,531,202,54,"结束并本局不再提醒")
        _button("continue_month",814,531,206,54,"仍然结束  空格",false,true)
        return
    if host.modal == "gold_details":
        _gold_details()
        return
    _box(484,325,472,250,PANEL,EDGE)
    var reset: bool = host.modal=="reset"
    _label(520,388,"重新开局？" if reset else "拆除%s？" % title_of(host.chosen.type),24,GOLD)
    _label(520,438,"清空经营记录，并随机生成新地图和形状。" if reset else "释放所有占地，退还 %d 金。" % floori(host.chosen.cost*host.rules.globals.REFUND_PCT/100.0),18)
    _button("close",520,483,186,52,"取消")
    _button("yes" if reset else "confirm",734,483,186,52,"确认",false,true)



func _income_sources() -> Dictionary:
    var sources := {}
    var assigned: Dictionary = host.state.forecast.assigned
    for building in host.state.buildings:
        var definition: Dictionary = host.rules.buildings[building.type]
        var amount := int(definition.income) + int(assigned[building.id]) * int(definition.yield_per_work)
        if amount > 0:
            sources[building.type] = int(sources.get(building.type, 0)) + amount
    return sources


func _gold_details() -> void:
    var sources := _income_sources()
    var upkeep_rows: Array = []
    for kind in host.rules.monsters:
        var count: int = host.state.roster.get(kind, 0)
        if count > 0:
            var unit: Dictionary = host.rules.monsters[kind]
            var fee: int = unit.maintenance
            upkeep_rows.append([unit.name, count, fee, count * fee])
    var height := 245 + maxi(sources.size(),upkeep_rows.size()) * 43
    var top := (900 - height) / 2
    var total_line := top+height-26
    _box(235,top,970,height,PANEL,EDGE)
    _label(267,top+51,"本月金币详情",25,GOLD)
    _button("close",1084,top+22,89,40,"关闭")
    _label(267,top+86,"第 %d 年 %02d 月 · 预计结算" % [host.state.year,host.state.month],16,SUB)
    _box(267,top+104,906,1,EDGE)
    _box(656,top+119,1,height-143,EDGE)

    _label(267,top+143,"收入",21,MINT)
    _label(267,top+174,"建筑",16,SUB)
    _right(626,top+174,"小计",16,SUB)
    var y := top+174
    if sources.is_empty():
        _label(267,y+40,"本月无预计收入",18,SUB)
    for kind in sources:
        y += 43
        _label(267,y,title_of(kind),19)
        _right(626,y,"%d 金" % sources[kind],19,MINT)
    _box(267,top+height-65,359,1,EDGE)
    _label(267,total_line,"收入合计",18,PAPER)
    _right(626,total_line,"%d 金" % host.state.forecast.income,24,MINT)

    _label(686,top+143,"维护费",21,GOLD)
    _label(686,top+174,"怪物",16,SUB)
    _right(955,top+174,"数量",16,SUB)
    _right(1062,top+174,"每只",16,SUB)
    _right(1173,top+174,"小计",16,SUB)
    y = top+174
    if upkeep_rows.is_empty():
        _label(686,y+40,"当前没有需要维护的怪物",18,SUB)
    for row in upkeep_rows:
        y += 43
        _label(686,y,row[0],19)
        _right(955,y,"%d 只" % row[1],17)
        _right(1062,y,"%d 金" % row[2],17)
        _right(1173,y,"%d 金" % row[3],19,GOLD)
    _box(686,top+height-65,487,1,EDGE)
    _label(686,total_line,"维护费合计",18,PAPER)
    _right(1173,total_line,"%d 金" % host.state.forecast.upkeep,24,GOLD)
