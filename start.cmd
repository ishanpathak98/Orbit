@echo off
REM ORBIT — one-command startup (API on :4000, dashboard on :5173).
REM Double-click this file, or run `start.cmd` from a terminal in this folder.

setlocal
cd /d "%~dp0"

if "%BUN%"=="" (
  set "BUN=%LOCALAPPDATA%\Programs\@codebufffreebuff-desktop\resources\bun\bun.exe"
)
if not exist "%BUN%" (
  echo [orbit] Bun not found at "%BUN%".
  echo [orbit] Set BUN to the full path of bun.exe and run again.
  pause
  exit /b 1
)

echo [orbit] starting API on http://127.0.0.1:4000 ...
start "ORBIT API" cmd /k "cd /d "%~dp0apps\api" && "%BUN%" src/index.ts"

echo [orbit] waiting for the API to answer ...
for /l %%i in (1,1,30) do (
  curl -s -m 2 http://127.0.0.1:4000/api/health | findstr /c:"\"status\":\"ok\"" >nul && goto apiup
  timeout /t 2 /nobreak >nul
)
echo [orbit] API did not answer in 60s — check the "ORBIT API" window.
pause
exit /b 1

:apiup
echo [orbit] API is up.
echo [orbit] starting dashboard on http://localhost:5173 ...
start "ORBIT WEB" cmd /k "cd /d "%~dp0apps\web" && "%BUN%" node_modules\vite\bin\vite.js --port 5173 --strictPort"

timeout /t 8 /nobreak >nul
start "" http://localhost:5173/

echo.
echo   ORBIT is running.
echo     dashboard  http://localhost:5173
echo     login      operator@orbit.local / orbit-operator
echo     api        http://127.0.0.1:4000/api/health
echo.
echo   Close the "ORBIT API" and "ORBIT WEB" windows to stop.
