# Bestandsaufnahme – 08.11.2026

## Einschätzung

Das Projekt besitzt einen brauchbaren regelbasierten Prototyp und eine für die nächste Entwicklungsphase ausreichend belegte RAM-Grundlage. Der wichtigste Engpass ist inzwischen die zuverlässige Erkennung und Steuerung von Spielphasen: Feld, Menü, Kampf, Ergebnisdialog und Etagenwechsel. Automatische Heilung sollte auf dieser Absicherung aufbauen. Ein großer Austausch des Navigators oder ein sofortiger Umstieg auf Reinforcement Learning würde derzeit zusätzliche Unsicherheit schaffen.

Die aktive Entwicklungsfassung umfasst 934 Zeilen in einer Lua-Datei. Ihre Funktionen sind bereits erkennbar nach Aufgaben gegliedert, teilen sich aber Konfiguration, Zustand, RAM-Zugriffe und Frame-Steuerung. Das erlaubt eine schrittweise spätere Modularisierung. Die [Roadmap](ROADMAP.md) beschreibt Umsetzung und Abnahmekriterien.

## Umfang und Evidenz

Gelesen bzw. untersucht wurden die Übergabedokumentation, Lua-Fassungen und ihre Unterschiede, beide eigenständigen Notebooks, das Python-Diagnosewerkzeug, der TOML-Adresskatalog, Run- und Türprotokolle, die fünf vollständigen WRAM-Snapshots sowie die Projektarchive. Alte Explorer sind historische Versuche, keine alternative aktuelle Entwicklungsbasis. Archivierte Quelltexte wurden als historische Varianten inventarisiert; ihre Existenz belegt keinen erfolgreichen Emulator-Test.

Die Bestandsaufnahme unterscheidet:

- **Messung nachgerechnet:** aus vorhandenen Binärdaten bzw. CSV-Dateien reproduziert.
- **Statisch belegt:** im tatsächlich vorliegenden Code erkennbar; kein Emulator-Test.
- **Überliefert:** dokumentierter früherer Nutzer-/Emulator-Test, hier ohne vollständigen Primärbeleg.
- **Hypothese/Vorschlag:** noch zu prüfen oder zu implementieren.

Es wurde kein Emulator gestartet, kein Controller bedient und kein Savestate geladen. Lua-/BizHawk-Laufzeitprüfungen waren hier nicht verfügbar. Python-Quellen und Notebook-Codezellen wurden syntaktisch geprüft; das ist kein vollständiger Notebook-Durchlauf.

## Bestand und Ordnerstruktur

Vor den Auditänderungen: **819 projektbezogene Dateien**, insgesamt 4.740.912 Bytes (rund 4,74 MB). Ein fachfremder privater Ordner wurde aus der Inhaltsprüfung und dem Projektinventar ausgeschlossen und nicht verändert.

| Ordner | Dateien | Aufgabe und Einschätzung |
|---|---:|---|
| `Lua Skripte/` | 33 | Aktuelle Bots, Vorläufer, Messwerkzeuge und 11 ZIP-Pakete. Nachvollziehbare Versionsgeschichte, aber uneinheitliche Namen. |
| `Python Skripte/` | 7 | Zwei Notebooks, Diagnosewerkzeug, historischer Befund, TOML-Katalog und Recorderpaket mit Lua. Paket enthält fachübergreifende Dateien. |
| `Lufia_RAM_Lab/` | 740 | 614 BIN, 71 CSV, 51 TXT, 3 ZIP und 1 PNG. Hauptarchiv der Messungen und rohen Run-Aufnahmen. Unbedingt erhalten. |
| `runs/` | 24 | Zwei importierte Run-Ordner; bytegleiche Kopien der zugehörigen Recorderdaten plus Herkunftsmarker. |
| `Projektübergabe/` | 9 | Bereits sinnvoll gegliedert in `docs`, `src/lua`, `tools/lua`, `analysis`, `data`; bewusstes Übergabepaket. |
| `Bilder, Visualisierungen, Screenshots, Maps/` | 6 | Screenshots und Kartenabbildungen; lokal erhalten, vor Veröffentlichung einzeln prüfen. |

