# Architektur für einen lernenden Ahnenhöhlen-Bot

**Neuester Nachtrag:** Ein neuer Feldzaubercontroller versucht Heilung und
Wiederbelebung mit Strong/Stronger/Champion/Rally/Valor vor den Items. Strong,
Stronger, Rally und Valor bleiben dauerhafte Truhenprioritäten. Menüprotokoll und
MP-Kosten stammen aus US-Quellen und werden vor/nach jeder Anwendung beobachtend
geprüft; die deutsche Emulatorabnahme fehlt. Erste Kampfwartezeiten enden mit dem
Kampfmarker früher. **189 Offline-Tests** bestehen. Die folgenden Aussagen über noch fehlende Zaubersteuerung
beschreiben die Fassung vor diesem Nachtrag; Kampfzauber sind weiterhin offen.
[Heilzauber, Quellen und Tempo](HEILZAUBER_TEMPO_2026-11-11.md).

**Neues Arbeitsziel:** Zunächst Dungeon-Etage 99 erreichen. Der neue abgeschlossene
Lauf endet auf der 16. beobachteten Etage mit zwei ausgefallenen und zwei fast
kampfunfähigen Figuren. Versorgung und Wiederbelebung sind daher vor der weiteren
Kampf-/Core-Strategie zu vervollständigen. Neue Itempfade, Zustandswerte und eine
unbestätigte Feldgegner-Vorschau sind offline geprüft; **166 Tests bestehen**.
Lavaklotz ist inzwischen mit deutscher Art-ID 167 im Trace gemessen. Aktive Jagd,
Zaubercontroller, differenzierte Kämpfe und RL bleiben weitere Schritte.
[Aktueller Strategie- und Itemstand](STRATEGIE_99_ITEMWERTE_2026-11-11.md).

**Stand: 11.11.2026.** Technische Bestandsaufnahme, Forschungsergebnisse und Umsetzungsplan. Der belegte abgeschlossene Lauf stammt aus v1.7.7; neu ist ein ausgewerteter Teilabschnitt mit v1.7.9. Aktuelle Testfassung ist Ahnenhöhlen-Bot v1.7.9 mit Menüfixes und begrenztem Schleifenschutz. Eine RL-Trainingsumgebung existiert weiterhin nicht.

**Neuer Laufabschnitt:** v1.7.9 öffnet auf den ersten drei beobachteten Etagen zehn von
zehn sichtbaren Truhen empfangsbestätigt und beendet vier Optimal-Durchgänge. Danach
tritt eine vom Nutzer manuell beendete Pendelschleife zur gleichen Truhe auf. Ein neuer
begrenzter Schleifenschutz ist offline geprüft; 157 Tests bestehen. Die Wiedergabe mit
aufgezeichneten Gegnerpositionen erreicht die Zieltruhe. Eine neue praktische Abnahme
dieses Fixes steht aus. [Navigation und Praxisbefund](NAVIGATION_SCHLEIFENSCHUTZ_2026-11-11.md).

**Praxisnachtrag:** v1.7.8 brach bei der ersten Ausrüstungsprüfung ab, weil der globale
Menüindex noch 6 zeigte, obwohl der Charaktercursor bereits auf Maxim stand. Zwei deutsche
Snapshots belegen dies. v1.7.9 prüft die aktive Cursorposition und anschließend den echten
Charakterzeiger. Ein zweiter Versuch zeigt danach das deutsche Befehlsmenü als 1 × 5;
dieses gemessene Raster wird nun ebenfalls unterstützt. 150 Offline-Tests bestehen.
Vollständige Emulatorabnahme steht weiter aus.
[Ahnenhöhlen-Bot v1.7.9: Fix und Start](V1_7_9_AUSRUESTUNGSFIX_2026-11-11.md).

**Aktualisierung:** Auf Wunsch des Nutzers zuerst gründlich looten (erste 30–40 Etagen),
deutsche Gegnernamen anzeigen und „Optimal“ regelmäßig ausführen. Dafür ist keine neue
Protokollierung aller Ablehnungsgründe nötig. v1.7.8 enthält Sammelstrategie, gewichtete
Truhenwege, Loot auf der Ziel-Etage und den Ausrüstungscontroller; der erste praktische
Auswahlfehler ist im oben genannten v1.7.9-Fix korrigiert. Kobold/Motte und ihre Art-IDs sind in vorhandenen deutschen
Kampfsnapshots auslesbar. Die Feldzuordnung und Lavaklotz bleiben offen.
[Konfiguration, Evidenz und praktische Abnahme](V1_7_8_TRUHEN_GEGNER_AUSRUESTUNG_2026-11-11.md).
Die Architekturabschnitte bauen weiterhin auf der unten beschriebenen v1.7.7-Basis auf;
Aussagen über fehlende Optimal-Automatik oder harte Loot-Sperren dort gelten für diese Basis.

## 1. Ausgangslage und Evidenz

