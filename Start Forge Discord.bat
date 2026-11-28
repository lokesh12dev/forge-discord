@echo off
title Forge Discord Server
color 0A
echo.
echo  ========================================
echo       Forge Discord - Private Chat Server
echo  ========================================
echo.

:: ── Data directory (%APPDATA%\Forge Discord) ──────────────────────
set "FORGE_DISCORD_DATA=%APPDATA%\Forge Discord"
if not exist "%FORGE_DISCORD_DATA%" mkdir "%FORGE_DISCORD_DATA%"

:: Read PORT from .env (default 3000)
set "FORGE_DISCORD_PORT=3000"
if exist "%FORGE_DISCORD_DATA%\.env" (
    for /f "tokens=1,* delims==" %%A in ('findstr /B /I "PORT=" "%FORGE_DISCORD_DATA%\.env"') do (
        set "FORGE_DISCORD_PORT=%%B"
    )
)

:: Kill any existing Forge Discord server on the configured port
echo  [*] Checking for existing server...
for /f "tokens=5" %%a in ('netstat -ano ^| findstr ":%FORGE_DISCORD_PORT%" ^| findstr "LISTENING"') do (
    echo  [!] Killing existing process on port %FORGE_DISCORD_PORT% (PID: %%a)
    taskkill /PID %%a /F >nul 2>&1
)

:: Check Node.js is installed
where node >nul 2>&1
if %ERRORLEVEL% EQU 0 goto :NODE_OK

color 0E
echo.
echo  [!] Node.js is not installed or not in PATH.
echo.
echo  You have two options:
echo.
echo    1) Press Y below to install it automatically (downloads ~30 MB)
echo.
echo    2) Or download it manually from https://nodejs.org
echo.
set /p "AUTOINSTALL=  Would you like to install Node.js automatically now? [Y/N]: "
if /i "%AUTOINSTALL%" NEQ "Y" goto :NODE_SKIP

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install-node.ps1"
if %ERRORLEVEL% NEQ 0 (
    color 0C
    echo.
    echo  [ERROR] Automatic install failed. Please install manually from https://nodejs.org
    echo.
    pause
    exit /b 1
)
echo.
echo  [OK] Node.js installed! Close this window and double-click Start Forge Discord again.
echo      Node.js needs a fresh terminal to be recognized.
echo.
pause
exit /b 0

:NODE_SKIP
echo.
echo  [*] No problem. Install Node.js from https://nodejs.org and try again.
echo.
pause
exit /b 1

:NODE_OK
for /f "tokens=1 delims=v." %%v in ('node -v 2^>nul') do set "NODE_MAJOR=%%v"
echo  [OK] Node.js found: & node -v

:: Warn if Node major version is very new (native modules may lack prebuilts).
:: Don't hard-refuse on a version number: Node 24 is the current LTS and
:: better-sqlite3 ships prebuilts for it.  The real gate is the functional
:: native-module load check after npm install below.
if defined NODE_MAJOR (
    if %NODE_MAJOR% GEQ 27 (
        color 0E
        echo.
        echo  [!] WARNING: Node.js v%NODE_MAJOR% detected. Forge Discord is tested on Node 18-26.
        echo      If the native module check fails below, install
        echo      Node.js 26 LTS from https://nodejs.org
        echo.
    )
)

:: Always install/update dependencies (fast when already up-to-date)
cd /d "%~dp0"
echo  [*] Checking dependencies...
call npm install --no-audit --no-fund 2>&1
if %ERRORLEVEL% NEQ 0 (
    color 0C
    echo.
    echo  [ERROR] npm install failed. Check the errors above.
    echo.
    pause
    exit /b 1
)
:: Verify native modules actually load on this Node version (the honest
:: compatibility test; version-number guessing refuses working setups).
node -e "require('better-sqlite3')" >nul 2>&1
if %ERRORLEVEL% NEQ 0 (
    color 0C
    echo.
    echo  [ERROR] The better-sqlite3 native module failed to load on Node v%NODE_MAJOR%.
    echo          Install Node.js 26 LTS from https://nodejs.org and try again.
    echo.
    pause
    exit /b 1
)
echo  [OK] Dependencies ready
echo.

:: Check .env exists in APPDATA data directory
if not exist "%FORGE_DISCORD_DATA%\.env" (
    if exist "%~dp0.env.example" (
        echo  [*] Creating .env in %FORGE_DISCORD_DATA% from template...
        copy "%~dp0.env.example" "%FORGE_DISCORD_DATA%\.env" >nul
    )
    echo  [!] IMPORTANT: Edit %FORGE_DISCORD_DATA%\.env and change your settings before going live!
    echo.
)

