#!/usr/bin/env python3
"""MCP stdio server for Dungeon Contractor. Plays through GameSession, no UI."""
from __future__ import annotations

import json
import os
import socket
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GAME = ROOT / "game"
HOST_SCRIPT = "res://mcp/host.gd"
DEFAULT_PORT = 3010
PROTOCOL_VERSION = "2024-11-05"

TOOLS = [
    {
        "name": "new_game",
        "description": "开始或重开一局。可选 seed。返回精简玩家观察：当前该做什么、选项说明、单位/建筑摘要和事件位置。完整地形与悬停说明用 inspect。",
        "inputSchema": {
            "type": "object",
            "properties": {"seed": {"type": "integer", "description": "地图种子。省略则随机。"}},
        },
    },
    {
        "name": "observe",
        "description": "读取精简局面。含当前决策所需说明，不含 48x48 全图和完整图鉴。未揭示问号不含类型和奖励。",
        "inputSchema": {"type": "object", "properties": {}},
    },
    {
        "name": "inspect",
        "description": "按需查看细节。kind=map 返回完整地形；cell 需要 at=[x,y]；site/unit/building/blueprint/relic 需要 id；forecast 看月结预测；heroes 看勇者属性；places 返回当前合法落位。",
        "inputSchema": {
            "type": "object",
            "properties": {
                "kind": {"type": "string", "description": "map/cell/site/unit/building/blueprint/relic/forecast/heroes/places"},
                "id": {"type": "string", "description": "站点、单位、建筑、蓝图或遗物 ID。"},
                "uid": {"type": "integer", "description": "已拥有蓝图的 uid。"},
                "type": {"type": "string", "description": "单位类型，如 GOBLIN。"},
                "at": {"type": "array", "items": {"type": "integer"}, "description": "格子坐标 [x,y]。"},
            },
            "required": ["kind"],
        },
    },
    {
        "name": "catalog",
        "description": "按分类查阅图鉴。section 可选 index/guide/globals/buildings/monsters/heroes/camp_monsters/blueprints/relics/camps/ruins/commands。不要一次拉全量。",
        "inputSchema": {
            "type": "object",
            "properties": {"section": {"type": "string", "description": "图鉴分类，默认 guide。"}},
        },
    },
    {
        "name": "help",
        "description": "返回玩法流程、隐藏信息规则和全部指令格式。",
        "inputSchema": {"type": "object", "properties": {}},
    },
    {
        "name": "preview",
        "description": "预演一条指令，不提交。返回是否合法、拒绝原因，以及当前观察。",
        "inputSchema": {
            "type": "object",
            "properties": {"command": {"type": "object", "description": "与游戏 dispatch 相同的指令对象，例如 {\"op\":\"end\"}。可省略 revision，服务器会填当前值。"}},
            "required": ["command"],
        },
    },
    {
        "name": "act",
        "description": "提交一条玩家指令。成功后返回新的精简观察。坐标用 [x,y]。卡住或需要布置局面时可用 debug_ 作弊指令，格式见 help。",
        "inputSchema": {
            "type": "object",
            "properties": {"command": {"type": "object", "description": "指令对象，必须包含 op。"}},
            "required": ["command"],
        },
    },
    {
        "name": "predict",
        "description": "水晶球预测。不传 site_id 时预测年末防御；传入已揭示营地的 site_id 时预测营地战。营地出征必须带上返回的 key 作为 oracle_key。",
        "inputSchema": {
            "type": "object",
            "properties": {"site_id": {"type": "string", "description": "远古营地事件 ID。省略则预测年防。"}},
        },
    },
]


def find_godot() -> str:
    env = os.environ.get("GODOT")
    if env and Path(env).exists():
        return env
    for candidate in (
        "godot",
        "/opt/homebrew/bin/godot",
        "/Applications/Godot.app/Contents/MacOS/Godot",
    ):
        if candidate == "godot":
            from shutil import which
            found = which("godot")
            if found:
                return found
        elif Path(candidate).exists():
            return candidate
    raise SystemExit("找不到 Godot。请设置 GODOT 环境变量。")


