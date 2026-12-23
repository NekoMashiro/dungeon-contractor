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

var host


func bind(owner) -> void:
    host = owner
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
    set_anchors_and_offsets_preset(PRESET_FULL_RECT)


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

func _draw() -> void:
    if host == null or host.state.is_empty():
        return
    if host.modal in ["intel", "report"]:
        return
    host.areas.clear()
    _box(0,0,1440,900,INK)
    if host.modal in ["prepare","army"]:
        return
    _header()
    _box(24,100,292,680,PANEL,EDGE)
    _box(1124,100,292,680,PANEL,EDGE)
    _box(334,138,772,644,INK,EDGE)
    _button("army",336,92,162,39,"招募与军团  A",true)
    _label(519,118,"松土 1 点",15,SUB)
    _label(608,118,"Ⅱ 硬岩 2 点",15,Color("#a6cbf4"))
    _label(710,118,"× 黑曜石不可挖",15,VIOLET)
    _box(844,109,6,6,MINT)
    _label(856,118,"核心通路",15,MINT)
    if not host.state.hero_lineup.is_empty():
        _button("intel",952,92,152,39,"勇者情报",true)
    else:
        _right(1104,120,"第 %d 月公布敌情" % host.rules.globals.WARNING_MONTH,16,SUB)
    _tools()
    _economy()
    _queue()
    _footer()
    if host.modal != "":
        _dialog()

func _header() -> void:
    _box(0,0,1440,80,PANEL)
    _box(0,78,1440,2,EDGE)
    draw_texture_rect(host.icons.CORE,Rect2(24,14,52,52),false)
    _label(86,51,"地城承包商",27,GOLD)
    var entries := [
        [264,"金币",str(host.state.gold),GOLD,"gold"],
        [412,"人口  ·  已用 + 预留 / 上限","%d + %d / %d" % [host.state.population,host.state.reserved,host.state.capacity],MINT,"population"],
        [650,"劳动力","%d 点 / 月" % host.state.labor,PAPER,"labor"],
        [806,"招募速度 · 排队 %d 只" % host.state.recruits.size(),"%d 点 / 月" % host.state.recruit,VIOLET,"recruit"],
        [1020,"经营日历","第 %d 年   %02d 月" % [host.state.year,host.state.month],PAPER,""]]
    for item in entries:
        _box(item[0]-18,18,1,44,EDGE)
        var text_x: int = item[0]
        if item[4] != "":
            Resources.draw(self,item[4],text_x,28)
            text_x += 32
        _label(text_x,29,item[1],15,SUB)
        _label(text_x,60,item[2],22,item[3])
    _cheats_button(1168,19)
    _button("reset",1304,19,112,42,"重新开局")

func _cheats_button(x: int, y: int) -> void:
    _button("cheats",x,y,122,42,"作弊已用  C" if host.state.debug_used else "作弊面板  C",host.state.debug_used,false,15)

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

