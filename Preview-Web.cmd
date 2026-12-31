@echo off
cd /d "%~dp0"
set "GODOT=%LOCALAPPDATA%\Programs\Godot\4.8\Godot_v4.8-stable_win64_console.exe"
if not exist build\web mkdir build\web
python -X utf8 tools\export_rules.py || goto failed
python -X utf8 tools\export_copy.py || goto failed
"%GODOT%" --headless --path game --import || goto failed
"%GODOT%" --headless --path game --export-release Web ../build/web/index.html || goto failed
python tools\preview.py || goto failed
exit /b 0
:failed
pause
exit /b 1
