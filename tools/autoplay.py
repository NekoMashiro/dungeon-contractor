#!/usr/bin/env python3
"""Fixed-policy autoplay for Dungeon Contractor v0.0.3.

Plays through the headless MCP host with player-visible information only:
new_game, observe, inspect, preview, act, predict. No AI, no debug cheats,
and no hard-coded maps, months, or formations from playtest logs.
"""
from __future__ import annotations

import argparse
import heapq
import json
import os
import socket
import subprocess
import sys
import time
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GAME = ROOT / "game"
HOST_SCRIPT = "res://mcp/host.gd"
RULES_PATH = GAME / "data" / "rules.json"
DEFAULT_PORT = 3013
DEFAULT_SEEDS = list(range(1, 31))

GIFT_PRIORITY = [
    "GIFT_VOUCHER",
    "GIFT_TEMP_LABOR",
    "GIFT_PICKAXE",
    "GIFT_SANATORIUM",
    "GIFT_LOAN",
    "GIFT_COMPASS",
    "GIFT_EXTRA_BP",
]
YEAR1_BLUEPRINTS = ["BP_WORKSHOP", "BP_BONE_PILE"]
FRONTLINE = ("SKELETON", "ORC", "TROLL", "SKELETON_GIANT")
DAMAGE = ("ORC", "TROLL", "BAT_SWARM", "GOBLIN", "SKELETON_GIANT")
DIRS = ((0, -1), (-1, 0), (1, 0), (0, 1))
CAMP_CANDIDATE_BUDGET = 24
DEFENSE_CANDIDATE_BUDGET = 36
MAX_MONTH_ACTIONS = 80
MAX_GAME_STEPS = 4000

# Relic scores are a fixed policy, not a search over hidden pools.
RELIC_FIT = {
    "SHOP_TACTICS": 9,
    "SHOP_ARMOR_WEDGE": 8,
    "SHOP_FIREBALL_TRAP": 8,
    "SHOP_WHETSTONE": 7,
    "SHOP_HASTE_CHARM": 7,
    "SHOP_STEEL_SHIELD": 6,
    "SHOP_DUST_TRAP": 6,
    "SHOP_DULL_CURSE": 6,
    "RUIN_ASH_BATTERY": 9,
    "RUIN_BANISH_SEAL": 8,
    "RUIN_TWIN_MIRROR": 7,
    "RUIN_DEATH_DRUM": 7,
    "RUIN_TERRACOTTA": 6,
    "RUIN_ECHO_BELL": 6,
    "CAMP_BOULDER_TOSS": 8,
    "CAMP_AMBUSH": 7,
    "CAMP_WAR_CRY": 6,
    "CAMP_SHATTER_CANNON": 8,
    "CAMP_DEEP_SLASH": 7,
    "CAMP_ETHEREAL": 6,
    "CAMP_SHELL_CHIME": 7,
    "CAMP_FLESH_SURGE": 6,
    "CAMP_MIASMA": 6,
}


def find_godot() -> str:
    env = os.environ.get("GODOT")
    if env and Path(env).exists():
        return env
    from shutil import which

    found = which("godot")
    if found:
        return found
    for candidate in (
        "/opt/homebrew/bin/godot",
        "/Applications/Godot.app/Contents/MacOS/Godot",
    ):
        if Path(candidate).exists():
            return candidate
    raise SystemExit("找不到 Godot。请设置 GODOT 环境变量。")


class AutoplayError(RuntimeError):
    pass


class GameHost:
    def __init__(self, port: int) -> None:
        self.port = port
        self.proc = None
        self.sock = None
        self._buf = b""
        self._next_id = 1
        self._log_file = None

    def start(self) -> None:
        if self.sock is not None:
            return
        log_path = ROOT / "tmp" / "autoplay_host.log"
        log_path.parent.mkdir(parents=True, exist_ok=True)
        self._log_file = open(log_path, "ab")
        cmd = [
            find_godot(),
            "--headless",
            "--path", str(GAME),
            "--log-file", str(log_path.with_name("autoplay_host_godot.log")),
            "--script", HOST_SCRIPT,
            "--",
            "--port=%d" % self.port,
            "--no-debug",
        ]
        self.proc = subprocess.Popen(cmd, cwd=str(ROOT), stdout=self._log_file, stderr=self._log_file)
        deadline = time.time() + 25
        last_error = None
        while time.time() < deadline:
            if self.proc.poll() is not None:
                raise RuntimeError("Godot MCP host 已退出，日志见 tmp/autoplay_host.log")
            try:
                sock = socket.create_connection(("127.0.0.1", self.port), timeout=0.4)
                sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
                sock.settimeout(60)
                self.sock = sock
                self.call("ping")
                return
            except OSError as error:
                last_error = error
                time.sleep(0.15)
        raise RuntimeError("无法连接 Godot MCP host: %s" % last_error)

    def close(self) -> None:
        if self.sock is not None:
            try:
                self.sock.close()
            except OSError:
                pass
            self.sock = None
        if self.proc is not None and self.proc.poll() is None:
            self.proc.terminate()
            try:
                self.proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                self.proc.kill()
        self.proc = None
        if self._log_file is not None:
            self._log_file.close()
            self._log_file = None

    def call(self, method: str, params: dict | None = None):
        self.start()
        req_id = self._next_id
        self._next_id += 1
        payload = json.dumps({"id": req_id, "method": method, "params": params or {}}, ensure_ascii=False)
        assert self.sock is not None
        self.sock.sendall((payload + "\n").encode("utf-8"))
        while True:
            line = self._readline()
            data = json.loads(line)
            if data.get("id") == req_id:
                if not data.get("ok"):
                    raise AutoplayError(str(data.get("error", "host error")))
                return data.get("result")

    def _readline(self) -> str:
        assert self.sock is not None
        while b"\n" not in self._buf:
            chunk = self.sock.recv(65536)
            if not chunk:
                raise AutoplayError("Godot MCP host 连接已断开")
            self._buf += chunk
        line, self._buf = self._buf.split(b"\n", 1)
        return line.decode("utf-8")


def cell_key(cell) -> tuple[int, int]:
    return (int(cell[0]), int(cell[1]))


def neighbors(cell: tuple[int, int]):
    x, y = cell
    for dx, dy in DIRS:
        yield (x + dx, y + dy)


def footprint(offsets: list, anchor: tuple[int, int], rotation: int, mirror: bool) -> list[tuple[int, int]]:
    cells = []
    min_x = 10**9
    min_y = 10**9
    for point in offsets:
        x, y = int(point[0]), int(point[1])
        if mirror:
            x = -x
        for _ in range(rotation):
            x, y = -y, x
        cells.append((x, y))
        min_x = min(min_x, x)
        min_y = min(min_y, y)
    ax, ay = anchor
    return [(x - min_x + ax, y - min_y + ay) for x, y in cells]


