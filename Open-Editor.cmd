@echo off
cd /d "%~dp0"
start "" "%LOCALAPPDATA%\Programs\Godot\4.8\Godot_v4.8-stable_win64.exe" --editor --path "%CD%\game"
