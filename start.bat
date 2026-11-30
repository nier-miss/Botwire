@echo off
REM ===========================================================================
REM  Botwire - Inkling 2 Mini launcher
REM
REM  All the logic is in launcher.ps1 next to this file. Double-click this.
REM
REM  Options are passed straight through, for example:
REM    start.bat -Auto
REM    start.bat -Model IQ3_S -Ctx 131072 -Kv q8_0
REM    start.bat -Vision on
REM    start.bat -Engine cuda12
REM    start.bat -Port 8081 -NoBrowser
REM
REM  If Windows blocks the script because this folder came from a zip:
REM    powershell -Command "Unblock-File .\start.bat, .\launcher.ps1"
REM ===========================================================================
setlocal
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0launcher.ps1" %*
set RC=%ERRORLEVEL%
if not "%RC%"=="0" (
  echo.
  echo   launcher exited with code %RC%
  pause
)
endlocal
