"""Run with python -B tools/test_export_rules.py from the project root."""
import csv
import json
import re
import subprocess
import sys
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

import export_rules as rules

LEGACY = rules.ROOT / "doc/0.0.1/地下城_Demo_v0.0.1_数值表.xlsx"


class RulesTests(unittest.TestCase):
    def setUp(self):
        self.tables = rules.read_tables(rules.SOURCE_V002)

    def test_v002_legacy_workbook_conversion(self):
        result = rules.convert(self.tables)
        self.assertEqual(result["version"], "0.0.2")
        self.assertNotIn("RULES_VERSION", result["globals"])
        self.assertEqual(result["initial"], {"CORE": 1, "GOBLIN": 4})
        self.assertEqual(result["globals"]["START_GOLD"], 120)
        self.assertEqual(result["monsters"]["SKELETON"]["attack"], 5)
        self.assertNotIn("SQUAD_CAP", result["globals"])
        self.assertEqual(result["deploy"], {
            "1": {"squads": 1, "command": 12},
            "2": {"squads": 1, "command": 14},
            "3": {"squads": 1, "command": 18},
        })

    def test_explicit_legacy_export_unchanged(self):
        with TemporaryDirectory() as folder:
            output = Path(folder) / "legacy.json"
            subprocess.run(
                [sys.executable, "-B", str(Path(rules.__file__)), str(LEGACY), "--output", str(output)],
                check=True, capture_output=True,
            )
            result = json.loads(output.read_text("utf-8"))
        self.assertEqual(result["version"], "0.0.1")
        self.assertEqual(result["digest"], "8e712a98629b5f69df9835f0dd6e726ace8585ebb9202d62df06064b7675daeb")
        self.assertEqual(result["globals"]["SQUAD_CAP"], 16)
        self.assertNotIn("deploy", result)
        self.assertNotIn("wave_pools", result)
        self.assertEqual(result["waves"]["1"], ["KNIGHT", "GUARD", "GUARD", "SCOUT"])
        self.assertEqual([len(wave) for wave in result["waves"].values()], [4, 8, 12])
        for unit in (*result["monsters"].values(), *result["heroes"].values()):
            self.assertTrue(set(rules.UNIT_FIELDS).isdisjoint(unit))

    def test_recruit_prices_match_csv_and_final_balance(self):
        monsters = rules.convert(self.tables)["monsters"]
        expected = {
            "GOBLIN": 10, "SKELETON": 15, "ORC": 26, "TROLL": 60,
            "SLIME": 13, "BAT_SWARM": 18, "SKELETON_GIANT": 42,
        }
        csv_path = rules.SOURCE_V002.with_suffix("") / "怪物.csv"
        with csv_path.open(encoding="utf-8-sig", newline="") as stream:
            csv_prices = {row["单位ID"]: int(row["招募金币"]) for row in csv.DictReader(stream)}
        self.assertEqual(csv_prices, expected)
        self.assertEqual({key: unit["cost"] for key, unit in monsters.items()}, expected)

    def test_unit_fields_are_optional_and_typed(self):
        result = rules.convert(self.tables)
        for group, key, ability, extra in [
            ("monsters", "SLIME", "corrode", "effect"),
            ("monsters", "BAT_SWARM", "lowest_armor", "target_count"),
            ("monsters", "SKELETON_GIANT", "stun", "effect"),
            ("heroes", "ROGUE", "lowest_hp", None),
            ("heroes", "ARCHER", "front", "target_count"),
            ("heroes", "EXECUTIONER", None, None),
            ("monsters", "GOBLIN", None, None),
            ("heroes", "KNIGHT", None, None),
        ]:
            with self.subTest(key=key):
                unit = result[group][key]
                fields = {"ability"} if ability else set()
                if extra:
                    fields.add(extra)
                    self.assertIs(type(unit[extra]), int)
                    self.assertGreaterEqual(unit[extra], 2 if extra == "target_count" else 1)
                self.assertEqual(set(unit).intersection(rules.UNIT_FIELDS), fields)
                self.assertEqual(unit.get("ability"), ability)
        slime = result["monsters"]["SLIME"]
        self.assertEqual(slime["attack"], 0)
        self.assertGreaterEqual(slime["armor"], 0)

    def test_tuning_combat_values_and_wave_units(self):
        with patch.dict(self.tables["怪物"][10], {"Q": "2"}), \
             patch.dict(self.tables["怪物"][11], {"P": "4"}), \
             patch.dict(self.tables["怪物"][12], {"Q": "700"}), \
             patch.dict(self.tables["勇者"][10], {"J": "5"}):
            result = rules.convert(self.tables)
        self.assertEqual(result["monsters"]["SLIME"]["effect"], 2)
        self.assertEqual(result["monsters"]["BAT_SWARM"]["target_count"], 4)
        self.assertEqual(result["monsters"]["SKELETON_GIANT"]["effect"], 700)
        self.assertEqual(result["heroes"]["ARCHER"]["target_count"], 5)

        # Build a small test wave independently of the workbook's tuned formations.
        self.tables["年度入侵"] = {
            5: self.tables["年度入侵"][5],
            **{i + 5: {"B": f"Y{i}", "C": str(i), "D": "1", "E": key, "G": "试排"}
               for i, key in enumerate(("ROGUE", "ARCHER", "EXECUTIONER"), start=1)},
        }
        self.assertEqual(rules.convert(self.tables)["waves"],
                         {"1": ["ROGUE"], "2": ["ARCHER"], "3": ["EXECUTIONER"]})

    def test_final_wave_pools_and_order(self):
        result = rules.convert(self.tables)
        expected = {
            "Y1": "KNIGHT GUARD GUARD SCOUT",
            "Y1_RUSH": "GUARD KNIGHT SCOUT SCOUT SCOUT",
            "Y2": "KNIGHT GUARD GUARD GUARD SCOUT ARCHER ROGUE SCOUT",
            "Y2_ARMORED": "KNIGHT GUARD GUARD GUARD GUARD ARCHER ROGUE SCOUT",
            "Y2_ROGUES": "KNIGHT GUARD GUARD SCOUT SCOUT ARCHER ROGUE ROGUE",
            "Y3": "KNIGHT KNIGHT GUARD GUARD GUARD SCOUT EXECUTIONER ARCHER ROGUE SCOUT",
            "Y3_ROGUES": "KNIGHT KNIGHT GUARD GUARD SCOUT SCOUT ARCHER ROGUE ROGUE SCOUT",
            "Y3_VOLLEY": "KNIGHT GUARD GUARD GUARD GUARD EXECUTIONER ARCHER ARCHER ARCHER ARCHER",
        }
        pools = result["wave_pools"]
        self.assertEqual([len(pool) for pool in pools.values()], [2, 3, 3])
        self.assertEqual({entry["id"]: " ".join(entry["heroes"])
                          for pool in pools.values() for entry in pool}, expected)
        for year, pool in pools.items():
            self.assertEqual(result["waves"][year], pool[0]["heroes"])
        self.tables["年度入侵"] = dict(reversed(list(self.tables["年度入侵"].items())))
        self.assertEqual(rules.convert(self.tables), result)

    def test_invalid_wave_pool_reports_exact_address(self):
        for row, col, value in [
            (6, "C", "4"), (7, "B", "invalid id"), (7, "D", "1"), (7, "E", "MISSING"),
            (7, "G", "名称冲突"), (10, "G", ""), (15, "B", "Y1"),
        ]:
            with self.subTest(row=row, col=col, value=value):
                with patch.dict(self.tables["年度入侵"][row], {col: value}):
                    with self.assertRaisesRegex(ValueError, f"年度入侵!{col}{row} "):
                        rules.convert(self.tables)

    def test_ability_misconfiguration_reports_exact_address(self):
        for sheet, column, row, value in [
            ("全局参数", "D", 26, "99.99.99"),
            ("怪物", "O", 10, "unknown"), ("怪物", "O", 10, "="),
            ("怪物", "E", 10, "1"), ("怪物", "P", 10, "3"),
            ("怪物", "Q", 10, ""), ("怪物", "Q", 10, "0"), ("怪物", "Q", 10, "TRUE"),
            ("怪物", "P", 11, ""), ("怪物", "P", 11, "0"), ("怪物", "P", 11, "1"),
            ("怪物", "P", 11, "2.5"), ("怪物", "Q", 11, "1"),
            ("怪物", "Q", 12, "="), ("怪物", "Q", 12, "-1"), ("怪物", "P", 6, "3"),
            ("勇者", "J", 9, "2"), ("勇者", "K", 9, "1"), ("勇者", "E", 11, "0"),
        ]:
            address = f"{sheet}!{column}{row}"
            with self.subTest(address=address, value=value):
                with patch.dict(self.tables[sheet][row], {column: value}):
                    with self.assertRaisesRegex(ValueError, re.escape(address) + " "):
                        rules.convert(self.tables)

    def test_optional_header_validation(self):
        with patch.dict(self.tables["勇者"][5], {"L": "ability"}):
            with self.assertRaisesRegex(ValueError, "勇者!5 .*ability"):
                rules.convert(self.tables)
        with patch.dict(self.tables["勇者"][5], {"J": "unused"}):
            with self.assertRaisesRegex(ValueError, "勇者!5 .*target_count"):
                rules.convert(self.tables)

    def test_combat_time_grid(self):
        for sheet, row, column in [("怪物", 6, "G"), ("勇者", 9, "G"), ("怪物", 12, "Q")]:
            with self.subTest(sheet=sheet, row=row, column=column):
                with patch.dict(self.tables[sheet][row], {column: "1150"}):
                    with self.assertRaisesRegex(ValueError, f"{sheet}!{column}{row} .*100ms"):
                        rules.convert(self.tables)
        legacy = rules.read_tables(LEGACY)
        with patch.dict(legacy["勇者"][6], {"G": "1150"}):
            self.assertEqual(rules.convert(legacy)["heroes"]["GUARD"]["interval_ms"], 1150)

    def test_invalid_cell_reports_exact_address(self):
        # Use fixed wave coordinates so these assertions survive draft formation changes.
        self.tables["年度入侵"] = rules.read_tables(LEGACY)["年度入侵"]
        self.tables["年度入侵"][5]["G"] = "阵容名称"
        for row, cells in self.tables["年度入侵"].items():
            if row > 5:
                cells["G"] = "原阵容"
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
            rules.export(source=rules.SOURCE_V002, output=output)
            before = output.read_bytes()
            self.tables["建筑"][7]["E"] = "-1"
            with patch.object(rules, "read_tables", return_value=self.tables):
                with self.assertRaisesRegex(ValueError, "建筑!E7"):
                    rules.export(source=rules.SOURCE_V002, output=output)
            self.assertEqual(output.read_bytes(), before)