class Rules:
    def __init__(self, raw: dict) -> None:
        self.raw = raw
        self.shapes = {name: [(int(p[0]), int(p[1])) for p in cells] for name, cells in raw["shapes"].items()}
        self.monsters = raw["monsters"]
        self.blueprints = raw["blueprints"]
        self.relics = raw["relics"]
        self.globals = raw["globals"]
        self.width = int(self.globals["MAP_W"])
        self.height = int(self.globals["MAP_H"])

    def pop(self, type_id: str) -> int:
        return int(self.monsters[type_id]["population"])

    def labor(self, type_id: str) -> int:
        return int(self.monsters[type_id].get("labor", 1))

    def bp_grants(self, bp_id: str) -> list[tuple[str, int]]:
        return [(str(g["type"]), int(g["count"])) for g in self.blueprints.get(bp_id, {}).get("grants", [])]


class Client:
    def __init__(self, host: GameHost) -> None:
        self.host = host
        self.obs: dict = {}

    def new_game(self, seed: int) -> dict:
        self.obs = self.host.call("new_game", {"seed": seed})
        return self.obs

    def observe(self) -> dict:
        self.obs = self.host.call("observe")
        return self.obs

    def inspect(self, kind: str, **kwargs) -> dict:
        params = {"kind": kind}
        params.update(kwargs)
        return self.host.call("inspect", params)

    def preview(self, command: dict) -> dict:
        return self.host.call("preview", {"command": command})

    def act(self, command: dict) -> dict:
        result = self.host.call("dispatch", {"command": command})
        if result.get("observation"):
            self.obs = result["observation"]
        return result

    def predict(self, site_id: str | None = None) -> dict:
        params = {}
        if site_id:
            params["site_id"] = site_id
        return self.host.call("predict", params)

    def must(self, command: dict) -> dict:
        result = self.act(command)
        if not result.get("ok"):
            raise AutoplayError("%s failed: %s" % (command.get("op"), result.get("reason")))
        return result


class Snapshot:
    def __init__(self, client: Client, rules: Rules) -> None:
        self.client = client
        self.rules = rules
        self.obs: dict = {}
        self.terrain: list[str] = []
        self.dug: set[tuple[int, int]] = set()
        self.ore: dict[tuple[int, int], dict] = {}
        self.sites: list[dict] = []
        self.buildings: list[dict] = []
        self.occupied: set[tuple[int, int]] = set()
        self.site_cells: set[tuple[int, int]] = set()
        self.queued_digs: set[tuple[int, int]] = set()
        self.roads: set[tuple[int, int]] = set()
        self.forecast: dict = {}
        self._building_cells: dict[int, list[tuple[int, int]]] = {}
        self._reserved: set[tuple[int, int]] = set()

    def refresh(self) -> None:
        self.sync()

    def sync(self) -> None:
        if not self.client.obs:
            self.client.observe()
        self.obs = self.client.obs
        mapped = self.obs.get("map") or {}
        if not self.terrain:
            detailed = self.client.inspect("map")
            self.terrain = list(detailed.get("terrain") or [])
            if not mapped:
                mapped = detailed
        self.dug = {cell_key(c) for c in mapped.get("dug") or []}
        self.ore = {cell_key(row["at"]): row for row in mapped.get("ore") or []}
        self.sites = list(mapped.get("sites") or [])
        self.site_cells = set()
        for site in self.sites:
            ax, ay = cell_key(site["at"])
            for cell in ((ax, ay), (ax + 1, ay), (ax, ay + 1), (ax + 1, ay + 1)):
                self.site_cells.add(cell)
        live_ids = set()
        self.buildings = []
        self.occupied = set()
        for building in self.obs.get("buildings") or []:
            bid = int(building["id"])
            live_ids.add(bid)
            if bid not in self._building_cells:
                detail = self.client.inspect("building", id=bid)
                self._building_cells[bid] = [cell_key(c) for c in detail.get("cells") or []]
            cells = list(self._building_cells[bid])
            row = dict(building)
            row["cells"] = cells
            self.buildings.append(row)
            self.occupied.update(cells)
        for bid in list(self._building_cells):
            if bid not in live_ids:
                del self._building_cells[bid]
        self._reserved -= self.occupied
        self.occupied.update(self._reserved)
        self.queued_digs = set()
        for order in self.obs.get("orders") or []:
            title = str(order.get("title", ""))
            if title.startswith("挖掘 "):
                parts = title.split(" ", 1)[1].split(",")
                if len(parts) == 2:
                    self.queued_digs.add((int(parts[0]), int(parts[1])))
        self.forecast = {}
        self.roads = self._roads()
        self._mine_cache_key = None
        self._mine_cache = []
        self._bp_cache = {}

    def reserve(self, cells: list[tuple[int, int]]) -> None:
        self._reserved.update(cells)
        self.occupied.update(cells)

    def locally_placeable(self, cells: list[tuple[int, int]]) -> bool:
        if not cells:
            return False
        for cell in cells:
            if not self.in_map(cell) or cell not in self.dug:
                return False
            if cell in self.occupied or cell in self.site_cells or cell in self._reserved:
                return False
            if self.terrain_at(cell) == 0:
                return False
        return self.touches_road(cells)

    def touches_road(self, cells: list[tuple[int, int]]) -> bool:
        occupied_here = set(cells)
        for cell in cells:
            for nxt in neighbors(cell):
                if nxt in self.roads and nxt not in occupied_here:
                    return True
            if cell in self.roads:
                return True
        return False

    def terrain_at(self, cell: tuple[int, int]) -> int:
        x, y = cell
        if x < 0 or y < 0 or x >= self.rules.width or y >= self.rules.height:
            return 0
        if not self.terrain:
            return 1
        return int(self.terrain[y][x])

    def in_map(self, cell: tuple[int, int]) -> bool:
        x, y = cell
        return 0 <= x < self.rules.width and 0 <= y < self.rules.height

    def _roads(self) -> set[tuple[int, int]]:
        free = set(self.dug)
        free -= self.occupied
        core = None
        for building in self.buildings:
            if building.get("name") == "地下城核心" or (
                building.get("cells") and building["cells"][0] == cell_key(self.obs.get("map", {}).get("core", [23, 23]))
            ):
                core = building
                break
        if core is None:
            core_cells = [cell_key(self.obs.get("map", {}).get("core", [23, 23]))]
        else:
            core_cells = list(core["cells"])
        reached = set()
        stack = [c for c in core_cells if c in self.dug]
        for cell in stack:
            reached.add(cell)
        while stack:
            cell = stack.pop()
            for nxt in neighbors(cell):
                if nxt in reached or nxt not in free:
                    continue
                reached.add(nxt)
                stack.append(nxt)
        return reached

    def fightable_units(self) -> list[dict]:
        units = []
        for group in self.obs.get("units") or []:
            status = str(group.get("status", ""))
            if status.startswith("疗养") or status == "不可用":
                continue
            type_id = str(group["type"])
            for uid in group.get("ids") or []:
                units.append({
                    "id": int(uid),
                    "type": type_id,
                    "pop": self.rules.pop(type_id),
                    "labor": self.rules.labor(type_id),
                })
        units.sort(key=lambda u: u["id"])
        return units

    def army_counts(self) -> dict[str, int]:
        counts: dict[str, int] = defaultdict(int)
        for group in self.obs.get("units") or []:
            counts[str(group["type"])] += int(group.get("count", 0))
        return counts

    def owned_relic_ids(self) -> list[str]:
        return [str(r["id"]) for r in self.obs.get("relics") or []]

    def deploy_cap(self) -> int:
        cap = int(self.rules.globals.get("DEPLOY_POP_CAP", 12))
        if "SHOP_TACTICS" in self.owned_relic_ids():
            cap += 1
        return cap

    def gold(self) -> int:
        return int(self.obs.get("gold", 0))

    def labor(self) -> int:
        return int(self.obs.get("labor", 0))

    def year(self) -> int:
        return int(self.obs.get("year", 1))

    def month(self) -> int:
        return int(self.obs.get("month", 1))

    def has_loan(self) -> bool:
        return "GIFT_LOAN" in self.owned_relic_ids()

    def active_mines(self) -> list[dict]:
        return [b for b in self.buildings if "ore" in b and not b.get("depleted")]

    def queued_mine_orders(self) -> int:
        return sum(1 for o in self.obs.get("orders") or [] if str(o.get("title")) == "金矿")

    def pending_blueprints(self) -> list[dict]:
        return [bp for bp in self.obs.get("blueprints") or [] if str(bp.get("status")) == "available"]

    def visible_sites(self) -> list[dict]:
        return [s for s in self.sites if str(s.get("mark")) != "?"]

    def hidden_sites(self) -> list[dict]:
        return [s for s in self.sites if str(s.get("mark")) == "?"]


