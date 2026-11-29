# v1.7.7: Heilmenü-Korrektur, Truhenstrategie und Kapselmonster

Neue Testfassung vom **10.11.2026**: `Lua Skripte/lufia_treppen_sprinter_v1_7_7_monitor.lua`. Nur diese Startdatei in BizHawk laden. Alle Hilfsmodule liegen im selben Ordner: `lufia_healing.lua`, `lufia_loot.lua`, `lufia_loot_values.lua`, `lufia_live_monitor.lua`, `lufia_monitor_core.lua`, `lufia_stair_retry.lua`.

Die früheren Bot-Einstiegsdateien bleiben erhalten. Ein zusammengehöriger Stand von v1.7.6 und ihren bisherigen Heil-/Monitormodulen liegt zusätzlich privat unter `Projektübergabe/local_audit/reference_before_loot_20261109/`. **Nachtrag:** Die Funktionen wurden inzwischen in einem vollständigen Emulatorlauf praktisch ausgeführt; die folgenden Abschnitte beschreiben überwiegend den Stand unmittelbar vor dieser Abnahme.

## Nachtrag: abgeschlossener v1.7.7-Lauf

Die lokale Aufnahme `run_20261110_215505_events.csv` belegt neun Etagenwechsel bis zur zehnten beobachteten Etage, 16 begonnene/beendete Kämpfe, elf bestätigte Kraftwasser-Anwendungen und neun `chest_opened`-Ereignisse mit Empfangsnachweis. Auf den ersten neun Etagen waren 42 geschlossene Truhen zu Beginn sichtbar; neun wurden geöffnet. Auf der zehnten Etage stoppte `TARGET_FLOOR=10` sofort; eine dort liegende blaue Truhe wurde nicht bewertet. Der Nutzer berichtet außerdem einen weiteren Lauf bis Etage 14. Diese Beobachtung ist hier nicht mit einer vollständigen separaten Telemetrie ausgewertet. Die praktischen Ergebnisse ersetzen die frühere Formulierung „Emulatorabnahme noch offen“ für die Grundfunktionen, belegen aber keine hohe Erfolgsquote oder sichere Behandlung aller Truhentypen. Technische Ursachen der geringen Truhenabdeckung und die nächsten Schritte stehen in [RL_ARCHITEKTUR.md](RL_ARCHITEKTUR.md).

## Nachgewiesene Ursache des Heilfehlers

Quellen: eingefügtes Konsolenlog sowie `run_20261109_205659_events.csv`, `run_20261109_205716_events.csv`, weitere Wiederholungen und zugehörige Monitortraces/-Snapshots. Beispiel: Nach X bei Recorderframe 32 und A bei Frame 66 erreicht das Spiel Cursor **09**, Raster **1×6**, Listenmodus **00**, ohne Itemmarkierung (`00FF`). Der alte Controller erwartet jedoch zwingend Cursor **07**, Raster **3×1**, und wartet bis Frame 320 auf einen bereits übersprungenen Zwischenschritt. In späteren Versuchen hat der Nutzer offenbar weiterbedient: Die Fehler-Snapshots zeigen dann bereits den Zielcursor 0A, korrektes Kraftwasser und Zielmodus 2.

Damit ist die zu enge Menüannahme experimentell belegt. Ein zu schneller Tastendruck allein erklärt diesen konkreten Stopp nicht. Das alte Simulationsmodell hatte den Zwischenschritt ebenfalls zwingend vorgegeben und diesen echten Spielpfad deshalb nicht geprüft.

Die neue Folge akzeptiert nach Tasche sowohl den Befehlsbereich als auch den direkten Eintritt in die Itemliste. NUTZ wird nur bestätigt, wenn dieser Schritt noch nötig ist. Ein schon erreichter Heilzielcursor wird ausschließlich bei passendem Item, markiertem Inventaroffset und Zielmodus angenommen. Die bereits vorhandene Verbrauchs-/KP-Prüfung bleibt erhalten. Tastendrücke dauern jetzt drei Frames; danach folgen mindestens 24 neutrale Frames, nach bestätigter Anwendung weitere 60 neutrale Frames. Die Folge hängt vom beobachteten Menüzustand ab; fünfmal A ist keine unveränderliche Voraussetzung.

Die Regel bleibt: Start unter 60 % Party-KP oder unter 35 % eines lebenden Mitglieds; während einer Heilpause Ziel mindestens 75 % je lebendem Mitglied. Ausgefallene Charaktere bekommen kein Kraftwasser. Der neue Test verwendet auch den echten deutschen Fehler-Snapshot mit seiner zugehörigen vor dem Menü aufgezeichneten Karte. Das ist nötig, weil das Menü Teile des Feldrasters als Arbeitsspeicher überschreibt; im Menü-Snapshot steht am Spielerfeld beispielsweise 0E. Ein Menü-Snapshot allein ist keine gültige Ausgangskarte für die Feldnavigation.

## Kapselmonster als separater Begleiter

