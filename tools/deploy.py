"""Export the Web build and publish it to the playtest server."""
from argparse import ArgumentParser
from pathlib import Path
import os
import shutil
import socket
import subprocess
import sys
import time
import urllib.error
import urllib.request


ROOT = Path(__file__).resolve().parents[1]
WEB = ROOT / "build" / "web"
DEFAULT_HOST = "43.143.199.210"
DEFAULT_USER = "ubuntu"
DEFAULT_KEY = ROOT / "haroldyhli.pem"
DEFAULT_PORT = 3000
DEFAULT_LOG_PORT = 3001
DEFAULT_DOWNLOAD_PORT = 3002
REMOTE_DIR = "dungeon-contractor"


def fail(message):
    raise SystemExit(message)


def run(command, **kwargs):
    print("+", " ".join(str(part) for part in command), flush=True)
    subprocess.run(command, check=True, **kwargs)


def find_godot():
    configured = os.environ.get("GODOT", "")
    if configured and Path(configured).is_file() and os.access(configured, os.X_OK):
        return configured
    found = shutil.which("godot")
    if found:
        return found
    for candidate in (
        Path("/Applications/Godot.app/Contents/MacOS/Godot"),
        Path.home() / "Applications/Godot.app/Contents/MacOS/Godot",
        Path(os.environ.get("LOCALAPPDATA", "")) / "Programs/Godot/4.8/Godot_v4.8-stable_win64_console.exe",
    ):
        if candidate.is_file():
            return str(candidate)
    fail("未找到 Godot 4.8。请先安装标准版编辑器，或设置 GODOT 指向可执行文件。")


def find_python():
    return sys.executable or shutil.which("python3") or shutil.which("python") or fail("未找到 Python 3。")


def ssh_base(key, user, host):
    return [
        "ssh",
        "-i", str(key),
        "-o", "IdentitiesOnly=yes",
        "-o", "StrictHostKeyChecking=accept-new",
        "-o", "BatchMode=yes",
        f"{user}@{host}",
    ]


def export_web(python_bin, godot_bin):
    WEB.mkdir(parents=True, exist_ok=True)
    run([python_bin, "-X", "utf8", str(ROOT / "tools" / "export_rules.py")], cwd=ROOT)
    run([python_bin, "-X", "utf8", str(ROOT / "tools" / "export_copy.py")], cwd=ROOT)
    run([godot_bin, "--headless", "--path", str(ROOT / "game"), "--import"], cwd=ROOT)
    run([
        godot_bin, "--headless", "--path", str(ROOT / "game"),
        "--export-release", "Web", str(WEB / "index.html"),
    ], cwd=ROOT)
    if not (WEB / "index.html").is_file() or not (WEB / "index.wasm").is_file():
        fail("Web 导出失败，未生成 build/web/index.html 或 index.wasm。")


def remote_script(port, log_port, download_port):
    return f"""
set -euo pipefail
mkdir -p "$HOME/{REMOTE_DIR}/web" "$HOME/{REMOTE_DIR}/playtest-logs"
install -m 644 /tmp/dungeon-serve_web.py "$HOME/{REMOTE_DIR}/serve_web.py"
install -m 644 /tmp/dungeon-log_server.py "$HOME/{REMOTE_DIR}/log_server.py"

stop_pid() {{
  local pid_file="$1"
  if [[ -f "$pid_file" ]]; then
    local old_pid
    old_pid="$(cat "$pid_file" || true)"
    if [[ -n "$old_pid" ]] && kill -0 "$old_pid" 2>/dev/null; then
      kill "$old_pid" || true
      sleep 0.4
    fi
    rm -f "$pid_file"
  fi
}}

ensure_free() {{
  local listen_port="$1"
  if command -v ss >/dev/null 2>&1 && ss -lnt | grep -Eq ":${{listen_port}}[[:space:]]"; then
    echo "Port ${{listen_port}} is still occupied after stopping the previous dungeon service." >&2
    ss -lntp | grep -E ":${{listen_port}}[[:space:]]" >&2 || true
    exit 1
  fi
}}

stop_pid "$HOME/{REMOTE_DIR}/server.pid"
stop_pid "$HOME/{REMOTE_DIR}/log_server.pid"
stop_pid "$HOME/{REMOTE_DIR}/log_download.pid"
ensure_free {port}
ensure_free {log_port}
ensure_free {download_port}

nohup python3 "$HOME/{REMOTE_DIR}/serve_web.py" --root "$HOME/{REMOTE_DIR}/web" --bind 0.0.0.0 --port {port} >"$HOME/{REMOTE_DIR}/server.log" 2>&1 &
echo $! >"$HOME/{REMOTE_DIR}/server.pid"
nohup python3 "$HOME/{REMOTE_DIR}/log_server.py" --bind 0.0.0.0 --port {log_port} --dir "$HOME/{REMOTE_DIR}/playtest-logs" >"$HOME/{REMOTE_DIR}/log_server.log" 2>&1 &
echo $! >"$HOME/{REMOTE_DIR}/log_server.pid"
nohup python3 -m http.server {download_port} --bind 0.0.0.0 --directory "$HOME/{REMOTE_DIR}/playtest-logs" >"$HOME/{REMOTE_DIR}/log_download.log" 2>&1 &
echo $! >"$HOME/{REMOTE_DIR}/log_download.pid"
sleep 0.4
if ! kill -0 "$(cat "$HOME/{REMOTE_DIR}/server.pid")" 2>/dev/null; then
  echo "Remote game server failed to start." >&2
  cat "$HOME/{REMOTE_DIR}/server.log" >&2 || true
  exit 1
fi
if ! kill -0 "$(cat "$HOME/{REMOTE_DIR}/log_server.pid")" 2>/dev/null; then
  echo "Remote log server failed to start." >&2
  cat "$HOME/{REMOTE_DIR}/log_server.log" >&2 || true
  exit 1
fi
if ! kill -0 "$(cat "$HOME/{REMOTE_DIR}/log_download.pid")" 2>/dev/null; then
  echo "Remote log download server failed to start." >&2
  cat "$HOME/{REMOTE_DIR}/log_download.log" >&2 || true
  exit 1
fi
curl -fsS -o /dev/null "http://127.0.0.1:{port}/"
curl -fsS -o /dev/null "http://127.0.0.1:{log_port}/health"
curl -fsS -o /dev/null "http://127.0.0.1:{download_port}/"
echo "REMOTE_OK"
"""


