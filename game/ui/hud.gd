extends Control

const FACE = preload("res://fonts/DungeonSC.ttf")
const Resources = preload("res://ui/resources.gd")
const UnitDetail = preload("res://ui/hover_detail.gd")
const ArmyRules = preload("res://domain/army/army.gd")
const PAGE := 4
const BUILD_KEYS := ["MINE","DEN","DEN_L","RECRUIT"]
const INK := Color("#10131d")
const PANEL := Color("#191f2d")
const EDGE := Color("#354054")
const CARD := Color("#252e40")
const PAPER := Color("#f5efdf")
const SUB := Color("#acbbd0")
const GOLD := Color("#ffcc70")
const MINT := Color("#79dfba")
const VIOLET := Color("#ceabff")
const RED := Color("#ff9089")

var icons := {}
var portraits := {}
var report_page := 0
var export_status := ""
var skip_reminders := false
var debug_building := false
var idle_work := 0
var idle_recruit := 0
var state := {}
var rules := {}
var chosen := {}
var shape := ""
var tool := "select"
var notice := ""
var preview_error := ""
var warning := false
var moving := -1
var selected_order := -1
var rotation_index := 0
var mirror := false
var page := 0
var over := ""
var modal := ""
var areas := {}
var briefing_cards := {}

func hit(pos: Vector2) -> String:
    for key in areas:
        if areas[key].has_point(pos):
            return key
    return ""

func title_of(kind: String) -> String:
    return "挖掘" if kind == "DIG" else rules.buildings[kind].name

func _box(x:int, y:int, w:int, h:int, fill:Color, edge:=Color.TRANSPARENT) -> void:
    var rect := Rect2(x,y,w,h)
    draw_rect(rect, fill)
    if edge.a: draw_rect(rect, edge, false, 2)

func _label(x:int, y:int, msg:String, fs:=18, tint:=PAPER, width:=-1, align:=HORIZONTAL_ALIGNMENT_LEFT) -> void:
    draw_string(FACE, Vector2(x,y), msg, align, width, fs, tint)

func _right(x:int, y:int, msg:String, fs:=18, tint:=PAPER) -> void:
    _label(x-240,y,msg,fs,tint,240,HORIZONTAL_ALIGNMENT_RIGHT)

func _button(key:String, x:int, y:int, w:int, h:int, msg:String, active:=false, primary:=false, fs:=17) -> void:
    areas[key] = Rect2(x,y,w,h)
    var fill := GOLD if primary else (Color("#453928") if active else CARD)
    if over == key:
        fill = fill.lightened(0.12)
    _box(x,y,w,h,fill,GOLD if active or over == key else (fill if primary else EDGE))
    _label(x,y+(h+fs)/2-2,msg,fs,INK if primary else (GOLD if active else PAPER),w,HORIZONTAL_ALIGNMENT_CENTER)

func _draw() -> void:
    if state.is_empty(): return
    areas.clear()
    _box(0,0,1440,900,INK)
    if modal in ["prepare","intel","report","army"]:
        if modal == "report":
            _report()
        elif modal == "intel":
            _briefing()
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
    if not state.hero_lineup.is_empty():
        _button("intel",952,92,152,39,"勇者情报",true)
    else:
        _right(1104,120,"第 %d 月公布敌情" % rules.globals.WARNING_MONTH,16,SUB)
    _tools()
    _economy()
    _queue()
    _footer()
    if modal != "":
        _dialog()

func _header() -> void:
    _box(0,0,1440,80,PANEL)
    _box(0,78,1440,2,EDGE)
    draw_texture_rect(icons.CORE,Rect2(24,14,52,52),false)
    _label(86,51,"地城承包商",27,GOLD)
    var entries := [
        [264,"金币",str(state.gold),GOLD,"gold"],
        [412,"人口  ·  已用 + 预留 / 上限","%d + %d / %d" % [state.population,state.reserved,state.capacity],MINT,"population"],
        [650,"劳动力","%d 点 / 月" % state.labor,PAPER,"labor"],
        [806,"招募速度 · 排队 %d 只" % state.recruits.size(),"%d 点 / 月" % state.recruit,VIOLET,"recruit"],
        [1020,"经营日历","第 %d 年   %02d 月" % [state.year,state.month],PAPER,""]]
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
    _button("cheats",x,y,122,42,"作弊已用  C" if state.debug_used else "作弊面板  C",state.debug_used,false,15)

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
    for c in rules.shapes[id]:
        extent = extent.max(Vector2i(c[0],c[1]))
    var start := Vector2i(x,y) - (extent + Vector2i.ONE) * step / 2
    for c in rules.shapes[id]:
        var p := start + Vector2i(c[0],c[1]) * step
        _box(p.x,p.y,step-1,step-1,tint)

