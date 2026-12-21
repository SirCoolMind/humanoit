@echo off
setlocal EnableExtensions
cd /d "%~dp0"

where node >nul 2>&1
if errorlevel 1 (
  echo Node.js is required ^(v22.12+^). Install it and try again.
  pause
  exit /b 1
)

if not exist "node_modules" (
  echo Installing dependencies...
  call npm ci
  if errorlevel 1 (
    echo npm ci failed.
    pause
    exit /b 1
  )
)

rem --- Check Companion port 5868 ---
set "START_COMPANION=1"
powershell -NoProfile -Command "$c = Get-NetTCPConnection -LocalPort 5868 -State Listen -ErrorAction SilentlyContinue; if ($c) { exit 0 } else { exit 1 }"
if not errorlevel 1 (
  powershell -NoProfile -Command "try { $r = Invoke-RestMethod -Uri 'http://127.0.0.1:5868/v1/status' -Headers @{ Origin = 'http://localhost:5848' } -TimeoutSec 2; if ($r.service -eq 'humanoit-companion') { exit 0 } } catch {}; exit 1"
  if errorlevel 1 (
    echo Port 5868 is occupied by another app. Close it and try again.
    pause
    exit /b 1
  )
  echo Humanoit Companion is already running on http://127.0.0.1:5868
  set "START_COMPANION=0"
)

rem --- Dynamically pick first free allowed editor port (5848, 5850, 5872) ---
set "EDITOR_PORT="
for %%P in (5848 5850 5872) do (
  if not defined EDITOR_PORT (
    powershell -NoProfile -Command "$c = Get-NetTCPConnection -LocalPort %%P -State Listen -ErrorAction SilentlyContinue; if ($c) { exit 1 } else { exit 0 }"
    if not errorlevel 1 set "EDITOR_PORT=%%P"
  )
)

if not defined EDITOR_PORT (
  echo All allowed editor ports ^(5848, 5850, 5872^) are busy.
  echo Close an existing editor and run start.bat again.
  pause
  exit /b 1
)

title Humanoit (Companion + Editor :%EDITOR_PORT%)
echo Running in one terminal. Press Ctrl+C to stop.
echo Editor URL: http://localhost:%EDITOR_PORT%/editor

node -e "const { spawn } = require('node:child_process'); const port = process.env.EDITOR_PORT; const startComp = process.env.START_COMPANION === '1'; const children = []; function run(name, args) { const p = spawn(process.execPath, args, { stdio: ['ignore', 'pipe', 'pipe'] }); children.push(p); const prefix = (stream, out) => { let buf = ''; stream.on('data', d => { buf += d.toString(); const lines = buf.split(/\r?\n/); buf = lines.pop(); for (const l of lines) if (l) out.write('[' + name + '] ' + l + '\n'); }); }; prefix(p.stdout, process.stdout); prefix(p.stderr, process.stderr); p.on('exit', code => { if (code !== null && code !== 0) console.error('[' + name + '] exited with code ' + code); }); } function stop() { for (const p of children) try { p.kill(); } catch {} process.exit(0); } process.on('SIGINT', stop); process.on('SIGTERM', stop); if (startComp) run('companion', ['companion/main.mjs']); run('editor', ['scripts/start-editor.mjs', '--port', port]); const url = 'http://localhost:' + port + '/editor'; (async () => { for (let i = 0; i < 90; i++) { try { const r = await fetch(url, { method: 'HEAD' }); if (r.ok) { console.log('[start] Opening ' + url); spawn('cmd', ['/c', 'start', '', url], { detached: true, stdio: 'ignore' }).unref(); return; } } catch {} await new Promise(r => setTimeout(r, 2000)); } console.error('[start] Timed out waiting for ' + url); })();"

endlocal
