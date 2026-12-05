@echo off
title App Flutter cong 5000
cd /d "%~dp0..\apps\mobile-flutter"
flutter run -d web-server --web-port 5000
pause
