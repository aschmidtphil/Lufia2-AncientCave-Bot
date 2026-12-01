# Lufia II – Ahnenhöhle: autonomer Bot, RAM-Labor und Run-Viewer

**Aktualisiert:** 11. November 2026  
**Neue Testfassung:** `Lua Skripte/lufia_ahnenhoehlen_bot_v1_7_9.lua` (neue Versorgung und Schleifenschutz offline geprüft; Emulator-Test offen)  
**Im Emulator belegte Basis:** v1.7.7, als vollständiges Bundle gesichert.  
**Ziel jetzt:** Boss-Etage 99 erreichen; dafür frühes gründliches Looten, Versorgung/Wiederbelebung, gezielte Core-Erkennung und bessere Kämpfe aufbauen. Geschwindigkeit später optimieren.  
**Langfristig:** Hierarchischer RL-Agent für strategische Entscheidungen bis Etage 99, auf verifizierten Controllern und reproduzierbaren Runs.

> **Übergabehinweis:** Die Abschnitte 1–12 unten bewahren den Forschungsstand vom 07.11.2026 als historische Quelle. Bei Aussagen wie „aktuell“, „noch nicht programmiert“ oder „nächster Schritt“ dort gilt **der damalige Stand**. Der heutige technische Abgleich und die weitere Planung stehen in [RL_ARCHITEKTUR.md](RL_ARCHITEKTUR.md) und den verlinkten neueren Befunden. Frühere funktionierende Versionen als Referenz erhalten; Messung, US-Decomp-Hypothese und Strategieentwurf trennen.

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
