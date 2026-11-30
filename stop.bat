@echo off
setlocal EnableDelayedExpansion
title DialySense AI - Save ^& Stop
color 0c
cd /d "%~dp0"

echo ======================================================================
echo           DialySense AI - Saving ^& Stopping Servers
echo ======================================================================
echo.

:: 1. Stop Backend (port 8000) and Frontend (port 5173) gracefully first
call :stop_port 8000 "FastAPI Backend"
call :stop_port 5173 "React + Vite Frontend"

:: 2. Close lingering cmd.exe windows opened by run.bat
powershell -NoProfile -Command "Get-CimInstance Win32_Process -Filter \"Name='cmd.exe'\" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -match 'uvicorn\s+app\.main:app.*--port\s+8000' -or ($_.CommandLine -match 'frontend' -and $_.CommandLine -match 'npm(\.cmd)?\s+run\s+dev') } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }" >nul 2>&1

:: 3. Flush/checkpoint local SQLite database if present
if exist "%~dp0backend\dialysense.db" (
    if exist "%~dp0backend\venv\Scripts\python.exe" (
        "%~dp0backend\venv\Scripts\python.exe" -c "import sqlite3; c=sqlite3.connect(r'%~dp0backend\dialysense.db'); c.execute('PRAGMA wal_checkpoint(TRUNCATE)'); c.close()" >nul 2>&1
    )
    echo [OK] Local SQLite database flushed.
)

:: 4. Auto-commit and push project changes to GitHub (origin/main)
set "GIT_EXE="
for /f "delims=" %%G in ('where git 2^>nul') do (
    if not defined GIT_EXE set "GIT_EXE=%%G"
)
if not defined GIT_EXE if exist "C:\Program Files\Git\cmd\git.exe" set "GIT_EXE=C:\Program Files\Git\cmd\git.exe"

if defined GIT_EXE (
    echo.
    echo [SYNC] Checking Git changes...
    set "HAS_CHANGES="
    for /f "delims=" %%S in ('"%GIT_EXE%" status --porcelain') do set "HAS_CHANGES=1"

    if defined HAS_CHANGES (
        for /f "usebackq delims=" %%T in (`powershell -NoProfile -Command "Get-Date -Format 'yyyy-MM-dd HH:mm:ss'"`) do set "NOW_TS=%%T"
        "%GIT_EXE%" add -A
        "%GIT_EXE%" commit -m "Auto-save: !NOW_TS!"
    ) else (
        echo [INFO] Working tree clean; no new changes to commit.
    )

    for /f "usebackq delims=" %%A in (`"%GIT_EXE%" rev-list --count origin/main..HEAD 2^>nul`) do set "AHEAD=%%A"
    if not "!AHEAD!"=="" if !AHEAD! gtr 0 (
        echo [SYNC] Pushing !AHEAD! commit^(s^) to origin/main...
        "%GIT_EXE%" push origin main
    ) else (
        echo [OK] Already synced with origin/main.
    )
) else (
    echo [WARN] Git not found; skipping GitHub sync.
)

echo.
echo ======================================================================
echo Done. Saved and stopped DialySense AI.
echo ======================================================================
timeout /t 1 /nobreak >nul
exit /b 0

:stop_port
set "PORT=%~1"
set "LABEL=%~2"
set "FOUND=0"

for /f "usebackq delims=" %%P in (`powershell -NoProfile -Command "Get-NetTCPConnection -LocalPort %PORT% -State Listen -ErrorAction SilentlyContinue | Select-Object -ExpandProperty OwningProcess -Unique"`) do (
    if not "%%P"=="" if not "%%P"=="0" (
        set "FOUND=1"
        echo Stopping %LABEL% ^(Port %PORT%, PID %%P^)...
        taskkill /PID %%P /T >nul 2>&1
        timeout /t 1 /nobreak >nul
        taskkill /PID %%P /T /F >nul 2>&1
        echo   [OK] Stopped PID %%P
    )
)

if "!FOUND!"=="0" (
    echo [INFO] %LABEL% is not running on port %PORT%.
)
exit /b 0
