@echo off
title S2C Go Desktop Companion
cd /d "%~dp0"
where node >nul 2>nul
if %errorlevel% neq 0 (
  echo [ERROR] Node.js 18+ tidak ditemukan. Silakan install Node.js dari https://nodejs.org
  pause
  exit /b 1
)
echo Starting S2C Go Desktop Companion...
node server.js
pause