Der Einstieg der ausgewerteten Basis ist `Lua Skripte/lufia_treppen_sprinter_v1_7_7_monitor.lua` mit den sechs Nachbarmodulen `lufia_healing.lua`, `lufia_loot.lua`, `lufia_loot_values.lua`, `lufia_monitor_core.lua`, `lufia_live_monitor.lua` und `lufia_stair_retry.lua`. Die ältere v1.7 bleibt der erste autonom bestätigte Etage-10-Referenzlauf. v1.7.7 ist **praktisch getestet**: Der Nutzer berichtet zusätzlich einen Lauf bis Etage 14; dessen vollständige Zählwerte sind hier nicht belegt.

Die lokale, abgeschlossene Aufnahme `run_20261110_215505_events.csv` mit Monitortrace belegt einen v1.7.7-Lauf von der ersten beobachteten Höhlenetage bis zur **zehnten beobachteten Etage**: neun Wechsel, 366 protokollierte Bewegungen, 16 begonnene/beendete Kämpfe, 11 bestätigte Kraftwasser-Anwendungen in drei Heilphasen und neun `chest_opened`-Ereignisse mit Empfangsnachweis. In den Start-Snapshots der ersten neun beobachteten Etagen standen 42 geschlossene Truhen; neun wurden geöffnet (**21,4 % dieser sichtbaren Truhen**). Die Zahlen sind ein einzelner Lauf, keine Erfolgsquote oder generelle Loot-Quote. Die letzte, zehnte Etage hatte vier Truhen, darunter eine blaue bei `(40,27)`; dort gab es **null Bewegungen**, weil `TARGET_FLOOR=10` unmittelbar `success` auslöst. Die vom Nutzer beschriebene Entscheidung auf Etage 14 ist damit nicht erklärt. Reproduzierbarer privater Audit: `Projektübergabe/local_audit/research/hrl_20261110/analyze_current.py` und `current_run_audit.json` mit Eingabe- und Codehashes.

| Teil | Heute tatsächlich vorhanden | Fehlende Voraussetzung für lernende Entscheidungen |
|---|---|---|
| Steuerung | BizHawk-Lua liest WRAM, sendet Controller-Tasten und verifiziert viele Aktionen | ein gemeinsamer Episoden-Scheduler mit Reset und Befehlsantworten |
| Navigation | Karte, Türen, Gras, Gegnerpositionen, Treppe; Wegsuche mit Risikokosten | kalibrierte Routenkosten, nachvollziehbare Ablehnungsgründe |
| Kampf | vier menschliche Figuren mit festen A-Zyklen; Kapselmonster handelt selbst | Gegnerart, HP/Schaden, Sieg/Flucht/EXP eindeutig; gezielte Taktik |
| Heilung | Kraftwasser über beobachtetes Menü, HP und Vorrat werden geprüft | Heilzauber, andere Items, Wiederbelebung, MP-Ökonomie |
| Truhen | Inhalt, Blau-/Zauberflag, Position, Öffnungsbit, einfache Werte und Öffnen | höhere Abdeckung, Itemwirkung, individuelle Ausrüstungsnutzung |
| Ausrüstung | sechs auslesbare Slots je Charakter; der Nutzer hat den Menüweg zu „Optimal“ geprüft | robuster Controller und Vorher-/Nachher-Prüfung; IP-Abwägung |
| Anzeige/Recorder | Party/Kapsel/Truhen, Kampfergebnis, CSV/Trace | einheitliche Episoden- und Entscheidungsereignisse für Training |
| Python | Auswertungswerkzeuge, `training/rewards.py` mit einmaliger Fortschrittsbelohnung | Gymnasium-Umgebung, IPC, Reset, Replay, Trainer, Evaluation |

**Evidenzstufen:** „gemessen“ = deutscher Emulator mit Snapshot/Log oder Nutzerbeobachtung; „quellengestützt“ = US-ROM-Decomp bzw. dokumentierte API, noch nicht im deutschen ROM geprüft; „Hypothese“ = abgeleiteter Kandidat; „Vorschlag“ = Strategie/Schwelle. Diese Kennzeichnung gehört auch in künftige Datenbankeinträge.

## 2. Warum in v1.7.7 so wenige Truhen?

`lufia_loot.lua` sortiert erreichbare Truhen nach `Fundwert − 1,5·Umweg − 35·Gegnerfelder − 6·Gegner-Nahfelder`. Vor der Bewertung wirken harte Ausschlüsse: Party unter 55 % KP, ein totes oder unter 35 % gefallenes Mitglied, mehr als 60 zusätzliche Modellschritte, **ein einziges belegtes Gegnerfeld**, mehr als zwei Nahfelder, unbekannter `0x20`-Durchgang im optionalen Truhenweg, fehlende Route und technischer Kontext. Hohe Punkte für Rally oder Blau **überstimmen diese Ausschlüsse nicht**. Dazu stoppt die aktuelle Konfiguration sofort auf der Ziel-Etage. Der Treppenplaner verwendet teils einen breiteren Fallback als der Truhenplaner; dadurch können scheinbar erreichbare Truhen für die Loot-Routine unsichtbar sein.

