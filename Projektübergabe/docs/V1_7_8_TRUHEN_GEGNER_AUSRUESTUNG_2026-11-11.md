# v1.7.8: gründlich sammeln, deutsche Kampfnamen und „Optimal“

**Nachtrag:** Aktuelle Startdatei ist `lufia_ahnenhoehlen_bot_v1_7_9.lua`.
Der erste praktische v1.7.8-Versuch brach wegen eines veralteten globalen Menüindex ab.
[v1.7.9 korrigiert die Auswahlprüfung und benennt den Bot um](V1_7_9_AUSRUESTUNGSFIX_2026-11-11.md).
Die folgenden Strategie- und Konfigurationsangaben gelten weiterhin.

Stand: **11.11.2026**. Neue Testfassung: `Lua Skripte/lufia_treppen_sprinter_v1_7_8_monitor.lua`.
Die Änderungen sind offline geprüft; ein neuer vollständiger BizHawk-Lauf steht aus.
Die gemessenen Laufzahlen vom 10.11. gehören weiterhin zu v1.7.7.

## Start und Konfiguration

Nur die neue Startdatei in BizHawk laden. Ihre sieben Hilfsmodule müssen im selben Ordner liegen:
`lufia_healing.lua`, `lufia_loot.lua`, `lufia_loot_values.lua`, `lufia_monitor_core.lua`,
`lufia_live_monitor.lua`, `lufia_stair_retry.lua` und neu `lufia_equipment.lua`.

Standardwerte der Startdatei:

- `TARGET_FLOOR = 40`: vierzigste **beobachtete** Etage ab Skriptstart.
- `LOOT_TARGET_FLOOR = true`: auch diese Etage nach der Truhenregel einsammeln;
  erst stoppen, wenn kein erlaubtes Ziel mehr bleibt. Kein weiterer Abstieg.
- `MAX_ACTIONS = 20000`: mehr Bewegungsbudget für das Sammeln.
- `AUTO_HEAL`, `AUTO_LOOT`, `AUTO_EQUIP = true`.
- `EQUIP_INTERVAL_FLOORS = 3`: beim Start und spätestens nach drei weiteren Etagen prüfen;
  bestätigte neue Ausrüstungsfunde lösen eine zusätzliche Prüfung aus.

Für einen kurzen ersten Test `TARGET_FLOOR = 3` oder `10` setzen. Mit
`AUTO_EQUIP = false` lässt sich die neue Truhenstrategie separat prüfen.
`LOOT_TARGET_FLOOR = false` stellt die bisherige Bedeutung „ankommen und stoppen“ wieder her.
Wenn das Aktionslimit vorher greift, wird dies als Sicherheitsstopp und nicht als Erfolg gemeldet.

Die Sammelphase richtet sich nach der Dungeon-Etage, zunächst aus dem Header-Rohwert minus eins
(US-Quelleninterpretation). `START_DUNGEON_FLOOR` erlaubt eine explizit bekannte Startetage;
dann wird mit den beobachteten Wechseln weitergezählt. Die Ziel-Etage bleibt separat relativ.

## Truhenauswahl

Auf Wunsch des Nutzers entfällt eine neue Ablehnungsprotokollierung je Truhe. Stattdessen gilt
bis einschließlich Dungeon-Etage 40: brauchbare Truhen sammeln, sofern der begrenzte Umweg und
die Gegnerbelastung passen. Die bisherigen Fundgewichte bleiben als Prioritäten erhalten.

Die editierbaren Startgrenzen stehen in `lufia_loot_values.lua`:

- zusätzlicher Weg gegenüber dem direkten Treppenweg maximal **120 Modellschritte**;
- maximal **zwei verschiedene direkt zu passierende Gegner** auf Hin- und Weiterweg;
- höchstens vier verschiedene Gegner in unmittelbarer Nachbarschaft und 16 Nahfelder;
- allgemein mindestens 50 % Party-KP und 30 % je Mitglied, kein ausgefallenes Mitglied;
- bei direktem Gegnerkontakt mindestens 70 % Party-KP und 50 % je Mitglied;
- bestätigte Heilung hat weiterhin Vorrang.

