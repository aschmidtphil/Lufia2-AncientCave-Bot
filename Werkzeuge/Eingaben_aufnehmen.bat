@echo off
rem Lufia II - Eingabe-Rekorder starten (29.11.2026): zeichnet Tasten, Maxim, Feldgegner und
rem Kampferoeffnung auf. Drueckt selbst nie Tasten. Ergebnis: Lufia_RAM_Lab\aufnahmen\eingaben_*.csv
setlocal
set "EMUHAWK=%USERPROFILE%\Desktop\BizHawk\EmuHawk.exe"
set "ROM=%USERPROFILE%\Desktop\BizHawk\SNES\Lufia (Germany).sfc"
set "SCRIPT=%~dp0..\Lua Skripte\lufia_eingabe_rekorder.lua"
cd /d "%~dp0.."
if not exist "%EMUHAWK%" (echo Nicht gefunden: "%EMUHAWK%" & pause & exit /b 1)
if not exist "%ROM%" (echo Nicht gefunden: "%ROM%" & pause & exit /b 1)
if not exist "%SCRIPT%" (echo Nicht gefunden: "%SCRIPT%" & pause & exit /b 1)
start "" "%EMUHAWK%" "--lua=%SCRIPT%" "%ROM%"
exit /b 0