func _tools() -> void:
    _label(42,137,"建造工坊",22)
    _button("tool:select",42,156,120,44,"选择  S",tool=="select")
    _button("tool:dig",178,156,120,44,"挖掘  D",tool=="dig")
    var y := 220
    for kind in BUILD_KEYS:
        var b: Dictionary = rules.buildings[kind]
        _button("tool:"+kind,42,y,256,76,"",kind==tool)
        draw_texture_rect(icons[kind],Rect2(50,y+16,44,44),false)
        _box(44,y+2,18,20,INK)
        _label(49,y+17,str(BUILD_KEYS.find(kind)+1),14,GOLD)
        _label(100,y+30,b.name,18)
        if kind == tool and debug_building:
            _right(286,y+30,"免费",16,MINT)
        else:
            _right(286,y+30,"%d 金" % b.cost,16,GOLD if b.cost<=state.gold else RED)
        if b.labor:
            _label(100,y+58,"%d 劳力产 %d 金" % [b.labor,b.labor*b.yield_per_work],14,SUB)
        else:
            Resources.draw_inline(self,FACE,Vector2(100,y+58),_benefit(b),14,SUB)
        var options: Array = state.shapes[kind]
        for i in options.size():
            var x := 273 - (options.size()-1-i)*31
            _shape_icon(options[i],x,y+53,6,GOLD if kind==tool and options[i]==shape else SUB)
        y += 86
    _box(42,571,256,1,EDGE)
    if not chosen.is_empty():
        _label(42,609,title_of(chosen.type),20,GOLD)
        Resources.draw_inline(self,FACE,Vector2(42,642),_benefit(rules.buildings[chosen.type]),17,SUB)
        if chosen.type != "CORE":
            _button("relocate",42,690,120,48,"搬迁  M")
            _button("remove",178,690,120,48,"拆除  B")
        else:
            _label(42,699,"核心位置固定",17,SUB)
    elif rules.buildings.has(tool):
        _label(42,607,"搬迁建筑" if moving>=0 else "选择占地",18,GOLD)
        _label(175,652,"%d 格" % rules.buildings[tool].area,16,SUB)
        if moving<0 and state.shapes[tool].size()>1:
            _right(298,607,"Tab 切换",16,SUB)
        var x := 42
        for s in state.shapes[tool]:
            if moving>=0 and s!=shape: continue
            _button("shape:"+s,x,625,46,46,"",shape==s)
            _shape_icon(s,x+23,648,8,GOLD if s==shape else SUB)
            x += 52
        _button("rotate",42,700,120,46,"旋转  R")
        _button("flip",178,700,120,46,"左右翻转 F",mirror)
    elif tool=="dig":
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
    var f: Dictionary = state.forecast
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
    var unit := 256.0/maxi(1,state.labor+f.lord)
    var used := int(unit*f.production)
    _box(1142,324,used,10,GOLD)
    _box(1142+used,324,int(unit*f.spent),10,MINT)
    _label(1142,363,"采金 %d" % f.production,16,GOLD)
    _label(1234,363,"施工 %d" % f.spent,16,MINT)
    _right(1398,363,"空闲 %d" % (f.available-f.spent),16,SUB)
    _box(1125,387,290,2,EDGE)

