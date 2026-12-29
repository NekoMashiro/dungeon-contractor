"""Build game/data/rules.json from the Demo workbook using only the stdlib."""
import argparse
import hashlib
import json
import posixpath
import re
import sys
import xml.etree.ElementTree as ET
from dataclasses import dataclass
from pathlib import Path
from tempfile import NamedTemporaryFile
from zipfile import BadZipFile, ZipFile

ROOT = Path(__file__).resolve().parents[1]
SOURCE_V002 = ROOT / "doc/0.0.2/地下城_Demo_v0.0.2_数值表.xlsx"
SOURCE_V003 = ROOT / "doc/0.0.3/地下城_Demo_v0.0.3_数值表.xlsx"
SOURCE = SOURCE_V003
OUTPUT = ROOT / "game/data/rules.json"
NS = "{http://schemas.openxmlformats.org/spreadsheetml/2006/main}"
RID = "{http://schemas.openxmlformats.org/officeDocument/2006/relationships}id"
UNIT_FIELDS = ("ability", "target_count", "effect")
MULTI_TARGET = {"front", "lowest_armor", "front_armor_break", "priority_armor_le"}
EFFECT_ABILITIES = {"corrode", "stun", "front_armor_break", "priority_armor_le"}
ABILITIES_V002 = {"front", "lowest_armor", "corrode", "stun", "lowest_hp"}
ABILITIES_V003 = ABILITIES_V002 | {"rightmost", "front_armor_break", "priority_armor_le"}
RELIC_POOLS = {"GIFT": 7, "SHOP": 8, "RUIN": 6, "CAMP_1": 3, "CAMP_2": 3, "CAMP_3": 3}
ALLOWED_SHEETS = (
    "全局参数", "建筑", "占地形状", "怪物蓝图", "怪物", "勇者",
    "年度入侵", "年度出战", "初始阵容", "遗物", "营地怪物", "地城事件",
)


@dataclass
class Row:
    sheet: str
    number: int
    columns: dict
    data: dict

    def check(self, field, condition, message):
        if not condition:
            raise ValueError(f"{self.sheet}!{self.columns[field]}{self.number} {message}")

    def value(self, field):
        return self.data.get(self.columns.get(field), "")

    def text(self, field):
        if field not in self.columns:
            raise ValueError(f"{self.sheet}!5 缺少字段 {field}")
        value = self.value(field)
        self.check(field, value, f"{field} 不能为空")
        self.check(field, not value.startswith("="), f"{field} 请填写静态值")
        return value

    def num(self, field, minimum=0):
        value = self.text(field)
        self.check(field, re.fullmatch(r"[0-9]+(?:\.0+)?", value), f"{field} 应为整数")
        number = int(value.split(".")[0])
        self.check(field, number >= minimum, f"{field} 不得小于 {minimum}")
        return number

    def opt_num(self, field, minimum=0):
        value = self.value(field)
        if not value:
            return None
        return self.num(field, minimum)


def read_tables(source):
    def content(node):
        return "".join(t.text or "" for t in node.iter(NS + "t"))

    tables = {}
    with ZipFile(source) as book:
        links = ET.fromstring(book.read("xl/_rels/workbook.xml.rels"))
        paths = {rel.get("Id"): posixpath.normpath(
            posixpath.join("xl", rel.get("Target"))).lstrip("/") for rel in links}
        shared = []
        if "xl/sharedStrings.xml" in book.namelist():
            shared = [content(s) for s in ET.fromstring(book.read("xl/sharedStrings.xml"))]
        for sheet in ET.fromstring(book.read("xl/workbook.xml")).iter(NS + "sheet"):
            name = sheet.get("name")
            if name not in ALLOWED_SHEETS:
                continue
            root = ET.fromstring(book.read(paths[sheet.get(RID)]))
            table = tables[name] = {}
            for row in root.iter(NS + "row"):
                n = int(row.get("r"))
                if n < 5:
                    continue
                cells = {}
                for c in row.iter(NS + "c"):
                    value = c.findtext(NS + "v", "")
                    if c.find(NS + "f") is not None:
                        value = "="  # Never read cached formula values.
                    elif c.get("t") == "s":
                        value = shared[int(value)]
                    elif c.get("t") == "inlineStr":
                        value = content(c)
                    elif c.get("t") == "b":
                        value = "TRUE" if value == "1" else "FALSE"
                    if value.strip():
                        cells[c.get("r").rstrip("0123456789")] = value.strip()
                if cells:
                    table[n] = cells
    return tables


