"""Export the versioned copy table to game/data/copy.json and snapshot rules text."""
from __future__ import annotations

import argparse
import csv
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_VERSION = "0.0.3"
COPY_CSV = ROOT / "doc" / DEFAULT_VERSION / "文案.csv"
RULES_JSON = ROOT / "game" / "data" / "rules.json"
COPY_JSON = ROOT / "game" / "data" / "copy.json"
COPY_GD = ROOT / "game" / "copy.gd"
RULES_TEXT_CSV = ROOT / "doc" / DEFAULT_VERSION / "规则文案.csv"
COPY_ID = re.compile(r"^[A-Z][A-Z0-9_]*$")
RESERVED_IDS = {
    "BREAK", "CONTINUE", "CLASS", "CONST", "ELIF", "ELSE", "ENUM", "EXTENDS",
    "FOR", "FUNC", "IF", "IN", "IS", "MATCH", "PASS", "PRELOAD", "RETURN",
    "SELF", "SIGNAL", "STATIC", "VAR", "VOID", "WHILE",
}
CONST_BEGIN = "# --- generated copy ids ---"
CONST_END = "# --- end generated copy ids ---"

RULES_TEXT_FIELDS = {
    "buildings": ("name",),
    "monsters": ("name",),
    "heroes": ("name",),
    "blueprints": ("name",),
    "camp_monsters": ("name",),
    "ruins": ("name",),
    "camps": ("name",),
    "relics": ("name", "desc"),
}


def copy_csv_path(version: str) -> Path:
    return ROOT / "doc" / version / "文案.csv"


def rules_text_path(version: str) -> Path:
    return ROOT / "doc" / version / "规则文案.csv"


def read_copy_rows(path: Path) -> list[dict]:
    with path.open(encoding="utf-8", newline="") as handle:
        rows = list(csv.DictReader(handle))
    if not rows:
        raise SystemExit(f"empty copy table: {path}")
    seen = set()
    for index, row in enumerate(rows, start=2):
        copy_id = (row.get("id") or "").strip()
        text = row.get("text")
        if not copy_id:
            raise SystemExit(f"{path}:{index} missing id")
        if text is None:
            raise SystemExit(f"{path}:{index} missing text")
        if not COPY_ID.fullmatch(copy_id):
            raise SystemExit(f"{path}:{index} id must be UPPER_SNAKE: {copy_id}")
        if copy_id in RESERVED_IDS:
            raise SystemExit(f"{path}:{index} id is a GDScript keyword: {copy_id}")
        if copy_id in seen:
            raise SystemExit(f"{path}:{index} duplicate id {copy_id}")
        seen.add(copy_id)
        row["id"] = copy_id
        row["text"] = text
    return rows


def write_copy_json(rows: list[dict], version: str, output: Path) -> None:
    payload = {
        "version": version,
        "strings": {row["id"]: row["text"] for row in rows},
    }
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def write_copy_constants(rows: list[dict], path: Path = COPY_GD) -> None:
    lines = [CONST_BEGIN]
    for row in rows:
        text = row["text"].replace("\n", " ")
        lines.append(f'const {row["id"]} := "{row["id"]}" ## {text}')
    lines.append(CONST_END)
    block = "\n".join(lines) + "\n"
    source = path.read_text(encoding="utf-8")
    if CONST_BEGIN in source and CONST_END in source:
        start = source.index(CONST_BEGIN)
        end = source.index(CONST_END) + len(CONST_END)
        if end < len(source) and source[end] == "\n":
            end += 1
        source = source[:start] + block + source[end:]
    else:
        marker = "static var _ready := false"
        if marker not in source:
            raise SystemExit(f"{path} missing insertion point for copy ids")
        source = source.replace(marker, block + "\n" + marker, 1)
    path.write_text(source, encoding="utf-8")


def snapshot_rules_text(rules: dict, output: Path) -> int:
    rows = []
    for section, fields in RULES_TEXT_FIELDS.items():
        block = rules.get(section, {})
        if not isinstance(block, dict):
            continue
        for item_id, item in block.items():
            if not isinstance(item, dict):
                continue
            watch = ""
            if section == "relics":
                params = item.get("params", [])
                watch = "params=" + json.dumps(params, ensure_ascii=False)
            for field in fields:
                if field not in item:
                    continue
                rows.append({
                    "section": section,
                    "id": str(item_id),
                    "field": field,
                    "text": str(item[field]),
                    "watch": watch,
                })
    for year, pool in (rules.get("wave_pools") or {}).items():
        if not isinstance(pool, list):
            continue
        for lineup in pool:
            if not isinstance(lineup, dict):
                continue
            rows.append({
                "section": "wave_pools",
                "id": str(lineup.get("id", "")),
                "field": "name",
                "text": str(lineup.get("name", "")),
                "watch": f"year={year}",
            })
    output.parent.mkdir(parents=True, exist_ok=True)
    with output.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=["section", "id", "field", "text", "watch"])
        writer.writeheader()
        writer.writerows(rows)
    return len(rows)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--version", default=DEFAULT_VERSION)
    parser.add_argument("--copy-csv", type=Path)
    parser.add_argument("--output", type=Path, default=COPY_JSON)
    parser.add_argument("--rules", type=Path, default=RULES_JSON)
    parser.add_argument("--rules-text", type=Path)
    args = parser.parse_args()

    copy_csv = args.copy_csv or copy_csv_path(args.version)
    rules_text = args.rules_text or rules_text_path(args.version)
    rows = read_copy_rows(copy_csv)
    write_copy_json(rows, args.version, args.output)
    write_copy_constants(rows)
    rules = json.loads(args.rules.read_text(encoding="utf-8"))
    count = snapshot_rules_text(rules, rules_text)
    print(f"exported {len(rows)} copy strings -> {args.output}")
    print(f"wrote {len(rows)} copy constants -> {COPY_GD}")
    print(f"snapshotted {count} rules text rows -> {rules_text}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
