"""Run with python -B tools/test_log_server.py from the project root."""
from pathlib import Path
from tempfile import TemporaryDirectory
import json
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from log_server import LogStore


def payload(game_id="game-0001", seq=1, reason="report"):
    return {
        "game_id": game_id,
        "snapshot_seq": seq,
        "reason": reason,
        "seed": 49,
        "log": {"game_id": game_id, "months": [{"month": seq}], "pending": {"operations": []}},
    }


class LogStoreTest(unittest.TestCase):
    def setUp(self):
        self.tmp = TemporaryDirectory()
        self.store = LogStore(Path(self.tmp.name))

    def tearDown(self):
        self.tmp.cleanup()

    def read(self, game_id="game-0001"):
        return json.loads((Path(self.tmp.name) / f"{game_id}.json").read_text(encoding="utf-8"))

    def test_keeps_latest_snapshot_and_ignores_stale_or_duplicate(self):
        self.assertEqual(self.store.accept(payload(seq=1))[0], 200)
        self.assertEqual(self.store.accept(payload(seq=3, reason="restart"))[1]["stored"], True)
        stale = self.store.accept(payload(seq=2))
        self.assertEqual(stale[1]["reason"], "stale")
        duplicate = self.store.accept(payload(seq=3, reason="restart"))
        self.assertEqual(duplicate[1]["reason"], "duplicate")
        saved = self.read()
        self.assertEqual(saved["snapshot_seq"], 3)
        self.assertEqual(saved["reason"], "restart")
        self.assertEqual(saved["log"]["months"], [{"month": 3}])

    def test_separates_games_with_the_same_seed(self):
        self.store.accept(payload(game_id="game-aaaa", seq=1))
        self.store.accept(payload(game_id="game-bbbb", seq=1))
        self.assertEqual(self.read("game-aaaa")["game_id"], "game-aaaa")
        self.assertEqual(self.read("game-bbbb")["game_id"], "game-bbbb")

    def test_rejects_invalid_ids(self):
        code, result = self.store.accept(payload(game_id="../etc"))
        self.assertEqual(code, 400)
        self.assertFalse(result["ok"])


if __name__ == "__main__":
    unittest.main()