def rows(tables, name, fields, optional=()):
    if name not in tables:
        raise ValueError(f"缺少工作表 {name}")
    cells = tables[name]
    header = cells.get(5, {})
    for field in fields.split():
        if list(header.values()).count(field) != 1:
            raise ValueError(f"{name}!5 缺少或重复字段 {field}")
    for field in optional:
        if list(header.values()).count(field) > 1:
            raise ValueError(f"{name}!5 重复字段 {field}")
    columns = {label: col for col, label in header.items()}
    for n, data in cells.items():
        if n > 5:
            yield Row(name, n, columns, data)


def indexed(tables, name, field, fields, required=(), *, optional=()):
    result = {}
    for row in rows(tables, name, field + " " + fields, optional):
        key = row.text(field)
        row.check(field, key not in result, f"重复 ID {key}")
        result[key] = row
    for key in required:
        if key not in result:
            raise ValueError(f"{name}!5 缺少 {key}")
    return result


def parse_unit_spec(row, field, valid_ids):
    entries = []
    for part in row.text(field).split(";"):
        match = re.fullmatch(r"\s*([A-Z][A-Z0-9_]*)\s*:\s*([0-9]+)\s*", part)
        row.check(field, match, f"无效单位配置 {part}")
        unit_id, count = match.group(1), int(match.group(2))
        row.check(field, unit_id in valid_ids, f"未知单位 {unit_id}")
        row.check(field, count >= 1, f"数量必须大于零 {part}")
        entries.append({"type": unit_id, "count": count})
    return entries


