extends Control
## Playback reads a combat trace. Animation time never feeds back into game state.
signal finished()

const FACE = preload("res://fonts/DungeonSC.ttf")
const Draw = preload("res://ui/draw.gd")
const Units = preload("res://ui/units.gd")
const HoverDetail = preload("res://ui/hover_detail.gd")
const INK := Draw.INK
const PANEL := Draw.PANEL
const EDGE := Draw.EDGE
const PAPER := Draw.PAPER
const SUB := Draw.SUB
const GOLD := Draw.GOLD
const MINT := Draw.MINT
const RED := Draw.RED
const VIOLET := Draw.VIOLET
const ROWS := 5

var result: Dictionary
var rules: Dictionary
var icons: Dictionary
var round_index := 0
var encounter: Dictionary
var teams: Array
var clock := 0.0
var speed := 1
var paused := false
var ended := false
var step := 0
var log_end := 0
var hp := {}
var armor := {}
var armor_after := {}
var delays := {}
var hits := {}
var swings := {}
var last_targets := {}
var areas := {}
var unit_areas := {}
var hover := ""
var detail := HoverDetail.new()


func setup(outcome: Dictionary, definitions: Dictionary) -> void:
    result = outcome
    rules = definitions
    icons = Units.make_icons()
    texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
    mouse_filter = Control.MOUSE_FILTER_STOP
    add_child(detail)
    if result.encounters.is_empty():
        ended = true
    else:
        _start(0)
    queue_redraw()


func _start(index: int) -> void:
    if index < 0 or index >= result.encounters.size():
        return
    round_index = index
    unit_areas.clear()
    detail.clear()
    encounter = result.encounters[index]
    teams = [encounter.monsters, encounter.heroes]
    clock = 0
    step = 0
    log_end = 0
    ended = false
    paused = false
    hits.clear()
    swings.clear()
    last_targets.clear()
    hp.clear()
    armor.clear()
    armor_after.clear()
    delays.clear()
    for team in teams:
        for unit in team:
            hp[unit.id] = unit.initial
            armor[unit.id] = int(unit.get("base_armor", unit.armor))
    queue_redraw()


func _process(dt: float) -> void:
    _update_detail(dt)
    if paused or ended or encounter.is_empty():
        return
    clock += dt * 1000.0 * speed
    while step < encounter.events.size() and encounter.events[step].time <= clock:
        _apply_hit(encounter.events[step])
        step += 1
    log_end = step
    if clock >= encounter.duration + 900:
        if round_index + 1 < result.encounters.size():
            _start(round_index + 1)
        else:
            ended = true
    queue_redraw()


func _apply_hit(event: Dictionary) -> void:
    var source: int = teams[event.side][event.actor].id
    var target: int = teams[1 - event.side][event.target].id
    if swings.get(source, -1) != event.time:
        swings[source] = event.time
        last_targets[source] = PackedStringArray()
    var targets: PackedStringArray = last_targets[source]
    targets.append(str(event.target + 1))
    last_targets[source] = targets
    hp[target] = event.hp
    if not hits.has(target) or hits[target].time != event.time:
        hits[target] = {"time": event.time, "amount": 0, "armor_lost": 0, "delay_ms": 0}
    var lost := int(event.get("armor_lost", 0))
    var delay := int(event.get("delay_ms", 0))
    if lost > 0:
        armor[target] = maxi(0, armor[target] - lost)
        armor_after[step] = armor[target]
    if delay > 0:
        delays[target] = int(delays.get(target, 0)) + delay
    hits[target].amount += event.damage
    hits[target].armor_lost += lost
    hits[target].delay_ms += delay