Im Projektbestand und den 14 geprüften ZIP-Archiven wurden keine ROMs, üblichen Save-RAM-/Savestate-Dateien oder Emulatorprogramme gefunden. Der erwähnte Savestate vor der blauen Truhe liegt damit offenbar außerhalb dieses Bestands; sein tatsächlicher Speicherort ist noch zu erfassen. Vollständige WRAM-Dumps sind **kein Ersatz für einen Emulator-Savestate**. Der im Projektstand genannte `Pasted text(20261107-151646).txt` liegt hier ebenfalls nicht vor.

Die Struktur ist für ein privates Labor verwendbar. Ein vollständiger Umzug wäre im Moment unnötig: Die bestehenden Skripte sind ohnehin noch auf den alten Desktop-Laborpfad eingestellt, und weitere Verschiebungen würden zusätzliche Pfadprobleme erzeugen. Zunächst Zuständigkeiten festlegen, Daten erhalten und Pfade in einer neuen Entwicklungsfassung zentral konfigurieren.

## Referenzen, Kopien und Archive

Folgende SHA-256-Werte gelten jeweils für beide identischen Lua-Kopien unter `Lua Skripte/` und `Projektübergabe/src/lua/`:

| Fassung | SHA-256 | Rolle |
|---|---|---|
| v1.7 | `1545956e6083d464fc31952fb2ad6def39fbde0ad1cf735079fe7dbf4b870cb5` | Historische Etage-10-Referenz mit Fluchtstrategie. |
| v1.7.3 | `8e577cf7e4a974d928b619af1687508c4da12aacf06bd4584f3f4a8d104366ed` | Aktuelle Entwicklungsbasis mit Angriff. |

Weitere identische Kopien: Run-Viewer, Truhen-/HP-Labor und Türlabor. Die drei Dateien `Lufia_Treppen_Sprinter_v1_1_korrigiert*.zip` sind bytegleich. `make_snapshot.lua` und `make_snapshot - Kopie.lua` sind dagegen **verschiedene Werkzeuge**: einmal Raum-/Formraster sichern, einmal Türkarte vorher/nachher sichern. Sie dürfen nicht als Dubletten gelöscht werden. `neu 9.lua` zeigt lokale Kachelwerte an.

Alle 14 Projekt-ZIPs bestanden die CRC-Prüfung. Die 70 Mitglieder des Truhen-/HP-Archivs stimmen mit den lose vorhandenen Dateien überein. `runs/run_001` und `runs/run_002` stimmen mit ihren in `source_name.txt` referenzierten Originalen überein. Insgesamt gibt es 103 Gruppen bytegleicher Projektdateien, viele davon Messkopien; Gleichheit rechtfertigt keinen pauschalen Datenabwurf.

**Arbeitsregel ab jetzt:** Änderungen zunächst von `Lua Skripte/lufia_treppen_sprinter_v1_7_3.lua` ableiten, als neue Fassung speichern. Die Übergabekopien bleiben Referenz. Keine parallele Weiterentwicklung beider Kopien. Eine spätere Migration soll jede alte Datei auf ihren neuen Ort und ihren Hash abbilden.

Das lokale vollständige Inventar einschließlich Hashes, ZIP-Inhalten und Dublettengruppen liegt unter `Projektübergabe/local_audit/inventory_before_2026-11-08.json`. Diese Datei ist bewusst nicht zur Veröffentlichung freigegeben.

## Abgleich mit den Messdaten und der Dokumentation

### Bestätigte RAM-Grundlage

Die fünf vollständigen Dumps à 131072 Bytes wurden gegen `VALIDIERTE_RAM_ADRESSEN.json` geprüft. **176 Wertprüfungen** für KP, Truhenkoordinaten/-inhalt/-status und Inventareinträge bestanden. Die dokumentierten Änderungszahlen zwischen 01→02, 02→03 und 04→05 wurden exakt reproduziert.

- Truhenzahl 5; Öffnungsmaske `0x00 → 0x01 → 0x05`.
- Kraftwasser-ID `0x002`, Menge 10→9; Maxim 33/62→62/62. Die drei anderen dokumentierten KP-Paare bleiben unverändert.
- Inventar: 96 Wörter ab `7E:0A8D`, neun ID-Bits, Anzahl in den oberen sieben Bits.
- Truhe 0 enthält `0x4108`, Truhe 2 `0x0143`; die dokumentierten Inventarzugänge sind vorhanden.
- Feldrasterwerte von Truhen bleiben nach dem Öffnen teilweise `0x03`. Im Menü ändern sich Feldpuffer stark. Ein Decoder muss den Gültigkeitsbereich des jeweiligen RAM-Bereichs berücksichtigen.