def convert(tables):
    base_required = (
        "MAP_W MAP_H START_DUG_X START_DUG_Y START_DUG_W START_DUG_H CORE_X CORE_Y "
        "START_GOLD MONTHS_YEAR WARNING_MONTH WIN_YEARS DIG_GOLD DIG_WORK BUILD_WORK "
        "REFUND_PCT ATTACK_MIN MAINT_RATE WORK_PER_MONSTER"
    ).split()
    params = indexed(tables, "全局参数", "配置ID", "数值", base_required)
    version = "0.0.1"  # The frozen v0.0.1 workbook has no version row.
    version_row = params.pop("RULES_VERSION", None)
    if version_row:
        version = version_row.text("数值")
        version_row.check("数值", version in {"0.0.1", "0.0.2", "0.0.3"}, f"未知规则版本 {version}")

    if version in {"0.0.1", "0.0.2"}:
        if "SQUAD_CAP" not in params:
            raise ValueError("全局参数!5 缺少 SQUAD_CAP")
    else:
        v003_required = (
            "DEPLOY_POP_CAP RECOVERY_MONTHS CAMP_MAX_MONTH START_ORE_PER_CELL "
            "OUTER_ORE6_PER_CELL OUTER_ORE7_PER_CELL SHOP_RELIC_COST SHOP_BLUEPRINT_COST "
            "RUIN_EXPLORE_COST RUIN_WORK RUIN_WORK_PER_MONTH"
        ).split()
        for key in v003_required:
            if key not in params:
                raise ValueError(f"全局参数!5 缺少 {key}")

    g = {key: row.num("数值") for key, row in params.items()}
    positive = [
        "MAP_W", "MAP_H", "START_DUG_W", "START_DUG_H", "MONTHS_YEAR",
        "WARNING_MONTH", "WIN_YEARS", "DIG_WORK", "BUILD_WORK", "WORK_PER_MONSTER",
    ]
    if version in {"0.0.1", "0.0.2"}:
        positive.append("SQUAD_CAP")
    else:
        positive.extend([
            "DEPLOY_POP_CAP", "RECOVERY_MONTHS", "CAMP_MAX_MONTH",
            "START_ORE_PER_CELL", "OUTER_ORE6_PER_CELL", "OUTER_ORE7_PER_CELL",
            "SHOP_RELIC_COST", "SHOP_BLUEPRINT_COST", "RUIN_EXPLORE_COST",
            "RUIN_WORK", "RUIN_WORK_PER_MONTH",
        ])
    for key in positive:
        params[key].check("数值", g[key] > 0, f"{key} 必须大于零")

    if version in {"0.0.1", "0.0.2"}:
        fixed = dict(MAP_W=24, MAP_H=20, START_DUG_X=9, START_DUG_Y=7,
                     START_DUG_W=6, START_DUG_H=6, CORE_X=11, CORE_Y=9, DIG_WORK=1)
    else:
        fixed = dict(MAP_W=48, MAP_H=48, START_DUG_X=20, START_DUG_Y=20,
                     START_DUG_W=8, START_DUG_H=8, CORE_X=23, CORE_Y=23, DIG_WORK=1)
    for key, value in fixed.items():
        params[key].check("数值", g[key] == value, f"本版地质规则要求 {key} 为 {value}")
    params["DIG_GOLD"].check("数值", g["DIG_GOLD"] == 0, "本版仅支持免费挖掘")
    params["WARNING_MONTH"].check("数值", g["WARNING_MONTH"] <= g["MONTHS_YEAR"], "预警月份超出范围")
    params["REFUND_PCT"].check("数值", g["REFUND_PCT"] <= 100, "退款比例不能超过 100%")
    if version == "0.0.3":
        params["CAMP_MAX_MONTH"].check("数值", g["CAMP_MAX_MONTH"] <= g["MONTHS_YEAR"], "营地最晚出征月份超出范围")
        params["RUIN_WORK_PER_MONTH"].check("数值", g["RUIN_WORK_PER_MONTH"] <= g["RUIN_WORK"], "遗迹单月上限不能超过总工时")

    deploy = {}
    if version == "0.0.2":
        g.pop("SQUAD_CAP", None)
        deploy_rows = {}
        for r in rows(tables, "年度出战", "年份 最多出战小队 单队指挥上限"):
            year = r.num("年份", 1)
            r.check("年份", str(year) not in deploy_rows, f"重复年份 {year}")
            deploy_rows[str(year)] = r
            deploy[str(year)] = {"squads": r.num("最多出战小队", 1), "command": r.num("单队指挥上限", 1)}
        for year in range(1, g["WIN_YEARS"] + 1):
            if str(year) not in deploy:
                raise ValueError(f"年度出战!5 缺少第 {year} 年额度")
    elif version == "0.0.3":
        deploy_rows = {}
        for r in rows(tables, "年度出战", "年份 最多出战小队 单队人口上限"):
            year = r.num("年份", 1)
            r.check("年份", str(year) not in deploy_rows, f"重复年份 {year}")
            deploy_rows[str(year)] = r
            deploy[str(year)] = {"squads": r.num("最多出战小队", 1), "population": r.num("单队人口上限", 1)}
        for year in range(1, g["WIN_YEARS"] + 1):
            if str(year) not in deploy:
                raise ValueError(f"年度出战!5 缺少第 {year} 年额度")

    shapes = {}
    coord = "相对坐标（x,y；零基）"
    for key, r in indexed(tables, "占地形状", "形状ID", "格数 " + coord).items():
        points = []
        for pair in r.text(coord).split(";"):
            match = re.fullmatch(r"\s*\(\s*([0-9]+)\s*,\s*([0-9]+)\s*\)\s*", pair)
            r.check(coord, match, "无效坐标 " + pair)
            point = list(map(int, match.groups()))
            r.check(coord, point not in points, "重复坐标 " + pair)
            points.append(point)
        r.check("格数", len(points) == r.num("格数", 1), "坐标数量与格数不符")
        r.check(coord, all(min(axis) == 0 for axis in zip(*points)), "坐标未归一化")
        if key == "SQUARE":
            r.check(coord, sorted(points) == [[0, 0], [0, 1], [1, 0], [1, 1]], "核心必须为 2×2 方形")
        if key in {"I", "T", "L", "S"}:
            connected = [points[0]]
            for x, y in connected:
                for point in points:
                    if point not in connected and abs(point[0] - x) + abs(point[1] - y) == 1:
                        connected.append(point)
            r.check(coord, len(connected) == 4 == len(points), "四格形状必须上下左右连通")
        if version == "0.0.3" and key == "RECT_1X2":
            r.check(coord, sorted(points) == [[0, 0], [1, 0]], "小型蓝图必须为 1×2 矩形")
        if version == "0.0.3" and key == "RECT_2X3":
            r.check(coord, sorted(points) == [[0, 0], [0, 1], [1, 0], [1, 1], [2, 0], [2, 1]],
                    "大型怪物蓝图必须为 2×3 矩形")
        shapes[key] = points

    buildings = {}
    if version in {"0.0.1", "0.0.2"}:
        fields = "名称 占地格数 造价 月固定收入 月工作需求 金币/工作点 人口容量 月招募进度 可选形状ID"
        defs = indexed(tables, "建筑", "建筑ID", fields)
        for key, r in defs.items():
            r.check("建筑ID", key != "DIG", "DIG 为挖掘保留 ID")
            area = r.num("占地格数", 1)
            ids = [v.strip() for v in r.text("可选形状ID").split("/")]
            r.check("可选形状ID", len(set(ids)) == len(ids), "可选形状重复")
            for shape in ids:
                r.check("可选形状ID", shape in shapes, "未知形状 " + shape)
                r.check("占地格数", area == len(shapes[shape]), "形状面积不符 " + shape)
            if key in ("MINE", "DEN", "RECRUIT"):
                r.check("可选形状ID", set(ids) == {"SQUARE", "I", "T", "L", "S"}, "需提供完整的五种四格形状")
            elif key in ("CORE", "DEN_L"):
                r.check("可选形状ID", ids == (["SQUARE"] if key == "CORE" else ["DEN8"]), "固定建筑形状无效")
            buildings[key] = dict(name=r.text("名称"), area=area, cost=r.num("造价"),
                                  work=0 if key == "CORE" else area * g["BUILD_WORK"],
                                  income=r.num("月固定收入"), labor=r.num("月工作需求"),
                                  yield_per_work=r.num("金币/工作点"), capacity=r.num("人口容量"),
                                  recruit=r.num("月招募进度"), shapes=ids)
        for key in ("CORE", "MINE", "DEN", "DEN_L", "RECRUIT"):
            if key not in buildings:
                raise ValueError(f"建筑!5 缺少 {key}")
    else:
        fields = "名称 占地格数 造价 施工量 月固定收入 月工作需求 金币/工作点 可选形状ID"
        defs = indexed(tables, "建筑", "建筑ID", fields)
        for key, r in defs.items():
            r.check("建筑ID", key != "DIG", "DIG 为挖掘保留 ID")
            area = r.num("占地格数", 1)
            ids = [v.strip() for v in r.text("可选形状ID").split("/")]
            r.check("可选形状ID", len(set(ids)) == len(ids), "可选形状重复")
            for shape in ids:
                r.check("可选形状ID", shape in shapes, "未知形状 " + shape)
                r.check("占地格数", area == len(shapes[shape]), "形状面积不符 " + shape)
            if key == "CORE":
                r.check("可选形状ID", ids == ["SQUARE"], "核心必须为固定 SQUARE")
            elif key == "MINE":
                r.check("可选形状ID", set(ids) == {"SQUARE", "I", "T", "L", "S"}, "金矿需提供完整的五种四格形状")
            work = r.num("施工量", 0 if key == "CORE" else 1)
            buildings[key] = dict(
                name=r.text("名称"), area=area, cost=r.num("造价"), work=work,
                income=r.num("月固定收入"), labor=r.num("月工作需求"),
                yield_per_work=r.num("金币/工作点"), shapes=ids,
            )
        for key in ("CORE", "MINE"):
            if key not in buildings:
                raise ValueError(f"建筑!5 缺少 {key}")

    for axis, dim, index in [("X", "W", 0), ("Y", "H", 1)]:
        start = g["START_DUG_" + axis]
        end = start + g["START_DUG_" + dim]
        params["START_DUG_" + dim].check("数值", end <= g["MAP_" + dim], "初始区域越界")
        core = "CORE_" + axis
        for point in shapes[buildings["CORE"]["shapes"][0]]:
            params[core].check("数值", start <= g[core] + point[index] < end, "核心超出已挖区域")

    combat = "名称 生命HP 攻击 护甲 攻击间隔ms"
    valid_abilities = ABILITIES_V003 if version == "0.0.3" else ABILITIES_V002

    def stats(r):
        ability = r.value("ability")
        if ability:
            ability = r.text("ability")
            r.check("ability", version != "0.0.1", "v0.0.1 不支持 ability")
            r.check("ability", ability in valid_abilities, f"未知 ability {ability}")
        attack = r.num("攻击", 0 if version == "0.0.1" or ability == "corrode" else 1)
        if ability == "corrode":
            r.check("攻击", attack == 0, "corrode 只移除护甲，攻击必须为零")
        values = dict(name=r.text("名称"), hp=r.num("生命HP", 1), attack=attack,
                      armor=r.num("护甲"), interval_ms=r.num("攻击间隔ms", 1))
        if version != "0.0.1":
            r.check("攻击间隔ms", values["interval_ms"] % 100 == 0, "攻击间隔必须是 100ms 的整数倍")
        if ability:
            values["ability"] = ability
        if ability in MULTI_TARGET:
            values["target_count"] = r.num("target_count", 2)
        elif r.value("target_count"):
            r.check("target_count", False, "仅多目标攻击可填写 target_count")
        if ability in EFFECT_ABILITIES:
            values["effect"] = r.num("effect", 1)
            if ability == "stun":
                r.check("effect", values["effect"] % 100 == 0, "眩晕时长必须是 100ms 的整数倍")
        elif r.value("effect"):
            r.check("effect", False, "仅 corrode / stun / front_armor_break / priority_armor_le 可填写 effect")
        return values

    monsters = {}
    if version in {"0.0.1", "0.0.2"}:
        fields = combat + " 人口占用 指挥占用 招募金币 招募进度"
        for key, r in indexed(tables, "怪物", "单位ID", fields, optional=UNIT_FIELDS).items():
            r.check("单位ID", key not in buildings, "单位与建筑 ID 冲突")
            pop = r.num("人口占用", 1)
            monsters[key] = dict(**stats(r), population=pop, command=r.num("指挥占用", 1),
                                 cost=r.num("招募金币"), recruit=r.num("招募进度", 1),
                                 labor=g["WORK_PER_MONSTER"], maintenance=pop * g["MAINT_RATE"])
    else:
        fields = combat + " 人口占用"
        for key, r in indexed(tables, "怪物", "单位ID", fields, optional=UNIT_FIELDS).items():
            r.check("单位ID", key not in buildings, "单位与建筑 ID 冲突")
            pop = r.num("人口占用", 1)
            monsters[key] = dict(**stats(r), population=pop, labor=g["WORK_PER_MONSTER"],
                                 maintenance=pop * g["MAINT_RATE"])

    heroes = {k: stats(r) for k, r in indexed(tables, "勇者", "单位ID", combat, optional=UNIT_FIELDS).items()}

    wave_pools = {}
    wave_ids = {}
    wave_rows = {}
    pooled = version != "0.0.1"
    fields = "年份 站位 勇者ID"
    if pooled:
        fields += " 波次ID 阵容名称"
    for r in rows(tables, "年度入侵", fields):
        year, pos, hero = r.num("年份", 1), r.num("站位", 1), r.text("勇者ID")
        r.check("年份", year <= g["WIN_YEARS"], "超过结局年份")
        r.check("勇者ID", hero in heroes, "未知勇者 " + hero)
        key = r.text("波次ID") if pooled else f"Y{year}"
        name = r.text("阵容名称") if pooled else ""
        if pooled:
            r.check("波次ID", re.fullmatch(r"[A-Z][A-Z0-9_]*", key), "阵容 ID 格式无效")
            r.check("波次ID", wave_ids.setdefault(key, year) == year, "阵容 ID 不可跨年复用")
        wave = wave_pools.setdefault(str(year), {}).setdefault(key, {"name": name, "slots": {}})
        if pooled:
            r.check("阵容名称", wave["name"] == name, "同一阵容 ID 的名称不一致")
        slots = wave["slots"]
        r.check("站位", pos not in slots, "重复站位")
        slots[pos] = hero
        wave_rows[key, pos] = r
    waves = {}
    for year in range(1, g["WIN_YEARS"] + 1):
        year_key = str(year)
        if year_key not in wave_pools:
            raise ValueError(f"年度入侵!5 缺少第 {year} 年阵容")
        entries = []
        for key, wave in sorted(wave_pools[year_key].items()):
            slots = wave["slots"]
            for expected, pos in enumerate(sorted(slots), start=1):
                wave_rows[key, pos].check("站位", expected == pos, f"{key} 缺少站位 {expected}")
            entries.append(dict(id=key, name=wave["name"], heroes=[slots[i] for i in sorted(slots)]))
        wave_pools[year_key] = entries
        waves[year_key] = entries[0]["heroes"]

    initial = {}
    population = 0
    for key, r in indexed(tables, "初始阵容", "定义ID", "实例类型 数量", ["CORE"]).items():
        qty = r.num("数量", 1)
        if r.text("实例类型") == "建筑":
            r.check("定义ID", key == "CORE", "当前只支持初始核心")
            r.check("数量", qty == 1, "必须恰好一个核心")
        else:
            r.check("实例类型", r.text("实例类型") == "怪物", "未知实例类型")
            r.check("定义ID", key in monsters, "未知怪物 " + key)
            population += monsters[key]["population"] * qty
            if version in {"0.0.1", "0.0.2"}:
                r.check("数量", population <= buildings["CORE"]["capacity"], "初始人口超过核心容量")
        initial[key] = qty

    config = dict(version=version, globals=g, buildings=buildings, shapes=shapes,
                  monsters=monsters, heroes=heroes, waves=waves, initial=initial)
    if pooled:
        config["wave_pools"] = wave_pools
    if deploy:
        config["deploy"] = deploy

    if version == "0.0.3":
        # 1) Monster blueprints (12 regular + 5 small).
        blueprints = {}
        pool_counts = {"Y1": 0, "Y2_3": 0, "SMALL": 0}
        bp_fields = "名称 池 造价 形状ID 施工量 完工出兵"
        for key, r in indexed(tables, "怪物蓝图", "蓝图ID", bp_fields).items():
            r.check("蓝图ID", key not in buildings and key != "DIG", "蓝图 ID 与建筑冲突")
            pool = r.text("池")
            r.check("池", pool in pool_counts, f"未知蓝图池 {pool}")
            pool_counts[pool] += 1
            shape = r.text("形状ID")
            r.check("形状ID", shape in shapes, "未知形状 " + shape)
            if pool == "SMALL":
                r.check("形状ID", shape == "RECT_1X2", "小型蓝图必须使用 RECT_1X2")
            else:
                r.check("形状ID", shape in {"SQUARE", "RECT_2X3"}, "年度蓝图仅支持 SQUARE 或 RECT_2X3")
            grants = parse_unit_spec(r, "完工出兵", monsters)
            blueprints[key] = dict(
                name=r.text("名称"), pool=pool, cost=r.num("造价", 0),
                shape=shape, area=len(shapes[shape]), work=r.num("施工量", 1),
                grants=grants,
            )
        if pool_counts != {"Y1": 4, "Y2_3": 8, "SMALL": 5}:
            raise ValueError(f"怪物蓝图!5 蓝图池数量异常：{pool_counts}")
        config["blueprints"] = blueprints

        # 2) Camp-exclusive monsters.
        camp_monsters = {}
        for key, r in indexed(tables, "营地怪物", "单位ID", combat, optional=UNIT_FIELDS).items():
            r.check("单位ID", key not in monsters and key not in heroes, "营地怪物 ID 与其他单位冲突")
            camp_monsters[key] = stats(r)
        config["camp_monsters"] = camp_monsters

        # 3) All 30 relics with fixed global order 1..30.
        relics = {}
        order_map = {}
        relic_pool_counts = {pool: 0 for pool in RELIC_POOLS}
        relic_fields = "编号 名称 来源池 效果说明"
        relic_opt = ("参数1", "参数2", "参数3")
        for key, r in indexed(tables, "遗物", "遗物ID", relic_fields, optional=relic_opt).items():
            order = r.num("编号", 1)
            r.check("编号", order not in order_map, f"重复遗物编号 {order}")
            pool = r.text("来源池")
            r.check("来源池", pool in RELIC_POOLS, f"未知遗物来源池 {pool}")
            relic_pool_counts[pool] += 1
            order_map[order] = key
            params_list = []
            for pfield in relic_opt:
                val = r.opt_num(pfield, 0)
                if val is not None:
                    params_list.append(val)
            relics[key] = dict(
                order=order, name=r.text("名称"), pool=pool,
                params=params_list, desc=r.text("效果说明"),
            )
        if sorted(order_map) != list(range(1, 31)):
            raise ValueError("遗物!5 编号必须连续覆盖 1 至 30")
        if relic_pool_counts != RELIC_POOLS:
            raise ValueError(f"遗物!5 各池数量不符：{relic_pool_counts}")
        config["relics"] = relics
        config["relic_order"] = [order_map[i] for i in range(1, 31)]

        # 4) Ruins (6) and Ancient Camps (9).
        ruins = {}
        camps = {}
        camp_tiers = {1: 0, 2: 0, 3: 0}
        ev_fields = "类型 档位 名称 绑定遗物ID"
        for key, r in indexed(tables, "地城事件", "事件ID", ev_fields, optional=("守军配置",)).items():
            kind = r.text("类型")
            r.check("类型", kind in {"RUIN", "CAMP"}, f"未知事件类型 {kind}")
            tier = r.num("档位", 0)
            relic_id = r.text("绑定遗物ID")
            r.check("绑定遗物ID", relic_id in relics, f"未知遗物 {relic_id}")
            if kind == "RUIN":
                r.check("档位", tier == 0, "遗迹档位必须为 0")
                r.check("绑定遗物ID", relics[relic_id]["pool"] == "RUIN", "遗迹必须绑定 RUIN 池遗物")
                r.check("守军配置", not r.value("守军配置"), "遗迹不可填写守军配置")
                ruins[key] = dict(name=r.text("名称"), relic=relic_id)
            else:
                r.check("档位", tier in camp_tiers, "营地档位必须为 1、2 或 3")
                r.check("绑定遗物ID", relics[relic_id]["pool"] == f"CAMP_{tier}",
                        f"第 {tier} 档营地必须绑定 CAMP_{tier} 遗物")
                camp_tiers[tier] += 1
                garrison_spec = parse_unit_spec(r, "守军配置", camp_monsters)
                garrison = []
                for entry in garrison_spec:
                    garrison.extend([entry["type"]] * entry["count"])
                camps[key] = dict(name=r.text("名称"), tier=tier, relic=relic_id, garrison=garrison)
        if len(ruins) != 6:
            raise ValueError(f"地城事件!5 遗迹数量必须为 6，当前为 {len(ruins)}")
        if camp_tiers != {1: 3, 2: 3, 3: 3}:
            raise ValueError(f"地城事件!5 各档营地数量必须各为 3，当前为 {camp_tiers}")
        config["ruins"] = ruins
        config["camps"] = camps

    config["digest"] = hashlib.sha256(json.dumps(config, sort_keys=True).encode()).hexdigest()
    return config


def export(source=SOURCE, output=OUTPUT):
    data = convert(read_tables(source))
    content = (json.dumps(data, ensure_ascii=False, indent=2) + "\n").encode()
    if output.exists() and output.read_bytes() == content:
        return
    output.parent.mkdir(exist_ok=True, parents=True)
    with NamedTemporaryFile(dir=output.parent, delete=False) as f:
        temp = Path(f.name)
    try:
        temp.write_bytes(content)
        temp.replace(output)
    finally:
        temp.unlink(missing_ok=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, nargs="?", default=None, help="source .xlsx workbook")
    parser.add_argument("--output", type=Path, default=None, help="destination .json file")
    parser.add_argument("--v002", action="store_true", help="export the legacy v0.0.2 workbook")
    args = parser.parse_args()
    source = args.source or (SOURCE_V002 if args.v002 else SOURCE)
    output = args.output or OUTPUT
    try:
        export(source, output)
    except (ValueError, OSError, BadZipFile, ET.ParseError, KeyError, IndexError) as error:
        sys.exit(f"配置导出失败：{error}")
    print(f"OK: {output}")
