# Lufia II – Ahnenhöhle: autonomer Bot, RAM-Labor und Run-Viewer

**Aktualisiert:** 11. November 2026  
**Neue Testfassung:** `Lua Skripte/lufia_ahnenhoehlen_bot_v1_7_9.lua` (neue Versorgung und Schleifenschutz offline geprüft; Emulator-Test offen)  
**Im Emulator belegte Basis:** v1.7.7, als vollständiges Bundle gesichert.  
**Ziel jetzt:** Boss-Etage 99 erreichen; dafür frühes gründliches Looten, Versorgung/Wiederbelebung, gezielte Core-Erkennung und bessere Kämpfe aufbauen. Geschwindigkeit später optimieren.  
**Langfristig:** Hierarchischer RL-Agent für strategische Entscheidungen bis Etage 99, auf verifizierten Controllern und reproduzierbaren Runs.

> **Übergabehinweis:** Die Abschnitte 1–12 unten bewahren den Forschungsstand vom 07.11.2026 als historische Quelle. Bei Aussagen wie „aktuell“, „noch nicht programmiert“ oder „nächster Schritt“ dort gilt **der damalige Stand**. Der heutige technische Abgleich und die weitere Planung stehen in [RL_ARCHITEKTUR.md](RL_ARCHITEKTUR.md) und den verlinkten neueren Befunden. Frühere funktionierende Versionen als Referenz erhalten; Messung, US-Decomp-Hypothese und Strategieentwurf trennen.

## Änderung vom 02.12.2026 (Nachtrag 85: Einstellungsfenster, Messreihen, Bestandsaufnahme zum Aufräumen)

**Einstellungsfenster [Nutzer]:**
- `Einstellungen.bat` startet `Einstellungen.pyw` (tkinter): Name der Messreihe, Start (Etage 1 oder vorhandene Speicherstände), Anzahl Läufe, 9 Schalter mit Kurzerklärung (Truhen, Schatzräume, Jagd, Klötze, Ausweichen, Zwei-Trupp-Schutz, tödliche Trupps umgehen, Flucht, Kapsel füttern) und Tiefenmodus (aus/60/70/80).
- „Speichern und starten“ schreibt `Lua Skripte/einstellungen.txt` und startet `RL_Datensammlung_starten.bat`. Bei einem anderen Start als Etage 1 wird `LUFIA_START_ETAGE` gesetzt.
- Der Bot übernimmt die Datei nur im Episodenbetrieb und nur für die Schlüssel in `SETTINGS_KEYS`. Er protokolliert sie als Ereignis `settings` (label=…).
- `etagen_statistik.py` und die Seite filtern nach Messreihe; Läufe ohne Fenster heißen „ohne Fenster“.

**Bestandsaufnahme zum Aufräumen:**
- Unbenutzt sind nur die Funktion `heuristic` und die Pfade hinter `MEASURE_TARGETS`, `LEVEL_TARGETS` und `LOW_RESOURCE_RUSH`.
- Die übrigen 199 CFG-Schlüssel werden gelesen; die `DODGE_*`-Schlüssel über `P()`.
- Die Größe (5000 Zeilen, davon 681 Kommentarzeilen) kommt von Funktionen, die aktiv laufen. Entschlacken heißt deshalb: nach den Messreihen Funktionen ohne Nutzen ausbauen.

## Änderung vom 02.12.2026 (Nachtrag 84: Kapsel-Füttern schaltet sich nach Kampfende nicht mehr ab)

**Befund (Läufe 27.11.–02.12.):**
- 20 Mal brach das Füttern mit `field_context_changed` ab, davon 19 Mal direkt nach Kampfende; der Besuch läuft einmal je Kampf.
- Gleich danach prüfte `close()` sofort, ob er wieder auf dem Feld ist. Die Lage war da noch nicht stabil, deshalb galt das Menü als „nicht geschlossen“, und `disabled=1` schaltete das Füttern schon beim ersten Fehler für den ganzen Lauf ab. Heute traf das 7 von 9 Läufen, zwischen Etage 2 und 18.

**Änderung (`lufia_capsule_feed.lua`):**
- `settle_frames=40`: Ein Besuch beginnt erst, wenn Position, Karte und Etage 40 Bilder lang unverändert sind. Sonst gilt `skipped/settling`, und er versucht es bei der nächsten Entscheidung erneut.
- `close_wait=180`: Nach dem Schließen wartet er bis zu 180 Bilder auf das Feld. Erst danach zählt ein Fehler als „nicht geschlossen“.
- Abgeschaltet wird wie vorgesehen erst nach `max_faults=3`.
- Es wurde keine Menüannahme geändert.

**Offen:** Ohne Wunsch-Item hält er das Futter zurück, bis der Plan die Leiste füllt (`capsule_hold`, planned=9 von 32 bis Etage 18). Die Kapsel entwickelte sich deshalb auch ohne Fehler kaum.

## Änderung vom 02.12.2026 (Nachtrag 83: Klotzjagd nicht mehr kurz vor dem Ziel aufgeben)

**Anlass [Nutzer, DE-Lauf run_20261202_184021, Etage 58]:** Er jagte den Klotz-Trupp in Slot 11 (168/170/167). Zwischendurch wich er aus, floh zweimal mit Rückzug und kämpfte gegen zwei Hydra-Trupps. Diese Züge liefen alle in `target_moves` mit, denn der Zähler wurde nur beim Zielwechsel zurückgesetzt. Bei 70 gab er auf (`hunt_given_up`); der Klotz stand da 2 Felder entfernt.

**Änderung:**
- `choose_hunt` setzt `target_moves` jedes Mal auf 0, wenn der Weg zum Ziel kürzer ist als bisher (`h.best_len`). Damit zählen nur Züge ohne Annäherung.
- `HUNT_CORE_NEVER_GIVE_UP=4`: Einen Klotz, der höchstens 4 Felder entfernt ist (Manhattan), gibt er wegen der Zugzahl nie auf.
- Die Etagengrenze `HUNT_CORE_MAX_MOVES_FLOOR=250` bleibt.

**Stand:** 587 Tests OK; ein eigener Test für die Jagdaufgabe fehlt noch. Sicherung: `local_audit/stand_vor_jagd_fortschritt_20261202`

## Änderung vom 02.12.2026 (Nachtrag 82: Pendelschutz fürs Ausweichen, Tiefenmodus ab Etage 70, Start ab Speicherstand 70)

**Anlass [DE Session 20261202_180637]:** Die ersten drei Läufe mit Nachtrag 81 endeten alle mit „Festgelaufen (Schleifenschutz)“ (Etagen 1, 14, 5):
- E1/E2: Er wich einem fast reglosen Gegner (Muster 0F) zurück aus, die Wegsuche schickte ihn wieder hin. Das Pendeln mit Periode 2 löste den Schleifenschutz aus.
- E3: Ein Wandläufer (31) blockierte den Gang. Dort pendelte er mit Periode 4.

**Pendelschutz (`dodge_decide`):**
- Am selben Feld weicht er nicht erneut aus, wenn die Gegnerlage (Slot, Position, Blick) gleich ist wie beim letzten Ausweichen dort.
- `DODGE_PER_TILE` sinkt von 4 auf 2.
- `DODGE_NO_PROGRESS=3`: Ohne neuen Bestabstand zum aktuellen Ziel weicht er höchstens 3 Mal aus, danach geht er durch.
- `DODGE_PAUSE_AFTER_LOOP=30`: Meldet die Navigation Pendeln (recovery), ruht das Ausweichen 30 Aktionen.

**Tiefenmodus [Nutzer]:** „jeder Kampf könnte unser Ende bedeuten“. Er gilt ab der echten Dungeon-Etage `CFG.DEEP_FROM=70`; Grundlage ist `dungeon_floor_now()`, auch beim Start vom Speicherstand.
- **Gefahr:** `state.enemy_danger` meldet jeden Trupp als tödlich. Damit greifen die vorhandenen Regeln für tödliche Trupps: Umweg mit Kandidat ohne Nachbarfelder, Kantensperre, Wegaufschlag.
- **Flucht:** `state.battle_deadly` meldet im Kampf immer tödlich, es wird also geflohen. Je Etage bis zu `DEEP_FLEE_MAX_PER_FLOOR=10` Fluchten. Ausnahmen wie bisher: Farmziel, schneller Trupp, nach der letzten Flucht festgesteckt.
- **Jagd:** keine.
- **Truhen (`lufia_loot_values.deep`):**
  - Kein Gegnerfeld am Weg, `why=deep_enemies`. Das gilt auch für blaue Truhen und Prioritätsitems; ausgenommen ist nur fehlendes Unverzichtbares.
  - Höchstens 3 Felder in Gegnernähe, Umweg höchstens 40.
- **Ausweichen schärfer (`DEEP_DODGE`):** Auslöser bis 5 Felder, Mindestgefahr 5 %, Abstand 0,05, Kontaktkosten 3, Fortschrittsgewicht 0,10, bis 200 je Etage.
- **Noch nicht vorgesehen:** gezielte Kämpfe kurz vor dem Boss für ZP/IP.

**Start ab Etage 70:**
- `Ab_Etage70_starten.bat` setzt `LUFIA_START_ETAGE=70`; der Starter lädt dann jede Episode `Lufia (Germany).Etage70.State` (`CHECKPOINT_START`, `fixed_checkpoint`).
- `CHECKPOINT_ONLY_FROM_FLOOR1=true` schützt den Etage-70-Stand vor Überschreiben.
- Der Stand stammt aus Session 141729 E2 (15:11; 1641/1641 KP; alle Pflichtsachen außer Kapsel).
- Läufe ab dem Speicherstand zählen nicht als Rekord für Commits.

**Tests:**
- `tests/test_deep_mode.py` (6)
- `tests/test_enemy_motion.py`: +3 (gleiche Lage, kein Fortschritt, Pause)
- Gesamt 587 OK.
- Sicherung: `local_audit/stand_vor_ausweich_pendelschutz_20261202`

## Änderung vom 02.12.2026 (Nachtrag 81: Bewegungsvorhersage je Muster, Ausweichen und Anlaufen von hinten)

**Nutzer:** „Die meisten Truhen weiter mitnehmen, aber den Gegnern auf der Karte besser ausweichen – Bewegungsmuster kennen und grob vorhersagen. Zumindest einzelnen Gegnern sicher ausweichen oder relativ gut einen Kampf von hinten beginnen."
**Quellen:** [Community/US] ref.ancientcave.net „Encounters/Patterns“ (33 Muster, Regeln je Muster; lokale Kopie vom 29.11.) und Blicktabelle aus dem US-Decomp (Nachtrag 65). **[DE gemessen]** 199.866 Spielerschritte aus `run_*_events.csv` (Gegnerlagen je Schritt) + Muster/Blick je Platz aus den Etagenabzügen:
- „Proximity“ = **größere Achsenentfernung** (Chebyshev) zu unserem **neuen** Feld: Muster 13 zieht bis 3 in 84 % der Schritte auf uns zu, ab 4 nie (Manhattan trennt nicht).
- „Auf den Spieler zu“: meist die Achse mit dem größeren Abstand (66–80 %), sonst die andere.
- Bestätigt: 0B 0-0-1 (Pause 2 in 81 %), 1E immer im Uhrzeigersinn zu unserem Schritt, 0D immer entgegengesetzt, 16 in Nähe immer weg, 31 „erstes freies Feld: gegen den Uhrzeigersinn, vorwärts, im Uhrzeigersinn, hinten“ (relativ zum Blick), Blick = letzte Zugrichtung. Weit entfernte Gegner (> 8) ziehen selten (Raumregel).
**Neu `lufia_enemy_motion.lua`:** Vorhersage je Muster (fester Takt mit Zeitgeber `7F:E3C6` für 0B, Relativläufer, Hindernisläufer, Zyklen, „bis n Felder zu uns“, „weg von uns“, Zufall; Zwei-Schritt-Muster), Kontaktklasse aus beiden Blicken (7F/3F/normal/BF/80), Baumsuche über alle Aktionsfolgen der Länge 3 (4 Schritte + Schlag/Warten). Offline-Prüfung je Muster: vorhergesagte Kontaktrate ≈ gemessene (z. B. 0F 0,006/0,006, 0B 0,005/0,005, 17 0,021/0,023, 13 0,016/0,017); Treffer der wahrscheinlichsten Lage 54–93 % (außer zufällige Muster). An 4.124 echten Kontakten (21.11.–02.12.) hätte das Modell 91 % einen Schritt vorher mit ≥ 10 % Gefahr gesehen (Median 0,85); in 90 % gab es einen Schritt/Warten mit klar weniger Gefahr.
**Im Bot (`CFG.DODGE`):** Steht ein Gegner ≤ 4 (Chebyshev) entfernt, werden die Folgen bewertet: Kampf 1 + 2 × Überraschungsgrad, Jagdziel −1,5 (Kontakt erwünscht, am liebsten von hinten), −0,15 je Schritt näher am Ziel (Rückwärtssuche zum Ziel; Truhe über ihre Nachbarfelder), Warten 0,05. Abweichen nur, wenn der geplante Schritt ≥ 10 % Kontaktgefahr hat und die Alternative um ≥ 0,15 besser ist; nie beim Schritt auf die Treppe; je Feld 4, je Etage 80 Mal. „Warten“ = Schlag ins Leere. Ereignisse `dodge` (geplant→gewählt, Gefahr, Gegner), `dodge_keep` (hohe Gefahr ohne bessere Wahl), `dodge_contact`, `dodge_error`. Laufzeit Testaufbau ~50 ms je Entscheidung mit 6 Gegnern in der Nähe.
**Rekorder:** neue Spalte `enemy_state` (bei Schritten): Maxims Blick und je Gegner `Platz:Blick:Zeitgeber` – zum Nachkalibrieren (Zeitgeber anderer Muster als 0B, Kontaktklasse bei Gegnerkontakt).
**Offen / Annahmen:** Kontaktklasse bei Kontakt durch den Gegnerzug mit Maxims Blick nach dem Schritt angenommen (DE-Beleg nur für unseren Schritt in den Gegner). Grasfelder: Ausweichen dort nicht bewertet (Abschneiden = eigene Aktion). Raumgrenzen nicht modelliert (nur Abstand > 8).
**Offline:** 578 Tests OK (neu `tests/test_enemy_motion.py`, 18). Sicherung: `local_audit/stand_vor_bewegungsvorhersage_20261202` (Stand nach Nachtrag 80). Wirkt ab dem nächsten Lauf (Lauf 3 der Sitzung 141729 läuft noch mit Nachtrag 80 ohne Schatzraum-Protokoll).

## Änderung vom 02.12.2026 (Nachtrag 80: Schatzräume meiden, nie zwei Trupps auf einmal)

**Nutzer:** „Noch stärker an den Speedrun-Strategien orientieren – die kämpfen fast gar nicht, fast nur Cores und Unausweichliche. Räume mit vielen Truhen meiden, außer es gibt etwas Unverzichtbares (Todeswaffe, Dekarschwert, Heilzauber, Lebezauber – jeweils nur, wenn wir noch keins haben). Und vermeiden, dass zwei Gegner ihn berühren."
**DE-Befunde (Läufe 30.11.–02.12.):** Sitzung 122112 (3 Läufe, Etage 23/9/22) ohne Flucht – kein Trupp galt als tödlich; alle drei starben an Kettenkämpfen (Sieg → nächster Trupp daneben → Heilen gesperrt → Angriff → zuletzt einer allein). Kämpfe nach Navigationsziel (1214): Truhe 555, Treppe 339, Jagd 214. **Schatzräume** (1941 Etagenabzüge): Truhen liegen verstreut (1707× größter Haufen = 1) oder 5–8 dicht beieinander (119×, ~6 % der Etagen; Beispiel run_20261111_174655 Etage 7: 6 Truhen, 11 Gegner in einem Raum). Dort 166 von 1032 zuordenbaren Kämpfen (16 %) und 6 von 18 Niederlagen. **Kettenkämpfe** (≤ 2 Schritte nach dem vorigen Kampf): 186 von 1225 Kämpfen (15 %), aber 9 von 18 Niederlagen (5 davon in Ketten ≥ 3).
**Neu:** (1) `lufia_loot.treasure_rooms`: Truhe gehört zum Schatzraum, wenn ≥ 4 Truhen (sich eingeschlossen) ≤ 6 Felder entfernt liegen; Rechteck + 3 Felder Rand (`lufia_loot_values.treasure_room`). Truhen darin `why=treasure_room`, außer `must_have` (Todeswaffe/Dekarschwert/Heilzauber 0x19–0x1B/Lebezauber 0x1D–0x1E, solange keins vorhanden) – die dann wie Prioritätsitems (Kontakt bei guter Gesundheit erlaubt). (2) Wegsuche: Wege durch einen Schatzraum +40 Schritte (`TREASURE_ROOM_ROUTE_PENALTY`), zusätzliche Kandidaten außen herum; gilt nicht, wenn das Ziel im Raum liegt (Treppe). Offline-Nachspiel auf 12 Schatzraum-Etagen: wo es einen Umweg gibt, 9/9 Startfelder außen herum (+10 Schritte); wo der Raum der einzige Weg ist, weiter hindurch. (3) Keine Jagd im Schatzraum und keine auf einen Trupp mit einem zweiten Trupp ≤ 3 Felder daneben. (4) `MULTI_GUARD`: führt der nächste Schritt neben/in einen Trupp und steht ein zweiter ≤ 3 Felder von diesem Feld entfernt (breite Gegner: beide Felder), nicht gehen – Kante kurz sperren, schwingen nur ohne Gegner direkt neben Maxim, neu planen; je Trupp 5, je Etage 40 Mal, danach wie bisher; nicht beim Schritt auf die Treppe. Ereignisse `treasure_room`, `multi_avoid`, `multi_contact`.
**Erste DE-Daten zum Rückzug aus Nachtrag 79 (Sitzung 141729 Lauf 2, ab Etage 1 bis Etage 71, alter Code ohne Nachtrag 80):** 22 Rückzüge, fast alle `why=safe` nach 3 Schritten mit nächstem Gegner 3–5 Felder; einmal `no_option` (Etage 68). Kontakt-Slots direkt nach der Flucht `00`, Zeitgeber meist 2. Hydra-Farmen einmal (Etage 60, `flee_skipped reason=farm`), überlebt. Niederlage Etage 71 in einem Kampf gegen 129/129/121 bei vollen KP (5 Flächenangriffe), nicht als tödlich erkannt.
**Offline:** 560 Tests OK (neu `tests/test_treasure_multi.py`, 13). Sicherung: `local_audit/stand_vor_schatzraum_zweikontakt_20261202`. Lauf 3 der Sitzung 141729 startete während der Änderung (15:14) – erst ab Lauf 4 sicher mit Nachtrag 80.

## Änderung vom 02.12.2026 (Nachtrag 79: Hydra-Farmen nur unter Bedingungen, Rückzug nach Flucht neu)

- **[DE, Läufe 02.12.]** Sitzung 08:51: 7 (Mimic×4, Überraschung), 24 und 52 (beide nach Flucht sofort wieder im Kampf). Sitzung 10:43 (erste mit `AMBUSH_GUARD`): 58 (Hydra-Farm: Etage 54 Aquahydra-Trupp, 3 gefallen; Etage 58 Powerhydra×2, Niederlage), 17 (Flucht, Gegner noch daneben → sicherer Überraschungsangriff, Kontaktklasse 80).
- **[DE, 30.11.–02.12.]** Hydra-Farmen beendete 3 Läufe (Etage 55, 60, 58), der Rekordlauf 74 farmte nicht. Von 34 gelungenen Fluchten folgte in 23 binnen 3 Schritten der nächste Kampf, oft schon beim ersten Rückzugsschritt (alter Rückzug prüfte nur den Kartenrand, lief in Wand/Gras oder neben einen anderen Trupp).
- `AMBUSH_GUARD` nach 136 Kämpfen: Überraschungen im Feld 8,0 % (vorher 10,7 %), ungünstige Kontaktklassen BF/80 22 % (vorher 19,5 %) → noch kein messbarer Effekt; keine Nebenwirkungen (keine Abbrüche, 40 s je Etage gegenüber 45 s).
- **[Nutzer] Hydra-Farmen** (`FARM_STRICT_SPECIES` 151/152): nur, wenn ein handlungsfähiger Eiszauber-Kenner (Sturm/Tornado/Frostfee, ≥ 8 MP) lebt, mindestens 2 Todeswaffen angelegt sind (`FARM_MIN_DEADLY_WEAPONS`), **alle** Figuren volle KP haben und der Hydrastein fehlt. Dann auch tödlich markiert jagen, im Kampf keine Flucht (Bedingung beim Kontakt in `remember_encounter` geprüft, `state.farm_contact_ready`). Sonst keine Hydra-Jagd, Flucht normal. Andere Drop-Ziele (Krebs-/Gorgonstein) wie bisher, aber ohne Ausnahme für tödliche Trupps.
- **[Nutzer] Rückzug nach Flucht:** Die erste Bewegung nach gelungener Flucht ist frei (der Trupp zieht dabei nicht). Neu: begehbare Kanten (`edge_allowed`, keine Treppe, kein Gras – B wäre eine Aktion), nie auf/neben einen Gegner (2. Feld breiter Gegner und gemerkter Kontakt-Trupp eingeschlossen), größter Abstand, Sackgassen zuletzt, nicht zurück. Mindestens `FLEE_RETREAT_MIN`=3 Schritte, weiter bis Abstand ≥ `FLEE_RETREAT_SAFE`=3 (höchstens 5), dann Heilen/Wiederbeleben über die Hauptschleife. `flee_retreat` protokolliert jetzt `near`, `why` und Zustand/Zeitgeber der Kontakt-Slots (Messung der freien Bewegung).
- Tests 547 OK (neu `test_flee_retreat.py`). Sicherung: `local_audit/stand_vor_flucht_rueckzug_hydra_20261202`.

## Änderung vom 02.12.2026 (Nachtrag 78: Ausweichen nach Bewegungsregeln, erste DE-Ergebnisse Kampfmodell)

- **[DE, Läufe 01.12. 22:48 und 02.12.]** Zielwahl 305× ohne Fehler/Abbruch. `party_stats` plausibel; Beleg für die Feldlage: Maxim ANG = STR + 20 (Todesschwert ANG 20). Figurenwerte damit DE-bestätigt.
- Tode 01./02.12.: 4 von 7 begannen mit Überraschung (Pug, Specter, Glotzer, Mimic). Ausgangswert Überraschungen je Kampf: 8–12 %, Erstschläge 7–16 % (Läufe 30.11.–02.12.).
- **[Nutzer] `AMBUSH_GUARD`:** Gegner, die mit unserer nächsten Aktion ziehen (Zeitgeber `7F:E3C6`=1, DE belegt für Basilisk/Glotzer; Muster, die in Nähe auf uns zulaufen, innerhalb `AMBUSH_TOWARD_RANGE`), bekommen für den ersten Schritt ein Feld mehr Abstand (Stufe 2: ≥3, Stufe 1: nicht daneben; Glotzer-Zeile/Büffel-Spalte +1). 2 Felder breite Gegner mit beiden Feldern. Klötze ausgenommen. Stufe 0 unverändert → bestehender Rückfall der Wegsuche (Strafpunkte 7/17, Umkehrstrafe, Schleifenschutz).
- Mimic 171 (Etage 7–9) vorsichtig. Tests 533 OK.

## Änderung vom 01.12.2026 (Nachtrag 77: Kampfmodell – Zielwahl, Zauber nach Tötungsschwelle, berechnete Gefahr, Item-Werte)

- **[DE, Läufe 30.11./01.12., ~700 Zielproben]** Zielcursor `0x0026` = Gegnerplatz; Rechts springt zum nächsten lebenden Platz (tote übersprungen); Einzelangriffe trafen den Platz (6/6, unterscheidbare 2/2). Messmodus aus (`MEASURE_TARGETS=false`).
- **`lufia_combat_model.lua`** [Formeln AC combat/numbers]: physischer/magischer Schaden, Mehrziel-Aufteilung, `pick_spell` (billigster Zauber, der alle sicher tötet, sonst meister wirksamer Schaden), `enemy_round`/`fight` (erwarteter Kampfverlust, Sofort-Tod-Risiko), `target_plan`.
- **Zielwahl [Nutzer]** (`SMART_TARGETS`, `battle_control.aim`): Todeswaffen-Träger je ein *anderer* voller, nicht immuner Gegner (Ziel der Vorrunde bleibt, solange voll); die übrigen gemeinsam ein freier Gegner (bevorzugt immun, dann wenigste KP); angeschlagene erst, wenn kein voller frei ist. Jeder Cursorschritt geprüft; Seitenwechsel → B; nach 3 Fehlern je Kampf aus. Ereignisse `aim`, `aim_failed`, `aim_aborted`.
- **Zauber nach Tötungsschwelle** (`KILL_SPELLS`): Zauberstärken DE-ID → AC (Donner 480, Frostfee 420, Drache 390, Phönix 360 …), Gegner-MAB aus den AC-Werten, Caster-INT aus dem Datensatz.
- **Figurenwerte** [US-Decomp party/stats.c, DE ungeprüft]: ANG +0x29, ABW +0x2B, STR +0x2D, BEW +0x2F, INT +0x31, MUT +0x33, MAB +0x35; Plausibilitätsprüfung, sonst kein Modell. Ereignis `party_stats` je Kampf zum Abgleich mit dem Statusbildschirm.
- **Berechnete Gefahr:** Feld (`enemy_danger`) und Flucht (`battle_deadly`): höhere von gelernt/berechnet; tödlich ab Modellverlust 1,2 oder Sofort-Tod-Risiko 0,5 (`DANGER_MODEL_*`), Ereignis `danger_model`. Kampfcontroller: Modellverlust ×0,3 (Modell schätzt ~3–5× höher als das Gedächtnis; Kalibrierung mit echten `party_stats` offen).
- **Heilende Zornangriffe** im Kampf: jemand gefallen → „alle wiederbeleben“ (Regeneration/Rejuvenation/Phoenix); mehrere verletzt ohne Heilung in der Runde → auch Gruppenheilungen.
- **Item-Werte:** Dekarschwert 600 (vorher 100); Angriffszauber nach Stärke (Donner 145 … Funke 35), Bonus erster Angriffszauber 60; IP-Klassen nach AC ip.htm korrigiert (Stardust Blow/Diamond Dust/Gloomsplash/Combo Attack/Magma Blast/Flash = alle Gegner; Regeneration/Rejuvenation = alle wiederbeleben; Rebirth = Einzelziel; Miracle Care/Iron Barrier/Brilliance = neue Klasse `immunity` 50).
- **Go-Modus-Blatt:** „CL Rod / CL Deadly Sword“ = entfluchte Todeswaffen (ANG 110/120, Zorn Devastation/Battlecry) gelten als Finisher → Fluchheiler für Etage 99 aufheben passt.
- Datenmodul jetzt auch mit Grundwerten aller 161 Gegner (`M.stats`). Tests 524 OK.

## Änderung vom 01.12.2026 (Nachtrag 76: Gegneraktionen/Drops als Datenmodul)

- `Lua Skripte/lufia_enemy_actions.lua` (erzeugt von `local_audit/externe_quellen_generator/gen_actions.py` aus der AC Reference): 42 Gegner mit Aktionen (Wahrscheinlichkeit, Stärke, Element, Status + Chance, Flächenwirkung, magisch, Aktionen je Runde, Eröffnungsaktion), 94 mit Drops (Etagen, Chance), 35 Zauberstärken. Andere Gegner: nur normaler Angriff. Tests: `test_enemy_actions.py`. **Noch nicht im Bot verwendet** – Plan: berechnete Gefahr je Trupp (statt nur gelernt), Flucht-/Meide-Entscheidung, Zauberwahl nach Tötungsschwelle, Blocken.

## Änderung vom 01.12.2026 (Nachtrag 75: AC Reference erneut ausgewertet)

- Neu vorsichtig: Fiend 22, Seirein 32, Thunderbeast 36, Venus Fly 105, Moray Vine 106, Black Dragon 160, Ice Roge 173. Farmziel + Cancer 83 → Krebsstein. Ringe gegen Sofort-Tod (Undead 0x15F, Ghost 0x161) 300, S-myst 0x163 150. Details in EXTERNE_QUELLEN.md (Nachtrag 01.12.).

## Änderung vom 01.12.2026 (Nachtrag 74: Rekord 74; Todeswaffen parallel, Fluchheiler bis Etage 99)

- **Rekord ab Etage 1: 74** (Lauf 20261130_220019 E1, ohne Todeswaffe), Commit aa3c4db (lokal). Vergleich: Kämpfe bis Etage 10 nur 17 (vorher 55–65), Stufe ab Etage 40 höher (26/30/35 auf 40/50/60 statt 23–24/31) → „nur Klötze jagen“ wirkt; E2 der Läufe starb aber bei 26/27 (Streuung).
- **[Nutzer]** Todeswaffen so vielen wie möglich, parallel: `WEAPON_WEARER` + Todesschwert 0x045 → Maxim; Wert 1000 (vorher 400); Checkliste „todeswaffe“ zählt auch das Schwert.
- **[Nutzer]** Fluchheiler aufbewahren: bis Etage 98 bleiben so viele im Beutel, wie Figuren eine Todeswaffe tragen (`reserved_for_boss`); ab Etage 99 (`RELEASE_DEADLY_FROM_FLOOR`) werden auch Todeswaffen entflucht und keine neuen mehr angelegt (`weapon_wearer={}`), damit Ausrüstung/Optimal die beste Waffe nimmt (Etage 99 noch nie erreicht – ungetestet).

## Änderung vom 30.11.2026 (Nachtrag 73: Rekord und Etagenstände nur ab Etage 1)

- **[Nutzer]** Rekord (`finalize`, Monitor-Kopf) nur, wenn der Lauf auf Etage 1 begann; ab Speicherstand: „zählt nicht“. `bestwert.txt` auf 65 korrigiert (66 kam aus Lauf ab Stand 60).
- `CHECKPOINT_ONLY_FROM_FLOOR1=true`: Etagenstände (40/50/60/70 …) nur aus Läufen ab Etage 1. Runner `CHECKPOINT_EVERY_OTHER=false` (alle Läufe ab Etage 1).
- Lauf `session_20261130_220019` (6 Episoden) mit Tafel-Regeln gestartet.
- **[Nutzer]** Ringe auch auf Etage 1–4 (sonst gesperrt): `early_rings`, `is_ring` (Platz 5 aus ROM-Itemdaten), Mindestwert 40. Wirkt ab der nächsten Episode.

## Änderung vom 30.11.2026 (Nachtrag 72: Video-Tafeln vollständig abgeglichen; Lauern geparkt)

- **Tafeln 1–98 [Video, Nutzer-Screenshots]** abgeglichen. Neu: Genies 14–17 in `CAREFUL_SPECIES` („always back-attack“); `HUNT_DROP_TARGETS` + Garbost 84 → Krebsstein 0x16E, Gorgone 177 → Gorgonstein 0x17F; empfohlene Waffen Silvo-Rapier 0x052, Brennschwert 0x053, Rotsäbel 0x05B, Silberschwert 0x061, Kristallstab 0x084 = 150 (einmal); erster Angriffszauber (0x00–0x0B) +120 („offensive spell for cores“). Schon vorher drin: Truhen ab 5, Heil-/Belebezauber, Todeswaffen, Kerne, Dekarschwert, Hydras/Hydrastein, Finisher (Ahnenschwert=Old sword, Echsenex=Lizard blow, Mythenklinge), Vorsicht-Arten (Bienen, Ammonit, Fisch, Meuchler, Ninja, Glotzer, Goldgolem, Weißdrache, Orky, Erzunhold), meiden (Todesrufer, Silber-/Golddrache).
- Bewusst nicht: Stufenziele (Nutzer: nur Klötze jagen), Drachen-IP-Farm (später), „jelly-kill“-Ausrüstung (unklar).
- **Lauern geparkt [Nutzer]:** Stand: Hydra 28/28, Drache 40/40 (sicher), F3 (2 Basilisken + Glotzer) 22/40. Zeitgeber `7F:E3C6`, zweigeteilte Züge, Mehrgegner-Gefahrenmodell drin; `HUNT_STALK` im normalen Bot aus. Testraum ohne Zufallsschläge.

## Änderung vom 30.11.2026 (Nachtrag 71: Hydra-Richtung aus der Zufallstabelle)

- **[US-Decomp system/random.c]** Zufall = 55-Byte-Tabelle `7E:0521`, Zeiger `7E:0559`, nächstes Byte = Tabelle[Zeiger+1], nach 0x36 Neufüllung (XOR, Abstände 31/24); Zufall(n) = Byte·n/256.
- **[DE, Testraum 30.11.]** Zeiger bleibt ohne Eingabe stehen (60 Bilder) → nur Aktionen verbrauchen Zufall. Hydra (0B): Richtung = Zufall(4) aus dem 2. Byte ihrer Zugaktion, 0 hoch/1 runter/2 links/3 rechts – 6/6 sichtbare Züge, 4/4 gesperrte (nur Blick) passen. Verbrauch je Schlag hier 2,1,2 Bytes (andere Figuren).
- Bot: `rng_read`/`rng_peek` (Neufüllung nachgebaut, Test gegen Python), `phase_update` lernt Verbrauch je Phase und kalibriert den Versatz je Gegner, `predict_dir` (ab since 1). `stalk_plan`: mit Vorhersage Zielfeld 3 hinter ihrer neuen Lage (frei: verschoben, gesperrt: gleich), sicher erreichbar vor ihrem Zug → dorthin; zieht sie auf uns zu → Abstand sichern.
- **[DE, Testraum 002140, Zufallsstart]** 28/28 Erstschlag, alle 7F, 0 Abbrüche; Angriffe jetzt auch von links/unten.

## Änderung vom 30.11.2026 (Nachtrag 70: Lauern an der Sperre)

- **[Nutzer]** Sicher geht es nur, wenn der Schritt der Hydra weg von uns gesperrt ist (Wand, Truhe, Gras, Kantenwand): dann dreht sie sich nur, Abstand bleibt 3 → Schritt, Schritt, Taste. Sonst wird es 4 (zu weit).
- `stalk_plan`: Wartefeld W = 3 vor der Hydra auf einer Achse, deren Gegenseite für sie gesperrt ist (`move_blocked` prüft alle Felder der 2 breiten Figur und Kantenwände); ohne solche Seite wie bisher 3 hinter dem Blick. Aus der Ferne direkt Richtung W. Protokoll `stalk ...;wait=dx,dy,quelle`.
- **[DE, Testraum 235503, 31 Zufallsstarts]** 30/31 Erstschlag; 26/26 geplante Anläufe 7F; 3 Limit-Abbrüche. Fast immer dieselbe Sperre (unten) – nur ein Raum, ein Gegner. Offen: andere Hydra-Räume, Räume mit mehreren Gegnern.

## Änderung vom 29.11.2026 (Nachtrag 69: Lauern mit Zufallsstart)

- Testraum: nach Laden + Mustermessung 1–20 Zufallsaktionen (Schritt/Schlag, nie neben einen Gegner) [Nutzer]. Limit `HUNT_STALK_MAX_TRIES=30` Hydra-Züge bzw. `HUNT_STALK_MAX_FRAMES=7200`, danach normaler Angriff (`stalk_giveup`).
- Wartefeld W = 3 hinter der hinteren Hälfte (eindeutig, kein Pendeln); auf Abstand nur schlagen, nur direkt nach ihrem Zug Richtung W rücken. Lauer-Schritte direkt (ohne Schleifenschutz, der Abstandhalten als Schleife wertete).
- **[DE, Testraum 233608, 21 Zufallsstarts]** 12/12 geplante Anläufe 7F (sicher); 9 Starts liefen ins Limit → normaler Angriff (2× Erstschlag 3F, 7× normal). Keine Überraschung. Offen: bessere Wartestellung (Achse/Wand nutzen), damit die Chance früher kommt.

## Änderung vom 29.11.2026 (Nachtrag 68: Lauern gegen Hydras – 17/17 sichere Erstschläge)

- **[DE, Nutzer-Aufnahme 220224, Rekorder `lufia_eingabe_rekorder.lua` / `Eingaben_aufnehmen.bat`]** 6/6 Kontaktklasse 7F. Nach dem Hydra-Zug: Schritt, Schritt, Taste (von 3 dahinter). Hydra kollidiert 2 breit (Anker + rechts, Größe 03), 1 Zeile; gegen Wand nur Drehung.
- **[DE, Testraum 223129 + US-Decomp]** Steht ein Gegner direkt neben Maxim, löst *jede* Aktion den Kampf aus (auch Schritt weg, Schlag, R-Drehen), mit dem bisherigen Blick. Daher nie daneben geraten außer mit dem letzten geraden Schritt.
- **`HUNT_STALK`** (normaler Bot noch aus) / Testraum-Strategie `lauern`: Phase je Gegner (`phase_update`, Aktionen seit Zug/Drehung), Plan `stalk_plan`: los, wenn Weg + Hineinlaufen ≤ verbleibende Aktionen (Periode 3) und Weg nie neben den Abdruck; sonst Abstand 3 halten (2 nach ihrem Zug), schlagen, heranrücken; anderer Gegner ≤3 → nicht lauern. Testraum jagt mit `lauern` nur Lauer-Muster.
- **[DE, Testraum 224653]** Hydra-Stand: 17/17 Erstschlag, alle 7F (sicher), Vorlauf 3–7 Schläge. Wertung jetzt: Erstschlag ohne 7F nur +1 (Stand legt Zufall fest).
- Heilitems mit festen KP verlieren mit der Etage an Wert (`heal_item_floor`); Testraum ohne Menüaktionen (Füttern usw.).

## Änderung vom 29.11.2026 (Nachtrag 67: Testraum-Befunde, Mustermessung)

- **[DE, Testraum 203632/203756, 352 Versuche]** 7F→Erstschlag 22/22; 3F→1 in 130/255 (51 %); FF/BF→normal. Keine Überraschung. Kontaktklasse nutzt Maxims Blick **vor** dem letzten Schritt (Abbiegen auf den Gegner = seitlich). R+Richtung direkt neben dem Gegner löst sofort den Kontakt aus, Blick unverändert (67/67).
- **[DE, Testraum 2. Fassung]** Drehen mit R ohne Gegner in Reichweite 2: Blick wechselt wie gewünscht, kein Schritt, Gegner ziehen nicht (alle Proben). Hydra (Muster 0B) Spur `..U..D.` = Sequenz 0-0-1 bestätigt. Größentabelle `7F:E216+Platz`: Hydra 03, andere 00/01/03 – Bedeutung noch offen.
- Neue Strategien `gerade`/`gerade_hinten` (`HUNT_STRAIGHT`, im normalen Bot noch aus). Testraum-Stände: Etage 60 (Hydras), F5, F6; Etage 50 raus (Art 120 teleportiert). Ausgabe zusätzlich `testraum_*_muster.csv` (Spur je Gegner und Aktion, Drehproben).
- Rekordregel präzisiert [Nutzer]: nur Läufe ab Etage 1 zählen (Etage 66 ab Stand 60 zählt nicht; Commit 6158d7d bleibt lokal).

## Änderung vom 29.11.2026 (Nachtrag 66: nur Klötze jagen, Erstschlag-Testraum)

- **[Nutzer]** Jagd nur noch auf Klötze (und Hydra-Farmziele): `HUNT_UNTIL_FLOOR=0`, `CLEAR_UNTIL_FLOOR=false`, `LEVEL_TARGETS=false` (alte Werte im Kommentar). Truhen ab Etage 5 normal (`CHEST_SKIP_UNTIL_FLOOR=4` unverändert). Gilt ab Episode 6 von Lauf 175120.
- **Testraum** `Lua Skripte/lufia_erstschlag_testraum.lua`, Start `Erstschlag_Testraum_starten.bat [Versuche je Stand]` (Standard 120). Kopiert Etage60/50/40-Stände nach `Lufia_RAM_Lab/testraum/states`, lädt, 0–4 Schläge B zum Durchmischen, Bot jagt mit Strategie `direkt|hinten|schlagen|hinten_schlagen` (UCB1 auf Punkte +5/−1/−10, −0,05 je Schritt). Bei Kampfbeginn: `7E:11E7`, `7F:F8A1`, Muster, Arten → CSV + `_bilanz.txt`, dann neu laden. Schlag-Strategien drehen vorher mit R+Richtung (Messung `testraum_turn`: Blick, Schritt ja/nein, Gegner gezogen ja/nein).
- Bot-Haken nur mit `LUFIA_TESTRAUM` aktiv (keine Truhen, Heilung, Ausrüstung, Speicherstände; nie zur Treppe; kein Ziel → Schlag auf der Stelle, nach 25 neu laden). Tests: 453 OK.

## Änderung vom 29.11.2026 (Nachtrag 65: Erstschlag-Mechanik aus dem US-Decomp)

- **[US-Decomp]** `field_actor_contact.c`: Kontaktklasse `7F:F8A1` = Spielertabelle[(Spielerblick − Richtung zum Gegner) & 6] + Gegnertabelle[(Richtung − Gegnerblick + 4) & 6]. Spieler: zugewandt 127, seitlich 63, Rücken 0. Gegner: abgewandt 0, seitlich −64, zugewandt −128. Nur wenn Figurenbyte `7E:1291+Slot` Bit 0x10 gesetzt ist, sonst FF (normal) – vermutlich das „Surprise ja/nein“ der Community-Tabelle.
- **[US-Decomp]** `battle_setup_internal.c`: 7F → sicherer Erstschlag, 3F → 50 %, BF → 50 % Überraschung, 80 → sichere Überraschung, alles andere normal. Ergebnis in `7E:11E7` (1/2/3). Nur bei Quelle `7F:F8A3`=0 (Figurenkontakt).
- **[DE]** Beide Tabellen bytegleich im DE-ROM bei 83:B9F8 (US 83:B9F6). `battle_start` protokolliert jetzt `contact=`, `opening=`, `src=` (DE-Beleg steht aus).
- Folgerung: Sicherer Erstschlag nur, wenn wir den Gegner anblicken UND er von uns wegblickt. Seitlich oder wir seitlich: 50 %. Läuft uns ein Gegner von hinten an: sichere Überraschung.
- Lauf 175120: E1 Etage 44 (143 Kämpfe), E2 ab Speicherstand 60 → 63, E3 Etage 60 (127 Kämpfe), E4 ab 60 nach 2 Kämpfen tot (Flucht vor Art 157 dreimal gescheitert). Etage 1–10: 51–65 Kämpfe je Lauf.

## Änderung vom 29.11.2026 (Nachtrag 64: erste DE-Belege, Live-Monitor, Messmodus Zielwahl)

- **DE bestätigt (Lauf 175127):** Formation in zwei RAM-geprüften Tauschen (0/5/2/3 → 5/2/0/3); **Todesrute an Artea** über den Waffenplatz (Etage 22, `accessory_equipped id=3;slot=1;082>07D`). Kämpfe bis Etage 20: 88 (vorher ~100), davon 65 auf Etage 1–10.
- **Live-Monitor:** Knöpfe „Bot Pause / Weiter“ (Absturzgefahr) und „Kampf-Snapshot“ entfernt (auch in der klassischen Ansicht kein Pause-Knopf mehr). Neues Go-Modus-Feld: Checkliste 6 Punkte, Todeswaffen + Fluchheiler (violett), Finisher/Abaddon/Furie (gold). Waffe in den Figurenkarten und Truhen mit Todeswaffe/Fluchheiler/Go-Teil farbig mit „!!“. DE-Namen aus der ROM.
- **Messmodus Zielwahl** (`MEASURE_TARGETS`): jeder Standardangriff protokolliert Zielmarken `7E:1BCB+4k` / `1BB3+4k`, Gegnerplätze mit Art und KP; jeder 3. gegen ≥2 Gegner mit einmal Rechts (`target_probe`). Gruppenheilung protokolliert die Gruppenmarken vor R (`party_target_probe`). Ziel: Zielcursor ↔ Gegner/Figur belegen → gezielte Todeswaffen-Ziele und Wiederbeleben im Kampf.
- Heilzauber-Weg: „Hauptmenü fehlt, Cursor 00 / Raster 0x0“ → erneuter Versuch statt Stopp (Lauf 155310 Etage 46).
- Tests: 450 OK.

## Änderung vom 29.11.2026 (Nachtrag 63: Formation, Todeswaffe anlegen, Versuch „weniger kämpfen“, Etagen-Tafeln, Kampfwahl)

- **Formation** (`lufia_formation.lua`, `AUTO_FORMATION`) [Nutzer, DE-Menü diktiert]: X → Gruppe (Hauptmenü 1:1) → 2×2-Auswahl, A/Ziel/A tauscht. Ziel Dekar, Guy (vorne), Maxim, Artea (hinten). Jeder Tausch am RAM `7E:0A7B`/`0A80` geprüft; Fehler → B, Modul für den Lauf aus (kein Stopp). **Im Spiel noch ungetestet** (Rastergeometrie der Gruppen-Auswahl nur aus der Beschreibung).
- **Todeswaffe anlegen:** Todesrute/Hackebeil → Arteas Waffenplatz über den Ring/Stein-Weg (Rüstung → Figur → „Rüstung“ → Platz 1 → Item), `item_data.WEAPON_WEARER`. Nicht über eine verfluchte Waffe, nicht doppelt. Todesschwert wird bewusst nicht angelegt.
- **Versuch „weniger kämpfen“:** `CLEAR_UNTIL_FLOOR` 20→10, `HUNT_UNTIL_FLOOR` 25→10; darunter jagen nur, wenn die niedrigste Stufe unter `LEVEL_TARGETS` liegt (Tafeln: 10@20, 18@40, 22@43, 29@99; linear), Ereignis `level_behind`. Ausgangswert: 113–172 Kämpfe je Lauf, ~100 bis Etage 20 (Läufe 132756/135838/150306/155310).
- **Etagen-Tafeln** → `AVOID_SPECIES` (Todesrufer 187, Glanzdrachen 162, Golddrachen 163 = wie tödlich) und `CAREFUL_SPECIES` (15 Arten = wie gefährlich).
- **Kampf:** Angriffszauber auf alle nach Elementschwäche gewichtet (Referenz-Schwächen im Datenmodul, `SPELL_ELEMENT`); Figur mit Todeswaffe gegen nur Sofort-Tod-immune Gegner → Angriffszauber auf alle, sonst Blocken. **Offen:** gezielte Zielwahl (Todeswaffe auf anderen Gegner) – Zielcursor ↔ Gegner noch nicht gemessen.
- **Korrektur:** Gegner-Blickrichtung ist bekannt (`7E:0692+Platz`, DE 14.11.), Jagd von hinten (`HUNT_FROM_BEHIND`) existiert.
- Tests: 450 OK.

## Änderung vom 29.11.2026 (Nachtrag 62: Gegner-Vorhersage, STR/BEW-Gewichte, Hydrastein, Hydras jagen)

- **Vorhersage im ersten Wegschritt** (`PREDICT_RELATIVE_ENEMIES`): 0x1E Uhrzeigersinn, 0x0D entgegengesetzt [DE gemessen]; 0x14 Büffel (gleiche Spalte) / 0x15 Eisengolem, Glotzer (gleiche Zeile) stürmen 2 Felder [Community/US]. Bisheriges Feld und vorhergesagtes Feld zählen beide (Gegner bewegen sich oft nicht). Unbewegliche (0x0E, Gigatruhe) unverändert behandelt [Nutzer: evtl. nach Aktivierung beweglich; Tabelle: „Immobile though“].
- **Kerne:** keine Änderung [Nutzer: Fliehen betrifft den Kampf, nicht die Karte].
- **Gewichte** [Nutzer]: Stärke/Angriff und Beweglichkeit 1.0, Verteidigung 0.5 (vorher VER 1.0, BEW 0.5).
- **Hydrastein 0x174 → Artea** (`item_data.PREFERRED_WEARER`), wenn Artea in der Gruppe ist.
- **Hydras farmen** (`HUNT_DROP_TARGETS`): Aquahydra 151 (Etage 53–55) und Powerhydra 152 (58–60) wie Kerne jagen, solange kein Hydrastein da ist (Drop 7,5 % [ref]); tödliche Trupps weiter ausgenommen.
- Tests: 441 OK.
- **Nachtrag [Nutzer, gleicher Tag]:** Todesschwert nur noch 400, Checkliste `todeswaffe` = Todesrute/Hackebeil. Hydra-Farmen auch bei tödlich markiertem Trupp, wenn eine Todeswaffe angelegt ist oder ein handlungsfähiger Kenner von Sturm/Tornado/Frostfee (≥8 MP) lebt (`farm_ready`); dann auch im Kampf keine Flucht (`flee_skipped reason=farm`). Ohne Werkzeug wie bisher.

## Änderung vom 29.11.2026 (Nachtrag 61: Go-Mode-Checkliste, Prioritätswerte, Gegnerzuordnung, Bewegungsmuster)

- **Zaubernamen DE-ROM** (Tabelle ab Datei `0x19FAAB`, gleiche Reihenfolge wie US): u. a. 0x12 Sog (Absorb), 0x14 Furie (Trick, +ANG), 0x1D Helfer (Rally), 0x1F Noddaba (Fry), 0x20 Abaddon (Zap).
- **Checkliste** zusätzlich: `todeswaffe` (eine von drei) und `finisher` (mind. 2 aus Ahnenschwert, Echsenex, Mythenklinge, Gadesklinge, Zenitschwert, Krebsstein, Hydrastein, Gorgonstein, Zauber Abaddon). Kapsel Klasse 4 bleibt vorerst drin.
- **Werte [Nutzer]:** Todeswaffen und Fluchheiler 1000, Finisher 400 (je einmal), Abaddon 400, Furie 150. Ab `priority_item_min`=400: Prioritäts-Umweg (160), Prioritätsbonus, Gegnerkontakt erlaubt wie bei blauen Truhen (nur bei gesunder Gruppe).
- **Gegner EN↔DE [DE-ROM]:** Gegnertabelle Datei `0x1A077F`ff., Reihenfolge = Art-ID (Kobold 18, Motte 76, Skelettor 113, Lavaklotz 167, Ninja 178, Meuchler 179 bestätigt). Datensatz: Name 13 Zeichen, +17 KP, +19 MP, +21 ANG, +23 VER, +25 BEW/2, +26 INT/2, +27 MUT/2, +28 MGR/2, +29 EP, +31 Gold. Referenzseite: 155/161 in allen 9 Werten eindeutig, 6 mit ≥7 Werten, keine Doppelten.
- **Bewegungsmuster [DE gemessen]:** `7E:070A+Platz` = Musterkennzahl der Referenzseite (3886/3886 Feldgegner = Muster eines Gruppenmitglieds). Lauf-Gegenprobe aus Ereignisprotokollen: 0x1E (Skorpion, Waldpilz …) zieht **immer im Uhrzeigersinn** zu unserer Laufrichtung (6718/6718), 0x0D (Troll, Drachoras, Cokatoris) **immer entgegengesetzt** (997/997), 0x0E (Gigatruhe, Geisterschiff) bewegt sich nie (3000 Schritte), 0x13/0x17 nur auf uns zu, 0x0C (Ninja, Meuchler) springt 2 Felder auf uns zu, 0x1B (alle Kerne, Echse) überwiegend weg.
- Neu: `Lua Skripte/lufia_enemy_patterns.lua` (33 Muster, 161 Arten mit `death_immune`/`fast`), Monitor liefert `pattern` je Feldgegner. Noch **keine** Verhaltensänderung des Bots. Generator: `local_audit/externe_quellen_generator/`.
- Tests: 436 OK.

## Änderung vom 29.11.2026 (Nachtrag 60: Community-Quellen, L nach dem Sieg, Todeswaffen, Etage 1–4 ohne Truhen)

- **Quellen:** `Projektübergabe/docs/EXTERNE_QUELLEN.md` (ref.ancientcave.net, Google-Tabelle „Ancient Cave Guide“, Video-Notizen des Nutzers). Beleg-Klasse [Community/US].
- **Ergebnisse halten mit L** statt A (`RESULTS_HOLD_BUTTON='L'`, [Nutzer: klappt auch in DE]); sonst unverändert (min. 90 Frames, Karte plausibel, 20 stabile Frames). Vorher-Lauf 132754/135838/150306: keine Abbrüche durch Kartenmüll, Haltedauer Median ~200 Frames.
- **Todeswaffen** [DE-ROM-Namen, ROM-Fluchbit, Träger aus ROM]: Todesschwert 0x045 (Maxim), Todesrute 0x07D und Hackebeil 0x092 (Selan/Artea/Tia). Priorität 240, solange keine im Besitz (`priority_once`), auch nach der Frühphase gewollt; Checkliste `todeswaffe` (eine beliebige). Nie verfüttert. Fluchheiler übergeht Figuren, die eine Todeswaffe tragen (`KEEP_CURSED_DEFAULT`).
  **Offen:** Anlegen. „Optimal“ legt sie nicht an (ANG 0/20); ein gezielter Waffen-Anlegeschritt fehlt noch.
- **Etage 1–4 keine gewöhnlichen Truhen** (`CHEST_SKIP_UNTIL_FLOOR=4`; Grund `early_skip`): blaue Truhen, fehlende Prioritätszauber/-items und Notfall-Nachschub weiter.
- Tests: 433 OK (neu: Etage-1–4-Sperre, Todeswaffen-Priorität, Fluchheiler schont Todeswaffenträger). Sicherung: `local_audit/stand_vor_L_todeswaffen_20261129/`.

## Änderung vom 29.11.2026 (Nachtrag 59: „Kein Weg zur Treppe“ auf Etage 1 – Untersuchung und Rückfall)

**DE-Befund (Lauf 29.11. 12:36, Episode 3):** Start bei (8,20) direkt neben der Treppe (8,21) (Layout `0815-0815`: Treppe = Startfeld im Kopf; 38 von 829 Etagen so). Nach 2 Truhen und 4 Kämpfen meldete die Wegsuche ab (7,44) keinen Weg mehr (3× `no_path_settle`, dann Stopp). Keine blockierten Schritte, keine gesperrten Kampfkanten im Protokoll.
**Offline nachgestellt** (Etagenabzug vom Etagenanfang, echte `route()` des Bots): Weg von (7,44) 38 Schritte, von (26,40) 47, von (26,28) 35, von (26,16) 35 – die Karte ist durchgängig. Nutzer: In der Ahnenhöhle gibt es immer einen Weg und keine Einbahnstraßen. Ursache also ein Laufzeitzustand, der im Abzug fehlt (gemerkte Sperren, Gegnerabstand, live geänderte Karte oder Neu-Einlesen von Türen/Region) – offen.
**Änderungen:** `route(...,{plain=true})` sucht nur nach Karte/Türen/Region, ohne gemerkte Kantensperren, Kampfkanten und Gegnerabstand; wird genutzt, wenn die normale Suche nichts findet (max. `NO_PATH_PLAIN_STEPS`=40 Schritte je Etage, `no_path_plain_route`). Jede erfolglose Suche schreibt `no_path_diag` (Knoten je Stufe, Kacheln, Türen, Gegner, Sperren, Kartenregion) ins Protokoll; beim ersten Fehlschlag je Etage werden Karte, Kopf und Figuren live gesichert (`…_floor_NN_nopath_*.bin`).
**Offline:** 430 Tests OK. Sicherung: `local_audit/stand_vor_nopath_fix_20261129`.

## Änderung vom 29.11.2026 (Nachtrag 58: A halten nach dem Sieg, Gotteshand, Helfer vs. Champion, Meuchler)

**Deutsche Emulatorbefunde (Lauf 29.11. 11:08, bis Etage 37):** Niederlage gegen 3× Meuchler (Art 179): Gegner zuerst am Zug (`first=0DE7`), Gruppenschaden 0,996, nur eine eigene Zornattacke. Meuchler galten nicht als tödlich (erwarteter Verlust unter der Schwelle) → keine Flucht, kein allout. Feldheilung im Lauf: Helfer (1D) 48×, Champion 13× (Folge der Champion-Mindestbedarf-Regel: kleine Wunden fielen auf Helfer zurück). Nutzer: Maxim trägt zwei verfluchte Items (Stand in Slot 4 gespeichert, Fluchheiler-Test offen).
**Änderungen (Nutzer):**
- Nach dem Sieg (alle Gegner 0 KP, vorher lebende gesehen) hält der Bot A durchgehend, bis die Karte wieder Eingaben annimmt (vor jedem Frame geprüft, max. 900 Frames; `results_hold`). Ersetzt für diesen Fall die alte Regel „kein langer A-Dauerdruck“.
- „Gotteshand“ (ID 0x2D, DE-ROM-Name, ROM-Wert 1): `priority_items` Wert 250 und in `late_items` → wird geöffnet statt Truhenplätze zu blockieren.
- Beim Nachheilen kein Helfer, solange ein Lebender Champion kennt und bezahlen kann (2× Helfer = 20 MP vs. Champion 16 MP für alle).
- `allout_fast`=1,5 in `lufia_battle_control`: gegen schnelle Arten (Tempo-Gedächtnis) alles raushauen, auch wenn sie nicht als tödlich gelten.
**Vorschläge, noch offen (brauchen DE-Menüwege):** im Kampf Gefallene mit Helfer oder Heilsirup beleben (Heilsirup nur bei großem Vorrat oder für Maxim/Artea mit MP-Bedarf); auf niedrigen Etagen gegen Einzelgegner Sog für Maxim und Artea, Dekar und Guy blocken.
**Offline:** 430 Tests OK (neu: allout gegen schnelle Arten, kein Helfer bei bezahlbarem Champion, Gotteshand). Sicherung: `local_audit/stand_vor_kampfende_gotteshand_20261129`.
**GitHub:** Repository vorbereitet (README EN/DE, Titelbilder, zweisprachige Grafiken, MIT, Freigabeliste `.gitignore`); noch nicht hochgeladen.

## Änderung vom 29.11.2026 (Nachtrag 57: Fehler Speicherstand behoben)

**Deutsche Emulatorbefunde (Lauf 28.11. 23:04, aus Endlos-Stand):** bis Etage 50; Ninja-Trupps auf Etage 45 und 46 ohne Flucht bekämpft (`flee_skipped reason=fast;tiles=1.82/1.80`) und überstanden. Protokoll endet 23:55 auf Etage 50 ohne Laufende (kein `episode_end`, kein Eintrag in `lauf_uebersicht.csv`) – Ursache offen (Emulator geschlossen?). **Kein Speicherstand auf Etage 40/50**: `checkpoint_maybe` griff auf `monitor_module` zu, das in der Datei erst weiter unten als lokale Variable definiert wird → Fehler, von `pcall` still verschluckt.
**Korrektur:** Zustand über `state.decode` (gesetzt direkt nach `monitor_module`); Fehler beim Speichern erscheinen jetzt als `checkpoint_failed error=…` und in der Konsole. Neuer Test `tests/test_checkpoint.py` (Speichern einmal je Stufe mit Begleitdatei, Auslassen bei Gefallenen/niedrigen KP und Zwischenetagen, kein `monitor_module` in der Funktion).
**Offline:** 427 Tests OK. Sicherung: `local_audit/stand_vor_speicherstand_fix_20261129`.

## Änderung vom 28.11.2026 (Nachtrag 56: Speicherstände in der Tiefe)

**Nutzer:** ab Etage 40 alle 10 Etagen speichern, jeder zweite Lauf startet von dort, unbegrenzt oft.
**Bot:** `checkpoint_maybe` beim ersten Erreichen von Etage 40/50/60/… am Etagenanfang (nach Headerwechsel bzw. Treppe, Karte bereit): nur wenn alle leben und KP ≥ `CHECKPOINT_MIN_HP`=60 %. Datei `BizHawk/SNES/State/Lufia (Germany).Etage<N>.State` (+ `.prev`, + `.txt` mit floor, floor_raw, Zeit, KP, Kapsel, Checkliste). Ereignisse `checkpoint_saved` / `checkpoint_skipped` / `checkpoint_failed`.
**Runner:** `CHECKPOINT_EVERY_OTHER` – gerade Episoden laden den tiefsten vorhandenen Stand (`savestate.load`), Zufallspause (`START_PAUSE`), warten bis Rohwert = gespeicherter floor_raw und Karte bereit; sonst normaler Einstieg. Quelle in Konsole/Bilanz `etage<N>`. Niederlage danach: Rückweg wie gewohnt, nächster Lauf normal.
**Offline:** 424 Tests OK (neu: jeder zweite Lauf vom Stand, ohne Stand normal). Sicherung: `local_audit/stand_vor_speicherstand_tiefe_20261128`.
**Offen (DE):** ob Kämpfe/Etagen nach dem Laden desselben Stands verschieden verlaufen (Zufallspause); `savestate.save` aus dem Bot heraus.

## Änderung vom 28.11.2026 (Nachtrag 55: Gegnertempo, schnelle tödliche Trupps nicht fliehen, Kapselgewichte)

**Deutsche Emulatorbefunde (Gegnertempo, Auswertung aller 162 `run_*_events.csv`):** Kontakt-Slot = aktiver Feldgegner höchstens 1 Feld neben uns bei `battle_start`, Art aus dem folgenden `battle_summary` (nur reine Trupps); Bewegung des Slots zwischen zwei eigenen Schritten (≤ 40 Frames, Sprünge > 4 Felder verworfen). Felder je Bewegung: **Ninja (178) 1,81** (57 Bewegungen), **Meuchler (179) 1,84** (88); alle anderen ≤ ~1,3 (meist 1,0). Ninja bewegt sich bei 36 % unserer Schritte (0,65 Felder je eigenem Schritt). Weitere Befunde: Basuk erreichte Klasse 3 (Heilung gesamt ~930, kaum Schaden). Nutzer-Vermutung: Startbeutel ohne blaue Items liegt am GIFT-Modus.
**Änderungen (Nutzer):** Tempo-Gedächtnis `Lufia_RAM_Lab/gegner_tempo.txt` (art;bewegungen;felder;name; Startwerte aus der Auswertung, lernt bei jedem eigenen Schritt weiter, gespeichert je Etagenwechsel). Tödlicher Trupp mit Tempo ≥ `FAST_ENEMY_TILES`=1,5 (mind. `FAST_ENEMY_MIN`=20 Bewegungen) → keine Flucht (`flee_skipped reason=fast;tiles=…`), Kampf mit allem (allout aus Nachtrag 54). Langsame tödliche Trupps: Flucht wie bisher. Kapselgewichte: Fran 40, alle anderen je 10.
**Offline:** 422 Tests OK (Tempo-Logik ohne eigenen Test; Bot lädt in den Szenentests). Sicherung: `local_audit/stand_vor_gegnertempo_20261128`. Auswerteskript: Scratchpad `enemy_speed.py` (nicht im Projekt).

## Änderung vom 28.11.2026 (Nachtrag 54: Ninja-Niederlage Etage 44 – Fehlerkorrektur und „alles raushauen“)

**Deutsche Emulatorbefunde (Sitzung 20:44, Lauf 1 aus Endlos-Stand Gen. 1):** Etage 44, Trupp 3× Art 178 „Ninja“ (Gedächtnis: erwarteter Verlust 0,54). Kampf 1: Flucht, Gruppe verliert 42 %. Rückzug 4 Schritte, der Trupp läuft hinterher; Heilmenü gesperrt, aber das **Kapselmenü** öffnete → Kampf 2 mit ~35 % KP, Gegner handeln zuerst (`first=0DE7`), zwei Figuren fallen vor dem ersten eigenen Zug; außerdem `flee_skipped reason=stuck`, obwohl der Rückzug 4 Schritte machte → Niederlage. Rückweg danach bestätigt, Endlos-Stand Gen. 2 gespeichert, Lauf 2 begann zu Fuß (kein F9). Startbeutel beider Läufe nur `2:10`, keine Ausrüstung → blaue Items sind beim Höhleneintritt nicht im Beutel (offen: bleiben sie außerhalb der Höhle?).
**Korrekturen:** (1) „nicht erneut fliehen“ nur noch, wenn der Rückzug 0 Schritte machte (`last_flee.moved`). (2) Kein Feldmenü (Heilen **und** Kapsel), solange ein aktiver Feldgegner höchstens 1 Feld entfernt steht – allgemein, nicht nur nach einer Flucht (`heal_blocked reason=enemy_adjacent`).
**Alles raushauen (Nutzer):** `lufia_battle_control` `allout_loss=0.30`: gegen Trupps mit erwartetem Verlust ≥ 0,30 wirkt der Hauptzauberer den stärksten bezahlbaren Angriffszauber auf alle (Heilreserve bleibt; `battle_plan … allout=1`); Heilen auf alle und Zornattacken wie bisher (Zorn gegen gefährliche Trupps war schon aktiv).
**Offline:** 422 Tests OK (neu: allout gegen Ninja, kein allout gegen harmlosen Trupp). Sicherung: `local_audit/stand_vor_ninja_fix_20261128`.

## Änderung vom 28.11.2026 (Nachtrag 53: Jagd am Weg, Checkliste; Befund Kapselklassen)

**Deutsche Emulatorbefunde (Kapsel):** Klasse 2 und 3 werden erreicht – Lauf 27.11. 23:37 (Fran): Klasse 2 auf Etage 15, Klasse 3 bis Etage 58; Lauf 28.11. 11:36 (Gordo): Klasse 2 auf Etage 18, Klasse 3 bis Etage 42. Appetit nach der Entwicklung 4 bzw. 8 → Rücksetzregel der US-Decomp (0/4/8) im DE-Spiel bestätigt.
**Jagd am Weg (Plan Schritt 5, Nutzerfreigabe):** Solange ein Truhenziel besteht, jagt der Bot normale Gegner nur, wenn Weg zum Gegner + Gegner→Truhe höchstens `HUNT_ON_WAY_EXTRA`=8 Schritte länger ist als der direkte Truhenweg (`hunt_target … on_way=<Umweg>`). Ohne Truhenziel wie bisher (Räummodus bis Etage 20: nächster Gegner zuerst). Klötze (Cores) unverändert. Hysterese: das bisherige Jagdziel gilt beim Vergleich `HUNT_STICKY`=3 Schritte näher.
**Checkliste (Nutzer):** `checklist` in `lufia_loot_values.lua`: Dekarschwert (0x054), Heilzauber Stronger/Champion, Belebezauber Rally/Valor [Annahme: Strong zählt nicht], aktives Kapselmonster Klasse 4. Erfüllt → `collection_ready` → Truhen nur noch „Zügig absteigen“. Stand je Etagenwechsel bei Änderung als `checklist complete=…` (Konsole `CHECKLISTE`).
**Idee Nutzer (noch nicht umgesetzt):** ab Etage 65 bzw. bei voller Checkliste Treppensprinter-Modus (keine Kämpfe/Truhen, nur zur Treppe bis zum Boss, Etage 99/100 offen).
**Offline:** 420 Tests OK (neu: Jagd am Weg, Jagdziel-Hysterese, Checkliste). Sicherung: `local_audit/stand_vor_jagd_am_weg_20261128`.

## Änderung vom 28.11.2026 (Nachtrag 52: Korrektur – kein Heilmenü neben dem Gegner nach Flucht)

**Nutzer:** Das Heilmenü kostet Zeit; steht die Gruppe nach einer Flucht direkt neben dem Gegner, beginnt beim Zurückkehren auf die Karte derselbe Kampf erneut. Die Vollheilung vor dem Kampf aus Nachtrag 51 (`full_heal_before_fight`) ist deshalb **entfernt**. Neu: Steht der Bot noch auf dem Feld nach dem Rückzug und ein aktiver Feldgegner ist höchstens 1 Feld entfernt, wird im Feld gar nicht geheilt (`heal_blocked reason=enemy_adjacent_after_flee`). „Nicht erneut fliehen, wenn kein Wegkommen“ bleibt. Heilung im Kampf ist davon nicht betroffen.
**Offline:** 417 Tests OK.

## Änderung vom 28.11.2026 (Nachtrag 51: Flucht ohne Ausweg, Vollheilung davor, Truhen-Rundtour)

**Flucht ohne Ausweg (Nutzer: Punkte 1+2; Punkt 3 „Feld sperren“ abgelehnt, oft kein anderer Weg):** Nach jeder Flucht merkt sich der Bot die Position nach dem Rückzug (`state.last_flee`). Kommt der nächste Kampf auf derselben Etage höchstens 1 Feld davon entfernt, flieht er nicht noch einmal (`flee_skipped reason=stuck`), sondern kämpft. Macht der Rückzug 0 Schritte, heilt er vor dem nächsten Kampf voll (`full_heal_before_fight`; Zauberplanung mit top_off_below/skip_above 1.01 und ohne Champion-Mindestbedarf), bis der nächste Kampf beginnt.
**Navigationsmessung, erste Daten (Lauf 113656, Etagen 1–22, 117 Kämpfe):** 4006 Schritte; Truhe 1437, Jagd 1839 (46 %), Treppe 730. Gute Truhen-Reihenfolge (`tour`) zusammen 1906 → Truhe+Treppe-Schritte 1,14× der Tour, gesamt 2,10×; einzelne Etagen 1,5–2,0× (1, 6, 7, 10, 21). Jagd: 135 Zielwechsel bei 117 Kämpfen, Ø 15,7 Schritte je Kampf.
**Truhen-Rundtour (Plan Schritt 3/4):** `lufia_loot`: Wird ein neues Truhenziel gebraucht (Etagenanfang, Truhe offen/aufgegeben, Ziel unzulässig), wählt `M.tour_first` die erste Truhe einer Rundtour über alle zulässigen Truhen (Start = Position, Ende = Treppe; nächster Nachbar + 2-opt, echte Wegstrecken). Ein laufendes gültiges Ziel wird nie überschrieben (Pendelschutz). Abschaltbar: `tour=false` in `lufia_loot_values.lua`. „Truhe am Weg“ bleibt zusätzlich aktiv.
**Offline:** 417 Tests OK (neu: Vollheilung erzwungen, Tour wählt nahe Truhe zuerst, Tour überschreibt kein Ziel; 2 alte Pickup-Tests laufen mit `tour=false`). Sicherung: `local_audit/stand_vor_flucht_festgesteckt_20261128` (vor allen drei Änderungen).
**Offen (DE):** Wirkung der Tour über `nav_floor` (Verhältnis Truhe+Treppe zu `tour` sollte sinken); Jagd als nächster großer Posten (Plan Schritt 5: Gegner nur als Gelegenheit nah am Weg).

## Änderung vom 28.11.2026 (Nachtrag 50: Lab-Ordner komprimiert; Befund Gigatruhe-Schleife)

**Lab-Ordner (Nutzerfreigabe, nichts ersatzlos gelöscht):** 18.601 Dateien / 3,97 GB (Zeitstempel bis 25.11.) in 167 geprüfte ZIPs unter `Lufia_RAM_Lab/archiv/` (127 MB): Mitschnitte je Kalenderwoche, Etagen-Abzüge je Lauf, `rl/session_*` je Sitzung, Lernrekorder. Lab-Ordner jetzt 5.201 Dateien / 1,2 GB. Erklärung: `archiv/LIESMICH.txt`. Die Etagen-Abzüge von 7 Läufen, die Tests lesen, wurden danach wieder entpackt (erst übersehen: 1 Fehler + 12 übersprungene Tests); 414 Tests OK. `analyze_survival_run.py` braucht für seinen Standard-Mitschnitt (11.11.) vorher `archiv/monitor_trace_2026_KW46.zip`.
**DE-Befund Gigatruhe (Lauf 27.11. 22:28, Etage 29, Pos. 33,27):** Art 172 gilt als tödlich (loss 0,20; 7/10 Niederlagen) → sofort Flucht; `flee_retreat steps=0` (Gegner bewegt sich nicht, Ausweichrichtungen offenbar Wand), nächster Schritt löst den Kampf erneut aus. 3x Flucht (1000→566 KP), dann `FLEE_MAX_PER_FLOOR` → Kampf gewonnen mit 300/1009 KP. Vorschlag (wartet auf Freigabe): kein zweites Fliehen, wenn kein Wegkommen; vorher voll heilen; Feld + Nachbarn eines stehenden Gegners nach Flucht für die Etage sperren.

## Änderung vom 28.11.2026 (Nachtrag 49: Endlos-Modus, Startstand, Laufbilanz, Navigationsmessung)

**Deutsche Emulatorbefunde (Kapselbilanz, Läufe 27.11. 23:37 Ep. 2 und 28.11. 10:09):** Handelnder `0x10` kommt vor (48/125 bzw. 27/59 Kämpfe) und ist die Kapsel – Basuk-Heilungen (179–208 KP) erscheinen genau dort. Fran Stufe 1: Ø 13,8 Schaden je Kampf (7,7 %), Stufe 2: Ø 26,8 (6,0 %), keine Flächentreffer; Basuk Stufe 1: Ø 1,3, Heilung 179. Figuren: `01/02/04/08` = ein Bit je Gruppenplatz [Hypothese Bit=Platz; Heilung fast nur unter 01 = Platz 0]. Nutzer: Kapsel handelt meist nach der Gruppe; Fläche/Heilung/Beleben erst auf höheren Stufen.

**Endlos-Modus (Nutzer):** `ENDLESS=true` in `lufia_rl_episoden.lua`. Nach jedem kompletten Lauf (Niederlage + bestätigter Rückweg, Gruppe am Slot-9-Punkt vor den Schritten nach oben) speichert der Runner per `savestate.save` in eine eigene Datei `BizHawk/SNES/State/Lufia (Germany).Endlos.State` (alle Slots 0–9 belegt; vorheriger Stand als `.prev`, Begleitdatei `.txt` mit Generation/Punkt/Zeit). Jeder spätere Ladevorgang (Bot-Fehler, Rückweg gescheitert, neuer Skriptstart) lädt diesen Stand statt Slot 9 – nur wenn Karte/Position = gespeicherter Punkt, sonst Slot 9. Serie ohne Grenze.
**Laufbilanz:** `Lufia_RAM_Lab/endlos_bilanz.csv`, eine Zeile je Lauf über Sitzungen: Sitzung, Episode, Serie, Quelle (slot9/endlos/zu_fuss), Generation, Status (`gezaehlt` = Niederlage + Rückweg oder letzter Lauf; `verworfen` = Bot-Fehler/Rückweg gescheitert → Fortschritt wird durch Neuladen verworfen; `abgebrochen` = manuell), Etage, Grund, Startbeutel, Startgruppe (id@Stufe[Ausrüstung]), Startkapsel, letzte Kapselbilanz. `episode_start` trägt `start_state`. Python meldet `endless_saved`.
**Navigationsmessung (Schritt 1, nur messen):** `nav_floor` je Etage: Schritte gesamt und je Ziel-Art (chest/hunt/stairs/heal), Truhen-/Jagdzielwechsel, Kämpfe, Truhen geöffnet/geplant, liegen gelassen, `tour` = gute Reihenfolge (nächster Nachbar + 2-opt, echte Wegstrecken) über die geöffneten Truhen Start→Truhen→Treppe, `direct` = Start→Treppe. Konsole `WEG …`.
**Offline:** 414 Tests OK (neu: 5 Endlos/Bilanz, 2 Navigationsmessung). Sicherung: `local_audit/stand_vor_endlos_navmessung_20261128`.
**Offen (DE):** `savestate.save/load` mit Dateipfad in BizHawk ungeprüft; Laufzeit der Messung je Etage (Zeitposten `weg_messung` in `perf_floor`).

## Änderung vom 27.11.2026 (Nachtrag 48: Schaden/Heilung je Handelndem, Kapselbilanz)

**DE-Befund (Nutzer):** Kapselwechsel klappt – Start 1 auf Avor gewechselt, Start 2 Fran behalten.
**Änderung (nur lesen):** `lufia_battle_log` ordnet Gegner-KP-Verlust, Heilung und Belebung dem Handelnden der Zugwarteschlange zu (nur Fenster mit genau einem eigenen Handelnden, kein Gegner; Kapsel = 0x10 [US-Decomp, DE ungemessen]). `battle_summary` neu: `by_actor=Code:Schaden:Aktionen:Fläche:Heilung:Belebt:Max`, `unattributed`, `capsule=id:Klasse`. Laufbilanz je id:Klasse (`capsule_stats`, Konsole `KAPSEL-BILANZ <Name>`) bei jedem Etagenwechsel und am Laufende: Kämpfe, Schaden, Ø je Kampf, Anteil am Gesamtschaden, Aktionen, Flächentreffer, Heilung, Belebungen, Max-Treffer, Ø-Etage. Fluchten zählen nicht.
**Offline:** 1 neuer Test. Sicherung: `local_audit/stand_vor_kapselschaden_20261127`.
**Offen (DE):** ob 0x10 im deutschen Spiel wirklich die Kapsel ist (erkennbar, wenn Code 10 in `by_actor` auftaucht); Codes der Figuren (Test nimmt 0x01 = Maxim an).

## Änderung vom 27.11.2026 (Nachtrag 47: Kapselmonster je Lauf auslosen)

**Deutsche Emulatorbefunde (Sitzung 222834):** Lauf 1 (F9) bis Etage 30; Lauf 2 startete zu Fuß (`walk_back ok`, 00F0:3:7 → 00F0:13:10), blaue Items blieben. Beim neuen Einstieg war das Kapselmonster id 0 (Avor, Stufe 1) statt id 5 (Fran) – zurückgesetzt.
**Nutzerangaben:** Menü X, 2x Runter (KAPSEL), A → „Futter / Weiter / Name“ (DE-Log: cursor=06, Raster 3x1). Weiter = wechseln; Auswahl von links nach rechts Avor, Basuk, Craos, Dulan, Erik, Fran, Gordo (= id 0..6, passt zu Fran=5/Avor=0). Cursor startet auf dem aktiven; A oder B bestätigt, B zurück, B Karte. Die Spalte Futter/Weiter wird gemerkt.
**Änderung:** `CAPSULE_RANDOM_PICK` (Fran 25, Basuk 25, übrige je 10) – zu Beginn jedes Laufs ausgelost (`capsule_pick`), beim ersten Kapselbesuch gewechselt (`capsule_switch_screen`, `capsule_switched`/`capsule_switch_fault`); Erfolg nur, wenn 7E:11A3 = Ziel. Futtern stellt die gemerkte Spalte jetzt vor A auf „Futter“ zurück.
**Offline:** Simulator auf DE-Raster 3x1 umgestellt; 2 neue Tests. Sicherung: `local_audit/stand_vor_kapselwahl_20261127`.
**Offen (DE):** Menüwerte im Auswahlbild (wird mit `capsule_switch_screen` protokolliert); ob nach dem Bestätigen ein Text kommt.

## Änderung vom 27.11.2026 (Nachtrag 46: Champion auf alle, Treppe beim Jagen, Futterplan, blaue Items)

**Deutsche Emulatorbefunde (Lauf 222834, bis Etage 29 beobachtet):**
- Kapselfutter wirkt: Peitsche 300 → 1/1, Federweste 1000 → 2/2, Steinpanzer 4850 → 2/2, Reitpeitsche 13000 → 4/4 (vorhergesagt/erhalten). Damit ist die Balkenregel (US-Decomp) für DE bestätigt; `marked=2*Platz` auch bei Platz 16 (gescrollt) bestätigt. Appetit 0→4→7, nach Reitpeitsche (Stufe 11) aber 7→7 statt 11: **offen**.
- Champion (1B, 16 MP) wurde auf Etage 12–18 fast nur einzeln zum Nachheilen gezaubert.
- Etagen 8, 10, 15: letzter Jagdschritt endete genau auf der Treppe (Etage verlassen, Truhen offen).

**Änderungen (Nutzerfreigabe):**
- `lufia_field_spells`: `champion_all` – Champion immer auf alle (einzeln nur im Notfall, wenn „auf alle“ nicht geht). Beim Nachheilen nur, wenn ≥25 % der Gruppen-KP fehlen oder ein Lebender <60 % hat (`champion_topoff_min/_member`).
- `choose_hunt`: Jagdwege, die die Treppe betreten (Gegner-, Nachbar- oder Dahinter-Feld), werden verworfen.
- `lufia_capsule_feed`: Futterplan (`plan=true`) – frei: Wunsch, Zauberfrucht, Futter genau auf Appetithöhe; teureres Futter zurückhalten (`capsule_hold`), bis Leiste + alles Zurückgehaltene (aufsteigend simuliert) 32 erreicht, dann füttern (`reason=evolve`).
- Blaue Items nie verfüttern (auch nicht als Wunsch): im Lauf aus blauer Truhe erhalten oder beim Botstart im Beutel (`capsule_protected_start`).

**Offline:** 405 Tests OK (neu: Champion auf alle, Treppe beim Jagen, Futterplan halten/frei, blaue Items). Sicherung: `local_audit/stand_vor_heilen_treppe_futterplan_20261127`.
**Offen (DE):** Champion-Gruppenheilmenge; ob Appetit nach Entwicklung wirklich zurückfällt; ob der Plan auf hohen Etagen zu lange zurückhält.

## Änderung vom 27.11.2026 (Nachtrag 45: Rückweg korrigiert, Übungsmodus; Befund Kapselfutter)

**Deutsche Emulatorbefunde (Sitzung 27.11. 20:37):**
- Episode 1 bis Etage 27 (Gruppe besiegt). Auf Etage 25 fielen drei Mitglieder, darunter Maxim (einziger Belebungszauber); Belebungs-Items waren seit Etage 24 aufgebraucht. Guy ging allein weiter und fiel auf Etage 27.
- Rückweg: Warten auf den Ausgangsteleporter klappte; 5x Unten und 3x A ebenfalls; der nächste Unten-Schritt bei (3,12) bewegte nichts.
- Kapselfutter: Im Futtermenü steht an 0x0A06 der Wunsch, nicht das Item unter dem Cursor (blieb 168 bei 4 Zeilen Cursorweg, sprang nach dem Füttern auf den neuen Wunsch). Darum scheiterte jedes Nicht-Wunsch-Futter an `capsule_record_mismatch`; nach 3 Fehlern war das Füttern für den Lauf aus (auch Wünsche). Erste Messung der Regel: Wunsch Peitsche (Wert 300) gab +3 Balken wie vorhergesagt. **Behoben (27.11., Nutzerfreigabe):** Wunsch weiter mit record_id-Prüfung; anderes Futter (auch Zauberfrucht, die vorher aus demselben Grund nie durchkam) prüft den Beutelplatz unter dem Cursor und nach dem ersten A `marked==2*Platz` ([DE] Peitsche Platz 4 → marked=8; bei gescrollter Liste noch ungeprüft). Fehler dabei zählen getrennt (`nonwish_faults`); nach 2 nur noch Wunsch-Füttern (`nonwish_off`), das Füttern bleibt an.

**Änderung (Nutzerangabe, mit Sonderskript im DE-Spiel bestätigt: Ende 00F0:13:10 = Slot-9-Punkt):** `RETURN_ROUTE` = 5x Unten, zur Person hinwenden (`face`, 6. Unten bewegt nicht), 0,5 s, A, 3 s, A, 2 s, A, 5x Unten, 10x Rechts, 3x Oben, 3x A (nach 2 A lief das Gespräch noch), 4x Oben. Neue Schritte `wait`, `face`.
**Sonderskript:** `Lua Skripte/lufia_rueckweg_test.lua` (in der BizHawk-Lua-Konsole öffnen): lädt Slot 1 (Nutzer: Stand auf dem Ausgangsteleporter), geht nur die Route und meldet die Position je Abschnitt. Danach läuft der nächste Lauf im Episodenbetrieb wie nach Slot 9 mit den Schritten nach oben weiter.
**Offline:** Rückweg-Tests auf die neue Route angepasst, OK. Sicherung: `local_audit/stand_vor_rueckweg_neu_20261127`.
**Offen (DE):** Rückweg im echten Serienbetrieb nach einer Niederlage; `marked` bei Futter auf gescrollten Plätzen (>5); Balken bei Nicht-Wunsch-Futter; Appetit 0x11A6.

## Änderung vom 27.11.2026 (Nachtrag 44: Kapselmonster mit überzähligem Futter hochziehen)

- **Fütter-Regel [US-Decomp `capsule_feed_actions.c`/`capsule_feeding.c`; Tabellen in der DE-ROM über die Codestellen gefunden, je 1–2 Verweise]:**
  - Item-Wert = Record-Bytes 5–6 (Preis). Unter 200 wird nichts angenommen. Stufe 0–15 über die Schwellen `8E:E47C` (499, 599, 699, 999, 1999, …, 31999, 65535).
  - Balken `8E:E4A0`: Klasse 1: 1/2/4/8, Klasse 2: 0/1/2/4, Klasse 3: 0/0/1/2, Klasse 4: 0 (je Stufen-Viertel <1000 / 1000–4999 / 5000–19999 / ≥20000). Wunsch ×3, Zauberfrucht 8, voll bei 32.
  - Appetit `7E:11A6+id` (bisher als `stored_form` geführt) = Stufe des letzten angenommenen Futters. Futter mit kleinerer Stufe wird verbraucht, bringt nichts und senkt den Appetit um 1. Nach Klassenwechsel Appetit 0/4/8.
  - Wunschlisten je Appetitstufe ab `B5:FD17`. Stufe 0 = die 12 bekannten Billig-Wünsche.
  - Passt zu DE-Messungen: billiger Wunsch +3; der Appetit blieb immer 0.
- **Umsetzung [Nutzer 27.11.: „alles außer angelegter Ausrüstung ist Futter“]:**
  - `lufia_capsule_feed.lua` `choose_food`: Futter ist alles im Beutel außer den eigenen Vorräten (2–9, 0x0A, 0x2C, 0x11–0x16) und der Zauberfrucht (die kommt weiterhin zuerst). Nur Stufe ≥ Appetit und Balken > 0. Wunsch zuerst, sonst aufsteigend nach Stufe/Wert.
  - Bis zu 8 Fütterungen je Prüfung, je ein Menübesuch, aber erst wenn „Optimal“ gelaufen ist (`equipment.pending` leer).
  - Kontrolle: vorhergesagte gegen tatsächliche Balken (`capsule_fed predicted=…;gained=…`). Zweimal 0 statt der Vorhersage → zurück zu reinem Wunsch-Füttern (`surplus_off`).
  - `lufia_item_data.lua`: `value`, `feed_word`, `parse_capsule_food` (mit Fingerabdruck), `food_tier`, `food_bars`.
  - Truhen nach Etage 20: Ausrüstung, die noch Balken bringt, ist „gewollt“ (`loot_values.capsule_food`).
- **Offen / im DE-Spiel ungeprüft:** Appetit-Adresse, Balken bei Nicht-Wunsch-Futter, Ablauf der Verwandlung (Schließen mit bis zu 20× B).
- Tests: 6 neue (5 Kapsel, 1 Truhen), gesamt 398 OK. Sicherung: `local_audit/stand_vor_kapselfutter_20261127`.

## Änderung vom 26.11.2026 (Nachtrag 43: Verfluchte Ausrüstung, Fluchheiler, tödlicher Trupp im einzigen Gang)

- **Auswertung [DE-Logs, DE-ROM offline gelesen]:**
  - 22 von 144 Läufen trugen ein verfluchtes Teil: Amokklinge 76 (12 Läufe, Figur 5/2), Todespanzer 210 (7, Maxim), Reflektor 267 (5, Maxim).
  - Angelegt hat sie die Spielfunktion „Optimal“; die eigene Ring/Juwel-Wahl schließt Verfluchtes aus.
  - Rekordlauf Etage 65 trug ab Etage 50 den Reflektor. Kein Nachteil in den Etagenzahlen messbar (verzerrt).
- **ROM [DE gelesen]:** Fluchbit = Itemrecord Byte 0 Bit 3. 12 Teile; jedes (außer Fluchbogen 162) hat ein gleichnamiges normales Gegenstück mit ID+1, meist mit IP-Fähigkeit und teils höheren Werten (Glücksdegen 0 → ATP 290).
- **Fluchheiler 0x2C [Nutzer: Menüweg wie Trank, nur Figur wählen – im DE-Spiel ungeprüft]:**
  - `lufia_healing.lua` Modus `curse`: Ziel = lebende Figur mit verfluchtem Teil; Prüfung: genau 1 Fluchheiler verbraucht, KP/MP/Status unverändert, beim Ziel weniger verfluchte Teile, andere Figuren unverändert.
  - Bot: `AUTO_CURSE_LIFT`, nur wenn die ROM 0x2C „Fluchheiler“ nennt; Fluchliste aus dem ROM-Fluchbit. Nach Erfolg `equipment.pending` → „Optimal“ erneut. Fehler beenden den Lauf nicht (wie Stat-Items).
- **Toedlicher Trupp im einzigen Gang [DE, Lauf 134433 Etage 31]:**
  - 14x `deadly_avoid` am selben Trupp, dann Schleifenschutz-Abbruch.
  - Neu: `DEADLY_GUARD_PER_GROUP=5` – nach 5 Ausweich-Versuchen am selben Trupp (je Etage) wird er nicht mehr gemieden; Ereignis `deadly_accept`.
  - Flucht im Kampf gibt es im Bot noch nicht (offen, Nutzer fragen).
- Tests: 3 neue Fluchheiler-Tests in `test_healing.py`, gesamt 389 OK. Sicherung: `local_audit/stand_vor_fluchheiler_20261126`.

- **Flucht vor tödlichen Trupps [Nutzer; im DE-Spiel ungeprüft, kein Offline-Kampftest]:**
  - `FLEE_DEADLY`: Ist ein Trupp im Kampf laut Gedächtnis tödlich (gleiche Regel wie im Feld), flieht der Bot.
  - Runde 1 im Startmenü: Unten halten + A. Ab Runde 2 nur am Befehlsrad der ersten Figur (Schritt `1BE8`=0): B, dann Unten halten + A.
  - Höchstens `FLEE_MAX_TRIES`=3 Versuche je Kampf, `FLEE_MAX_PER_FLOOR`=4 Fluchten je Etage, danach Kampf.
  - Ereignisse `flee_decision`, `flee_attempt`, `flee_skipped`, `flee_failed`, `battle_end fled;result=` (7F:F8A2, US-Quelle: 2 = Flucht).
  - Fluchten zählen nicht ins Gefahrengedächtnis (`lufia_battle_log.lua`).
- **Flucht, Korrektur nach DE-Lauf 173118 Etage 39 (3x Hysterior, Gegner schneller):**
  - Befund [DE]: Die Flucht gelang in allen 7 Kämpfen (dealt=0, Trupp blieb, einmal result=2), dauerte aber ~1000 Frames. Der Bot wartete nur 210 Frames, meldete „Flucht misslungen“ und buchte 5 Fluchten als normale Kämpfe (Hysterior-Gedächtnis dadurch verdünnt).
  - Danach heilte er auf der Stelle und lief sofort wieder in den Trupp, bis „Mehrfacher Kampf an derselben Kante“ stoppte.
  - Neu: auf Kampfende oder neues Befehlsrad warten (`FLEE_RESOLVE_MAX`=2400); `7F:F8A2`=2 am Kampfende gilt als Flucht.
  - Neu [Nutzer]: nach der Flucht bis zu 4 Schritte weg vom nächsten Trupp, erst dann heilen (`flee_retreat`). Fluchtkontakte zählen nicht für `ATTACK_MAX_SAME_EDGE`. `FLEE_MAX_PER_FLOOR`=3, danach Kampf.
- **Läufe in Folge [Nutzer; Rückweg im DE-Spiel ungeprüft]:**
  - `lufia_rl_episoden.lua` `CHAIN_RUNS=3`: Nach „Gruppe besiegt“ läuft der Bot vom Ausgangsteleporter zum Slot-9-Punkt (5 Unten, 3 A, 5 Unten, 10 Rechts, 4 Oben, 2 A, 4 Oben) und betritt die Höhle ohne Laden.
  - Endet der Weg nicht exakt am Slot-9-Punkt (Karte und Position), bei Bot-Fehlern und nach 3 Läufen wird Slot 9 geladen.
  - Blaue Gegenstände liegen dann im Beutel; „Optimal“ läuft auf Etage 1.
- Tests gesamt 391 OK (2 neue Serientests). Sicherung: `local_audit/stand_vor_flucht_und_serie_20261126`.

## Änderung vom 26.11.2026 (Nachtrag 42: Bot-Fehler, Umweg um tödliche Trupps, Treppenpause)

**Auswertung der letzten 10 Läufe [DE]:** 4 endeten durch Bot-Fehler (Etage 50, 38, 39, 33), 3 durch frühe Tode ohne Heilzauber auf der Jagd (13, 13, 15), 3 durch starke Gegner (30 Gigatruhe, 29 Piranos, 65 Glotzer mit Sofort-Tod). Die Läufe 180510 und 191845 waren Kampf für Kampf identisch (gleicher Spielstand).

**Behoben:**
- **„Karte nach Unterbrechung nicht bereit“ (093619 Etage 38, 182202 Etage 33):** Der Schwung beim Ausweichen traf den tödlichen Trupp direkt neben Maxim, und der Kampf begann während des Kartenwartens.
  - `await_map_ready` bricht bei Kampf sofort ab. `map_ready_or_fight` führt den Kampf und wartet erneut (an allen Wartestellen nach Versorgung, Kapsel, Optimal, Wegprüfung, Truhe).
  - Kein Schwung mehr, wenn der Trupp direkt neben Maxim steht. [Nutzer-Korrektur: Beim Schwingen bleibt Maxim stehen, die Gegner bewegen sich; ein Gegner kann dabei selbst auf Maxim zulaufen und den Kampf auslösen. Meine erste Deutung „Schwung trifft den Gegner“ war wohl falsch.]
- **„Versorgung kontrolliert gestoppt: battle_interrupted“ (200224 Etage 39):** Der Controller bleibt an, der Kampf wird geführt, dann geht es weiter (`recovery_battle_interrupted`).
- **Umweg um tödliche Trupps [Nutzer: Ausweichen/Schwingen/Hindurch bleibt richtig, Umweg wäre besser]:**
  - Treppenwege direkt neben einem tödlichen Trupp bekommen +60 Schritte (`DEADLY_ROUTE_PENALTY`); dazu ein Kandidat ohne Felder neben tödlichen Trupps. Bisher wogen Gegnernähe nur 7/17 Schritte.
  - Ohne Umweg bleibt alles wie bisher. Test `DeadlyDetourTests`.
- **Zufallspause [Nutzer]:** Vor dem Treppenschritt 1–10 Frames (`STAIR_RANDOM_PAUSE`, Ereignis `stair_pause`), Zufall je Lauf neu gesetzt.

**„Kein Weg zur Treppe“ (Etage 50, 43, 41) behoben:**
- Das Bit 0x08 ist im Kantenwand-Modell Gras. `scan_doors` verglich die Türmuster exakt mit 0x20/0x30, deshalb fehlte eine Tür mit Gras auf einer Türkachel. Etage 50: Tür B bei x=20, y=35..38 mit 0x28 auf (21,38).
- Neu `door_base`: Für den Türvergleich zählen nur die Wandbits.
- Offline nachgespielt mit den gespeicherten Karten (`replay_floor_route`): Läufe 084955/50, 181846/43 und 192019/41 – alte Fassung „Kein erreichbarer Pfad“, neue Fassung Weg mit 42 / 58 / 90 Schritten.
- Test `GrassDoorTests` (scheitert mit der alten Logik). Offline 386 Tests OK.

Sicherung `local_audit/stand_vor_botfehler_20261126`. Offline 385 Tests OK.

## Änderung vom 25.11.2026 (Nachtrag 41: keine 70-%-Kampfregel für Truhen bis Etage 20)

- **[Nutzer]:** Die Regel „Gegner im Weg zur Truhe nur ab 70 % Gruppe / 50 % je Mitglied“ (`combat_health`) gilt in der Frühphase (Räummodus bis Etage 20) nicht mehr.
  - Grund: Figuren stehen dort durch die Etagenschwelle der Heilzauber bewusst bei 50–70 %.
  - Die Grundbedingung (niemand gefallen, ≥50 % Gruppe, ≥30 % je Mitglied) bleibt. Ab Etage 21 gilt die Regel weiter.
- Test `test_early_phase_ignores_combat_health_rule`; Hysterese-Test auf spätere Etagen umgestellt. Offline 384 Tests OK.

## Änderung vom 25.11.2026 (Nachtrag 40: Etagenschwelle für Heilzauber)

- **Anlass [Nutzer, Lauf 213036, Etage 10]:** Champion (16 MP) auf Guy bei 164/181 KP. Artea kannte nur Champion; die Vollheilregel heilte alles unter 95 %.
- **Daten [DE, 3.479 Kämpfe 20.–25.11., Niederlagen ausgenommen]:**
  - Gruppenschaden je Kampf im Mittel: Etage 1–5 0,7 %, 6–10 1,9 %, 11–15 2,6 %, 16–20 3,9 %, 21–25 13,4 %, ab 26 12–21 %.
  - Größter Einzeltreffer (99-%-Wert, Anteil an den Max-KP der Figur): 20 / 26 / 24 / 39 / 55 / 58–100 %.
  - Kämpfe mit Gefallenen: 0 / 4 / 13 / 18 / 16 / 10+.
- **Regel (`SPELL_TOPOFF_BELOW`, Feld `top_off_below` in `lufia_field_spells.lua`):** Auffüllen per Zauber nur für Figuren unter der Schwelle.
  - Schwelle: Etage 1–10: 50 %, 11–15: 60 %, 16–20: 70 %, 21–25: 90 %, ab 26: 95 %.
  - Herleitung: 1,5 × Einzeltreffer (99 %) + 10 %, mindestens 50 %; 11–15 wegen der Gefallenen auf 60 % angehoben.
  - Notfälle (kritisch unter 35 % oder Gruppe unter 60 %) heilen wie bisher sofort. Kampfheilung unverändert.
  - Ereignis `spell_topoff_below` beim Wechsel.
- **Beobachten:** Die Truhenregel „Gegner im Weg nur ab 70 % Gruppe / 50 % je Mitglied“ kann auf Etage 1–20 jetzt öfter greifen, weil Figuren bis 50–70 % stehen bleiben.
- Sicherung `local_audit/stand_vor_etagenschwelle_20261125`. Offline 383 Tests OK.

## Änderung vom 25.11.2026 (Nachtrag 39: Kraftwasser erst ab 30 fehlenden KP)

- **[Nutzer]:** Auf den ersten Etagen verbrauchte der Bot Kraftwasser (ID 2, etwa 30 KP) für 5–10 fehlende KP.
- **Neu:** `lufia_healing.lua` Opt-in `min_missing`. v1.7.9 setzt `KRAFTWASSER_MIN_MISSING = 30` nur für Kraftwasser.
  - Ziel ist nur eine Figur, der mindestens 30 KP fehlen oder die kritisch ist (unter 35 %, z. B. 13/40).
  - Alle anderen Heilregeln unverändert. Test `test_kraftwasser_only_when_thirty_hp_missing`.
- Offline 382 Tests OK.

## Änderung vom 25.11.2026 (Nachtrag 38: Kapselmenü mit Auswahlstufe)

- **[Nutzer]:** Nach KAPSEL + A kommt erst die Auswahl des Kapselmonsters, mit dem Cursor auf dem aktiven. Ein zweites A öffnet das Futtermenü. Bei 400 % hatte ein doppelt erkanntes A das verdeckt. Der Nutzer hat das aktive Monster auf Fran gestellt.
- **Ablauf:** KAPSEL, A, warten bis das Hauptmenü verlassen ist. Steht noch keine Inventarliste, Zwischenstufe protokollieren (`capsule_select_stage`: Cursor und Raster für spätere Prüfung), dann A und auf die Liste warten.
- **Absicherung:** 7E:11A3 (aktives Monster) muss danach gleich sein, sonst `capsule_changed`: kein Füttern, für den Lauf aus. Funktioniert auch ohne Zwischenstufe.
- Offline 381 Tests OK.

## Änderung vom 25.11.2026 (Nachtrag 37: Kapselmenü robuster, Zauberfrucht)

- **Befund [DE, Lauf 200224]:** Der erste Kapselbesuch bei Laufstart (Frame 44/76) scheiterte. Das erste „Runter“ im frisch geöffneten Hauptmenü griff nicht (`capsule_main_cursor_stalled`). Der Bot schloss sauber, schaltete das Füttern aber für den ganzen Lauf ab: 68 Kämpfe ohne Menübesuch.
- **Fix:** Nach dem Öffnen 20 Frames warten, Tastendruck bis zu 3× (`capsule_input_retry`), Loslassen 24 Frames wie im Ausrüstungsmodul. Abschalten erst nach 3 Fehlern oder wenn das Schließen misslingt; sonst nächster Versuch nach dem nächsten Kampf.
- **Zauberfrucht (0x35) [Truecidation-Guide v1.1, 2009; US-Decomp `CAPSULE_SPECIAL_FOOD=0x35`]:**
  - Bringt 8 von 32 Strichen in jeder Klasse, unabhängig vom Wunsch.
  - Der Bot verfüttert sie bei jedem Menübesuch zuerst, solange das Kapselmonster in Klasse 1–3 ist (`cap.form<4`).
  - Truhenwert 150, auch nach Etage 20 gewollt (`late_items`).
- **Guide-Mechanik (Fan-Quelle, ungemessen):**
  - Striche 0/1/2/4/6/8 je nach Qualität (Preis); der Wunsch steht nur für die Qualitätsstufe.
  - Teures Futter hebt den Anspruch, billiges senkt ihn bis zur Untergrenze der Klasse (Kl. 1 Kampfmesser 200, Kl. 2 Apfelsaft 1.000, Kl. 3 Eisenschwert / Kampfdegen / Bienenstein).
  - Meisterklasse über eine Frucht je Monster, erst wenn in Klasse 4 nicht mehr hungrig.
  - Verfluchte Items: keine Quelle gefunden.
- Sicherung `local_audit/stand_vor_zauberfrucht_20261125`. Offline 379 Tests OK.

## Änderung vom 25.11.2026 (Nachtrag 36: Kapselmenü nach jedem Kampf)

- **DE gemessen + Nutzer:** 7E:11AD ist nur ein Zwischenspeicher. Das Spiel füllt ihn beim Öffnen des Kapselmenüs; der echte Wunsch wechselt nach jedem Kampf. Robe-Snapshot `222554_mark_27311`: 170 = Robe.
  - Die US-ROM-Tabelle $95:FF16 enthält im 3-MB-DE-ROM an der umgerechneten Stelle keine Zeigertabelle: ROM-Adressen sind in DE verschoben, WRAM nicht.
- **Neu (Nutzer zugestimmt):**
  - `lufia_capsule_feed.lua` öffnet nach jedem Kampf (Zähler `state.battles`) und einmal zu Beginn kurz das Kapselmenü, liest dort den Wunsch, füttert ihn sofort, wenn wir ihn haben (außer 8/9), und schließt sonst wieder.
  - Ergebnisse: `peeked` oder `fed`; im Log `capsule_state` bei jedem Besuch.
  - Die Sperre nach „Pfui“ gilt, bis ein anderer Wunsch gelesen wurde.
- **Später [Nutzer]:**
  - Nur noch nachsehen, wenn wir ein bekanntes Wunsch-Item der Stufe besitzen (aus den Läufen lernen oder im Internet nachsehen).
  - Verfluchte Items ändern die Wünsche und bringen teils viel Fortschritt auf einmal.
  - Aufstufen geht grundsätzlich auch mit Items, die nicht gewünscht sind; die Mechanik ist dem Nutzer nicht genau bekannt.
- Offline 377 Tests OK.

## Änderung vom 24.11.2026 (Nachtrag 35: Kapselwunsch-Adresse im DE-Spiel bestätigt)

- **DE gemessen (Snapshots `monitor_20261124_221948_000_mark_032/1887_WRAM.bin`):**
  - Vor dem Kampf zeigte das Menü Minirock (ID 169), nach einem Kampf Leinenhelm (ID 274, DE-ROM-Namen).
  - 7E:11AD war vorher 0x0000 und nachher 0x0112 = 274. Die Adresse aus der US-Decomp stimmt.
  - Nach dem Laden eines Spielstands ist der Wert 0, bis zum ersten Kampf; ein Wort mit 169 gab es im ersten Abbild an keiner passenden Stelle.
- Leiste 7E:11C2 war in beiden Abbildern 0; Abgleich mit der Anzeige im Menü offen.
- Monitor: Bei Wunsch 0 steht „noch unbekannt (nach dem nächsten Kampf)“ statt „-“. Das Füttern überspringt Wunsch 0 ohnehin.

## Änderung vom 24.11.2026 (Nachtrag 34: Notmodus aus, Heilsirup heilt, Nachschub-Truhen)

**Anlass [DE, Lauf 210046, Ep. 2]:**
- Etage 8: Maxim 7/108 KP, kein Trank, kein Heilzauber → Notmodus.
- Etage 9 und 10: je 4 Truhen ungeöffnet.
- Bis Etage 12 bei 7 KP, obwohl ein Heilsirup (von Etage 4) im Beutel lag. Der wurde erst nach Maxims Tod zum Beleben benutzt.
- Eine Heilsirup-Truhe wurde liegen gelassen, weil Heilsirup nicht als Nachschub zählte.

**Änderungen [Nutzer, 24.11.]:**
- `LOW_RESOURCE_RUSH = false`. Die Funktion bleibt im Code; die Tests schalten sie gezielt ein.
- `lufia_healing.lua` (Opt-in `heal_critical_below`, v1.7.9: `MIRACLE_HEAL_BELOW = 0.25`):
  - Heilsirup heilt die schwächste lebende Figur unter 25 %, wenn niemand gefallen ist, kein KP-Trank da ist und kein Heilzauber bezahlbar ist. Grund im Log: `miracle_heal_critical`.
  - Heiltrank bleibt zum Beleben.
- `lufia_loot.lua`:
  - In der Notlage (gefallen oder unter 50 % gesamt / 30 % je Mitglied) zählen 2–4, 8, 9 als Nachschub, 5–7 nur mit Heilzauber in der Gruppe.
  - Grenzen: Umweg bis 120, höchstens 1 Gegner im Weg, 16 nahe Felder, 4 nahe Gegner. Die 70-%-Kampfregel gilt dafür nicht.
- Ereignis `chest_left` beim Etagenwechsel: jede noch geschlossene Truhe mit Inhalt, blau und letztem Grund (`why`, sonst `not_best`/`target`).
- Die Vorsicht „keine Jagd unter 15 %“ wurde auf Nutzerwunsch nicht eingebaut.
- Sicherung: `local_audit/stand_vor_notmodus_aus_20261124`. Offline 377 Tests OK.

## Änderung vom 24.11.2026 (Nachtrag 33: Treppenstart erkundet die Etage, Kapselwunsch im Monitor)

- **Befund [DE, Läufe 202202 und 210046, Etage 6]:** Nach einem Start auf der Treppe 0 Schritte und 0 Truhen. Der Treppenweg war leer (`#path==0`), Truhenwahl, Jagd und Notmodus liefen nur bei `#path>0`; der Bot machte sofort den Treppen-Neuversuch.
- **Fix:** Planen auch bei `state.spawned_on_stairs`. Sobald der Bot die Treppe verlässt, endet der Sonderfall. Test `test_spawn_on_stairs_still_explores_the_floor` (scheitert mit der alten Logik).
- **Monitor:** Im Bereich „Vorräte“ steht „Kapsel möchte: <Item> (haben n) Leiste x/32“, zum schnellen Abgleich mit dem Kapselmenü.
- Offline 374 Tests OK.

## Änderung vom 24.11.2026 (Nachtrag 32: Tränke ohne Heilzauber ab 90 %, Füttern-Sperre)

- **Tränke [Nutzer]:** Kennt niemand in der Gruppe einen Heilzauber (Stark, Stärker, Champion, Helfer, Valor) und sind mindestens 3 KP-Tränke (2–4) im Beutel, trinkt der Bot schon unter 90 %, für jedes Mitglied unter 90 %. Grund im Log: `no_heal_spell_below_90`.
  - `lufia_healing.lua`: Opt-in `no_spell_threshold`, Standard aus, damit ältere Fassungen gleich bleiben.
  - v1.7.9 setzt `POTION_NO_SPELL_THRESHOLD = 0.90`. Mit Heilzauber bleibt es bei 60 % / 35 %.
- **Kapsel [Nutzer]:**
  - Das Futtermenü ist wie das Inventar aufgebaut (bestätigt).
  - Die Sperre nach einem nicht gemochten Item gilt nur, bis sich der Wunsch ändert; der Wunsch wechselt nach jedem Kampf.
  - Ob „Pfui“ beim gewünschten Item überhaupt vorkommt, will der Nutzer im Lauf sehen.
- Offline 372 Tests OK.

## Änderung vom 23.11.2026 (Nachtrag 31: Auswertung 6 Läufe, Kapsel-Füttern)

**Deutsche Befunde, Läufe 22./23.11. mit den Änderungen aus Nachtrag 27–30:**
- Ergebnisse: Etage 44 (neuer Bestwert, Niederlage gegen 2× Art 110), 41 (kein Weg zur Treppe, wie schon einmal auf Etage 43), Tode auf 21, 20 und 15, ein Stopp auf Etage 4 (`manual_takeover`).
- Kampfcontroller: keine Abbrüche und keine Abschaltung mehr. `battle_confirm_retry` 2–10× je Lauf; das verschluckte A wird aufgefangen.
- Angriffszauber gegen Klötze laufen (Sturm, Tornado, Phönix, Frostfee). `deadly_avoid` hat zweimal ausgelöst.
- Teilauswahl R+B: 19 bzw. 4 Teilgruppen-Heilungen ohne `spell_subset_unsupported` und ohne `spell_fault`. Der Ablauf funktioniert im DE-Spiel.
- Frühe Tode (15/20/21):
  - Keiner dieser Läufe hatte einen Heilzauber, nur Tränke.
  - Die Kämpfe begannen mit 30–66 % Gruppen-KP; Auslöser war ein Gegner auf dem Weg zur Treppe oder Truhe, keine Jagd.
  - Lauf 215613 war auf Etage 21 erst Level 11.
- Lauf 202202 (Etage 44) ganz ohne Heilzauber; 22 Truhen wegen `combat_health` ausgelassen.
- `capsule_state` wurde nie geschrieben: Der Haken hing an `floor_change`, die Etage wechselt aber über `header_change`. Korrigiert.

**Neu: `lufia_capsule_feed.lua`:**
- Liest Wunsch, Leiste und Stufe bei jeder Entscheidung aus dem RAM und schreibt `capsule_state`, sobald sich etwas ändert.
- Menü nur, wenn das gewünschte Item im Beutel ist; Heiltrank (8) und Heilsirup (9) werden nicht verfüttert.
- Weg: X → KAPSEL (0,2) → A → Liste (Annahme: wie TASCHE, 1×6 über 96 Plätze) → zum Inventarplatz → Prüfung `record_id` = Wunsch → A, A → schließen.
- Jeder Schritt am RAM geprüft. Bei Abweichung schließen, `capsule_fault`, Füttern für den Lauf aus, kein Bot-Stopp.
- Wechselt der Wunsch nicht („Pfui“), wird dieses Item im Lauf nicht noch einmal verfüttert.
- Ereignisse: `capsule_feed_start`, `capsule_fed` (liked, Leiste vorher/nachher), `capsule_fault`. 6 Simulator-Tests, gesamt 371 OK.

## Änderung vom 22.11.2026 (Nachtrag 30: Teilauswahl über R+B, Monitor mit Kampfbereich)

- **Teilauswahl im Feldmenü [Nutzer bestätigt]:**
  - A auf ein unmarkiertes Ziel wirkt sofort einzeln.
  - Mehrere Ziele nur so: R (alle markiert), B auf jedem Nicht-Ziel (abwählen), A auf einem markierten Ziel.
  - Umgesetzt in `lufia_field_spells.lua`, `subset=true` wieder Standard. Verlässt B das Zielraster, ist noch kein MP verbraucht: Die Teilauswahl ist für den Lauf aus (`spell_subset_unsupported b_left_target`).
  - Simulator im Test auf dieses Verhalten umgestellt.
- **Live-Monitor:**
  - Fenster 970 hoch, fester Kampfbereich unten. Im Kampf: Gegner mit KP-Balken, Gefahr aus `gegner_gefahr.txt`, wer laut Zugwarteschlange am Zug ist, letzte Sonderaktion. Sonst: der letzte Kampf.
  - „Gegnergruppen auf der Karte“ zählt jetzt über `core.field_encounters` (vorher immer 0).
  - Etagenwerte bleiben im Kampf mit „(Stand Feld)“ stehen.
  - Status FELD/MENÜ/LADEN wechselt erst nach drei gleichen Bildern; KAMPF, PAUSE und BEENDET sofort.
- Offline 365 Tests OK; Emulator offen.

## Änderung vom 22.11.2026 (Nachtrag 29: Grundregel DE=US, Kapselmonster lesen)

- **Neue Grundregel [Nutzer 22.11.]:** Alles, was nicht unmittelbar mit Namen und Texten zu tun hat, gilt in DE- und US-ROM als identisch (Adressen, Tabellen, Mechanik, IDs, Kosten, Menülogik), bis ein Widerspruch auffällt. Quelle weiterhin als [US] kennzeichnen. Namen nie raten.
- **Kapselmenü [Nutzer]:**
  - Weg: Karte → X → zweimal runter (KAPSEL) → A. Oben stehen WAHL und SORT, darüber das gewünschte Item, das blinkt, wenn wir es haben.
  - Der Cursor startet im Inventar. Mit A, A wird verfüttert.
  - Mag das Monster das Item, wechselt der Wunsch. Sonst erscheint „Pfui, Würg!“, das Item geht weg, und der Wunsch bleibt.
- **Neu (nur lesen):** `monitor_core` liest `cap.wants` (7E:11AD+2·id), `cap.meter` (7E:11C2+id, voll bei 0x20) und `cap.stored_form` (7E:11A6+id) [US wram.h]. Der Bot schreibt bei Etagenwechsel `capsule_state` mit deutschem Itemnamen aus dem ROM. Noch kein Füttern.
- **Teilauswahl im Feldmenü:** Laut Nutzer möglich (A markiert, A auf einem markierten Ziel wirkt, L/R alle, B abwählen). Der Bot sah in Lauf 191756 auf Etage 5 nach Steuerkreuz und A auf einem unmarkierten Ziel sofort den Zauber. Klärung mit dem Nutzer offen; bis dahin bleibt `subset=false`.

## Änderung vom 22.11.2026 (Nachtrag 28: Zaubertabelle, Angriffszauber, Einzelheilung, Räumen ohne Schwelle)

**Deutsche Befunde:**
- Zaubertabelle im DE-ROM ab Datei 0x19FAAB, 36 Einträge, IDs in Tabellenreihenfolge (lokal gelesen):
  - Aufbau: Name (8 Zeichen), dann Art (0x81 Angriff / 0x84 Status / 0x82 Schutz / 0xC4 Heilung), ?, Zielbits, Seite (0x81 Gegner / 0x01 Party), MP.
  - Alle bekannten Kosten stimmen: Drache 22, Stark 3, Stärker 8, Champion 16, Serum 2, Helfer 10, Valor 30.
  - Zielbit 0x08 = „auf alle umschaltbar“ ist eine Hypothese: Fokus und Terror (0x53) sind Einzelziel, Sog lief im Kampf in Modus 0x81.
- Lauf 191756, Etage 5: Im Feldmenü wirkt das erste A den Zauber sofort (`spell_subset_unsupported`). Teilgruppen gibt es also nicht. Bei zwei Verletzten wurde daher „auf alle“ gewirkt.
- Klötze: In keinem Lauf wurde gezaubert. Der Bot kannte nur 0x08 (Drache), Artea hatte Tropfen und Aquata.
- Nutzer bestätigt:
  - Schwingen bewegt die Gegner.
  - Blocken = Rechts halten + A im Befehlsrad.
  - Sog im Lauf sinnvoll; zweimal 0 MP, danach Ende wie vorgesehen.

**Änderungen (offline, 364 Tests OK):**
- `lufia_item_data.parse_spells` liest die Zaubertabelle mit Gegenprobe. Der Bot gibt sie als `spell_info` an den Kampfcontroller (Ereignis `spell_data`).
- Kampf, Klötze und Gigatruhe (172): Der Kundige mit den meisten Max-MP wirkt den teuersten bezahlbaren Angriffszauber auf alle, einmal je Runde. Eine Gruppenheilung bleibt bezahlbar, und die Heilung hat Vorrang.
- Sog: Gegnerarten, bei denen Sog zweimal nichts brachte, werden für den Lauf gemerkt und nicht mehr ausgesaugt.
- Feldheilung: keine Teilgruppen mehr (`subset=false`). „Auf alle“ nur ab 3 lohnenden Zielen (`group_min_targets`), sonst einzeln.
- Jagd im Räum-Modus (bis Etage 20) ohne KP-Schwelle. Tödliche Trupps und Gefallene stoppen weiterhin.
- `attack_target` nur noch einmal je Figur und Runde.

**Offen:** Kapselmonster füttern. US-Decomp: `capsule_feed_actions.c` (Leiste voll bei 0x20; Wert aus Itemdatensatz +0x12, Stufen ab 200), `capsule_item_choice.c` (ROM $95:FF16), Entwicklungsfutter $8E:E49A [Hypothese, DE ungemessen]. Menüweg im DE-Spiel erst messen.

## Änderung vom 22.11.2026 (Nachtrag 27: Regeln vereinfacht, Kampfcontroller repariert)

**Deutsche Befunde (7 Läufe vom 22.11.):**
- Zugwarteschlange `7E:1B8C` / Zeiger `7E:00D5` bestätigt: rund 2.300 Zuordnungen passend, 0 widersprüchlich. Damit ist die US-Hypothese aus Nachtrag 25 für DE belegt.
- Tod: 3× an 4× Gigatruhe (172) auf Etage 29/30, je 1× an 3× Erdviper (33, Etage 21) und 4× Kampfork (6, Etage 19). Gruppe Level 16–18 auf Etage 29, fast volle KP zu Kampfbeginn.
- Kampfcontroller: in 15 Eingabezyklen nur 2 Entscheidungen (blindes A kam vor dem Befehlsrad). In zwei Läufen schaltete ein bestätigter Eingabefehler (`input_not_accepted`, Modus 0x81) den Controller für den Rest des Laufs ab.
- Korrektur der Regelübersicht vom 21.11.: Der Räum-Modus (`CLEAR_UNTIL_FLOOR=20`) nahm schon vorher bis Etage 20 jede Truhe und jagte jeden Gegner.

**Änderungen (offline geprüft, 359 Tests OK, Emulator offen). Alle Werte sind Strategie, mit dem Nutzer abgestimmt:**
- Kampf (`lufia_battle_control.lua`):
  - Vor jedem A höchstens 40 Frames auf Befehlsrad oder Zielwahl warten.
  - Nach einem Fehler ist der Controller nur für diesen Kampf aus, höchstens 3 Abschaltungen je Lauf.
  - Ein verschlucktes Bestätigungs-A wird höchstens 2× wiederholt.
  - Gruppenheilung ab 2 Figuren unter 70 % oder einer unter 40 %.
  - IP-Attacken nur ab 3 Gegnern oder gegen gefährliche oder unbekannte Trupps (Gefahrengedächtnis).
  - Sog: für die ganze Gruppe entschieden, nur bei höchstens 2 Gegnern und harmlosem Trupp. Die anderen blocken mit Rechts+A [Nutzer, DE ungeprüft]. Ende ab 70 % MP, nach 6 Runden oder nach 2 Runden ohne MP-Gewinn.
- Feld:
  - Zauber heilen ab Etage 1 voll (`FULL_HEAL_FROM_FLOOR=1`, Zielwert 90 %). KP-Tränke bleiben bei 60 % / 35 % → 75 %.
  - Kampfreserve (Stärker 8, sonst Strong 3) erst, wenn keine MP-Items mehr da sind. Es zählt das Maximum aus Kampf- und Belebungsreserve.
- Truhen: Nach der Frühphase nur noch blaue Truhen, Zauber, Items 3–9 (kein Kraftwasser) und Ausrüstung mit ROM-Bewertung über dem Duplikatwert. Neuer Ablehnungsgrund `not_wanted`.
- Jagd bis Etage 25, nur ab 90 % Gruppe und 70 % je Mitglied.
- Tödliche Trupps:
  - Als tödlich gilt ein erwarteter Gruppenschaden ≥ 45 % oder eine Art mit Niederlagenquote ≥ 30 %.
  - Vor einem Schritt neben so einen Trupp sperrt der Bot die Kante, schwingt einmal und plant neu, höchstens 40× je Etage (`deadly_avoid`).
  - Die Jagd lässt solche Trupps aus.
- Vorarbeit Zielwahl: Ereignis `attack_target` mit dem Zielcursor beim Standardangriff.
- Sicherung: `local_audit/stand_vor_regelvereinfachung_20261122`.

## Änderung vom 20.11.2026 (Nachtrag 26: blaue Truhe nach Kampf verworfen)

**Deutscher Befund (Lauf 191152, Etage 17):** Ziel Truhe 0 „Gorgan rock“ (Grundwert 8 + Blau-Bonus 120, Umweg 0). Auf dem Weg Kampf gegen Art 115; danach KP 344/521 (66 %), keine Heilmittel mehr. Der Bot lief ohne Ereignis zur Treppe. Ursache nach Code und Trace: Regel „Kontakt mit Gegnern auf dem Weg nur ab 70 % Gruppen-KP und 50 % je Mitglied“ (`combat_party_fraction`). Den genauen Ablehnungsgrund hat die alte Fassung nicht protokolliert; Gegner auf der Route ist daher [Schluss aus Code, nicht direkt gemessen].

**Änderung (offline geprüft, 347 Tests OK, Emulator offen):**
- `lufia_loot.lua`: Ablehnungsgrund je Truhe in `memory.why` (`health`, `detour`, `enemies_on_route`, `near_tiles`, `near_enemies`, `combat_health`, `known_spell`, `score`, …). Gleiche Prüfungen wie zuvor, nur einzeln benannt.
- Blaue Truhen [Nutzerwunsch]: Gegnerkontakt auf dem Weg auch unter 70 % erlaubt, solange die Party gesund ist (niemand gefallen, ≥50 % gesamt, ≥30 % je Mitglied). Die übrigen Grenzen (Umweg, Gegnerzahl) gelten weiter.
- Bot: neues Ereignis `loot_dropped` (index, why, hp) sobald ein gewähltes Ziel wegfällt.
- Sicherung: `local_audit/stand_vor_blaue_truhe_20261120`. Test: `test_blue_chest_allows_contact_below_combat_health`.

## Änderung vom 20.11.2026 (Nachtrag 25: Helfer-Auffüllen zurück, Zugreihenfolge messen)

**Nutzer:** Helfer auch beim Auffüllen (auch bei 70 %), aber nur ohne anderen Heilzauber; mit vollen KP in Kämpfe. → `rally_top_off=true` (Nachtrag 24 zurückgenommen); andere bezahlbare Heilzauber haben Vorrang, 10 MP Belebungsreserve bleibt.

**Zugreihenfolge [US-Decomp `Cellenseres/Lufia2Decomp`: `src/system/wram.h`, `src/battle/battle_turn_order.c`, `battle_turn_queue.c`, `battle_actions.c`; DE ungemessen]:** Warteschlange `7E:1B8C`, 12 × 3 Byte (Handelnder, Priorität-Wort, absteigend). Handelnder `0x80|2^Platz` = Gegner, `0x10` = Kapsel, `FF` = gestrichen; Gruppe über ROM-Tabelle `$96:FFEC`. Priorität = Basis (`+2F`) + Bonus (`+3D`) mit Zufallsstreuung. Während der Ausführung zeigt `7E:00D5` auf den laufenden Eintrag. Stütze für gleiche WRAM-Lage: Gegnerzeiger `0x0A6E` stimmt mit DE-Messung überein. **Änderung (`lufia_battle_log.lua`, nur lesen):** Schaden je Gegnerplatz nur bei gültigem Zeiger zugeordnet; `battle_summary` enthält `turn_check=passend/widersprüchlich/ohne` und `by_slot=Platz:Art:Schaden:Aktionen:Fläche:MaxTreffer`. Gedächtnisformat unverändert, bis DE bestätigt. Bundle: `local_audit/stand_vor_zugreihenfolge_20261120`. Tests **346 OK**.

## Änderung vom 19.11.2026 (Nachtrag 24: Helfer nicht zum Auffüllen)

`lufia_field_spells.lua`: neue Option `rally_top_off=false`. Helfer heilt nur dringend (Gruppe < 60 % oder jemand < 35 %) und belebt wie bisher; beim Auffüllen fast voller Gruppe nicht mehr, dafür auch kein MP-Item. Grund: Nachtrag 23, Ep. 2. Namen aus dem Gefahrengedächtnis: Art 172 = Gigatruhe, Art 10 = Hysterior [DE, Kampfdatensatz]. Bundle: `local_audit/stand_vor_helfer_sparen_20261119`. Tests **345 OK**.

## Befund und Änderung vom 19.11.2026 (Nachtrag 23: Session 190433, Kampf beim Kartenwarten)

**[DE, Session `rl/session_20261119_190433`]:** Etagen 31 (tot), 37 (tot), 7/8 (Stopp). Ep. 3: nach Etagenwechsel Kampfkontakt während `await_map_ready` (keine Eingaben, 900 Bilder) → „Kartenraster bei Headerwechsel nicht bereit“ mitten im Kampf. **Änderung:** Schlägt das Warten fehl und läuft ein Kampf, wird erst gekämpft (`battle_during_map_wait`), dann erneut gewartet (max. 3×). Kein eigener Test (Hauptschleife), Suite **344 OK**. Bundle: `local_audit/stand_vor_kampf_kartenwarten_20261119`.
- Ep. 2 (Etage 37, nur Helfer 1D): Helfer auf alle als Auffüllen bei fast voller Gruppe (Etage 34: MP 66→14 für wenige KP), danach MP 0; Tod durch 3× Art 10 (71 % Gruppenschaden in einem Kampf). **Offen:** Auffüllen mit Helfer begrenzen.
- Ep. 1 (Etage 31): 4× Art 172 aus 50 % Gruppen-KP, 50 % Schaden in einem Kampf mit Flächenangriff.

## Befund und Änderung vom 19.11.2026 (Nachtrag 22: Pendeln Truhe/Treppe auf 0x31-Feldern)

**[DE, Session `rl/session_20261119_171639`]:** Ep. 2, Etage 18: >10.000 Schritte Pendeln (31,28)↔(31,27); gleiches Muster in Ep. 1, Etage 3 ((25,28)↔(25,27)). Ursache offline nachgestellt (echte Karte): auf einer 0x30-Kachel steht mit Maxim **0x31** im RAM; `lufia_monitor_core.classify` kannte nur 01/11/21/03 → Phase `unknown` → keine Routenanalyse/Truhenwahl → Treppe → einen Schritt zurück → Truhe … Der Schleifenschutz gab nur 8 Schritte Richtung Treppe vor und setzte danach neu an. Dieselbe Phase sperrte dort auch Heilung/Zauber.

**Änderung:** `core.edge_actor_tiles` (vom Bot gesetzt, wenn `EDGE_WALLS`): 09/19/29/31/39 gelten als Feldphase; alte Bots unverändert. Nachstellung: beide Felder wählen jetzt dieselbe Truhe mit passenden Wegen (25/26). Ep. 1 endete außerdem auf Etage 13 mit dem Gruppenmarken-Stopp aus Nachtrag 21 (lief noch mit altem Code; zweiter Fall: gleicher Zauber, gleicher Zaubernder direkt nach Gruppe). Bundle davor: `local_audit/stand_vor_feldphase_31_20261119`. Tests **344 OK**. Offen: Schleifenschutz erkennt wiederkehrendes Pendeln über Erholungsversuche hinweg nicht als erschöpft.

## Befund und Änderung vom 19.11.2026 (Nachtrag 21: Auswertung Session 142558, Gruppenmarken)

**[DE, Session `rl/session_20261119_142558`, 3 Episoden]:** Etagen 27 (tot), 28 (Sicherheitsstopp), 26 (tot). Wegsuche je Aufruf 111 ms (Session 121747) → 21 ms; Anteil an der Laufzeit 39 % → 11 % (Kantenwandmodell, kein 20er-Ausweichlauf). Episode 1 hing auf Etage 2 22 min (4023 `loot_target`, 397 `navigation_recovery`) – offen.
- Tode Ep. 1 und 3: in beiden Läufen **kein einziger Heilzauber** gewirkt (keiner gefunden); Tränke ab Etage ~22 leer, Belebungsitems verbraucht. Danach 2–3 Kämpfe ohne jede Heilmöglichkeit bis zur Auslöschung (Ep. 3: Selan 166 MP ungenutzt mangels Zauber; letzter Kampf 4× Art 28).
- Ep. 2: Gruppenheilung 1A, danach Einzelziel → `spell_targets_not_clear`. **[DE gemessen, 1 Fall]** Die Marken 0x11E4.. bleiben nach einem Zauber auf alle stehen.

**Änderung (`lufia_field_spells.lua`):** Nach Gruppen-/Teilauswahlzauber wird das Menü vor dem nächsten Zauber geschlossen und neu gewählt. Simulator kann stehende Marken nachbilden; neuer Test schlägt mit alter Fassung fehl. Bundle davor: `local_audit/stand_vor_gruppen_marken_20261119`. Tests **343 OK**.

## Änderung vom 19.11.2026 (Nachtrag 20: MP-Items vorausschauend nutzen)

**Nutzer:** MP-Items freizügig nutzen – MP heilen viel effizienter als Heiltränke –, aber nicht verschwenden (kein großes Item bei kleinem Defizit). **Befund:** bisher nur als letzter Ausweg (Heilung nötig UND Heiler kann den billigsten Zauber nicht zahlen); im Lauf bis Etage 40 blieben 7 MP-Items ungenutzt.

**Änderung (`lufia_healing.lua`, `mp_proactive=true`, `mp_refill_below=0.60`):** Auch ohne Heilbedarf wird ein Heiler (kennt Strong/Stronger/Champion/Helfer/Valor) unter 60 % MP mit dem größten vorrätigen MP-Item aufgefüllt, das höchstens das Defizit herstellt (Mengen 8/45/97 [Web, DE ungemessen]). Schwächster Heiler zuerst. Die bisherige Notfall-Auffüllung bleibt unverändert. Helfer zählt jetzt als Heilzauber. Bundle davor: `local_audit/stand_vor_mp_nachfuellen_20261119`. Tests **342 OK**.

## Änderung vom 19.11.2026 (Nachtrag 19: Knapp-Regel nur im Ausnahmefall)

**Nutzer:** Radikales Meiden nur, wenn alle Ressourcen verbraucht und die Truppe schwer angeschlagen ist; ganz ohne Risiko kommt man aus der Lage nicht heraus. **Spielwissen [Nutzer, DE bestätigt]:** Level-ups heilen nicht; mehrere Level nach einem Kampf addieren nur Max-KP/MP.

**Änderung:** Knapp = keine Heiltränke (2–4) UND kein bezahlbarer Heilzauber UND keine MP-Items für einen bekannten Heilzauber UND (Gesamt-KP < 35 % ODER ein Lebender < 15 % ODER jemand K.O. ohne Belebungsitem bei Gesamt-KP < 50 %). Vorher 60 %/35 %/jedes K.O. Tests **339 OK**.

## Befund und Änderung vom 19.11.2026 (Nachtrag 18: Knapp-Regel zu grob)

**[DE, `run_20261119_142606`, Nutzerbeobachtung]:** Auf Etage 11 Tränke leer, keine Heilzauber, Gruppe 59 % (schwächste 49 %) → `low_resources on=1` bis Etage 14 (dort heilte ein verstecktes Heilfeld voll; **Korrektur:** Level-ups heilen in Lufia II nicht, sie erhöhen nur Max-KP/MP [Nutzer; DE bestätigt: 517/627 → 517/630 → 517/663 beim Level-up]). In dieser Zeit wurden alle Truhen und zwei Klötze ausgelassen.

**Änderung:** Die Knapp-Regel sperrt nur noch Jagd auf normale Gegner und Truhen mit Gegnern auf dem Weg. Klötze (eigene Gesundheitsgrenzen 50 %/30 %) und gefahrlose Truhen bleiben erlaubt; die Truhenwahl hat ohnehin eigene Gesundheitsregeln (bei Schwäche nur gefahrlose Heil-/Notfall-Truhen). Test: angeschlagene Gruppe öffnet eine gefahrlose Kraftwasser-Truhe. Bundle davor: `local_audit/stand_vor_knapp_fix_20261119`. Tests **338 OK**.

## Befund und Änderung vom 19.11.2026 (Nachtrag 17: Todesanalyse, Kampf-Recorder, Gefahrengedächtnis)

**Todesanalyse [DE, 4 verschiedene tödliche Episoden + 1 identische Wiederholung]:** Alle tödlichen Kämpfe begannen auf dem Weg zur Treppe (`goal=stairs`) mit 6–43 % Gruppen-KP; Kämpfe mit ≥ 40 % Verlust auf einmal gab es nur 0–2 pro Lauf → Zermürbung, nicht ein Übergegner. Warum keine Heilung:
- Etage 40: Artea 56 MP, 7 ungenutzte MP-Items (3 Hi-Magic, 4 Ex-Magic), einziger Heilzauber Helfer – damals nicht zum Heilen erlaubt (seit Nachtrag 15 behoben).
- Etage 20/21 (drei Läufe): kein einziger Heilzauber gefunden, alle Heiltränke verbraucht.
- Nur ~60 % der Truhen geöffnet (53/87, 56/91, 33/73, 111/172), vermutlich großteils wegen des alten Wandmodells (Nachtrag 14).
- Keine Items im Kampf, keine Flucht.

**Neu `lufia_battle_log.lua` (`BATTLE_LOG`):** je Kampf Gegnerarten (Datensatz +0x50), KP aller Figuren/Gegner alle 2 Bilder; Änderungen innerhalb von 24 Bildern = eine Aktion; Gruppe getroffen ohne Gegnertreffer = Gegneraktion, ≥ 2 Figuren = Flächenangriff [Hypothese, keine „wer ist dran“-Adresse]. Ereignis `battle_summary` (species, party_damage, max_hit, enemy_actions, aoe, dealt, healed, down, wiped, frames, floor). Gedächtnis `Lufia_RAM_Lab/gegner_gefahr.txt` (privat), über Läufe fortgeschrieben; Auswertung `python -m training.danger_report`.
- **Nutzung [Strategie] (`DANGER_AVOID`):** ab 3 Kämpfen je Art erwarteter Trupp-Schaden = Summe „Schaden je Gegner“ der Arten des Feldtrupps (7E:F756). Gefährlich, wenn ≥ 20 % der Gruppen-Max-KP oder ≥ 50 % der aktuellen Gruppen-KP: Wegsuche hält ein Feld mehr Abstand, Jagd lässt ihn aus (Klötze ausgenommen).
- Bundle davor: `local_audit/stand_vor_kampfrecorder_20261119`. Tests **337 OK**. Emulator offen.

## Befund vom 19.11.2026 (Nachtrag 16: Höhlenzufall beim Einstieg)

**[DE, 7 Einstiege in 3 Sessions]:** `session_20261119_121747` Episode 1 und 2 hatten dieselbe Etage 1 (`2027-1427-3-939CDF54`) und verliefen identisch (Etage 21, 32 Kämpfe, 33 Truhen), obwohl die Pausen verschieden waren ([146,41,32,3] vs. [8,19,32,40]). Gemeinsam war nur die Pause zwischen Schritt 2 und 3 (32). Alle übrigen 5 Einstiege: verschiedene Pausen dort, verschiedene Layouts.
- **Hypothese:** Nach Schritt 2 wird eine neue Karte geladen; der Höhlenzufall läuft erst ab dort bis zum Auslösen bei Schritt 4. Mit 0–45 Bildern gäbe es nur ~46 verschiedene Höhlen.
- **Folgerung:** Emulator und Bot sind deterministisch – gleiche Höhle = gleicher Lauf. Für Lernen/Statistik brauchen wir viele verschiedene Höhlen; identische Läufe sind nur als Wiederholungsprüfung nützlich.
- **Änderung:** `STEP_PAUSE` von 0–45 auf **0–600** Bilder (`lufia_rl_episoden.lua`). Wirkt beim nächsten Start der Startdatei. Prüfen: Anteil verschiedener Layouts je Session.

## Befund und Änderung vom 19.11.2026 (Nachtrag 15: Serum bestätigt, Helfer heilt als Rückfall)

**[DE gemessen, `session_20261119_121747` Episode 3, Etage 40 erreicht]:**
- **Serum = 0x1C bestätigt:** 2× `cure_use … status=01>00;cured=1`, MP jeweils −2 (Etage 11 und 33). Damit auch Giftbit = Statusbit 0 belegt. Annahme aus Nachtrag 9 → Messung.
- **Helfer (Rally, 0x1D) belebt mit 100 KP** für 10 MP (6× `revive_use … hp=0>100`).

**Nutzerhinweis:** Bis Etage 36 nur Helfer als Heilzauber gefunden; der Bot heilte damit nicht (Helfer war nur Wiederbelebung + MP-Reserve). MP sind weniger knapp als Heilitems.

**Änderung (`lufia_field_spells.lua`, `rally_heal=true`):** Findet sich kein bezahlbarer Strong/Stronger/Champion/Valor-Plan, heilt der Controller mit Helfer – dringend und beim Nachheilen. Schätzung 100 KP einzeln, auf n Ziele 100/n je Ziel [Nutzer: 25 je Ziel bei vier]; wird im Lauf gemessen und gelernt. Die 10-MP-Reserve für eine Wiederbelebung gilt weiter, außer bei kritischem Mitglied. Knapp-Regel: Helfer zählt als Heilmittel, Serum nicht. Bundle davor: `local_audit/stand_vor_helfer_heilung_20261119`. Tests **332 OK**.

## Befund und Änderung vom 19.11.2026 (Nachtrag 14: Kantenwände – Kartenmodell korrigiert)

**Nutzerhinweis:** Die Kacheln mit Wandkennung sind begehbar; die Wand liegt an einer Kante des Feldes („Außenwand auf dem Feld“). Nachtrag 13 („Klotz auf Wandkachel“) war damit falsch gedeutet: der Klotz stand auf Boden.

**Beleg [DE, 80 Aufnahmen mit Etagenabbild, Gegnerbewegungen = Spielregel]:**

| Kachel | von Gegnern überquerte Kanten | nie überquert | Deutung |
|---|---|---|---|
| `10` | links, rechts, unten | oben (15 von ~4 000, Türen) | Wand an der Oberkante |
| `20` | rechts, oben, unten | links (1 Ausnahme) | Wand an der linken Kante |
| `30` | rechts, unten | oben, links | Ecke oben + links |
| `18` | links, rechts, unten | oben | Gras + Wand oben |

- Regelprüfung aller beobachteten Nachbarschritte: Maxim in Räumen 61 664 erlaubt / **0** Widersprüche, Gegner 44 701 / **1**. An erkannten Türen läuft Maxim senkrecht durch Oberkanten (Türöffnung; bisherige Türregel bleibt).
- Offline-BFS auf 789 Etagenabbildern: Treppe 788/789, Truhen 3 047/3 048 erreichbar; erreichbare Felder Median 552, max 1 326 → kein Auslaufen in leere 00-Flächen. Ausnahme: `run_20261115_151011` Etage 12 (Treppe nicht erreichbar, noch ungeprüft).
- Die früheren „kein Pfad“-Fälle (Etage 20 aus `run_20261111_174655`, Portal/Truhe aus `run_20261113_190517`) und die Pendelschleife auf Etage 4 (`run_20261111_094237`) löst das neue Modell ohne Sonderregeln.

**Änderung (`EDGE_WALLS = true`, `false` = altes Modell):** Schritt hoch gesperrt bei Oberkantenwand des Ausgangsfeldes, runter bei Oberkantenwand des Zielfeldes, links bei Linkskantenwand des Ausgangsfeldes, rechts bei Linkskantenwand des Zielfeldes; Türspuren/-portale senkrecht frei. 00/08/10/18/20/28/30/38 (auch mit Figurenbit) gelten als Boden, Truhen nicht. Der 20-Fallback der Wegsuche entfällt (halbe Suchzeit). Ein gescheiterter Schritt auf ein 10/20/30-Feld sperrt die Kante erst nach 3 Fehlschlägen dauerhaft (vorher meist Figur im Weg). Gras 28/38 wird geschnitten. Die Nachbarfeld-Regel aus Nachtrag 13 bleibt als Rückfall. Bundle davor: `local_audit/stand_vor_kantenwaende_20261119`. Tests **328 OK** (alte Wandfälle laufen ausdrücklich mit `EDGE_WALLS=false`). Emulator offen.

## Befund und Änderung vom 19.11.2026 (Nachtrag 13: Klotz auf Wandkachel)

**[DE, `run_20261119_123156`, Etage 11; Nutzerbeobachtung]:** Lavaklotz (Slot 11, Arten 167×4) wurde zu Beginn als Jagdziel gewählt (21 Schritte). Er floh nach links auf (7,52)/(7,51)/(8,51) – laut Etagenabbild Wandkacheln `20`/`30`/`10` – und blieb dort bis zum Etagenende. Die Jagd nutzt die Truhen-Wegsuche, die `20` nie betritt → kein Weg → Bot wechselte zur Truhe „Apron“ (Wert 2) und kam nicht zurück. Eine Etage später wurde ein erreichbarer Klotz gejagt und mit Zauber 08 bekämpft.

**Änderung:** Ist das Gegnerfeld nicht erreichbar, nimmt `choose_hunt` das kürzeste erreichbare Nachbarfeld plus einen Schritt in den Gegner (`hunt_target … adjacent=1`). **[Annahme]** Der Kontakt löst so den Kampf aus; sonst begrenzt `HUNT_CORE_MAX_MOVES_TARGET` (70), dann `hunt_given_up`. Bundle davor: `local_audit/stand_vor_klotz_wandfeld_20261119`. Tests **323 OK**.

## Änderung vom 19.11.2026 (Nachtrag 12: Zeitmessung, Knapp-Regel, Schwingen, Gegnergewicht)

Bundle davor: `local_audit/stand_vor_perf_regel_schwung_20261119`. Tests **321 OK**; Emulator offen.

- **Anlass Tempo [Nutzer, DE]:** ungebremst ~400 FPS im Kampf, ~250 im Menü, aber nur 20–40 FPS auf den Etagen; ROM ohne Bot 800–1000 FPS. Im Kampf liest der Monitor jedes Bild, auf Etagen nur jedes 12. → Bremse ist die Feldlogik des Bots, nicht der Emulator. Ein Umstieg auf Python/Snes9x löst das nicht von selbst.
- **Zeitmessung (`PERF_LOG`):** je Etage Ereignis/Logzeile `perf_floor` / `ZEIT …` mit Bildern, Sekunden, FPS und exklusiven Anteilen: emulator, monitor, overlay, wegsuche, truhen_wege, truhen_wahl, jagd, gegnerkarte, lesen, versorgung, ausruestung, navigation, bewegung, gras, karte_pruefen, karte_scannen, truhe_oeffnen, ereignisse, python, rest. Nur Messung, kein anderes Verhalten.
- **Knapp-Regel (`LOW_RESOURCE_RUSH`) [Strategie, Nutzer zugestimmt]:** kein Heiltrank (IDs 2–4) im Inventar und kein Lebender mit bezahlbarem Heilzauber (Strong/Stronger/Champion/Valor) UND (Gesamt-KP < 60 % oder ein Lebender < 35 % oder jemand K.O.) → keine Truhen, keine Jagd, direkt zur Treppe. Ereignis `low_resources on=0/1`. Heilfeld bleibt erlaubt.
- **Schwingen ins Leere (`SWING_WAIT`) [Nutzer: Speedrun-Beobachtung; DE ungeprüft → Annahme]:** bei „kein Pfad, Kante belegt“ zuerst bis zu 3× B ohne Bewegung, Wirkung an den Gegnerpositionen gemessen (`no_path_swing moved=…`); erst danach Ausweichschritt. Nach 8 Schwüngen mit sichtbaren Gegnern ohne jede Bewegung schaltet sich nur das Schwingen ab (`swing_disabled`). Widerspricht teilweise der Beobachtung aus Lauf 115901 (Gegner ziehen nur beim Gehen) – die Messung entscheidet. Kein eigener Szenariotest.
- **Belohnung:** Gegner 0,3 statt 1 je Gegner (vorher ≈ so viel wie Etagen).
- **Partylevel:** ist in jeder Beobachtung (`obs.party[].level`, Datensatz +0x0E) enthalten; Episode 3: Level 1 → 18 bis Etage 21.

## Befund und Änderung vom 19.11.2026 (Nachtrag 11: erster Episodenbetrieb)

**[DE, Session `Lufia_RAM_Lab/rl/session_20261119_094307`, 3 Episoden]:** Einstieg über Slot 9 mit Zufallspausen, Socket, Datenablage und STOP funktionierten. **3 verschiedene Etage-1-Layouts** bei 3 Starts (erster Beleg, dass die Pausen wirken; Stichprobe klein).
- Ergebnisse: Etage 4 („Kein Weg zur Treppe“), Etage 20 und 21 (beide Gruppe besiegt). Tempo ≈ 173 Emulator-FPS (256 397 Frames in 1483 s), also nicht ungebremst gelaufen.
- `7E:154E` = Gegneranzahl: stimmt in Episode 3 bei 55/55 Kämpfen mit den dekodierten Kampfdatensätzen überein [DE plausibel]. `7E:15FE` ist am Kampfende immer gleich `154E` → **kein** „übrig“-Zähler im DE (US-Annahme widerlegt).
- Episode 3: bis Etage 21 kein Heilzauber in Truhen (nur Angriffszauber), keine einzige Feldzauberheilung; Tränke ab Etage 20 aufgebraucht; Bot lief mit 1/286 und 10/252 HP weiter zur Truhe/Treppe in einen Kampf. Episode 2: mit einem K.O.-Mitglied in einen Überraschungskampf.
- Auswertungsfehler behoben: (1) Gegneranzahl jetzt = `154E` (vorher immer Ersatzwert 1); (2) Eingangs-Gruppe nach der Niederlage (Max-HP sinkt, `stop_*`-Ereignis) zählte als +5 Heilung → jetzt eingefroren. Neu `python -m training.rescore <Session>` rechnet alte Aufnahmen neu. Tests **319 OK**. Bundle davor: `local_audit/stand_vor_reward_fix_20261119`.

## Änderung vom 18.11.2026 (Nachtrag 10: RL-Brücke, Episodenbetrieb, Belohnungen – Stufe 1)

Stand vorher = Bundle `local_audit/stand_vor_rl_bruecke_20261118` (Lua, Tests, training, Doku, SHA256SUMS). Tests: **317 OK** (21 neu); **Emulator offen**.

**Ziel Stufe 1:** Der Regelbot spielt unverändert; Python erhält jedes Ereignis mit Beobachtung und berechnet Belohnungen. Reset ohne Handarbeit. Noch **keine** Entscheidung durch ein Modell, noch keine Gymnasium-Umgebung.

- **Neue Startdatei nur für den Episodenbetrieb:** `Lua Skripte/lufia_rl_episoden.lua`. Normales Spielen weiter mit `lufia_ahnenhoehlen_bot_v1_7_9.lua`; nie beide gleichzeitig.
  - Je Episode: `savestate.loadslot(9)` [Nutzer: F9 = Stand vor dem Höhleneingang; Datei `SNES/State/…QuickSave9.State` vorhanden], Zufallspause 0–180 Frames, dann einzeln nach oben gehen mit 0–45 Frames Zufallspause je Schritt (höchstens 8 Schritte).
  - Etage 1 gilt erst als erreicht nach sichtbarem Übergang (Karten-ID `7E:05AC` oder Kopfzeilen-Rohwert ändert sich oder Positionssprung) **und** Rohwert `7F:E696 = 2` [Bot-Annahme Etage = Rohwert − 1] und gültiger Treppe/Startfeld. Ein alter Kopfzeilenwert vor dem Eingang zählt so nicht.
  - Dann wird der Bot frisch geladen (alle Lua-Zustände neu). 3 Einstiegsfehler in Folge → Betrieb endet mit Hinweis auf Slot 9.
  - Je Episode Layout-Fingerabdruck der Etage 1 (Treppe, Startfeld, Truhenzahl, Hash über `7F:EA00` und Truhenblock). **Offene Frage, die damit gemessen wird:** Ergeben die Zufallspausen im deutschen Spiel wirklich verschiedene Etagen?
- **Bot v1.7.9 (minimal):** Nur wenn `LUFIA_EPISODE` gesetzt ist: Ereignisse an den Starter, `state.final` exportiert, kein Ergebnisfenster-Halt, Monitorfenster am Episodenende geschlossen. Immer: `chest_opened` trägt zusätzlich `;blue=0/1`.
- **Brücke `lufia_rl_bridge.lua`** [quellengestützt, BizHawk 2.11.1 `SocketServer.cs`]: EmuHawk verbindet sich **beim Programmstart** als TCP-Client zu `--socket_ip/--socket_port`, Rahmen `"<Bytelänge> <Text>"`. Lua sendet reines ASCII-JSON (`v`, `seq`, `type` = hello/episode_start/event/entry_fault/episode_end); Python antwortet nur auf hello (`OK`) und episode_end (`CONTINUE`/`STOP`). Ausfall → nur Brücke aus; Episoden laufen ohne Python weiter, außer Python war verbunden und fällt weg (dann Ende nach der Episode).
- **Python:** `training/bizhawk_bridge.py` (Rahmen, localhost-Server), `training/event_rewards.py`, `training/episode_server.py` (schreibt `Lufia_RAM_Lab/rl/session_*/episode_NNNN.jsonl` und `episoden.csv`, privat). Start: `RL_Datensammlung_starten.bat [Episoden]` im Projektordner, dann in EmuHawk ROM laden und `lufia_rl_episoden.lua` öffnen.
- **Belohnung [Strategie, Nutzerwunsch; Gewichte vorläufig]:** neue Etage +10, Gegner besiegt +1 je Gegner (Anzahl aus `enemies=N>M` = `7E:154E/15FE` [US-Annahme]; unplausibel → 1 je Kampf, gezählt als `enemy_count_fallback`; Flucht 0; nur wenn noch jemand lebt), Truhe mit Empfang +1, blaue Truhe +3 zusätzlich, HP-Verlust −5 je volle Gruppen-HP (Anteile an Max-HP), Heilung +5 je volle Gruppen-HP, Mitglied fällt auf 0 HP −2, Gruppe besiegt −50. Heilung ist absichtlich nie höher gewichtet als Schaden (sonst lohnt „verletzen und heilen“); nach einer Niederlage zählen HP-Werte nicht mehr (Eingang heilt).
- **Offen:** Episodenbetrieb im Emulator (Einstieg, Fingerabdrücke, Socket); ob `7E:154E/15FE` im DE stimmen; Durchsatz (Episoden/Stunde, unthrottled); erste Entscheidung an das Modell (Stufe 2, z. B. Truhe ja/nein oder weiter jagen/absteigen) mit Bot als Rückfall.

## Änderung vom 18.11.2026 (Nachtrag 9: Serum als Annahme)

Stand vorher = Bundle `stand_valor_teilauswahl_gegengift_20261117` (seitdem nur Doku geändert). Tests: 296 OK; Emulator offen.

**Arbeitsregel (Nutzer, 18.11.):** Wo DE-Daten bisher durchgehend mit US übereinstimmen, US-Werte als Arbeitsannahme verwenden, bis Gegenbelege kommen – gekennzeichnet und so abgesichert, dass ein Irrtum nur die betroffene Funktion abschaltet.

- Abgleich: alle 6 im DE-Lauf belegten Zauber-IDs (0x08, 0x19, 0x1A, 0x1B, 0x1D, 0x1E) = US-Tabelle. Die US-Tabelle hat genau einen Entgiftungszauber (0x1C, intern „Poison“; Almar's Guides: „Antidote: has a chance to cure poison“). → **Serum = 0x1C [Annahme]**, 2 MP [Nutzer], von allen erlernbar [Nutzer].
- Plan: nach Wiederbelebung, vor Heilung; Zaubernder ohne Status mit 2 MP (+ Rally-Reserve, wenn niemand kritisch).
- Wirkung nur mit Chance → höchstens 3 Fehlversuche je Figur, danach Gegengift-Item (Controller direkt nach den Zaubern). Ereignis `cure_use … cured=0/1`.
- Scheitert das Menü bei Serum (z. B. andere Kosten/ID), wird nur Serum abgeschaltet (`cure_spell_disabled`), Heilzauber bleiben aktiv, kein Stopp.

## Änderung vom 17.11.2026 (Nachtrag 8: Valor auf alle, Teilauswahl, Gegengift)

**Versäumnis:** vor diesen Änderungen kein eigenes Bundle angelegt; Stand danach gesichert als `local_audit/stand_valor_teilauswahl_gegengift_20261117`. Stand davor = `stand_vor_etagensignal_monitor_20261117` + Nachtrag 7.

**Befund [DE, run_20261117_221728, Etage 28 erreicht]:** Artea zauberte Valor (30 MP) wiederholt auf Einzelziele (3–4 Würfe direkt hintereinander, jeweils gekappt). Ursachen im Plan: Valor war von „auf alle“ ausgeschlossen; bei kritischem Mitglied wurde keine Gruppenheilung erwogen; jeder Status ≠ 0 sperrte die Gruppenheilung.

**Neu (offline getestet, 293 Tests OK; Emulator offen):**
- Valor darf auf alle (R); Schätzung je Ziel = voller Einzelwert [Nutzer: „heilt eh 500 auf alle“]. Beim Nachheilen (top_off) Valor nur auf mehrere, nie einzeln.
- Mehrfachziele auch, wenn jemand kritisch ist.
- Teilauswahl per A [Nutzerbeschreibung, DE ungemessen]: A markiert (Prüfung `0x11E4+Platz = 01`), Steuerkreuz, A auf ein markiertes Ziel zaubert. Wirkt bereits das erste A, wird das als Einzelzauber gewertet, `spell_subset_unsupported` protokolliert und die Teilauswahl für den Lauf abgeschaltet.
- Heilschätzung je Ziel bei n Zielen, Lernschlüssel `spell+0x100·n` [Hypothese ohne Messung: Anteil min(1, 2/n)]; Messungen ersetzen sie.
- Gift = Statusbit 0 [LEdit-RAM-Karte, ungemessen]; Gift sperrt Gruppenheilung nicht mehr.
- Gegengift (Item 0x0A) als eigener Versorgungsmodus vor allen Heilungen, nur aktiv, wenn der ROM-Name von 0x0A exakt „Gegengift“ ist (`cure_disabled` sonst). Prüfung: Giftbit des Ziels gelöscht, sonst nichts verändert. Ereignisse `cure_use`/`cure_fault`.
- Offen: Serum-Zauber. Nutzer (18.11.): kostet 2 MP, von allen erlernbar. Zauber-ID DE unbelegt (US-Liste hat 0x1C zwischen Champion und Rally – nicht ohne Beleg verwenden). Kein Spielstand mit Serum vorhanden; bei Gelegenheit Lernaufnahme (Serum im Menü auf vergiftete Figur), dann einbauen.

## Änderung vom 17.11.2026 (Nachtrag 7: Etagenzähler, Ergebnisanzeige, Bestwert)

Sicherung vorher: `local_audit/stand_vor_etagensignal_monitor_20261117`. Tests: 287 OK; Emulator offen.
- Etagenwechsel zusätzlich über `7F:E696` [US-Decomp: erst nach fertigem Aufbau erhöht; DE ungeprüft]. Nie doppelt gezählt (innerhalb 600 Frames nach gezählter Etage nur nachgezogen). Ereignis `floor_counter_change`, wenn nur der Zähler wechselte.
- `battle_start`/`battle_end` protokollieren `enemies=anfangs>übrig` aus `7E:154E/15FE` [US-Decomp, nur Protokoll; erst DE prüfen, dann für Siegprüfung nutzen].
- Laufende: `state.final` (erreichte Etage, Grund in Klartext, Dauer, Kämpfe, Truhen), Konsolenzeile `ERGEBNIS`, `Lufia_RAM_Lab/lauf_uebersicht.csv` (eine Zeile je Lauf), `Lufia_RAM_Lab/bestwert.txt` (Startwert 43 aus Lauf 151011).
- Monitor: Kopf mit Startetage, Etagen im Lauf, Bestwert/„NEUER REKORD“; Ergebnisbanner nach Laufende. `KEEP_RESULT_WINDOW=true` hält das Fenster ohne Eingaben offen, bis es geschlossen oder das Skript gestoppt wird.
- LEdit-RAM-Karte weicht bei Werte-Offsets von unseren DE-Messungen ab (z. B. INT dort `0x0BF0`, gemessen `+0x31`) → unsere Messungen gelten. LEdit-ROM-Tabellen [DE laut Autor]: Monster `$B4:85C0`/Daten `$B4:8780`, Items `$B4:CF69`/`$B4:D30F`, Zauber `$B3:FA5B`, Gegnergruppen `$B5:C088`; Datensatzaufbau dort nicht dokumentiert.

## Recherche 16.11.2026 (Quellen-Hinweise, alles [US-Decomp/extern, DE ungeprüft])

- Decomp-WRAM-Katalog: `Cellenseres/Lufia2Decomp` → `metadata/memory_map.toml`, `src/cave/ancient_cave.c`, `src/cave/wram.h`.
- **Etagenaufbau** (`Lufia2CaveBuildFloor`): Treppe/Start (`7F:E6AB/AC`, `E6A9/AA`) werden in Schritt 7 geschrieben, Karte erst danach; **`7F:E696` (CAVE_FLOOR) wird erst nach erfolgreichem Aufbau erhöht** → Kandidat für ein sicheres „neue Etage fertig“-Signal (Signatur um `r(0x1E696)` erweitern; Fall 175056).
- Feld/Übergang: `7E:05AC` Map-ID, `05B0/05B1` Zielkachel, `05B3` Reload-Flags, `05B6` Bit0 = generierter Höhlenkopf, `09AA` Übergangsflags.
- Feld-Actors: `7F:E5F6/E61E/E646/E66E` **Wander-Box** (min/max x/y je Slot) → Bewegungsbereich eines Gegners vorhersagbar; `7F:E48E` Gehzähler, `7F:DDAE/DE3E` Feinposition, `7E:0736` Bit5 versteckt.
- Kampf/Kontakt: `7F:F8A2` Kampfergebnis (1 = Höhlen-Niederlage), `7F:F8A3` Quelle (FF = Feldbegegnung), `7E:154E`/`15FE` Gegneranzahl anfangs/übrig (Sieg-Verifikation!).
- Werte: `7E:0A1C` Basiswert-Arbeitsblock (7 Wörter), Capsule-Basiswerte ab Datensatz-Offset 51 (0x33) → Hypothese für Figuren-Basiswerte prüfen; `0A2A` EP bis nächstes Level; `0A8A` Gold (24 Bit); `0A8D` Inventar (96 Wörter, 9 Bit ID + 7 Bit Menge).
- Heilung: `7E:0A2E` „skalierte“ KP-Änderung (passt zu 64 bei Gruppenheilung), `0A37` Ergebnisse je Ziel, `0A0F` MP-Kosten.
- **LEdit** (`pdinklag/LEdit`, Ordner `C#/`, `Documents/`): ROM-Editor mit Adressen für die **deutsche ROM** – Items, Monster, Gegnergruppen, Zauber, IP-Angriffe. Beste Quelle für Ausrüstungs-/Monsterwerte.

## Änderung vom 15.11.2026 (Nachtrag 6: „Kein Pfad“-Erholung und Räummodus bis Etage 20)

Sicherung vor den Änderungen: `Projektübergabe/local_audit/stand_vor_raeummodus_20261115` (Lua + Tests, sha256).

**Auswertung der drei „Pfad nicht gefunden“-Abbrüche [DE, Run-Dateien]:**

| Lauf | Befund |
|---|---|
| `run_20261115_175056` (Screenshot Nutzer, Etage 12) | Treppe (20,27) betreten → Ladebildschirm → neue Etage sichtbar (Pos. 14,21, Truhenmaske 3→0), aber Signatur/Treppe noch alt. Bot plante zur alten Treppe. Die Gegner waren hier **nicht** die Ursache. |
| `run_20261115_151011` (Etage 43) | Etagenwechsel erkannt, Wegsuche unmittelbar danach erfolglos (Karte vermutlich noch unfertig). |
| `run_20261115_115901` | Bodenkante 32:39 hoch dreimal belegt; 2×120 Frames Warten änderten nichts. Gegnerpositionen blieben während des Wartens gleich → Gegner ziehen offenbar nur, wenn Maxim geht [DE beobachtet, eine Stichprobe]. |

**Neu im Bot (offline getestet, Emulator offen):**
- Kante belegt → bis `NO_PATH_SIDESTEP_LIMIT=8`× je Etage ein Ausweichschritt und zurück (Ereignis `no_path_sidestep`); Kontakt dabei = normaler Kampf.
- Sonst → bis `NO_PATH_SETTLE_LIMIT=3`× je Etage bis 240 Frames auf neue Signatur warten, Karte/Türen/Grenzen neu einlesen (Ereignis `no_path_settle`). Erst danach der bisherige Stopp.
- **Räummodus** `CLEAR_UNTIL_FLOOR=20` [Strategie, Nutzerwunsch]: bis Dungeon-Etage 20 jede erreichbare Truhe (auch Schrott, ohne Umweg-/Gegnergrenzen) und jeder erreichbare Gegner (bis 400 Schritte, 900 Jagdzüge je Etage). Gesundheitsgrenzen bleiben; Vollheilung nach Kämpfen gilt im Räummodus auch auf den frühen Etagen. `false` = altes Verhalten.
- `lufia_loot.lua`: `min_value`/`min_score` jetzt über `setting()` (early kann sie überschreiben); Normalwerte unverändert.

Tests: 287 OK. Gegenprobe Truhenszene: Normalmodus öffnet 2 von 3 (Schrott bleibt), Räummodus 3 von 3.

## Änderung vom 15.11.2026 (Nachtrag 5: Kampfwerte im Figurendatensatz)

[DE gemessen]: Guy, Artea und Dekar mit je 7 Werten aus dem Statusbildschirm (Nutzer), alle 21
eindeutig. Die Werte sind 16-Bit-Wörter mit Ausrüstung, Datensatz `0x0BAD + id·0xBE`:

| Offset | Wert |
|---|---|
| `+0x29` | ANG |
| `+0x2B` | ABW |
| `+0x2D` | STR |
| `+0x2F` | BWG |
| `+0x31` | INT |
| `+0x33` | MUT |
| `+0x35` | MGA |

Gegenprobe Maxim (Lv 24): ANG 398, ABW 264, STR 127, BWG 65, INT 47, MUT 120, MGA 55. Das INT passt
zur Nutzerangabe 47. Der Block ab `+0x51` sieht nach Grundwerten aus, ist aber unklar (ABW 0 bei Guy
und Dekar) und deshalb unbelegt.

`heal_use` loggt jetzt `int` und den Pufferwert `buffer` (`0x0A38`) für die Heilformel.

## Änderung vom 15.11.2026 (Nachtrag 4: Klotz-Zauber im Kampf, Gruppenheilung im Feld)

Vorher-Stand: `local_audit/stand_core_hunt_smart_heal_20261115/`. Neue Lernaufnahmen
`battle_learn_20261115_163609` (Klotzkämpfe, Header-Etage 44) und `…_164027` (Feldmenü).

- **Deutsche Core-Namen** aus den Kampfdatensätzen: 167 Lavaklotz (10 KP), 168 Azurklotz (20 KP),
  169 Motzklotz (30 KP), alle Level 50. Beide Feldgruppen stimmten exakt mit den Kämpfen überein.
- **Zielmarken im Kampf** [DE, 2×]: Nach R in Gegnerwahl `0x81`/`0x80` stehen
  `0x1BCB + 4k` (k = 0..5) auf `FF`; vor R alle `0`.
- **Klotz-Zauber**: Zauber `0x08` (US-Name Dragon; deutscher Name ungeprüft) von Artea auf alle Gegner.
  - Kosten 22 MP (79 > 57 > 35).
  - Tötet Lavaklotz und Azurklotz, nicht den Motzklotz.
  - Im Kampfcontroller als Aktion `core` umgesetzt: einmal je Runde, solange ein Core lebt.
    Nur umschaltbare Gegnerwahl zulassen; vor dem letzten A müssen alle 6 Marken gesetzt sein.
  - Nachspielen auf den Abbildern: Artea wählt Index 4 in beiden Kämpfen, wie der Nutzer.
- **Feldmenü auf alle** [DE, 2×]:
  - Im Zielraster (Cursor 10, Auswahlmodus `0x18`) setzt R die Marken `0x11E4 + i` auf `01`;
    A zaubert; die Kosten bleiben gleich (Stärker 8 MP).
  - Ergebnispuffer ab `0x0A37`: je Ziel 3 Byte (Merker `04`, Menge als Wort), hier 4 × 64.
    Zuvor stand dort 128 [Hypothese: auf alle = halbe Einzelmenge].
- **Planer:**
  - vergleicht Einzel- und Gruppenheilung nach nutzbaren KP je MP;
  - Gruppe nur ohne Gefallene, ohne Statuseffekte, nicht bei kritischem Mitglied, und nur mit
    mindestens 2 lohnenden Wunden;
  - Gruppenmenge wird je Figur gelernt (Schlüssel `spell + 0x100`, Startwert halbe Einzelmenge);
  - `heal_use` mit `group=1` loggt alle Ziele und den Pufferwert `0x0A38`.
- **Fehler behoben:** Ein gekappter Messwert hat die Schätzung gesenkt (Strong 40 → 15). Jetzt gilt er
  nur als Untergrenze.
- **Offen:**
  - Heilformel (Nutzer vermutet INT) und INT-Offset im Datensatz;
  - der Motzklotz braucht eine stärkere Antwort;
  - Halbierungsregel bestätigen (Einzelwurf mit Pufferwert);
  - Lauf `run_20261115_151011` endete auf Höhlenetage 43 mit `stop_no_path`, nicht mit dem Tod der
    Gruppe.

**285 Offline-Tests**, noch nicht im Emulator.

## Änderung vom 15.11.2026 (Nachtrag 3: Klotzjagd auf jeder Etage, effiziente Feldheilung)

Stand gesichert: `local_audit/stand_core_hunt_smart_heal_20261115/`. Vor diesen Änderungen wurde kein
eigenes Bundle angelegt. Der Stand davor entspricht `reference_before_full_heal_20261115` plus
Nachtrag 2.

- **Anlass** [DE-Telemetrie]: Run `monitor_20261115_151010`, Header-Etage 33 (= Höhlenetage 32),
  Feldgruppe `168/167/168` sichtbar. Die Jagd war aus, weil sie auf `HUNT_UNTIL_FLOOR = 15`
  begrenzt war.
- **Zuordnung Feldgegner → Kampfarten** über `7E:F756`, Index aus Actor-ID − `0x50` [DE gemessen]:
  - 477 von 478 Kämpfen mit Abstand ≤ 1 passend; eine Abweichung (116 im Feld, 182 im Kampf).
  - Lavaklotz (167) in 5 Kämpfen bestätigt.
  - 168–170 als weitere Cores [US-Tabelle, Hypothese].
- **Klotzjagd** auf jeder Etage (`HUNT_CORES`):
  - Grenzen: bis 90 Schritte, 70 Züge je Ziel, 250 je Etage.
  - Gesundheit: Gruppe ≥ 50 %, jedes Mitglied ≥ 30 %, niemand K.O.
  - Cores haben Vorrang vor näheren Gegnern und Truhen.
  - Normale Gegner weiterhin nur bis Etage 15.
  - Ereignis `hunt_target` mit `core=…;ids=…`.
- **Feldheilung nach Effizienz:**
  - Wahl von Ziel, Zauber und Zauberndem nach nutzbaren KP je MP; Überheilung zählt nicht.
  - Vollheilen: unter 95 % immer; darüber nur, wenn der Zauber zu mindestens 50 % genutzt wird.
  - Dringend (kritisch oder Gruppe unter 60 %): zuerst der Schwächste, Zauber nach Effizienz.
- **Heilmengen** werden im Lauf gemessen (`M.learn`, `M.heal_estimate`):
  - ungekappt = genauer Wert, gekappt = Untergrenze;
  - Startwerte: Strong 40, Stärker 110, Champion 250, Valor 80 [Hypothese aus DE-Läufen].
  - DE-Befund aus 131 Heilungen: Strong von Maxim liefert wiederholt identische Werte (z. B. 15 × 55),
    von Artea deutlich mehr (bis 171). Die Menge hängt also von der zaubernden Figur ab und streut
    kaum.
  - `heal_use` loggt jetzt `max`, `capped`, `expected` und `level`.
- **Offen:**
  - Gruppenheilung im Feldmenü (L/R): Menüprotokoll und Aufteilung der Heilung auf mehrere Ziele
    sind deutsch ungemessen.
  - Die Heilformel selbst (abhängiger Wert der Figur) ist unbekannt.

**276 Offline-Tests**, noch nicht im Emulator.

## Änderung vom 15.11.2026 (Nachtrag 2: Vollheilung ab Etage 20)

Vorher-Bundle: `local_audit/reference_before_full_heal_20261115/`.

- **Auslöser** [Strategie, Nutzerwunsch]: Ab der echten Höhlenetage `FULL_HEAL_FROM_FLOOR = 20`
  heilt die Feldversorgung jede Wunde bis 100 %, auch wenn die bisherigen Schwellen
  (60 % Gruppe, 35 % Einzelner) nicht greifen.
- **Zauber und Reserve:**
  - Nur Strong, Stärker und Champion; Valor nur, wenn es dringend ist.
  - Die Rally-Reserve bleibt erhalten; ein Heilfeld in Reichweite hat weiterhin Vorrang.
- **MP-Items:**
  - Beim Vollheilen gibt es Zauberkrug oder Zaubertrank erst, wenn auch ohne Rally-Reserve
    niemand mehr den billigsten Heilzauber bezahlen kann.
  - Die Regel steht in `lufia_field_spells.lua` als `M.mp_need`.
- **Was unverändert bleibt:** KP-Tränke folgen weiter den alten Schwellen.
- **Voraussetzung und Abschalten:** Der Modus braucht eine bekannte Startetage (Header oder
  `START_DUNGEON_FLOOR`); mit `nil` ist er aus.
- **Ereignisse:** `full_heal_mode` beim Umschalten; `spell_start` trägt jetzt `top_off=0/1`.

**266 Offline-Tests**, noch nicht im Emulator.

## Änderung vom 15.11.2026 (Nachtrag: Kampfcontroller)

- Neues Modul `lufia_battle_control.lua`: Heilzauber auf alle (L/R), Zorn-Attacken bei
  ausreichender Anzeige, Sog bei knappen MP.
- Jeder Schritt wird vor dem Bestätigen im WRAM geprüft; bei Abweichung bricht der Bot mit B ab
  und greift normal an.
- Speicheradressen aus zwei deutschen Lernaufnahmen.

**260 Offline-Tests**, noch nicht im Emulator. [Details](KAMPFCONTROLLER_2026-11-15.md).

## Änderung vom 15.11.2026 (Kampfmenü-Anleitung, Lernrekorder, Schleifen-Fix)

- **Kampfmenü-Bedienung** laut Nutzer dokumentiert, mit Befehlsrad und Zielwahl per L/R.
- **Neuer Lernrekorder:** Beim Selbstspielen in der Pause speichert er zu jeder
  Tastenkombination ein WRAM-Abbild. Die Kampfmenü-Adressen sind noch offen.
- **Pendeln zwischen Truhe und Treppe behoben** (Lauf 001421, Etage 2).

**250 Offline-Tests.** [Details](KAMPFMENUE_LERNREKORDER_2026-11-15.md).

## Änderung vom 14.11.2026 (Nachtrag: Team-Ausrüstung, Truhenrundgang, Gegnerjagd)

- **Ausrüstung:**
  - Kein Menügang ohne Ausrüstung im Inventar; Ringe und Steine ab Laufbeginn.
  - Gemessener Fehler beim Ringtausch behoben (`0x0A06` zeigt noch das alte Teil).
  - Ringe und Steine werden aufs ganze Team verteilt.
- **Frühphase bis Etage 15:** fast alle Truhen; Bonus 100 auf Etage 1, je Etage 5 weniger.
  Gegnerjagd bei guter Gesundheit, wenn möglich von hinten.
- **Truhen am Weg** (höchstens 6 Zusatzschritte) werden zuerst geöffnet.
- **Blickrichtung [DE]:** `0x0692 + Slot`. Der Erstschlag-Zusammenhang ist noch ungemessen und
  wird jetzt protokolliert (`contact_facing`).
- **Kampfmenü:** Mehrfachziel per L/R [US]. Das Kampfmenü braucht weiter deutsche Kampf-Snapshots.

**247 Offline-Tests.** [Details](TEAM_AUSRUESTUNG_ROUTEN_JAGD_2026-11-14.md).

## Änderung vom 14.11.2026

- **Neues Monitor-Dashboard:** Farben plus Klartext, ruhigere Aktualisierung, deutsche
  Itemnamen, Laufzähler und Ereignisliste.
- **Analyse der Kampftode:** Die Party geht ohne Heilitems und mit niedrigen KP in Kämpfe,
  liegt im Level zurück, und Zorn-Attacken sowie MP bleiben ungenutzt. Die MP bleiben
  liegen, weil in diesen Läufen kein Heilzauber gelernt war (Dashboard: „Heilzauber: –“).
  Ein Botfehler liegt dabei nicht vor.
- **Nachbesserung:** Text ohne grauen Hintergrund. Es gibt nur noch die Knöpfe
  „Bot Pause / Weiter“ und „Kampf-Snapshot“.
- **Offen:** Für den Kampfcontroller fehlen deutsche Kampf-Snapshots mit Tastennotiz.

**238 Offline-Tests.** [Details](DASHBOARD_KAMPFANALYSE_2026-11-14.md).

## Änderung vom 13.11.2026 (Nachtrag: automatische Itembewertung)

Der Truhenwert von Ausrüstung kommt jetzt aus ROM-Werten (Stats und Zorn-Attacke).
- Er bemisst sich an der Verbesserung für den besten Träger in der aktuellen Party.
- Weitere Exemplare und Teile ohne Träger erhalten 2; feste Ausnahme: Dekarschwert.
- Deutsche Item- und IP-Namen sowie IP-Kosten stammen aus der deutschen ROM.
- Die Prüfliste liegt lokal als Excel-Datei vor.

**237 Offline-Tests.** [Details](ITEMBEWERTUNG_2026-11-13.md).

## Änderung vom 13.11.2026

- **Läufe:** Etage 30 und Etage 21 erreicht, beide endeten mit Tod im Kampf. Ringe/Steine
  (3×) und Ex-Magic sind im deutschen Spiel abgenommen.
- **Treppenhänger behoben:** Eine Truhe unter einem unteren Türportal sperrte den einzigen
  Zugang; die Ausnahme ist bewusst eng und ändert 4 von 231 Routen.
- **Stat-Items:** Neu werden sie benutzt (Körper → Dekar, Geist → Artea).
- **IP:** `+0xBC` ist deutsch als IP-Anzeige gestützt.

**232 Offline-Tests.** [Details](LAUFBEFUNDE_STATITEMS_2026-11-13.md).

## Änderung vom 12.11.2026 (Nachtrag 2: verstecktes Heilfeld)

Die Position des Heilfelds steht im Höhlen-Header bei `0x1E6AD/AE` (`FF FF` = keins).
- *Belege:* In 10 von 171 deutschen Etagen-Dumps steht dort eine Position, und alle zeigen
  auf Gras. Beide beobachteten Heilungen lagen genau dort.
- *Wirkung:* KP der Lebenden voll, MP unverändert, keine Wiederbelebung.
- *Bot:* Er steuert das Feld bei KP-Bedarf an (höchstens 90 Schritte) und schneidet das Gras.
  Bis dahin spart er Tränke, Heilzauber und MP-Items, solange niemand kritisch ist.

**227 Offline-Tests**; Emulatorabnahme offen. [Details](HEILFELD_2026-11-12.md).

## Änderung vom 12.11.2026 (Nachtrag: Ringe/Steine, MP-Items, Miracle)

Nach „Optimal“ legt der Bot jetzt passende Ringe und Steine an. Optimal selbst lässt diese
Slots aus. Die Itemdaten kommen schreibgeschützt aus der ROM und werden im Spiel gegen die
getragene Ausrüstung validiert. Verfluchte Items sind ausgeschlossen. Der Menüweg stammt aus
der US-Decomp und wird vor jedem A geprüft. Magic jar, Hi-Magic und Ex-Magic füllen gezielt
die MP von Zaubernden auf, die keinen Heilzauber mehr bezahlen können. Miracle belebt, wenn
kein Regain mehr da ist. IP werden nur passiv protokolliert. Der Bot lädt jetzt zehn
Hilfsmodule. **222 Offline-Tests**; Emulatorabnahme offen. [Details](ITEMS_RINGE_MP_2026-11-12.md).

## Änderung vom 12.11.2026

Der Etage-20-Abbruch (`stop_no_path`) ist am Snapshot nachgestellt und behoben: Eine
Truhe blockierte eine Gangmündung, und die Oberrandregel kannte weder Gras `18` noch ein
Oberrandfeld über einer Truhe. Die örtlich begrenzte Ergänzung findet 100 Schritte; kein
real ausgeführter Schritt wird neu verboten. Die Heilitem-Liste wird jetzt direkt über
Oberkante und Zeile navigiert, mit genau einer geprüften Markierung. Lauf `185603`
erreichte Etage 23 und endete mit Tod. Er enthält 15 verifizierte deutsche Strong-Casts,
aber MP-Items und Miracle blieben ungenutzt. **202 Offline-Tests**; Emulatorabnahme offen.
[Details](RAUMVERBINDUNG_INVENTAR_2026-11-12.md).

## Änderung vom 11.11.2026

**Neuester Nachtrag – Heilzauber und Tempo:** Strong, Stronger, Rally und Valor bleiben
auch nach Etage 40 priorisiert. Das neue neunte Hilfsmodul `lufia_field_spells.lua`
versucht Feldheilung/Wiederbelebung vor den Items, mit geprüftem Magier, Einzelziel,
MP-Verbrauch und KP-Anstieg. Der Menüpfad ist US-quellengestützt und offline geprüft;
deutsche Emulatorabnahme steht aus. Kampfpausen brechen jetzt bei gelöschtem
Kampfmarker frühzeitig ab. **189 Offline-Tests** bestehen. Die ältere Aussage unten über fehlende Zauber gilt für
die Fassung vor diesem Nachtrag. [Kosten, Ablauf, Quellen und Grenzen](HEILZAUBER_TEMPO_2026-11-11.md).

**Neues Ziel Etage 99:** Der abgeschlossene neue Lauf endet auf der 16. beobachteten
Etage bei der Begegnung `(24,33) → (24,34)` gegen zwei Skelettor. Vorher waren Maxim
und Dekar ausgefallen, Selan hatte 4 und Artea 3 KP; Kraftwasser war leer. Insgesamt:
27 Kampfbeginn-Ereignisse, 26 empfangsbestätigte Truhen, 13 Heilungen und 13 beendete
Optimal-Durchgänge. Der Lauf war manuell unterstützt. Lavaklotz ist jetzt im deutschen
Trace mit Art-ID **167** und 10 Max-KP belegt; ein EXP-Zuwachs von 2222 passt zum
US-Red-Core. Die Feldzuordnung ist noch nicht validiert.

Neue Teständerungen: Zielkalibrierung auf Dungeon-Etage 99, geprüfter Menürahmen für
Regain-Wiederbelebung und Hi-/Ex-Potion, eng begrenzte Versorgungstruhen trotz
angeschlagener Party, klarere Item-Grundwerte und beobachtende Feldgegner-Kandidaten.
**166 Offline-Tests bestehen**; die neuen Itempfade und der Schleifenschutz sind noch
praktisch zu erproben. Miracle/MP-/Heil-/Wiederbelebungszauber, aktive Core-Jagd und
ein differenzierter Kampfcontroller fehlen weiterhin. Eine blaue übersprungene Truhe
ist gemeldet, aber in den 52 Truheneinträgen dieses Runs noch nicht identifiziert.
[Auswertung, Karte, Werte und nächste Schritte](STRATEGIE_99_ITEMWERTE_2026-11-11.md).

**Navigationsnachtrag:** Der neue Lauf sammelt auf den ersten drei beobachteten Etagen
alle zehn sichtbaren Truhen empfangsbestätigt ein. Vier Optimal-Durchgänge enden regulär,
davon drei mit je einem Slotwechsel. Auf der vierten Etage verursacht ein beweglicher
Gegner wiederholte Routenwechsel zur gleichen Truhe; der Nutzer befreit den Bot manuell.
Ein neuer Schleifenschutz hält nach erkannter Wiederholung höchstens acht weiterhin
geprüfte Routenschritte fest und beendet erfolglose Erholung begrenzt. Die Zielanzeige
unterscheidet jetzt tatsächlich ausgeführte Truhen- und Treppenwege. **157 Offline-Tests
bestehen**, einschließlich Wiedergabe bis zur Zieltruhe. Eine neue Emulatorabnahme des
Schleifenschutzes fehlt. [Befund und Änderung](NAVIGATION_SCHLEIFENSCHUTZ_2026-11-11.md).

**Nach dem ersten v1.7.8-Versuch:** Der Optimal-Controller brach vor der Bestätigung von
Maxim ab. Zwei deutsche WRAM-Snapshots belegen einen veralteten globalen Menüindex 6 bei
korrekter Cursorposition 0/0. **Ahnenhöhlen-Bot v1.7.9** prüft stattdessen die aktive
Cursorposition und anschließend den tatsächlichen Charakterzeiger. Startdatei, Konsole,
Overlay und Monitorfenster tragen den neuen Namen. Ein zweiter Versuch erreicht korrekt
Maxims Befehlsmenü; dessen gemessenes **1 × 5-Raster** wird inzwischen ebenfalls akzeptiert.
Die Menüfixes wurden zunächst mit **150 Offline-Tests** einschließlich vier deutscher
Menü-Fehlersnapshots geprüft; die inzwischen ausgeführten Durchgänge sind oben erfasst.
[Fix und Startdatei](V1_7_9_AUSRUESTUNGSFIX_2026-11-11.md).

Der Nutzer priorisiert unmittelbar mehr Truhen, Gegnernamen im Monitor und regelmäßiges
„Optimal“. Eine neue Ablehnungsprotokollierung je Truhe wird ausdrücklich nicht benötigt.
Die neue **v1.7.8-Testfassung** setzt dies um: Sammelbonus bis Dungeon-Etage 40, begrenzte
Umwege und einzelne Gegnerkontakte statt pauschaler Gegnerfeldsperre, gewichtete Wege,
Loot auch auf der Ziel-Etage und ein begrenzter Ausrüstungscontroller. Standardziel ist die
vierzigste beobachtete Etage; für den ersten kurzen Test auf 3 oder 10 stellen.

Die ursprüngliche v1.7.8 bestand **144 Offline-Tests**, scheiterte im ersten praktischen
Versuch aber an der oben korrigierten Auswahlprüfung. Ein vollständiger neuer Lauf und
Vergleich fehlen noch. Echte deutsche Namen **Kobold** und **Motte** samt Art-IDs 18 und 76 wurden aus vorhandenen
deutschen Kampfsnapshots gelesen; die Namen stehen direkt im Datensatz. Das löst noch keine
Feldgegner-Zuordnung oder Lavaklotz/Core-Frage. Der Optimal-Controller wurde simuliert geprüft,
sein vollständiger deutscher Menüablauf braucht den praktischen Versuch.

Die acht Hilfsmodule umfassen jetzt zusätzlich `lufia_equipment.lua` und
`lufia_navigation_guard.lua`. Start, Grenzen,
Referenzbundle und Tests: [v1.7.8-Dokumentation](V1_7_8_TRUHEN_GEGNER_AUSRUESTUNG_2026-11-11.md).
Danach folgen Emulator-Reset, IPC und Gymnasium; eine RL-Trainingsumgebung existiert weiterhin
nicht. Die folgenden Angaben vom 10.11. beschreiben die **v1.7.7-Basis**.

## Belegter Ausgangsstand vom 10.11.2026 (v1.7.7)

- **Bot/Module:** v1.7.7 liest Party-KP/MP/Level, Inventar, Ausrüstungsslots, Zauber, Kapselmonster sowie Truheninhalt/-flags; Live-Monitor und Recorder laufen mit. Navigation, einfache Kämpfe, Kraftwasser-Heilung und das Öffnen gewöhnlicher Truhen funktionieren im beobachteten Lauf. Das Kapselmonster ist ein automatisch handelnder Begleiter, kein fünfter Menücharakter. Details: [v1.7.7-Befunde](HEILUNG_TRUHEN_KAPSEL_2026-11-10.md).
- **Praxisnachweis:** In einer abgeschlossenen lokalen Aufnahme wurden neun Etagenwechsel bis zur zehnten beobachteten Etage, 16 Kämpfe, elf bestätigte Kraftwasser-Anwendungen und neun empfangsbestätigte Truhenöffnungen protokolliert. Von 42 geschlossenen Truhen auf den neun durchlaufenen Etagen wurden neun geöffnet. Das ist **ein Lauf**, keine Quote. Der Nutzer berichtet außerdem ein Erreichen von Etage 14 in einem weiteren Lauf; dessen vollständige Telemetrie ist hier nicht ausgewertet.
- **Blaue Truhe:** Die zehnte Etage der abgeschlossenen Aufnahme enthielt eine blaue Truhe. `TARGET_FLOOR=10` stoppte sofort beim Ankommen; deshalb wurde dort kein Zielvergleich mehr getroffen. Der vom Nutzer berichtete anders gelagerte Fall auf Etage 14 muss gesondert anhand seines Logs geprüft werden.
- **Offen:** Truhenroutine lehnt heute bei einem Gegnerfeld, mehr als zwei Nahfeldern, niedriger Party-KP, mehr als 60 Modellschritten Umweg oder unklarem Pfad hart ab. Hohe Fundpunkte umgehen das nicht. Ausrüstung wird noch nicht automatisch auf „Optimal“ gestellt; der Nutzer hat einen Menüpfad manuell beobachtet. Heilzauber/MP-Items, Wiederbelebung und gezielte Gegnerwahl fehlen. „Lavaklotz“ ist als deutscher Gegnername gemeldet; die Gleichsetzung mit einer englischen Core-ID ist unbestätigt.
- **RL:** `training/rewards.py` enthält nur einen Reward-Baustein. Emulator-Reset, Lua-/Python-IPC, Gymnasium-Umgebung und trainierter Agent existieren noch nicht. Die priorisierte [RL-Architektur und Umsetzungsroadmap](RL_ARCHITEKTUR.md) beschreibt konkrete Schnittstellen, Options und Abnahmekriterien. Die ältere [Roadmap](ROADMAP.md) und der [RL-Entwicklungsplan](RL_ENTWICKLUNGSPLAN.md) sind historische Planungsstände.
- **Privat bleiben:** ROM, Savestates, WRAM-Dumps, ungeprüfte Rohlogs und lokale Pfade. Die `.gitignore` ist konservativ; vor späterer GitHub-Veröffentlichung alle tatsächlich erfassten Dateien prüfen. Hier wurde kein Repository veröffentlicht.

**Ab hier: historischer Forschungsstand vom 07.11.2026.**

## 1. Was bereits funktioniert

- **v1.7 – Meilenstein:** Etage 10 wurde mit einem Vierer-Team **vollständig autonom** erreicht. Der Benutzer griff nicht ein. Das Log zeigt neun Etagenwechsel und acht Begegnungen/Kämpfe; der Bot versuchte zu fliehen. Das ist ein Proof of Concept, **keine** nachgewiesene hohe Erfolgsquote.
- **v1.7.1:** Navigation merkt sich gefährliche Bewegungsübergänge; ein CSV-/Binär-Run-Recorder und ein Jupyter-Viewer wurden ergänzt. Wiederholte Fluchten an einer blockierten Tür können noch zu einem kontrollierten Stopp führen.
- **v1.7.2:** Experimenteller `A`-Angriffsmodus und Test für obere Raumrandkacheln. Die erste Randheuristik führte teilweise zu sehr schlechten Routen und Hin-und-her-Laufen.
- **v1.7.3 – aktuell funktionierende Entwicklungsfassung:** Gewichtete Auswahl zwischen BFS-Routen, eingeschränkte Begehbarkeit der oberen `0x10`-Raumreihe, längere Kampfeingabezyklen; die Navigation klappt im aktuellen Test gut. Mit vier lebenden Charakteren wurde **Level 4** beobachtet. Der Bot hat mehrere Etagen durchquert und Gegner besiegt. Der aktuelle Lauf wurde in der Nähe einer **blauen Truhe** angehalten und als Savestate gespeichert. **Etage 10 mit v1.7.3 ist nicht bestätigt.**
- Grasbüschel werden mit `B` beseitigt, anschließend wird die Bewegung verifiziert.
- Türpassagen und Treppenziele werden im laufenden Spiel aus RAM-Daten erkannt.
- Run-Recorder und Jupyter-Viewer können Karten, Wege und Ereignisse einzelner Runs darstellen. Gegnerpositionen liegen für protokollierte Zeitpunkte vor, nicht für jeden Emulator-Frame.

## 2. Umgebung und Bedienung

- Spiel: *Lufia II*, **deutsche SNES-ROM** (ROM-Datei privat halten).
- Emulator: **BizHawk / EmuHawk 2.11.1**, Tools → Lua Console.
- Botsteuerung über `joypad.set(...)` und `emu.frameadvance()`; RAM wird mit `memory.read_u8(..., 'WRAM')` beobachtet. Die bisherige Bot-Architektur **schreibt nicht direkt in Spiel-RAM**.
- **Nur ein steuerndes Lua-Skript gleichzeitig.** Reine Mess-/Overlay-Skripte können ggf. parallel laufen, sofern sie keine Tasten senden und keinen konkurrierenden Frame-Loop erzeugen.
- Lokales Arbeitsverzeichnis des Projekts bislang `C:\Users\Alexander\Desktop\Lufia_RAM_Lab`. Dieser persönliche Pfad steht teils fest in Skripten und Notebooks. **Vor einer öffentlichen Veröffentlichung konfigurierbar/relativ machen.**
- Für Tests Savestates erhalten, insbesondere vor der blauen Truhe und vor problematischen Kämpfen.

## 3. Architektur des Bots

1. **Konfiguration:** Ziel-Etage, Bewegungs- und Wartezeiten, Kampfmodus (`attack` / `flee`), Gegner-Risikostrafen, Recorder, experimentelle Kachelregeln.
2. **RAM-Adapter:** Maxim, Treppe, Feldraster, aktive Gegner, Kampfmarker lesen.
3. **Kartenmodell:** echte Kartenregion gegen uninitialisierte `0x00`-Außenbereiche abgrenzen; Türen, Sonderportale, Gras und obere Raumkanten modellieren.
4. **Navigation:** BFS-Pfade mit verschiedenen Gegnerrestriktionen; in v1.7.3 Auswahl anhand Weglänge plus Risikostrafe. Nach jedem Schritt Position lesen und neu planen; mögliche Blockaden merken.
5. **Aktionssteuerung:** `joypad.set` für Richtung, Gras mit `B`, im Kampf `A` oder Flucht; Aktionen werden anhand des tatsächlichen RAM-Zustands überprüft.
6. **Etagen-/Zustandskontrolle:** Etagenwechsel, Ladephasen, Kampf, Tot-/Ausgangsposition, Aktionenlimit und Stopps.
7. **Recorder:** CSV-Ereignisse und BIN-Snapshots nach Etagen; Python/Jupyter kann diese importieren und visualisieren.

**Wichtigste offene Architekturverbesserung:** Navigation, Risikoabschätzung, Ressourcenstrategie, Kampf- und Menüsteuerung als getrennte Komponenten behandeln. Bei späterer Umstrukturierung die funktionierende v1.7.3 vorher einfrieren.

## 4. RAM-Adressbuch – aktueller belastbarer Stand

**Adressnotation:** `7E:xxxx` ist WRAM-Bank 7E; `7F:xxxx` ist Bank 7F. Bei BizHawks zusammenhängender 128-KiB-`WRAM`-Domain entsprechen Bank-7F-Adressen dem Offset `0x10000 + xxxx` (z. B. `7F:E733` → `0x1E733`). 16-Bit-Werte sind Little Endian. Für anders konfigurierte Domains nicht blind dieselben Zahlen verwenden.

### 4.1 Karte, Spieler, Gegner, Treppe

| Bedeutung | BizHawk-WRAM-Offset | Evidenz / Hinweis |
|---|---|---|
| Feldkacheln | `0x4000 + 96*y + x` | Empirisch validiert; 96 × 84 = 8064 Kacheln; 8192-Byte-Dump hat 128 zusätzliche Bytes |
| Maxims X | `0x06BA` | Empirisch validiert |
| Maxims Y | `0x06E2` | Empirisch validiert |
| Treppen-X | `0x1E6AB` | Empirisch validiert |
| Treppen-Y | `0x1E6AC` | Empirisch validiert |
| Start-/Spawn-X,Y | `0x1E6A9`, `0x1E6AA` | In aktueller Bot-Version genutzt |
| Kampf aktiv | `0x0A13 == 0xFF` | Praktisch brauchbar; kein separat bestätigter Siegmarker |
| Actor-ID (Slot `i`) | `0x05FA + i` | Actor-Arrays, bis 40 Slots |
| Actor-State (Slot `i`) | `0x0622 + i` | Bei Testgegnern Bit `0x04` = inaktiv; Sieg und Flucht dadurch **nicht unterscheidbar** |
| Actor-X / Actor-Y | `0x06BA + i` / `0x06E2 + i` | Gegnerpositionen dynamisch lesen; Slots typischerweise ab `i=8` |

**Feldwerte:** `0x00` häufig Boden, `0x01` dynamisch belegter Boden; `0x08` Gras → nach `B` meist `0x00`; `0x18` Gras → nach `B` `0x10`; `0x03` Truhenkandidat. `0x10` ist **kontextabhängig** und in einer oberen Raumrandreihe begehbar, sonst teils Wand. `0x20`/`0x30` treten in Türmustern auf. Nicht einen Bytewert isoliert und überall gleich als „begehbar“ behandeln.

**Türen:** Bekannte Muster A/B nutzen eine linke begehbare Spur über vier vertikale Kacheln; einige Eintrittskacheln (`0x10`) sind passierbar. Globale `0x00`-Flächen außerhalb der eigentlichen Räume sind kein freier Boden. Ein besonderer linker Streifen `x < 6` wird vom Navigator ausgeschlossen.

### 4.2 Aktuelle und maximale KP – durch gezielte Messung bestätigt

Fünf vollständige WRAM-Snapshots vom 7.11.2026: In Snapshot 04 hatte Maxim **33/62 KP**, in Snapshot 05 nach **einem Kraftwasser** **62/62 KP**. Die anderen Gruppenmitglieder blieben unverändert. Charakterdatensatz-Abstand `0xBE`; Max-KP-Adresse = aktuelle KP-Adresse + `0x14`.

| Charakter | Aktuelle KP | Maximale KP | Gemessener Wert |
|---|---|---|---|
| Maxim | `7E:0BBE` | `7E:0BD2` | 33/62 → 62/62 |
| Selan | `7E:0C7C` | `7E:0C90` | 28/45 |
| Artea | `7E:0DF8` | `7E:0E0C` | 32/81 |
| Dekar | `7E:0F74` | `7E:0F88` | 38/102 |

**Geltungsbereich:** Für diese Teamkonstellation im deutschen ROM bestätigt. Bei anderen Charakteren, Reihenfolgen, toten Charakteren oder anderen Modi Zuordnung erneut prüfen. Außerhalb des Feld-/Menüzustands keine unvalidierten RAM-Werte als HP verwenden.

### 4.3 Inventar – verifiziert

- **96 Slots** ab `7E:0A8D`, je **2 Byte** (`u16`, little endian).
- `item_id = word & 0x01FF`; `quantity = word >> 9`.
- **Kraftwasser**: Item-ID `0x002`; erster Slot `0x1402` bedeutet 10 Stück. Nach einer Heilung `0x1202` = 9 Stück.
- Nach dem Öffnen der blauen Truhe erschien das **Blitzschild** als Inventareintrag `0x0308` (Item-ID `0x108`, Anzahl 1).
- Nach dem Öffnen der braunen Truhe erschien der **Ohrschmuck** als `0x0343` (Item-ID `0x143`, Anzahl 1).
- **Beachte:** Inventar-Slotpositionen können sich ändern, sobald weitere Items hinzukommen; für Menüautomatik nicht dauerhaft „Kraftwasser ist immer Eintrag 1“ voraussetzen.

### 4.4 Truhen vor dem Öffnen erkennen – verifiziert

Daten in Bank 7F, durch Vorher-/Nachher-Snapshots und öffentliches Decomp gestützt:

| Feld | Adresse / Kodierung |
|---|---|
| Anzahl | `7F:E734` (`u8`) |
| Geöffnet-Flags | `7F:E733` (`u8`, Bit `i` entspricht Truhe `i`) |
| X-Position | `7F:E736 + i` |
| Y-Position | `7F:E73E + i` |
| Belohnung | `7F:E746 + 2*i`, `u16le` |
| Blaue Truhe | Belohnungswort mit gesetztem `0x4000`-Flag (im Test bestätigt und Decomp-basiert) |
| Zauber | Belohnungswort mit `0x8000`-Flag (Decomp/Itemtabelle; als separates Kennzeichen behandeln) |

**Kontrollierter Truhentest** (`lufia_chest_lab_20261107_171534`): `open_mask` = `0x00` vor dem Öffnen → `0x01` nach Blau → `0x05` nach Braun (Bits 0 und 2). Selbst nach dem Öffnen konnten einzelne `field_grid`-Kacheln `0x03` behalten: **Die Kachel allein ist kein verlässliches Geöffnet-Flag.**

| Index | X,Y | Belohnungswort | Item | Offen nach Test? |
|---:|---|---|---|---|
| 0 | 18,27 | `0x4108` | **Blitzschild / Bolt shield (blau)** | Ja |
| 1 | 37,22 | `0x801D` | Rally (Zauber; EN-Name) | Nein |
| 2 | 9,43 | `0x0143` | **Ohrschmuck / Ear jewel (braun)** | Ja |
| 3 | 21,51 | `0x800E` | Drowsy (Zauber; EN-Name) | Nein |
| 4 | 10,61 | `0x0041` | Kukri (EN-Name) | Nein |

**Geltungsbereich:** Eine Etage mit fünf Truhen sauber untersucht; Struktur besitzt acht Eintragsplätze. Sonderräume und andere Generatorvarianten separat prüfen. „Blau“ ist bei einem Testobjekt direkt bestätigt, sonst durch Decomp gestützt.

## 5. Steuerung – bekannte und noch unvollständige Abläufe

### Navigation

- Richtungsbewegungen über Lua-Joypad; nach einem Schritt Koordinate kontrollieren.
- Gras blockiert bei `0x08`/`0x18`; Ausrichtung und `B`, danach Tileänderung prüfen.
- Im Feld können Gegner die Bewegung auslösen; Gegner bewegen sich teilweise nur, wenn Maxim bewegt wird.

### Kampf

- **v1.7.3** nutzt `COMBAT_MODE='attack'`: Im ersten Eingabezyklus grob **5 × A** (Kampfmenü + vier Charaktere), danach **4 × A** pro weiterem Zyklus, mit Pausen für Animationen.
- Diese Eingabezyklen sind **keine** zuverlässige Zählung tatsächlicher Kampfrunden. Bei vier Helden, Kapselmonster und mehreren Gegnern können Animationsfolgen lange dauern.
- Ende des Kampfmarkers → vorläufig `A` halten, um XP-/Level-up-Bildschirme zu bestätigen. Der Bot erkennt **Sieg, Escape und Ergebnisphase noch nicht separat**.
- Gegner, der einen engen Durchgang blockiert, sollte künftig eher gezielt bekämpft werden; v1.7.1-Flucht führte teils zu immer neuen Begegnungen oder kontrollierten Stopps.

### Heilmenü – **manuell verifiziert, noch nicht programmiert**

1. `X`: Menü öffnen.
2. `A`: Tasche.
3. `A`: „NUTZ“ auswählen.
4. `A`: Kraftwasser auswählen.
5. `A`: Verwendung/Charakterauswahl öffnen (Cursor beginnt auf **Maxim**).
6. `A`: Maxim heilen; Cursor bleibt auf Maxim, Vorrat sinkt um 1.
7. Charaktere im **2×2-Raster**: oben links Maxim, oben rechts Dekar, unten links Selan, unten rechts Artea. Richtungswechsel und `A` pro Heilung.
8. Mit wiederholtem `B` zurück: Charakterauswahl → Itemauswahl → „NUTZ“ → Tasche → Oberwelt (Anzahl und Verhalten am echten Menüzustand verifizieren).

**Zuverlässige Implementierung:** Vor jedem Verbrauch HP und verfügbaren Vorrat prüfen, nach jedem Verbrauch sowohl HP-Anstieg als auch Vorratsabnahme bestätigen. Menü-/Kampfzustände berücksichtigen, nicht blind A/B senden. Zunächst konservativ bei signifikant fehlenden HP oder erwarteter Todesgefahr heilen; genauen Schwellenwert später empirisch optimieren.

### Truheninteraktion – noch offen

Truhenposition und Inhalt lassen sich im RAM lesen. **Anlaufen, richtiges Ansehen, Öffnen, Dialog bestätigen und Erfolg verifizieren** müssen noch in einem kontrollierten Test geklärt werden. Je nach Eingabesequenz darf der Bot nicht versehentlich über Truhen laufen oder Kämpfe initiieren.

## 6. Run-Recorder und Jupyter-Viewer

- **v1.7.1–v1.7.3:** CSV-Ereignisse (`run_YYYYMMDD_HHMMSS_events.csv`) und binäre Etagensnapshots.
- Jupyter `Lufia_Run_Recorder_Viewer_v1_0.ipynb` kann importieren und Run-Ordner (`runs/run_001` ...) anlegen.
- Typische Ereignisse: `floor_start`, `floor_change`, `move`, `grass_cut`, `battle_start`, `battle_end`, `encounter_edge_blocked`, `stop_no_path`, `success`.
- Pro Skriptneustart beginnt die beobachtete Etagenzählung wieder bei 1; ein im Spiel laufender Run kann deshalb über mehrere Recorder-Aufnahmen verteilt sein. Den tatsächlichen Dungeon-Floor ggf. separat erfassen.
- Viewer visualisiert **Feldwerte**, keine originale SNES-Grafik; Truhen am besten aus Header/Bitmaske statt nur `0x03` ermitteln.
- **Ausbaubedarf:** Präziser Verlauf der Gegnerpositionen, HP/MP/Level, XP, Item-Zuwachs/-Verbrauch, Dialog-/Menüphasen und Kennzahlen pro Run.
- Ein dauerhaft reproduzierbarer Versuchsaufbau sollte Emulatorversion, ROM-Hash (nicht die ROM selbst), Bot-Version, Datum, Start-Savestate und Konfiguration speichern.

## 7. Bekannte Schwachstellen und Sonderfälle

| Problem | Befund | Status / nächster Schritt |
|---|---|---|
| Start direkt auf Treppe | Selten; der reine Zielkoordinaten-Check löst keinen Etagenwechsel aus | Einmal vom Feld weg und wieder auf Treppe gehen, Bewegung verifizieren; in v1.7.1 noch Fehler |
| Gegner versperrt Engstelle | Flucht entfernt den Gegner nicht, dadurch Wiederholung / unmöglicher Pfad | Angriffsmodus vorhanden; Kampf-/Risikowahl später intelligenter machen |
| Routenflattern | v1.7.2 wechselte etwa zwischen 41- und 90-Schritt-Routen | v1.7.3 gewichtet Routen und Rückwärtsschritte; weiter testen |
| Oberste Raumreihe | `0x10` kann auf der oberen Reihe begehbar sein | v1.7.3 lässt die Reihe kontextabhängig zu, aber nicht weiter oberhalb durch Wände |
| Lange Kämpfe | Viele Animationen, `MAX_CYCLES` erreicht trotz späterem Sieg möglich | In v1.7.3 mehr Wartezeit; noch richtige Kampfrunden-/Ergebnisphasenerkennung nötig |
| Keine Heilung | Vierer-Team kann gleichzeitig auf etwa halbe HP fallen | **Nächster Schwerpunkt**: HP-Leser + sichere Kraftwasser-Automatik |
| Truhen ignoriert | Auch seltene blaue Truhen werden für den Treppen-Sprinter ausgelassen | Zuerst gefahrlose blaue und günstige Truhen annehmen; Itemwerte später gewichten |
| Keine Ausrüstung | Gefundene Waffen/Rüstung werden noch nicht angelegt | Inventar und Ausrüstungsslot-Mechanik weiter erforschen |

## 8. Nächste Entwicklungsphasen (priorisiert)

### A. `v1.7.4`: Heilung und sicherer Kampfabschluss

1. HP-Leser für vier Charaktere mit Werte-Plausibilitätsprüfung.
2. Kraftwasser-ID `0x002`, Slot- und Vorratsprüfung.
3. Menü-State-Machine für **eine** kontrollierte Heilung; zunächst am Savestate testen, danach maximal einige Versuche pro Besuch.
4. Erfolg an **HP- und Inventaränderung** prüfen; bei abweichendem Menü oder unerwartetem Zustand stoppen und protokollieren.
5. Später Kampfende/XP-/Level-up-Dialog vom tatsächlichen Feldzustand unterscheiden.

### B. `v1.7.5`: Truhen-Navigation

1. Truhentabelle und Öffnungsflags live lesen.
2. Truhe nur planen, wenn noch ungeöffnet; zunächst Blau bevorzugen.
3. Sicheren, kurzen Abstecher **inklusive Rückweg/Treppe** bewerten; Gegner-/Kampfkosten einbeziehen.
4. Interaktion mit `A` kontrolliert testen und anschließend durch Bitmaske + Inventarwert bestätigen.
5. Normale Truhen priorisieren, wenn Heilitems, Heilzauber, Rüstung/Waffen oder geringer Umweg.

### C. Später: optimierte 10-Etagen-Quote und 99-Etagen-Strategie

- Versuchsreihen über viele Runs: Anteil auf Etage 10, Kämpfe, Ausfälle, Heilitem-Verbrauch, Weglänge, Loot, Level.
- Nicht jeder Gegner muss bekämpft werden: XP vs. erwartete Schäden und Risiko; blockierende Gegner an Engstellen separat behandeln.
- Itembewertung als datengetriebene Funktion statt starrem Ranking, z. B. `Nutzen = Heilwert/Überlebensgewinn + Ausrüstungsupgrade + persistenter Blau-Bonus − Umweg − Begegnungsrisiko − Ressourcenverbrauch`.
- Bewertung hängt u. a. von aktueller Etage, Team, KP/MP, vorhandener Ausrüstung, Zauberbestand und noch verbleibenden Etagen ab. Heilzauber können enorm wertvoll sein; die praktische Einsatzlogik ist noch ungeprüft.
- Ab sehr tiefen Etagen besonders gefährliche Gegner häufiger meiden. Die 99-Etagen-Version ist ein **separates strategisches Forschungsziel**.

## 9. GitHub-Veröffentlichung – vorgeschlagene Struktur

**Zunächst ein privates Repo ist sinnvoll; öffentliche Freigabe erst nach Aufräumen und Lizenzentscheidung.** Beispiel:

```text
lufia-ancient-cave-bot/
├── README.md                      # Kurzbeschreibung, Features, Setup
├── docs/
│   ├── PROJEKTSTAND.md            # diese Datei
│   ├── RAM_MAP.md                 # bestätigte Adressen + Testbelege
│   ├── EXPERIMENTS.md             # chronologische Messprotokolle
│   └── ROADMAP.md
├── src/
│   └── lua/
│       ├── lufia_treppen_sprinter_v1_7.lua
│       └── lufia_treppen_sprinter_v1_7_3.lua
├── tools/
│   └── lua/
│       └── lufia_truhen_hp_messlabor_v1.lua
├── analysis/
│   └── Lufia_Run_Recorder_Viewer_v1_0.ipynb
├── data/
│   └── examples/                 # nur eigens geprüfte, veröffentlichbare Daten
├── web/                           # später Replay-Viewer
├── .gitignore
└── LICENSE                        # nur nach bewusster Lizenzentscheidung
```

Vor öffentlicher Freigabe:

- Keine ROMs (`.sfc`, `.smc`), urheberrechtlich geschützten Sprites/Sounds, Savestates mit Spieldaten oder ungeprüfte vollständige RAM-Dumps hochladen.
- Dateipfade auf dem eigenen Windows-System, persönliche Nutzernamen und temporäre Logs aus Quellcode/Beispielen entfernen.
- Eigene Software kann dokumentiert und mit einer bewusst gewählten Lizenz veröffentlicht werden; Abhängigkeiten, fremde Codebestandteile und Bildmaterial getrennt prüfen.
- `README.md` sollte den Proof-of-Concept-Status und die Grenzen von Kampferkennung / Heilung transparent nennen.

## 10. Darstellung auf der eigenen Webseite – technische Optionen

**Option 1: Interaktive Run-Replays – beste erste Ausbaustufe.** Python exportiert pro Run Karten + Ereignisse nach JSON. HTML/JavaScript (Canvas/SVG) animiert den Bot, zeigt Treppen, Gegner, Truhen, HP-Verlauf und Entscheidungspfade. Kann **statisch** auf GitHub Pages liegen und benötigt keine Spiel-ROM. Durch Start/Pause, Zeitleiste, Etagenwahl, Zusammenfassung und Kartenansicht auch ohne SNES-Grafiken anschaulich.

**Option 2: Live-Bot vom eigenen Rechner streamen.** BizHawk/Lua läuft weiterhin lokal; ein separater Streaming-Dienst stellt Bild oder abstrahierte Telemetrie bereit. Dafür braucht man eine laufende Rechner-/Serverinstanz; GitHub Pages allein ist kein Streaming-Backend.

**Option 3: Emulator und Bot vollständig im Browser.** WebAssembly-Emulatoren für SNES existieren (z. B. EmulatorJS mit snes9x/bsnes). Unser BizHawk-Lua-Code funktioniert dort **nicht unverändert**: Speicher- und Controllerzugriffe müssten neu angebunden oder die Steuerungslogik portiert werden. Eine öffentlich ausgelieferte ROM ist zusätzlich ein eigenständiges Rechte-/Lizenzproblem.

**Quellen für später:**

- BizHawk-Dokumentation / Lua Console: https://github.com/TASEmulators/BizHawk/blob/master/README.md
- Lufia2Decomp, Speicherstrukturen: https://github.com/Cellenseres/Lufia2Decomp/blob/main/src/cave/wram.h
- Archipelago, Itemverzeichnis: https://git.hollymcfarland.com/monorail/Archipelago/src/commit/445c9b22d6cfb9b8ff4e76b91995d08abf154ff5/worlds/lufia2ac/Items.py
- GitHub Pages (statische Webseiten): https://docs.github.com/en/pages/getting-started-with-github-pages/what-is-github-pages
- EmulatorJS (SNES): https://emulatorjs.org/docs/systems/snes/
- Nintendo zu unautorisierten Spielkopien: https://www.nintendo.com/de-de/Rechtliche-Informationen/Nintendos-Programm-zur-Durchsetzung-geistigen-Eigentums/Softwarepiraterie/Onlinepiraterie/Onlinepiraterie-732258.html

## 11. Relevante Projektdateien

**Für Entwicklungsfortsetzung am besten zusammen bereithalten:**

- `lufia_treppen_sprinter_v1_7_3.lua` — aktueller funktionsfähiger Entwicklungs-Bot; Änderungen direkt von dieser Version ableiten.
- `lufia_treppen_sprinter_v1_7.lua` — autonome Etage-10-Referenz (Vierer-Team, Fluchtstrategie).
- `lufia_truhen_hp_messlabor_v1.lua` — vier UI-Knöpfe: Vor Blau, Nach Blau, Nach Braun, Manuell/HP; vollständige WRAM-Snapshots.
- `Lufia_Run_Recorder_Viewer_v1_0.ipynb` — Python/Jupyter-Viewer.
- `lufia_validierte_ram_adressen_20261107.json` — maschinenlesbare Ergebnisse der fünf Snapshots.
- `lufia_ram_analyse_20261107.md` — detaillierter Truhen-/Inventar-/KP-Nachweis.
- `lufia_truhen_20261107.csv` — Truhentabelle der untersuchten Etage.
- `lufia_chest_lab_20261107_171534_05_manual_cave_header_7FE6A0.zip` — vollständige fünf Snapshots (nur für private Analyse; nicht unbesehen veröffentlichen).
- Log `Pasted text(20261107-151646).txt` — erfolgreicher v1.7.3-Verlauf bis zur pausierten Etage/Truhe.

**Dateigrundlage beachten:** Der Besitz einer Datei in einem früheren Chat bedeutet nicht zwingend, dass sie in einem neuen Chat automatisch vorliegt. Für Codeänderungen die aktuelle Lua-Datei anhängen, für neue RAM-Fragen die relevanten Binärdateien/ZIPs.

## 12. Aktualisierter Starttext für einen neuen Chat

> Wir setzen mein Projekt **Lufia II – Ahnenhöhlen-Bot** fort. Bitte lies `Projektübergabe/docs/PROJEKTSTAND.md` und `Projektübergabe/docs/RL_ARCHITEKTUR.md`. Aktuelle Testfassung ist `Lua Skripte/lufia_treppen_sprinter_v1_7_7_monitor.lua` mit sechs Hilfsmodulen im selben Ordner. Der Bot hat mit Navigation, Kampf, Kraftwasser-Heilung und einzelnen Truhen autonom die zehnte beobachtete Etage erreicht; ein weiterer Lauf erreichte laut Nutzer Etage 14. Der nächste Schwerpunkt ist deutlich höhere sichere Truhenabdeckung und eine verifizierte „Optimal“-Ausrüstungsroutine. Langfristig wollen wir hierarchisches RL für strategische Optionen mit automatischem Savestate-Reset, Python/Gymnasium und reproduzierbarer Evaluation. Bewahre frühere funktionierende Fassungen, trenne deutsche Emulatorbefunde von US-Decomp-Hypothesen und veröffentliche keine ROMs, Savestates oder privaten Rohdaten.

---

**Arbeitsprinzip:** Ein reproduzierbarer RAM-Vorher-/Nachher-Test ist stärker als eine Vermutung; funktionierende Emulator-Versionen behalten; jede neue Fähigkeit zunächst an Savestates validieren; langfristigen Erfolg über viele Runs statt einen einzelnen Glücks-Run messen.

## Nachtrag 86 (02.12.2026): Tiefenmodus nach Ausrüstung, Klötze immer, keine Fluchtschleife

- **Tiefenmodus** [Nutzer]: Standard `DEEP_FROM='ausruestung'` – an, sobald `DEEP_NEEDS` (Dekarschwert, Todeswaffe, 2 Finisher, Heil- und Belebezauber; Kapsel egal) laut Checkliste vorhanden; bleibt dann an. Prüfung bei Skriptstart und jedem Etagenwechsel (`checklist_report`), Ereignis `deep_mode`. Zahl = ab Etage wie bisher. Truhenwahl folgt (`loot_values.deep.from_floor` math.huge → 1).
- **Klötze immer** [Nutzer]: `choose_hunt` jagt Kern-Arten (167–170) auch ohne `AUTO_HUNT` und im Tiefenmodus; normale Gegner/Hydra-Farm nur mit `AUTO_HUNT` und außerhalb des Tiefenmodus. Tiefenmodus-Wrapper nehmen Kern-Trupps aus (echtes Kampfmodell, `state.enemy_danger_base`). Schatzraum/Zweittrupp sperren Klötze nur ab Etage 58 (`HUNT_CORE_ROOM_CHECK_FROM`), und nur wenn ein zweiter Trupp ≤ `MULTI_GUARD_RANGE` steht.
- **Fluchtschleife** [Nutzer, Lauf 201408 Etage 70]: Zyklop stand reglos in der Tür zum einzigen Treppenweg; `deadly_accept` → 9× hinein, Flucht, Heilen, wieder hinein; erst Fluchtlimit 10 → Kampf (gewonnen). Neu `FLEE_REPEAT_FIGHT`: `flee_retreat` merkt Kontaktstelle + Kontakt-Slots (`state.flee_spots`); zweiter Kontakt mit demselben Trupp ≤ 1 Feld von dort → `flee_skipped reason=repeat`, kämpfen.
- Fenster: Tiefenmodus-Auswahl „sobald Ausrüstung komplett“ (Standard), Texte zu Jagd/Klötzen/Flucht. Tests 588 OK. Sicherung `local_audit/stand_vor_flucht_wiederholung_20261202`.
- Nebenbefund: Lauf 201408 (Start Speicherstand 70) kam bis Etage 83 (kein Rekord, da nicht ab Etage 1).

## Nachtrag 87 (02.12.2026): Offene Beobachtungen aus der Messreihe „Standard“ (noch nichts geändert)

Messreihe läuft (Lauf 1–2 alter Code, ab Lauf 3 Stand Nachtrag 86). Bis zum Vergleich mit der Reihe „mit Ausweichen“ keine Änderungen [Nutzer].

- **Tod Etage 64, Lauf 3 (run_20261202_214933)** [DE-Log + Nutzer zugeschaut]: Gruppe vorher angeschlagen (Belebung per Item, Maxim nur geheilt, MP 18→10). Drei Goldgolems (Art 149, Modell loss 0.90) blockierten den Treppenweg → `deadly_accept` nach 5 Ausweichversuchen → Kampf, Flucht gelungen (1 Mitglied gefallen), Rückzug nur 2 Felder (`why=battle`): Golems liefen nach (Muster „Sichtweite ≤ 4: 2-Turn-0-0“ [Nutzer/Community]) → sofort zweiter Kampf (loss 1.25), Flucht, ausgelöscht. Golem-Flächenangriff sehr stark [Nutzer, Ahnenhöhle-Seite]. Nutzer hat Speicherstände auf ca. Etage 58 (F1) und 62 (F2) dieses Laufs.
- **Idee Todeswaffen** [Nutzer]: Mit 2 Todeswaffen (Maxim + Artea, ~80 % Sofort-Tod je Treffer) ist gegen kleine, nicht immune Trupps Angriff oft besser als Flucht/Angriffszauber. Variante: einen von drei töten, fliehen, heilen, Rest erneut angehen.
- **Sog** [Nutzer, Community]: Wiederholtes MP-Aussaugen beim selben Gegner bringt immer weniger → nur 1×, nochmal nur nach sehr hohem Ertrag (~100 MP).
- **Schnelle Verfolger (Goldgolems u. ä.)** [Nutzer]: prüfen, ob nach einer Flucht weiter weglaufen hilft – oder ob früher heilen besser ist (schon nach 1 Schritt), bevor sie wieder heran sind.
- **Überraschungsangriffe** [Nutzer]: Bot wird auffallend oft überrascht → mit `surprise_candidate` auswerten (Lage: von hinten, Gang, nach Flucht).
- **Flucht-Wiederholung** (Nachtrag 86) griff in Lauf 3 fünfmal (Etage 55–64) ohne Niederlage dabei.
- **Klötze 58–60 nicht gejagt** (Lauf 3, aus Etagenabzügen rekonstruiert): Etage 58 Slot 8 (169/168/169/170, 16 Schritte entfernt), Etage 59 Slot 10 (4× 170, 21 Schritte), Etage 60 keiner. Gesundheit gut, Weg kurz. Ursache: Kampfmodell hält Paraklotz (170, US No Core: 75 % Escape, 12,5 % Fry Licht/Fläche/Stärke 300, DFP 2000) für unbesiegbar → rechnet 8 Runden Fry: Verlust 0,79 bzw. 1,43 ≥ Tödlich-Schwelle (0,45 bzw. Modell 1,20) → `risky`, stillschweigend übersprungen. Gelerntes Gedächtnis sagt das Gegenteil (170: 10 Kämpfe, 4,8 % je Gegner, 0 Niederlagen). Später: Escape-Aktion im Modell als Verlassen werten bzw. bei Klötzen das Gedächtnis vorziehen; verworfene Jagdziele protokollieren.
- Allgemein [Nutzer]: Ab ca. Etage 58 fehlen Übung/Daten; Ausweichen/Bewegungsvorhersage dort ist der größte Hebel.
- **Paraklotz immer jagen** [Nutzer, 03.12.]: nicht tödlich, viel Erfahrung, kaum Zauberabwehr, in einer Runde erledigt → darf nie als tödlich gelten. Umsetzung nach der Reihe „mit Ausweichen“.
- **Artea heilt zu breit** [Nutzer, 03.12.]: im Kampf mehrfach alle geheilt, obwohl gezielte Heilung eines Mitglieds (mit dem günstigen Heilzauber) besser gewesen wäre → Ziel-/Flächenwahl der Heilung prüfen.
- **Hänger Etage 8, Reihe „mit Ausweichen“ (run_20261203_105010)** [DE-Log]: Gruppe angeschlagen (158/430 TP, Heilitems 0). Ab Zug ~1463 kreiste der Bot >4600 Schritte im Sechseck (12,27→12,28→12,26→10,26→10,27→12,27) 2 Felder vor der Treppe (14,27); Gegner 23 pendelte bei 14,24–26, Gegner 15 stand bei 13,25. Nach 2 `dodge`-Einträgen keine weiteren Ereignisse – Schleife liegt in der normalen Wegwahl (Gegnermeidung), nicht im Ausweichen. Fehlt: Fortschritts-Wächter (keine Annäherung an Ziel in N Schritten → Gegnermeidung lockern bzw. Lauf als „hängt“ beenden).

## Nachtrag 88 (03.12.2026): Vergleich Reihe „Standard“ (ohne Ausweichen) vs. „mit Ausweichen“

Gleicher Code (Bot-Datei unverändert seit 02.12. 21:44), DEEP_FROM=60. A = session_20261202_214033 Lauf 3–10 (Lauf 7 Wegfehler ausgenommen, Lauf 10 durch Shutdown bei ≥62 abgeschnitten); B = session_20261203_084225 (6 inkl. Hänger Etage 8) + session_20261203_115040 (10).
- Etagen A: 64, 23, 22, 29, 39, 30, ≥62 → Mittel 38,4, Median 30. B: 59, 54, 28, 21, 8, 8 (Hänger), 29, 5, 31, 12, 29, 25, 30, 9, 14, 29 → Mittel 24,4, Median 26,5. Permutationstest p≈0,04 (klein, A n=7). Frühe Enden (<15): A 0/7, B 6/16.
- Kämpfe je Etage: A 1,22, B 1,03 (Ausweichen wirkt). Folge: B im Schnitt ~1 Stufe schwächer (Ø Stufe Etage 10: A 7,0 / B 5,8; Etage 20: 13,8 / 12,2; Etage 28: 17,4 / 16,6).
- **Größte Todesursache beider Reihen: Flucht-Wiederholung (Nachtrag 86)**. `flee_skipped reason=repeat` → Kampf → Niederlage in A 2 von 11 Fällen, in B 6 von 9 (Etage 9, 12, 28, 29, 30, 54). Muster: stehende Gruppe blockiert den Treppenweg → `deadly_accept` nach 5 Umgehungen → Flucht → Rückkehr → Wiederholungsregel erzwingt Kampf → tot.
- **Gigatruhe (172, Blue Mimic, Etage 29–31)**: 6 von 23 Läufen enden dort (A 2, B 4), jedes Mal über Wiederholungsregel. Gedächtnis: 19 Kämpfe, hohe Verluste.
- Folgerung: Ausweichen spart Kämpfe, kostet aber Erfahrung; Hauptproblem ist nicht das Ausweichen, sondern das Erzwingen tödlicher Kämpfe gegen Blockierer.

## Nachtrag 89 (03.12.2026): Gemerkte Punkte umgesetzt (nach dem Vergleich)

Sicherung `local_audit/stand_vor_backlog_20261203`. Tests 593 OK. Nutzer: Ausweichen „noch nicht ausgereift“ → künftige Läufe ohne Ausweichen (im Fenster abwählen).
- **Paraklotz/Klötze** [Nutzer]: Reine Klotz-Trupps (167–170) werden nicht mehr vom Kampfmodell bewertet (`model_fight` → nil), nur das Gedächtnis zählt → nicht mehr `risky`, werden gejagt; im Kampf keine Modell-Flucht.
- **Flucht-Wiederholung entschärft**: Kampf bei erneutem Kontakt nur, wenn keine Art des Trupps eine Niederlagenquote ≥ `FLEE_REPEAT_MAX_WIPES` (0,15) im Gedächtnis hat (`state.group_wipe_rate`). Sonst erneut fliehen (`flee_decision …;repeat=hard`) und Sperrzähler der Kontakt-Slots auf 0 → Wegsuche versucht wieder 5× zu umgehen; nach `FLEE_MAX_PER_FLOOR` (3) Fluchten je Etage wird wie früher gekämpft. Gigatruhe (7/19) fällt darunter.
- **Fortschritts-Wächter** (`STUCK_WATCH`): kein neues Feld, kein Kampf, keine Truhe seit 250 Entscheidungen → Ausweichen/Gegnermeidung/Jagd für die Etage aus, Kantensperren weg (`stuck_watch stage=loosen`); nach 600 → Lauf endet „Festgelaufen (Schleifenschutz)“, Runner startet nächste Episode.
- **Sog nur einmal** [Nutzer]: Bringt ein Sog weniger als `absorb_repeat_gain` (100) MP, kein weiterer Sog in diesem Kampf.
- Offen: Artea gezielt heilen (Einzelziel im Kampf, Steuerung DE ungemessen → Nutzer fragen), schnelle Verfolger (früher heilen/weiter weg), Todeswaffen-Angriff, Lauf 231739 „Kein Weg zur Treppe“ Etage 7, Überraschungsangriffe, Kapsel-Halten.

## Nachtrag 90 (03.12.2026): Läufe ab Etage 70, Todeswaffen-Kampfregel, Flucht nur vor Killern, Go-Liste nach Blatt

**Läufe** session_20261203_152455 (10× Speicherstand Etage 70, gleicher Grundriss, Code Stand Nachtrag 89, Ausweichen an, Tiefenmodus ab 60): erreicht 74, 75, 80, 72, 78, 80 (Schleifenschutz-Stopp, nicht Wächter), 85, 73, 84, 83 → Ø 78,4. 171 Kämpfe, 127 Fluchtentscheidungen (74 %), 109 Fluchten gelungen; danach derselbe Trupp auf der Etage doch bekämpft in ~64 %. Ausgefochtene Kämpfe 52 gewonnen / 10 verloren. **Alle 10 Niederlagen** in einem erzwungenen Zweitkampf (8× `flee_skipped reason=repeat`, 2× Flucht misslungen) gegen Erzunhold 23 (4×), Dschinne 13–17 (5×), Eisroge 173. Maxim (Todesschwert, Artea ohne Todeswaffe) griff nur in 43 von 85 Zügen an (22 Zorn, 11 Angriffszauber, 5 Sog, 4 Heilung).

**Umgesetzt** (Sicherung `local_audit/stand_vor_todeswaffen_kampf_20261203`, Tests 595 OK):
- `lufia_battle_control`: `deadly_attack_first` – Todeswaffen-Träger greifen an (kein Zauber/Zorn/Sog/Blocken), solange ein Gegner nicht sofort-tod-immun ist; Notheilung (Zorn-Heilung, Heilzauber auf alle) bleibt davor. Sog-Figur nie ein Todeswaffen-Träger.
- Bot: `FLEE_ONLY_KILLERS` – im Kampf nur fliehen vor `AVOID_SPECIES` oder Arten mit Niederlagenquote ≥ `KILLER_WIPES` 0,25 bei ≥ `KILLER_MIN_BATTLES` 8 (derzeit Gigatruhe, Liebeswürger); sonst `flee_skipped reason=no_killer`. Feld-Umgehung unverändert.
- Go-Liste (`lufia_loot_values.checklist`, Auswertung `lufia_loot.checklist` mit Rollen-Gruppen): Dekarschwert + 2 Teile + Todeswaffe; Kapsel/Heil-/Belebezauber raus; `DEEP_NEEDS` entsprechend. Maxim-3x [DE-ROM: IP 14–18/20 = 3× Element]: Silberdegen 0x052, Feuersäbel 0x05B, Nebeldegen 0x05E, Tektoschwert 0x061 (schwache Gladius/Frostdegen/Feuerdolch bewusst nicht, Nutzer: „später testen“), entflucht. Todesschwert 0x046 oder 0x045+Fluchheiler. Artea: Todesrute 0x07E oder 0x07D+Fluchheiler, Gorgonstein. Furie zählt als Teil. Monitor hebt die 3x-Waffen hervor.
- ROM-Beleg: 0x045 Todesschwert verflucht, nur Maxim, ANG 20 (= 80 % Sofort-Tod-Version); 0x046 entflucht ANG 120, Zorn Schlachtruf.

## Nachtrag 91 (03.12.2026): Beobachtungen Reihe ab Etage 70 (Stand Nachtrag 90, ohne Ausweichen) – noch nichts geändert

- **Etage 97 erreicht** (run_20261203_170537, Start Speicherstand 70): Tod gegen 4× Todesrufer 187 (AVOID). Flucht richtig gewählt, 1. Versuch misslungen. **Fehler: Fluchtversuche 2/3 laufen nie** – `flee_skipped attempt=2;seen=nil;step=0` (Befehlsrad Runde 2 nicht erkannt); in allen Logs 373 erste Versuche, 0 echte zweite/dritte, 42× übersprungen. Im Feld auf Etage 28 (=97) keine `deadly_avoid`-Einträge – Bot lief zur Treppe in den Trupp (Ursache prüfen).
- **Heilfeld ignoriert** [Nutzer, Screenshot Etage 72]: 6 Zauber (1× Stärker, 5× Strong) 2–3 Felder neben unbenutztem Heilfeld. Ursache: `defer_to_tile` nur bei `heal_tile_needed` (Gruppe <75 % / Figur <50 %), Vollheilung (top_off) füllt darüber trotzdem auf. Fix geplant: Heilfeld ≤10 Schritte und irgendein Defizit → erst Feld.
- **Im Kampf** [Nutzer, Etage 75]: Artea „Stärker“ auf alle zu schwach (Champion/Valor fehlten); besser Guy/Dekar Heilsirup auf Maxim. Braucht Item-Einsatz + Einzelziel im Kampf – DE ungemessen → Rekorder-Mitschnitt.
- **Champion/Valor** [Nutzer]: „fast immer mitnehmen“. Bisher 72× geöffnet, 6× liegen gelassen (2× Gesundheit, 2× Schatzraum, 1× Umweg, 1× Frühphase). **Regel (Nutzer 03.12.)**: immer holen – auch bei Umweg, im Schatzraum und gerade bei kritischer Gesundheit (Zauber sofort nutzbar). Einzige Ausnahme: Etage ≥ 70 UND der jeweils andere Zauber bekannt UND Truhe im Schatzraum bzw. Weg durch einen Schatzraum → liegen lassen. Feinere Abwägung (Entfernung, Gegner am Weg, Todeswaffen) später aus Daten ab 70.
- [Nutzer]: Läufe ab Etage 70 haben Vorrang (wenig Daten, Bot muss „üben“, klare Regeln ableiten). Hinweis: bisher alle vom selben Speicherstand → weitere Speicherstände ≥70 für Vielfalt.

## Nachtrag 92 (03.12.2026): Auswertung Reihe ohne Ausweichen (session_20261203_170318) + Niederlagen-Fehler behoben

- Etagen (Start 70, gleicher Speicherstand): 75, 97, 72, 94, 71, 76, 74, 83, 81, 74 → Mittel 79,7 / Median 75,5. Vorreihe mit Ausweichen (152455): Mittel 78,4 / Median 79. Kein belastbarer Unterschied; Streuung größer (2× über 90, 3× unter 75). Keiner am Ziel.
- Todesursachen: 8 von 10 gegen Trupps, die das Modell als tödlich einschätzte (Verlust 0,44–0,65: Erzunhold 23, Höllenbote 121, Hades 124, Megazyklop 13, Wind-/Wasserteufel 16/15) – Flucht jeweils mit `reason=no_killer` unterdrückt. 1× Todesrufer (Flucht misslungen, Versuche 2/3 kaputt), 1× Glanzdrachen 162 (Flucht misslungen, 4 KO nach 3 Gegneraktionen).
- **Fehler gefunden**: Niederlagen kamen kaum ins Gefahrengedächtnis. Das Spiel setzt die Gruppe am Eingang zurück, bevor `blog.finish` liest → `wiped=0;down=0`. Nur 40 von 117 tödlichen Kämpfen aller Logs waren erfasst; gescheiterte Flucht mit Niederlage (`reason=fled`) wurde gar nicht gezählt. Folge: `is_killer` kannte keinen tiefen Gegner → `FLEE_ONLY_KILLERS` hat ab 70 praktisch jede Flucht verhindert.
- **Fix** (`lufia_battle_log.lua`, Sicherung `local_audit/stand_vor_niederlagen_fix_20261203`): `tick` merkt `all_down`, sobald alle gleichzeitig am Boden liegen; `finish` wertet das als Niederlage; Flucht+Niederlage zählt. 3 neue Tests.
- **Gedächtnis nachgetragen** aus den Logs (letzter Kampf jedes Laufs mit „Ausgang erreicht“, 77 Kämpfe): Killer jetzt (≥8 Kämpfe, ≥25 %): Erzunhold 9/22, Höllenbote 4/16, Powerhydra 4/16, Blutdrachen 3/10, Liebeswürger 2/8, Gigatruhe 12/20. Knapp darunter: Windteufel 3/13, Serfaco 2/7 (zu wenig Kämpfe).
- Offen bleibt: Flucht bringt nach früherer Auswertung meist nur einen Aufschub (Wiederbegegnung); Fluchtversuche 2/3 reparieren ist Voraussetzung, damit die Killer-Flucht etwas taugt.

## Nachtrag 93 (04.12.2026): Testskript Gegnervorhersage (Stufe 1)

- Neu, eigenständig (nicht im Bot): `Lua Skripte/lufia_gegner_vorhersage.lua`, Start `Gegnervorhersage_starten.bat`. Lädt F7/F8 [Nutzer: Raum mit einem Gegner; F7 laut Nutzer Muster „Player moved → 1 Step clockwise“ = 0x1E], je Runde: Vorausschau per `memorysavestate` über 4 Aktionen (gleiche Wartezeit wie echt) → Overlay OB/WANN/WOHIN je Gegner → 50 Bilder warten → Aktion (Liste `AKTIONEN`, Standard Schlag/Schritt abwechselnd, Rückweg zum Start) → Soll/Ist-Vergleich → CSV `Lufia_RAM_Lab/gegnervorhersage/vorhersage_*.csv`.
- Misst je Runde: Zufallszeiger vorher/nachher, gezogene Bytes, ganze Tabelle vorher, Neufüllung nachgebaut = echt? (Adressprüfung), Gegnerlage/Blick/Muster/Zeitgeber `7F:E3C6` vorher/nachher, Änderungen in der Wartezeit (Nachlauf), Maxim bewegt ja/nein (Wand = nur Drehung), spätere Prüfung der +2..+4-Vorhersagen.
- Aktionen, die laut Vorausschau Kampf, Treppe oder Gegner direkt daneben bringen, werden übersprungen; ohne sichere Aktion neu laden.
- Stufe 2 (Modell ohne Vorausschau) noch nicht gebaut → Anzeige „unbekannt“. Grundlage später: `lufia_enemy_motion.lua` (Muster-Regeln) + Zufallsnachbau. Tests: `tests/test_gegner_vorhersage.py` (4).

## Nachtrag 94 (04.12.2026): Erster Lauf Gegnervorhersage (vorhersage_20261204_190014.csv, 286 Runden)

- **Stufe 1: 286/286 richtig**, spätere Prüfung +2/+3/+4: 544/544 richtig. Emulation deterministisch, Adressen für Lage/Blick stimmen [DE]. Keine Bewegung in der Wartezeit → 50 Bilder Nachlauf reichen.
- **Zufall [DE bestätigt]:** 3/3 Neufüllungen genau wie nachgebaut (Tabelle 7E:0521, Zeiger 7E:0559, XOR 31/24). Schritte ziehen 0 Bytes (F7, F8). Schlag: F7 0 Bytes, F8 genau 1 Byte (63/63).
- **F7, Muster 1E [DE 76/76]:** zieht bei jedem Schritt genau 1 Feld im Uhrzeigersinn zu Maxims Schrittrichtung (hoch→rechts, rechts→runter, runter→links, links→hoch), Blick = Zugrichtung; beim Schlag nie (80/80); verbraucht keinen Zufall → ohne Vorausschau voll vorhersagbar. Sonderfall 4/4 (jeweils erste Aktion nach dem Laden): „Hoch“ ohne Schritt (Maxim nur gedreht, Gegner 2 Felder darüber), Gegner springt 2 Felder nach rechts – offen.
- **F8, Muster 1B (Abstand 5/5):** dreht bei jedem Schlag abwechselnd oben/rechts (= „weg von uns“, Ecke → nur Drehung), bei Schritten nie. Wegen streng abwechselnder Aktionsfolge nicht von Takt 1-0 trennbar → Option `ZUFALLS_FOLGE` (Standard an).
- Im RAM sind je Etage 6 Feldgegner aktiv; die außerhalb des Raums haben sich in keiner Runde bewegt.

## Nachtrag 95 (04.12.2026): Gegnervorhersage mit Monitor-Fenster [Nutzer: „wie der Kampfmonitor, langsamer“]

- Eigenes Fenster (forms, wie Live-Monitor): Karte um Maxim (Wände/Gras/Treppe, Maxim mit Blick, Gegner mit Platznummer, Vorhersage +1 orange / +2..+4 hell mit Linie, Maxims Planfelder 1–4, rotes X = falsches Soll), „JETZT“ mit Countdown, geplante Aktionen +1..+4, letzte Aktion grün/rot mit Soll/Ist und Zufallsverbrauch, Gegnerkarten (Muster, Community-Regel, +1..+4), Verlauf.
- Langsamer nur per Wiedergabetempo (`TEMPO_PROZENT=30`, BizHawk `client.speedmode`); Spielbilder (WARTEN/NACHLAUF 50) unverändert → Messung vergleichbar. Vorausschau ungebremst. Beim Beenden Tempo 100 zurück. Pause = BizHawk-Pause.
- Ohne BizHawk mit nachgebautem Speicher/Fenster durchgelaufen (5 Runden, keine Monitorfehler); im echten BizHawk noch ungeprüft.

## Nachtrag 96 (04.12.2026): Gegnervorhersage – Fokus auf Gegner, Stufe 2 = Bot-Modell [Nutzer]

- [Nutzer]: „Was Maxim macht, interessiert nicht – wie die Gegner agieren und ob der Bot das sicher vorhersagen kann.“ Klarstellung: Stufe 1 (Vorausschau) ist ein Blick in die Zukunft des Emulators und stimmt durch Determinismus fast zwangsläufig – sie prüft Adressen/Timing, nicht das Wissen des Bots.
- **Stufe 2 jetzt = genau das Bot-Modell** `lufia_enemy_motion.step` (Musterregeln, Raten, Zeitgeber), ohne Vorausschau; Passierbarkeit vereinfacht (Kantenwand-Modell, Gras/Figuren sperren, Türen nicht nachgebaut). Bewertung je Gegner bis Abstand 8: oberster Ausgang (Lage + Blick) gegen Ist nach 50 Bildern; „sicher“ ab 95 %. Klassen: sicher+richtig / sicher+FALSCH (gefährlich) / unsicher. Statistik je Muster; CSV-Spalte `stufe2_botmodell`.
- **Zeitpunkt gemessen:** je Gegner Bild nach Tastendruck, ab dem sich Blick bzw. Lage ändert (erste–letzte Änderung), Spalte `zeitpunkt_bilder` – für „wann darf der Bot auslesen“.
- Fenster neu: Kopf mit Modell-Bilanz; je Gegner Karte „Bot-Modell sagt … (sicher/unsicher %)“, Kontrolle (Vorausschau), „Letzte Aktion: RICHTIG/FALSCH“ mit Modell vs. Ist; Tabelle je Muster; Verlauf. Maxim nur noch eine Zeile.
- Erwartung vorab: Modell rechnet Muster 1E mit Rate 0,70 → „unsicher“, obwohl F7 76/76 Züge zeigte. Abweichung (Bot-Logs 0,5–0,65 vs. hier 100 %) evtl. Lesezeitpunkt im Bot – wird mit `zeitpunkt_bilder` geprüft. Modell selbst unverändert.

## Nachtrag 97 (04.12.2026): Gegnervorhersage – Zugfolge +1..+4 des Bot-Modells [Nutzer-Plan]

- [Nutzer]: Bot liest Lage/Muster, sagt die Zugfolge voraus („bleibt, bleibt, rechts“), führt aus, vergleicht. Umgesetzt: `model_chain` – je Gegner `lufia_enemy_motion.step` Schritt für Schritt über die geplanten 4 Aktionen (jeweils wahrscheinlichster Ausgang, Zeitgeber per `next_timer`), Sicherheit = Produkt der Wahrscheinlichkeiten (sicher ≥ 95 %). Vorhersage wird festgeschrieben und geprüft, wenn ihre Aktion ausgeführt ist (nur bei unveränderter Aktionsfolge). Bilanz je Horizont +1..+4 (sicher+richtig / sicher+FALSCH / unsicher), CSV `modell_zugfolge_geprueft`.
- Maxims eigene Lage je Schritt kommt aus der Vorausschau (ob sein Schritt gelingt); die Gegnervorhersage nutzt nur Regeln. Zufallstabelle nutzt das Modell noch nicht (nur Zeitgeber bei 0B) → nächster Ausbau.
- Auslesen der Feldfiguren [DE]: Lage/Blick/Muster je Platz 8..39 aus RAM; 286/286 + 544/544 Vergleiche passend, Aktiv-Flag 7E:0622+i.

## Nachtrag 98 (04.12.2026): Gegnervorhersage – einfache Ansicht, feste Folge, Pause [Nutzer]

- F7 neu [Nutzer]: Raum mit Fliege, Pilz, Blob. Aus dem Speicherstand gelesen (lokal): Waldpilz 174 Muster 1E (unten links, −3/+3), Moskito 71 Muster 0B Zeitgeber 2 (oben, +1/−3), Proto-/Bioblob 164/165 Muster 0B Zeitgeber 2 (rechts, +4/+2); Zufallszeiger 52.
- Skript: einmal laden (nur F7), feste Folge `Left, B, Down, TurnRight (R+Rechts, nur Blick), Right, Up, Left, B` (wiederholt), kein Überspringen; droht laut Vorausschau Kampf/Treppe → anhalten. Nach jeder Vorhersage BizHawk-Pause (weiter mit Pause-Taste).
- Ansicht `einfach`: „Maxims nächster Move“, je Gegner „<Lage> <Name>: <Bewegung>“ + Bot sicher/unsicher, Kontrolle klein; „Letzter Move – so war es“ (vorhergesagt/tatsächlich, RICHTIG/TEILS/FALSCH); Bilanz. Gleiches im Spielbild.
- Drehen mit R: Modell setzt „alle bleiben“ [DE 29.11., nur ohne Gegner in Reichweite 2 gemessen]. 0B mit Zugtakt: Modell kennt den Zeitpunkt (Zeitgeber), nicht die Richtung (Zufall) → Anzeige „bewegt sich – Richtung unklar (Zufall)“, Wertung TEILS, wenn er zog.

## Nachtrag 99 (04.12.2026): Modus „manuell“ + Befund neuer F7-Raum (vorhersage_20261204_201239.csv, 9 Züge)

- [Nutzer]: „Maxim springt“ = sichtbare Vorausschau (memorysavestate vor/zurück; `client.invisibleemulation` wirkt in dieser BizHawk-Fassung offenbar nicht). Kein Neuladen: Lauf 201239 = ein Ladevorgang, Züge fortlaufend.
- **Befund Bot-Modell, neuer F7:** Waldpilz (1E) 9/9 richtig (Schritt → zieht, Modell nur 70 %; Schlag/Drehen → bleibt, sicher). Moskito und Blob (0B): **Zeitpunkt 100 % richtig** (Zeitgeber; ziehen jede 3. Aktion, R-Drehen zählt nicht mit), **Richtung nicht** (Modell würfelt 4 × 23 %; 1 von 6 zufällig getroffen). → Nächster Ausbau: 0B-Richtung aus Zufallstabelle (Hydra-Regel 30.11.: Zufall(4) aus 2. Byte), Reihenfolge bei zwei 0B im selben Zug messen; 1E-Rate auf 1,0.
- **Modus `manuell` (Standard):** kein Laden, keine Vorausschau. Nutzer steuert; Fenster zeigt je möglichem Zug (links/rechts/hoch/runter/Schlag) die Modell-Vorhersage je Gegner. Zug erkannt über Tasten (joypad.get) + Lageänderung, ausgewertet nach 40 ruhigen Bildern; mehrere Schritte am Stück, Kämpfe, Neuladen nicht gewertet. CSV `manuell_*.csv` (Vorhersage, Wertung, Zeitpunkte).

## Nachtrag 100 (04.12.2026): 1E sicher, 0B-Richtung aus Zufallstabelle, Anzeigefehler behoben

- **1E Rate 0,70 → 1,0** in `lufia_enemy_motion.lua` [Nutzer: „76/76 ist sicher“; DE F7 76/76 + 9/9]. Wirkt auch im Bot (Ausweichen/Anlauf). Sicherung `local_audit/stand_vor_1E_sicher_20261204`. Tests 605 OK.
- **0B-Richtung [DE Lauf 201239, Hypothese]:** in Aktionen mit Zeitgeber 7F:E3C6 == 1 zieht jeder nahe 0B-Gegner ein Zufallsbyte, in Platz-Reihenfolge (Moskito Platz 9 = 1. Byte, Blob Platz 12 = 2. Byte); Richtung = Byte·4/256 (0 hoch, 1 runter, 2 links, 3 rechts). 5/5 echte Züge passend; 1 Fall (Ziel rechts vermutlich gesperrt) weder Schritt noch Drehung → gesperrt = unsicher. Auch bei Zeitgeber 0 werden 2 Bytes gezogen (ohne Zug) – Zweck offen; für +1 unerheblich, für +2.. noch nicht nachgebaut. Ferne 0B (Abstand 15) ziehen keinen Zufall. Im Skript (`M.rng_dirs_0B`), noch nicht im Bot.
- **Anzeigefehler Modus manuell [Nutzer]:** „So war es“ rechnete die Vorhersage nach dem Zug neu; der Gegner stand dann auf seinem Zielfeld (Belegungsbit) → „bleibt stehen“. Jetzt wird die vor dem Zug angezeigte Vorhersage gewertet. Zufallszeiger „vorher“ jetzt beim Vorhersagen (Zug verbraucht schon im ersten Bild). Manuelle CSV enthält die Zufallstabelle.

## Nachtrag 101 (04.12.2026): 0B-Zufallsregel korrigiert (Blob)

- **[DE Lauf manuell_203418, 93 Aktionen]** Nutzer: Moskito/Waldpilz stimmen, Blob nur zufällig. Ursache: **jeder nahe 0B-Gegner mit Zeitgeber 0 ODER 1 zieht ein Byte**, in Platzreihenfolge; nur Zeitgeber 1 nutzt es als Richtung. Nachdem die Zeitgeber von Moskito und Blob auseinanderliefen, zog der Moskito (Platz 9, Zeitgeber 0) das 1. Byte und der Blob das 2. – das Skript gab dem Blob das 1. Damit ist auch das frühere „2 Bytes bei Zeitgeber 0“ erklärt.
- Nachgerechnet: **69/70** Schritte richtig (davon 3× Ziel gesperrt → nur in Zufallsrichtung gedreht). 1 Fall (Moskito, 20,34 → runter) weder Schritt noch Drehung, wie schon in Lauf 201239 → „gesperrt“ bleibt unsicher (dreht 3, bleibt 2). Einmal sagte das Modell „runter frei“, der Moskito drehte nur → Begehbarkeitsprüfung für Gegner noch nicht ganz exakt.
- Selten zieht eine Aktion zusätzliche Bytes (3× in 93: +12, +6, +4), immer nach den Gegnerzügen → für +1 unschädlich, für +2.. ungeklärt.
- `M.rng_dirs_0B` angepasst, Test `test_rng_direction_0B_timer0_consumes_first` (echte Daten). Sicherung `local_audit/stand_vor_blob_rng_fix_20261204`. Noch nicht im Bot.

## Nachtrag 102 (04.12.2026): Käfer (Muster 0F) entschlüsselt, gesperrtes Feld sicher

- **[DE Lauf manuell_204939]** Nutzer: Moskito/Waldpilz/Blob stimmen, Käfer nicht. Käfer (Platz 21, Muster 0F): bei Zeitgeber 0 oder 1 zieht er ein Byte b. **b < 64 → 1 Schritt auf Maxim zu, quer zur eigenen Blickrichtung** (Blick hoch/runter → waagrecht, sonst senkrecht), Zeitgeber bleibt 0 (kann in der nächsten Aktion wieder ziehen → Verfolgungsketten). **Sonst 1 weiteres Byte, kein Schritt, Zeitgeber → 2.** 23/23 Entscheidungen, 13/13 Richtungen. Maxim-Lage nach seinem Zug angenommen (vorher/nachher war in den Fällen gleichwertig). Gleiche Achse (Abstand 0) noch nie gesehen → „unbekannt“.
- 0B und 0F ziehen gemeinsam in Platzreihenfolge; nahe 0B mit Zeitgeber 0 = 1 Byte ohne Schritt (jetzt p=1 statt 0,95).
- **Gesperrtes Ziel → „bleibt stehen“ sicher, Blick wird nicht gewertet** [Nutzer: Moskito-Bild schaut immer nach unten]. RAM-Blick dreht sich mal (3×), mal nicht (≥4×).
- Nachgespielt über 3 Protokolle: 257 richtig, 10 gesperrt (Lage richtig), 2 Ausreißer nur in Aktionen mit Sonderverbrauch (+6/+4 Bytes). `M.rng_plan` (ersetzt intern `rng_dirs_0B`), Tests mit echten Daten. Sicherung `local_audit/stand_vor_kaefer_0F_20261204`. Noch nicht im Bot.

## Nachtrag 103 (04.12.2026): Gegner-Bewegungsskripte direkt aus der DE-ROM

- **Quelle:** US-Decomp `src/actor/actor_primary.c` (Befehlssatz der Gegner-Skript-VM) + lokale DE-ROM (nur gelesen, nichts veröffentlicht). DE-Code in Bank 83 um +2 verschoben: Befehlstabelle 83:D469 (US D467), Handler je +2. **Skript-Tabelle DE 91:9AFF** (US 91:A1D4; Sprungziele = Basis + Operand). Skriptzeiger je Aktor **7F:E506 + 3·Platz** (16 Bit, Bank 91), Zeitgeber 7F:E3C6+Platz.
- **Ablauf je Aktion [Decomp C7F8]:** Zeitgeber > 0 → −1; wird er dabei 0 oder war er 0 → Skript läuft bis zum nächsten Halt (Schritt/Zeitgeber setzen). Alle Gegner in Platzreihenfolge → gemeinsame Zufallsreihe.
- **Befehle (Auszug):** 00–03 Schritt hoch/runter/links/rechts; 09 a b = Zeitgeber := Zufall(a)+b (**zieht immer 1 Byte, auch bei a=0**); 16 = Zufallsrichtung (1 Byte, ·4/256); 22 = Sprung; 28 n = Byte ≥ n → Sprung; 10 = Schritt zu Maxim; 31 r = Maxim im Radius r?; 30 = Ruhe-Test (Feldattribut &0x30 = 0x30 → Gegner bleibt stehen, Skript rückt nicht vor → erklärt „ferne Gegner ziehen nichts“).
- **Entschlüsselt:** 0B = `30 | 09 00 02 | 16 | Sprung` (bestätigt unsere 3er-Folge und Bytes exakt). 0F = `30 | 28 3F → sonst 10 | (≥63:) 09 00 02` → Schrittgrenze **63** statt 64 (Daten passten zu beidem; korrigiert). 2E (Minotaurus) = 8× rechts, 8× runter, 8× links, 8× hoch, ohne Zufall; Phase steht im Skriptzeiger. 22 (Kürbiskopf) = `09 00 01 | 16 | 09 00 02 | 43 Teleport | 42 Erscheinen | 09 00 01 | 40 | 09 00 01`. 27 = `31 04 → (nah) 41 Teleport bei Maxim, 42, 09 00 01, 40 | 16 | 09 00 02`.
- **Schatzraum-Lauf (manuell_204939 ab Aktion 104):** viele Teleporter (22/27) und Minotauren (2E) → Zufallsverbrauch 4–15 Bytes je Aktion; die 0B-Vorhersagen dort lagen daneben, weil Teleporter vor ihnen ziehen und das Modell sie nicht mitzählt.
- **Umgesetzt:** Protokoll schreibt jetzt je Gegner Skriptzeiger (`c…`) und Aktorflags (`g…`) mit; Schrittgrenze 0F = 63. **Nächster Schritt:** Skript-VM im Vorhersageskript nachbauen (Befehle der Muster 0B/0F/1E/22/27/2E zuerst), dann mit einem neuen Schatzraum-Protokoll prüfen. Sicherung `local_audit/stand_vor_skriptzeiger_20261204`.

## Nachtrag 104 (04.12.2026): Skript-VM im Vorhersageskript, Schatzraum geprüft

- **[DE Lauf manuell_214216, Schatzraum, 66 Aktionen, mit Skriptzeigern]** Nutzer: Teleporter = Amokschädel/Killerkürbis (Muster 22) und Nachtgeist (27); Minotauren (2E) laufen stur. Ruhende Gegner tragen Flag 0736 Bit 6 (g40) und laufen nicht.
- **Nachbau `M.vm_run`/`M.vm_plan`:** Zeitgeber-Vorlauf, Befehle 00–03, 09, 10, 16, 22, 28, 30, 31, 3E, 40, 41, 42, 43; Gegner in Platzreihenfolge mit gemeinsamer Zufallsreihe. **Ergebnis:** in allen 56 regulären Aktionen Skriptzeiger und Zeitgeber aller Gegner exakt; Zahl der Zufallswerte exakt, außer bei Teleports.
- **Teleport [Decomp CEA8, Daten bestätigt]:** je Achse (erst senkrecht, dann waagrecht) 1 Byte Richtung; Lauf messen (bis gesperrt/außerhalb Aktorkasten 7F:E5F6/E61E/E646/E66E), sonst Gegenrichtung; Lauf ≥ 2 → 2. Byte Weite (Kürbis 2–14, Nachtgeist ab Maxim 2–3), sonst Achse unverändert. Aufzeichnung: Achsen mit Versatz 0 ⇔ 1 Byte weniger (z. B. Aktion 2/25/43/61 je −2). Exakt vorhersagbar nur mit Begehbarkeit → nutzt die Bot-Begehbarkeit (noch ungeprüft). Ziel steht danach in 7F:DB4C+2·Platz (Wiedererscheinen).
- **Schritt zu Maxim (10) [Decomp C9C5]:** Umschaltbyte 7F:E5A6: ≠0 → erst senkrecht, sonst erst waagrecht; gleiche Höhe → andere Achse; wechselt nach jedem Schritt (`M.chase_face`).
- Skripte werden zur Laufzeit aus der ROM gelesen (`CARTROM`, sonst `System Bus`; Prüfbyte 91:9BBF = 30), nichts davon gespeichert; ohne ROM-Zugriff altes Modell. Tests mit selbstgebautem Skript. Sicherung `local_audit/stand_vor_skript_vm_20261204`.

## Nachtrag 105 (04.12.2026): Schatzraum-Lauf 2 mit Skript-VM

- **[DE Lauf manuell_220122, Schatzraum, 60 Aktionen]** Erstmals mit VM: **770 von 840 „sicher“-Vorhersagen richtig (92 %)**, keine „unsicher“ mehr. VM-Skriptzeiger/Zeitgeber wieder exakt in allen regulären Aktionen.
- **Fehler (70) nach Ursache:** ~26 in 5 Aktionen, in denen die Gegner mehrfach (bzw. beim Drehen überhaupt) gezogen haben (23–49 Zufallswerte); ~21 Nachtgeist: nach dem Wiedererscheinen zieht Befehl 16 zwar eine Richtung, der Geist bleibt aber auf dem Erscheinungsfeld mit gleichem Blick (alle Fälle); ~18 Begehbarkeit (Blobs, Minotauren, Kürbis): meist rückten Gegner in Felder nach, die ein Gegner mit kleinerer Platznummer in derselben Aktion frei gemacht hatte; ~5 Nachtgeist auf 26,37 (außerhalb des Raums?) bewegt sich nicht.
- **Umgesetzt:** Nachtgeist nach Erscheinen bleibt stehen; Gegner werden der Reihe nach aufgelöst mit fortgeschriebener Belegung (frei gewordene/neu belegte Felder, Maxims altes Feld frei); Aktionen mit Mehrfachzug werden erkannt (`M.extra_ticks`, Gegner mit Zeitgeber ≥ 2) und nicht gewertet (erkennt 5 der Aufzeichnung); Protokoll schreibt Aktorkasten, Teleportziel und Umschaltbyte mit. Simulation mit echten ROM-Skripten bestätigt den VM-Pfad. Sicherung `local_audit/stand_vor_belegung_20261204`.
- **Offen:** Ursache der Mehrfachzüge (längeres Drücken? Drehen mit R löste hier Gegnerzüge aus – widerspricht [DE 29.11.] nur scheinbar, falls die Taste kurz ohne R ankam); Kasten-/Raumgrenze bei Schritten; Teleport-Ziel mit Bot-Begehbarkeit noch unbestätigt.

## Nachtrag 106 (04.12.2026): Gegner-Begehbarkeit wie im Spiel, Goldgolem-Befehle

- **[DE Lauf manuell_222726, Schatzraum, neue Version, 51 Aktionen]** 699 von 714 Vorhersagen richtig (98 %), keine Mehrfachzüge. Rest: Nachtgeister auf 26,37 (8, bleiben fast immer stehen), Blobs (6, meist „bleibt“ vorhergesagt, läuft aber), ein Minotaurus in anderem Raum (1).
- **[DE Lauf manuell_223040, Ebene 64, 3 Drachen + Goldgolem, alte Version]** 503/545 (92 %); Fehler fast nur Goldgolem (Muster 1D, Befehle 3C/3D/0C/1A unbekannt) und Folgefehler.
- **Begehbarkeit [US-Decomp actor_action.c D350, field_indexed_probes.c D8AB–D913, actor_movement.c FB71]:** Gegnerschritt = (1) Aktorkasten (hoch y-1≥min_y, runter max_y-2≥y, links x-1≥min_x, rechts max_x-2≥x, Koordinate 0 sperrt); (2) Feldart der Kachel am Ziel (Zellwort 7F:(Basis[7F:D008+(7E:05AA)]+2·(y·B+x)) & 3FF, Byte bei 7F:(Wort+(7F:D03E))) muss 0, 1 oder 7 sein – vermutlich deshalb keine Türen/Eingänge (Nutzerhinweis: Teleporter dürfen dorthin); (3) Attributbits 7E:4000 je Richtung: runter Ziel&9B, hoch eigenes&10 + Ziel&8B, links eigenes&20 + Ziel&8B, rechts Ziel&AB; 2 breit (7F:E216≥2) mit Spalte x+1. Bits 04/40 sperren Gegner **nicht** (Bot sperrte sie bisher). Teleport-Lauf [CDF6] nutzt nur (3) + Höhe (Höhe nicht nachgebaut). Maxims eigener Schritt bleibt beim alten vereinfachten Modell (`player_pass`).
- **Goldgolem (Muster 1D, DE-ROM ab 1F3):** `30 | 3D FE 01 | 3C | 09 02 02 | 22 F3 01`, bei 1FE `31 04 → 1F7`, bei 202 `0C 10 | 1A 01 | 10 | 10 | 0C 08 | 22 F7 01`. 3C = Blick +2 (im Uhrzeigersinn 0→2→4→6), hält an; 3D = Maxim in Blickrichtung (Halbebene, echt größer) → Sprung, sonst +3; 0C = Tempo 7F:E4DE; 1A = 7E:1291. **Mit Tempo 0x10 läuft das Skript nach einem Schritt in derselben Aktion noch einmal** (Zug 81: zwei Schritte 37,18→36,17, Zeiger 206→208) – `M.vm_fast`.
- **Prüfung:** Skriptzeiger/Zeitgeber exakt in 73/76 (Drachenraum; Rest Doppelzüge und ein B ohne Gegnerzug), 50/51 und 162/171 (Rest Mehrfachzüge). Protokoll schreibt je Gegner `z` = erlaubte Schritte U/D/L/R (klein = gesperrt) mit Feldart und `a` = eigenes Attributbyte. Tests ergänzt (613 OK). Sicherung `local_audit/stand_vor_begehbarkeit_20261204`.
- **Offen:** Bestätigung der Feldart-Regel im Spiel (neues `z`-Feld); B-Druck ohne Gegnerzug (Zug 59, Drachenraum) erkennen; Einbau in die Routenplanung des Bots.

## Nachtrag 107 (04.12.2026): Schatz- und Drachenraum mit neuer Begehbarkeit

- **[DE Lauf manuell_225919, Schatzraum 69 + Drachenraum 37 Aktionen]** **1187 von 1190 Vorhersagen richtig (99,7 %)**; Drachenraum mit Goldgolem 252/252.
- **Rest (3):** (1) Minotaurus 25,52 schläft im Nachbarraum ein – Befehl 30 [US-Decomp CBB7] liest das obere Byte des Zellworts 7F:(Basis+2·(y·B+x)+1), `&30 == 30` → Flag 0736|40, Zeiger bleibt; jetzt nachgebaut (`ctx.dormant`). (2) Minotaurus läuft auf das Feld, auf dem der Kürbis in derselben Aktion wieder erscheint → Erscheinen belegt das Feld in dieser Aktion nicht mehr. (3) Blob 27,27 will runter, bleibt aber stehen, obwohl das Feld laut Attributen frei ist – Vermutung: ein Gegner mit Breite ≥2 [7F:E216 als Kollisionsbreite, Decomp D87D/SecondaryOccupancy] belegt beim Schritt zwei Spalten; Protokoll schreibt jetzt `w` = 7F:E216 mit, ungeklärt.
- Tests 614 OK. Sicherung des Zwischenstands `local_audit/stand_vor_begehbarkeit_20261204/lufia_gegner_vorhersage_nach106.lua`.

## Nachtrag 108 (05.12.2026): Gemeinsame Gegner-VM für Testskript und Bot, Rückblick über 8 Züge

- **Nutzerplan Schritte 1+2** (3–5 noch offen: Ausweichen mit zeitabhängigen Hindernissen, Rückenangriffe beim Farmen, Speicherstand-Tests). Sicherung `local_audit/stand_vor_enemy_vm_20261204` (Testskript, Bot, Bewegungsmodell, Tests, dieser Stand).
- **Neues Modul `Lua Skripte/lufia_enemy_vm.lua`** (ohne BizHawk testbar, ROM-Skripte nur zur Laufzeit gelesen): ganze Aktion für alle Gegner in Platzreihenfolge mit gemeinsamer Zufallsreihe, fortgeschriebener Belegung und Vorausschau `M.forecast(welt, schritte)` über beliebig viele Aktionen Maxims (Welt wird kopiert, Karte als Schnappschuss).
  - Befehle: 00–03, 08, 09, 0A/17, 0B, 0C, 0D/0E, 10, 11/13, 12, 15/3E (Steuerkreuz-Tabellen DE-ROM 83:D449/83:D459), 16, 18, 19, 1A (Freilauf 7E:1291), 1B, 1D, 1F, 20 (Vergleichsarten DE-ROM 83:D212), 22, 25–27 (Datensätze 7F:E5A6+k·0x28), 28, 29, 2A, 30, 31, 32/33, 34/35, 36/37, 38, 39/3A, 3B, 3C, 3D, 3F (Teleport hinter Maxim), 40–43, 44/45, 46 (Wandfolger), 48 u. a.; unbekannte Befehle → Gegner „unsicher“, danach Zufall verloren. Herkunft je Befehl im Modul (D = in DE-Läufen gesehen, R = nur US-Decomp, Länge an der DE-ROM geprüft).
  - **[DE gemessen 225919 Zug 1]** Gegner mit Flag 0736|40 laufen gar nicht (auch kein Zeitgeber), auch wenn ihr Zeiger nicht auf Befehl 30 steht.
  - **[US-Decomp D350]** Aktion ≥4 oder Zustand&0x28 → Nebenskript; sonst Schritt nur bei Kasten- und Feldart-Prüfung, sonst bleibt auch der Blick. Attributsperre (D89E) dreht dagegen den Blick. Bei 0,0 (verschwunden) scheitert jeder Schritt am Kasten → „Schritt nach dem Erscheinen bleibt stehen“ erklärt.
  - Breite: 7F:E216≥2 prüft und belegt Spalte x+1 (Bilder 71–73 belegen nicht, FA3F).
- **Nachgespielt (Protokolle ohne Karte, Ersatzkarte aus z-Feld):** 225919 Skriptzeiger/Zeitgeber 1175/1176, Lagen 674/685; Zufallsmenge 82/102 – Rest Teleports (brauchen die echte Karte), Mehrfachzüge alter Protokolle und Zug 59 (B ohne Gegnerzug). Blob Platz 11 (Muster 0B) passt durchgehend zu „2 breit“ – wäre die Lösung des Rätsels aus Nachtrag 107 (3); Bestätigung über das `w`-Feld im nächsten Lauf.
- **Testskript:** Modus manuell rechnet jetzt mit der VM (Welt im selben Bild gelesen); Bewertung mit Maxims echtem Zielfeld nachgerechnet; alter Weg (M.vm_run + Bot-Modell) bleibt als Ersatz, wenn das Modul fehlt oder die ROM nicht lesbar ist. `z`-Feld kommt aus der VM. Neue CSV-Spalten `vm_zeiger` (Zufallszeiger Soll/Ist), `vm_hinweis` (Abweichungen, unbekannte Befehle, „Schlag ohne Gegnerzug“), `rueckblick` (je k: richtig/gewertet, u = unsicher davon ok, z+/z− Zeiger). Spalte `modell` zeigt je Gegner `v<Bytes>`.
  - **Rückblick:** nach jedem gewerteten Zug: hätte die VM vor k=1..8 Zügen mit Maxims echten Aktionen diese Lage vorhergesagt? Anzeige im Fenster unten („+1: 100% … +8: …“). Kette beginnt neu bei nicht gewerteten Zügen, Kampf, Neuladen.
  - **Schlag ohne Gegnerzug:** `M.extra_ticks` meldet jetzt `'mehr'`/`'keine'`; B ohne jede Änderung (Zeiger, Zeitgeber, Skriptzeiger, Lagen), obwohl die VM etwas erwartet → nicht gewertet, Kette läuft als „ohne Zug-Marke“ weiter. Schritt gegen die Wand: Ergebnis „unsicher“ (ob dabei eine Zug-Marke kommt, ist offen; Rückblick zählt „davon ok“).
- **Bot (nur beobachtend, `CFG.EVM_LOG`, Entscheidungen unverändert):** je Wegentscheidung mit Gegner ≤ 7 Felder Welt lesen; bei der nächsten Entscheidung Aktion aus Maxims Lage ableiten (1 Feld = Schritt, `swing_once` = Schlag) und Vorhersage über 1..6 Aktionen prüfen. Ereignisse `evm_floor` (je Etage k1..k6, Zeiger, Kampf mit/ohne vorhergesagten Kontakt), `evm_miss` (max. 8 je Etage), `evm_unknown` (erster Fall je unbekanntem Befehl); Zeit im Leistungsprotokoll unter `evm`.
- **Prüfung:** Tests 631 OK (+17 `tests/test_enemy_vm.py`, nur selbstgebaute Skripte). Attrappe (Gegner bewegt durch die VM selbst, echte ROM-Skripte lokal): 17 Züge 100 %, Rückblick +1..+8 100 %; eingebauter Fehler (ein Gegner ausgelassen) → genau dieser Zug „Zeiger soll 20 ist 19“, 3 Gegner falsch, +1 danach sofort wieder richtig; B ohne Änderung → erkannt, Kette bleibt 100 %. Bot-Beobachter isoliert: Fehler erkannt (3 `evm_miss`), Kampf gezählt, Etagenbericht.
- **Offen:** echter Lauf (Rückblick-Werte, `w` Platz 11, Teleports mit echter Karte), Lesezeit der Karte im Bot (Perf `evm`), Schritte 3–5.

## Nachtrag 109 (05.12.2026): VM-Ausweichen, Erstschlag-Anlauf, Läufe ab Schnellspeicher F1

- **[Nutzer, Testskript-Lauf 05.12.]** Vorhersage „immer 100 %“; einmal 4 Fehler nach zwei schnell hintereinander gedrückten Tasten (zwei Aktionen in einem Auswertefenster, kein Modellfehler). Auftrag: Vorhersage in den Bot (Ausweichen präziser), optional „Kämpfe möglichst von hinten beginnen“ (Hydra-/Krebssteine farmen), Läufe ab F1 (2 Todeswaffen, ~Etage 58–60) bis Etage 99, unvermeidbare Gegner entschlossen bekämpfen (Todeswaffen Maxim/Artea – Kampfsteuerung bevorzugt Todeswaffen-Angriffe schon seit 03.12.). Sicherung `local_audit/stand_vor_vm_ausweichen_20261205`.
- **`M.plan` (lufia_enemy_vm.lua):** Baumsuche über alle Folgen aus 4 Schritten + Schlag/Warten mit der exakten VM; Kontakt = nach der Aktion Gegner direkt neben Maxim, Klasse aus den Blicken (7F nur bei geradem Anlauf in den Rücken); Kosten wie das alte Modell (Kampf + Überraschungsgewicht), Wunschkontakte je Klasse, Nähe zu „unsicheren“ Gegnern, Abstand halten am Folgenende; `only_want` = beschnittene tiefere Suche nach einem Wunschkontakt. Kartenzellen/Feldarten je Etage zwischengespeichert (`io.map_key`). Offline gemessen (12 wache Gegner, echte ROM-Skripte): H=4 ~70 ms, H=5 ~0,5 s.
- **Bot (`CFG.DODGE_VM`, Rückfall altes Modell):** wacher Gegner (oder Erscheinungsziel eines verschwundenen) ≤ 6 Felder → Planung; abweichen, wenn die Alternative ≥ 0,2 besser ist. Sagt die VM für den gewählten Schritt keinen Kampf voraus, sperren Tödlich-/Zwei-Trupp-Wache ihn nicht mehr. Pendelschutz-Stufen nach Aktionen ohne Fortschritt (N=6): bis 2N Angriff auf den Gegner im Weg nur von hinten (7F), danach auch 3F; bis 4N weicht Maxim einem vorhergesagten Kampf weiter aus, danach kämpft er (`vm_give_up`). Ereignisse `dodge_vm`, `engage_vm`, `vm_give_up`; Zeit `vmplan` im Leistungsprotokoll.
- **`CFG.FIRST_STRIKE`:** Jagdziele nur im geraden Anlauf in den Rücken (Suche 5 Aktionen tief), nach 20 Jagdzügen auch 3F; ungewollte Klassen mit dem Ziel werden gemieden; unvermeidbare Kämpfe mit Überraschungsgewicht 4. **`CFG.FARM_IN_DEEP`:** Farmziele auch im Tiefenmodus (Hydras weiter nur mit Eiszauber, 2 Todeswaffen, vollen KP).
- **Attrappe (Bot-Code ausgeschnitten, Gegner mit echten ROM-Skripten, 4–7 Gegner im Raum, gleicher Start):** Weg zur Treppe, 60 Räume: ohne Ausweichen 53 Kämpfe/7 am Ziel/1× 7F; mit VM 40 Kämpfe/16 am Ziel/4 Zeitlimit, Klassen 12× 7F, 15× 3F, 12× normal, 1× BF (ohne: 34 normal, 11 BF). Jagd, 40 Räume: 7F 10 statt 2, 3F 10 statt 6, BF/80 2 statt 10 (Verfolger schauen Maxim immer an → kein Rückenangriff möglich).
- **Läufe ab Schnellspeicher:** `lufia_rl_episoden.lua` `START_SLOT` (Umgebung `LUFIA_START_SLOT`), jeder Lauf lädt den Slot; nach Niederlage kein Rückweg (auch nicht bei `START_ETAGE`; Endlos-Stand bleibt unberührt). Einstellungsfenster: Start „Schnellspeicher F1…F9“, Schalter „Präzises Ausweichen“, „Kämpfe möglichst von hinten beginnen“, „Steine auch im Tiefenmodus farmen“. `Ab_F1_starten.bat` (Standard 10 Läufe). Profil `einstellungen.txt`: F1_bis99_VM, Ausweichen an, Flucht vor tödlichen Trupps **aus** (Nutzer: entschlossen kämpfen), Tiefenmodus ab 60.
- Tests 636 OK (+4 Planung, +1 Schnellspeicher-Start). Läufe ab F1 zählen nicht als Rekord (nur ab Etage 1).
- **Offen:** echte Läufe (Kampfzahl je Etage, `dodge_vm`/`engage_vm`, Zeit `vmplan`), Erstschlag-Quote im Spiel (`contact_facing`), ob Schlagen gegen die Wand/„Warten“ (B) in der Tiefe zu oft eingesetzt wird.

## Nachtrag 110 (05.12.2026): Serie F1 ausgewertet, Stufen a/b/c, Dekarschwert-Schutz, Serienanzeige

- **Serie „F1_bis99_VM“ (10 Läufe ab F1 = Etage 57, Level 29):** erreicht 91, 74, 91, 71, 93, 59, 67, 73, 79, 74 (Median 74, bester 93; kein Rekord, Start ab Speicherstand). 131 Kämpfe: 20 Erstschlag (15 %), 102 normal, 9 überrascht. 9 von 10 Todeskämpfen begannen **normal** (nur Lauf 3 überrascht); Erzunhold (Art 23) beendete 4 Läufe (73–79), Golddrachen (163) 3. In 6 Todeskämpfen richtete die Gruppe 0–181 Schaden an (Flächenangriffe bis 97 % Gruppen-KP). Level am Ende 31–44. Dekarschwert 2/10 (Etage 58 bzw. 68). Fluchheiler in allen Läufen ab Start im Beutel. Auswertung: `local_audit/auswertung_serie_F1_20261205.html` (lokal, nicht im Repo; Kontaktklasse aus `battle_start contact=`, Ausgang aus `opening` 1/2/3 = Erstschlag/überrascht/normal, Level aus `rl/session_20261205_113207`).
- **Ursachen [DE, Ereignisprotokolle]:** (1) Paraklotz Etage 58 (Lauf 1): VM-Ausweichen vor einem Gegner im Weg → alter Schleifenschutz hielt das Pendeln für eine Schleife → `hunt.off` für die ganze Etage. (2) Lauf 3, Etage 91: `engage_vm` fand mehrfach einen 7F-Anlauf (teils 1 Schritt), die Tödlich-Wache sperrte ihn 10×; danach zog das normale Ausweichen den Anlauf zurück → Kontakt BF → überrascht → Tod. (3) Lauf 3: `capsule_fed item=84 Dekarschwert surplus=1` auf Etage 89 (Schutz kannte nur blaue Items + Prioritätsitems).
- **Stufen a/b/c [Nutzer 05.12.: „a) ausweichen, b) von hinten angreifen, c) reinlaufen und kämpfen, möglichst nicht überrascht“]** in `dodge_vm`: Zähler = Entscheidungen mit störendem Gegner ohne neuen Bestabstand (N=6). a) bis N ausweichen; a2) bis N+3 Kante zum Gegner sperren (Umweg); b) bis 2N 7F, bis 3N auch 3F (sofort b, wenn jede Folge in einen Kampf führt oder der Gegner `DODGE_VM_STILL`=4 Entscheidungen steht); begonnener Anlauf wird durchgezogen (`state.vm_commit`, max. 12 Schritte, Abbruch bei Kampf/Etage/VM sagt nein → `vm_commit_lost`); c) günstigste Kontaktklasse (höchstens N Umweg-/Warteschritte), sonst hineinlaufen. Geplanter Kontakt gibt `'engage'` zurück. Ereignis `vm_mode`.
- **Altlasten aus:** `VM_REPLACES_GUARDS` – Tödlich-/Zwei-Trupp-Wache nur noch ohne VM. Schleifenschutz schaltet das VM-Ausweichen nicht mehr ab und pausiert die Jagd nur 30 Aktionen (nach 3 Pausen Etage aus); ≤ 3 Felder vor der Treppe zählt die Pause nicht (Klötze noch holen).
- **Kapsel-Schutz:** alle Checklisten-IDs (Dekarschwert, Todeswaffen, Finisher-Gruppen inkl. Kombi-Teile) + Fluchheiler 0x02C werden nie verfüttert.
- **Serienanzeige:** `RL_Datensammlung_starten.bat` setzt `LUFIA_EPISODES`; Monitor zeigt „Serie: Lauf n/N“ rechts in der Laufzeile.
- Profil `einstellungen.txt`: LABEL F1_bis99_ABC, MULTI_GUARD/DEADLY_GUARD false (wirken mit VM ohnehin nicht). Test `test_rl_bridge.run_scene` liest die Nutzer-Einstellungsdatei nicht mehr. Attrappe (60 Räume Treppe / 40 Jagd) gleichwertig zu Nachtrag 109 (B: 42 Kämpfe, 15 am Ziel, 9× 7F, 17× 3F, 14 normal, 2 BF; Jagd unverändert 10× 7F). Tests 642 OK (+6 `test_abc_modus.py`). Sicherung `local_audit/stand_vor_abc_modus_20261205`.
- **Offen:** Kampfseite – normale Kämpfe gegen Erzunhold/Golddrachen gehen verloren (Gruppe kommt kaum zum Zug); Abaddon (Zap) wird nicht protokolliert.

## Nachtrag 111 (05.12.2026): Serie F1 #2 – 6/10 Abbrüche durch Pendeln behoben

**Befund (Serie 2, F1, Profil F1_bis99_ABC):** Etagen 58, 62, 64, 65, 66, 79, 67, 63, 60, 64. 6 von 10 Läufen
endeten mit „Festgelaufen (Schleifenschutz)“ (`navigation_exhausted` → `stop_error`), alle durch Pendeln in `dodge_vm`:
- Anlauf von hinten (`vm_commit`) wurde neu geplant und wechselte die Richtung (A-B-A), Gegner verhielt sich anders als vorhergesagt.
- Stufe b „sicherheit“: vor stillstehendem/schlafendem Gegner im Gang endlos zurück und wieder vor.
- Stufe c „kampf_klasse“ zog sich mehrfach zurück.
- Ursache dahinter: Nachtrag 110 hatte beim Schleifenschutz das Aussetzen des Ausweichens für die VM abgeschaltet, ohne eigenen Ausweg.

Kämpfe Serie 2: 47 (12 Erstschlag = 26 %, 3 überrascht = 6 %, 32 normal) gegenüber Serie 1: 131 (15 % / 7 % / 78 %).
Tode: Glotzer (überrascht, Kontakt 80 beim Ausweichen von hinten eingeholt), Goldgolem (trotz Erstschlag, 1 Flächenangriff,
0 Schaden ausgeteilt), Erzunhold (normal).

**Korrekturen (`lufia_ahnenhoehlen_bot_v1_7_9.lua`):**
- Anlauf verloren, wenn er `DODGE_VM_COMMIT_SLACK`=3 Schritte länger dauert als geplant oder Maxim ein Feld zum 3. Mal betritt;
  Gegner dann `DODGE_VM_ENGAGE_BAN`=40 Aktionen nicht mehr anlaufen (`state.engage_ban`, auch für die Jagd).
- Schleifenschutz mit VM: Anlauf vergessen + Gegner sperren + `DODGE_VM_FORCE_C`=15 Aktionen direkt Stufe c;
  ab dem 2. Erholungsversuch zusätzlich wie früher `dodge_pause_until` (sicherer Ausweg vor dem Abbruch).
- Stufe b: Sicherheits-Rückschritt nicht bei stillstehendem Gegner.
- Etagenwechsel setzt `engage_ban` und `vm_force_c_until` zurück.

**Attrappe (60 Räume):** Weg zur Treppe vorher 42 Kämpfe/15 Ziel/**3 Zeitüberschreitungen**, jetzt 43/17/**0**
(7F 9→5, BF 2→5); Jagd unverändert (14×7F). Zwei verworfene Varianten (Kampfklasse nur mit Kontakt, Sicherheit nur bis 2N)
kosteten Erstschläge. Tests: 643 OK (`test_pendulum_breakers_after_series_2`). Sicherung: `local_audit/stand_vor_pendelfix_20261205/`.

**Offen:** Kampfseite (Erstschlag gegen Goldgolem ohne Schaden; Erzunhold), Ausweichen vor verfolgenden Gegnern (Rücken frei).

## Nachtrag 112 (05.12.2026): Serie F1 #3 ausgewertet, Ausweichregeln des Nutzers, Zauber statt Blocken

**Serie 3** (nach Nachtrag 111, 10 Läufe ab F1/Etage 57): 68, 68, 63, 74, 90, 94, 82, 68, 79, 63 (Median 71; Serie 1: 74).
0 Schleifenschutz-Abbrüche. 174 Kämpfe (0,92/Etage; Serie 1: 0,62), Erstschlag 32 % (Serie 1: 15 %), überrascht 6 %.
7F (Rücken) 33/33 Erstschlag; 3F (Seite) 22 Erstschlag/19 normal/nie überrascht; BF (Gegner in unsere Seite) 7/16 überrascht.
Kampfanlass: Stufe c 57, Stufe b 50, Jagd 27, beim Ausweichen erwischt 32 (6 von 10 Toden). Stufe b wurde 87× nur wegen
„steht_still“ ausgelöst. Doppelkämpfe (0 Schritte dazwischen): S1 4, S3 1, keiner tödlich.

**Kontaktklassen (aus `contact_class`):** 7F = Maxim läuft dem Gegner in den Rücken; 3F = Maxim trifft die Seite (oder Gegner
mit Rücken, Maxim seitlich); normal = von vorne/Rücken an Rücken/beide seitlich; BF = Gegner läuft Maxim in die Seite;
80 = Gegner trifft Maxim von hinten.

**Regeln [Nutzer 05.12.]:** Allen Gegnern ausweichen außer Jagdzielen (Klötze; Stein-Gegner nach HUNT_DROP_TARGETS,
unverändert). Kämpfen nur, wenn ein Gegner den einzigen Weg versperrt (z. B. Zyklop in der Tür, Blick zu uns – dann
kein Erstschlag möglich) oder Maxim eingekesselt ist; dann Erstschlag versuchen (Rücken, sonst Seite). Immun gegen
Sofort-Tod [Nutzer, deckt sich mit Referenztabelle]: Höllenbote (=Leech, 121), Geisterkahn, Hades, Nosferato, Klötze.

**Umsetzung `dodge_vm`:**
- `blocks_path(slot)`: Ziel unerreichbar, wenn Gegnerfeld + Kontaktfelder (breite Gegner: 2 Spalten) gemieden werden.
- `esc = unavoidable or blocking`; nur dann sofort Stufe b. „steht still“ allein eskaliert nicht mehr.
- Neue Stufe a3 „geduld“ (bis `DODGE_VM_PATIENCE`=4 × N Entscheidungen): sicher warten, sonst sicher ausweichen.
- Stufe b mit eigenem Zähler `pr.b` (höchstens 2N): 7F, ab N Versuchen/eingekesselt/stillstehend auch 3F;
  versperrt + stillstehend ohne Anlauf -> sofort Stufe c. Bei nicht versperrendem Weg keine immunen Mit-Gegner anlaufen.
- Schleifenschutz-Zwang (`forced`) überspringt a/a2/a3/b.

**Kampf (`lufia_battle_control.lua`):** Todeswaffen-Träger gegen nur immune Gegner: `pick_weak_spell` – Zauber gegen
Elementschwäche (mittlerer Faktor > 1) zuerst, davon der stärkste (Zauberstärke × Faktor); reicht es nur ohne
Heilreserve, trotzdem zaubern; Blocken nur ohne bezahlbaren Zauber. Serie 3, Höllenbote Etage 68: Maxim und Artea
blockten jede Runde (Artea 18 MP, Reserve Stärker 8 MP). Nur Zauber auf alle (Zielwahl 0x81 belegt); Einzelzauber
nicht eingebaut (Menüablauf unbelegt).

**Attrappe (60 Räume):** Weg zur Treppe 43 Kämpfe/17 Ziel/0 Zeit -> 39/20/1; BF 5->2, 7F 5->6; Jagd unverändert.
Tests: 649 OK (`test_rules_after_series_3`, `test_deadly_weapon_casts_instead_of_blocking`,
`test_deadly_weapon_casts_without_heal_reserve_against_immune`, `test_deadly_weapon_prefers_weakness_spell_against_immune`).
Sicherung: `local_audit/stand_vor_ausweichregeln_20261205/`.

**Offen:** Kontakte beim Ausweichen trotz Vorhersage „kein Kontakt“ (6 Tode in S3) genauer untersuchen.

## Nachtrag 113 (05.12.2026): Serie F1 #4, Zaubersirup abgewertet, Flucht wenn nur Guy/Dekar leben

**Serie 4** (Regeln aus Nachtrag 112): 94, 61, 75, 69, 60, 70, 95, 66, 85, 74 (Median 72, Mittel 74,9; S1 74/77,2).
162 Kämpfe (0,86/Etage), Erstschlag 32 %, **überrascht 1 %** (S1 6 %, S3 5 %). Tode: 8 normal, 1 Erstschlag, 1 überrascht.
4 von 10 Toden gegen Trupps mit immunen Arten (Höllenbote/Nosferato/Hades). Todeswaffen-Träger zauberten jetzt
(84× Zauber, 6× Blocken; meist „Drache“). Lauf 1 (94): Schatzraum mit Drachen [Nutzer: Lauf sonst „top“].

**Zaubersirup [Nutzer]:** später höchstens 1/5 eines Heilsirups. `lufia_loot_values.lua` `mp_item_late`
(ab Etage 40, Faktor 28/55 für IDs 5/6/7): Zaubersirup 55 -> 28, Zaubertrank 35 -> 18, Zauberkrug 25 -> 13.
Nachschub-Regel in Notlagen (MP-Items mit Heilkundigem) unverändert.

**Flucht, wenn nur Guy/Dekar leben [Nutzer]:** `FLEE_LONELY=true`, `FLEE_LONELY_FROM=60` (unabhängig von FLEE_DEADLY).
Zu Beginn jeder Kampfrunde ab Runde 2: leben nur Guy (2) und/oder Dekar (5) und ist jemand gefallen -> `fleeing=true`;
vorhandener Fluchtweg (B am Rad der ersten Eingabe, Unten halten + A; Nutzer-Menüfolge), höchstens FLEE_MAX_TRIES,
danach wie nach jeder Flucht Rückzug/Beleben/Heilen. Ereignis `flee_decision reason=lonely`.

Tests 651 OK (`test_magic_syrup_is_worth_at_most_a_fifth_of_miracle_later`, `test_flee_when_only_guy_or_dekar_alive`).
Keine eigene Sicherung vor dieser Änderung; rückgängig: Block `mp_item_late` in lufia_loot_values.lua, zwei Zeilen `ml` in M.value (lufia_loot.lua), Block `FLEE_LONELY` in CFG und Rundenschleife.

**Später [Nutzer, erst definieren, wenn der Bot dorthin kommt]:** Zornpunkte farmen (ca. Etage 95–98); Etage 99:
Vorbereitung auf den Endkampf und Boss.

## Nachtrag 114 (05.12.2026): Schleifenschutz hält sich heraus, solange die VM ausweicht

**Analyse 30 Läufe (S1, S3, S4):** Tod je Kampf nach Etagen: 60–69 10/207 (5 %), 70–79 11/92 (12 %), 80–89 3/46 (7 %),
90+ 7/20 (35 %). Trupps mit immunen Arten: 8 Tode in 28 Kämpfen (29 %). Gefährlichste Arten: Erzunhold 7/19,
Höllenbote 6/13, Golddrachen 5/14.

**Befund S4:** 55 Kämpfe in Stufe c (6 Tode) und 49 in Stufe b (2 Tode). 40 von 65 Stufe-c-Eintritten folgten auf
`navigation_recovery`: Beim Ausweichen pendelt Maxim (Ausweichschritt, Wegsuche zurück, wieder ausweichen), der
Schleifenschutz erkennt nach 6 Feldwechseln eine Schleife und Nachtrag 111 erzwang dann 15 Aktionen Stufe c –
bevor Stufe b einen Erstschlag versuchen konnte. Attrappe mit nachgebauter Schleifenerkennung: 80 Auslöser in 60 Räumen,
meist bei „kontakt|umweg“ (Stufe a/a2).

**Verworfen:** „statt zurück aufs vorige Feld sicher warten“ – Attrappe 93 statt 80 Auslöser, weniger Ziele.

**Umsetzung:** `vm_busy` an der Aufrufstelle des Schleifenschutzes: letzte VM-Ausweich-Entscheidung höchstens
`DODGE_VM_GUARD_GAP`=4 Aktionen her, Stufenzähler noch nicht ausgeschöpft (since < (PATIENCE+3)·N, pr.b < 2N), kein
Zwang aktiv, höchstens `DODGE_VM_GUARD_SKIPS_MAX`=150 je Etage -> Verlauf des Schleifenschutzes zurücksetzen (keine
Erkennung). Warten zählt für ihn ohnehin nicht als Feldwechsel. Greift er doch: in Stufe c zuerst bis zu
`DODGE_VM_FORCED_WAITS`=8 Mal sicher warten (Stufe `cw`), dann hineinlaufen. Etagenwechsel setzt alles zurück.
Ausweichen selbst unverändert (Attrappe identisch: 39/20/1, Jagd 15×7F). Tests 652 OK
(`test_loop_guard_stays_out_while_vm_escalates`). Sicherung: `local_audit/stand_vor_pendel_warten_20261205/`.

**Weitere Hebel (noch nicht umgesetzt, Nutzer entscheidet):** Flucht vor Trupps mit immunen Arten bzw. bekannten Killern
ab Etage ~70; Schatzräume auf tiefen Etagen meiden.

## Nachtrag 115 (05.12.2026): Serie 5 – Lauf 9 erreicht Etage 99; Endkampf-Speicherstand, Flucht, Heilsirup, Fran

**Serie 5** (Nachtrag 114): 68, 68, 61 (Schleifenschutz, Ziel Truhe↔Treppe), 84, 69, 69, 65, 79, **99**, Lauf 10.
Lauf 9 [Nutzer sah zu]: Etage 99 erreicht (RAM 7F:E696 = 99), dort „Dialog oder Menü blieb offen“, Serie lud neu.
Endstand: alle vier Lv 42, Artea MP 138/337, Maxim 120/210, **kein Dekarschwert** (Checkliste dekarschwert=0).

**Etagenzählung:** Spielanzeige = RAM 7F:E696 [Nutzer: Speicherstand „auf 58“ = RAM 58; Lauf 9 endete bei RAM 99].
Der Bot rechnet intern RAM−1 (`dungeon_floor_now`, `lauf_uebersicht.csv`, Auswertungen). Neue Regeln dieses
Nachtrags nutzen RAM direkt: BOSS_SAVE_FLOOR, FLEE_IMMUNE_FROM, FLEE_LONELY_FROM, HEAL_TILE_SAFE_FROM. Alte Schwellen
(DEEP_FROM, Loot-Etagen u. a.) unverändert in Bot-Zählung – offen, ob vereinheitlichen.

**Umsetzung [Nutzer 05.12.]:**
1. Endkampf-Speicherstand: Beim Laden von RAM 98 und 99 je `savestate.save` in den BizHawk-State-Ordner
   (`Lufia (Germany).Boss_Etage<N>_<Zeit>.State`, nicht im Repo), Ereignis `boss_save`. Auf 99 danach
   `error('Endetage erreicht …')` -> Grund „Endetage erreicht (Speicherstand für den Endkampf)“; Episodenlauf beendet
   die Serie (`row.status='endetage'`, `client.pause`). Prüfung oben in der Hauptschleife vor der Feldsteuerungs-Prüfung.
2. Flucht „nur Guy/Dekar“: `flee_attempt` verlangte Eingabeschritt 0 – bei gefallener erster Figur beginnt die Runde
   bei der ersten lebenden (Serie 5: step=2/3, alle Versuche übersprungen). Jetzt Schritt = erste lebende Figur.
3. Flucht vor immunen Trupps ab RAM 68 (`FLEE_IMMUNE`), nur mit ≥2 angelegten Todeswaffen [Nutzer: die Regeln für tiefe
   Etagen beruhen darauf]; danach Trupp 200 Aktionen nicht anlaufen. Aussichtslos (gleicher Trupp/gleiche Stelle,
   kein Wegkommen, 4 Fluchten/Etage, Flucht 3× misslungen) -> `state.force_allout` -> `ctx.force_allout` -> allout.
4. Vorbeugende Gruppenheilung (`preheal_immune`): Runde 1, immune Art mit AGL > AGL des Zaubernden
   (Höllenbote 220, Hades 156; Artea ~143), stärkste bezahlbare Gruppenheilung aus HEAL_ALL; Artea bevorzugt, Maxim nur,
   wenn Artea nicht kann. Valor nicht genutzt [Nutzer: Valor auf alle heilt 500/Ziel, belebt nur selten; Zielwahl-Menü
   für Valor auf alle unbelegt]. **Korrigiert in Nachtrag 116**: Valor geht im Menü genau wie Champion [Nutzer].
5. Heilsirup füllt MP (`MIRACLE_MP_BELOW`=0,20, `MIRACLE_MP_MIN_STOCK`=4): nur ohne Gefallene und ohne Item 5/6/7.
6. Fran: Start mitten in der Höhle (RAM > 2) -> Kapselmonster aus dem Speicherstand behalten, nicht auslosen.
7. Ohrring (0x146): ROM-Platz 5 (Ring) korrekt erkannt, Trägermaske 18 = nur Selan/Tia -> niemand in der Gruppe kann
   ihn tragen; keine Änderung.
8. Heilfeld ab RAM 31 nur ohne wachen Gegner ≤2 Felder am Weg und nur, wenn kein Heilzauber bezahlbar ist
   (Ereignis `heal_tile_skipped`); Etage 1–30 wie bisher.
9. Lauf 9, Etage 85 (Bot-Zählung 84): 4 Kämpfe/85 Truhenschritte für einen Kristallstab (Prioritätsliste „empfohlene
   Waffen“ 13+–29+). `priority_until` = 40 für diese fünf Waffen.

Tests 665 OK (neu u. a. `test_preheal_in_round_one_against_faster_immune_enemies`, `test_forced_allout_when_flight_is_hopeless`,
`test_miracle_refills_mp_of_empty_healer`, `test_boss_savestate_and_series_stop`, `test_flee_starts_at_first_living_member`,
`test_recommended_mid_game_weapon_loses_priority_deep`). Sicherung: `local_audit/stand_vor_bosspaket_20261205/`.

**Offen:** Ziel-Pendeln Truhe↔Treppe (Serie 5 Lauf 3); Sonderregeln mit nur einer Todeswaffe [Nutzer: eigene Daten nötig];
Zornpunkte-Farmen 95–98 und Endkampf (erst definieren, wenn der Bot dorthin kommt).

## Nachtrag 116 (06.12.2026): Dritter Kampf → alles raushauen; Valor beim Vorheilen

1. **Dritter Kampf gegen denselben Trupp** [Nutzer: „Spätestens beim dritten Kampf gegen genau denselben Trupp / Aktor /
   Gegner, sollte der Bot ALL OUT kämpfen und nicht mehr versuchen, zu flüchten.“]: `attack_combat` zählt je Etage und
   Feld-Slot (Kontakt-Slots aus `remember_encounter`) die Kämpfe (`state.slot_fights`, Schlüssel `Etage:Slot`). Hatte ein
   Kontakt-Slot schon `ALLOUT_AFTER_FIGHTS = 2` Kämpfe, gilt: keine Toedlich-Flucht, keine Immun-Flucht,
   `state.force_allout=true` (Ereignis `flee_skipped reason=third_fight`). Die Rettungsflucht „nur noch Guy/Dekar leben“
   bleibt bewusst aktiv (Annahme, beim Nutzer nachzufragen). Grenze: Kontakt-Slots = alle aktiven Feldgegner ≤ 2 Felder,
   ein unbeteiligter Nachbar zählt mit.
2. **Valor beim Vorheilen** [Nutzer: „das geht genau gleich, nur dass der bot valor auswählt statt champion“]:
   `M.PREHEAL_ALL = {Valor 0x1E 30 MP, Champion, Stärker, Strong}`, gleicher Menüweg `heal_all` (A/Up, Zauber, R bis alle
   markiert). Nur für die vorbeugende Gruppenheilung; die übrigen Gruppenheilungen bleiben bei `M.HEAL_ALL`.

Tests 670 OK (neu: `test_third_fight_against_same_group_goes_all_out`, `test_preheal_prefers_valor`,
`test_preheal_falls_back_to_champion_without_mp_for_valor`). Sicherung: `local_audit/stand_vor_dritter_kampf_valor_20261206/`.
Beobachten in der nächsten Serie: Ereignisse `flee_decision reason=immune`, `flee_skipped reason=third_fight|immune_hopeless`,
`battle_plan … preheal_immune … what=Valor`.

## Nachtrag 117 (06.12.2026): Serie vom 06.12. komplett gestoppt (Heilsirup-MP); Start ab 58 aufgeräumt

1. **Serie 06.12. 00:32–00:43 (10 Läufe ab F1)**: alle 10 nach 0–2 min mit „Menue (Heilung/Ausruestung):
   Sicherheitsstopp“ beendet (Etage 58–60). Ursache aus Nachtrag 115: `miracle_mp_refill` nutzt den Belebe-Ablauf, dessen
   Wirkungsprüfung nur KP-Anstieg kannte. Artea hatte volle KP (248/248), MP 43/279 → `heal_effect_not_observed`. Der
   Monitor zeigt, dass der Heilsirup wirkte (MP 43 → 279, Menüweg korrekt); einmal mit fehlenden KP ging es durch
   (`revive_end used=1`). Fix: `effect_seen` zählt bei Heilsirup im Belebemodus auch MP-Anstieg (weniger Heilsirup im
   Beutel bleibt Pflicht). Der alte Test prüfte nur `revive_start` – jetzt mit vollen KP, Ergebnis MP und Bestand geprüft
   (schlägt mit altem Code fehl). Sicherung: `local_audit/stand_vor_heilsirup_mp_fix_20261206/`.
2. **Start ab 58 ohne F1-Risiko** [Nutzer]: F1 (`Snes9x.QuickSave1.State`, 02.12. 22:21) byte-gleich kopiert nach
   `BizHawk\SNES\State\Lufia (Germany).Etage58.State` (+ `.txt` floor=58, floor_raw=58), schreibgeschützt; zweite Kopie in
   `State\Sicherung\F1_Etage58_vom_20261202.State`. Einstellungsfenster bietet „Speicherstand Etage 58 (Sicherung von F1)“;
   `einstellungen.txt` steht darauf. Fehlt ein fest gewählter Speicherstand oder lädt er nicht, hält der Runner jetzt an
   (vorher: normaler Einstieg ab Etage 1).
3. **Aufgeräumt**: im Hauptordner nur noch `Einstellungen.bat`; alle anderen Start-Bats in `Werkzeuge\` (Pfade auf `..\`
   angepasst; `Ab_F1`/`Ab_Etage70` durch das Fenster ersetzt, nur noch als Reserve). Sicherung:
   `local_audit/stand_vor_aufraeumen_start58_20261206/`. Tests 670 OK.

**Nachtrag 117a (06.12.2026, 11 Uhr)**: Die Serie ab 58 stoppte weiter nach dem Heilsirup – zweite reine KP-Prüfung in
`verify_use` (`no_target_healing`). Jetzt zählt dort bei Heilsirup auf ein lebendes Ziel auch ein MP-Anstieg. Der Test
aus 117 meldete schon `fault`, prüfte aber nur auf den alten Fehlertext; jetzt verlangt er ein Ergebnis ungleich `fault`
und kein `*_fault`-Ereignis (Mock: `revived`, MP 2→100, Bestand 5→4). Einstellungsfenster: Zwei-Trupp-Schutz und
Tödlichen-Trupps-Ausweichen entfernt (bei VM wirkungslos); „Vor tödlichen Trupps im Kampf fliehen“ umbenannt und
erklärt. Tests 670 OK.

## Nachtrag 118 (06.12.2026): Lauf bis Etage 99 mit allen neuen Regeln; Serie läuft nach Endkampf-Stand weiter; Start ab 98/99

1. **Serie 06.12. 11:29 (ab Etage 58)**: Lauf 1 erreichte Etage 99 ohne Niederlage (38 Kämpfe: 15 Erstschlag, 22 normal,
   1 überrascht). Heilsirup-MP 6× ohne Fehler; Immun-Flucht 7×; „3. Kampf → All-out“ 4× (alle gewonnen); Valor als
   Vorheilung auf Etage 76 (Hades, BEW 156 > 152), alle 4 Ziele markiert. Endkampf-Stände `Boss_Etage98/99_20261206_*`.
   Die Serie endete danach planmäßig – die übrigen 9 Läufe fielen aus.
2. **Serie läuft weiter** [Nutzer]: Runner bricht bei „Endetage erreicht“ nicht mehr ab (Status `endetage`, nächster Lauf
   lädt den Start neu). Endkampf-Stände tragen Zeitstempel → nichts wird überschrieben.
3. **Start ab 98/99** [Nutzer]: Einstellungsfenster bietet den jeweils neuesten `Boss_Etage98/99_*.State`
   (`LUFIA_START_DATEI`, Runner `enter_file`). Start auf 99 hält mit „Bosslogik fehlt noch“ an (`CFG.BOSS_LOGIC=false`),
   statt ziellos auf Etage 99 zu laufen; Start auf 98 läuft normal und legt auf 99 einen neuen Endkampf-Stand an.
4. **Endstand Etage 99** (WRAM-Abzug, Namen aus der DE-ROM lokal gelesen): kein Dekarschwert; Maxim Todesschwert (IP 255),
   Artea Hackebeil (IP 253), Guy Riesenaxt (IP 91), Dekar Zirkonflegel (IP 0); Beutel u. a. 2 Fluchheiler, Todesrute,
   3 Heilsirup, 11 Krafttrank. Dekarschwert-IP „Todeskuss“ = hp_half, Kosten 255 (volle Leiste) [ROM-DE/Itemdaten].

Tests 671 OK. Sicherung: `local_audit/stand_vor_serie_weiter_20261206/`.

## Nachtrag 119 (06.12.2026): Dekar spart Zornpunkte ab Etage 80; IP-Farm-Plan des Nutzers

1. **Dekar spart IP** [Nutzer: „am besten, wenn Dekar ab Etage 90 oder so keine Zornpunkte mehr ausgibt … vielleicht schon
   ab 80“]: `CFG.IP_SAVE_DEKAR_FROM = 80` (RAM/Spielzählung); `ctx.ip_save(id)` sperrt in `lufia_battle_control` beide
   IP-Schritte (heilende Zornangriffe und Zornangriffe) für Dekar (id 5). Anlass: Lauf 06.12. 11:29 – Dekar gab auf
   Etage 72, 81 und 86 IP aus (Anzeige 200/243/228) und kam mit 0 IP auf Etage 99 an. Test
   `test_ip_saved_when_member_must_keep_gauge` (Gegenprobe ohne Sperre: IP-Angriff).
2. **IP-Farm-Plan [Nutzer, noch nicht gebaut]**: nur wenn Dekarschwert vorhanden und Dekar < 255 IP. Kupferdrache suchen
   (auch zusammen mit einem anderen Drachen); andere Gegner mit Todeswaffen bzw. Todeszauber (z. B. Terror) entfernen, bis
   nur ein Kupferdrache lebt; dann alle blocken, Artea (schnellste) heilt – Dekar erst unter ~300 KP (Drachen-Flächenangriff
   ca. 200–300), andere früher, außer sie farmen selbst IP; Artea ohne MP → Heilsirup/MP-Item im Kampf durch eine andere Figur.
   Bei 255 IP Drachen besiegen. Danach: ausrüsten, Fluchheiler, Zornwaffen anlegen, Kapselmonster mit Resten füttern, Boss.
   Offen: deutscher Name/Art-ID des Kupferdrachen (nicht im Gefahrengedächtnis: dort 155–163 Mini-, Eis-, Blut-, Dunst-,
   Gras-, Nacht-, Rost-, Glanz-, Golddrachen), Item-Einsatz im Kampf, Reihenwechsel, Fluchheiler-Wirkung auf Todeswaffen.

## Nachtrag 120 (06.12.2026): Spielaufnahme (Nutzer spielt, Bot guckt ab); Endkampf-Stand auch auf 97

1. **Kupferdrache = Rostdrache** [Nutzer] (Art 161 im Gefahrengedächtnis; „Copper Dragon“ der Community-Anleitung).
2. **Spielaufnahme** [Nutzer: „Spielstand auf Ebene 97 laden und selbst spielen … Zornpunkte farmen und Boss spielen und
   du dir das danach ansiehst und abguckst“]: `Lua Skripte/lufia_spielaufnahme.lua`, Start über Einstellungsfenster
   „Selbst spielen (Aufnahme)“ (lädt den gewählten Start über `LUFIA_AUFNAHME_START`). Drückt nie Tasten, schreibt nie
   in den Speicher. CSV `Lufia_RAM_Lab/aufnahmen/spiel_<Zeit>.csv`: Tasten, Phase, Etage, Kampfmenü (1BE8/24/26/27/12/14,
   aktive Figur, Zielmarken), Feldmenü, Gruppe mit IP (+0xBC), Gegner mit Namen, Beutel-/Ausrüstungs-/IP-Änderungen
   (Itemnamen zur Laufzeit lokal aus der DE-ROM). RAM-Abzüge (128 KiB, höchstens 600): Kampfbeginn/-ende, jedes A im
   Kampf, Beutel/Ausrüstung, Etage, Laden, Taste M (Markierung). Trockentest mit nachgebildeter BizHawk-Umgebung und
   WRAM-Abzug Etage 99 (Spalten, Abzüge, IP-Änderung geprüft). Private Daten – nicht veröffentlichen.
3. **Endkampf-Stand auch auf 97**: `BOSS_SAVE_FROM = 97` (vorher 98–99); Fenster bietet den neuesten `Boss_Etage97/98/99`.
   Ein Stand auf 97 entsteht erst im nächsten Lauf, der dort ankommt.

## Nachtrag 121 (06.12.2026): Auswertung Nutzer-Spiel ab Etage 98 (IP-Farmen + Endgegner)

Aufnahmen `aufnahmen/spiel_20261206_184440` (Versuch 1) und `spiel_20261206_184722` (Versuch 2), privat.
1. **Rostdrachen** (Art 161, 2400 KP) treten nach Nutzer auf Etage 80–98 auf. Versuch 1: Rostdrache + Glanzdrache (162,
   2800 KP) → Niederlage [Nutzer: „Man sollte wirklich am besten nur auf die Kombination von 2 Kupferdrachen gehen“].
   Versuch 2: zwei Kämpfe gegen 2 Rostdrachen; je einen schnell besiegt, dann Blocken/Heilen. Dekar-IP 0 → 108
   (1. Farmkampf), 108 → 255 (2. Farmkampf). Guy dabei 91 → 255, Artea 253 → 255.
2. **Gegenstand im Kampf [DE, gemessen]**: Ring links = Befehl 9 (Gegenstand; rechts 12 = Blocken, oben 0 = Zauber,
   unten 6 = Zorn). Liste einspaltig in Beutelreihenfolge: Cursor 0x12 = 2 × Beutelplatz (Heilsirup Platz 15 → 30),
   0x14 = sichtbare Zeile (0–5, scrollt). A → Modus 02 (Gruppenziel), Zielmarken 0x1BB3+4·i; Guy gab Maxim (Index 2)
   Heilsirup: Bestand sinkt beim Auswählen (3>2), steigt zu Rundenbeginn kurz (2>3), sinkt bei Ausführung (MP 59 → 211).
3. **Fluchheiler [DE, gemessen + ROM]**: macht aus dem verfluchten Teil ein anderes Item: Todesschwert 0x45 → 0x46,
   Hackebeil 0x92 → 0x93. ROM: 0x46 Todesschwert ATP 120, IP 22 „Schlachtruf“ (hp_sixth, Kosten 128); 0x7E Todesrute
   ATP 110, IP 21 „Verwüstung“ (hp_eighth, Kosten 64 → 3× je Kampf); 0x93 Hackebeil ATP 150 ohne IP. Nutzer entfluchte
   Todesschwert + Hackebeil, rüstete Maxim aber mit Megaschwert aus [Nutzer: Fehler – Todesschwert 1/6 anlegen]; die
   verfluchte Todesrute wurde verfüttert. Richtig wäre: Fluchheiler auf Todesschwert (Maxim) und Todesrute (Artea).
4. **Endgegner „Meister“ (Art 223, 9980 KP)**: nach 3 Runden 4945 KP übrig (Schaden 1944 / 1522 / 1569 = 5035), dann
   geflohen. Runde 1 IP: Maxim Megaschwert (64), Dekar Düsterauge (196), Artea Puffer (164), Guy ohne IP-Waffe.
5. **Spielaufnahme erweitert**: Ereignis `gegner_kp` bei jeder Gegner-KP-Änderung im Kampf (Schaden je Aktion).

Gewünschtes Verhalten [Nutzer, noch nicht gebaut]: ab ~96–98 einen leicht erreichbaren, isolierten Trupp aus genau
2 Rostdrachen (Feldvorschau) von hinten angreifen; einen mit Todeswaffen/Todeszauber entfernen; dann alle blocken, Artea
heilt (Dekar erst < 300 KP), MP per Heilsirup im Kampf; bei Dekar 255 IP den Drachen besiegen. Vor dem Boss: Ausrüstung
auf Schaden (Bruchteil-IP, 3-fach-IP), Fluchheiler, Kapselmonster mit allen Resten füttern; im Kampf Schaden je Figur/
Angriff/Runde mitzählen, Stand nach 3 Runden.

## Nachtrag 122 (06.12.2026): Endkampf-Übung ab Etage 99 (Bossmodus, Schadenszähler)

Sicherung vorher: `local_audit/stand_vor_bossmodus_20261206`. Start: Einstellungen → „Endkampf-Speicherstand Etage 99“,
Serie mit 1 Lauf. `BOSS_LOGIC = true` ersetzt den bisherigen Stopp „Bosslogik fehlt noch“.
1. **Fluchheiler-Schwelle korrigiert** (`lufia_healing.lua`): Freigabe der Todeswaffen jetzt ab Nutzer-Etage 99
   (RAM 7F:E696 = 99). Vorher wurde RAM−1 verglichen → Freigabe erst ab RAM 100, also nie vor dem Endgegner.
2. **Ablauf `boss_run()`** (Bot, beim Start auf RAM ≥ 99): Fluchheiler auf alle getragenen verfluchten Teile →
   Optimal + Boss-Waffe/-Stein → Kapselmonster mit allen Resten (Futterplan aus, Schutz der blauen/Checklisten-Items
   aus; Vorräte/Fluchheiler bleiben über `supplies`) → `BOSS_WALK_STEPS` = 27 Felder hoch (Halten von Oben, jede
   y-Abnahme zählt; Abbruch, sobald der Dialog die Feldsteuerung sperrt) → Dialog nach Nutzer: 3 s, A, 1 s, A, 2 s, A,
   2 s, A, 1 s, A, danach bis zu 3× (1 s, A); vor jedem A wird geprüft, ob der Kampf schon läuft → Kampf → Laufende
   „Endkampf: Sieg/Boss geflohen, X Schaden, nach 3 Runden Y KP“ (Runner-Status `endkampf`).
3. **Boss-Ausrüstung** (`lufia_boss.lua` `plan_member`, über `accessory_plan` nur im Bossmodus): beste Kombination aus
   Waffe und Stein nach geschätztem Schaden über 3 Runden. Je Runde die beste bezahlbare Zorn-Attacke, sonst normaler
   Angriff (≈ 0,56 × ANG). Bruchteile = Anteil der mittleren Boss-KP (0,75 × 9980), starke Einzel-IP ≈ 3× normal
   [Strategie/Community, DE ungeprüft]. Verfluchte Teile nie; ein getragenes verfluchtes Teil sperrt den Platz;
   Charaktermaske beachtet. Beispiel: 255 Zorn reichen für nur 1× Schlachtruf (2 × 128 = 256).
4. **Boss-Zweig der Kampfsteuerung**: Zorn-Attacke mit dem höchsten geschätzten Schaden bei aktuellen Boss-KP, sonst
   stärkster Angriffszauber (wenn > normaler Angriff), sonst Angriff. Kein Heilen/Blocken, kein Zorn-Sparen (Dekar), keine
   Flucht (auch nicht „nur Guy/Dekar leben“).
5. **Schadenszähler** (je Bild, nur lesen): Ereignisse `boss_damage` (Runde, Figur, Art, Kosten, Schaden, Rest-KP) und
   `boss_summary` (gesamt, je Runde/Figur/Art, KP nach 3 Runden, Flucht/Sieg), dazu `boss_equipment` und `boss_prep`.
   Zuordnung [DE gemessen, Aufnahme 184722]: Zorn wird beim Start der Aktion abgezogen, der Schaden folgt ~160 Bilder
   später → Schaden gehört zum ältesten offenen Abzug vor diesem Bild. Zorn ohne Schadensklasse (z. B. Puffer) wird
   nicht vorgemerkt. Treffer ohne Abzug = „angriff“ (Figur nicht bestimmbar). Flucht [DE gemessen]: Boss-KP springen zu
   Beginn der 4. Runde auf 0 (4945 → 0) → zählt als Flucht, nicht als Schaden.
6. Tests: `tests/test_boss.py` (15), `test_healing.py` (+2: Etage 99 entflucht Todeswaffen, 98 nicht).
7. **Nachbesserung (Nutzerstart F2, Etage 99)**: Start brach mit „Kartenraster beim Skriptstart ungültig“ ab (3759/8064
   bekannte Kachelbytes – der Bossraum ist keine normale Höhlenkarte). Auf RAM ≥ 99 mit `BOSS_LOGIC` entfällt jetzt die
   Kachelprüfung; `boss_field_ready` wartet nur auf: kein Kampf, Feldsteuerung frei, Position 30 Bilder unverändert
   (auch nach Fluchheiler/Ausrüstung/Kapselmenü). Sicherung: `local_audit/stand_vor_boss_kartenstart_20261206`.
8. **Nachbesserung nach Nutzerläufen 20:25–20:30** (Sicherung `local_audit/stand_vor_bossraum_feld_20261206`):
   - Vorbereitung lief nicht (Fluchheiler/Ausrüstung `field_not_ready`, Kapsel `not_field`): Bossraum hat
     `map_id` 0xF1 statt 0xF0 [DE gemessen] → Monitor-Phase „unknown“. `classify` erkennt den Bossraum (0xF1, Etage
     ≥ 99, Dienstbank 0x83, kein Text) jetzt als Feld. Folge vorher: Maxim behielt das verfluchte Todesschwert (ohne IP) →
     keine 1/6-Attacke; Kapselmonster nicht gefüttert.
   - Bot versuchte vor dem Meister zu fliehen (Immun-Flucht, 1. Runde verloren): `third` wurde durch die
     Dritter-Kampf-Regel überschrieben → jetzt `third=third or …`.
   - Zähler: Drache-Zauber braucht ~636 Bilder vom MP-Abzug bis zum Treffer → Zuordnungsfenster 1800 Bilder.
   - Ergebnis 2961 Schaden, 7019 KP nach 3 Runden, Flucht korrekt erkannt. Text jetzt „nicht geschafft, Boss geflohen“
     [Nutzer: nur ein Sieg innerhalb von 3 Runden zählt; nach der Flucht muss man mit der Gotteshand raus]. Beobachtung:
     zu Kampfbeginn wurden die MP aller Figuren voll aufgefüllt (Maxim 59 → 211, Artea 252 → 345).

## Nachtrag 123 (06.12.2026): Zähler-Korrektur (Zorn im Trefferbild), kalibrierte IP-Faktoren, IP-Farmen an Rostdrachen

Sicherungen: `local_audit/stand_vor_zaehler_ip_fix_20261206`, `local_audit/stand_vor_rostdrachen_farm_20261206`.
1. **Bot-Lauf 204603 (Vorbereitung erstmals vollständig)**: Fluchheiler auf Maxim (0x45 → 0x46) und Artea (0x92 → 0x93);
   Maxim Todesschwert per Boss-Plan, Artea Echsenex (Optimal), Guy Bomber-Waffe; Kapselmonster 16 Teile, Leiste 3 → 29,
   beim 17. entwickelt (Form 2 → 3; das Schließen meldete deshalb `capsule_close_failed`, Ablauf lief weiter).
   Ergebnis 5487 Schaden, 4493 KP nach 3 Runden, geflohen.
2. **Zähler-Zuordnung korrigiert** [Nutzer: Artea vor Maxim; BEW 174 > 98 > 66 > 65]: Zorn wird im Bild des Treffers
   (oder kurz danach) abgezogen, nicht beim Aktionsstart → Abzug ± 60 Bilder zum Treffer; Zauber weiter per Warteschlange
   (MP beim Start). Runde 1 richtig: Artea Echsenex 585, **Maxim Schlachtruf 1348** (≈ 1/6 der aktuellen KP), Guy Bomber
   341, Dekar Angriff 418. Treffer werden 60 Bilder verzögert gemeldet (Rest bei Kampfende).
3. **IP-Faktoren kalibriert** (× normaler Angriff 0,56 × ANG): stark einzeln 2,0 (Echsenex), Fläche 1,1 (Bomber), stark
   Fläche 1,6 (Düsterauge, Nutzer 600–700), Einzel 1,5 (ungemessen). Bruchteile = Anteil der aktuellen Boss-KP.
4. **IP-Farmen** (`CFG.IPFARM`, Etage 96–98 Spielzählung, solange Dekar < 255 Zorn, höchstens 3 Farmkämpfe): Ziel in der
   Jagd = Trupp aus genau 2 Rostdrachen (Art 161), alle ≥ 70 % KP, jemand mit Gruppenheilung + MP; Schatzraum/zweiter
   Trupp daneben schließen wie bei der Jagd aus. Kampf: keine Flucht; 2 Drachen → Angriff (Todeswaffen, nicht immun);
   1 Drache → alle blocken, Gruppenheilung (Valor/Champion/Stärker) wenn jemand < 55 % – Dekar erst < 300 KP, solange
   seine Anzeige nicht voll ist; alle Anzeigen voll / keine Heil-MP → Drachen besiegen (ohne Zorn); jemand gefallen →
   normale Logik ohne Zorn. Dekar voll → `ipfarm_done`: ganze Gruppe spart Zorn bis zum Endgegner.
   Noch nicht: Heilsirup im Kampf (Artea-MP), Angriff von hinten gezielt.
5. Tests: `tests/test_ipfarm.py` (9), `test_boss.py` (Zähler neu). Gesamt 705 OK.

## Nachtrag 124 (06.12.2026): Heilsirup im Kampf, Furie im Endkampf, Rostdrachen-Eröffnung, Farmziel nur von hinten

Sicherung: `local_audit/stand_vor_sirup_furie_eroeffnung_20261206`.
1. **Heilsirup im Kampf** (`battle_control` Plan `item`): Links+A → Liste (Rad, Befehl 9), 0x12 = 2 × Beutelplatz
   (Runter +2), A → Gruppenziel (Modus 02, Seite 00), Zielcursor 0x26 = Gruppenindex (Runter +1), A. Jeder Schritt wird am
   RAM geprüft; vor dem bestätigenden A Abbruch zurück zum Rad [DE gemessen, Aufnahme 184722]. Im IP-Farmen: kann der
   Heiler keine Gruppenheilung mehr bezahlen, gibt eine Figur ihm Heilsirup (höchstens einer je Runde). Erst ohne Heil-MP
   und ohne Sirup wird der Drache besiegt.
2. **Furie im Endkampf** [Nutzer: deutscher Name von „Trick“, +20 % ANG für alle, auf alle wirken]: Runde 1, Artea
   (sonst wer sie kennt), wenn ≥ 2 andere Figuren leben. Zauber-ID über den ROM-Namen „Furie“, nicht geraten; Ziel alle
   über den Gruppenheil-Menüweg (Modus 01 + R). Ist der Zauber im DE-Spiel kein umschaltbares Gruppenziel, bricht die
   Eingabe vor dem A ab → normaler Angriff.
3. **Rostdrachen-Eröffnung** [Nutzer: 2 Todeswaffen töten oft beide, 0,8 × 0,8]: Runde 1 greift nur eine Todeswaffe an
   (Artea, sonst die erste), die zweite blockt bzw. heilt. Ab Runde 2, solange beide leben: Etage 96–97 beide, wenn alle
   gesund (≥ 55 %); ab `IPFARM_CAREFUL_FROM` = 98 weiter nur eine. Trupps aus 1 Rostdrachen zählen auch
   (`IPFARM_GROUP_MIN` = 1).
4. **Farmziel nur von hinten**: für Rostdrachen-Farmziele bleibt die Jagd „geduldig“ (nur Kontaktklasse 7F = sicherer
   Erstschlag), auch nach `FIRST_STRIKE_PATIENCE` Zügen.
5. Tests: `test_ipfarm.py` (14), `test_boss.py` (+ Furie). Gesamt grün.

## Nachtrag 125 (07.12.2026): Rekord ab Etage 1 – Etage 98 (zuerst als 99 gezählt, s. Nachtrag 126)

Sicherung: `local_audit/stand_vor_rekord99_commit_20261207`.
1. **Lauf `run_20261207_091723`** (Serie ab Etage 1, 08:22–15:06, 7 Läufe + 1 vom Shutdown abgebrochen): Etage 1 → 99 in
   81 min Echtzeit, 101 Kämpfe, 113 Truhen; danach Speicherstand für den Endkampf (Endetage = Serienende, der Bosskampf
   läuft erst beim Start vom Speicherstand 99). Bisheriger Rekord ab Etage 1: 75 (Spielzählung).
2. **IP-Farmen live**: Etage 96, 2 Rostdrachen, Kontakt 7F (Erstschlag), 13 Runden; laut Plan-Protokoll blocken alle vier jede Runde,
   auch Artea (Abweichung von der Eröffnung „Artea greift an“ – offen), 2 × Valor. Guy gefallen → `ipfarm_finish gefallen`. Anzeigen danach: Dekar 139 → 255, Maxim 255,
   Artea 233. Speicherstände 97/98/99 angelegt.
3. **Tode der Serie**: alle 5 mit Kontaktklasse FF (frontal), Kampfbeginn normal (Eröffnung 3), keine Überraschung.
   Ein Lauf endete auf Etage 36 mit Menü-Sicherheitsstopp `spell_main_missing` (Zaubermenü). Offen.
4. README: Rekordgrafik `docs/images/record_run_{de,en}.png` (`readme_visualisierungen.py`, `record_run`), Meilenstein
   „IP-Farmen + Boss-Modus“, Startdateien jetzt unter `Werkzeuge/` (in `.gitignore` freigegeben),
   `Lua Skripte/einstellungen.txt` bleibt lokal.

## Nachtrag 126 (07.12.2026): Etagenzählung korrigiert, Bossraum statt RAM 99

Sicherung: `local_audit/stand_vor_bossraum_etagen_20261207`.
1. **Befund** [Nutzer: erste Etage zeigt 1; 99 = Bossetage, immer gleiches Layout, keine Treppe] [DE Lauf 091723]:
   Die letzte Etage des Rekordlaufs hatte 4 Truhen und eine Treppe bei (32, 75), aber schon RAM 7F:E696 = 99. Im Bossraum
   (Karte 7E:05AC = F1, Start bei 11/46) steht der Zähler ebenfalls auf 99. Also: **Spiel-Etage = RAM−1 = Bot-Zählung**,
   im Bossraum 99. Die Regel „Spiel-Etage = RAM“ (05./06.12.) war falsch.
2. **Folgen für Nachtrag 125**: Rekord = Etage 98 (vorher 74, nicht 75); IP-Farmen lief auf Etage 95; Speicherstände
   „Boss_Etage97/98/99_20261207“ liegen auf den Etagen 96/97/98; „Etage58.State“ (RAM 58) ist Etage 57. Der Lauf endete auf
   Etage 98 vor der Treppe (kein Tod), weil der Bot RAM 99 für die Bossetage hielt. Fluchheiler für die Todeswaffen kam
   eine Etage zu früh (Etage 98).
3. **Code**: `IPF.boss_room()` (Karte F1 und RAM ≥ 99), `IPF.floor()` (Bossraum 99, sonst RAM−1). IP-Farmen,
   FLEE_IMMUNE_FROM, FLEE_LONELY_FROM, HEAL_TILE_SAFE_FROM, IP_SAVE_DEKAR_FROM, IPFARM_CAREFUL_FROM und Boss-Speicherstände
   rechnen jetzt in Spiel-Etagen. Endkampf: Im Bossraum (Skriptstart oder mitten im Lauf nach der Treppe von 98) auf
   freie Feldsteuerung warten, Speicherstand 99 anlegen, `boss_run()`; ohne BOSS_LOGIC endet der Lauf wie bisher.
   Speicherstände sonst auf BOSS_SAVE_FROM (97) und 98. `lufia_healing`: Todeswaffen erst im Bossraum entfluchen.
4. README/Grafiken auf Spielzählung umgestellt (Rekord 98, Speicherstand 57, Atlas E1–E98). Testumgebung: `lupa` fehlte
   im Python (Lua-Tests liefen nicht); nachinstalliert, 711 Tests OK.