class GameHost:
    def __init__(self, port: int = DEFAULT_PORT) -> None:
        self.port = port
        self.proc = None
        self.sock = None
        self._buf = b""
        self._next_id = 1

    def start(self) -> None:
        if self.sock is not None:
            return
        log_path = ROOT / "tmp" / "mcp_host.log"
        log_path.parent.mkdir(parents=True, exist_ok=True)
        log_file = open(log_path, "ab")
        cmd = [
            find_godot(),
            "--headless",
            "--path", str(GAME),
            "--log-file", str(log_path.with_name("mcp_host_godot.log")),
            "--script", HOST_SCRIPT,
            "--",
            "--port=%d" % self.port,
        ]
        self.proc = subprocess.Popen(
            cmd,
            cwd=str(ROOT),
            stdout=log_file,
            stderr=log_file,
        )
        deadline = time.time() + 20
        last_error = None
        while time.time() < deadline:
            if self.proc.poll() is not None:
                raise RuntimeError("Godot MCP host 已退出，日志见 tmp/mcp_host.log")
            try:
                sock = socket.create_connection(("127.0.0.1", self.port), timeout=0.4)
                sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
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

    def call(self, method: str, params: dict | None = None) -> dict:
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
                    raise RuntimeError(str(data.get("error", "host error")))
                return data.get("result")

    def _readline(self) -> str:
        assert self.sock is not None
        while b"\n" not in self._buf:
            chunk = self.sock.recv(65536)
            if not chunk:
                raise RuntimeError("Godot MCP host 连接已断开")
            self._buf += chunk
        line, self._buf = self._buf.split(b"\n", 1)
        return line.decode("utf-8")


HOST = GameHost(int(os.environ.get("DUNGEON_MCP_PORT", DEFAULT_PORT)))


def read_message() -> dict | None:
    headers = {}
    while True:
        line = sys.stdin.buffer.readline()
        if not line:
            return None
        if line in (b"\r\n", b"\n"):
            break
        decoded = line.decode("utf-8").strip()
        if ":" in decoded:
            key, value = decoded.split(":", 1)
            headers[key.strip().lower()] = value.strip()
    length = int(headers.get("content-length", "0"))
    if length <= 0:
        return None
    body = sys.stdin.buffer.read(length)
    return json.loads(body.decode("utf-8"))


def write_message(payload: dict) -> None:
    raw = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    sys.stdout.buffer.write(b"Content-Length: %d\r\n\r\n" % len(raw))
    sys.stdout.buffer.write(raw)
    sys.stdout.buffer.flush()


def tool_result(data, is_error: bool = False) -> dict:
    text = data if isinstance(data, str) else json.dumps(data, ensure_ascii=False, separators=(",", ":"))
    return {"content": [{"type": "text", "text": text}], "isError": is_error}


def handle_tool(name: str, arguments: dict) -> dict:
    if name == "new_game":
        params = {}
        if "seed" in arguments and arguments["seed"] is not None:
            params["seed"] = int(arguments["seed"])
        return tool_result(HOST.call("new_game", params))
    if name == "observe":
        return tool_result(HOST.call("observe"))
    if name == "inspect":
        return tool_result(HOST.call("inspect", arguments or {}))
    if name == "catalog":
        return tool_result(HOST.call("catalog", {"section": arguments.get("section", "guide")}))
    if name == "help":
        return tool_result(HOST.call("help"))
    if name == "preview":
        return tool_result(HOST.call("preview", {"command": arguments.get("command", {})}))
    if name == "act":
        return tool_result(HOST.call("dispatch", {"command": arguments.get("command", {})}))
    if name == "predict":
        params = {}
        if arguments.get("site_id"):
            params["site_id"] = str(arguments["site_id"])
        return tool_result(HOST.call("predict", params))
    return tool_result("未知工具：%s" % name, True)


def handle(message: dict) -> dict | None:
    method = message.get("method")
    msg_id = message.get("id")
    if method == "initialize":
        return {
            "jsonrpc": "2.0",
            "id": msg_id,
            "result": {
                "protocolVersion": PROTOCOL_VERSION,
                "capabilities": {"tools": {}},
                "serverInfo": {"name": "dungeon-contractor", "version": "0.0.3"},
            },
        }
    if method == "notifications/initialized":
        return None
    if method == "ping":
        return {"jsonrpc": "2.0", "id": msg_id, "result": {}}
    if method == "tools/list":
        return {"jsonrpc": "2.0", "id": msg_id, "result": {"tools": TOOLS}}
    if method == "tools/call":
        params = message.get("params") or {}
        try:
            result = handle_tool(str(params.get("name", "")), params.get("arguments") or {})
        except Exception as error:
            result = tool_result(str(error), True)
        return {"jsonrpc": "2.0", "id": msg_id, "result": result}
    if msg_id is None:
        return None
    return {
        "jsonrpc": "2.0",
        "id": msg_id,
        "error": {"code": -32601, "message": "Method not found: %s" % method},
    }


def main() -> None:
    try:
        while True:
            message = read_message()
            if message is None:
                break
            response = handle(message)
            if response is not None:
                write_message(response)
    finally:
        HOST.close()


if __name__ == "__main__":
    main()
