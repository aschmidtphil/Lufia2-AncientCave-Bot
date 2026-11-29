# Lufia II – Ahnenhöhlen-Bot

**Heilzauber-Nachtrag:** Strong, Stronger, Rally und Valor bleiben auch nach Etage 40
priorisierte Truhenziele. Ein neuer, offline geprüfter Feldzaubercontroller versucht
Heilung/Wiederbelebung vor den Items und bestätigt MP/KP. Kampfpausen enden bei
gelöschtem Kampfmarker früher. Der deutsche Zaubermenü-Test steht aus.
[Ablauf, Quellen und Grenzen](../Projektübergabe/docs/HEILZAUBER_TEMPO_2026-11-11.md).

**Aktuelles Ziel: Dungeon-Etage 99 erreichen.** Neue Teständerungen ergänzen Regain-
Wiederbelebung, Hi-/Ex-Potion, sichere Notversorgungstruhen, klarere Item-Grundwerte
und eine ausdrücklich unbestätigte Feldgegner-Vorschau. Die neuen Itempfade brauchen
den deutschen Emulator-Test. [Ziel, Itemliste und Auswertung des letzten Laufs](../Projektübergabe/docs/STRATEGIE_99_ITEMWERTE_2026-11-11.md).

Lokales Forschungsprojekt: Ein Lua-Bot steuert Lufia II (deutsche SNES-Fassung) in BizHawk über den Controller und liest WRAM. Python dient zur Auswertung und künftig zum Training eines strategischen RL-Agenten. Die im Emulator belegte v1.7.7-Fassung erreichte die zehnte beobachtete Etage mit Heilung und Truhenöffnungen. Aktuelle Testfassung ist **Ahnenhöhlen-Bot v1.7.9** mit gründlicherer Truhensuche, deutschen Kampfnamen und „Optimal“-Ausrüstung. Sie korrigiert den im ersten v1.7.8-Versuch beobachteten Auswahlfehler. Die vollständige Emulatorabnahme steht aus.

## Einstieg

**In BizHawk nur `Lua Skripte/lufia_ahnenhoehlen_bot_v1_7_9.lua` starten.**
Vorher andere laufende Lua-Skripte stoppen. Die Hilfsmodule und der Monitor werden
automatisch geladen und sollen nicht zusätzlich in der Lua-Konsole gestartet werden.

- [Aktueller Projektstand und RAM-Erkenntnisse](../Projektübergabe/docs/PROJEKTSTAND.md): Kurzstand vom 11.11.2026 mit erhaltenem historischem Forschungsstand.
- [Etage 99, Itemwerte und Core-Befund](../Projektübergabe/docs/STRATEGIE_99_ITEMWERTE_2026-11-11.md): neue Versorgung, Zielkalibrierung, Lavaklotz-ID und Todesstellenkarte.
- [v1.7.9: Schleifenschutz und Praxisfortschritt](../Projektübergabe/docs/NAVIGATION_SCHLEIFENSCHUTZ_2026-11-11.md): beweglicher Gegner, Pendelroute, begrenzte Erholung und zehn bestätigte Truhen auf den ersten drei beobachteten Etagen.
- [Ahnenhöhlen-Bot v1.7.9: Ausrüstungsfix](../Projektübergabe/docs/V1_7_9_AUSRUESTUNGSFIX_2026-11-11.md): neue Startdatei, beobachteter Auswahlfehler und Korrektur.
- [v1.7.8: Sammeln, Gegnernamen und Optimal](../Projektübergabe/docs/V1_7_8_TRUHEN_GEGNER_AUSRUESTUNG_2026-11-11.md): Start, Grenzen, RAM-Befunde, Testfassung und Rückvergleich.
- [RL-Architektur und priorisierte Roadmap](../Projektübergabe/docs/RL_ARCHITEKTUR.md): Codeabgleich, Truhenbefund, Optionen, Beobachtungen, Rewards, Reset, IPC und Trainingsplan.
- [Bestandsaufnahme vom 08.11.2026](../Projektübergabe/docs/BESTANDSAUFNAHME_2026-11-08.md): Codeabgleich, Messnachweise, konkrete Fehler und Strukturprüfung.
- [Entwicklungsroadmap](../Projektübergabe/docs/ROADMAP.md): nächste Schritte, Architektur, Testkriterien und RL-Konzept.
- [Kampfphasen und Live-Monitor](../Projektübergabe/docs/KAMPF_UND_LIVE_MONITOR_2026-11-08.md): recherchierte Ergebnismerkmale, Diagnosefenster und Startanleitung.
- [Praxisbefunde und v1.7.4](../Projektübergabe/docs/PRAXISBEFUNDE_2026-11-09.md): Heilfeldposition, echte Ergebnisdaten und Treppen-/Truhenunterbrechung.
- [Truhenfehler und v1.7.5](../Projektübergabe/docs/TRUHENFEHLER_2026-11-09.md): neue Fehlermeldung, vorübergehende Wegsperren und manuelle Pause.
- [Automatische Kraftwasser-Heilung und v1.7.6](../Projektübergabe/docs/HEILUNG_2026-11-09.md): Schwellen, Menüsteuerung, RAM-Belege und Emulator-Test.
- [v1.7.7: Heilkorrektur, Truhen und Kapselmonster](../Projektübergabe/docs/HEILUNG_TRUHEN_KAPSEL_2026-11-10.md): deutscher Menüpfad, editierbare Fundwerte, Truhenaktionen und getrennte Begleiteranzeige.
- [Konkreter RL-Entwicklungsplan](../Projektübergabe/docs/RL_ENTWICKLUNGSPLAN.md): Trainingsumgebung, Reward, Aufgabenverteilung und noch fehlende Anbindung.

