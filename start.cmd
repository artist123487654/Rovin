@echo off
setlocal EnableExtensions
cd /d "%~dp0"
set "PYTHONUTF8=1"
set "PYTHONDONTWRITEBYTECODE=1"

set "PY_CHECK=import sys, sqlite3; assert sys.version_info >= (3,11); sqlite3.connect(':memory:').execute('CREATE VIRTUAL TABLE _t USING fts5(x)')"
set "PY_CMD="
set "PY_ARGS="

if not defined YOURRADAR_PYTHON goto try_py_launcher
call :probe_python "%YOURRADAR_PYTHON%"
if defined PY_CMD goto check_desktop
echo [Rovin] YOURRADAR_PYTHON is invalid or lacks Python 3.11+ with SQLite FTS5.
pause
exit /b 1

:try_py_launcher
py -3 -c "%PY_CHECK%" >nul 2>nul
if errorlevel 1 goto try_path_python
set "PY_CMD=py"
set "PY_ARGS=-3"
goto check_desktop

:try_path_python
for /f "delims=" %%P in ('where python 2^>nul') do call :probe_path_python "%%P"
if defined PY_CMD goto check_desktop

call :probe_python "%LOCALAPPDATA%\Programs\Python\Python313\python.exe"
if defined PY_CMD goto check_desktop
call :probe_python "%LOCALAPPDATA%\Programs\Python\Python312\python.exe"
if defined PY_CMD goto check_desktop
call :probe_python "%LOCALAPPDATA%\Programs\Python\Python311\python.exe"
if defined PY_CMD goto check_desktop
call :probe_python "C:\Python313\python.exe"
if defined PY_CMD goto check_desktop
call :probe_python "C:\Python312\python.exe"
if defined PY_CMD goto check_desktop
call :probe_python "C:\Python311\python.exe"
if defined PY_CMD goto check_desktop
call :probe_python "%USERPROFILE%\.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe"
if defined PY_CMD goto check_desktop

echo [Rovin] Python 3.11+ with SQLite FTS5 was not found.
echo Install Python 3.11+ from https://www.python.org/ or set YOURRADAR_PYTHON.
pause
exit /b 1

:probe_path_python
if defined PY_CMD exit /b 0
echo "%~1" | findstr /i "WindowsApps" >nul
if not errorlevel 1 exit /b 0
goto probe_python

:probe_python
if defined PY_CMD exit /b 0
if not exist "%~1" exit /b 0
"%~1" -c "%PY_CHECK%" >nul 2>nul
if errorlevel 1 exit /b 0
set "PY_CMD=%~1"
exit /b 0

:check_desktop
if not exist "client\desktop\dist\index.html" goto missing_desktop
if not exist "client\desktop\node_modules\electron\dist\electron.exe" goto missing_desktop
goto start

:missing_desktop
echo [Rovin] Desktop UI has not been built yet in client\desktop.
echo Run: powershell -ExecutionPolicy Bypass -File deploy\install-windows.ps1
echo Or build in-place: cd client\desktop ^&^& npm ci ^&^& npm run build
pause
exit /b 1

:start
if not defined YOURRADAR_HOME if exist ".rovin-home" goto start_with_home
if defined PY_ARGS goto start_with_args
"%PY_CMD%" -X utf8 yourradar.py start --desktop %*
goto done

:start_with_args
"%PY_CMD%" %PY_ARGS% -X utf8 yourradar.py start --desktop %*
goto done

:start_with_home
set "ROVIN_BOOT=import os,runpy,sys; from pathlib import Path; h=Path('.rovin-home').read_text('utf-8-sig').strip(); os.environ.setdefault('YOURRADAR_HOME',h) if h else None; entry=str(Path('yourradar.py').resolve()); sys.path.insert(0,os.path.dirname(entry)); sys.argv=[entry]+sys.argv[1:]; runpy.run_path(entry,run_name='__main__')"
if defined PY_ARGS goto start_home_args
"%PY_CMD%" -X utf8 -c "%ROVIN_BOOT%" start --desktop %*
goto done

:start_home_args
"%PY_CMD%" %PY_ARGS% -X utf8 -c "%ROVIN_BOOT%" start --desktop %*

:done
if errorlevel 1 pause
exit /b %errorlevel%
