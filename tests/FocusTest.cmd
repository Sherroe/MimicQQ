@echo off
setlocal
title MimicQQ - Focus Test
call "%~dp0..\scripts\run.cmd" focus
set "result=%errorlevel%"
pause
exit /b %result%
