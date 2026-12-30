@echo off
title MimicQQ - VS Code
cd /d "%~dp0"
python -B -u bridge.py
if errorlevel 1 pause
