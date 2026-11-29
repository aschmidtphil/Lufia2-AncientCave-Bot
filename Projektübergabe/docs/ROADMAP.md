# Entwicklungsroadmap – Stand 08.11.2026

> **Historischer Planungsstand.** Heilung, einfache Truhenautomatik und Etage-10-Ankunft wurden seitdem in v1.7.7 praktisch beobachtet. Die aktuelle priorisierte Planung einschließlich hierarchischem RL steht in [RL_ARCHITEKTUR.md](RL_ARCHITEKTUR.md); der [Projektstand](PROJEKTSTAND.md) nennt die neuen Laufbefunde. Die damaligen Versions-/Abnahmeschritte unten bleiben zur Nachverfolgung erhalten.

## Leitentscheidung

Zuerst den vorhandenen Bot messbar und sicher bis Etage 10 bringen. Danach Ressourcen- und Kampfentscheidungen verbessern. Reinforcement Learning wird auf einer stabilen Spielanbindung und einer aussagekräftigen regelbasierten Vergleichsstrategie aufgebaut. Die aktuelle Navigation bleibt bis zu einem nachgewiesenen Vorteil die Referenz.

Grundlage ist die [Bestandsaufnahme](BESTANDSAUFNAHME_2026-11-08.md). Die folgenden Schritte sind ein konkreter Plan, keine bereits implementierten Funktionen. Versionsnamen sind Vorschläge. Größere Bot-Änderungen beginnen erst nach Besprechung dieses Plans.

## 0. Ausgangspunkt sichern und Versuche vergleichbar machen

**Arbeitspaket:** Eine neue Korrekturfassung von v1.7.3 ableiten; v1.7 und v1.7.3 samt Hashes unverändert aufheben. Die beiden P0-Themen zuerst behandeln: `attack_repeat` initialisieren und den Datenpfad zuverlässig konfigurieren. Danach zentralen Fehlerabschluss, Abschlussereignisse und ein globales Framebudget ergänzen. Noch keine Navigationsheuristik ersetzen.

**Versuchsmanifest:** Bot-Hash/Version, komplette Konfiguration, Emulatorversion und Core, ROM-Hash ohne ROM-Datei, Startzustands-Hash/-Kennung, tatsächliche Startetage soweit bekannt, Team, Zeitstempel, Schema-Version und Abschlussgrund speichern. `run_id` bezeichnet einen Spielversuch; `session_id` eine Skriptaufnahme. Fortsetzungen bekommen dieselbe `run_id`, aber neue `session_id`. Nachträgliche Zusammenhänge alter Aufnahmen nur markieren, wenn belegt.

**Private Testfälle:** Vor blauem Schatz, vor/nach einem Kampf, Kampf auf erster beobachteter Etage, Start auf Treppe, Gras, Tür A/B in beiden Richtungen, blockierende Gegnerengstelle, lange Animation und besiegte Party. Vorhandene Zustände lokalisieren; fehlende Szenarien gezielt aufnehmen. Savestates versionieren bzw. hashen, nicht durch automatische Tests überschreiben. Bekannte RAM-Strukturen nicht erneut entschlüsseln.

**Abnahme:** Erstetagenkampf ohne nil-Fehler; jeder automatisierte Versuch hat ein Manifest und einen klaren Abschlussgrund. Fehler-/Timeoutpfade geben den Controller frei und schließen die Aufzeichnung. Keine unbemerkten Runs ohne Telemetrie. Mehrere Durchläufe desselben Savestates zählen als Regressionstest, nicht als unabhängige Erfolgsquote.

## 1. Spielphasen und lesende Beobachtung absichern

**Arbeitspaket:** Zentrale Zustände für `loading`, `field`, `menu`, `battle`, `results`, `dead_or_exit`, `unknown`, `stopped`. `unknown` ist ein zulässiger Zustand, der eine begrenzte erneute Beobachtung bzw. einen protokollierten Stopp auslöst. Kein Menü öffnen, solange nur `battle_marker != 0xFF` bekannt ist.

