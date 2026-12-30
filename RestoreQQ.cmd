@echo off
setlocal
title MimicQQ - Restore QQ
call "%~dp0scripts\run.cmd" restore
set "result=%errorlevel%"
if not "%result%"=="0" pause
exit /b %result%
