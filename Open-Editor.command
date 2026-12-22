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

GODOT_BIN="$(find_godot)"
exec "$GODOT_BIN" --editor --path "$PWD/game"