func _tools() -> void:
    _label(42,137,"建造工坊",22)
    _button("tool:select",42,156,120,44,"选择  S",host.tool=="select")
    _button("tool:dig",178,156,120,44,"挖掘  D",host.tool=="dig")
    var y := 220
    for kind in BUILD_KEYS:
        var b: Dictionary = host.rules.buildings[kind]
        _button("tool:"+kind,42,y,256,76,"",kind==host.tool)
        draw_texture_rect(host.icons[kind],Rect2(50,y+16,44,44),false)
        _box(44,y+2,18,20,INK)
        _label(49,y+17,str(BUILD_KEYS.find(kind)+1),14,GOLD)
        _label(100,y+30,b.name,18)
        if kind == host.tool and host.debug_building:
            _right(286,y+30,"免费",16,MINT)
        else:
            _right(286,y+30,"%d 金" % b.cost,16,GOLD if b.cost<=host.state.gold else RED)
        if b.labor:
            _label(100,y+58,"%d 劳力产 %d 金" % [b.labor,b.labor*b.yield_per_work],14,SUB)
        else:
            Resources.draw_inline(self,FACE,Vector2(100,y+58),_benefit(b),14,SUB)
        var options: Array = host.state.shapes[kind]
        for i in options.size():
            var x := 273 - (options.size()-1-i)*31
            _shape_icon(options[i],x,y+53,6,GOLD if kind==host.tool and options[i]==host.shape else SUB)
        y += 86
    _box(42,571,256,1,EDGE)
    if not host.chosen.is_empty():
        _label(42,609,title_of(host.chosen.type),20,GOLD)
        Resources.draw_inline(self,FACE,Vector2(42,642),_benefit(host.rules.buildings[host.chosen.type]),17,SUB)
        if host.chosen.type != "CORE":
            _button("relocate",42,690,120,48,"搬迁  M")
            _button("remove",178,690,120,48,"拆除  B")
        else:
            _label(42,699,"核心位置固定",17,SUB)
    elif host.rules.buildings.has(host.tool):
        _label(42,607,"搬迁建筑" if host.moving>=0 else "选择占地",18,GOLD)
        _label(175,652,"%d 格" % host.rules.buildings[host.tool].area,16,SUB)
        if host.moving<0 and host.state.shapes[host.tool].size()>1:
            _right(298,607,"Tab 切换",16,SUB)
        var x := 42
        for s in host.state.shapes[host.tool]:
            if host.moving>=0 and s!=host.shape: continue
            _button("shape:"+s,x,625,46,46,"",host.shape==s)
            _shape_icon(s,x+23,648,8,GOLD if s==host.shape else SUB)
            x += 52
        _button("rotate",42,700,120,46,"旋转  R")
        _button("flip",178,700,120,46,"左右翻转 F",host.mirror)
    elif host.tool=="dig":
        _label(42,610,"挖掘岩层",18,GOLD)
        _label(42,649,"从核心通路旁开始，左键框选",16,SUB)
        _label(42,686,"挖通一格，通路向外延伸一格",16,SUB)
        _label(42,723,"硬岩挖到一半仍不能通行",16,SUB)
    else:
        _label(42,610,"操作提示",18,GOLD)
        var lines := ["建筑须紧邻核心通路","空地上下左右相通，建筑挡路","右键点击或划过工程可取消"]
        for i in lines.size():
            _label(42,649+i*37,lines[i],16,SUB)

func _economy() -> void:
    var f: Dictionary = host.state.forecast
    _label(1142,137,"月末预测",22)
    _button("history",1322,112,76,34,"账本",false,false,16)
    _label(1142,184,"本月净收入",17,SUB)
    _right(1398,186,"%+d 金" % f.net,26,MINT if f.net>=0 else RED)
    _label(1142,222,"收入  +%d" % f.income,16)
    _right(1398,222,"维护  -%d" % f.upkeep,16)
    _label(1142,254,"预计余额",16,SUB)
    _right(1398,254,"%d 金" % f.balance,17,GOLD)
    _box(1142,275,256,1,EDGE)
    Resources.draw(self,"labor",1142,286)
    _label(1172,306,"城主施工 +1" if f.lord else "劳动力分配",17,GOLD if f.lord else PAPER)
    _right(1398,306,"施工可用 %d" % f.available,16,SUB)
    _box(1142,324,256,10,EDGE)
    var unit: float = 256.0/maxi(1,int(host.state.labor)+int(f.lord))
    var used := int(unit*f.production)
    _box(1142,324,used,10,GOLD)
    _box(1142+used,324,int(unit*f.spent),10,MINT)
    _label(1142,363,"采金 %d" % f.production,16,GOLD)
    _label(1234,363,"施工 %d" % f.spent,16,MINT)
    _right(1398,363,"空闲 %d" % (f.available-f.spent),16,SUB)
    _box(1125,387,290,2,EDGE)

func _queue() -> void:
    var orders: Array = host.state.orders
    var f: Dictionary = host.state.forecast
    _label(1142,429,"工程队列  %d" % orders.size(),20)
    _right(1398,428,"预计完成 %d" % f.completed.size(),15,MINT)
    if orders.is_empty():
        _label(1124,559,"暂无工程",19,SUB,292,HORIZONTAL_ALIGNMENT_CENTER)
        _label(1124,596,"从左侧选择挖掘或建造",16,SUB,292,HORIZONTAL_ALIGNMENT_CENTER)
        return
    for row in PAGE:
        var i: int = int(host.page)*PAGE+row
        if i>=orders.size(): break
        var o: Dictionary = orders[i]
        var y := 447+row*68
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
    if host.page>0: _button("prev",1142,727,72,34,"上一页",false,false,15)
    if orders.size()>(host.page+1)*PAGE: _button("next",1326,727,72,34,"下一页",false,false,15)
    _label(1124,750,"%d / %d" % [host.page+1,ceili(orders.size()/float(PAGE))],16,SUB,292,HORIZONTAL_ALIGNMENT_CENTER)