Die praktische Verbesserung in v1.7.8 ist ein gelockertes, begrenztes Auswahlverfahren:
auf den ersten 40 Dungeon-Etagen brauchbare Truhen grundsätzlich mitnehmen, Blau bevorzugen
und bei großem Umweg oder mehreren Gegnern begrenzen. Die Gewichte und KP-/Kontaktgrenzen
sind in der neuen Dokumentation aufgeführt. Eine zusätzliche Protokollierung aller
Ablehnungsgründe ist auf Nutzerwunsch entfallen. Auswahl und Umweg werden vom aktuellen
Standort neu berechnet. Der tatsächliche Nutzen wird anhand mehrerer gleicher Startzustände
und getrennter Runs mit v1.7.7 verglichen. Die 42 Truhen aus einem Lauf sind eine Diagnosebasis,
kein Ziel von 100 % bei jedem Risiko.

Die Ziel-Etage läuft in v1.7.8 mit `LOOT_TARGET_FLOOR=true` weiter, bis keine erlaubte
Truhenwahl mehr bleibt; dann wird vor dem nächsten Abstieg gestoppt. Mit `false` bleibt
die alte Bedeutung „ankommen und stoppen“ verfügbar. Beide Abschlussarten werden getrennt
ausgewiesen, damit der Vergleich zum v1.7.7-Lauf verständlich bleibt.

## 3. Komponenten und Verantwortlichkeiten

```text
Python: Training/Evaluation → Gymnasium-Wrapper → lokale IPC
                                          ↕ Beobachtung / Option / Ergebnis
Lua: Episoden-Scheduler → Phasendetektor und WRAM-Adapter
                      → deterministische Controller (Weg, Kampf, Menü)
                      → Verifikation / Ereignisse / Recorder
BizHawk: Emulator, Controller, WRAM, Savestate
```

Der strategische Agent soll echte Wahlmöglichkeiten erhalten. Er entscheidet beispielsweise, **welche** Truhe den Aufwand wert ist, ob er noch EXP sammelt oder absteigt und wann ein gefährlicher Umweg trotz guter Beute lohnt. Lua führt eine gewählte Option zuverlässig aus und meldet Ergebnis, Dauer und Kosten. Der Zustand ist ein Snapshot mit `valid`, `source` und `schema_version` pro kritischem Merkmal; keine Strategie liest blind während Lade- oder Menüzuständen aus veränderten Kartenpuffern. Nur ein Scheduler besitzt `joypad.set` und `emu.frameadvance`. Controller arbeiten als begrenzte Zustandsmaschinen mit Startprüfung, Fortschrittsprüfung, Abbruch und Rückkehr zum Scheduler. Das entspricht in Python einer `step()`-Funktion, die nach vielen internen Controller-Schritten eine zusammengefasste Beobachtung zurückgibt.