Ein Sammelbonus von 120 verhindert, dass gewöhnliche, noch nicht eingeordnete Ausrüstung
allein wegen ihres niedrigen Grundwerts ausscheidet. Bratpfanne (Grundwert 2) bleibt unter
der Mindestgrenze 5; ein bereits bekannter gewöhnlicher Zauber wird ausgelassen. Blau bleibt
bevorzugt. Das ist noch keine vollständige Erkennung wertloser Ausrüstung: unbekannte Items
werden zunächst als möglicherweise brauchbar behandelt.

Die Wegeplanung benutzt optional Dijkstra mit Kosten für Gegnerfelder und Nachbarfelder.
Sie kann einen etwas längeren, ruhigeren Weg wählen. Der gemessene Umweg wird weiterhin gegen
den kürzesten Modellweg zur Treppe gerechnet. Ein mehrfach auf derselben Route vorkommender
Gegner zählt für die Kontaktgrenze einmal. Nach jedem Schritt wird neu geplant; ein verfolgtes
Ziel bleibt möglichst bestehen. Nach 300 Zielbewegungen wird eine unerreichbar gebliebene
Truhe aufgegeben und unmittelbar eine andere geprüft. Unbekannte Durchgänge werden nicht
zusätzlich freigegeben; die bestehende Bewegungs- und Truhenverifikation bleibt aktiv.

Nach Etage 40 gelten wieder strengere Umweg-/Risikokosten ohne Sammelbonus. Optional lassen
sich `required_items` und `required_spells` mit den tatsächlich gewünschten IDs füllen:
Sind alle Einträge in Inventar, Ausrüstung beziehungsweise Zauberliste vorhanden, gilt diese
schnellere Strategie schon früher. Die Listen sind zunächst leer; daraus wird ausdrücklich
kein „alle wichtigen Items vorhanden“ abgeleitet. Eine abgestimmte Ausrüstungs-/Boss-Checkliste
und gezieltes EXP-Sammeln sind noch zukünftige Arbeit.

## Deutsche Gegnernamen: neuer RAM-Befund

Die Gegnerdatensätze enthalten den **lokalisierten Namen direkt in den ersten 13 Bytes**.
Das wurde an den bestehenden privaten deutschen WRAM-Aufnahmen geprüft:

| Aufnahme | Name im Datensatz | Art-ID bei Zeiger + `0x50` | Gegenprüfung |
|---|---|---:|---|
| markierter Kampf, 09.11., Aufnahme 200250, Markierung 12179 | Kobold | 18 | identisch mit Slot-ID bei `0x1345` |
| markierter Kampf, 09.11., Aufnahme 205049, Markierung 2857 | Motte | 76 | identisch für vier aktive Gegner |

Damit sind diese beiden Namen und ID-Zuordnungen in den vorhandenen deutschen RAM-Daten
belegt. Die [Datensatzroutine des US-Decomp](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/party/level_up.c)
kopiert den Namen und speichert die Art-ID; die
[Kampfvorbereitung](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/battle/battle_setup_internal.c)
verwendet dafür die sechs Slot-IDs ab `0x1345`.

Der Monitor zeigt Name, Art-ID, KP/Max-KP, Level und Kampfunfähigkeit. Außerhalb des Kampfes
bleibt die letzte erfasste Gruppe ausdrücklich als letzter Kampf sichtbar. Veraltete
Kampfzeiger werden im Feld nicht neu dekodiert. Abweichende IDs werden als Kandidat markiert.
Noch nicht zugeordnete Zeichensatzbytes bleiben als Hexdaten sichtbar; deutsche Sonderzeichen
werden nicht geraten. Der Trace ergänzt die Spalte `enemy_names`.

**Grenze:** Noch keine Art-/Namenszuordnung der sichtbaren Feldgegner vor einer Begegnung.
Lavaklotz ist in diesen Aufnahmen nicht identifiziert; seine Core-Zuordnung bleibt offen.
Die bisherigen Truhen-Itemnamen stammen überwiegend aus einem ID-Katalog, nicht aus einer
allgemeinen deutschen ROM-Textdekodierung.

