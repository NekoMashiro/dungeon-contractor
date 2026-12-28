#!/usr/bin/env python3
"""Smoke-test the compact MCP host and a short opening play loop."""
from __future__ import annotations

import json
import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))

from mcp_server import GameHost  # noqa: E402


def fail(message: str) -> None:
    raise SystemExit(message)


def main() -> None:
    port = int(os.environ.get("DUNGEON_MCP_PORT", "3011"))
    host = GameHost(port)
    try:
        host.start()
        ping = host.call("ping")
        if not ping.get("pong"):
            fail("ping failed")
        obs = host.call("new_game", {"seed": 19})
        raw = json.dumps(obs, ensure_ascii=False, separators=(",", ":"))
        if obs.get("phase") != "pick_gift":
            fail("expected pick_gift, got %s" % obs.get("phase"))
        gifts = obs.get("choices", [])
        if len(gifts) != 3 or not gifts[0].get("desc"):
            fail("gift cards missing descriptions")
        hidden = [site for site in obs.get("map", {}).get("sites", []) if site.get("mark") == "?"]
        if not hidden or any("kind" in site or "summary" in site for site in hidden):
            fail("hidden sites leaked intel")
        if "terrain" in obs.get("map", {}):
            fail("default observe should omit full terrain")
        if not obs.get("map", {}).get("dug"):
            fail("default observe missing dug cells")
        ore = obs.get("map", {}).get("ore", [])
        if not ore or "usable" not in ore[0]:
            fail("ore list missing usable flag")
        if len(raw) > 5000:
            fail("opening observe too large: %d" % len(raw))
        mapped = host.call("inspect", {"kind": "map"})
        if len(mapped.get("terrain", [])) != 48:
            fail("inspect map missing terrain")
        blocked = host.call("catalog", {"section": "all"})
        if "error" not in blocked:
            fail("catalog all should be refused")
        gift_id = gifts[0]["id"]
        acted = host.call("dispatch", {"command": {"op": "pick_gift", "id": gift_id}})
        if not acted.get("ok"):
            fail("pick_gift failed: %s" % acted.get("reason"))
        obs = acted["observation"]
        if obs.get("phase") != "pick_blueprints":
            fail("expected pick_blueprints")
        relics = obs.get("relics") or []
        if not relics or not relics[0].get("status"):
            fail("owned gift missing status")
        offers = [card["id"] for card in obs["choices"]]
        acted = host.call("dispatch", {"command": {"op": "pick_blueprints", "ids": offers[:2]}})
        if not acted.get("ok"):
            fail("pick_blueprints failed: %s" % acted.get("reason"))
        obs = acted["observation"]
        if obs.get("phase") != "manage":
            fail("expected manage")
        if not obs.get("blueprints"):
            fail("owned blueprints missing")
        if not (obs.get("places") or {}).get("mines"):
            fail("manage observe missing placement hints")
        preview = host.call("preview", {"command": {"op": "end"}})
        if not preview.get("ok"):
            fail("preview end failed: %s" % preview.get("reason"))
        cheated = host.call("dispatch", {"command": {"op": "debug_gold", "amount": 20}})
        if not cheated.get("ok"):
            fail("debug_gold blocked: %s" % cheated.get("reason"))
        catalog = host.call("catalog", {"section": "relics"})
        if "GIFT_LOAN" not in catalog.get("relics", {}):
            fail("catalog relics missing loan")
        help_text = host.call("help")
        ops = [cmd.get("op") for cmd in help_text.get("commands", [])]
        if "debug_gold" not in ops:
            fail("help missing cheat commands")
        print(json.dumps({
            "ok": True,
            "phase": obs["phase"],
            "observe_chars": len(json.dumps(obs, ensure_ascii=False, separators=(",", ":"))),
            "map_chars": len(json.dumps(mapped, ensure_ascii=False, separators=(",", ":"))),
        }, ensure_ascii=False))
    finally:
        host.close()


if __name__ == "__main__":
    main()
