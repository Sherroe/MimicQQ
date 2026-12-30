@echo off
title MimicQQ - Focus Test
cd /d "%~dp0.." || exit /b 1
python -u bridge.py --focus-test
pause