## „Optimal“

Das neue Modul steuert den vom Nutzer beobachteten Pfad über „Rüstung“ und prüft dabei den
aktiven Menükontext, die Cursorposition und den tatsächlichen Charakterzeiger. Ein gemerkter
Hauptmenücursor wird gezielt zu „Rüstung“ bewegt. Nur Befehlsindex 1 („Optimal“) wird bestätigt;
R wechselt anschließend jeweils zum nachweislich nächsten Party-Mitglied.

Nach jeder Bestätigung werden alle sechs Slots verglichen. Die Summe aus Inventar und
angelegter Ausrüstung muss für jede Item-ID erhalten bleiben; andere Charaktere dürfen nicht
unbeabsichtigt ausgerüstet werden. Level, EXP, Status sowie KP/MP werden geprüft; ein durch
veränderte Maximalwerte nötiges Begrenzen der aktuellen KP/MP ist erlaubt. Unveränderte Slots
sind zulässig und werden als Prüfung ohne Verbesserung gemeldet. Daraus folgt allein noch
kein Nachweis, dass ein bereits optimales Set erneut verändert werden müsste.

Tastendrücke, neutrale Wartezeiten und Gesamtlaufzeit sind begrenzt. Manuelle Übernahme oder
Kampf unterbrechen die Routine. Ein unerwartetes Menü oder eine fehlerhafte Itembilanz führt
zum kontrollierten Stopp mit Diagnose. Nach Erfolg muss erst die Feldkarte wieder stabil sein.

Der Menüablauf ist aus Nutzerbeobachtung und
[US-Menüquelle](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/menu/menu_party_actions.c)
abgeleitet und simuliert geprüft. **Die vollständige neue Automatik ist noch im deutschen
Emulator zu erproben.** „Optimal“ folgt der Spielheuristik; eine eigene IP-/Element-/Bosswahl
ist damit nicht implementiert.

## Prüfung und Referenz

Die Offline-Prüfungen decken unter anderem mehrere brauchbare Truhen plus Schrott auf der
Ziel-Etage, Gegnerumgehung, Kontakt-/KP-Grenzen, erschöpfte Ziele, veraltete Routen,
deutsche Kampfsnapshots und vier nacheinander ausgerüstete Charaktere ab. Fehlerfälle:
falscher Charakterzeiger, falsche Figur, verlorenes Item, festhängender Cursor und Übernahme.
Sie ersetzen keinen echten Erfolgs-/Überlebensvergleich mehrerer Runs.

Ergebnis: **144 Tests bestanden**, ausgeführt mit `python -B -m unittest discover -s tests -q`.

Ein vollständiges, gehashtes v1.7.7-Bundle mit den damaligen sechs Hilfsmodulen liegt privat
unter `Projektübergabe/local_audit/reference_v1_7_7_20261111/`. Eine identische, direkt ladbare
Kopie liegt unter **`Referenz_v1_7_7/`** neben `Lua Skripte`; dort stimmen auch die ursprünglichen
relativen Recorder-/Katalogpfade. Für einen exakten Rückvergleich die dortige v1.7.7-Startdatei
laden, da die Hilfsmodule im Arbeitsordner jetzt weiterentwickelt sind. Die alte Startdatei
allein friert ihre Module nicht ein.
v1.7 und v1.7.3 bleiben unverändert. Es wurde nichts veröffentlicht.

Nächste praktische Abnahme: gewöhnliche Itemtruhe und Zaubertruhe, Optimal-Folge für alle
vier Figuren, deutsche Namen bei mehreren Kämpfen und anschließend ein kurzer vollständiger
Run. Danach dieselben Ausgangszustände mit v1.7.7 vergleichen: Truhen, Fortschritt, KP und
Heilverbrauch. Anschließend folgen Reset/IPC/Gymnasium für strategisches RL.