func _update_detail(dt: float) -> void:
    var mouse := get_local_mouse_position()
    if Input.get_mouse_button_mask() == 0:
        for slot in unit_areas:
            if unit_areas[slot].has_point(mouse):
                var side: int = slot.x
                var index: int = slot.y
                var unit: Dictionary = teams[side][index]
                var current: int = hp[unit.id]
                var health := "%d / %d" % [current, unit.max_hp]
                var lines := HoverDetail.combat_stats(health, unit.attack, armor[unit.id], unit.interval)
                var definition: Dictionary = rules.monsters.get(unit.type, unit) if side == 0 else _enemy_def(unit.type)
                lines.append_array(HoverDetail.ability_lines(definition))
                if side == 1 and unit.initial < unit.max_hp:
                    lines.append("本场入场{hp} %d" % unit.initial)
                var base_armor := int(unit.get("base_armor", unit.armor))
                if armor[unit.id] < base_armor:
                    lines.append("本场护甲：%d → %d" % [base_armor, armor[unit.id]])
                if delays.has(unit.id):
                    lines.append("本场攻击累计延后 %s 秒" % HoverDetail.seconds_text(delays[unit.id]))
                if last_targets.has(unit.id):
                    lines.append("上次命中站位：%s" % "、".join(last_targets[unit.id]))
                if current == 0:
                    lines.append("已阵亡")
                elif clock >= encounter.duration:
                    lines.append("本场战斗已结束")
                detail.offer("unit:%d" % unit.id, mouse, "%s · 第 %d 位" % [_name_of(side, index), index + 1], lines, dt)
                return
    detail.clear()


func _gui_input(event: InputEvent) -> void:
    if event is InputEventMouseMotion or event is InputEventMouseButton:
        hover = ""
        for key in areas:
            if areas[key].has_point(event.position):
                hover = key
                break
        queue_redraw()
    if event is InputEventMouseButton and event.pressed:
        if event.button_index == MOUSE_BUTTON_LEFT:
            _act(hover)
        elif event.position.y >= 595:
            if event.button_index == MOUSE_BUTTON_WHEEL_UP:
                _scroll(-1)
            if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
                _scroll(1)


func _scroll(amount: int) -> void:
    if step <= ROWS:
        return
    log_end = clampi(log_end + amount, ROWS, step)
    if not ended:
        paused = true
    queue_redraw()


func _act(key: String) -> void:
    match key:
        "skip":
            finished.emit()
            return
        "prev": _start(round_index - 1)
        "again": _start(round_index)
        "next": _start(round_index + 1)
        "pause": paused = not paused
        "earlier": _scroll(-ROWS)
        "later": _scroll(ROWS)
        "1", "2", "4": speed = int(key)
    queue_redraw()


func _box(x: float, y: float, w: float, h: float, tint: Color) -> void:
    Draw.box(self, x, y, w, h, tint)


func _text(x: float, y: float, msg: String, fs := 18, tint := PAPER, width := -1.0) -> void:
    var align := HORIZONTAL_ALIGNMENT_CENTER if width > 0 else HORIZONTAL_ALIGNMENT_LEFT
    Draw.label(self, x, y, msg, fs, tint, width, align)


func _button(key: String, x: int, y: int, w: int, msg: String, active := false) -> void:
    var color := GOLD if active else Color("#293349")
    areas[key] = Rect2(x, y, w, 42)
    _box(x, y, w, 42, color.lightened(0.13) if hover == key else color)
    draw_rect(areas[key], GOLD if active or hover == key else EDGE, false, 2)
    _text(x, y + 28, msg, 17, INK if active else PAPER, w)


func _draw() -> void:
    if result.is_empty():
        return
    areas.clear()
    unit_areas.clear()
    _box(0, 0, 1440, 900, INK)
    _box(0, 0, 1440, 88, PANEL)
    var is_camp := str(result.get("mode", "invasion")) == "camp"
    if is_camp:
        var camp_name := str(rules.get("camps", {}).get(str(result.get("camp_id", "")), {}).get("name", "远古营地"))
        _text(32, 53, "远古营地出征    /    %s" % camp_name, 25, GOLD)
        _button("skip", 1236, 23, 172, "返回地下城" if ended else "跳过演出", true)
    else:
        _text(32, 53, "第 %d 年    /    勇者入侵" % result.year, 25, GOLD)
        _button("skip", 1236, 23, 172, "查看年报" if ended else "跳过演出", true)
    if encounter.is_empty():
        _text(0, 432, "无可出战小队", 36, RED, 1440)
        _text(0, 480, "未编组的怪物不参与防守。", 20, SUB, 1440)
        return
    if result.encounters.size() == 1:
        _text(352, 51, "营地清理战" if is_camp else "本场防御", 20)
    else:
        _text(352, 51, "第 %d / %d 场    ·    第 %d 小队" % [round_index + 1, result.encounters.size(), encounter.index + 1], 20)
    if not ended:
        _button("pause", 866, 23, 92, "继续" if paused else "暂停")
    for i in 3:
        var rate := 1 << i
        _button(str(rate), 973 + 80 * i, 23, 66, "%dx" % rate, speed == rate)
    _arena()
    _team(1)
    _team(0)
    _log()


