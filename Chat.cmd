@echo off
setlocal
set "PYW=%LocalAppData%\Programs\Python\Python314\pythonw.exe"
if not exist "%PYW%" set "PYW=pythonw.exe"
start "" /D "%~dp0." "%PYW%" -B "%~dp0chat.py"