func _queue() -> void:
    var orders: Array = state.orders
    var f: Dictionary = state.forecast
    _label(1142,429,"工程队列  %d" % orders.size(),20)
    _right(1398,428,"预计完成 %d" % f.completed.size(),15,MINT)
    if orders.is_empty():
        _label(1124,559,"暂无工程",19,SUB,292,HORIZONTAL_ALIGNMENT_CENTER)
        _label(1124,596,"从左侧选择挖掘或建造",16,SUB,292,HORIZONTAL_ALIGNMENT_CENTER)
        return
    for row in PAGE:
        var i := page*PAGE+row
        if i>=orders.size(): break
        var o: Dictionary = orders[i]
        var y := 447+row*68
        var suffix := ":%d" % o.id
        var key := "locate"+suffix
        areas[key] = Rect2(1132,y,137,58)
        if over == key or selected_order == o.id:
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
    if page>0: _button("prev",1142,727,72,34,"上一页",false,false,15)
    if orders.size()>(page+1)*PAGE: _button("next",1326,727,72,34,"下一页",false,false,15)
    _label(1124,750,"%d / %d" % [page+1,ceili(orders.size()/float(PAGE))],16,SUB,292,HORIZONTAL_ALIGNMENT_CENTER)

func _footer() -> void:
    _box(24,800,1080,76,PANEL,EDGE)
    var hint := "点击空地放置    R 旋转    F 镜像    右键取消"
    if tool=="select": hint = "选择建筑查看详情，或从左侧选择工具。"
    if tool=="dig": hint = "单击或框选可沿已规划路线延伸。施工时必须先挖通前面的格子。"
    if debug_building: hint = "作弊放置   ·   点击地图立即完工   Tab 切换形状   R 旋转   F 镜像   右键取消"
    if notice!="": hint = notice
    if preview_error != "":
        hint = preview_error
    var tint := RED if preview_error != "" or (warning and notice != "") else PAPER
    _label(46,831,hint,17,tint,1034)
    var note := "地图角标为预计完工回合数，··· 表示超过三回合或暂时停工。"
    if not state.forecast.waiting_for_access.is_empty():
        note = "等待通路的任务会自动让位。挖通缺口或移开挡路建筑后可继续。"
    elif state.year == 1 and state.month == 1:
        note = "金矿能增加收入，招募站能招募更多工人。"
    if state.forecast.lord_hint != "":
        note = state.forecast.lord_hint
    _label(46,860,note,16,GOLD if state.forecast.lord_hint != "" else SUB)
    _right(1080,860,"种子 %d" % state.seed,15,SUB)
    var remaining := int(rules.globals.MONTHS_YEAR) - int(state.month) + 1
    var warned: bool = state.month >= rules.globals.WARNING_MONTH
    if warned:
        var countdown := "入侵前最后 1 个经营回合" if remaining == 1 else "距离勇者入侵还有 %d 个经营回合" % remaining
        _label(1124,816,countdown,17,RED if remaining == 1 else GOLD,292,HORIZONTAL_ALIGNMENT_CENTER)
    _button("end",1124,828 if warned else 800,292,48 if warned else 76,"结束经营    空格" if remaining == 1 else "下个月    空格",false,true,21)

func _dialog() -> void:
    areas.clear()
    _box(0,0,1440,900,Color("#070a13d9"))
    if modal == "reminder":
        _box(382,272,676,356,PANEL,EDGE)
        _label(420,330,"结束本月前",26,GOLD)
        var y := 386
        if idle_recruit > 0:
            Resources.draw_inline(self,FACE,Vector2(420,y),
                "本月还可投入 %d 点{recruit}。" % idle_recruit,20,VIOLET)
            y += 44
        if idle_work > 0:
            Resources.draw_inline(self,FACE,Vector2(420,y),
                "还有 %d 点{work}可用于挖掘或建造。" % idle_work,20,MINT)
        _label(420,483,"未用的劳动力和招募额度不会结转，已累积的进度会保留。",17,SUB)
        _button("close",420,531,164,54,"返回安排  Esc")
        _button("silence",598,531,202,54,"结束并本局不再提醒")
        _button("continue_month",814,531,206,54,"仍然结束  空格",false,true)
        return
    if modal == "history":
        _box(410,152,620,596,PANEL,EDGE)
        _label(444,208,"金币账本   /   最近 10 笔",24,GOLD)
        _button("close",920,175,78,42,"返回")
        var kinds := {"build":"建造","cancel":"取消工程","demolish":"拆除退款","income":"月收入","upkeep":"维护费","recruit":"招募","cancel_recruit":"取消招募","debug_gold":"作弊金币"}
        var y := 262
        if state.ledger.is_empty(): _label(444,y,"本局暂无收支记录",18,SUB)
        for i in mini(10,state.ledger.size()):
            var e: Dictionary = state.ledger[-1-i]
            _label(444,y,"%d 年 %02d 月     %s" % [e.year,e.month,kinds[e.kind]],18)
            _right(825,y,"%+d" % e.amount,18,MINT if e.amount>=0 else RED)
            _right(990,y,"余额 %d" % e.balance,18,SUB)
            y += 46
        return
    _box(484,325,472,250,PANEL,EDGE)
    var reset := modal=="reset"
    _label(520,388,"重新开局？" if reset else "拆除%s？" % title_of(chosen.type),24,GOLD)
    _label(520,438,"清空经营记录，并随机生成新地图和形状。" if reset else "释放所有占地，退还 %d 金。" % floori(chosen.cost*rules.globals.REFUND_PCT/100.0),18)
    _button("close",520,483,186,52,"取消")
    _button("yes" if reset else "confirm",734,483,186,52,"确认",false,true)


