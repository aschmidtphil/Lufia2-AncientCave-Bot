# Ahnenhöhlen-Bot v1.7.9: Charakterauswahl korrigiert

Stand: **11.11.2026**. Aktuelle Startdatei:
`Lua Skripte/lufia_ahnenhoehlen_bot_v1_7_9.lua`.
Die inzwischen acht Hilfsmodule bleiben im selben Ordner. Nur diese Startdatei laden.

**Weiterer Praxisnachtrag:** Vier Optimal-Durchgänge sind inzwischen abgeschlossen,
dreimal mit Slotwechsel. Ein nachfolgender Navigationsfix ergänzt Schleifenschutz und
eine eindeutige Zielanzeige. [Aktueller Befund](NAVIGATION_SCHLEIFENSCHUTZ_2026-11-11.md).

In BizHawk vorher alle anderen laufenden Lua-Skripte stoppen. Weder ältere
Botfassungen noch die Hilfsmodule zusätzlich starten: Die Startdatei lädt
`lufia_equipment.lua`, den Monitor und die übrigen Module selbst.

## Zweiter Praxisnachtrag: Befehlsmenü 1 × 5

Die beiden Versuche um 09:36 erreichen jetzt korrekt Maxims Ausrüstungsmenü:
Cursor `07`, Charakterindex `0`, Datensatzzeiger `0BAD`, lokale Auswahl `0`.
Beide neuen deutschen WRAM-Snapshots zeigen dabei **eine Spalte mit fünf Zeilen**.
Die Routine hatte nur die zuvor angenommenen Varianten 1 × 3 und 3 × 1 zugelassen
und stoppte deshalb mit `equipment_commands_missing` vor dem Optimal-Befehl.

Das Hilfsmodul akzeptiert nun zusätzlich genau das gemessene 1 × 5-Raster.
Der vom Nutzer beobachtete Optimal-Eintrag bleibt lokale Auswahl 1. Charakterzeiger,
Cursorposition und Itembilanz werden weiterhin geprüft. Unbekannte Raster erhalten
keine pauschale Freigabe. Die Startdatei bleibt **v1.7.9**; sie muss nach dem Update
neu gestartet werden, damit das geänderte Hilfsmodul geladen wird.

## Im deutschen Emulator beobachteter Fehler

Zwei Aufnahmen um 09:15 zeigen denselben Abbruch von v1.7.8:
`equipment_first_member_mismatch`. Der Bot hatte „Rüstung“ geöffnet und war
im Charakterwähler angekommen. Die privaten WRAM-Snapshots zeigen:

| Merkmal | Wert |
|---|---:|
| aktiver Cursor bei `0x14A9` | 6, Charakterwähler |
| dessen Spalte/Zeile | 0 / 0, Maxim |
| Raster | 2 × 2 |
| globaler Menüindex bei `0x14B3` | 6, noch vom Hauptmenü |

Die Cursorposition war korrekt. Die Prüfung hatte den nicht aktualisierten
globalen Index für den aktuellen Charakterindex gehalten. Der Abbruch erfolgte
vor einer Optimal-Bestätigung. Anschließend wurde das Menü mit B wieder geschlossen.

Die bisherige Simulation schrieb den globalen Index bei jedem Bildschirmwechsel
sofort neu und bildete diesen tatsächlichen Spielzustand deshalb nicht ab.

## Korrektur

`lufia_equipment.lua` berechnet `selection_index` aus Spalte, Zeile und Breite
des aktiven Cursors. Der globale Index bleibt als separater Diagnosewert erhalten.
Vor dem Bestätigen von Maxim wird die lokale Auswahl 0 geprüft; nach dem Bestätigen
müssen der tatsächliche Charakterzeiger und der aktive Ausrüstungscharakter stimmen.
Die Optimal-Auswahl und die Rückkehr nach ihrer Bestätigung benutzen ebenfalls
die lokale Cursorposition. Ein alter globaler Index allein berechtigt keine Aktion.

Eingabeereignisse und Wartefehler enthalten jetzt Cursor, Spalte/Zeile, lokale Auswahl,
globalen Index sowie Charakterindex/-zeiger. Bei einer weiteren Menüabweichung liegt
damit der entscheidende Kontext direkt im Trace vor. Die bestehenden Prüfungen der
Itembilanz, Ausrüstungsslots, Ressourcen und manuellen Übernahme bleiben aktiv.

## Name und bestehendes Verhalten

Die aktuelle Fassung heißt **Ahnenhöhlen-Bot v1.7.9**. Neue Startdatei,
Konsolenpräfix `[AHNENBOT]`, Overlay und Monitorfenster verwenden den neuen Namen.
Ältere Einstiegsskripte bleiben historische Referenzen. Der v1.7.8-Stand vor diesem
Fix wurde als vollständiges Bundle mit Hashmanifest privat gesichert.

Sammelstrategie, Kraftwasser-Heilung, deutsche Kampfnamen, regelmäßiges Optimal und
die Ziel-Etagen-Regel entsprechen weiterhin der
[v1.7.8-Beschreibung](V1_7_8_TRUHEN_GEGNER_AUSRUESTUNG_2026-11-11.md).
Standardziel: vierzigste beobachtete Etage einschließlich dortiger erlaubter Truhen.

## Prüfung

**150 Offline-Tests bestanden** mit `python -B -m unittest discover -s tests -q`.
Zusätzliche Regressionen verwenden die zwei neuen deutschen Fehlersnapshots und prüfen:

- Cursor 6 auf Maxim wird trotz globalem Index 6 korrekt behandelt;
- eine gemerkte Optimal-Position bleibt nach Charakterwechsel verwendbar;
- ein alter globaler Index gibt keine falsche Befehlsposition frei.
- beide neuen 1 × 5-Snapshots werden akzeptiert und vier Charaktere nacheinander geprüft;
- das bisherige 1 × 3-Raster bleibt unterstützt, ein unbekanntes Raster wird abgewiesen.

Die Simulation erhält globale Indizes jetzt über Bildschirmwechsel hinweg, statt sie
automatisch an die neue Ansicht anzupassen. Die Tests umfassen weiterhin vier
Charaktere, die neue Startdatei und die Rückkehr zur Feld-/Truhenentscheidung.

Die beobachteten Menüabbrüche sind damit offline reproduziert und korrigiert.
Inzwischen wurden vier Ausrüstungsfolgen im neuen Lauf ausgeführt, siehe den oben
verlinkten Navigationsnachtrag. Weitere Menüzustände und ein vollständig autonomer
längerer Lauf bleiben zu prüfen. Die Zahlen des belegten v1.7.7-Laufs bleiben separat.
