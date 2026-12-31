"""Compare copy tables across versions and flag rules text that drifted from watched values."""
from __future__ import annotations

import argparse
import csv
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def read_copy(path: Path) -> dict[str, dict]:
    with path.open(encoding="utf-8", newline="") as handle:
        return {row["id"]: row for row in csv.DictReader(handle)}


def read_rules_text(path: Path) -> dict[tuple[str, str, str], dict]:
    with path.open(encoding="utf-8", newline="") as handle:
        rows = {}
        for row in csv.DictReader(handle):
            rows[(row["section"], row["id"], row["field"])] = row
        return rows


def copy_diff(old: dict[str, dict], new: dict[str, dict]) -> dict:
    added = sorted(set(new) - set(old))
    removed = sorted(set(old) - set(new))
    changed = []
    unchanged = 0
    for copy_id in sorted(set(old) & set(new)):
        if old[copy_id]["text"] != new[copy_id]["text"]:
            changed.append({
                "id": copy_id,
                "from": old[copy_id]["text"],
                "to": new[copy_id]["text"],
                "screen": new[copy_id].get("screen", ""),
            })
        else:
            unchanged += 1
    return {
        "added": added,
        "removed": removed,
        "changed": changed,
        "unchanged": unchanged,
    }


def rules_text_diff(old: dict, new: dict) -> dict:
    added = sorted(set(new) - set(old))
    removed = sorted(set(old) - set(new))
    changed = []
    stale = []
    for key in sorted(set(old) & set(new)):
        old_row, new_row = old[key], new[key]
        text_changed = old_row["text"] != new_row["text"]
        watch_changed = (old_row.get("watch") or "") != (new_row.get("watch") or "")
        if text_changed:
            changed.append({
                "section": key[0],
                "id": key[1],
                "field": key[2],
                "from": old_row["text"],
                "to": new_row["text"],
            })
        elif watch_changed and key[2] == "desc":
            stale.append({
                "section": key[0],
                "id": key[1],
                "field": key[2],
                "text": new_row["text"],
                "watch_from": old_row.get("watch", ""),
                "watch_to": new_row.get("watch", ""),
            })
    return {
        "added": [{"section": a, "id": b, "field": c} for a, b, c in added],
        "removed": [{"section": a, "id": b, "field": c} for a, b, c in removed],
        "changed": changed,
        "stale_desc": stale,
    }


def render_markdown(base_version: str, current_version: str, copy_report: dict, rules_report: dict) -> str:
    lines = [
        f"# 文案对照 · {base_version} → {current_version}",
        "",
        "用于检查上一版文案在本版逻辑或数值变化后是否仍然适用。",
        "",
        "## 界面与提示文案",
        "",
        f"- 未改：{copy_report['unchanged']}",
        f"- 改写：{len(copy_report['changed'])}",
        f"- 新增：{len(copy_report['added'])}",
        f"- 删除：{len(copy_report['removed'])}",
        "",
    ]
    if copy_report["changed"]:
        lines += ["### 改写", "", "| id | 旧文案 | 新文案 |", "|---|---|---|"]
        for row in copy_report["changed"]:
            lines.append(f"| `{row['id']}` | {row['from']} | {row['to']} |")
        lines.append("")
    if copy_report["added"]:
        lines += ["### 新增", ""] + [f"- `{copy_id}`" for copy_id in copy_report["added"]] + [""]
    if copy_report["removed"]:
        lines += ["### 删除", ""] + [f"- `{copy_id}`" for copy_id in copy_report["removed"]] + [""]

    lines += [
        "## 规则表名称与说明",
        "",
        f"- 改写：{len(rules_report['changed'])}",
        f"- 参数已变但说明未改：{len(rules_report['stale_desc'])}",
        "",
    ]
    if rules_report["stale_desc"]:
        lines += [
            "### 需要复查的说明",
            "",
            "这些条目的监视值（通常是遗物参数）已经变了，但 `desc` 还是上一版原文。",
            "",
            "| 对象 | 现行说明 | 旧监视值 | 新监视值 |",
            "|---|---|---|---|",
        ]
        for row in rules_report["stale_desc"]:
            lines.append(
                f"| `{row['section']}.{row['id']}.{row['field']}` | {row['text']} | {row['watch_from']} | {row['watch_to']} |"
            )
        lines.append("")
    if rules_report["changed"]:
        lines += ["### 名称或说明已改", "", "| 对象 | 旧 | 新 |", "|---|---|---|"]
        for row in rules_report["changed"]:
            lines.append(f"| `{row['section']}.{row['id']}.{row['field']}` | {row['from']} | {row['to']} |")
        lines.append("")
    if not copy_report["changed"] and not copy_report["added"] and not copy_report["removed"] \
            and not rules_report["changed"] and not rules_report["stale_desc"]:
        lines.append("两版文案一致，且没有发现参数变了但说明未改的条目。")
        lines.append("")
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", default="0.0.3", help="previous version folder under doc/")
    parser.add_argument("--current", default="0.0.3", help="current version folder under doc/")
    parser.add_argument("--output", type=Path, help="optional markdown report path")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()

    base_copy = ROOT / "doc" / args.base / "文案.csv"
    current_copy = ROOT / "doc" / args.current / "文案.csv"
    base_rules = ROOT / "doc" / args.base / "规则文案.csv"
    current_rules = ROOT / "doc" / args.current / "规则文案.csv"
    for path in (base_copy, current_copy, base_rules, current_rules):
        if not path.exists():
            raise SystemExit(f"missing {path}")

    copy_report = copy_diff(read_copy(base_copy), read_copy(current_copy))
    rules_report = rules_text_diff(read_rules_text(base_rules), read_rules_text(current_rules))
    payload = {
        "base": args.base,
        "current": args.current,
        "copy": copy_report,
        "rules_text": rules_report,
    }
    if args.json:
        print(json.dumps(payload, ensure_ascii=False, indent=2))
    else:
        markdown = render_markdown(args.base, args.current, copy_report, rules_report)
        if args.output:
            args.output.write_text(markdown, encoding="utf-8")
            print(f"wrote {args.output}")
        else:
            print(markdown)
    return 0


if __name__ == "__main__":
    sys.exit(main())
