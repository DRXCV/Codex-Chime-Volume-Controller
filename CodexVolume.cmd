@echo off
rem Double-click to open the Codex notification volume window.
rem Or run from a command prompt with options, e.g.  CodexVolume.cmd -Volume 20
if "%~1"=="" (
  start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%~dp0CodexVolume.ps1"
) else (
  powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0CodexVolume.ps1" %*
)