KP und Inventar gemäß den bestätigten Adressen integrieren, zunächst nur im Overlay/Recorder. Werte mit Gültigkeit und Herkunft versehen: beispielsweise KP nur für das bestätigte Team und passende Spielphasen. `0 <= hp <= max_hp`, `max_hp > 0`, gültige Inventarwörter und erkennbare Teamzuordnung prüfen. Alte Kartenpuffer im Menü nicht als Feldkarte interpretieren.

Fehlende Menü-/Ergebnismerkmale gezielt messen: Ausgangsfeld → X → Tasche → NUTZ → Itemliste → Charakterauswahl → Anwendung → zurück. Kandidaten aus dem vorhandenen USA-Katalog beobachten, aber erst nach deutschen Vorher-/Nachher-Tests aktiv verwenden. Party-Speicherzuordnung und sichtbare 2×2-Anordnung getrennt behandeln. Ein allgemeiner Teamadapter kann später folgen.

Etagenwechsel zentralisieren: stabile neue Beobachtung abwarten, aktuelle Position/Ziele neu lesen, Zähler einmal erhöhen, Zieleingang sofort prüfen. Beobachtete Wechselzahl und absolute Etage separat führen. Kandidat `7F:E696` ist gezielt zu validieren. Start auf Treppe durch einen begrenzten, verifizierten Ab-/Rückschritt behandeln.

**Abnahme:** Von jedem unterstützten Menü-/Kampfzustand existieren kontrollierte Beobachtungsbelege. Nach Kampf und Menü wird erst bei bestätigtem Feldzustand weitergelaufen. Keine Pfadplanung auf Menü- oder Ladepuffern; keine doppelt gezählten Wechsel und keine zusätzliche Bewegung nach bestätigtem Ziel.

## 2. v1.7.4: Eine verifizierte Heilaktion, danach konservative Automatik

**Erste Implementierung:** Genau eine Kraftwasser-Anwendung an einem bekannten verwundeten Charakter. Den tatsächlichen Inventarplatz von ID `0x002` suchen; nicht dauerhaft Eintrag 1 annehmen. Menüauswahl und sichtbare Itemposition gezielt validieren. Keine direkt geschriebenen KP-/Inventarwerte; jede Spielaktion erfolgt über den Controller.

Jede Teilaktion erhält Vorbedingung, Tastendruck mit Freigabe, erwartete Zustandsänderung und Frist. Vor Verbrauch KP und Vorrat speichern; nachher KP-Anstieg des vorgesehenen Ziels und genau eine Vorratsabnahme prüfen. Bei ausbleibender oder widersprüchlicher Bestätigung nicht blind erneut verbrauchen. Voll geheilte, tote oder unklar zugeordnete Charaktere zunächst überspringen bzw. kontrolliert stoppen.

**Erweiterung:** Alle vier bestätigten Charaktere mit passender Cursorbewegung behandeln. Pro Menübesuch und Lauf feste Verbrauchsgrenzen. Als anfängliche, noch zu evaluierende Regel: bei weniger als ungefähr halben KP prüfen, ob genug KP fehlen, damit eine Anwendung nützt; niedrige absolute KP oder erwartete Todesgefahr gesondert behandeln. Keinen ungemessenen festen Heilbetrag voraussetzen. Mit 33→62 ist nur die beobachtete gekappte Heilung belegt.

**Abnahme:** Reproduzierbare Heilungen jedes unterstützten Ziels; genau ein Verbrauch je bestätigter Anwendung; keine Anwendung bei vollen KP oder leerem Vorrat. Verschobener Itemslot, knappes Inventar, unerwarteter Cursor und Zustandsabweichungen sind getestet. Navigation, Tür-/Grassteuerung und lange Kämpfe bestehen dieselben Referenzszenarien wie zuvor.

## 3. Etage-10-Zuverlässigkeit erstmals messen

