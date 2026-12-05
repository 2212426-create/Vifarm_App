@echo off
title API du lieu cu (export)
cd /d "%~dp0..\services\recsys"
for /f "tokens=5" %%p in ('netstat -ano ^| findstr /r /c:":8000 .*LISTENING"') do taskkill /PID %%p /F
set RECSYS_DATA_SOURCE=export
set RECSYS_ADMIN_KEY=khoa-quan-tri-thu-nghiem
.\venv\Scripts\python.exe -m uvicorn src.api.app:app --host 0.0.0.0 --port 8000
pause
