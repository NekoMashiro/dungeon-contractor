"""Build a 100-seed SVG contact sheet for the v0.0.3 mine-map proposal."""
import argparse
from collections import defaultdict
from functools import cache
import heapq
from itertools import combinations
import json
from pathlib import Path
import random

ROOT = Path(__file__).resolve().parents[1]
RULES = json.loads((ROOT / "game/data/rules.json").read_text(encoding="utf-8"))
SHAPES = RULES["buildings"]["MINE"]["shapes"]
START = {(x, y) for x in range(16, 24) for y in range(16, 24)}
CORE = {(x, y) for x in (19, 20) for y in (19, 20)}
COLORS = {
    "松土": "#825332", "硬岩": "#81858e", "黑曜石": "#000000",
    "空洞": "#d6c6aa", "起步区": "#579f91", "核心": "#b65565",
    "金砂": "#eac047", "起步矿床": "#ef941a",
    "6格矿床": "#ffb23a", "7格矿床": "#ffe17a",
}


def adjacent(cell):
    x, y = cell
    return ((x-1, y), (x+1, y), (x, y-1), (x, y+1))


def rotate(cell, turns, edge=39):
    x, y = cell
    for _ in range(turns):
        x, y = edge-y, x
    return x, y


@cache
def footprints(shape, width, height):
    variants = set()
    for mirror in (-1, 1):
        for turns in range(4):
            cells = [rotate((x*mirror, y), turns, 0) for x, y in RULES["shapes"][shape]]
            left, top = min(x for x, _ in cells), min(y for _, y in cells)
            variants.add(tuple(sorted((x-left, y-top) for x, y in cells)))
    return tuple(
        frozenset((x+dx, y+dy) for dx, dy in form)
        for form in sorted(variants)
        for y in range(height - max(dy for _, dy in form))
        for x in range(width - max(dx for dx, _ in form))
    )


@cache
def opening_catalog():
    by_triple = defaultdict(lambda: defaultdict(list))
    for shape in SHAPES:
        for local in footprints(shape, 8, 8):
            cells = frozenset((x+16, y+16) for x, y in local)
            if cells.isdisjoint(CORE):
                for triple in combinations(sorted(cells), 3):
                    by_triple[triple][shape].append(cells)
    stations = tuple(frozenset((x+16, y+16) for x, y in local)
                     for local in footprints("SQUARE", 8, 8))
    return list(by_triple.items()), stations


def roads_and_exit(occupied):
    free = START - CORE - occupied
    roads = {n for cell in CORE for n in adjacent(cell) if n in free}
    queue = list(roads)
    for cell in queue:
        for n in adjacent(cell):
            if n in free and n not in roads:
                queue.append(n)
                roads.add(n)
    return roads, {n for cell in roads for n in adjacent(cell) if n not in START}


def opening_plan(first, second, stations, blueprints):
    for a in first:
        for shape in blueprints:
            for b in second.get(shape, ()):
                if a & b:
                    continue
                for station in stations:
                    if station & (a | b | CORE):
                        continue
                    roads, exits = roads_and_exit(a | b | station)
                    if exits and all(any(n in roads for cell in part for n in adjacent(cell))
                                     for part in (a, b, station)):
                        return exits
    return set()


def opening(rng):
    triples, stations = opening_catalog()
    universal = [(cells, shapes) for cells, shapes in triples if len(shapes) >= 3]
    for _ in range(1000):
        first, options = rng.choice(universal)
        blueprints = tuple(sorted(rng.sample(sorted(options), 3)))
        second, second_options = rng.choice(triples)
        if set(first) & set(second):
            continue
        exits = [opening_plan(options[shape], second_options, stations, blueprints)
                 for shape in blueprints]
        if all(exits):
            common = set.intersection(*exits)
            if common:
                return blueprints, set(first) | set(second), common
    raise RuntimeError("No valid starting placement found")


@cache
def outer_templates(blueprints, size, entrance_row):
    layouts = defaultdict(set)
    room = {(x, y) for x in range(4) for y in range(8)}
    entrance = (0, entrance_row)
    for shape in blueprints:
        reachable_footprints = []
        for cells in footprints(shape, 4, 8):
            if entrance in cells:
                continue
            reached = {entrance}
            queue = [entrance]
            for cell in queue:
                for neighbor in adjacent(cell):
                    if neighbor in room and neighbor not in cells and neighbor not in reached:
                        reached.add(neighbor)
                        queue.append(neighbor)
            if any(neighbor in reached for cell in cells for neighbor in adjacent(cell)):
                reachable_footprints.append(cells)
        for a, b in combinations(reachable_footprints, 2):
            ore = a | b
            if len(ore) == size:
                layouts[tuple(sorted(ore))].add(shape)
    return tuple(sorted(ore for ore, shapes in layouts.items() if len(shapes) >= 2))


def distances(terrain, sources, weighted=False):
    costs = {cell: 0 for cell in sources}
    queue = [(0, cell) for cell in sources]
    heapq.heapify(queue)
    while queue:
        cost, cell = heapq.heappop(queue)
        if cost != costs[cell]:
            continue
        for n in adjacent(cell):
            kind = terrain.get(n)
            if kind is None or kind in {"黑曜石", "核心"}:
                continue
            step = 0 if kind in {"空洞", "起步区"} else 1
            if weighted and kind == "硬岩":
                step = 2
            if cost + step < costs.get(n, float("inf")):
                costs[n] = cost + step
                heapq.heappush(queue, (cost + step, n))
    return costs


