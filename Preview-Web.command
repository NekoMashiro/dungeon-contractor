#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"

find_godot() {
  if [[ -n "${GODOT:-}" && -x "$GODOT" ]]; then
    print -r -- "$GODOT"
    return
  fi
  if command -v godot >/dev/null 2>&1; then
    command -v godot
    return
  fi
  local candidate
  for candidate in \
    /Applications/Godot.app/Contents/MacOS/Godot \
    "$HOME/Applications/Godot.app/Contents/MacOS/Godot"
  do
    if [[ -x "$candidate" ]]; then
      print -r -- "$candidate"
      return
    fi
  done
  print -u2 "未找到 Godot 4.8。请先安装标准版编辑器，或设置 GODOT 指向可执行文件。"
  exit 1
}

PYTHON_BIN="${PYTHON:-}"
if [[ -z "$PYTHON_BIN" ]]; then
  if command -v python3 >/dev/null 2>&1; then
    PYTHON_BIN="$(command -v python3)"
  elif command -v python >/dev/null 2>&1; then
    PYTHON_BIN="$(command -v python)"
  else
    print -u2 "未找到 Python 3。预览脚本需要 Python 标准库。"
    exit 1
  fi
fi

GODOT_BIN="$(find_godot)"
mkdir -p build/web
"$PYTHON_BIN" -X utf8 tools/export_rules.py
"$PYTHON_BIN" -X utf8 tools/export_copy.py
"$GODOT_BIN" --headless --path game --import
"$GODOT_BIN" --headless --path game --export-release Web ../build/web/index.html
exec "$PYTHON_BIN" tools/preview.py "$@"