func _briefing() -> void:
    briefing_cards.clear()
    var wave: Array = state.hero_lineup.heroes
    _label(100,90,"第 %d 年  /  %02d 月    ·    斥候来报" % [state.year,state.month],20,GOLD)
    _cheats_button(1218,53)
    _label(100,160,"年末入侵预警 · %s" % state.hero_lineup.name,40)
    var limit := ArmyRules.deploy_limit(rules, int(state.year))
    var defense_hint := "本年最多出战 1 队，指挥点上限 %d。" % limit.command if limit.squads == 1 \
        else "击败一支小队后，勇者保留剩余生命。"
    _label(100,210,"普通攻击优先打前排，技能可能改变目标。" + defense_hint,20,SUB)
    var columns := clampi(wave.size(), 1, 6)
    var w := 1240 / columns
    for i in wave.size():
        var x := 100 + w*(i % columns)
        var hero: Dictionary = rules.heroes[wave[i]]
        if wave.size() > 6:
            var y := 246 + (i / columns)*154
            briefing_cards[i] = Rect2(x,y,w-10,142)
            _box(x,y,w-10,142,PANEL,EDGE)
            draw_texture_rect(portraits[wave[i]],Rect2(x+8,y+6,54,54),false)
            _label(x+65,y+39,"%02d  %s" % [i+1,hero.name],18,GOLD)
            _label(x+14,y+72,"生命 %d    护甲 %d" % [hero.hp,hero.armor],16)
            _label(x+14,y+93,"攻击 %d    间隔 %s 秒" % [hero.attack,str(hero.interval_ms/1000.0)],16,SUB)
            _label(x+14,y+115,UnitDetail.ability_target(hero),14,MINT)
            _label(x+14,y+134,UnitDetail.ability_effect(hero),14,MINT)
            continue
        briefing_cards[i] = Rect2(x,250,w-14,335)
        _box(x,250,w-14,335,PANEL,EDGE)
        _label(x+20,285,"%02d" % (i+1),18,SUB)
        draw_texture_rect(portraits[wave[i]],Rect2(x+w/2-55,271,96,96),false)
        _label(x,405,hero.name,24,GOLD,w-14,HORIZONTAL_ALIGNMENT_CENTER)
        _label(x,454,"生命 %d    护甲 %d" % [hero.hp,hero.armor],18,PAPER,w-14,HORIZONTAL_ALIGNMENT_CENTER)
        _label(x,494,"攻击 %d    间隔 %s 秒" % [hero.attack,str(hero.interval_ms/1000.0)],18,SUB,w-14,HORIZONTAL_ALIGNMENT_CENTER)
        _label(x,537,UnitDetail.ability_target(hero),15,MINT,w-14,HORIZONTAL_ALIGNMENT_CENTER)
        _label(x,564,UnitDetail.ability_effect(hero),15,MINT,w-14,HORIZONTAL_ALIGNMENT_CENTER)
    var count := 0
    var teams := 0
    for squad in state.squads:
        count += squad.size()
        if not squad.is_empty(): teams += 1
    if limit.squads == 1:
        _label(100,617,"防御军团     %d 名出战     %d 名未编组" % [count,state.units.size()-count],24,MINT)
    else:
        _label(100,617,"防御军团     %d 支小队     %d 名出战     %d 名未编组" % [teams,count,state.units.size()-count],24,MINT)
    var note := "未编组的怪物不会出战。"
    if count == 0: note = "没有出战成员，直接迎战将导致防御失败。"
    _label(100,664,note + "你仍可经营至 12 月底。",20,RED if count==0 else SUB)
    _button("army",100,745,300,72,"招募与军团",true,false,22)
    _button("close",1020,745,320,72,"继续经营",false,true,22)