def publish(key, user, host, port, log_port, download_port):
    ssh = ssh_base(key, user, host)
    scp = [
        "scp",
        "-i", str(key),
        "-o", "IdentitiesOnly=yes",
        "-o", "StrictHostKeyChecking=accept-new",
        "-o", "BatchMode=yes",
    ]
    run(ssh + [f"mkdir -p ~/{REMOTE_DIR}/web"])
    run([
        "rsync", "-az", "--delete",
        "-e", f"ssh -i {key} -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new -o BatchMode=yes",
        f"{WEB}/", f"{user}@{host}:~/{REMOTE_DIR}/web/",
    ])
    run(scp + [str(ROOT / "tools" / "serve_web.py"), f"{user}@{host}:/tmp/dungeon-serve_web.py"])
    run(scp + [str(ROOT / "tools" / "log_server.py"), f"{user}@{host}:/tmp/dungeon-log_server.py"])
    print("+ ssh ... bash -s  # restart remote static and log servers", flush=True)
    subprocess.run(ssh + ["bash", "-s"], input=remote_script(port, log_port, download_port), text=True, check=True)


def check_public(host, port):
    url = f"http://{host}:{port}/"
    try:
        with urllib.request.urlopen(url, timeout=8) as response:
            body = response.read(64)
            if response.status != 200 or b"<html" not in body.lower() and b"<!doctype" not in body.lower():
                return False, f"{url} 返回了非页面内容（HTTP {response.status}）。"
            return True, url
    except (urllib.error.URLError, TimeoutError, socket.timeout) as error:
        return False, f"{url} 外网访问失败：{error}"


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--host", default=DEFAULT_HOST)
    parser.add_argument("--user", default=DEFAULT_USER)
    parser.add_argument("--key", default=str(DEFAULT_KEY))
    parser.add_argument("--port", type=int, default=DEFAULT_PORT)
    parser.add_argument("--log-port", type=int, default=DEFAULT_LOG_PORT)
    parser.add_argument("--download-port", type=int, default=DEFAULT_DOWNLOAD_PORT)
    parser.add_argument("--skip-export", action="store_true", help="Upload the existing build/web export.")
    args = parser.parse_args()

    key = Path(args.key).expanduser().resolve()
    if not key.is_file():
        fail(f"找不到密钥文件：{key}")
    os.chmod(key, 0o600)

    python_bin = find_python()
    if not args.skip_export:
        export_web(python_bin, find_godot())
    elif not (WEB / "index.html").is_file():
        fail("没有可上传的 build/web。请先导出，或去掉 --skip-export。")

    publish(key, args.user, args.host, args.port, args.log_port, args.download_port)
    ok, detail = check_public(args.host, args.port)
    print(
        f"已部署到服务器目录 ~/{REMOTE_DIR} 。游戏 {args.port}，日志接收 {args.log_port}，日志下载 {args.download_port}。",
        flush=True,
    )
    if ok:
        print(f"试玩地址：{detail}", flush=True)
        return
    print(detail, flush=True)
    print(
        f"服务器本机已能打开页面。若外网仍超时，请在云服务器安全组放行 TCP {args.port}。",
        flush=True,
    )
    time.sleep(0)


if __name__ == "__main__":
    main()
