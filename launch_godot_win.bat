@echo off
setlocal
set "PROJECT=%~dp0godot_project"
if defined GODOT_BIN goto check
set "GODOT_BIN=%~dp0Godot_v4.8-stable_win64.exe"
if exist "%GODOT_BIN%" goto launch
for /d %%D in ("%LOCALAPPDATA%\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_*") do (
    if exist "%%~fD\Godot_v4.8-stable_win64.exe" (
        set "GODOT_BIN=%%~fD\Godot_v4.8-stable_win64.exe"
        goto launch
    )
)
set "GODOT_BIN=godot.exe"
:check
if exist "%GODOT_BIN%" goto launch
where /q "%GODOT_BIN%"
if errorlevel 1 (
    echo Godot 4.8 was not found. Install Godot or set GODOT_BIN to its executable.
    exit /b 1
)
:launch
if /i "%~1"=="--editor" goto run
if not exist "%PROJECT%\.godot\imported\" (
    start "" /wait "%GODOT_BIN%" --headless --path "%PROJECT%" --import
    if errorlevel 1 exit /b 1
)
:run
start "" "%GODOT_BIN%" --path "%PROJECT%" %*
exit /b %errorlevel%
