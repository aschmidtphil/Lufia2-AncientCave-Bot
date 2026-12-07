@echo off
rem Lufia II - Laeufe ab Schnellspeicher F1 (05.12.2026, Nutzerwunsch: 2 Todeswaffen, Ziel Etage 99)
rem Wie RL_Datensammlung_starten.bat, aber jede Episode laedt BizHawk-Slot 1 (F1). Einstellungen aus
rem Lua Skripte\einstellungen.txt (Einstellungen.bat). Aufruf: Ab_F1_starten.bat [Episoden]  (ohne Zahl: 10)
setlocal
set LUFIA_START_SLOT=1
set "N=%~1"
if "%N%"=="" set N=10
call "%~dp0RL_Datensammlung_starten.bat" %N%
