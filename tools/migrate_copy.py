"""One-shot extractor: move Chinese string literals into doc/<version>/文案.csv."""
from __future__ import annotations

import argparse
import csv
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GAME = ROOT / "game"
VERSION = "0.0.3"
COPY_CSV = ROOT / "doc" / VERSION / "文案.csv"

HAN = re.compile(r"[\u4e00-\u9fff]")
SKIP_FILES = {"copy.gd"}
CONST_START = re.compile(r"^const\s+([A-Za-z_][A-Za-z0-9_]*)\s*:?=")


def iter_gd_files() -> list[Path]:
    files = []
    for path in sorted(GAME.rglob("*.gd")):
        if "/tests/" in str(path).replace("\\", "/") or path.name in SKIP_FILES:
            continue
        files.append(path)
    return files


def unescape_gd(inner: str) -> str:
    out = []
    i = 0
    while i < len(inner):
        ch = inner[i]
        if ch != "\\" or i + 1 >= len(inner):
            out.append(ch)
            i += 1
            continue
        nxt = inner[i + 1]
        mapping = {"n": "\n", "t": "\t", "r": "\r", '"': '"', "'": "'", "\\": "\\"}
        out.append(mapping.get(nxt, nxt))
        i += 2
    return "".join(out)


def iter_string_spans(line: str) -> list[tuple[int, int, str]]:
    """Return (start, end, inner) for double-quoted strings outside comments."""
    spans = []
    i = 0
    in_string = False
    start = 0
    inner = []
    while i < len(line):
        ch = line[i]
        if in_string:
            if ch == "\\" and i + 1 < len(line):
                inner.append(ch)
                inner.append(line[i + 1])
                i += 2
                continue
            if ch == '"':
                spans.append((start, i + 1, "".join(inner)))
                in_string = False
                inner = []
                i += 1
                continue
            inner.append(ch)
            i += 1
            continue
        if ch == "#":
            break
        if ch == '"':
            in_string = True
            start = i
            inner = []
        i += 1
    return spans


def collect() -> tuple[list[dict], dict[str, str]]:
    text_to_id: dict[str, str] = {}
    rows: list[dict] = []
    next_id = 1
    for path in iter_gd_files():
        rel = str(path.relative_to(GAME))
        for line in path.read_text(encoding="utf-8").splitlines():
            if line.strip().startswith("#"):
                continue
            for _start, _end, inner in iter_string_spans(line):
                text = unescape_gd(inner)
                if not HAN.search(text):
                    continue
                if inner in text_to_id:
                    continue
                copy_id = f"c{next_id:04d}"
                next_id += 1
                text_to_id[inner] = copy_id
                rows.append({
                    "id": copy_id,
                    "text": text,
                    "screen": rel,
                    "note": "",
                    "watch": "",
                })
    return rows, text_to_id


def rewrite_line(line: str, text_to_id: dict[str, str]) -> tuple[str, bool]:
    if line.strip().startswith("#"):
        return line, False
    spans = iter_string_spans(line)
    if not spans:
        return line, False
    changed = False
    pieces = []
    cursor = 0
    for start, end, inner in spans:
        pieces.append(line[cursor:start])
        copy_id = text_to_id.get(inner)
        if copy_id:
            pieces.append(f'Copy.t("{copy_id}")')
            changed = True
        else:
            pieces.append(line[start:end])
        cursor = end
    pieces.append(line[cursor:])
    return "".join(pieces), changed


def statement_contains_copy(lines: list[str], start: int) -> bool:
    depth = 0
    seen_open = False
    for index in range(start, len(lines)):
        line = lines[index]
        if "Copy.t(" in line:
            return True
        for ch in line:
            if ch in "{[(":
                depth += 1
                seen_open = True
            elif ch in "}])":
                depth -= 1
        if seen_open and depth <= 0:
            return False
        if not seen_open and index > start:
            return False
        if not seen_open and line.rstrip().endswith((":=", "=")):
            continue
        if not seen_open:
            return False
    return False


def relax_const_tables(body: str) -> str:
    lines = body.splitlines(keepends=True)
    index = 0
    while index < len(lines):
        match = CONST_START.match(lines[index])
        if match and statement_contains_copy(lines, index):
            lines[index] = "static var " + lines[index][len("const "):]
        index += 1
    return "".join(lines)


def insert_preload(body: str) -> str:
    lines = body.splitlines(keepends=True)
    insert_at = 0
    for index, line in enumerate(lines):
        if line.startswith("extends ") or line.startswith("class_name "):
            insert_at = index + 1
            break
    if insert_at < len(lines) and lines[insert_at].startswith("##"):
        insert_at += 1
    lines.insert(insert_at, 'const Copy = preload("res://copy.gd")\n')
    return "".join(lines)


def rewrite(text_to_id: dict[str, str]) -> int:
    changed_files = 0
    for path in iter_gd_files():
        original = path.read_text(encoding="utf-8")
        new_lines = []
        file_changed = False
        for line in original.splitlines(keepends=True):
            newline = ""
            core = line
            if core.endswith("\n"):
                newline = "\n"
                core = core[:-1]
                if core.endswith("\r"):
                    newline = "\r\n"
                    core = core[:-1]
            rewritten, changed = rewrite_line(core, text_to_id)
            file_changed = file_changed or changed
            new_lines.append(rewritten + newline)
        if not file_changed:
            continue
        body = "".join(new_lines)
        body = relax_const_tables(body)
        if 'preload("res://copy.gd")' not in body:
            body = insert_preload(body)
        path.write_text(body, encoding="utf-8")
        changed_files += 1
    return changed_files


def leftover_literals() -> list[str]:
    leftovers = []
    for path in iter_gd_files():
        rel = str(path.relative_to(GAME))
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
            if line.strip().startswith("#"):
                continue
            for _start, _end, inner in iter_string_spans(line):
                if HAN.search(unescape_gd(inner)):
                    leftovers.append(f"{rel}:{number}: {inner}")
    return leftovers


def write_csv(rows: list[dict]) -> None:
    COPY_CSV.parent.mkdir(parents=True, exist_ok=True)
    with COPY_CSV.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=["id", "text", "screen", "note", "watch"])
        writer.writeheader()
        writer.writerows(rows)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--force", action="store_true")
    args = parser.parse_args()

    rows, text_to_id = collect()
    print(f"collected {len(rows)} unique Chinese strings")
    if args.dry_run:
        for row in rows[:12]:
            print(f"  {row['id']} [{row['screen']}] {row['text']}")
        print("  ...")
        return
    if COPY_CSV.exists() and not args.force:
        raise SystemExit(f"{COPY_CSV} already exists; pass --force to overwrite")
    write_csv(rows)
    files = rewrite(text_to_id)
    leftovers = leftover_literals()
    print(f"wrote {len(rows)} copy rows to {COPY_CSV}")
    print(f"rewrote {files} scripts")
    if leftovers:
        print(f"leftover Chinese literals: {len(leftovers)}")
        for item in leftovers[:20]:
            print("  " + item)
        raise SystemExit(1)


if __name__ == "__main__":
    main()
