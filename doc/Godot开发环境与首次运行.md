# 地城承包商 · Godot 首次运行

在仓库根目录操作。Windows 与 macOS 各有一对可双击入口。

| 入口 | 用途 |
| --- | --- |
| [Open-Editor.cmd](../Open-Editor.cmd) / [Open-Editor.command](../Open-Editor.command) | 用 Godot 4.8 标准版打开工程。首次导入请等进度结束 |
| [Preview-Web.cmd](../Preview-Web.cmd) / [Preview-Web.command](../Preview-Web.command) | 从磁盘重新导出 Web 版，启动仅限本机的服务并打开默认浏览器 |
| [Deploy-Web.cmd](../Deploy-Web.cmd) / [Deploy-Web.command](../Deploy-Web.command) | 重新导出 Web 版，并发布到试玩服务器的 3000 端口 |

Windows 在文件资源管理器中打开 `D:\DungeonContractor`。macOS 在 Finder 中打开本仓库；若首次双击 `.command` 被拦截，在终端执行 `chmod +x Open-Editor.command Preview-Web.command` 后再试。

## 第一次打开编辑器

1. 双击对应平台的 Open-Editor 入口。若没有自动打开场景，在左下角文件系统双击 `main.tscn`。
2. 按 F5 运行项目。在左侧选择金矿，点击核心左上方的空地。右侧出现新工程，表示下单成功。按 F8 停止。
3. 主界面在运行时绘制，编辑器的 2D 视口可能为空。双击 `main.gd` 查看操作流程。经营面板、敌情、年报和地图分别在 `ui/hud.gd`、`ui/intel.gd`、`ui/report.gd` 和 `ui/board.gd`。Ctrl+Z 撤销，Ctrl+S 保存。macOS 上对应 Command+Z、Command+S。
4. 如需切换编辑器语言，在 Editor → Editor Settings 中搜索 Language，选择简体中文并按提示重启。

## 浏览器预览

保存修改后双击对应平台的 Preview-Web 入口。保持终端窗口打开。若浏览器未自动打开，复制终端中的预览地址。默认使用本机 `127.0.0.1:3000`。如果端口已被占用，关闭之前的预览后重试，或在已导出 Web 版后运行 `python3 tools/preview.py --port 3001`。按 Ctrl+C 停止，改动后重新启动预览。直接双击导出的 HTML 可能无法加载 Wasm。

在云端导出 Web 版后，从仓库根目录运行 `python3 tools/preview.py --no-open`，再通过 Codex 转发云端的 `3000` 端口访问。若环境已配置 HTTP 预览，可用 `--bind 0.0.0.0 --port 3000 --no-open`（将端口替换为环境配置的 HTTP 端口），通过该端口对应的预览链接访问。

三年试玩的基础流程见 [v0.0.1 开发与验收](0.0.1/地城承包商_v0.0.1_开发与验收.md)，当前版本规则见[文档索引](../agend.md#设计文档)。预览脚本会自动转表。如果只用编辑器，改过数值表后先在仓库根目录运行 `python3 -X utf8 tools/export_rules.py`，再重新运行游戏。刷新页面会重开，不保留进度。

## 发布到试玩服务器

把密钥放在仓库根目录的 `haroldyhli.pem`。该文件已被 Git 忽略，不要提交，也不要上传到服务器。在仓库根目录运行 `python3 -X utf8 tools/deploy.py`，或双击对应平台的 Deploy-Web 入口。脚本会转表、导出 Web 版、同步到服务器 `~/dungeon-contractor/web`，并启动三个服务：`3000` 提供试玩页面，`3001` 接收日志，`3002` 用 Python 静态服务开放 `~/dungeon-contractor/playtest-logs`。完成后访问 `http://43.143.199.210:3000/`，日志目录在 `http://43.143.199.210:3002/`。若本机已有导出结果，可加 `--skip-export` 只上传。云服务器安全组需要放行 TCP 3000、3001 和 3002。

年报生成后，以及确认重开、销毁旧对局前，游戏会把当前对局日志异步上传到 `http://<游戏主机>:3001/v1/logs`。同一对局用独立 `game_id` 标识，服务器按 `snapshot_seq` 只保留最新一份，文件名为 `<game_id>.json`。手动导出仍然可用。本机调试可先运行 `python3 tools/log_server.py`，再用 `python3 -m http.server 3002 --bind 127.0.0.1 --directory build/playtest-logs` 查看。

## 本机配置

- Windows 编辑器位于 `%LOCALAPPDATA%\Programs\Godot\4.8\Godot_v4.8-stable_win64.exe`。启动脚本使用此路径，无需修改 PATH 或安装 .NET。
- macOS 可用 Homebrew 安装：`brew install --cask godot`。编辑器位于 `/Applications/Godot.app`，命令行入口为 `godot`。启动脚本会依次查找 `GODOT` 环境变量、`PATH` 中的 `godot`，以及 `/Applications/Godot.app`。
- 工程入口为 [game/project.godot](../game/project.godot)，使用 Compatibility 渲染。若手动打开项目管理器，请选导入并指向此文件。
- Web 预设使用单线程，未启用扩展。Windows 调试和发布模板位于 `%APPDATA%\Godot\export_templates\4.8.stable\`；macOS 位于 `~/Library/Application Support/Godot/export_templates/4.8.stable/`。完整平台模板包未安装时，若需其他平台，再使用编辑器的导出模板管理器安装同版完整包。
- 预览脚本使用本机 Python 3 标准库。生成的 `build/web/` 和 `game/.godot/` 已加入 Git 忽略规则。
- 若换机器，按 [Godot 官方版本页](https://godotengine.org/download/archive/4.8-stable/) 安装同版标准编辑器与导出模板，并确保脚本中的安装路径和 Python 命令可用。
