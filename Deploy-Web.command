#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"

PYTHON_BIN="${PYTHON:-}"
if [[ -z "$PYTHON_BIN" ]]; then
  if command -v python3 >/dev/null 2>&1; then
    PYTHON_BIN="$(command -v python3)"
  elif command -v python >/dev/null 2>&1; then
    PYTHON_BIN="$(command -v python)"
  else
    print -u2 "未找到 Python 3。"
    exit 1
  fi
fi

exec "$PYTHON_BIN" -X utf8 tools/deploy.py "$@"
