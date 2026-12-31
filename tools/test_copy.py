"""Run with python3 -B tools/test_copy.py from the project root."""
from __future__ import annotations

import csv
import json
import re
import unittest
from pathlib import Path

import export_copy
import migrate_copy
import review_copy

ROOT = Path(__file__).resolve().parents[1]
COPY_CALL = re.compile(r"Copy\.t\(Copy\.([A-Z][A-Z0-9_]*)\)")
COPY_CONST = re.compile(r'^const ([A-Z][A-Z0-9_]*) := "', re.M)
OPAQUE_CALL = re.compile(r'Copy\.t\("c\d+"\)')


class CopyLibraryTests(unittest.TestCase):
    def setUp(self):
        self.rows = export_copy.read_copy_rows(export_copy.COPY_CSV)
        self.payload = json.loads(export_copy.COPY_JSON.read_text(encoding="utf-8"))

    def test_runtime_json_matches_csv(self):
        self.assertEqual(self.payload["version"], "0.0.3")
        self.assertEqual(self.payload["strings"], {row["id"]: row["text"] for row in self.rows})
        self.assertGreaterEqual(len(self.rows), 900)

    def test_code_ids_exist_in_table(self):
        known = {row["id"] for row in self.rows}
        missing = []
        opaque = []
        for path in list(migrate_copy.iter_gd_files()) + [ROOT / "game" / "tests" / "copy.gd"]:
            text = path.read_text(encoding="utf-8")
            opaque.extend(f"{path.relative_to(ROOT)}:{item}" for item in OPAQUE_CALL.findall(text))
            for copy_id in COPY_CALL.findall(text):
                if copy_id not in known:
                    missing.append(f"{path.relative_to(ROOT)}:{copy_id}")
        self.assertEqual(opaque, [])
        self.assertEqual(missing, [])

    def test_copy_gd_constants_match_table(self):
        source = (ROOT / "game" / "copy.gd").read_text(encoding="utf-8")
        consts = COPY_CONST.findall(source)
        self.assertEqual(consts, [row["id"] for row in self.rows])

    def test_no_leftover_chinese_literals(self):
        self.assertEqual(migrate_copy.leftover_literals(), [])

    def test_reviewed_sentences_are_current(self):
        strings = self.payload["strings"]
        self.assertEqual(strings["MINE_DEPLETED"], "金矿已采空")
        self.assertEqual(strings["MINE_DEPLETED_UNUSED"], "金矿已采空，本月少用 %d 点{work}。")
        self.assertEqual(strings["MINES_DEPLETED"], "%d 座金矿已采空")
        self.assertEqual(strings["MAIN_OPENING_PICK_GIFT"], "先从 3 件魔王赠礼中选定 1 件。")
        self.assertEqual(strings["MAIN_SITE_CONNECTED_PLACEHOLDER"], "该地点暂时无法交互。")
        self.assertNotIn("年末勇者来袭", "".join(strings.values()))
        self.assertNotIn("交互窗口将在后续子阶段开放", "".join(strings.values()))

    def test_rules_snapshot_matches_current_rules(self):
        rules = json.loads(export_copy.RULES_JSON.read_text(encoding="utf-8"))
        with export_copy.RULES_TEXT_CSV.open(encoding="utf-8", newline="") as handle:
            snapshot = list(csv.DictReader(handle))
        expected = []
        tmp = ROOT / "tmp" / "rules_text_check.csv"
        tmp.parent.mkdir(parents=True, exist_ok=True)
        export_copy.snapshot_rules_text(rules, tmp)
        with tmp.open(encoding="utf-8", newline="") as handle:
            expected = list(csv.DictReader(handle))
        self.assertEqual(snapshot, expected)

    def test_same_version_review_is_clean(self):
        copy_report = review_copy.copy_diff(
            review_copy.read_copy(export_copy.COPY_CSV),
            review_copy.read_copy(export_copy.COPY_CSV),
        )
        rules_report = review_copy.rules_text_diff(
            review_copy.read_rules_text(export_copy.RULES_TEXT_CSV),
            review_copy.read_rules_text(export_copy.RULES_TEXT_CSV),
        )
        self.assertEqual(copy_report["changed"], [])
        self.assertEqual(copy_report["added"], [])
        self.assertEqual(copy_report["removed"], [])
        self.assertEqual(rules_report["stale_desc"], [])

    def test_stale_relic_desc_is_flagged_when_params_change(self):
        old = {
            ("relics", "SHOP_WHETSTONE", "desc"): {
                "text": "开场时我方最后2名怪物本场各+20攻击",
                "watch": "params=[2, 20]",
            }
        }
        new = {
            ("relics", "SHOP_WHETSTONE", "desc"): {
                "text": "开场时我方最后2名怪物本场各+20攻击",
                "watch": "params=[2, 25]",
            }
        }
        report = review_copy.rules_text_diff(old, new)
        self.assertEqual(len(report["stale_desc"]), 1)
        self.assertEqual(report["stale_desc"][0]["id"], "SHOP_WHETSTONE")


if __name__ == "__main__":
    unittest.main()
