"""Receive playtest log snapshots and keep the newest copy of each game."""
from argparse import ArgumentParser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlparse
import json
import re
import threading
import time


GAME_ID = re.compile(r"^[A-Za-z0-9._-]{8,80}$")
MAX_BODY = 2_000_000
LOCK = threading.Lock()


class LogStore:
    def __init__(self, root: Path):
        self.root = root
        self.root.mkdir(parents=True, exist_ok=True)

    def path_for(self, game_id: str) -> Path:
        return self.root / f"{game_id}.json"

    def accept(self, payload: dict) -> tuple[int, dict]:
        game_id = payload.get("game_id")
        seq = payload.get("snapshot_seq")
        log = payload.get("log")
        if not isinstance(game_id, str) or not GAME_ID.match(game_id):
            return 400, {"ok": False, "reason": "invalid game_id"}
        if not isinstance(seq, int) or isinstance(seq, bool) or seq < 1:
            return 400, {"ok": False, "reason": "invalid snapshot_seq"}
        if not isinstance(log, dict):
            return 400, {"ok": False, "reason": "invalid log"}
        if log.get("game_id") not in (None, game_id):
            return 400, {"ok": False, "reason": "game_id mismatch"}

        record = {
            "game_id": game_id,
            "snapshot_seq": seq,
            "reason": payload.get("reason", ""),
            "seed": payload.get("seed"),
            "received_at": int(time.time()),
            "log": log,
        }
        target = self.path_for(game_id)
        with LOCK:
            current_seq = 0
            if target.is_file():
                try:
                    current = json.loads(target.read_text(encoding="utf-8"))
                    current_seq = int(current.get("snapshot_seq", 0))
                except (OSError, ValueError, TypeError, json.JSONDecodeError):
                    current_seq = 0
            if seq < current_seq:
                return 200, {"ok": True, "stored": False, "reason": "stale", "snapshot_seq": current_seq}
            if seq == current_seq:
                return 200, {"ok": True, "stored": False, "reason": "duplicate", "snapshot_seq": current_seq}
            tmp = target.with_suffix(".json.tmp")
            tmp.write_text(json.dumps(record, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
            tmp.replace(target)
        return 200, {"ok": True, "stored": True, "snapshot_seq": seq}


def make_handler(store: LogStore):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, format, *args):
            print("[%s] %s" % (self.log_date_time_string(), format % args), flush=True)

        def _cors(self):
            self.send_header("Access-Control-Allow-Origin", "*")
            self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
            self.send_header("Access-Control-Allow-Headers", "Content-Type")

        def _json(self, code: int, payload: dict):
            body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
            self.send_response(code)
            self._cors()
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_OPTIONS(self):
            self.send_response(204)
            self._cors()
            self.end_headers()

        def do_GET(self):
            if urlparse(self.path).path == "/health":
                self._json(200, {"ok": True})
                return
            self._json(404, {"ok": False, "reason": "not found"})

        def do_POST(self):
            if urlparse(self.path).path != "/v1/logs":
                self._json(404, {"ok": False, "reason": "not found"})
                return
            length = int(self.headers.get("Content-Length", "0") or 0)
            if length <= 0 or length > MAX_BODY:
                self._json(400, {"ok": False, "reason": "invalid body"})
                return
            raw = self.rfile.read(length)
            try:
                payload = json.loads(raw.decode("utf-8"))
            except (UnicodeDecodeError, json.JSONDecodeError):
                self._json(400, {"ok": False, "reason": "invalid json"})
                return
            if not isinstance(payload, dict):
                self._json(400, {"ok": False, "reason": "invalid json"})
                return
            code, result = store.accept(payload)
            self._json(code, result)

    return Handler


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--bind", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=3001)
    parser.add_argument("--dir", default="", help="Directory for latest snapshots.")
    args = parser.parse_args()
    root = Path(args.dir) if args.dir else Path(__file__).resolve().parents[1] / "build" / "playtest-logs"
    store = LogStore(root)
    server = ThreadingHTTPServer((args.bind, args.port), make_handler(store))
    print(f"Log server: http://{args.bind}:{args.port}/v1/logs  dir={root}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
