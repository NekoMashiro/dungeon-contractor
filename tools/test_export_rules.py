"""Run with python -B tools/test_export_rules.py from the project root."""
import json
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

import export_rules as rules


class RulesTests(unittest.TestCase):
    def setUp(self):
        self.tables = rules.read_tables(rules.SOURCE)

    def test_runtime_file_matches_workbook(self):
        result = rules.convert(self.tables)
        self.assertEqual(json.loads(rules.OUTPUT.read_text("utf-8")), result)
        self.assertEqual(result["initial"], {"CORE": 1, "GOBLIN": 4})
        self.assertEqual(result["globals"]["START_GOLD"], 120)
        self.assertEqual(result["waves"]["1"], ["KNIGHT", "GUARD", "GUARD", "SCOUT"])
        self.assertEqual([len(wave) for wave in result["waves"].values()], [4, 8, 12])

    def test_invalid_cell_reports_exact_address(self):
        for sheet, address, value in [
            ("建筑", "L7", "T / S"), ("全局参数", "D6", "16"), ("全局参数", "D19", "2"),
            ("建筑", "B7", "DIG"), ("建筑", "D8", "7"), ("建筑", "L7", "MISSING"),
            ("建筑", "E7", "1.1"), ("建筑", "E8", "=1+2"), ("全局参数", "D18", "1"),
            ("全局参数", "D22", "101"), ("全局参数", "D10", "99"), ("全局参数", "D12", "14"),
            ("初始阵容", "D6", "9"), ("初始阵容", "C6", "MISSING"),
            ("怪物", "B7", "GOBLIN"), ("怪物", "G7", "0"), ("勇者", "D7", "0"),
            ("占地形状", "E6", "(0,0);(0,1);(1,0);(2,0)"), ("占地形状", "E7", "(0,0);(1,0);(2,0);(9,0)"),
            ("占地形状", "E8", "(0,0);(0,0)"), ("占地形状", "E8", "bad"),
            ("年度入侵", "D7", "1"), ("年度入侵", "D9", "5"), ("年度入侵", "E9", "X"),
        ]:
            with self.subTest(sheet=sheet, address=address):
                row = self.tables[sheet][int(address[1:])]
                with patch.dict(row, {address[0]: value}):
                    with self.assertRaisesRegex(ValueError, f"{sheet}!{address} "):
                        rules.convert(self.tables)

    def test_header_mapping_and_derived_values(self):
        before = rules.convert(self.tables)
        for row in self.tables["建筑"].values():
            row["D"], row["E"] = row["E"], row["D"]
        self.assertEqual(before, rules.convert(self.tables))
        params = self.tables["全局参数"]
        params[20]["D"], params[24]["D"], params[25]["D"] = "2", "3", "4"
        after = rules.convert(self.tables)
        self.assertNotEqual(before["digest"], after["digest"])
        self.assertEqual(after["buildings"]["CORE"]["work"], 0)
        self.assertEqual(after["buildings"]["DEN_L"]["work"], 16)
        self.assertEqual(after["monsters"]["TROLL"]["maintenance"], 12)
        self.assertEqual(after["monsters"]["TROLL"]["labor"], 4)

    def test_failed_export_preserves_last_good_file(self):
        with TemporaryDirectory() as folder:
            output = Path(folder) / "rules.json"
            rules.export(output=output)
            before = output.read_bytes()
            self.tables["建筑"][7]["E"] = "-1"
            with patch.object(rules, "read_tables", return_value=self.tables):
                with self.assertRaisesRegex(ValueError, "建筑!E7"):
                    rules.export(output=output)
            self.assertEqual(output.read_bytes(), before)


if __name__ == "__main__":
    unittest.main()