Das [Options Framework von Sutton, Precup und Singh](https://people.cs.umass.edu/~barto/courses/cs687/Sutton-Precup-Singh-AIJ99.pdf) modelliert eine Option durch Startmenge `I`, interne Policy `π` und Abbruchfunktion `β`; die Optionen dauern unterschiedlich lange (Semi-Markov). Hier kommt zusätzlich ein erzwungener Abbruch bei Tod, Kampf, Menüabweichung, technischem Fehler oder verbrauchtem Framebudget hinzu. Ein Kampf muss nicht immer eine Option beenden: Der Controller kann nach bestätigtem Feldzustand das ursprüngliche Ziel weiterverfolgen, sofern seine Laufzeitgrenze und sein Risikoauftrag das erlauben. Der Lernschritt umfasst dann sämtliche tatsächlich angefallenen Frames und Ressourcen.

### Kandidaten für Optionen

| Option | Startbedingung | Controller und Erfolg | Vorzeitiger Abbruch |
|---|---|---|---|
| `OPEN_CHEST(i)` | Truhe `i` geschlossen, Inhalt/Ort plausibel, Interaktionsweg vorhanden | Weg zum Nachbarfeld, Blickrichtung, A, Öffnungsbit **und** Empfang prüfen | Verlust des Kontextes, Kampf-/KP-Grenze, Pfad/Frist erschöpft |
| `DESCEND` | Treppe plausibel, Weg vorhanden | vorhandener Treppencontroller; verifizierter Etagenwechsel | gefährlicher Kampf, Sackgasse, technische Abweichung |
| `HUNT_TARGET(enemy)` | Art und Feldzuordnung **validiert**, erreichbar, Kampf lohnend | Annähern, Gegner gezielt bekämpfen, EXP/Überleben prüfen | Flucht des Gegners, Todrisiko, Ziel verschwunden, Budget |
| `GRIND_TO_LEVEL(k)` | Levelziel sinnvoll, Ressourcenreserve, erreichbare Gegner | wiederholt begrenzte Jagden, bis Ziel/Schwelle erreicht | kein Nettovorteil, zu teuer, gefährlich |
| `PREPARE_BOSS` | tiefe Etage, Bossdaten und Verbrauchsplan validiert | Ressourcen-/Ausrüstungsplan und später Bosscontroller | fehlende Information oder unakzeptables Risiko |

`HEAL_PARTY` und `OPTIMIZE_EQUIPMENT` sind zunächst **automatische Wartungscontroller**: eine sichere Heilung bei niedrigen KP bzw. „Optimal“ nach 2–3 Etagen oder wertvollem Ausrüstungsfund. Sie können später strategische Optionen werden, wenn der Agent wirklich zwischen Zeit, Ressourcen und Kampfbereitschaft wählen kann. `FIND_STAIRS` ist bei bereits gelesener Treppe keine eigenständige Entscheidung; `TAKE_STAIRS` ist das Ende von `DESCEND`. `AVOID_ENEMIES` ist eher eine Route/Risikopräferenz, `EXPLORE` erst bei echter Unkenntnis der Karte sinnvoll. `FEED_CAPSULE_MONSTER` und `BUILD_IP` folgen nach validierter Wirkung und Messung; heute wären sie unkontrollierte Langzeitaktionen.

Für jede Option protokollieren: `episode_id`, `decision_id`, Name/Parameter, Startbeobachtung, Maske und Auswahlwahrscheinlichkeit, Abschlussgrund (`success`, `unsafe`, `timeout`, `invalid`, `fault`), verifizierte Ereignisse, `duration_frames`, Änderungen von KP/MP/Items/Level/Etage sowie Controller-Version. Das trennt strategische Fehlentscheidungen von Bedienfehlern.

### „Optimal“ als nächster Wartungscontroller

Der vom Nutzer am deutschen Spiel getestete Menüpfad lautet aus der zuletzt gemerkten Position „Tasche“: dreimal nach unten zu „Rüstung“, A, A für Maxim, einmal nach unten auf „OPTIMAL“, A; L/R wechselt den Charakter, die Auswahlposition blieb dabei auf „OPTIMAL“. Das ist ein **beobachteter Beispielpfad**, keine universelle Eingabefolge. Das Hauptmenü merkt den Cursor; jeder Schritt braucht Kontextprüfung, Tastenfreigabe, Wartefrist und bei Abweichung kontrollierten Abbruch. Vorher/Nachher die sechs Equipment-IDs pro Person und die zugehörigen Inventarslots lesen. Eine erfolgreiche Bestätigung kann auch unveränderte Slots ergeben, wenn schon das Optimum angelegt ist. [Der US-Decomp-Code der „stärksten Ausrüstung“](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/menu/menu_party_actions.c) ist hilfreich für die Menübedeutung, aber keine Garantie, dass „Optimal“ die beste IP-Fähigkeit, Elementresistenz oder Bosskonfiguration wählt. Gerade später sollte der strategische Agent den Nutzen eines Ausrüstungswechsels anhand von Kampfergebnissen beurteilen.

## 4. Beobachtungen und Aktionen

**Beobachtung bei einer strategischen Entscheidung** (nur bestätigte Feld-/Ergebnisphase): `phase`, relative/absolute Etage mit Herkunft, verbleibende Frames, Party `[id, alive, hp/max_hp, mp/max_mp, level, xp, equip_ids, known_spells]`, Kapsel `[id, form, level, hp/max_hp]`, Inventarmengen nach Item-ID, bekannte Zauber, aktueller Punkt, Treppe, geschlossene Truhen `[index, reward_raw, type, blue, open, route_metrics, confidence]`, sichtbare Feldgegner `[actor_slot, x, y, species_id?]`, jüngste Kampfergebnisse, Tür-/Kartenvertrauen, Weg-/Risikokosten und bereits verwendete Ressourcen. Feste Obergrenzen und eine **Maske** markieren fehlende Einträge; unbekannte IDs werden weder zu Nullwert noch zu geratenen Namen. Als Start reichen kompakte normalisierte Zahlen und ein auf acht Truhen gepaddetes Array; ein Bildmodell ist für diese strategische Aufgabe nicht nötig.

**Aktionen am Anfang:** `DESCEND`, `OPEN_CHEST(0..7)`. Ungültige oder bereits offene Truhen sind maskiert. Automatische Sicherheitswartung für Kraftwasser bleibt im Controller. Sobald Ausrüstung geprüft ist, kommt die Wartung dazu; nach validierter Gegnerart später `HUNT_TARGET`. Die Aktion und ihre Maske müssen **aus genau derselben Beobachtung** stammen. Bei veränderter Etage/Phase wird eine veraltete Aktion abgewiesen und neu beobachtet.

**Kampf-/Ergebnisdaten:** Die Ergebnisphase und Levelwechsel werden bereits im Live-Monitor beobachtet; in dem ausgewerteten Lauf gibt es auch sechs `capsule_level_change_candidate`-Ereignisse. Die vier menschlichen Kampfdatensatz-Zeiger stehen im US-Layout ab `7E:0A64`, der Kapselzeiger in `7E:0A6C`; unser deutscher Monitor liest entsprechende Datensätze plausibilisiert. Das Kapselmonster ist ein automatisch handelnder Begleiter, kein fünfter Menüheld. Für verlässliche strategische Gegnerwahl fehlen Species-ID, Begegnungsergebnis und erwarteter Schaden je Gegner noch.

## 5. Lavaklotz und die „Core“-Gegner

Der Nutzer sah einen deutsch benannten **„Lavaklotz“**, vermutlich um Etage 10, und vermutet einen sehr ertragreichen Core. Diese deutsche Namenszuordnung ist **noch unbestätigt**. Eine [ROM-abgeleitete englische Gegnertabelle](https://frameadvance.net/claims/lufia-ii-tables/) führt Red/Blue/Green/No Core mit IDs 167–170 und hohen EXP-Werten auf; die Etagen-/Namenszuordnung passt ohne deutschen Spielbeleg nicht sicher zum Nutzerbericht. Aus diesen IDs folgt derzeit **keine** aktive Jagdregel.

Der [US-Decomp-Code zur Gegnererzeugung](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/battle/battle_setup_internal.c) hält die Gegnerart vor Aufbau des Kampfeintrags in `0x09F2`. In der [Datensatzroutine](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/party/level_up.c) erscheint sie als Kandidat bei **Gegnerdatensatz-Zeiger + `0x50`**. Die vorhandenen Kampf-Gegnerzeiger ab `7E:0A6E` könnten diese ID liefern. Das ist eine **quellengestützte Messhypothese**, nicht im deutschen ROM bestätigt. Nächster gezielter Test: direkt im sichtbaren Lavaklotz-Kampf WRAM-Snapshot und angezeigten Namen/Etage/EXP markieren; alle aktiven Gegnerzeiger, ID-Kandidaten und HP ausgeben; nach Kampf EXP-Differenz und Sieg/Flucht sichern. Erst dann deutsche ID-Tabelle anlegen. Die **Feld-Actor-ID ist nicht automatisch die Species-ID**; für gezielte Jagd muss auch die Zuordnung des sichtbaren Feldgegners zum späteren Kampf gemessen werden. Die [US-Höhlengegnererzeugung](https://github.com/Cellenseres/Lufia2Decomp/blob/6fc15bb88d473c23de106d3d96047186c278af05/src/cave/cave_objects.c) ist dafür Ausgangspunkt.

## 6. Itemdaten, Nutzen und Boss

Die aktuelle `lufia_loot_values.lua` ist eine **editierbare Präferenzliste**: z. B. Rally 160, Valor 140, Blau +120, Bratpfanne 2. Das sind keine gemessenen Schadens-/Überlebenswerte und auch **keine RL-Rewards**. Für eine strukturierte Datenbank je Item/Zauber getrennt speichern:

```text
id, region_or_version, german_name, english_name, category,
equip_slots, character_compatibility, stats, elemental_effects, ip_move,
consumable_effect, spell_mp_cost, chest_blue, chest_distribution,
observed_usefulness, boss_usefulness, evidence, source, confidence
```

Mehrere Quellen dürfen sich widersprechen; `region_or_version` und `evidence` verhindern stille Übersetzung von US-ID zu deutschem Namen. Grunddaten können aus der [ROM-abgeleiteten Itemtabelle](https://frameadvance.net/claims/lufia-ii-tables/) und dem [US-Decomp](https://github.com/Cellenseres/Lufia2Decomp) vorbereitet werden. Der [Blue-Chest-Guide](https://gamefaqs.gamespot.com/snes/588451-lufia-ii-rise-of-the-sinistrals/faqs/36182/blue-treasure-chests) und die [Speedrun-Ressourcen](https://www.speedrun.com/lufia2ac/resources) sind Community-Quellen, deren Bewertungen nicht ungeprüft übernommen werden. ROM-Snapshots belegen bereits unter anderem Kraftwasser `0x002`, Blitzschild `0x108`, Ohrschmuck `0x143` und Rally-Zauber `0x1D` in einer Truhe. Wirkung, Verwendbarkeit und Nutzen sind je Fall separat zu prüfen. Ein gefundenes Rally kann momentan nicht vom Bot gesprochen werden: Ein langfristig lernender Agent würde seinen echten Überlebenswert daher noch nicht erfahren.

Der Nutzen ist **zustandsabhängig**: erwartete zusätzliche Überlebenswahrscheinlichkeit und künftige Kampfkraft, abzüglich Umweg, Schaden, MP-/Itemkosten und Zeit. Eine blaue Truhe kann darüber hinaus langfristigen Sammlungswert haben; diese Zielgröße muss explizit gegen Run-Erfolg gewichtet werden. Ein fester Wert pro Fund eignet sich als Baseline-Priorität, nicht als alleinige Policy oder wiederholbare Belohnung.

Für Master Jelly gibt es bereits einen [Jelly Fight Calculator](https://calculator.ancientcave.net/) als externen Vergleichspunkt. Ein eigener Drei-Runden-Simulator ist erst belastbar, wenn deutsche Kampfwerte, IP-Stände, Zauber-/Itemeffekte, Rundenreihenfolge, Ziel-HP, Verteidigung, Schadensstreuung, Element- und Spezialeffekte sowie Escape-/Status-Sonderfälle empirisch oder quellengestützt abgedeckt sind. Zunächst konkrete Savestate-Kämpfe mit bekannten Aktionen aufzeichnen und Simulator-Vorhersage gegen beobachteten Schaden vergleichen. Bis dahin keinen simulierten Boss-Sieg als Trainingsreward ausgeben. Externe Rechner unterliegen eigener Lizenz und dürfen nicht einfach als Quellcode übernommen werden.

## 7. Rewards und Laufzeitmodell

Die bereits vorhandene `training/rewards.py` zählt verifizierte Etagenwechsel einmalig, Ziel/Tod, Frames und optional bestätigte Heilitemverbräuche. Sie hat **keine Emulatoranbindung** und standardmäßig nur ein Ziel von einem Wechsel. Für den ersten echten strategischen Versuch braucht es Folgen über mehrere Etagen: Bei einem Ein-Etagen-Ziel führt eine Truhe meist nur zu Verzögerung, während ihr Heil- oder Ausrüstungswert erst später wirksam wird. Ein Ein-Etagen-Versuch taugt als Schnittstellen-Smoke-Test, nicht zum Lernen des langfristigen Loot-Nutzens.

Vorschlag für Episode-Reward aus **verifizierten** Fakten: großer terminaler Erfolg für gewünschte Etage bzw. später Master Jelly, deutliche Todesstrafe, kleiner einmaliger Fortschritt pro Etagenwechsel, Kosten pro emuliertem Frame und pro tatsächlich verbrauchter Ressource; allenfalls kleiner einmaliger Zusatznutzen für erhaltenes, verwendbares Item. EXP/Level, HP und Equipment nicht gleichzeitig mehrfach für denselben Fortschritt bezahlen. Noch wichtiger: feste Itempunkte dürfen **nicht** die Nutzerpräferenz als scheinbare Spielwahrheit in das RL einschreiben. Beginnen mit Endziel + Zeit/Ressourcenkosten; spätere Zusatzsignale anhand von Ablationen prüfen. Technische Fehler (`fault`) machen die Transition für Training ungültig, statt als Tod oder negative Spielentscheidung zu gelten. `terminated` = spielinterner Tod oder echtes Etappenziel; `truncated` = Zeit-/Framebudget; manuelle Unterbrechung und technischer Fehler separat im `info`.

Eine Option dauert `τ` Frames. Für echten SMDP-Discount lautet die Zielgröße `R_o = Σ(j=0..τ−1) γ^j r_(t+j)` und der Folgewert `γ^τ max Q(s',o')`; ein gewöhnliches DQN/PPO mit konstantem Discount **pro Entscheidungsaufruf** bildet das nicht automatisch ab. Ein erster endlicher Episodenprototyp kann `γ=1` mit expliziten Framekosten verwenden; für längere Episoden braucht es eine duraktionsbewusste Implementierung. [Potential-Based Reward Shaping](https://people.eecs.berkeley.edu/~russell/papers/icml99-shaping.pdf) kann Fortschritt beschleunigen, wenn die Potentialdifferenz auf Optionsgrenzen konsistent `γ^τ Φ(s') − Φ(s)` ist und terminale Potentiale Null sind. Rohes „HP gewonnen“, „Abstand zur Treppe gesunken“ oder „Truhe berührt“ pro Schritt schafft Schleifenanreize. Jede Reward-Komponente und jede Auslassung wird im Log ausgewiesen.

## 8. Reset, IPC und Geschwindigkeit

**Stand 18.11.2026 (Stufe 1 umgesetzt, offline 317 Tests, Emulator offen):** Reset über Slot 9 plus Zufallspausen beim Hineingehen (`lufia_rl_episoden.lua`), Bot je Episode frisch geladen, Socket-Brücke `lufia_rl_bridge.lua` ↔ `training/episode_server.py`, Belohnungen in `training/event_rewards.py`. Abweichend vom Vorschlag unten: Slot 9 statt 5 (Nutzer), Antworttexte statt JSON von Python an Lua. Details: PROJEKTSTAND Nachtrag 10. Die Ausführungen unten bleiben gültig.


Die [BizHawk-API `savestate.loadslot(5)`](https://github.com/TASEmulators/BizHawk/blob/2.11.1/src/BizHawk.Client.Common/lua/CommonLibs/SaveStateLuaLibrary.cs) ist vorhanden und gibt einen Erfolg zurück. Sie darf nach dem Quellcode nicht aus Input- oder Memory-Callbacks benutzt werden; der Scheduler ruft sie aus dem normalen Lua-Loop auf. Danach **alle Lua-Episodenzustände** zurücksetzen: Karten-/Sperrkanten, aktuelle Ziele, Loot-Erfolge/Fehlversuche, Heilungszustand, Floorzähler, Kampf- und Result-Historie, Framebudget, Recorder-/Monitor-Vorbeobachtung und Eingabe-Epoch. Ein Emulator-Savestate setzt diese Lua-Tabellen nicht automatisch zurück. Startzustand mehrfach laden, erste Beobachtung/Frame/Inventar vergleichen, die zwei Episoden unterscheiden und denselben Reset auch nach Tod/Timeout/Fault testen. Slot 5 privat erhalten und vor Versuchen hashen/kopieren; Trainingslauf darf ihn nicht überschreiben. Für Generalisierung getrennte Startzustände/RNG-Verläufe und zurückgehaltene Evaluationszustände verwenden.

Die [BizHawk-Comm-Lua-Bibliothek](https://github.com/TASEmulators/BizHawk/blob/2.11.1/src/BizHawk.Client.Common/lua/CommonLibs/CommLuaLibrary.cs) bietet lokale Socket-Aufrufe. Im [Socket-Code](https://github.com/TASEmulators/BizHawk/blob/2.11.1/src/BizHawk.Client.Common/Api/SocketServer.cs) verbindet BizHawk zu einem Host/Port und verwendet längenpräfigierte UTF-8-Nachrichten; Python muss dafür zuerst auf `127.0.0.1` lauschen. Die [Kommandozeilenoptionen](https://github.com/TASEmulators/BizHawk/blob/2.11.1/src/BizHawk.Client.Common/ArgParser.cs) enthalten Socket-Konfiguration. Pro Nachricht `protocol_version`, `episode_id`, `sequence`, `command` (`RESET`, `ACT`, `OBS`, `RESULT`), Daten und Fehlergrund. Sequenznummern und Timeouts verhindern, dass eine alte Antwort nach Reset als neue Aktion wirkt. JSON ist als erste Darstellung möglich; für den Emulator muss die tatsächliche Lua-JSON-/Socket-Kombination getestet werden. CSV-Dateien bleiben für Analyse, nicht als blockierendes Schrittprotokoll.

Python stellt nach [Gymnasiums API](https://gymnasium.farama.org/api/env/) `reset()` und `step(action)` bereit; `info` enthält Optionsdauer, Maske, verifizierte Ereignisse und Fault. Für den ersten diskreten maskierten Aktionsraum ist [MaskablePPO](https://sb3-contrib.readthedocs.io/en/master/modules/ppo_mask.html) eine praktische Kandidatin. [SB3-DQN](https://stable-baselines3.readthedocs.io/en/master/modules/dqn.html) ist ebenfalls diskret, hat in der Standardimplementierung jedoch keine native Aktionsmaske; nur nach eigener Maskierung oder handhabbarer Aktionsmenge sinnvoll. Beide brauchen bei `γ<1` die oben erläuterte SMDP-Behandlung. Baselines: Regelbot, Zufall **über gültige Optionen**, einfache Bandit-/Heuristikpolitik; gleiche Startverteilung und unabhängige Evaluationszustände.

Unthrottled ist in BizHawk [als Konfiguration/Emulatorpfad implementiert](https://github.com/TASEmulators/BizHawk/blob/2.11.1/src/BizHawk.Client.EmuHawk/MainForm.cs); der Nutzer beobachtet etwa **800–1050 FPS** auf seinem Rechner, was noch kein reproduzierbarer Benchmark ist. Das Rendern lässt sich teils durch Frameskip reduzieren; in dieser geprüften BizHawk-Version wurde weder ein verlässlicher „Display Zero“-Schalter noch ein echter Headless-Modus bestätigt. `--chromeless` entfernt Fensterrahmen, emuliert aber weiterhin mit GUI. Ein anderer Backend/Core, etwa über [Libretro-Serialisierung und `retro_run`](https://docs.libretro.com/development/cores/developing-cores/), wäre ein separates Portierungsprojekt mit neu zu validierenden WRAM-Offets, Savestates und Timings. Weder dessen Speedup noch parallele Instanzen sind heute belegt.

**Benchmark:** exakt benannter Emulator/Core, ROM-Hash, Bot-Hash, Startzustand, CPU, Overlay/Trace/Recorder-Konfiguration; je Variante mehrere identische Starts und verschiedene Seed-Zustände. Hostzeit mit Python `time.perf_counter_ns()` um Reset bis Episodenende messen, Emulatorframes per `emu.framecount()`, dazu Optionsentscheidungen, vollständige Runs/Stunde, Anteil technischer Stopps und Spielresultate. Vier Varianten: Normaltempo; unthrottled; unthrottled mit reduziertem Rendern; letzteres mit Monitor/Recorder. Erst nach Korrektheit und Messung mehrere **getrennte Prozesse** erproben: pro Instanz eigener Socket-Port, Ausgabepfad und Savestate-Kopie; keine gemeinsame Lua-Console. Hohe FPS verkürzen keine in Emulatorframes ausgedrückten Eingabefristen, aber Menüs, IPC und Log-I/O können bei höheren Durchsätzen zum Flaschenhals werden.

## 9. Training, Evaluation und erste Ausbaustufen

1. **Kontrollierbare Baseline.** v1.7.7 ist vollständig gehasht gesichert. Mehrere Runs mit Abschlussgrund, Etage, Truhenquote, KP, Itemverbrauch, Ausrüstungsstand, Kämpfen und Laufzeit vergleichen. Ziel-Etagen-Stopp unterscheiden; zusätzliche Ablehnungsprotokollierung ist nicht gewünscht. Fehlgeschlagene Technik nicht aus Quoten herausrechnen.
2. **Praktischer Nutzen.** Die offline geprüfte v1.7.8 mit Sammelstrategie und Optimal-Zustandsmaschine im deutschen Emulator abnehmen. Ausrüstung nach Funden bzw. spätestens nach drei weiteren Etagen prüfen, deutsche Kampfnamen vergleichen und bestehende Etage-10-Szenarien erneut laufen lassen. Heilzauber/MP später einsetzen, damit Rally tatsächlich Wert erhält.
3. **Episodenbetrieb.** `savestate.loadslot(5)` samt Lua-Reset, Manifest und Fault-Abbruch; IPC mit sequenzierten Nachrichten und Gymnasium-Wrapper. Ein Etagenwechsel als technischer Smoke-Test, nicht als Loot-Lernbeweis.
4. **Erster strategischer Lernversuch.** Mehrere Etagen ab demselben privaten Startzustand, `DESCEND` und `OPEN_CHEST(i)` mit Masken, Auto-Heilung und verifiziertem Itemgebrauch. Einfache tabellarische/lineare Policy und MaskablePPO gegen Heuristik vergleichen; vorab feste Testzustände und Metriken festlegen. Erfolg: gültige Episoden ohne Desynchronisation, mehr nützliche Truhen **bei vergleichbarer Überlebens-/Fortschrittsrate**, und klarer Nutzen auf zurückgehaltenen Runs. Ohne Verbesserung weiter an Beobachtung/Controller arbeiten, nicht nur länger trainieren.
5. **Gegner- und Ressourcenstrategie.** Lavaklotz/Core-ID und Feldzuordnung messen; EXP und Schadensverteilung je Gegner; `HUNT_TARGET`, `GRIND_TO_LEVEL`, MP/Zauber, Equipment-IP und Kapselzustand einführen. Optionsergebnisse kalibrieren und lange Horizonte auf mehreren Etagen evaluieren.
6. **Tiefe Höhle/Boss.** Gesonderte Startzustände aus tiefen Etagen, Drei-Runden-Kampfdatensatz, validierter Jelly-Simulator, Bosscontroller. Erst dann Training bis Etage 99. Taktische Controller nur ersetzen, wenn ein gelerntes Gegenstück dieselben Sicherheits- und Erfolgsprüfungen erfüllt und auf ungesehenen Zuständen nachweisbar besser ist.

### Minimaler RL-Prototyp als konkret prüfbare Schnittstelle

`env.reset(seed)` fordert `RESET(slot=5)` an, prüft die Savestate-ID und erhält eine stabile Feldbeobachtung. `env.step(OPEN_CHEST(i))` oder `env.step(DESCEND)` sendet genau eine Option, wartet bis `success/unsafe/timeout/fault`, liest `duration_frames` und ausschließlich verifizierte Änderungen, berechnet Reward und gibt `(observation, reward, terminated, truncated, info)` zurück. In `info` stehen `action_mask`, `end_reason`, `reward_terms`, `episode_id`, `decision_id`, `frame_delta` und `valid_for_training`. Bei `fault` wird die Transition verworfen und die Episode neu gestartet. Jede Option hat ein Frame-/Schrittlaufzeitlimit. Ein einfacher Client und eine festgelegte Heuristik müssen die Umgebung zunächst über wiederholte Resets stabil durchlaufen, bevor eine Policy trainiert wird. Die erste **inhaltliche** Policy wird auf 3–5 Etagen mit nutzbaren Truhenfunden getestet; eine Etage dient nur zum Prüfen des Protokolls.

## 10. Offene Risiken und Datenschutz

- **Versionsdrift:** US-Decomp und englische Namen sind Quellen für Kandidaten; die deutsche ROM wird mit ihren eigenen RAM-Messungen validiert. Gleiches gilt für den unbekannten Lavaklotz/Core-Zusammenhang.
- **Beobachtungsfehler:** Menü/Kampf überschreiben Feldpuffer; schlechte Phasenerkennung kann scheinbare Pfade, HP oder Rewards erzeugen. `unknown` ist ein zulässiger Zustand mit begrenztem Stopp.
- **Heuristikgrenzen:** Loot hat aktuell strenge Ausschlüsse, Kampf feste A-Zyklen, „Optimal“ noch keine Automatik, IP/Heilzauber fehlen. RL kann die Wirkung eines nicht ausführbaren Zaubers nicht selbst lernen.
- **Reset-/RNG-Bias:** wiederholter identischer Slot-5-Start ohne neue Zufallsverläufe ist keine unabhängige Testmenge. Savestate- und Botzustand zusammen zurücksetzen und Episodenverwandtschaft kennzeichnen.
- **Training/Veröffentlichung:** ROM, Savestates, WRAM-Dumps, Rohlogs mit lokalen Pfaden und andere private Daten bleiben außerhalb eines öffentlichen Repositories. Die aktuelle `.gitignore` arbeitet als konservative Freigabeliste; vor einer späteren Veröffentlichung Dateiliste und `git status`/Index nochmals prüfen. Quellenlizenzen für Decomp, Tabellen und Jelly-Rechner separat beachten. Für die geplante Webseite eignen sich nach Bereinigung abstrahierte, eigene Run-Ereignisse und Kartenvisualisierungen.

**Nächster konkreter Schritt:** v1.7.8 mit mehr Truhen, Optimal und deutschen Kampfnamen
praktisch prüfen und mit der gesicherten v1.7.7 vergleichen. Danach Reset, IPC und Gymnasium
für strategisches RL ergänzen.
