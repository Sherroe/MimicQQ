@echo off
title MimicQQ - Demo
cd /d "%~dp0"
python -B -u chat.py --demo
if errorlevel 1 pause
