@echo off
setlocal
cd /d "%~dp0"
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\setup_addons.ps1"
if errorlevel 1 (
  echo.
  echo Addon setup failed. Review the messages above.
  pause
  exit /b 1
)
echo.
echo Addons staged successfully. Reopen Godot and allow import to finish.
pause