class Bot:
    def __init__(self, client: Client, rules: Rules, seed: int) -> None:
        self.client = client
        self.rules = rules
        self.seed = seed
        self.snap = Snapshot(client, rules)
        self.decisions: list[dict] = []
        self.relic_sources: dict[str, str] = {}
        self.year_results: dict[str, dict] = {}
        self.camp_attempts: list[dict] = []
        self.steps = 0
        self.final_squad_types: list[str] = []
        self.final_relics: list[str] = []
        self.pre_final_relics: list[dict] = []
        self.reached_year3_defense = False
        self.outcome = "running"
        self.stall_reason = ""

    def log_decision(self, kind: str, choice: str, reason: str) -> None:
        obs = self.snap.obs or self.client.obs
        self.decisions.append({
            "year": int(obs.get("year", 1)),
            "month": int(obs.get("month", 1)),
            "phase": str(obs.get("phase", "")),
            "kind": kind,
            "choice": choice,
            "reason": reason,
        })

    def note_relics(self, source: str) -> None:
        owned = []
        if self.snap.obs:
            owned = self.snap.owned_relic_ids()
        elif self.client.obs:
            owned = [str(r["id"]) for r in self.client.obs.get("relics") or []]
        for relic_id in owned:
            if relic_id not in self.relic_sources:
                self.relic_sources[relic_id] = source

    def play(self) -> dict:
        self.client.new_game(self.seed)
        self.snap.sync()
        while self.steps < MAX_GAME_STEPS:
            self.steps += 1
            phase = str(self.client.obs.get("phase", ""))
            if phase == "pick_gift":
                self._pick_gift()
            elif phase == "pick_blueprints":
                self._pick_blueprints()
            elif phase == "manage":
                self._manage_month()
            elif phase == "prepare":
                self._year_defense()
            elif phase == "report":
                if not self._year_report():
                    break
            else:
                self.outcome = "deadlock"
                self.stall_reason = "未知阶段 %s" % phase
                break
        else:
            self.outcome = "deadlock"
            self.stall_reason = "超过最大步数"
        return self.report()

    def _pick_gift(self) -> None:
        self.snap.sync()
        offers = [str(c["id"]) for c in self.snap.obs.get("choices") or []]
        pick = next((gid for gid in GIFT_PRIORITY if gid in offers), offers[0])
        skipped = [gid for gid in offers if gid != pick]
        self.log_decision("gift", pick, "固定优先级；未选 %s" % "、".join(skipped))
        self.client.must({"op": "pick_gift", "id": pick})
        self.snap.sync()
        self.note_relics("gift")

    def _pick_blueprints(self) -> None:
        self.snap.sync()
        offers = [str(c["id"]) for c in self.snap.obs.get("choices") or []]
        year = self.snap.year()
        if year == 1 and all(bp in offers for bp in YEAR1_BLUEPRINTS):
            picks = list(YEAR1_BLUEPRINTS)
            reason = "首年固定苦工棚+骨头堆"
        else:
            ranked = sorted(offers, key=lambda bp: (-self._blueprint_score(bp), bp))
            picks = ranked[:2]
            reason = "按兵库短板：%s" % "；".join("%s=%d" % (bp, self._blueprint_score(bp)) for bp in ranked)
        self.client.must({"op": "pick_blueprints", "ids": picks})
        self.log_decision("blueprint", ",".join(picks), reason)

    def _blueprint_score(self, bp_id: str) -> int:
        counts = self.snap.army_counts()
        slime = counts.get("SLIME", 0)
        front = sum(counts.get(t, 0) for t in FRONTLINE)
        grants = self.rules.bp_grants(bp_id)
        score = 0
        labor = int(self.rules.blueprints.get(bp_id, {}).get("work", 0))
        for type_id, n in grants:
            if slime < 2 and type_id == "SLIME":
                score += 8 * n
            if front < 5 and type_id in FRONTLINE:
                score += 6 * n
            if type_id in DAMAGE:
                score += 3 * n
            if type_id == "GOBLIN":
                score += 2 * n
            score += self.rules.labor(type_id) * n
        score -= int(self.rules.blueprints.get(bp_id, {}).get("cost", 0)) // 20
        score -= labor // 3
        return score

    def _manage_month(self) -> None:
        actions = 0
        self.snap.sync()
        print(
            "  Y%d M%02d gold=%d labor=%d mines=%d units=%d"
            % (
                self.snap.year(), self.snap.month(), self.snap.gold(), self.snap.labor(),
                len(self.snap.active_mines()), sum(self.snap.army_counts().values()),
            ),
            flush=True,
        )
        start_key = (self.snap.year(), self.snap.month(), int(self.snap.obs.get("revision", 0)))
        self._demolish_depleted()
        actions += 1
        self._build_mines()
        self._build_blueprints()
        self._expand_if_blocked()
        self._assign_labor()
        self._handle_shops()
        self._handle_ruins()
        if self.snap.month() <= int(self.rules.globals.get("CAMP_MAX_MONTH", 10)):
            self._handle_camps()
        self._queue_digs()
        self._assign_labor()
        while actions < MAX_MONTH_ACTIONS:
            actions += 1
            before = int(self.client.obs.get("revision", 0))
            progressed = False
            if self._build_mines():
                progressed = True
            elif self._build_blueprints():
                progressed = True
            elif self._queue_digs():
                progressed = True
            if not progressed:
                break
            if int(self.client.obs.get("revision", 0)) == before:
                break
        self._assign_labor()
        end = self.client.act({"op": "end"})
        if not end.get("ok"):
            self.outcome = "deadlock"
            self.stall_reason = "无法结束月份: %s" % end.get("reason")
            raise AutoplayError(self.stall_reason)
        after = self.client.obs
        if (int(after.get("year", 0)), int(after.get("month", 0))) == start_key[:2] and str(after.get("phase")) == "manage":
            self.outcome = "deadlock"
            self.stall_reason = "月结后仍停在同一经营月"
            raise AutoplayError(self.stall_reason)
        self.snap.sync()
        self.note_relics("ruin")

    def _reserve_gold(self) -> int:
        reserve = 0
        for bp in self.snap.pending_blueprints():
            reserve = max(reserve, int(bp.get("cost", 0)))
        if self.snap.has_loan() and self.snap.year() < 3 and self.snap.month() >= 10:
            reserve += 50
        if self.snap.has_loan() and self.snap.year() >= 2 and self.snap.month() == 1:
            reserve += 10
        return reserve

    def _demolish_depleted(self) -> None:
        self.snap.sync()
        for building in list(self.snap.buildings):
            if building.get("depleted"):
                self.client.act({"op": "demolish", "id": int(building["id"])})
        self.snap.sync()

    def _mine_candidates(self) -> list[dict]:
        cache_key = int(self.snap.obs.get("revision", 0))
        if self.snap._mine_cache_key == cache_key:
            return self.snap._mine_cache
        usable = [cell for cell, row in self.snap.ore.items() if row.get("usable") and int(row.get("rem", 0)) > 0]
        if not usable:
            self.snap._mine_cache_key = cache_key
            self.snap._mine_cache = []
            return []
        shapes = list(self.snap.obs.get("mine_shapes") or [])
        seen = set()
        local = []
        anchors = set()
        for ox, oy in usable:
            for dx in range(-3, 4):
                for dy in range(-3, 4):
                    anchors.add((ox + dx, oy + dy))
        for shape in shapes:
            offsets = self.rules.shapes[shape]
            for anchor in sorted(anchors):
                for mirror in (False, True):
                    for rot in range(4):
                        key = (shape, anchor, rot, mirror)
                        if key in seen:
                            continue
                        seen.add(key)
                        cells = footprint(offsets, anchor, rot, mirror)
                        extractable = sum(int(self.snap.ore[cell].get("rem", 0)) for cell in cells if cell in self.snap.ore)
                        if extractable <= 0 or not self.snap.locally_placeable(cells):
                            continue
                        cmd = {
                            "op": "build", "type": "MINE", "shape": shape,
                            "anchor": [anchor[0], anchor[1]], "rotation": rot, "mirror": mirror,
                        }
                        local.append({"cmd": cmd, "extractable": extractable, "cells": cells})
        local.sort(key=lambda row: (-row["extractable"], row["cmd"]["shape"], row["cmd"]["anchor"][1], row["cmd"]["anchor"][0], row["cmd"]["rotation"], row["cmd"]["mirror"]))
        self.snap._mine_cache_key = cache_key
        self.snap._mine_cache = local
        return local

    def _build_mines(self) -> bool:
        self.snap.sync()
        active = len(self.snap.active_mines()) + self.snap.queued_mine_orders()
        want = 2 if self.snap.year() == 1 else 3
        if active >= want:
            return False
        return self._try_place(self._mine_candidates())

    def _bp_candidates(self, uid: int, shape_name: str) -> list[dict]:
        if uid in self.snap._bp_cache:
            return self.snap._bp_cache[uid]
        offsets = self.rules.shapes[shape_name]
        local = []
        ore_cells = {cell for cell, row in self.snap.ore.items() if int(row.get("rem", 0)) > 0}
        for anchor in sorted(self.snap.dug, key=lambda c: (c[1], c[0])):
            for rot in range(4):
                cells = footprint(offsets, anchor, rot, False)
                if not self.snap.locally_placeable(cells):
                    continue
                covers_ore = sum(1 for cell in cells if cell in ore_cells)
                cmd = {
                    "op": "build", "type": "BLUEPRINT", "blueprint_uid": uid,
                    "anchor": [anchor[0], anchor[1]], "rotation": rot, "mirror": False,
                }
                local.append({"cmd": cmd, "covers_ore": covers_ore, "anchor": anchor, "cells": cells})
        local.sort(key=lambda row: (row["covers_ore"], row["anchor"][1], row["anchor"][0], row["cmd"]["rotation"]))
        self.snap._bp_cache[uid] = local
        return local

    def _bp_has_local_space(self, shape_name: str) -> bool:
        offsets = self.rules.shapes[shape_name]
        for anchor in self.snap.dug:
            for rot in range(4):
                if self.snap.locally_placeable(footprint(offsets, anchor, rot, False)):
                    return True
        return False

    def _shape_for_blueprint(self, bp: dict) -> str:
        bp_id = str(bp.get("id", ""))
        return str(self.rules.blueprints.get(bp_id, {}).get("shape", "SQUARE"))

    def _build_blueprints(self) -> bool:
        self.snap.sync()
        pending = self.snap.pending_blueprints()
        if not pending:
            return False
        pending.sort(key=lambda bp: (
            0 if str(bp.get("id")) == "BP_WORKSHOP" else 1 if str(bp.get("id")) == "BP_BONE_PILE" else 2,
            int(bp.get("cost", 0)),
            str(bp.get("id")),
        ))
        reserve = 0
        built = False
        for bp in pending:
            cost = int(bp.get("cost", 0))
            if self.snap.gold() < cost:
                continue
            if self.snap.gold() - cost < reserve and str(bp.get("id")) not in YEAR1_BLUEPRINTS:
                continue
            uid = int(bp["uid"])
            candidates = self._bp_candidates(uid, self._shape_for_blueprint(bp))
            if self._try_place(candidates):
                built = True
                if self.snap.year() == 1:
                    break
        return built

    def _try_place(self, candidates: list[dict]) -> bool:
        for row in candidates[:8]:
            result = self.client.act(row["cmd"])
            if result.get("ok"):
                self.snap.reserve(row.get("cells") or [])
                self.snap.sync()
                return True
        return False

    def _expand_if_blocked(self) -> None:
        self.snap.sync()
        pending = self.snap.pending_blueprints()
        if not pending:
            return
        need_space = False
        for bp in pending:
            if self.snap.gold() < int(bp.get("cost", 0)):
                continue
            if not self._bp_has_local_space(self._shape_for_blueprint(bp)):
                need_space = True
                break
        if not need_space and self._mine_candidates():
            return
        if not need_space and (self.snap.active_mines() or self.snap.queued_mine_orders()):
            return
        self._dig_local_bay()

    def _dig_local_bay(self) -> bool:
        frontier = []
        for cell in self.snap.roads:
            for nxt in neighbors(cell):
                if not self.snap.in_map(nxt):
                    continue
                if nxt in self.snap.dug or nxt in self.snap.queued_digs or nxt in self.snap.site_cells:
                    continue
                if self.snap.terrain_at(nxt) == 0:
                    continue
                frontier.append(nxt)
        frontier = sorted(set(frontier), key=lambda c: (self.snap.terrain_at(c), abs(c[0] - 23) + abs(c[1] - 23), c[1], c[0]))
        dug_any = self._dig_cells(frontier[:6])
        if dug_any:
            self.snap.sync()
        return dug_any

    def _assign_labor(self) -> None:
        self.snap.sync()
        mines = [b for b in self.snap.buildings if "ore" in b]
        if not mines:
            return
        orders = self.snap.obs.get("orders") or []
        construct_need = 0
        if orders:
            construct_need = 2 if self.snap.labor() >= 4 else 1
        budget = max(0, self.snap.labor() - construct_need)
        mines.sort(key=lambda b: (-int(b.get("ore", 0)), int(b["id"])))
        for building in mines:
            max_labor = int(building.get("max_labor", 0))
            want = 0 if building.get("depleted") else min(3, max_labor, budget)
            budget -= want
            if int(building.get("labor_target", 0)) != want:
                self.client.act({"op": "set_labor", "id": int(building["id"]), "labor": want})
        self.snap.sync()

    def _site_detail(self, site_id: str) -> dict:
        return self.client.inspect("site", id=site_id)

    def _relic_score(self, relic_id: str) -> int:
        score = int(RELIC_FIT.get(relic_id, 4))
        counts = self.snap.army_counts()
        if relic_id == "SHOP_TACTICS" and sum(self.rules.pop(t) * n for t, n in counts.items()) >= 12:
            score += 3
        if relic_id in ("SHOP_ARMOR_WEDGE", "RUIN_ASH_BATTERY", "CAMP_SHATTER_CANNON") and counts.get("SLIME", 0) == 0:
            score += 2
        if self.snap.month() >= 8:
            score += 1
        return score

    def _handle_shops(self) -> None:
        self.snap.sync()
        for site in self.snap.visible_sites():
            if str(site.get("kind")) != "SHOP" or not site.get("connected"):
                continue
            detail = self._site_detail(str(site["id"])).get("detail") or {}
            relics = list(detail.get("relics") or [])
            blueprint = detail.get("blueprint") or {}
            reserve = self._reserve_gold()
            best = None
            for goods in relics:
                if goods.get("owned"):
                    continue
                relic_id = str(goods["id"])
                score = self._relic_score(relic_id)
                if self.snap.gold() - 80 < reserve:
                    continue
                if score < 7 and self.snap.year() == 1 and self.snap.month() < 8:
                    continue
                row = (score, relic_id, goods)
                if best is None or row[0] > best[0] or (row[0] == best[0] and relic_id < best[1]):
                    best = row
            bought = False
            if best is not None:
                result = self.client.act({
                    "op": "shop_buy", "site_id": str(site["id"]),
                    "item_kind": "relic", "item_id": best[1],
                })
                if result.get("ok"):
                    self.snap.sync()
                    self.note_relics("shop")
                    self.log_decision("shop", best[1], "适配兵库或年防，花费后仍留预备金")
                    bought = True
            if bought:
                continue
            bp_id = str(blueprint.get("id", ""))
            bp_score = self._blueprint_score(bp_id) if bp_id else -99
            if bp_id and self.snap.gold() - 40 >= max(reserve, int(blueprint.get("cost", 0))) and bp_score >= 8:
                result = self.client.act({
                    "op": "shop_buy", "site_id": str(site["id"]),
                    "item_kind": "blueprint", "item_id": bp_id,
                })
                if result.get("ok"):
                    self.snap.sync()
                    self.log_decision("shop", bp_id, "商店小型蓝图补兵库短板")
                    continue
            self.log_decision("shop", "skip", "未见值得购买的遗物或蓝图，保留金币")

    def _handle_ruins(self) -> None:
        self.snap.sync()
        busy = any(str(o.get("title", "")).find("遗迹") >= 0 or str(o.get("title", "")).find("探险") >= 0 for o in self.snap.obs.get("orders") or [])
        if busy:
            return
        for site in self.snap.visible_sites():
            if str(site.get("kind")) != "RUIN" or not site.get("connected"):
                continue
            detail = self._site_detail(str(site["id"])).get("detail") or {}
            relic = ((detail.get("explore") or {}).get("relic") or {})
            relic_id = str(relic.get("id", ""))
            reserve = self._reserve_gold()
            mode = ""
            reason = ""
            if relic_id and self.snap.gold() >= 40 + min(reserve, 40) and self._relic_score(relic_id) >= 6:
                mode = "explore"
                reason = "遗迹遗物可提升后续出征或年防"
            else:
                bp = ((detail.get("dismantle") or {}).get("blueprint") or {})
                if self._blueprint_score(str(bp.get("id", ""))) >= 8:
                    mode = "dismantle"
                    reason = "拆除补兵库短板，不花探险金币"
            if not mode:
                self.log_decision("ruin", "skip", "当前遗迹奖励不够优先，或金币/劳力要留给矿场兵营")
                continue
            if self.snap.labor() < 3 and self.snap.active_mines():
                self.log_decision("ruin", "skip", "劳力要留给采矿，暂缓遗迹")
                continue
            result = self.client.act({"op": "ruin_start", "site_id": str(site["id"]), "mode": mode})
            if result.get("ok"):
                self.snap.sync()
                self.log_decision("ruin", "%s:%s" % (site["id"], mode), reason)
                return

    def _handle_camps(self) -> None:
        self.snap.sync()
        camps = [s for s in self.snap.visible_sites() if str(s.get("kind")) == "CAMP" and s.get("connected")]
        camps.sort(key=lambda s: str(s.get("id")))
        for site in camps:
            self._try_camp(site)

    def _try_camp(self, site: dict) -> None:
        site_id = str(site["id"])
        units = self.snap.fightable_units()
        if not units:
            self.log_decision("camp", "skip", "%s 无可用出征单位" % site_id)
            return
        win = self._search_formation(site_id=site_id, defense=False)
        if win is None:
            self.log_decision("camp", "skip", "%s 候选编队均未预测获胜，等兵库或遗物变化再查" % site_id)
            self.camp_attempts.append({"site_id": site_id, "year": self.snap.year(), "month": self.snap.month(), "result": "skip_unwinnable"})
            return
        labor_after = self.snap.labor() - int(win["labor"])
        if labor_after < 2 and self.snap.active_mines() and "GIFT_SANATORIUM" not in self.snap.owned_relic_ids():
            # Sanatorium may already be consumed; observe status text if present.
            san = next((r for r in self.snap.obs.get("relics") or [] if r.get("id") == "GIFT_SANATORIUM"), None)
            unused = san is not None and "消耗" not in str(san.get("status", ""))
            if not unused and self.snap.month() <= 8:
                self.log_decision("camp", "skip", "%s 胜阵需 %d 劳力，出征后采矿会停，且本月不是必须开战" % (site_id, win["labor"]))
                self.camp_attempts.append({"site_id": site_id, "year": self.snap.year(), "month": self.snap.month(), "result": "skip_labor"})
                return
        self.client.must({"op": "formation", "squads": [win["ids"]]})
        pred = self.client.predict(site_id)
        if not pred.get("won"):
            self.log_decision("camp", "skip", "%s 提交前预测未胜，放弃本次出征" % site_id)
            return
        key = str(pred.get("key", ""))
        result = self.client.act({"op": "camp_fight", "site_id": site_id, "oracle_key": key})
        if not result.get("ok"):
            self.log_decision("camp", "skip", "%s 出征被拒绝: %s" % (site_id, result.get("reason")))
            return
        self.snap.sync()
        self.note_relics("camp")
        self.log_decision("camp", site_id, "预测获胜且占用劳力最少：%d，编队 %s" % (win["labor"], win["types"]))
        self.camp_attempts.append({
            "site_id": site_id, "year": self.snap.year(), "month": self.snap.month(),
            "result": "fought", "labor": win["labor"], "squad": win["types"],
        })

    def _search_formation(self, site_id: str | None, defense: bool) -> dict | None:
        units = self.snap.fightable_units()
        cap = self.snap.deploy_cap()
        budget = DEFENSE_CANDIDATE_BUDGET if defense else CAMP_CANDIDATE_BUDGET
        candidates = self._candidate_squads(units, cap, defense)
        wins = []
        tested = 0
        best_loss = None
        for squad in candidates:
            if tested >= budget:
                break
            tested += 1
            self.client.must({"op": "formation", "squads": [squad["ids"]]})
            pred = self.client.predict(None if defense else site_id)
            row = dict(squad)
            row["pred"] = pred
            if pred.get("won"):
                wins.append(row)
                if not defense:
                    # Keep scanning the budget so a cheaper win can replace this one.
                    continue
            else:
                remaining = int(pred.get("remaining", 10**9))
                if best_loss is None or remaining < int(best_loss["pred"].get("remaining", 10**9)):
                    best_loss = row
        if wins:
            if defense:
                wins.sort(key=lambda r: (
                    -self._margin(r["pred"]),
                    -r["pop"],
                    r["labor"],
                    tuple(r["ids"]),
                ))
            else:
                wins.sort(key=lambda r: (r["labor"], r["pop"], -self._margin(r["pred"]), tuple(r["ids"])))
            chosen = wins[0]
            chosen["tested"] = tested
            return chosen
        if defense and best_loss is not None:
            best_loss["tested"] = tested
            return best_loss
        return None

    def _margin(self, pred: dict) -> float:
        mx = int(pred.get("monster_max", 0) or 0)
        hp = int(pred.get("monster_hp", 0) or 0)
        if mx <= 0:
            return 0.0
        return hp / mx

    def _candidate_squads(self, units: list[dict], cap: int, defense: bool) -> list[dict]:
        orders = [
            ["SKELETON_GIANT", "TROLL", "SKELETON", "ORC", "SLIME", "BAT_SWARM", "GOBLIN"],
            ["SKELETON", "ORC", "TROLL", "SLIME", "SKELETON_GIANT", "GOBLIN", "BAT_SWARM"],
            ["SLIME", "SKELETON", "ORC", "TROLL", "BAT_SWARM", "GOBLIN", "SKELETON_GIANT"],
            ["TROLL", "ORC", "BAT_SWARM", "GOBLIN", "SKELETON", "SLIME", "SKELETON_GIANT"],
            ["BAT_SWARM", "GOBLIN", "SLIME", "SKELETON", "ORC", "TROLL", "SKELETON_GIANT"],
            ["ORC", "SKELETON", "SLIME", "TROLL", "GOBLIN", "BAT_SWARM", "SKELETON_GIANT"],
        ]
        if not defense:
            orders.append(["GOBLIN", "BAT_SWARM", "SLIME", "SKELETON", "ORC", "TROLL", "SKELETON_GIANT"])
            orders.append(["SLIME", "GOBLIN", "BAT_SWARM", "SKELETON", "ORC", "SKELETON_GIANT", "TROLL"])
        squads = []
        seen = set()
        for order in orders:
            picked = self._fill(units, cap, order, defense)
            self._add_squad_variants(picked, squads, seen, defense)
            if not defense:
                cheap = self._fill(units, min(cap, 8), order, False)
                self._add_squad_variants(cheap, squads, seen, defense)
        return squads

    def _fill(self, units: list[dict], cap: int, order: list[str], defense: bool) -> list[dict]:
        rank = {type_id: i for i, type_id in enumerate(order)}
        pool = sorted(units, key=lambda u: (rank.get(u["type"], 99), u["id"]))
        picked = []
        used = 0
        for unit in pool:
            if used + unit["pop"] <= cap:
                picked.append(unit)
                used += unit["pop"]
        if defense:
            return picked
        return picked

    def _add_squad_variants(self, picked: list[dict], squads: list[dict], seen: set, defense: bool) -> None:
        if not picked:
            return
        variants = [
            sorted(picked, key=lambda u: (-self._front_rank(u["type"]), u["id"])),
            sorted(picked, key=lambda u: (0 if u["type"] == "SLIME" else 1, -self._front_rank(u["type"]), u["id"])),
            sorted(picked, key=lambda u: (self._front_rank(u["type"]), u["id"])),
        ]
        if defense:
            variants.append(sorted(picked, key=lambda u: (0 if u["type"] in ("BAT_SWARM", "GOBLIN") else 1, u["id"])))
        for variant in variants:
            ids = tuple(u["id"] for u in variant)
            if ids in seen:
                continue
            seen.add(ids)
            squads.append({
                "ids": [u["id"] for u in variant],
                "types": [u["type"] for u in variant],
                "pop": sum(u["pop"] for u in variant),
                "labor": sum(u["labor"] for u in variant),
            })

    def _front_rank(self, type_id: str) -> int:
        order = ["SKELETON_GIANT", "TROLL", "SKELETON", "ORC", "SLIME", "GOBLIN", "BAT_SWARM"]
        return len(order) - order.index(type_id) if type_id in order else 0

    def _queue_digs(self) -> bool:
        self.snap.sync()
        target = self._expansion_target()
        if target is None:
            return False
        path = self._path_to(target["goals"])
        if not path:
            return False
        labor = max(1, self.snap.labor())
        budget = labor * 2
        pending: list[tuple[int, int]] = []
        spent = 0
        for cell in path:
            if cell in self.snap.dug or cell in self.snap.queued_digs:
                continue
            cost = self.snap.terrain_at(cell)
            if cost <= 0:
                continue
            if spent + cost > budget and pending:
                break
            pending.append(cell)
            spent += cost
        queued = self._dig_cells(pending)
        if queued:
            self.snap.sync()
            self.log_decision("expand", target["label"], "接通成本约 %d，本月排队挖掘 %d 格" % (target.get("cost", 0), queued))
            return True
        return False

    def _dig_cells(self, cells: list[tuple[int, int]]) -> int:
        queued = 0
        for run in self._collinear_runs(cells):
            result = self.client.act({
                "op": "dig",
                "a": [run[0][0], run[0][1]],
                "b": [run[-1][0], run[-1][1]],
            })
            if result.get("ok"):
                queued += len(run)
                continue
            for cell in run:
                one = self.client.act({"op": "dig", "a": [cell[0], cell[1]], "b": [cell[0], cell[1]]})
                if one.get("ok"):
                    queued += 1
        return queued

    def _collinear_runs(self, cells: list[tuple[int, int]]) -> list[list[tuple[int, int]]]:
        if not cells:
            return []
        runs: list[list[tuple[int, int]]] = []
        run = [cells[0]]
        for cell in cells[1:]:
            prev = run[-1]
            step = (cell[0] - prev[0], cell[1] - prev[1])
            contiguous = abs(step[0]) + abs(step[1]) == 1
            if len(run) == 1 and contiguous:
                run.append(cell)
                continue
            if len(run) >= 2:
                first_step = (run[1][0] - run[0][0], run[1][1] - run[0][1])
                if contiguous and step == first_step:
                    run.append(cell)
                    continue
            runs.append(run)
            run = [cell]
        runs.append(run)
        return runs

    def _expansion_target(self) -> dict | None:
        # Prefer finishing local mines and barracks space before long routes.
        if self.snap.year() == 1 and len(self.snap.active_mines()) + self.snap.queued_mine_orders() < 2:
            goals = self._goals_for_unusable_ore(starter_only=True)
            if goals:
                return {"label": "starter_ore", "goals": goals, "cost": 0}
        if self.snap.pending_blueprints() and self.snap.gold() >= min(int(bp.get("cost", 0)) for bp in self.snap.pending_blueprints()):
            if not any(self._bp_has_local_space(self._shape_for_blueprint(bp)) for bp in self.snap.pending_blueprints() if self.snap.gold() >= int(bp.get("cost", 0))):
                goals = self._local_expand_goals()
                if goals:
                    return {"label": "build_space", "goals": goals, "cost": 0}

        scored = []
        for site in self.snap.sites:
            goals = self._site_goals(site)
            path = self._path_to(goals)
            cost = self._path_cost(path)
            kind = str(site.get("kind", "?"))
            connected = bool(site.get("connected"))
            if connected:
                continue
            priority = 50
            if kind == "CAMP":
                priority = 10
            elif kind == "RUIN":
                priority = 20
            elif kind == "SHOP":
                priority = 25
            elif kind == "?":
                priority = 30 if self.snap.year() == 1 else 18
            scored.append((priority, cost, str(site.get("id")), {"label": "site:%s" % site.get("id"), "goals": goals, "cost": cost}))
        outer = self._goals_for_unusable_ore(starter_only=False)
        if outer:
            path = self._path_to(outer)
            scored.append((15 if self.snap.year() >= 2 else 35, self._path_cost(path), "outer_ore", {"label": "outer_ore", "goals": outer, "cost": self._path_cost(path)}))
        if not scored:
            return None
        scored.sort(key=lambda row: (row[0], row[1], row[2]))
        best = scored[0][3]
        if best["cost"] >= 10**8:
            return None
        return best

    def _local_expand_goals(self) -> list[tuple[int, int]]:
        goals = []
        for cell in self.snap.roads:
            for nxt in neighbors(cell):
                if self.snap.in_map(nxt) and nxt not in self.snap.dug and nxt not in self.snap.site_cells and self.snap.terrain_at(nxt) > 0:
                    goals.append(nxt)
        return goals

    def _goals_for_unusable_ore(self, starter_only: bool) -> list[tuple[int, int]]:
        goals = []
        start = self.snap.obs.get("map", {}).get("start", [20, 20, 8, 8])
        sx, sy, sw, sh = [int(v) for v in start]
        for cell, row in self.snap.ore.items():
            if int(row.get("rem", 0)) <= 0 or row.get("usable"):
                continue
            x, y = cell
            in_start = sx <= x < sx + sw and sy <= y < sy + sh
            if starter_only and not in_start:
                continue
            if row.get("dug"):
                goals.append(cell)
            for nxt in neighbors(cell):
                goals.append(nxt)
        return goals

    def _site_goals(self, site: dict) -> list[tuple[int, int]]:
        ax, ay = cell_key(site["at"])
        cells = [(ax, ay), (ax + 1, ay), (ax, ay + 1), (ax + 1, ay + 1)]
        goals = []
        for cell in cells:
            for nxt in neighbors(cell):
                if nxt not in cells and self.snap.in_map(nxt):
                    goals.append(nxt)
        return goals

    def _path_to(self, goals: list[tuple[int, int]]) -> list[tuple[int, int]]:
        goal_set = {g for g in goals if self.snap.in_map(g) and g not in self.snap.site_cells}
        if not goal_set:
            return []
        start_cells = list(self.snap.roads) or list(self.snap.dug)
        heap = []
        dist = {}
        parent = {}
        for cell in start_cells:
            dist[cell] = 0
            heapq.heappush(heap, (0, cell[1], cell[0], cell))
        found = None
        while heap:
            cost, _, _, cell = heapq.heappop(heap)
            if cost != dist.get(cell, 10**9):
                continue
            if cell in goal_set and cell not in self.snap.roads:
                found = cell
                break
            if cell in goal_set and any(g in self.snap.roads for g in goal_set):
                found = cell
                break
            for nxt in neighbors(cell):
                if not self.snap.in_map(nxt) or nxt in self.snap.site_cells or nxt in self.snap.occupied:
                    continue
                terrain = self.snap.terrain_at(nxt)
                if nxt in self.snap.dug or nxt in self.snap.queued_digs:
                    step = 0
                elif terrain <= 0:
                    continue
                else:
                    step = terrain
                new_cost = cost + step
                if new_cost < dist.get(nxt, 10**9):
                    dist[nxt] = new_cost
                    parent[nxt] = cell
                    heapq.heappush(heap, (new_cost, nxt[1], nxt[0], nxt))
        if found is None:
            # Allow reaching a goal that is already a road, meaning we are done.
            for g in goal_set:
                if g in self.snap.roads:
                    return []
            return []
        path = [found]
        while path[-1] in parent:
            path.append(parent[path[-1]])
        path.reverse()
        return path

    def _path_cost(self, path: list[tuple[int, int]]) -> int:
        if not path:
            return 10**8
        cost = 0
        for cell in path:
            if cell in self.snap.dug or cell in self.snap.queued_digs:
                continue
            cost += max(0, self.snap.terrain_at(cell))
        return cost

    def _year_defense(self) -> None:
        self.snap.sync()
        if self.snap.year() == 3:
            self.reached_year3_defense = True
            self.pre_final_relics = [
                {"id": rid, "source": self.relic_sources.get(rid, "unknown")}
                for rid in self.snap.owned_relic_ids()
            ]
        chosen = self._search_formation(site_id=None, defense=True)
        if chosen is None:
            units = self.snap.fightable_units()
            ids = [u["id"] for u in units[:4]]
            self.client.must({"op": "formation", "squads": [ids]})
            self.log_decision("defense", "fallback", "没有可用候选，派出当前可战单位")
            squad_types = [u["type"] for u in units if u["id"] in ids]
        else:
            self.client.must({"op": "formation", "squads": [chosen["ids"]]})
            reason = "预测%s，余量 %.2f，容量 %d" % (
                "获胜" if chosen["pred"].get("won") else "未胜仍出战",
                self._margin(chosen["pred"]),
                chosen["pop"],
            )
            self.log_decision("defense", ",".join(chosen["types"]), reason)
            squad_types = list(chosen["types"])
        pred = self.client.predict()
        self.client.must({"op": "fight"})
        report_obs = self.client.observe()
        year = int(report_obs.get("year", self.snap.year()))
        result = report_obs.get("report") or {}
        self.year_results[str(year)] = {
            "won": bool(result.get("won")),
            "ending": str(report_obs.get("ending", "")),
            "remaining_hero_hp": int(result.get("remaining_hero_hp", 0)),
            "heroes": (self.snap.obs.get("heroes") or {}).get("name", ""),
            "predicted_won": bool(pred.get("won")),
            "squad": squad_types,
        }
        if year == 3:
            self.final_squad_types = squad_types
            self.final_relics = self.snap.owned_relic_ids()

    def _year_report(self) -> bool:
        obs = self.client.observe()
        ending = str(obs.get("ending", ""))
        if ending == "continue":
            self.client.must({"op": "next_year"})
            return True
        if ending == "victory":
            self.outcome = "victory"
            return False
        if ending == "defeat":
            self.outcome = "defeat"
            return False
        self.outcome = "deadlock"
        self.stall_reason = "年报结局无法识别: %s" % ending
        return False

    def report(self) -> dict:
        relics = []
        source_ids = self.final_relics or list(self.relic_sources)
        for rid in source_ids:
            relics.append({"id": rid, "source": self.relic_sources.get(rid, "unknown")})
        combat_relics = [r for r in relics if not str(r["id"]).startswith("GIFT_")]
        return {
            "seed": self.seed,
            "outcome": self.outcome,
            "stall_reason": self.stall_reason,
            "years": self.year_results,
            "relic_count_before_final": len(self.pre_final_relics) if self.pre_final_relics else len(relics),
            "combat_relic_count_before_final": len([r for r in (self.pre_final_relics or relics) if not str(r["id"]).startswith("GIFT_")]),
            "relics": self.pre_final_relics or relics,
            "final_squad": self.final_squad_types,
            "final_relics": self.final_relics,
            "camp_attempts": self.camp_attempts,
            "decisions": self.decisions,
            "reached_year3_defense": self.reached_year3_defense,
            "combat_relics": combat_relics,
        }