## Arbeitsbasis

Aktuelle Testfassung: `Lua Skripte/lufia_ahnenhoehlen_bot_v1_7_9.lua` mit `lufia_healing.lua`, `lufia_field_spells.lua`, `lufia_loot.lua`, `lufia_loot_values.lua`, `lufia_live_monitor.lua`, `lufia_monitor_core.lua`, `lufia_stair_retry.lua`, `lufia_equipment.lua` und `lufia_navigation_guard.lua` im selben Ordner. Standard: Dungeon-Etage 99 erreichen und bei Ankunft stoppen. `TARGET_FLOOR_IS_ABSOLUTE = true` rechnet das Ziel anhand der Startetage um; `START_DUNGEON_FLOOR` kann sie explizit vorgeben. Für einen kurzen Ersttest ein näheres absolutes Ziel setzen; mit `TARGET_FLOOR_IS_ABSOLUTE = false` werden Etagen ab Skriptstart gezählt. Die getestete v1.7.7 ist als vollständiges privates Bundle gesichert; für einen exakten Vergleich auch ihre alten Hilfsmodule laden. [Schleifenschutz](../Projektübergabe/docs/NAVIGATION_SCHLEIFENSCHUTZ_2026-11-11.md), [Ausrüstungsfix](../Projektübergabe/docs/V1_7_9_AUSRUESTUNGSFIX_2026-11-11.md), [Strategie und Konfiguration](../Projektübergabe/docs/V1_7_8_TRUHEN_GEGNER_AUSRUESTUNG_2026-11-11.md). Die älteren v1.7- und v1.7.3-Fassungen bleiben unveränderte Referenzen.

Historische Zwischenfassung: `Lua Skripte/lufia_treppen_sprinter_v1_7_3_monitor.lua` startete den Bot mit einem beobachtenden Diagnosefenster. Dort war der damalige Initialisierungsfehler behoben und der Ausgabepfad relativ; die Originalfassungen bleiben unverändert. Für manuelle Zustandsmessungen `Lua Skripte/lufia_live_monitor_manuell.lua` verwenden. [Bedienung und Aussagegrenzen](../Projektübergabe/docs/KAMPF_UND_LIVE_MONITOR_2026-11-08.md).

