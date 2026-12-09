@echo off
if not exist "%~dp0CursorStudio.ps1" (
  echo Please extract all files first, and run this file from the extracted folder.
  pause
  exit /b 1
)
start "" powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0CursorStudio.ps1"