func _report() -> void:
    var result: Dictionary = state.result
    var annual: Dictionary = state.history.back()
    var totals: Dictionary = annual.totals
    _label(92,79,"地城承包商    /    第 %d 年年报" % state.year,21,GOLD)
    var titles := {"continue":"成功守住地下城","defeat":"地下城失守","victory":"三年防御成功 · 通关"}
    if state.debug_used: titles.victory = "最后一年防御成功 · 测试通关"
    _label(92,150,titles[state.ending],40,MINT if result.won else RED)
    for entry in state.history:
        var x := 600 + (int(entry.year)-1)*258
        _label(x,78,"第 %d 年   %s   %d 金" % [entry.year,"守住" if entry.won else "失守",entry.gold],17,MINT if entry.won else RED)
    _right(1344,146,"勇者剩余生命   %d" % result.remaining,21)
    _box(92,200,470,512,PANEL,EDGE)
    _label(124,251,"年度收支",24,GOLD)
    var rows := [["生产收入",totals.income],["怪物维护",totals.upkeep],["建造支出",totals.build],["招募支出",totals.recruit],["取消与拆除退款",totals.cancel+totals.cancel_recruit+totals.demolish],["年末金币",state.gold],["工人数量",state.units.size()],["人口占用 / 上限","%d / %d" % [state.population,state.capacity]]]
    if totals.has("debug_gold"): rows.insert(5,["作弊金币",totals.debug_gold])
    var row_height := 46 if rows.size() > 8 else 52
    for i in rows.size():
        _label(124,306+i*row_height,rows[i][0],19,SUB)
        _right(523,306+i*row_height,str(rows[i][1]),20)
    _box(588,200,756,512,PANEL,EDGE)
    _label(620,251,"防御战况",24,GOLD)
    _right(1306,251,"勇者阵容 · %s" % annual.hero_lineup.name,19,SUB)
    var encounters: Array = result.encounters
    if encounters.is_empty(): _label(620,370,"没有编组出战的怪物。",21,RED)
    for i in 6:
        var n := report_page*6+i
        if n >= encounters.size(): break
        var row: Dictionary = encounters[n]
        _label(620,314+i*43,"战斗用时 %.2f 秒      造成伤害 %d" % [row.duration/1000.0,row.damage],19)
        _right(1306,314+i*43,"勇者剩余生命 %d" % row.remaining,18,SUB)
    var wave: Array = annual.hero_lineup.heroes
    for i in wave.size():
        _label(620 + (i % 6)*114, 582 + (i / 6)*29,
            "%02d  %s" % [i+1, rules.heroes[wave[i]].name],16,SUB)
    if report_page>0: _button("earlier",620,644,126,42,"上一页")
    if encounters.size()>(report_page+1)*6: _button("later",1180,644,126,42,"下一页")
    var advancing: bool = state.ending == "continue"
    var notes := {"continue":"次年全员免费恢复，保留金币、建筑、编队与在途订单。",
        "victory":"连续三年击退全部勇者，地下城已完成防御任务。",
        "defeat":"第 %d 年防御失败，本局结束。可回看战斗或重新开局。" % state.year}
    if state.debug_used and state.ending == "victory":
        notes.victory = "已击退最后一年的勇者。本局使用过作弊面板。"
    _label(92,796,notes[state.ending],19,SUB)
    _cheats_button(92,834)
    _button("export_log",234,834,176,42,"导出试玩日志")
    _label(430,862,export_status,16,MINT)
    _button("replay",786,754,250,70,"回看战斗",true,false,21)
    _button("next_year" if advancing else "yes",1064,754,280,70,
        "进入下一年" if advancing else "重新开局",false,true,21)
