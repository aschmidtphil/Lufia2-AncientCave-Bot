@echo off
rem Lufia II - Laeufe ab Etage 70 (02.12.2026)
rem Wie RL_Datensammlung_starten.bat, aber jede Episode laedt den Speicherstand
rem BizHawk\SNES\State\Lufia (Germany).Etage70.State. Ab Etage 70 gilt im Bot der Tiefenmodus
rem (CFG.DEEP_FROM): jeder Trupp toedlich, Flucht, keine Jagd, Truhen nur ohne Gegner am Weg.
rem Aufruf: Ab_Etage70_starten.bat [Episoden]
setlocal
set LUFIA_START_ETAGE=70
call "%~dp0RL_Datensammlung_starten.bat" %*