**Arbeitspaket:** Erst mit Kampfabschluss und Heilung eine festgelegte Konfiguration über vollständige Spielversuche testen. Ziel ist die tatsächliche Etage 10; solange diese nicht gemessen wird, bekannte Startetage plus verifizierte Wechsel verwenden und so beschriften. Nicht einfach jede Aufnahme auf Etage 1 umetikettieren.

Ein kleiner fester Savestate-Satz dient der Fehlersuche. Für die Quote neue, getrennt erzeugte Runs nutzen und die Generierungs-/Resetmethode dokumentieren. Immer denselben Startzustand mit demselben RNG zu laden erzeugt keine Vielfalt. Ein Teil der Startzustände bleibt für spätere Evaluation unbenutzt.

**Kennzahlen:** Erreicht/gestorben/technisch gestoppt/manuell beendet; erreichte Etage; Schritte und Emulatorframes; Kämpfe samt unbekannten Ergebnissen; Heilverbrauch; Rest-KP/Vorrat; Schleifen/Blockaden; später Loot und Ausrüstung. Technische Fehler nicht aus der Erfolgsquote entfernen. Manuelle Unterbrechungen gesondert ausweisen und nicht als Erfolg zählen.

**Abnahmevorschlag:** Zunächst 30 voneinander getrennte vollständige Evaluationsruns. Vorläufige Zielmarke mindestens 27/30 bis Etage 10 ohne Eingriff; zusätzlich Konfidenzintervall und alle Fehlerursachen berichten. Das ist ein erster Projektmeilenstein, kein Beweis für eine wahre Erfolgswahrscheinlichkeit von mindestens 90 %. Anschließend mit einem größeren getrennten Testsatz nachmessen. Abnahmeschwelle vor dem Versuch festlegen und bei Änderungen einen neuen Durchlauf beginnen.

## 4. v1.7.5: Kontrolliert Truhen öffnen

**Arbeitspaket:** Zunächst Truhentabelle nur beobachten: `count`, `open_mask`, Koordinaten, Rohreward, Blau-/Zauberflags und typisierte ID getrennt lesen. Höchstens acht Tabelleneinträge im bekannten Layout; unplausible Werte führen nicht zur Navigation.

Vorhandenen Testzustand vor der blauen Truhe verwenden. Auf ein begehbares Nachbarfeld laufen, ausrichten, Interaktion und Dialog kontrolliert messen. Truhenkachel ist kein gewöhnliches Pfadziel. Erfolg durch neues Öffnungsbit plus erwarteten Inventarzuwachs prüfen; bei Zaubern später den gesonderten Zaubernachweis verwenden. Volles Inventar und abweichende Dialoge separat behandeln.

Erst anschließend einen kurzen sicheren Abstecher zulassen: Kosten zum Interaktionsfeld plus verbleibenden Weg zur Treppe bewerten, neue Gegnerbegegnungen und Ressourcen einbeziehen. Blau ist ein Bonus, keine Pflicht bei gefährdetem Überleben. Normale Truhen zunächst nur bei eindeutigem Nutzen und kleinem Umweg.

**Abnahme:** Jede Truhe höchstens einmal öffnen; ausbleibende Bestätigung führt zu begrenztem Abbruch statt A-Dauerfeuer. Kein Rückgang der zuvor gemessenen Überlebensquote im Vergleichstest. Wer zusätzlichen Loot bewertet, berichtet diesen getrennt vom Etage-10-Ziel.

## 5. Ausrüstung und Ressourcenentscheidungen

**Arbeitspaket:** Verifizierte Itemtypen, kompatible Charaktere, Ausrüstungsslots und aktuelle Ausrüstung lesend erfassen. Kontrollierter Tausch eines Gegenstands; anschließend Slotinhalt und Inventaränderung prüfen. Verfluchte/negative Effekte und unklare Spezialwerte bis zur Untersuchung konservativ ausschließen. Nicht allein eine höhere Item-ID als bessere Ausrüstung werten.