def run_compare(report: dict, out_dir: Path) -> dict | None:
    if not report.get("reached_year3_defense") or not report.get("final_squad"):
        return None
    payload = {
        "squad_types": report["final_squad"],
        "relics": report.get("final_relics") or [],
    }
    input_path = out_dir / ("compare_seed_%s.json" % report["seed"])
    input_path.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
    cmd = [
        find_godot(), "--headless", "--path", str(GAME),
        "--script", "res://tests/autoplay_compare.gd",
        "--", "--input", str(input_path.resolve()),
    ]
    proc = subprocess.run(cmd, cwd=str(ROOT), capture_output=True, text=True)
    text = (proc.stdout or "") + "\n" + (proc.stderr or "")
    for line in text.splitlines():
        if line.startswith("AUTOPLAY_COMPARE "):
            return json.loads(line[len("AUTOPLAY_COMPARE "):])
    return {"error": "compare failed", "stdout": proc.stdout, "stderr": proc.stderr, "code": proc.returncode}


def summarize(reports: list[dict]) -> dict:
    n = len(reports)
    year_elim = {1: 0, 2: 0, 3: 0}
    victories = 0
    deadlocks = 0
    reached = {1: 0, 2: 0, 3: 0}
    compare_wins = 0
    compare_fights = 0
    for row in reports:
        if row["outcome"] == "deadlock":
            deadlocks += 1
        if row["outcome"] == "victory":
            victories += 1
        years = row.get("years") or {}
        for year in (1, 2, 3):
            if str(year) in years:
                reached[year] += 1
                if not years[str(year)].get("won"):
                    year_elim[year] += 1
        cmp = row.get("offline_compare") or {}
        if cmp.get("fights"):
            compare_fights += int(cmp["fights"])
            compare_wins += int(cmp.get("wins", 0))
    return {
        "games": n,
        "victories": victories,
        "clear_rate": (victories / n) if n else 0.0,
        "deadlocks": deadlocks,
        "year_reached": reached,
        "year_eliminations": year_elim,
        "year_elimination_rate": {
            str(year): (year_elim[year] / reached[year] if reached[year] else 0.0) for year in (1, 2, 3)
        },
        "offline_compare_win_rate": (compare_wins / compare_fights) if compare_fights else None,
        "offline_compare_wins": compare_wins,
        "offline_compare_fights": compare_fights,
    }


