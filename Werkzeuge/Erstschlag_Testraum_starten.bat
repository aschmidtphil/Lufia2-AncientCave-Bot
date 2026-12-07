@echo off
rem Lufia II - Erstschlag-Testraum starten (29.11.2026)
rem Laedt Kopien der Etagen-Speicherstaende (60, 50, 40), jagt Gegner, misst die Kampferoeffnung
rem und laedt neu. Kein Python noetig. Ergebnis: Lufia_RAM_Lab\testraum\testraum_*_bilanz.txt
rem Aufruf: Erstschlag_Testraum_starten.bat [Versuche je Stand]   (ohne Zahl: 120)
setlocal
if not "%~1"=="" set LUFIA_TESTRAUM_VERSUCHE=%~1
set "EMUHAWK=%USERPROFILE%\Desktop\BizHawk\EmuHawk.exe"
set "ROM=%USERPROFILE%\Desktop\BizHawk\SNES\Lufia (Germany).sfc"
set "SCRIPT=%~dp0..\Lua Skripte\lufia_erstschlag_testraum.lua"
cd /d "%~dp0.."
if not exist "%EMUHAWK%" (echo Nicht gefunden: "%EMUHAWK%" & pause & exit /b 1)
if not exist "%ROM%" (echo Nicht gefunden: "%ROM%" & pause & exit /b 1)
if not exist "%SCRIPT%" (echo Nicht gefunden: "%SCRIPT%" & pause & exit /b 1)
start "" "%EMUHAWK%" "--lua=%SCRIPT%" "%ROM%"
exit /b 0
