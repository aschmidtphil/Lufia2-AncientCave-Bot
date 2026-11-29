# Praxisbefunde und Fehlerkorrektur – 09.11.2026

## Erfolgreicher Monitorlauf vom 08.11.

Quellen: `Textdokument (neu).txt`, `Lufia_RAM_Lab/run_20261108_224947_events.csv` und `monitor_20261108_224946_000_trace.csv`. Die Aufnahmen wurden gelesen und unverändert erhalten.

- 231 Recorder-Ereignisse: zehn Etagenstarts, neun Wechsel, 194 protokollierte Bewegungen, sechs Grasaktionen und zwei Begegnungen. Das Skript beendet sich mit `success`.
- Der Start liegt auf einer bereits laufenden Etage. Der Etagenrohwert steigt 6→15; nach der bisherigen quellengestützten Interpretation entspricht das ungefähr Spiel-Etage 5→14. Sicher nachgewiesen sind hier neun Wechsel und das relative Skriptziel, kein neuer vollständiger Run ab Etage 1.
- 5759 Monitorzeilen; Abschluss `monitor_end / Bot beendet`.
- Der Nutzer hat die Party-/Itemanzeige und das Erkennen des sichtbaren Erfahrungspunktescreens im Spiel bestätigt. Das gilt als positiver Emulatorbefund für diesen Durchlauf. MP-Verbrauch, Ausrüstungswechsel, Zauberlernen und sichtbare Level-up-Dialoge benötigen weiterhin eigene Kontrollen.

Der erste Kampf zeigt die Abfolge `battle → enemies_down_candidate → victory_candidate → results_candidate → Feld`. Die Ergebnisphase liegt bei Emulatorframes 67645–68144. Ihre Kombination lautet: Kampfmarker FF, Textflags A0, Kontrollflags 83, Ergebnis 00 und Fenster `3:2:26:6`. Die EP-Belohnung beträgt 103; Dekar und Selan erhalten jeweils 236→339 EP. Maxim und Artea stehen danach bei 0 KP und bekommen in dieser Aufzeichnung keine EP. Kein Charakterlevel steigt in diesem Lauf.

Im zweiten Kampf zeigt der Trace dagegen Ergebnis 02 bei weiterhin drei kampffähigen Gegnerdatensätzen und unveränderten EP: eine stark gestützte **Flucht**, obwohl der Controller im Angriffsmodus lief. Eine plausible Ursache sind die festen A-Sequenzen für vier lebende Mitglieder bei inzwischen zwei ausgefallenen Charakteren; der genaue Eingabeverlauf ist damit noch nicht bewiesen. Die Kampfsteuerung bleibt ein offener Zuverlässigkeitspunkt.

## Heilfeld nachträglich lokalisiert

Die manuelle Markierung wurde verpasst, aber die Telemetrie reicht zur Eingrenzung:

| Merkmal | Messung |
|---|---|
| Position | **(9,75)** |
| Relative Etage | siebte beobachtete Etage dieser Aufnahme |
| Etagenrohwert | 12; bisherige Interpretation: Spiel-Etage 11 |
| Letzte Messung vorher | Frame 68817, Sequenz 4967 |
| Heilung sichtbar | Frame 68822, Sequenz 4968 |
| Dekar | 38/102 → 102/102 |
| Selan | 2/45 → 45/45 |
| Maxim / Artea | bleiben bei 0 KP; keine Wiederbelebung |
| MP | unverändert |
| Feldanforderung | 00 → **02**, passend zur HP-Felderholung |
| Ursprüngliche Feldkachel | `08`, Gras; vor Betreten mit B entfernt |

Der Recorder protokolliert `grass_cut`, Ziel `9:75`, auf der relativen Etage 7. Der erhaltene Etagendump enthält dort vor dem Schnitt `0x08`. Zusammen mit dem Nutzerbericht, KP-Sprung und Erholungsflag ist die Fundstelle gut belegt. Der Graswert allein unterscheidet dieses Heilfeld weiterhin nicht von gewöhnlichem Gras.

Der Monitor protokolliert solche nachträglichen Erholungsbeobachtungen jetzt automatisch als `recovery_candidate` und merkt sich den Ort mit dieser Herkunft. Dafür müssen Feldkontext, Etage/Signatur, plausible Partywerte, unveränderte Maximalwerte/Level und ein passendes Erholungsflag zusammenpassen. Das ist eine Erkennung **nach Kontakt**, keine Voraberkennung eines versteckten Heilfeldes. Öffnungsbit-Änderungen derselben Truhe werden als `chest_open_observed` protokolliert.

## Spawn auf Treppe und berichteter Truhenfehler

Quellen: `run_20261108_225404_events.csv` und `monitor_20261108_225403_000_trace.csv`.

Nach dem Wechsel auf die vierte beobachtete Etage sind Spieler, Spawn und Treppe identisch: **(8,51)**. Die alte Hauptschleife erhält einen leeren Pfad und wartet nur auf einen Etagenwechsel. Das erneute Betreten des Triggers fehlt.