Danach Heilzauber, MP, Statusheilung und Wiederbelebung gezielt untersuchen. Gegenstandsnutzen relativ zum Team bewerten: Überlebensgewinn, erlaubter Ausrüstungsgewinn, Verbrauch, Umweg und Risiko. Kampf-/Fluchtentscheidung zunächst mit nachvollziehbaren Regeln: Engstellen, erwarteter Schaden, Restressourcen, XP-Nutzen und Fluchtrisiko.

**Abnahme:** Keine falschen Ziele/Slots, nachvollziehbare Entscheidungen im Log, Vergleichsversuche gegen die bisherige Strategie. Erst nach solider Etage-10-Basis mit tieferen Etagen beginnen. 99 Etagen einschließlich möglicher Sonder-/Endbedingungen sind ein eigener Umfang und noch nicht durch das aktuelle Kartenmodell abgedeckt.

## 6. Architektur schrittweise aufteilen

Die Modularisierung begleitet die neuen Fähigkeiten in kleinen Schritten; kein gleichzeitiger Komplettumbau. In Lua entsprechen Tabellen grob Python-Dictionaries bzw. einfachen Datenobjekten. Ein Modul kann eine Tabelle mit Funktionen zurückgeben. Der Emulatorzugriff bleibt hinter wenigen Adapterfunktionen; die Strategie arbeitet mit bereits gelesenen Werten.

| Komponente | Verantwortung | Python-Entsprechung |
|---|---|---|
| `config` | Pfade, Grenzwerte, unterstütztes ROM-/Teamprofil | Konfigurationsobjekt |
| `bizhawk_adapter` | WRAM lesen, Eingaben setzen, Frame fortschalten | Treiber/Adapter |
| `observation` | Ein zusammenhängender Zustand mit Phase, KP, Inventar, Karte und Gültigkeit | Datenklasse/Dictionary |
| `world_model` | Begehbarkeit, gerichtete Kanten, Türbelege, temporäre Blockaden | Graphmodell |
| `planner` | Route aus einem Zustandsabbild berechnen | Reine Planungsfunktion |
| `actions` | Bewegung, Heilung, Öffnen, Kampf mit Vor-/Nachbedingungen | Zustandsmaschine |
| `policy` | Nächstes Ziel und Ressourcenentscheidung wählen | Strategieobjekt |
| `recorder` | Manifest, Beobachtungen, Entscheidungen, Ergebnisse | Protokollierung |

Nur ein Scheduler besitzt `emu.frameadvance()` und `joypad.set()`. Messungen sollen später über denselben Loop oder passive Hooks laufen. Strategiemodule verändern weder RAM noch eigenständig den Emulatorzeitpunkt. Modulpfade werden ausdrücklich relativ zum konfigurierten Projekt-/Skriptort aufgelöst; nicht auf BizHawks zufälliges Arbeitsverzeichnis vertrauen.

Reine Decoder gegen vorhandene private Dumps prüfen; für veröffentlichte Tests synthetische kleine Daten verwenden. Danach Planer mit festen Karten testen. Für echte Kosten später Dijkstra/A* gegen den unveränderten BFS-Referenzplaner vergleichen. So bleibt erkennbar, ob Fehler aus Beobachtung, Karte, Entscheidung oder Tastensequenz stammen.

## 7. Reinforcement Learning: auf Strategieebene beginnen

**Geeignete erste Lernaufgabe:** Auf einer vollständig kontrollierten Etage zwischen Treppe, kurzem Loot-Abstecher, Heilung und ausgewähltem Kampf entscheiden. Voraussetzung sind verlässliche Aktionen und nachweisbare Ressourcen-/Kampfergebnisse. Wegfindung, Kollisionsregeln, Menücursor und Eingabetiming zunächst klassisch bzw. deterministisch lösen. Diese Funktionen müssten durch RL sonst teuer neu erlernt werden und würden Fehlerursachen vermischen.

Auch regelbasierte Optimierung, Parametersuche oder ein gelerntes Schadens-/Risikomodell sind mögliche Zwischenstufen. RL ist besonders dann sinnvoll, wenn Entscheidungen langfristige, kontextabhängige Folgen haben und die belastbare Regelstrategie an Grenzen stößt. Ein bestimmter Algorithmus ist noch nicht festzulegen.