func _footer() -> void:
    _box(24,800,1080,76,PANEL,EDGE)
    var hint := "点击空地放置    R 旋转    F 镜像    右键取消"
    if host.tool=="select": hint = "选择建筑查看详情，或从左侧选择工具。"
    if host.tool=="dig": hint = "单击或框选可沿已规划路线延伸。施工时必须先挖通前面的格子。"
    if host.debug_building: hint = "作弊放置   ·   点击地图立即完工   Tab 切换形状   R 旋转   F 镜像   右键取消"
    if host.notice!="": hint = host.notice
    if host.preview_error != "":
        hint = host.preview_error
    var tint: Color = RED if host.preview_error != "" or (host.warning and host.notice != "") else PAPER
    _label(46,831,hint,17,tint,1034)
    var note := "地图角标为预计完工回合数，··· 表示超过三回合或暂时停工。"
    if not host.state.forecast.waiting_for_access.is_empty():
        note = "等待通路的任务会自动让位。挖通缺口或移开挡路建筑后可继续。"
    elif host.state.year == 1 and host.state.month == 1:
        note = "金矿能增加收入，招募站能招募更多工人。"
    if host.state.forecast.lord_hint != "":
        note = host.state.forecast.lord_hint
    _label(46,860,note,16,GOLD if host.state.forecast.lord_hint != "" else SUB)
    _right(1080,860,"种子 %d" % host.state.seed,15,SUB)
    var remaining: int = int(host.rules.globals.MONTHS_YEAR) - int(host.state.month) + 1
    var warned: bool = host.state.month >= host.rules.globals.WARNING_MONTH
    if warned:
        var countdown: String = "入侵前最后 1 个经营回合" if remaining == 1 else "距离勇者入侵还有 %d 个经营回合" % remaining
        _label(1124,816,countdown,17,RED if remaining == 1 else GOLD,292,HORIZONTAL_ALIGNMENT_CENTER)
    _button("end",1124,828 if warned else 800,292,48 if warned else 76,"结束经营    空格" if remaining == 1 else "下个月    空格",false,true,21)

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
    if host.modal == "history":
        _box(410,152,620,596,PANEL,EDGE)
        _label(444,208,"金币账本   /   最近 10 笔",24,GOLD)
        _button("close",920,175,78,42,"返回")
        var kinds := {"build":"建造","cancel":"取消工程","demolish":"拆除退款","income":"月收入","upkeep":"维护费","recruit":"招募","cancel_recruit":"取消招募","debug_gold":"作弊金币"}
        var y := 262
        if host.state.ledger.is_empty(): _label(444,y,"本局暂无收支记录",18,SUB)
        for i in mini(10,host.state.ledger.size()):
            var e: Dictionary = host.state.ledger[-1-i]
            _label(444,y,"%d 年 %02d 月     %s" % [e.year,e.month,kinds[e.kind]],18)
            _right(825,y,"%+d" % e.amount,18,MINT if e.amount>=0 else RED)
            _right(990,y,"余额 %d" % e.balance,18,SUB)
            y += 46
        return
    _box(484,325,472,250,PANEL,EDGE)
    var reset: bool = host.modal=="reset"
    _label(520,388,"重新开局？" if reset else "拆除%s？" % title_of(host.chosen.type),24,GOLD)
    _label(520,438,"清空经营记录，并随机生成新地图和形状。" if reset else "释放所有占地，退还 %d 金。" % floori(host.chosen.cost*host.rules.globals.REFUND_PCT/100.0),18)
    _button("close",520,483,186,52,"取消")
    _button("yes" if reset else "confirm",734,483,186,52,"确认",false,true)