Im weiteren Verlauf stehen im Trace zunächst weiterhin (8,51), dann manuell erreichte Positionen bis (10,54). Dort wechselt die Truhenmaske 0→1. Elf Emulatorframes später endet der Bot mit dem bereits laufenden Treppen-Timeout. Im vorliegenden Protokoll ist somit **kein unabhängiger Truhenprogrammfehler** nachgewiesen: Die alte Warteannahme wurde trotz veränderter Position nicht verworfen. Falls eine andere Truhenfehlermeldung auftritt, ist deren Wortlaut zusätzlich auszuwerten.

**Nachtrag nach der weiteren Nutzermeldung:** Ein zweiter Lauf (`run_20261109_194803_events.csv`) endet tatsächlich beim Truhenöffnen mit `stop_no_path` bei (21,52), Zieltreppe (8,63). Das ist ein eigenständiger Fehler und erweitert den damaligen Befund. Die neue Testfassung ist **v1.7.5**; siehe [Truhenfehler, Belege und Testanleitung](TRUHENFEHLER_2026-11-09.md). Die folgenden Abschnitte beschreiben weiterhin den vorherigen v1.7.4-Stand.

## Neue Testfassung v1.7.4

Einstieg: `Lua Skripte/lufia_treppen_sprinter_v1_7_4_monitor.lua`. Die neue Datei benötigt zusätzlich `lufia_stair_retry.lua`; beide liegen im selben Skriptordner. Die bisherigen v1.7/v1.7.3-Referenzen und der alte Monitor-Boteinstieg bleiben erhalten. Ein zusammengehöriger Stand der vier bisherigen Monitor-/Botdateien ist außerdem privat unter `Projektübergabe/local_audit/reference_20261108_monitor/` mit Hashmanifest gesichert.

Änderungen:

1. Ein Spawn direkt auf dem Ziel löst einen begrenzten Weg-/Rückschritt aus. Links hat Vorrang, danach rechts, unten, oben. Nur modellseitig begehbare Nachbarn mit möglichem Rückweg werden versucht; Gras, unbekannte Durchgänge und nahe Gegner werden vermieden. In der konkret fehlgeschlagenen Karte ist links `0x30` und damit keine freigegebene Kante; der Offline-Test nimmt rechts und zurück.
2. Die Bewegungen werden anhand der tatsächlichen Position geprüft. Bei Kampf, Dialog oder unerwarteter Bewegung wird kein blinder Rückschritt gesendet. Es gibt höchstens zwei Retry-Runden und zusätzlich ein Aktionslimit.
3. Ein neuer stabiler Etagenheader reicht auch dann, wenn die Position nicht mehr als drei Felder springt. Die bisherige Distanzbedingung konnte gültige Wechsel übersehen.
4. Verändert sich die Position während des Treppenwartens, wird neu geplant. Dialog-/Menü-/Ladephasen bekommen eine eigene begrenzte Wartephase mit freiem Controller; der Bot bestätigt solche manuellen Dialoge nicht blind mit A.
5. Koordinaten werden nach einem Headerwechsel frisch gelesen. Ein dabei erreichtes Skriptziel stoppt vor der nächsten Bewegung. Das Erfolgsereignis nennt jetzt die beobachtete Etage statt eines fest verdrahteten `floor_10`.

Diese Fassung ist offline getestet und noch nicht im Emulator abgenommen. Besonders die neue Bereitschaftsprüfung mit Servicebank 83 und Textflags 00 muss bei weiteren Dialogen beobachtet werden. Unbekannte Phasen führen zu begrenztem Warten und gegebenenfalls einem erklärten Stopp. Der Bot bleibt vorerst ein Treppensprinter; automatische Heilung, Truhenöffnung und RL-Steuerung sind noch nicht enthalten.

Abschlussprüfung: **65 Offline-Tests bestanden**. Darunter sind der konkrete Treppenspawn mit aufgezeichneter Karte, ein Headerwechsel ohne Positionssprung, sichere Alternativnachbarn, blockierte Schritte, Kampf-/Dialogunterbrechungen, manuelle Positionsänderung, automatische Erholungsprotokollierung und die vorbereitende Reward-Funktion. Eine normale simulierte Bewegung in v1.7.4 stimmt hinsichtlich Eingabe, Position und Framezahl mit der unveränderten v1.7.3 überein. Die verwendeten Rohlogs wurden per Hash unverändert geprüft; Quellen und strukturierte Belege liegen privat in `local_audit/practice_20261109.json`.

## Nächster Spieltest

Die neue v1.7.4 allein in BizHawk starten. Wenn möglich den Zustand mit Spieler=Spawn=Treppe verwenden. Prüfen, ob ein einzelner verifizierter Ab-/Rückschritt einen weiteren Wechsel auslöst. Das gewünschte Nachbarfeld hängt von der konkreten Karte ab.

Einen manuellen Truhentest zunächst mit dem manuellen Monitor ausführen. Für eine Zusammenarbeit mit dem laufenden Bot ist bislang nur das Unterbrechen/Neuprüfen des Feldzustands abgesichert; es gibt noch keinen vollständigen manuellen Übernahmemodus.
