@echo off
setlocal
cd /d "%~dp0.." || exit /b 1
set "minor=10"
if /i "%~1"=="vscode" set "minor=11"
set "check=import sys; sys.exit(sys.version_info[:2] < (3,%minor%))"

for %%P in (".venv\Scripts\python.exe" "python.exe" "py.exe") do (
    set runner="%%~P"
    if /i "%%~P"=="py.exe" set "runner=py.exe -3"
    call :check
    if not errorlevel 1 goto ready
)
for /d %%P in ("%LocalAppData%\Programs\Python\Python*" "%ProgramFiles%\Python*") do (
    if exist "%%~fP\python.exe" (
        set runner="%%~fP\python.exe"
        call :check
        if not errorlevel 1 goto ready
    )
)
echo Python 3.%minor% or later required. Install Python for Windows and enable Add Python to PATH.
exit /b 1

:check
%runner% -B -c "%check%" >nul 2>&1
exit /b %errorlevel%

:ready
if /i "%~1"=="chat" goto chat
if /i "%~1"=="vscode" goto vscode
if /i "%~1"=="restore" %runner% -B -u window_guard.py --restore
if /i "%~1"=="focus" %runner% -B -u bridge.py --focus-test
exit /b %errorlevel%

:chat
%runner% -B -c "import sys, subprocess; from pathlib import Path; subprocess.Popen([str(Path(sys.executable).with_name('pythonw.exe')), '-B', 'chat.py'])"
if errorlevel 1 echo Unable to start MimicQQ. Check that pythonw.exe is installed.
exit /b %errorlevel%

:vscode
%runner% -B -c "from websockets.sync.server import serve" >nul 2>&1
if errorlevel 1 (
    echo Install the VS Code bridge dependency from this directory:
    echo %runner% -m pip install websockets==17.4
    exit /b 1
)
%runner% -B -u bridge.py
exit /b %errorlevel%