Der vom Nutzer gefundene Eintrag bestätigt die bereits lokal gesicherte [Speicherkarte des US-Projekts](https://github.com/Cellenseres/Lufia2Decomp/blob/main/metadata/memory_map.toml): `7E:0A64` enthält vier 16-Bit-Partyzeiger, `7E:0A6C` den 16-Bit-Zeiger des Kapselmonsters im Kampf. Das sind **Zeigeradressen**, keine direkten KP- oder Levelwerte.

Der Decoder verwendet jetzt im Kampf den Zeiger aus `0A6C`, außerhalb den bestehenden Feld-/Menüzeiger aus `0A88`. Für den bislang belegten Datensatz `10DF` werden Level bei `Zeiger+0E`, KP bei `Zeiger+11` und Max-KP bei `Zeiger+25` gelesen. ID und Form stammen aus `11A3` und `11A4`. Unbekannte Zeiger, ungültige Formen/Level oder unplausible KP werden nicht als gültiges Kapselmonster ausgegeben.

Die vom Nutzer markierten deutschen Aufnahmen liefern weitere Belege:

| Markierter Snapshot | Kapsel-Level | Zeiger | KP / Max-KP-Kandidat |
|---|---:|---|---|
| `monitor_20261109_205049_000_mark_2857_WRAM.bin` | 1 | 10DF | 19/19 |
| `…_mark_4598_WRAM.bin` | 2 | 10DF | 19/25 |
| `…_mark_9815_WRAM.bin` | 3 | 10DF | 25/32 |

Die getrennte Levelentwicklung ist damit durch die Snapshots gestützt. Die sichtbaren KP-Zahlen sollen im nächsten Spieltest noch direkt verglichen werden. Der Monitor zeigt einen eigenen Kapselmonster-Eintrag und protokolliert `capsule_level_change_candidate`, wenn beim selben Begleiter und derselben Form im Kampf ein höheres Level beobachtet wird. Er gibt ID und Form aus; die Zuordnung zu einem deutschen Namen wie Avor ist noch nicht als feste ID-Namen-Tabelle validiert.

Der Begleiter wird nicht als fünfter Mensch in Party-KP, Kraftwasser-Menü oder Tastensequenzen eingefügt. Seine Kampfsteuerung bleibt beim Spiel. Die bisherige feste A-Kampfautomatik wird durch die neue Anzeige noch nicht zustandsabhängig.

Weitere Primärquellen, lokal auf Revision `6fc15bb88d473c23de106d3d96047186c278af05` gesichert: [Kapsel-Datensätze](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/party/capsule_records.c), [Level-/Statistikroutinen](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/party/capsule.c). Die US-Quelle allein ersetzt keine deutsche Spielmessung.

## Erste Truhenstrategie

`AUTO_LOOT = true` aktiviert die neue Strategie. Die Startgewichte stehen separat in **`Lua Skripte/lufia_loot_values.lua`** und lassen sich ohne Änderung der Navigation bearbeiten:

| Fund | Grundwert |
|---|---:|
| Rally, Zauber-ID 1D | 160 |
| Valor, Zauber-ID 1E | 140 |
| Blaue Truhe | zusätzlich 120 |
| Strong / Stronger / Champion | 90 / 110 / 125 |
| Kraftwasser | 30; zusätzlich 20 bei höchstens drei im Vorrat |
| Bratpfanne, Katalog-ID 037 | 2 |
| Sonstige unbekannte Items / Zauber | 8 / 15 |

MP- und Wiederbelebungsitems haben ebenfalls erste Tabellenwerte. Ein bereits mindestens einem Mitglied bekannter Zauber erhält nur 15 % seines Grundwerts. Diese Zahlen sind **aus den Nutzerpräferenzen abgeleitete Startgewichte**, keine gemessene Ausrüstungsstärke und kein trainiertes Modell. Die Namen stammen aus dem bestehenden ID-Katalog; unbekannte deutsche Zuordnungen werden nicht neu geraten.

Für jede erreichbare Truhe berechnet der Bot einen Weg zu einem benachbarten Interaktionsfeld und danach zur Treppe. Der Umweg ist die zusätzliche Schrittzahl gegenüber dem direkten Treppenweg. Die Wege verwenden die gerichteten Kollisionsregeln des Bots, meiden das Betreten der Truhe und planen nicht durch den Treppentrigger hindurch. Unbekannte 20-Durchgänge werden für optionale Truhenumwege nicht zusätzlich freigegeben.

Die erste Bewertungsfunktion lautet:

`Score = Fundwert − 1,5 × Umweg − 35 × Gegnerfelder − 6 × Gegner-Nahfelder`

Ein positiver Score reicht nur bei erfüllten Grenzen: höchstens 60 zusätzliche Modellschritte, keine aktuell belegten Gegnerfelder, höchstens zwei Nahfelder auf Hin-/Weiterweg, keine ausgefallenen Mitglieder, mindestens 55 % Party-KP und mindestens 35 % je Mitglied. Zuvor hat die automatische Heilung Vorrang. Der gewählte Truhentarget bleibt nach Möglichkeit bestehen, damit der Bot nicht bei jedem Schritt zwischen ähnlich bewerteten Truhen wechselt. Nach spätestens 100 Bewegungen für dasselbe Ziel wird es für diese Etage aufgegeben.

Diese Kosten sind Modellwerte. Grasaktionen, Menüdauer und sich bewegende Gegner werden nicht als präzise Zeit-/Schadensprognose modelliert. Nach jedem Schritt werden Beobachtung und Truhenweg neu geprüft; das ist noch keine kalibrierte Risikostrategie.

## Öffnen und Bestätigen

Am benachbarten Feld prüft der Controller Kontext, Position, unveränderten Truheneintrag und eine echte geschlossene Truhenkachel 02/03. Er lässt die letzte Gehbewegung auslaufen, richtet den Spieler zur Truhe aus und sendet einen getrennten A-Tastendruck. Danach wartet er mit freiem Controller begrenzt auf das Öffnungsbit und einen stabilen Feldzustand. Nach erfolgreichem Öffnen wird das vollständige Kartenraster nochmals geprüft.

Ein Item gilt als erhalten, wenn sein Inventarbestand steigt; ein neuer Zauber, wenn er anschließend in der gelesenen Zauberliste mindestens eines Mitglieds auftaucht. Erst dann zählt der einmalige Sammelwert. Ein Öffnungsbit allein vergibt keine Sammelpunkte. Bereits offene und in dieser Etage erfolglos versuchte Truhen werden nicht erneut verfolgt. Ohne Öffnungsnachweis gibt es keine A-Schleife; der Bot kann zur Treppe weiterplanen.

Ein unbekanntes Lern-/Auswahlmenü, ein voller Rucksack mit Entscheidung, ein unerwarteter Kontextwechsel oder ein nicht endender Dialog kann weiterhin einen kontrollierten Stopp mit privatem Diagnose-Snapshot auslösen. Solche neuen Menüs werden nicht auf Verdacht bestätigt. Die neue Automatik kann Truhen erreichen und die gewöhnliche Öffnung ausführen; eine allgemeine Auswahlroutine für alle möglichen Truhen-/Zauberdialoge ist noch offen. Das muss besonders beim ersten Rally-Fund praktisch geprüft werden.

## Anzeige, Protokollierung und RL

Das Monitorfenster zeigt Zieltruhe, verfügbaren Fundwert, um Kosten verminderten Score und den bestätigten Sammelwert des laufenden Botstarts. Der Recorder ergänzt `loot_target`, `chest_attempt`, `chest_opened`, `chest_skipped`, `chest_interrupted` und `chest_fault`. Bestätigte Funde tragen Wert und Empfangsnachweis im Ereignis. Der Trace enthält zusätzlich Kapsel-ID, Form, Level und KP.

Für RL sind zwei Dinge getrennt zu halten: Die aktuelle Wertetabelle wählt Ziele für den Regelbot. Eine spätere Trainingsumgebung kann bestätigte Funde einmalig in ihre Reward-Funktion übernehmen. Die bestehenden Python-Rewards wurden hier nicht um eine unkontrollierte Wiederholungsbelohnung erweitert. Weder eine Modelltrainingsschleife noch eine lernende Loot-Policy ist mit dieser Fassung entstanden. Überleben und Etagenfortschritt müssen im späteren Reward stärker gewichtet werden als beliebiges Truhensammeln; sonst lernt ein Modell unter Umständen Sammeln statt des eigentlichen Run-Ziels.

## Historischer Testplan und Offline-Abnahme

Die Offline-Tests prüfen den direkten deutschen Eintritt in die Itemliste, den gespeicherten Heilfehler mit zugehöriger Karte, niedrig-/hochwertige Umwege, bekannte Zauber, Gegner-/KP-Grenzen, erreichbare Interaktionspfade, tatsächliche simulierte Öffnung und einmalige Vergabe von Sammelpunkten. Zusätzlich werden die markierten Kapsel-Level und deren getrennte Protokollierung geprüft. Navigation mit abgeschalteten neuen Strategien und der bisherige problematische Treppenspawn bleiben Referenzfälle.

Abschluss: **121 Offline-Tests bestanden** (`python -B -m unittest discover -s tests -q`). Die unveränderten Hashwerte der Referenzen v1.7/v1.7.3 sowie die Übereinstimmung der gesicherten v1.7.6-Startdatei wurden geprüft. Quellkopien und Sicherungen haben private Hashmanifeste. Das ist keine Emulatorabnahme der neuen Steuerung.

Im Emulator zunächst Heilung allein mit `AUTO_LOOT = false` prüfen. Danach die Truhenstrategie einschalten und eine gewöhnliche nahe Truhe beobachten. Anschließend die Anzeige von Kapsel-Level/KP und schließlich eine Zaubertruhe kontrollieren. Der alte Stand lässt sich aus dem gesicherten zusammengehörigen Bundle laden. ROM, Savestates, Forschungskopien und Rohlogs bleiben lokal ausgeschlossen; es wurde nichts veröffentlicht.