def parse_seeds(text: str | None, batch: bool) -> list[int]:
    if text:
        return [int(part) for part in text.split(",") if part.strip()]
    if batch:
        return list(DEFAULT_SEEDS)
    return [DEFAULT_SEEDS[0]]


def main() -> None:
    parser = argparse.ArgumentParser(description="Dungeon Contractor v0.0.3 固定策略自动试玩")
    parser.add_argument("--seed", type=int, help="只跑一个种子")
    parser.add_argument("--seeds", help="逗号分隔的种子列表")
    parser.add_argument("--batch", action="store_true", help="跑固定 30 个种子（1..30）")
    parser.add_argument("--port", type=int, default=int(os.environ.get("DUNGEON_AUTOPLAY_PORT", DEFAULT_PORT)))
    parser.add_argument("--out", default=str(ROOT / "tmp" / "autoplay"))
    parser.add_argument("--skip-compare", action="store_true")
    args = parser.parse_args()

    if args.seed is not None:
        seeds = [args.seed]
    elif args.seeds:
        seeds = parse_seeds(args.seeds, False)
    elif args.batch:
        seeds = list(DEFAULT_SEEDS)
    else:
        seeds = [1]

    rules = Rules(json.loads(RULES_PATH.read_text(encoding="utf-8")))
    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    host = GameHost(args.port)
    reports = []
    try:
        host.start()
        client = Client(host)
        for seed in seeds:
            print("=== seed %d ===" % seed, flush=True)
            report = None
            for attempt in range(2):
                bot = Bot(client, rules, seed)
                try:
                    report = bot.play()
                    break
                except Exception as error:
                    report = bot.report()
                    report["outcome"] = "deadlock" if report.get("outcome") == "running" else report.get("outcome")
                    report["stall_reason"] = str(error)
                    if attempt == 0:
                        print("seed=%d retry after host error: %s" % (seed, error), flush=True)
                        host.close()
                        host.start()
                        client = Client(host)
                        continue
            assert report is not None
            if not args.skip_compare:
                compare = run_compare(report, out_dir)
                if compare is not None:
                    report["offline_compare"] = compare
            path = out_dir / ("seed_%d.json" % seed)
            path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
            reports.append(report)
            years = report.get("years") or {}
            print(
                "seed=%d outcome=%s Y1=%s Y2=%s Y3=%s relics=%s stall=%s"
                % (
                    seed,
                    report.get("outcome"),
                    (years.get("1") or {}).get("won"),
                    (years.get("2") or {}).get("won"),
                    (years.get("3") or {}).get("won"),
                    report.get("combat_relic_count_before_final"),
                    report.get("stall_reason") or "",
                ),
                flush=True,
            )
    finally:
        host.close()

    summary = summarize(reports)
    (out_dir / "summary.json").write_text(json.dumps({"summary": summary, "seeds": seeds}, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps(summary, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
