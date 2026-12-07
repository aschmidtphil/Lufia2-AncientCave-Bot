@echo off
rem Lufia II - Speicherstand-Test (29.11.2026)
rem Wie RL_Datensammlung_starten.bat, aber im Testmodus: der Bot speichert schon ab Etage 2 jede Etage
rem in eigene Testdateien (BizHawk\SNES\State\Lufia (Germany).TestEtage<N>.State). Gibt es schon einen
rem Test-Stand, startet bereits der erste Lauf vom tiefsten Test-Stand. Echte Etage-Staende bleiben unberuehrt.
rem Aufruf: Speicherstand_testen.bat [Episoden]   (ohne Zahl: 3)
setlocal
set LUFIA_SPEICHER_TEST=1
call "%~dp0RL_Datensammlung_starten.bat" %*
