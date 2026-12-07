@echo off
rem Lufia II - Gegnervorhersage-Testskript (04.12.2026): laedt F7/F8, sagt Gegnerzuege voraus
rem und prueft sie live. Ergebnis: Lufia_RAM_Lab\gegnervorhersage\vorhersage_*.csv
setlocal
set "EMUHAWK=%USERPROFILE%\Desktop\BizHawk\EmuHawk.exe"
set "ROM=%USERPROFILE%\Desktop\BizHawk\SNES\Lufia (Germany).sfc"
set "SCRIPT=%~dp0..\Lua Skripte\lufia_gegner_vorhersage.lua"
cd /d "%~dp0.."
if not exist "%EMUHAWK%" (echo Nicht gefunden: "%EMUHAWK%" & pause & exit /b 1)
if not exist "%ROM%" (echo Nicht gefunden: "%ROM%" & pause & exit /b 1)
if not exist "%SCRIPT%" (echo Nicht gefunden: "%SCRIPT%" & pause & exit /b 1)
start "" "%EMUHAWK%" "--lua=%SCRIPT%" "%ROM%"
exit /b 0
