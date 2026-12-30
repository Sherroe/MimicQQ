@echo off
setlocal
title MimicQQ - VS Code
call "%~dp0scripts\run.cmd" vscode
set "result=%errorlevel%"
if not "%result%"=="0" pause
exit /b %result%