Diese Daten bestätigen die Decoder für den untersuchten Fall. Sie beweisen weder die Menüaktionen noch beliebige Party-Zusammenstellungen, Tod-/Statusfälle oder alle Sonderetagen. Itemnamen stammen aus bisherigen Zuordnungen, nicht aus einer hier neu durchgeführten ROM-Analyse.

Die Türmessungen `door_test_20261107_115938_UP_1.csv` und `...120019_DOWN_2.csv` dokumentieren die Passage bei x=38 zwischen y=16 und y=21 in beiden Richtungen. Sie enthalten jeweils fünf markierte Schritte und insgesamt 1722 bzw. 822 Ereignisse. Das sind konkrete Passagebelege für dieses Objekt, keine universelle Kollisionstabelle.

### Bot-Versionen und Run-Nachweise

| Aussage | Abgleich |
|---|---|
| v1.7 erreichte Etage 10 autonom | Im Projektstand als Nutzer-/Emulator-Test überliefert. Original-Console-Log hier nicht vorhanden; v1.7 hat noch keinen CSV-Recorder. |
| v1.7.3 ist die jüngste Entwicklungsfassung | Dateibestand und Versionsvergleich bestätigen dies. Etage 10 mit dieser Fassung bleibt unbestätigt. |
| Navigation funktioniert im jüngeren Angriffsversuch | `run_20261107_161005_events.csv`: 232 Ereignisse, 188 `move`, vier Etagenwechsel, fünf beobachtete Etagen und sechs `battle_start`/`battle_end`. Jedes Kampfende ist `result_unverified`. Keine Aussage über sechs sicher gewonnene Kämpfe. |
| Frühere Kampfwartezeit war zu kurz | `run_20261107_155119_events.csv` endet mit `attack_timeout`, `cycles=30`; konsistent mit der früheren Konfiguration. Nicht allein aus der CSV beweisbar, ob anschließend ein Sieg möglich gewesen wäre. |
| Belastbare Erfolgsquote vorhanden | Nein: 13 Recorder-Aufnahmen, 943 Ereignisse, kein `success`. Viele Fortsetzungen/Debugversuche; diese Aufnahmen sind keine 13 unabhängigen vollständigen Runs. |
| Automatische Heilung und Truhenöffnung vorhanden | Nein. Datenstrukturen sind untersucht, die dazugehörigen Bot-Aktionen fehlen. |

Die genaue Bot-Datei lässt sich den alten Recorderdateien nicht beweissicher zuordnen: Ein Hash-/Konfigurationsmanifest fehlt. Der Versuch von 16:10 ist mit dem beschriebenen v1.7.3-Verhalten vereinbar. Die beobachtete Etagenzahl ist ein Zähler seit Skriptstart, keine verifizierte absolute Dungeon-Etage. Charakterlevel 4 ist eine andere Größe und wird noch nicht protokolliert.

### Nachzuziehende Dokumentationspunkte

