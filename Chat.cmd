@echo off
setlocal
call "%~dp0scripts\run.cmd" chat
set "result=%errorlevel%"
if not "%result%"=="0" pause
exit /b %result%
