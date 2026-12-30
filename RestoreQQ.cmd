@echo off
title MimicQQ - Restore QQ
cd /d "%~dp0"
python -B -u window_guard.py --restore
if errorlevel 1 pause