class V003RulesTests(unittest.TestCase):
    def setUp(self):
        self.tables = rules.read_tables(rules.SOURCE)
        self.v002 = rules.convert(rules.read_tables(rules.SOURCE_V002))

    def test_v003_runtime_file_matches_workbook(self):
        result = rules.convert(self.tables)
        self.assertEqual(json.loads(rules.OUTPUT.read_text("utf-8")), result)
        self.assertEqual(result["version"], "0.0.3")
        self.assertEqual(result["globals"]["MAP_W"], 48)
        self.assertEqual(result["globals"]["MAP_H"], 48)
        self.assertEqual(result["globals"]["START_GOLD"], 50)
        self.assertEqual(result["globals"]["MAINT_RATE"], 0)
        self.assertEqual(result["globals"]["REFUND_PCT"], 0)
        self.assertEqual(result["globals"]["DEPLOY_POP_CAP"], 12)
        self.assertEqual(set(result["buildings"]), {"CORE", "MINE"})
        self.assertEqual(result["buildings"]["CORE"]["income"], 0)
        self.assertEqual(result["buildings"]["MINE"]["cost"], 0)
        self.assertEqual(result["buildings"]["MINE"]["work"], 4)
        self.assertEqual(result["buildings"]["MINE"]["labor"], 3)
        self.assertEqual(result["buildings"]["MINE"]["yield_per_work"], 3)
        self.assertEqual(result["deploy"], {
            "1": {"squads": 1, "population": 12},
            "2": {"squads": 1, "population": 12},
            "3": {"squads": 1, "population": 12},
        })

    def test_v003_tenfold_combat_scale_and_y1_rush(self):
        result = rules.convert(self.tables)
        tuned_overrides = {
            ("monsters", "ORC", "interval_ms"): 1800,
            ("monsters", "TROLL", "attack"): 260,
            ("heroes", "ARCHER", "interval_ms"): 1200,
            ("heroes", "ARCHER", "ability"): "priority_armor_le",
            ("heroes", "ARCHER", "effect"): 20,
        }
        for group in ("monsters", "heroes"):
            self.assertEqual(set(result[group]), set(self.v002[group]))
            for key, old in self.v002[group].items():
                new = result[group][key]
                self.assertEqual(new["hp"], old["hp"] * 10, f"{group}.{key}.hp")
                expected_attack = tuned_overrides.get((group, key, "attack"), old["attack"] * 10)
                self.assertEqual(new["attack"], expected_attack, f"{group}.{key}.attack")
                self.assertEqual(new["armor"], old["armor"] * 10, f"{group}.{key}.armor")
                expected_interval = tuned_overrides.get((group, key, "interval_ms"), old["interval_ms"])
                self.assertEqual(new["interval_ms"], expected_interval, f"{group}.{key}.interval_ms")
                expected_ability = tuned_overrides.get((group, key, "ability"), old.get("ability"))
                self.assertEqual(new.get("ability"), expected_ability, f"{group}.{key}.ability")
                self.assertEqual(new.get("target_count"), old.get("target_count"), f"{group}.{key}.target_count")
                if (group, key, "effect") in tuned_overrides:
                    self.assertEqual(new.get("effect"), tuned_overrides[(group, key, "effect")])
                elif old.get("ability") == "corrode":
                    self.assertEqual(new["effect"], old["effect"] * 10)
                else:
                    self.assertEqual(new.get("effect"), old.get("effect"))
        y1_rush = next(w for w in result["wave_pools"]["1"] if w["id"] == "Y1_RUSH")
        self.assertEqual(y1_rush["heroes"], ["KNIGHT", "SCOUT", "SCOUT", "SCOUT"])
        y3_volley = next(w for w in result["wave_pools"]["3"] if w["id"] == "Y3_VOLLEY")
        self.assertEqual(len(y3_volley["heroes"]), 11)
        self.assertEqual(y3_volley["heroes"].count("ARCHER"), 5)
        self.assertEqual(result["relics"]["SHOP_STEEL_SHIELD"]["params"], [1, 20])
        self.assertEqual(result["relics"]["SHOP_WHETSTONE"]["params"], [2, 20])
        self.assertEqual(result["relics"]["SHOP_ARMOR_WEDGE"]["name"], "破甲锥")
        self.assertEqual(result["relics"]["SHOP_ARMOR_WEDGE"]["params"], [1, 30, 50])
        self.assertEqual(result["relics"]["CAMP_SHATTER_CANNON"]["params"], [2, 10, 30])
        self.assertEqual(result["relics"]["CAMP_BOULDER_TOSS"]["params"], [3, 5000])
        self.assertEqual(result["relics"]["CAMP_DEEP_SLASH"]["params"], [4, 180])
        self.assertEqual(result["relics"]["RUIN_TWIN_MIRROR"]["params"], [4000, 25])
        self.assertEqual(result["relics"]["SHOP_HASTE_CHARM"]["params"], [2, 80])

    def test_v003_blueprints_relics_and_events(self):
        result = rules.convert(self.tables)
        bps = result["blueprints"]
        self.assertEqual(len(bps), 17)
        self.assertEqual(sum(1 for b in bps.values() if b["pool"] == "Y1"), 4)
        self.assertEqual(sum(1 for b in bps.values() if b["pool"] == "Y2_3"), 8)
        self.assertEqual(sum(1 for b in bps.values() if b["pool"] == "SMALL"), 5)
        self.assertEqual(bps["BP_WORKSHOP"]["shape"], "RECT_2X3")
        self.assertEqual(bps["BP_WORKSHOP"]["grants"], [{"type": "GOBLIN", "count": 4}])
        self.assertEqual(len(result["relics"]), 30)
        self.assertEqual(len(result["relic_order"]), 30)
        self.assertEqual(result["relic_order"][0], "GIFT_LOAN")
        self.assertEqual(result["relic_order"][7], "SHOP_TACTICS")
        self.assertEqual(result["relic_order"][24], "RUIN_TWIN_MIRROR")
        self.assertEqual(result["relic_order"][29], "RUIN_DEATH_DRUM")
        self.assertEqual(len(result["camp_monsters"]), 14)
        self.assertEqual(result["camp_monsters"]["MURLOC_HOOK"]["ability"], "rightmost")
        self.assertEqual(result["camp_monsters"]["BLAST_MINER"]["ability"], "front_armor_break")
        self.assertEqual(result["camp_monsters"]["BLAST_MINER"]["target_count"], 3)
        self.assertEqual(result["camp_monsters"]["BLAST_MINER"]["effect"], 10)
        self.assertEqual(len(result["ruins"]), 6)
        self.assertEqual(len(result["camps"]), 9)
        self.assertEqual(result["camps"]["CAMP_BEETLES"]["garrison"], ["SHELL_BEETLE"] * 16)

    def test_v003_validation_errors(self):
        with patch.dict(self.tables["遗物"][6], {"B": "99"}):
            with self.assertRaisesRegex(ValueError, "编号必须连续覆盖 1 至 30"):
                rules.convert(self.tables)
        with patch.dict(self.tables["怪物蓝图"][6], {"H": "UNKNOWN:2"}):
            with self.assertRaisesRegex(ValueError, "怪物蓝图!H6"):
                rules.convert(self.tables)
        with patch.dict(self.tables["地城事件"][12], {"F": "RUIN_ECHO_BELL"}):
            with self.assertRaisesRegex(ValueError, "地城事件!F12"):
                rules.convert(self.tables)


if __name__ == "__main__":
    unittest.main()