func _arena() -> void:
    _box(24, 106, 1392, 467, Color("#121624"))
    for y in 10:
        for x in 26:
            var dx := 28 + x * 53 + 25 * (y % 2)
            if dx > 1360: continue
            var light := 0.008 * ((x * 3 + y * 5) % 7)
            _box(dx, 113 + y * 45, 51, 42, Color("#1c1d2c").lightened(light))
    _box(24, 107, 1392, 182, Color("#31172965"))
    _box(24, 389, 1392, 184, Color("#0a38396b"))
    _box(24, 288, 1392, 102, Color("#111422ed"))
    var time := minf(clock, encounter.duration)
    _box(24, 337, 1392, 4, EDGE)
    _box(24, 337, 1392 * time / maxf(1, encounter.duration), 4, GOLD)
    _box(555, 313, 330, 51, INK)
    var is_camp := str(result.get("mode", "invasion")) == "camp"
    var status := "暂停" if paused else "交战中"
    if time >= encounter.duration:
        if is_camp:
            status = "清理成功" if encounter.won else "出征失败"
        else:
            status = "防守成功" if encounter.won else ("防守失败" if ended or result.encounters.size() == 1 else "小队全灭")
    _text(555, 346, "%s    /    %.2f 秒" % [status, time / 1000.0], 20, GOLD, 330)
    _text(40, 130, "营地守军    /    敌方" if is_camp else "勇者    /    入侵方", 17, RED)
    _text(40, 413, "出征队伍    /    我方" if is_camp else "怪物    /    防守方", 17, MINT)
    _text(1066, 130, "普通攻击优先打前排，技能可改变目标。", 16, SUB)
    _text(1115, 413, "阵型按小队内站位从左到右排列", 16, SUB)


func _enemy_def(type: String) -> Dictionary:
    if rules.heroes.has(type):
        return rules.heroes[type]
    return rules.get("camp_monsters", {}).get(type, {"name": type})


func _name_of(side: int, i: int) -> String:
    if side < 0 or side >= teams.size() or i < 0 or i >= teams[side].size():
        return "效果"
    var type: String = teams[side][i].type
    return str(rules.monsters.get(type, {"name": type}).name) if side == 0 else str(_enemy_def(type).get("name", type))


func _team(side: int) -> void:
    var team: Array = teams[side]
    var tint := RED if side == 1 else MINT
    var spacing := minf(142.0, 1376.0 / team.size())
    var left := (1440 - spacing * team.size()) / 2.0
    var y := 143 if side == 1 else 426
    var front := true
    for i in team.size():
        var unit: Dictionary = team[i]
        var x := roundf(left + spacing * i)
        var w := floorf(spacing)
        unit_areas[Vector2i(side, i)] = Rect2(x + 3, y, w - 6, 136)
        var cx := x + w * 0.5
        var current: int = hp[unit.id]
        var alive := current > 0
        var hit: Dictionary = hits.get(unit.id, {})
        var elapsed := (clock - float(hit.get("time", -10000))) / speed
        var swing := (clock - float(swings.get(unit.id, -10000))) / speed
        var motion := sin(PI * clampf(swing / 250.0, 0, 1)) * (14 if side == 1 else -14)
        var shake := sin(elapsed / 13) * 4 if elapsed < 140 else 0.0
        var bg := Color("#161b28")
        if elapsed < 135:
            bg = bg.lerp(RED, 0.43)
        _box(x + 3, y, w - 6, 136, bg)
        _box(x + 3, y, w - 6, 3, tint if front and alive else EDGE)
        if alive: front = false
        _text(x, y + 19, "%d  %s" % [i + 1, _name_of(side, i)], 13 if w < 100 else 16, PAPER if alive else SUB, w)
        _box(cx - 28, y + 92, 56, 6, INK)
        var idle := sin(clock * 0.004 + i) * 1.5 if alive else 0.0
        var entry := maxf(0.0, 1.0 - clock / 450.0) if side == 0 else 0.0
        var fade := 0.0 if alive else clampf(elapsed / 340.0, 0.0, 1.0)
        var pos := Vector2(cx - 36 + shake - entry * 28, y + 22 + motion + idle + fade * 6).round()
        var modulate_color := Color(1,1,1,(1.0-entry)*(1.0-fade))
        if icons.has(unit.type):
            draw_texture_rect(icons[unit.type], Rect2(pos, Vector2(72, 72)), false, modulate_color)
        else:
            var badge_fill := Color(0.38, 0.16, 0.22, modulate_color.a) if side == 1 else Color(0.14, 0.34, 0.32, modulate_color.a)
            _box(pos.x + 8, pos.y + 8, 56, 56, badge_fill)
            draw_rect(Rect2(pos.x + 8, pos.y + 8, 56, 56), Color(tint.r, tint.g, tint.b, modulate_color.a), false, 2)
            _text(pos.x + 8, pos.y + 47, _name_of(side, i).left(1), 28, Color(PAPER.r, PAPER.g, PAPER.b, modulate_color.a), 56)
        _box(x + 10, y + 101, w - 20, 6, EDGE)
        _box(x + 10, y + 101, (w - 20) * current / unit.max_hp, 6, tint)
        _text(x, y + 126, "%d / %d" % [current, unit.max_hp] if alive else "阵亡", 14, tint if alive else SUB, w)
        if elapsed < 500:
            var offset := elapsed / 50
            var hit_y := 312 - offset if side == 1 else 386 - offset
            if hit.amount > 0 or hit.armor_lost == 0 and hit.delay_ms == 0:
                _text(x, hit_y, "-%d" % hit.amount, 21, GOLD, w)
            if hit.armor_lost > 0 and hit.delay_ms > 0:
                _text(x, hit_y - 19, "腐蚀 / 延后", 14, VIOLET, w)
            elif hit.armor_lost > 0:
                _text(x, hit_y - 19, "护甲 -%d" % hit.armor_lost, 14, VIOLET, w)
            elif hit.delay_ms > 0:
                _text(x, hit_y - 19, "延后 %s 秒" % HoverDetail.seconds_text(hit.delay_ms), 14, VIOLET, w)