v1.7.7 korrigierte den beobachteten direkten Eintritt in die Itemliste und ergänzte Truhen sowie Kapseldiagnose. Die Kraftwasser-Regel bleibt: Start unter 60 % Party-KP oder unter 35 % bei einem lebenden Mitglied, Heilziel mindestens 75 %. Der v1.7.7-Lauf bestätigt elf Heilungen und neun Truhenöffnungen. v1.7.8 sammelt bis Dungeon-Etage 40 grundsätzlich brauchbare Truhen innerhalb der Umweg-/Gegnergrenzen und prüft „Optimal“ nach Ausrüstungsfunden sowie spätestens nach drei weiteren Etagen. Die aktuelle Testfassung ergänzt weitere Heilitems und Feldzauber; deren deutsche Abnahme ist offen.

Vor manuellen Truhenaktionen im Feld weiterhin „Bot Pause / Weiter“ betätigen, den Funddialog schließen und erst dann fortsetzen. Eine manuelle Übernahme während der neuen automatischen Heilung beendet diese kontrolliert; danach aus dem geschlossenen Feldzustand neu starten. Der Monitor protokolliert Erholungsbeobachtungen und Truhenöffnungsbits automatisch. Das zusätzliche Meldungsflag aus v1.7.5 bleibt eine quellengestützte Hypothese für die deutsche Fassung. [Details zur Truhenkorrektur](../Projektübergabe/docs/TRUHENFEHLER_2026-11-09.md).

Nur ein Skript soll die Controller- und Frame-Steuerung übernehmen. Auch die Messlabore haben eigene Frame-Loops; für kontrollierte Messungen zunächst separat betreiben. Die Bot-Skripte starten aus einer geladenen Höhlenetage. ROM, Emulator und Savestates sind im untersuchten Projektbestand nicht enthalten.

Die vorhandenen Lua- und Notebook-Dateien enthalten noch alte absolute Ausgabepfade. Vor ihrem nächsten Einsatz die jeweilige Pfadkonfiguration prüfen; durch die Ordnerumstellung wurden diese Pfade nicht automatisch angepasst.

## Offline-Diagnose

Das bestehende Python-Werkzeug findet die Messdaten jetzt relativ zu seinem Speicherort. Im Projektverzeichnis:

```powershell
python "Python Skripte/lufia_topologie_diagnose.py"
```

Es zeigt den historischen Topologievergleich in der Konsole und verändert standardmäßig keine Messergebnisse. Andere Daten oder eine neue Berichtsdatei lassen sich ausdrücklich auswählen:

```powershell
python "Python Skripte/lufia_topologie_diagnose.py" --data-dir "Lufia_RAM_Lab" --output "Lufia_RAM_Lab/topologie_neuberechnet.md"
```

Die drei verglichenen Passierbarkeitsmodelle sind historische Hypothesen, keine Ersatzimplementierung der aktuellen Lua-Navigation. Der vorhandene Markdown-Befund bleibt erhalten. Python 3.10+ genügt für dieses Werkzeug; der Run-Viewer benötigt zusätzlich NumPy, pandas und Matplotlib, optional ipywidgets.

## Veröffentlichungsstand

Dieses Arbeitsverzeichnis ist noch kein vorbereitetes öffentliches Repository. Die vorläufige `.gitignore` lässt zunächst nur diese README, sich selbst und drei bereits geprüfte Audit-/Roadmap-/Monitordokumente zu. Auch die neu aktualisierten lokalen Dokumente sind derzeit nicht für eine Veröffentlichung freigegeben. Quellcode, Notebooks, Rohdaten, Archive, Bilder und fachfremde private Ordner bleiben ausgeschlossen. Die Freigabeliste muss später bewusst erweitert werden; ein pauschales `git add -f` würde diesen Schutz umgehen.

Es wurde kein Git-Repository angelegt und nichts hochgeladen. Vor einer Veröffentlichung sind lokale Pfade, Notebook-Ausgaben, fremde Bestandteile und die Lizenzentscheidung separat zu prüfen. Die Links auf bislang ausgeschlossene lokale Dateien dienen hier der Navigation; für ein öffentliches Repository ist ein bereinigtes Dokumentationspaket vorzubereiten.
