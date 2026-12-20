@echo off
call "%~dp0launch_godot_win.bat" --script res://scripts/fish_gallery.gd
exit /b %errorlevel%
