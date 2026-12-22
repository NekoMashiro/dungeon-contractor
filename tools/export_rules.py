"""Build game/data/rules.json from the v0.0.1 workbook (Python 3.11, stdlib)."""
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
SOURCE = ROOT / "doc/地下城_Demo_v0.0.1_数值表.xlsx"
OUTPUT = ROOT / "game/data/rules.json"
NS = "{http://schemas.openxmlformats.org/spreadsheetml/2006/main}"
RID = "{http://schemas.openxmlformats.org/officeDocument/2006/relationships}id"


@dataclass
class Row:
    sheet: str
    number: int
    columns: dict
    data: dict

    def check(self, field, condition, message):
        if not condition:
            raise ValueError(f"{self.sheet}!{self.columns[field]}{self.number} {message}")

    def text(self, field):
        value = self.data.get(self.columns[field], "")
        self.check(field, value, f"{field} 不能为空")
        self.check(field, not value.startswith("="), f"{field} 请填写静态值")
        return value

    def num(self, field, minimum=0):
        value = self.text(field)
        self.check(field, re.fullmatch(r"[0-9]+(?:\.0+)?", value), f"{field} 应为整数")
        number = int(value.split(".")[0])
        self.check(field, number >= minimum, f"{field} 不得小于 {minimum}")
        return number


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
            if name not in ("全局参数", "建筑", "占地形状", "怪物", "勇者", "年度入侵", "初始阵容"):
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
                    if value.strip():
                        cells[c.get("r").rstrip("0123456789")] = value.strip()
                if cells:
                    table[n] = cells
    return tables


def rows(tables, name, fields):
    if name not in tables:
        raise ValueError(f"缺少工作表 {name}")
    cells = tables[name]
    header = cells.get(5, {})
    for field in fields.split():
        if list(header.values()).count(field) != 1:
            raise ValueError(f"{name}!5 缺少或重复字段 {field}")
    columns = {label: col for col, label in header.items()}
    for n, data in cells.items():
        if n > 5:
            yield Row(name, n, columns, data)


def indexed(tables, name, field, fields, required=()):
    result = {}
    for row in rows(tables, name, field + " " + fields):
        key = row.text(field)
        row.check(field, key not in result, f"重复 ID {key}")
        result[key] = row
    for key in required:
        if key not in result:
            raise ValueError(f"{name}!5 缺少 {key}")
    return result


def convert(tables):
    required = ("MAP_W MAP_H START_DUG_X START_DUG_Y START_DUG_W START_DUG_H CORE_X CORE_Y "
                "START_GOLD MONTHS_YEAR WARNING_MONTH WIN_YEARS DIG_GOLD DIG_WORK BUILD_WORK "
                "SQUAD_CAP REFUND_PCT ATTACK_MIN MAINT_RATE WORK_PER_MONSTER").split()
    params = indexed(tables, "全局参数", "配置ID", "数值", required)
    g = {key: row.num("数值") for key, row in params.items()}
    positive = ("MAP_W MAP_H START_DUG_W START_DUG_H MONTHS_YEAR WARNING_MONTH WIN_YEARS "
                "DIG_WORK BUILD_WORK SQUAD_CAP WORK_PER_MONSTER")
    for key in positive.split():
        params[key].check("数值", g[key] > 0, f"{key} 必须大于零")
    # The concentric terrain bands require the fixed, centered Demo map.
    fixed = dict(MAP_W=24, MAP_H=20, START_DUG_X=9, START_DUG_Y=7,
                 START_DUG_W=6, START_DUG_H=6, CORE_X=11, CORE_Y=9, DIG_WORK=1)
    for key, value in fixed.items():
        params[key].check("数值", g[key] == value, f"本版地质规则要求 {key} 为 {value}")
    params["DIG_GOLD"].check("数值", g["DIG_GOLD"] == 0, "本版仅支持免费挖掘")
    params["WARNING_MONTH"].check("数值", g["WARNING_MONTH"] <= g["MONTHS_YEAR"], "预警月份超出范围")
    params["REFUND_PCT"].check("数值", g["REFUND_PCT"] <= 100, "退款比例不能超过 100%")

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
            # Invalid disconnected footprints may make every generated opening impossible.
            connected = [points[0]]
            for x, y in connected:
                for point in points:
                    if point not in connected and abs(point[0] - x) + abs(point[1] - y) == 1:
                        connected.append(point)
            r.check(coord, len(connected) == 4 == len(points), "四格形状必须上下左右连通")
        shapes[key] = points

    buildings = {}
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

    for axis, dim, index in [("X", "W", 0), ("Y", "H", 1)]:
        start = g["START_DUG_" + axis]
        end = start + g["START_DUG_" + dim]
        params["START_DUG_" + dim].check("数值", end <= g["MAP_" + dim], "初始区域越界")
        core = "CORE_" + axis
        for point in shapes[buildings["CORE"]["shapes"][0]]:
            params[core].check("数值", start <= g[core] + point[index] < end, "核心超出已挖区域")

    combat = "名称 生命HP 攻击 护甲 攻击间隔ms"

    def stats(r):
        return dict(name=r.text("名称"), hp=r.num("生命HP", 1), attack=r.num("攻击"),
                    armor=r.num("护甲"), interval_ms=r.num("攻击间隔ms", 1))

    monsters = {}
    for key, r in indexed(tables, "怪物", "单位ID", combat + " 人口占用 指挥占用 招募金币 招募进度").items():
        r.check("单位ID", key not in buildings, "单位与建筑 ID 冲突")
        pop = r.num("人口占用", 1)
        monsters[key] = dict(**stats(r), population=pop, command=r.num("指挥占用", 1),
                             cost=r.num("招募金币"), recruit=r.num("招募进度", 1),
                             labor=g["WORK_PER_MONSTER"], maintenance=pop * g["MAINT_RATE"])
    heroes = {k: stats(r) for k, r in indexed(tables, "勇者", "单位ID", combat).items()}
    waves = {}
    wave_rows = {}
    for r in rows(tables, "年度入侵", "年份 站位 勇者ID"):
        year, pos, hero = r.num("年份", 1), r.num("站位", 1), r.text("勇者ID")
        r.check("勇者ID", hero in heroes, "未知勇者 " + hero)
        slots = waves.setdefault(str(year), {})
        r.check("站位", pos not in slots, "重复站位")
        slots[pos] = hero
        wave_rows[str(year), pos] = r
    for year in range(1, g["WIN_YEARS"] + 1):
        if str(year) not in waves:
            raise ValueError(f"年度入侵!5 缺少第 {year} 年阵容")
    for year, slots in waves.items():
        for expected, pos in enumerate(sorted(slots), start=1):
            wave_rows[year, pos].check("站位", expected == pos, f"第 {year} 年缺少站位 {expected}")
        waves[year] = [slots[i] for i in sorted(slots)]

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
            r.check("数量", population <= buildings["CORE"]["capacity"], "初始人口超过核心容量")
        initial[key] = qty
    config = dict(version="0.0.1", globals=g, buildings=buildings, shapes=shapes,
                  monsters=monsters, heroes=heroes, waves=waves, initial=initial)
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
    try:
        export()
    except (ValueError, OSError, BadZipFile, ET.ParseError, KeyError, IndexError) as error:
        sys.exit(f"配置导出失败：{error}")
    print(f"OK: {OUTPUT}")