### Trainingsumgebung und Schnittstelle

Python soll später Lernen und Evaluation übernehmen, Lua bleibt zunächst die lokale Spielanbindung. Zuerst die in BizHawk tatsächlich nutzbaren Transportwege und deren Durchsatz prüfen; keine bereits vorhandene Socket-/Gym-Anbindung voraussetzen. Ein einfaches Datei-Handshake kann ein erster Prototyp sein, muss aber gemessen werden. Pro Befehl eindeutige Episoden-/Aktions-ID, begrenztes Warten und genau eine Antwort; alte Antworten nach Reset verwerfen.

Die API sollte sich an [Gymnasium `Env`](https://gymnasium.farama.org/api/env/) orientieren: `reset()` liefert Anfangsbeobachtung und Metadaten, `step(action)` die Folgebeobachtung, Reward, `terminated`, `truncated` und Zusatzdaten. Ein Python-Seed allein setzt den SNES-Zufallszustand nicht. Reset muss Emulatorzustand **und** Lua-/Recorderzustand synchronisieren und vor der ersten Aktion eine gültige Beobachtung liefern.

Zielerreichung oder tatsächlicher Tod sind Episodenenden; ein Zeitbudget ist eine Kürzung. Technische Synchronisationsfehler zusätzlich als ungültige Versuche kennzeichnen, nicht als regulären Spieltod belohnen oder aus der Evaluation verschwinden lassen. Die Trainingsbehandlung solcher Übergänge ausdrücklich festlegen.

**Drei mögliche Umgebungsstufen:** Kleine synthetische Etagen testen die Schnittstelle und Rewardlogik; private Savestate-Szenarien testen echte Aktionen; vollständige neue Emulatorruns prüfen Übertragbarkeit. Ein vereinfachter Simulator ist erst nach Abgleich mit echten Übergängen für strategisches Training geeignet. Kein ungeprüftes Kampfmodell als Wahrheit verwenden.

### Zustände und Aktionen

Beobachtung: Etage/Restziel, Team-KP und bestätigte weitere Ressourcen, Inventarmengen und Ausrüstungsnutzen, Kosten/Risiken zu erreichbaren Zielen, relevante Gegner-/Truhenmerkmale, letzte Aktion und bestätigter Ausgang. Unbekannte Größen maskieren; rohe RAM-Bytes nicht ungeprüft als semantische Features behandeln.

Makroaktionen: `go_to_stairs`, `go_to_interaction_tile(chest_id)`, `heal(member_id)`, später `resolve_encounter(strategy)` und verifiziertes Ausrüsten. Nur tatsächlich ausführbare Aktionen freigeben. Innerhalb einer Makroaktion überwacht die klassische Steuerung weiterhin Gegner, Phasen und Abbruchbedingungen.

**Informationsumfang explizit wählen:** Der aktuelle Bot kennt aus RAM die gesamte Karte, die Treppe und sogar ungeöffnete Truheninhalte. Das ist eine privilegierte Beobachtung. Training und Baseline müssen denselben Zugang haben. Eine spätere Variante mit nur entdeckten Informationen ist eine andere Aufgabe; dort wären Gedächtnis und Erkundung relevant. Nicht zwischen diesen Varianten unbemerkt wechseln.

Makroaktionen dauern unterschiedlich lang. `delta_frames` protokollieren und Zeitkosten sowie Diskontierung konsistent definieren. Für den ersten Prototyp kann ein Entscheidungsschritt eine abgeschlossene Makroaktion sein; das optimiert Entscheidungen pro Makroschritt. Falls zeitbezogene Diskontierung benötigt wird, muss die Lernimplementierung die Dauer ausdrücklich berücksichtigen, statt sie nur in `info` abzulegen.

### Reward und Evaluation

Primärer Reward für das gewählte Ziel: tatsächliche Etage 10 erreicht; deutliche Strafe für tatsächlichen Tod. Kleine Zeit-/Ressourcenkosten und Belohnung für erstmals erreichten Etagenfortschritt können den Anfang erleichtern. Loot nur ergänzend und begrenzt bewerten, damit der Bot nicht wegen Gegenständen das Überlebensziel aufgibt. Keine wiederholbare Belohnung für Hin-und-her-Laufen, bloßes Öffnen des Heilmenüs oder das Wiederherstellen von zuvor absichtlich verlorenem HP.

Vor dem Training gezielt Schleifen auf Reward-Ausnutzung prüfen. Ressourcen nicht doppelt durch Itemverbrauch und HP-Zuwachs bewerten, ohne den Effekt zu verstehen. Reward ist Trainingssignal; die primäre Evaluation bleibt Überleben/Zielerreichung mit Ressourcenverbrauch und realer Laufzeit.

Getrennte Trainings-/Validierungs-/Testsätze mit disjunkten Startzuständen bzw. Generierungszuständen, mehrere Lerninitialisierungen und dieselben Tests für Regelbot und Lernstrategie. Die offiziellen [SB3-Hinweise](https://stable-baselines3.readthedocs.io/en/master/guide/rl_tips.html) betonen getrennte Evaluation und wiederholte Versuche; RL benötigt häufig viele Interaktionen. Emulatorframes pro Sekunde, erfolgreiche Makroaktionen pro Sekunde, Resetdauer und Fehlerquote deshalb vor großem Training messen.

**Abnahme vor Langläufen:** Zuverlässiges Reset/Step, keine Zustandslecks zwischen Episoden, gemessene Zustandsvielfalt, kontrollierte Makroaktionen, reproduzierbare Metriken und ein Vergleich gegen den Regelbot. Erst dann Algorithmus/Modellgröße und Trainingsbudget anhand der tatsächlichen Geschwindigkeit wählen. Die aktuellen CSVs liefern keine vollständigen `(state, action, reward, next_state)`-Übergänge und reichen für belastbares Offline-RL noch nicht aus.

## 8. GitHub und interaktive Webseite

Veröffentlichung separat vorbereiten: eigene Quellen bereinigen, Konfiguration als Beispiel statt privater Pfade, Notebook-Ausgaben prüfen, synthetische Beispieldaten und Abhängigkeiten dokumentieren, Fremddaten mit Herkunft/Lizenz erfassen und eigene Lizenz bewusst wählen. Die vorläufige Git-Freigabeliste erst danach gezielt erweitern. Keine ROMs, Savestates, ungeprüften WRAM-Dumps, Archive oder privaten Verzeichnisse übernehmen. Kein öffentliches Repository direkt aus dem gesamten Laborordner hochladen.

Für die Webseite zunächst einen statischen Run-Replayexport entwickeln: versioniertes JSON mit eigener abstrakter Karte, Ereignissen, Entscheidungen, Öffnungsstatus, KP-/Ressourcenverlauf und Metadaten ohne lokale Pfade. Zeitleiste, Etagenwahl, Abspielsteuerung und Vergleich zweier Strategien bauen auf derselben Telemetrie auf. Das ist ein eigener späterer Arbeitsschritt; eine Website wurde bei dieser Bestandsaufnahme nicht erstellt.

Live-Telemetrie und ein möglicher Browseremulator folgen erst bei Bedarf. Der erste Viewer benötigt keine ausgelieferte ROM und kein SNES-Bildmaterial. Der Export muss eine ausdrückliche Datenfreigabe vorsehen; das vollständige private Recorderformat wird nicht pauschal veröffentlicht.

## Nächster konkreter Entwicklungsschritt

Eine kleine neue v1.7.3-Korrekturfassung mit initialisiertem Angriffszähler, geprüfter Pfadkonfiguration und verlässlichem Abschluss erstellen. Danach KP und Kraftwasservorrat zunächst ausschließlich beobachten. Parallel nur die noch fehlenden Menü-/Ergebniszustände gezielt messen. Sobald diese Zustände belegt sind, genau eine verifizierte Heilaktion implementieren und an den vorhandenen privaten Referenzzuständen abnehmen.
