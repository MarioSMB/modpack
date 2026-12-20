@echo off
rem PICO-8 Cart Converter: double-click to convert .p8.png carts into .p8 files for the SMB Game Boy.
rem Options: --browser (normal browser tab), --no-open, --port N, --keep-alive
setlocal
where node >nul 2>nul
if errorlevel 1 (
  echo Node.js 20 or newer is required. Install it from https://nodejs.org/ and try again.
  pause
  exit /b 1
)
title PICO-8 Cart Converter
node "%~dp0converter-gui\server.mjs" %*
if errorlevel 1 pause