:: Generate self-signed SSL certs in data directory if missing (skip if FORCE_HTTP=true).
:: Forge Discord makes the certificate itself with Node (scripts\gen-cert.js), so OpenSSL is
:: no longer needed. Windows ships OpenSSH, which is not OpenSSL, and machines without
:: openssl.exe used to fall back to HTTP silently.
if /I "%FORCE_HTTP%"=="true" (
    echo  [*] FORCE_HTTP=true, skipping SSL certificate generation
    echo.
    goto :ssl_done
)
if exist "%FORGE_DISCORD_DATA%\certs\cert.pem" if exist "%FORGE_DISCORD_DATA%\certs\key.pem" goto :ssl_done

echo  [*] Generating self-signed SSL certificate...
node "%~dp0scripts\gen-cert.js"
if exist "%FORGE_DISCORD_DATA%\certs\cert.pem" (
    echo  [OK] SSL certificate generated in %FORGE_DISCORD_DATA%\certs
) else (
    echo  [!] SSL certificate generation failed. See the output above.
    echo      Forge Discord will run in HTTP mode.
)
echo.
:ssl_done

echo  [*] Data directory: %FORGE_DISCORD_DATA%
echo  [*] Starting Forge Discord server...
echo.

:: Start server in background
cd /d "%~dp0"
start /B node server.js

:: Wait for server to be ready
echo  [*] Waiting for server to start...
set RETRIES=0
:WAIT_LOOP
timeout /t 1 /nobreak >nul
set /a RETRIES+=1
netstat -ano | findstr ":%FORGE_DISCORD_PORT%" | findstr "LISTENING" >nul 2>&1
if %ERRORLEVEL% NEQ 0 (
    if %RETRIES% GEQ 15 (
        color 0C
        echo  [ERROR] Server failed to start after 15 seconds.
        echo  Check the output above for errors.
        pause
        exit /b 1
    )
    goto WAIT_LOOP
)

:: Detect protocol based on whether certs exist and server can use them
set "FORGE_DISCORD_PROTO=http"
if /I "%FORCE_HTTP%"=="true" (
    set "FORGE_DISCORD_PROTO=http"
) else if exist "%FORGE_DISCORD_DATA%\certs\cert.pem" (
    if exist "%FORGE_DISCORD_DATA%\certs\key.pem" (
        set "FORGE_DISCORD_PROTO=https"
    )
)

echo.
if "%FORGE_DISCORD_PROTO%"=="https" (
    echo  ========================================
    echo    Forge Discord is LIVE on port %FORGE_DISCORD_PORT% ^(HTTPS^)
    echo  ========================================
    echo.
    echo  Local:    https://localhost:%FORGE_DISCORD_PORT%
    echo  LAN:      https://YOUR_LOCAL_IP:%FORGE_DISCORD_PORT%
    echo  Remote:   https://YOUR_PUBLIC_IP:%FORGE_DISCORD_PORT%
    echo.
    echo  First time? Your browser will show a security
    echo  warning ^(self-signed cert^). Click "Advanced"
    echo  then "Proceed" to continue.
) else (
    echo  ========================================
    echo    Forge Discord is LIVE on port %FORGE_DISCORD_PORT% ^(HTTP^)
    echo  ========================================
    echo.
    echo  Local:    http://localhost:%FORGE_DISCORD_PORT%
    echo  LAN:      http://YOUR_LOCAL_IP:%FORGE_DISCORD_PORT%
    echo  Remote:   http://YOUR_PUBLIC_IP:%FORGE_DISCORD_PORT%
    echo.
    echo  NOTE: Running without SSL. Voice chat and
    echo  remote connections work best with HTTPS.
    echo  See README for how to enable HTTPS.
)
echo.

:: ── Open browser automatically ──────────────────────────────
echo  [*] Opening browser...
start %FORGE_DISCORD_PROTO%://localhost:%FORGE_DISCORD_PORT%
echo.
echo  ----------------------------------------
echo   Server is running. Close this window
echo   or press Ctrl+C to stop the server.
echo  ----------------------------------------
echo.

:: Keep window open so server stays alive
:KEEPALIVE
timeout /t 3600 /nobreak >nul
goto KEEPALIVE


