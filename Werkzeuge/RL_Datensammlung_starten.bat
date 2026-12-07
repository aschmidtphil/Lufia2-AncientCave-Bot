@echo off
rem Lufia II - RL-Datensammlung starten (18./19.11.2026)
rem 1. Python-Datensammler in eigenem Fenster
rem 2. EmuHawk mit Socket-Verbindung, ROM und Episoden-Skript (laedt beides selbst)
rem Aufruf: RL_Datensammlung_starten.bat [Episoden]   (ohne Zahl: 3; 0 = unbegrenzt)
setlocal
set PORT=47911
set EPISODES=%~1
if "%EPISODES%"=="" set EPISODES=3
rem 05.12.: Serienlaenge fuer die Monitoranzeige "Serie: Lauf n/N"
set LUFIA_EPISODES=%EPISODES%
set "EMUHAWK=%USERPROFILE%\Desktop\BizHawk\EmuHawk.exe"
set "ROM=%USERPROFILE%\Desktop\BizHawk\SNES\Lufia (Germany).sfc"
set "SCRIPT=%~dp0..\Lua Skripte\lufia_rl_episoden.lua"
cd /d "%~dp0.."
set "MISSING=%EMUHAWK%"
if not exist "%EMUHAWK%" goto missing
set "MISSING=%ROM%"
if not exist "%ROM%" goto missing
set "MISSING=%SCRIPT%"
if not exist "%SCRIPT%" goto missing
start "Lufia RL-Datensammler" cmd /k python -m training.episode_server --port %PORT% --episodes %EPISODES%
timeout /t 3 /nobreak >nul
start "" "%EMUHAWK%" --socket_ip=127.0.0.1 --socket_port=%PORT% "--lua=%SCRIPT%" "%ROM%"
exit /b 0
:missing
echo Nicht gefunden: "%MISSING%"
pause
exit /b 1