- Die Pfade in Lua und Notebooks passen noch zur früheren Ordnerlage. Das ist nach der heutigen Umorganisation ein konkretes Integrationsproblem.
- Der Run-Viewer beschreibt Truhenfarbe noch als unbekannt und liest immer acht Kandidaten. Zahl, Öffnungsmaske und Reward-Flags aus den späteren Messungen sind noch nicht integriert.
- `VALIDIERTE_RAM_ADRESSEN.json` ist ein Ergebnisbericht mit Beschreibungstexten, kein unmittelbar verwendbarer Konfigurationsadapter. Bei Zaubertruhen enthält `item_id` noch `0x801D` bzw. `0x800E`; der künftige Decoder muss Rohwort, Flags und typisierte Item-/Zauber-ID trennen. Bestehende Messberichte dabei unverändert erhalten.
- `memory_map.toml` enthält 906 Einträge und bezeichnet sich ausdrücklich als `lufia2-usa`. Der Katalog ist Recherchehilfe; zusätzliche Menüadressen sind für die deutsche Fassung noch nicht validiert. Herkunftscommit und Lizenzbeleg fehlen im lokalen Paket.
- Das aktuelle externe Decomp benennt `7F:E696` als `CAVE_FLOOR`; der lokale TOML-Katalog bezeichnet dieselbe Adresse noch als unbekannt. Das ist ein gezielter **Messkandidat**, keine bestätigte deutsche Etagenadresse. Sie liegt vor dem Anfang der bisherigen 256-Byte-Recorder-Headerdumps; vollständige WRAM-Dumps enthalten sie. Quelle: [Decomp-Header](https://github.com/Cellenseres/Lufia2Decomp/blob/main/src/cave/wram.h), geprüft am 08.11.2026.

## Technische Befunde im aktuellen Code

Zeilenangaben beziehen sich auf die unveränderte v1.7.3 unter `Lua Skripte/`.

| Priorität / Evidenz | Befund und Auswirkung | Nächste Maßnahme |
|---|---|---|
| P0, statisch belegt | `state.attack_repeat` fehlt im Anfangszustand (Z. 85), wird aber bei einem bewegungsbedingten Angriffskampf in Z. 616 indiziert. Erst die Etagenwechselzweige initialisieren es (Z. 845/870). Ein Kampf vor dem ersten beobachteten Etagenwechsel kann deshalb mit nil-Zugriff abbrechen. | In neuer Korrekturfassung initialisieren; Erstetagenkampf gezielt testen. Die jüngere CSV hat den ersten Angriffskampf erst auf beobachteter Etage 3 und widerspricht dem Fehler somit nicht. |
| P0, statisch belegt | `RUN_ROOT` (Z. 59) und Laborpfade zeigen auf den alten Desktop-Ordner. Ein fehlgeschlagenes Recorder-Öffnen schaltet die Aufzeichnung nur ab; der Bot läuft weiter. | Vor Testbeginn konfigurierten Datenordner prüfen; Benchmark-Modus ohne funktionierenden Recorder nicht starten. |
| P1, statisch belegt | Kampfbehandlung ist zeitgesteuert: A-Zyklen und anschließend 90 Frames A (Z. 560–605). `not battle()` belegt weder Sieg noch wiederhergestellten Feldzustand. Der frühe Rückkehrzweig nach der Startwartezeit durchläuft nicht einmal den gemeinsamen Ergebnisabschluss. | Einheitliche, begrenzte Kampf-/Ergebnis-/Feldzustandsmaschine; erst aus bestätigtem Feldzustand Navigation oder Heilung erlauben. |
| P1, statisch belegt | `signature()` nutzt nur Spawn-/Treppenkoordinaten (Z. 712), keinen verifizierten Etagenwert. Wechselzählung und Übergangschecks sind auf zwei Hauptschleifenzweige verteilt. Nach `await_map_ready()` werden zuvor gelesene Koordinaten nicht erneut erfasst; im Headerwechselzweig kann nach Erreichen des Ziels noch eine weitere Aktion erfolgen. | Zentraler Etagenwechsel mit stabiler Beobachtung, frischen Koordinaten und sofortiger Zielprüfung. Absolute Etage zunächst separat als unbekannt führen. |
| P1, in CSV nachgewiesen | Start direkt auf der Treppe: Aufnahmen 15:19:52 und 15:20:12 enthalten nur `floor_start` mit Spieler=Ziel (14,57). Der Code wartet dann nur auf einen Wechsel. | Begrenztes Wegtreten/Wiederbetreten auf verifiziertem Nachbarfeld; als eigener Testfall. |
| P1, statisch belegt | Fehlerpfade verwenden `error()`; Controllerfreigabe steht nur am normalen Dateiende (Z. 934). Recorderhandle hat keinen zentralen Abschluss; Tod ist nur die Koordinatenheuristik (3,7), meist ohne eigenes Endereignis. | Gemeinsamer kontrollierter Abschluss für Fehler/Timeout/Tod; Tastenfreigabe, Flush/Close und Abschlussgrund auch bei Abbruch. Keine Behauptung, dass BizHawk aktuell tatsächlich Tasten festhält. |
| P1, Messung und Code | Kein Ressourcenmodell: keine KP-/MP-/Inventar-/Party-Beobachtung im Bot. Gegnerliste testet allein `status==0`, liest keine Actor-ID und kann andere aktive Zustände übersehen. `battle_end`-Gegnerdaten können außerhalb der Feldphase ungültig sein. | Validierte KP/Inventarwerte zuerst lesend integrieren; Actor-ID und State-Bits nur nach gezieltem Zustandsvergleich ergänzen. Beobachtungen mit Gültigkeitsstatus versehen. |
| P2, statisch belegt | Der Navigator macht bis zu sechs ungewichtete BFS-Suchen und bewertet danach Länge plus **pauschale** Risikostufen-/Fallbackstrafen (Z. 415–510). Das sind keine gewichteten Kantenkosten; Grasmenge, Anzahl riskanter Felder und tatsächliche Kampferwartung gehen nicht ein. Die alte Funktion `cost()` und `heuristic()` werden nicht benutzt. | BFS als Referenz behalten. Erst später einen Dijkstra-/A*-Planer mit echten Kosten auf identischer Kollisionslogik offline vergleichen. |
| P2, statisch belegt | Gefahren-/Blockadekanten gelten bis Etagenende; Gegner bewegen sich aber. `attack_repeat` zählt Kontakte je Kante ohne Rücksetzung bei lokalem Fortschritt. `MAX_FLOORS` und `MAX_REPEAT_ENCOUNTERS` werden nicht verwendet. | Dauerhafte Wandbelege von zeitweisen Belegungen trennen; Konfiguration und Zählersemantik erst nach Referenztests vereinfachen. |
| P2, statisch belegt | `MAX_ACTIONS` begrenzt Bewegungsversuche, nicht sämtliche Frames/Warteschleifen. Die Schleife für ungültige Koordinaten kann ohne globale Frist weiterwarten. | Zusätzlich Frame-/Fortschrittsbudget über den gesamten Lauf; Timeout eindeutig protokollieren. |
| P2, statisch belegt | Recorder schreibt Anfangskarten, keine laufenden Kartenänderungen. Ereignispositionen können schon die neue Etage zeigen, aber noch die alte Etagen-ID tragen. Headerwechsel erzeugt nicht in jedem Pfad `floor_change`. Erfolgstext `floor_10` ist fest verdrahtet. | Schema, Übergangsevents, Kartendeltas und konfigurationsabhängige Erfolgsmeldung definieren; alte CSV-Importe weiter unterstützen. |

Die Rechteckbegrenzung mit Rand, der Ausschluss x<6 und die `0x10`-Oberrandregel bleiben Heuristiken. Erfolgreiche lokale Bewegungstests sind stärker als eine isolierte Tileklassifikation. Die Navigation liest RAM direkt statt über ein gemeinsames unveränderliches Zustandsobjekt; das erschwert Offline-Tests und eine spätere Python-Anbindung.

## Python und Viewer

Das Topologiewerkzeug suchte seine BIN-Dateien zuvor neben der `.py`-Datei. Nach der Neuordnung schlägt schon `load_snapshot(66)` fehl. **Kleine Reparatur durchgeführt:** Standarddatenordner relativ zum Projekt unter `Lufia_RAM_Lab`, optional `--data-dir`, Bericht nur auf explizites `--output`. Historische Befunddatei und A*-Logik bleiben unverändert.

Die neun Kombinationen aus drei Snapshots und drei Hypothesen ergeben wieder die dokumentierten Kosten/Knotenzahlen:

| Snapshot | baseline | vertical_20 | no_20 |
|---|---|---|---|
| 0058 | 48 / 170 | 26 / 62 | kein Pfad / 58 |
| 0059 | 72 / 728 | 58 / 559 | 108 / 1716 |
| 0066 | 42 / 106 | 28 / 81 | kein Pfad / 28 |

Die Laufzeiten sind rechnerabhängig und wurden nicht als Regression festgeschrieben. Diese Modelle verwenden andere Regeln als der aktuelle Lua-Bot und sind keine Validierung seiner Navigation.

Weitere Werkzeugthemen:

- Viewer und RAM-Analyse-Notebook enthalten alte absolute Pfade. Der Viewer legt `RUNS` sogar vor der Prüfung von `ROOT` an; dadurch kann ein falscher alter Pfad neu entstehen.
- Der Import erkennt eine Aufnahme nur am Namen wieder. Wenn die Quelle beim ersten Import noch wächst, wird eine spätere erneute Auswahl nicht aktualisiert. Import nur abgeschlossener Aufnahmen oder explizite sichere Aktualisierung mit Herkunftsmanifest vorsehen.
- Truhenstatus/-farbe fehlen; Grasaktionen werden an Spielerkoordinaten statt den Zielkoordinaten aus `details` markiert. Momentane Menüdaten dürfen keine vermeintlichen Kartenevents werden.
- Notebook-Auswertung und Dateiverwaltung sind gekoppelt. Gemeinsame Python-Decoder/Importer zuerst in normale Module auslagern; Notebook auf Visualisierung beschränken.
- Noch keine Abhängigkeitsliste, automatisierte fachliche Regressionen oder zusammenhängende Replay-/Trainingsschnittstelle vorhanden. Die historischen Analysetools in ZIP-Dateien ebenfalls erhalten.

## Kleine Änderungen dieser Bestandsaufnahme

1. README mit eindeutigen Einstiegen und Betriebsgrenzen ergänzt.
2. Vorläufige Git-Freigabeliste angelegt: zunächst nur README, `.gitignore`, diese Bestandsaufnahme und Roadmap. Kein `git init`, kein Commit, kein Upload.
3. Python-Diagnosepfad repariert und unbeabsichtigtes Überschreiben des historischen Befunds als Standard entfernt.
4. Lokales Hash-/Archivinventar erstellt; Bestandsaufnahme und Roadmap ergänzt.

Es wurden keine Projektdateien gelöscht, umbenannt oder verschoben. Lua-Dateien, Notebooks, Messdaten, Run-Importe und Archive blieben bytegleich. Insbesondere ist der P0-Initialisierungsfehler hier bewusst nur dokumentiert; seine Behebung gehört in die nächste überprüfbare Bot-Fassung.

### Abschlussprüfung

- Hashvergleich gegen das Anfangsinventar: 818 der 819 vorhandenen Dateien unverändert; ausschließlich das beabsichtigt reparierte Python-Werkzeug geändert. Keine fehlenden Dateien.
- Diagnosewerkzeug mit Standardpfad aus dem Projekt und einem anderen Arbeitsverzeichnis ausgeführt: jeweils alle neun Kosten-/Knotenpaare reproduziert. Explizite Daten-/Berichtspfade ebenfalls geprüft; historischer Befund unverändert.
- Git-Freigabeliste mit temporären Git-Metadaten außerhalb des Projekts geprüft: vier vorgesehene Dateien zugelassen, zehn Stichproben für private Daten, Quellcode, Rohdaten und Zustände ausgeschlossen. Im Projekt kein Repository angelegt.
- Lokale Links der neuen Markdown-Dokumente geprüft. Keine neuen Emulator-/Lua-Laufzeittests; alle Aussagen dazu bleiben entsprechend begrenzt.

## Empfohlene spätere Struktur

```text
README.md
docs/                  # Projektstand, Evidenzregister, Architektur, Roadmap
src/lua/               # neue aktive Entwicklungsfassung und ihre Module
reference/lua/         # unveränderte Meilensteine mit Hashmanifest
tools/lua/             # Messwerkzeuge, kein konkurrierender Controller
tools/python/          # Decoder, Import, Kennzahlen, später Replayexport
analysis/              # Notebooks, die diese Python-Module verwenden
tests/                 # synthetische Fixtures, privat zusätzlich Messdatentests
data/examples/         # ausdrücklich geprüfte, möglichst synthetische Beispieldaten
local/                 # ignoriert: Rohdaten, Runs, Zustände, lokale Konfiguration
web/                   # später statischer Replay-Viewer
training/              # erst nach belastbarer Umgebung und Reset-/Step-Schnittstelle
```

Das ist ein Zielbild, kein bereits vollzogener Umbau. Zunächst private Daten unverändert lassen und alle Abhängigkeiten dokumentieren; anschließend einen zusammenhängenden Umzug mit Pfadkonfiguration und Inventarvergleich durchführen. ROMs, Emulatorzustände und ungeprüfte WRAM-Dumps bleiben privat. Ein Repository für die eigene Software sollte gezielt zusammengestellt werden; fremde Decomp-Daten benötigen belegte Herkunft und eine getrennte Lizenzprüfung.