func _log() -> void:
    _box(24, 589, 1392, 210, PANEL)
    _text(45, 626, "战斗日志", 20, GOLD)
    _text(180, 625, "行动者", 16, SUB)
    _text(388, 625, "目标", 16, SUB)
    _text(596, 625, "有效伤害", 16, SUB)
    _text(713, 625, "剩余生命", 16, SUB)
    _text(830, 625, "效果", 16, SUB)
    _text(1120, 625, "%d / %d 条" % [log_end, encounter.events.size()], 16, SUB)
    if log_end > ROWS:
        _button("earlier", 1280, 599, 52, "↑")
    if log_end < step:
        _button("later", 1344, 599, 52, "↓")
    if log_end == 0:
        _text(44, 675, "等待首次攻击", 16, SUB)
    var y := 663
    for i in range(maxi(0, log_end - ROWS), log_end):
        var e: Dictionary = encounter.events[i]
        _text(45, y, "%.2f 秒" % (e.time / 1000.0), 16, SUB)
        _text(180, y, "%d  %s" % [e.actor + 1, _name_of(e.side, e.actor)], 16, RED if e.side else MINT)
        _text(388, y, "%d  %s" % [e.target + 1, _name_of(1 - e.side, e.target)], 16)
        _text(596, y, str(e.damage), 16, GOLD)
        _text(713, y, str(e.hp), 16)
        var lost := int(e.get("armor_lost", 0))
        var delay := int(e.get("delay_ms", 0))
        var effects := PackedStringArray()
        if lost > 0:
            var remaining: int = armor_after[i]
            effects.append("护甲 -%d（%d → %d）" % [lost, remaining + lost, remaining])
        if delay > 0:
            effects.append("下次攻击延后 %s 秒" % HoverDetail.seconds_text(delay))
        _text(830, y, " · ".join(effects), 16, VIOLET)
        if e.killed:
            _text(1300, y, "击败", 16, RED)
        y += 29
    if round_index > 0:
        _button("prev", 26, 825, 124, "上一场")
    _button("again", 166, 825, 124, "重播本场")
    if round_index + 1 < result.encounters.size():
        _button("next", 306, 825, 124, "下一场")
    _text(520, 852, "滚轮查看已发生的行动，翻阅时暂停播放。", 17, SUB)
    _text(1116, 852, "本场伤害    %d" % _damage(), 19, MINT)


func _damage() -> int:
    var total := 0
    for unit in encounter.heroes:
        total += unit.initial - hp[unit.id]
    return total