def generate(seed):
    rng = random.Random(seed)
    blueprints, starter_ore, exits = opening(rng)
    for _ in range(1000):
        terrain = {}
        for y in range(40):
            for x in range(40):
                cell = (x, y)
                edge = max(abs(x-19.5), abs(y-19.5))
                roll = rng.random()
                terrain[cell] = (
                    "核心" if cell in CORE else "起步区" if cell in START else
                    "黑曜石" if edge > 8 and roll < .09 else
                    "硬岩" if edge > 5 and roll < .31 else "松土")
        caves = []
        ore = dict.fromkeys(starter_ore, "起步矿床")
        for index, (turns, size) in enumerate(zip(rng.sample(range(4), 2), rng.sample([6, 7], 2))):
            depth = rng.randint(8, 10) if index == 0 else rng.randint(10, 12)
            left, top = 24 + depth, rng.randint(15, 18)
            cave = {rotate((left+x, top+y), turns) for x in range(4) for y in range(8)}
            terrain.update(dict.fromkeys(cave, "空洞"))
            caves.append(cave)
            row = rng.randint(max(16, top), min(23, top + 7))
            for x, y in rng.choice(outer_templates(blueprints, size, row - top)):
                ore[rotate((left+x, top+y), turns)] = f"{size}格矿床"
            for x in range(24, left):
                terrain[rotate((x, row), turns)] = "硬岩" if x > 25 and rng.random() < .25 else "松土"
        digs = distances(terrain, START - CORE)
        lengths = [min(digs.get(cell, float("inf")) for cell in cave) for cave in caves]
        if not (8 <= lengths[0] <= 10 and 10 <= lengths[1] <= 14):
            continue
        exterior = {cell: kind for cell, kind in terrain.items() if cell not in START}
        usable_exits = {cell for cell in exits if exterior.get(cell) in {"松土", "硬岩"}}
        # Put a zero-cost frontier just inside each valid exit, without opening
        # the other sides of the starting area to the path finder.
        frontier = {n for cell in usable_exits for n in adjacent(cell) if n in START}
        for cell in frontier:
            exterior[cell] = "起步区"
        exterior = {cell: kind for cell, kind in exterior.items()
                    if cell not in {n for start in frontier for n in adjacent(start)
                                    if n not in START and n not in usable_exits}}
        work = distances(exterior, frontier, weighted=True)
        nearest = min(work.get(cell, float("inf")) for cell in caves[0])
        if nearest > 12 or not any(cell in work for cell in caves[1]):
            continue
        near = sorted(cell for cell, kind in terrain.items() if kind == "松土" and digs.get(cell) == 1)
        regional = sorted(cell for cell, kind in terrain.items() if kind == "松土" and 3 <= digs.get(cell, 0) <= 13)
        sand = set(rng.sample(near, 2) + rng.sample(regional, 9))
        return terrain, ore, sand, blueprints, lengths, nearest
    raise RuntimeError(f"No valid cave routes for seed {seed}")


def svg(maps):
    columns = min(10, len(maps))
    width = max(750, columns * 218 + 20)
    height = ((len(maps) + columns - 1) // columns) * 227 + 103
    yield f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">'
    yield '<rect width="100%" height="100%" fill="#222127"/>'
    yield '<g font-family="Microsoft YaHei, sans-serif" fill="#fff5e6">'
    yield '<text x="20" y="32" font-size="23">地城承包商 · v0.0.3 矿床生成原型</text>'
    for index, (label, color) in enumerate(COLORS.items()):
        x, y = 22 + index % 6 * 117, 51 + index // 6 * 21
        yield f'<rect x="{x}" y="{y}" width="12" height="12" fill="{color}" stroke="#b7a993" stroke-width=".5"/>'
        yield f'<text x="{x+17}" y="{y+11}" font-size="12">{label}</text>'
    for index, (seed, data) in enumerate(maps):
        terrain, ore, sand, blueprints, digs, work = data
        x, y = 19 + index % columns * 218, 102 + index // columns * 227
        yield f'<g transform="translate({x},{y})">'
        yield f'<text y="11" font-size="11">#{seed} · {"/".join(blueprints)} · {digs[0]}/{digs[1]} 格 · 近矿 {work} 工</text>'
        yield '<g transform="translate(0,17)" shape-rendering="crispEdges">'
        batches = defaultdict(list)
        for (tx, ty), kind in terrain.items():
            batches[kind].append(f"M{tx*5} {ty*5}h5v5h-5z")
        for kind, segments in batches.items():
            yield f'<path fill="{COLORS[kind]}" d="{"".join(segments)}"/>'
        for (tx, ty), kind in sorted(ore.items()):
            yield f'<rect x="{tx*5+.5}" y="{ty*5+.5}" width="4" height="4" fill="{COLORS[kind]}" stroke="#75491b" stroke-width=".5"/>'
        for tx, ty in sorted(sand):
            yield f'<rect x="{tx*5+1.5}" y="{ty*5+1.5}" width="2" height="2" fill="{COLORS["金砂"]}"/>'
        yield '<rect x="80" y="80" width="40" height="40" fill="none" stroke="#cdf4ce" stroke-width="1"/>'
        yield '</g></g>'
    yield '</g></svg>'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--count", type=int, default=100)
    parser.add_argument("--output", type=Path, default=ROOT / "doc/0.0.3/矿床生成样张.svg")
    args = parser.parse_args()
    if args.count < 1:
        parser.error("--count must be positive")
    maps = [(seed, generate(seed)) for seed in range(args.seed, args.seed + args.count)]
    args.output.write_text("\n".join(svg(maps)) + "\n", encoding="utf-8")
    print(f"{len(maps)} maps; blueprint groups: {sorted({data[3] for _, data in maps})}")
    print(f"Nearest cave work: {min(data[5] for _, data in maps)}..{max(data[5] for _, data in maps)}")


if __name__ == "__main__":
    main()
