# Externe Quellen (Community)

Stand 29.11.2026. Beleg-Klasse für alles hier: **[Community/US]**. Das ist US-/JP-Wissen der Speedrun-Community und gilt für die deutsche ROM als Hypothese, bis es dort gemessen ist (Regel: DE = US außer Texten, bis Gegenbeleg). Nur verlinkt, nichts lokal gespiegelt.

## 1. AC Reference (ref.ancientcave.net)

- URL: https://ref.ancientcave.net/ (Autor RealCritical u. a.; laut eigener Aussage größtenteils direkt aus dem Spielcode bzw. den Formeln).
- Technisch gut lesbar: Jede Rubrik ist ein eigenes HTML-Fragment `https://ref.ancientcave.net/inc/<name>.htm` mit sauberen Tabellen.
  Rubriken: characters, encounters, enemies, items, weapons, armor, shields, headgear, rings, rocks, ip, spells, capsules, feeding, floors, combat, numbers, status.
- Englische und japanische Namen, **keine** Spiel-IDs. Zuordnung zu unseren DE-Art-IDs über 9 Werte gegen die DE-ROM-Gegnertabelle: eindeutig (siehe PROJEKTSTAND Nachtrag 61).
- Die `data-address` jedes Bewegungsmusters ist das Musterbyte im Spiel: in DE an `7E:070A+Platz` gemessen.

Für den Bot besonders wertvoll:

| Rubrik | Inhalt | Nutzen für uns |
|---|---|---|
| encounters → Patterns | Bewegungslogik je Gegner-Sprite (Sequenzen, „Proximity ≤ n → Schritt zum Spieler“, Aktivierung erst in Nähe, Teleporter, Wegrennen, Bewegung relativ zur Spielerrichtung, z. B. 90° = Skorpion) | Gegnerbewegung vorhersagen statt nur messen; Jagd auf Fliehende; Ausweichen |
| encounters → Free Turns | Erstschlag/Überraschung je relativer Blickrichtung (100/50/0 %) | Gegner gezielt von hinten/der Seite berühren |
| encounters → Enemy Count / Index | Trupp-Größe je Gruppengröße, Reihenfolge der Kontakte | Gefahrabschätzung vor dem Kampf |
| floors | Knoten 3×3, Treppe/Spawn nur in Knotenmitte, Heilfeld rechts daneben, Truhen nie an Wänden, Truhen zeilenweise oben links zuerst, Schatzräume 6,25 %, Void-Räume | Plausibilitätsprüfungen der Karte; Void-Räume erklären evtl. „kein Weg“ |
| combat | Initiative-, Flucht- und Schadensformeln (physisch, magisch, Bruchteil, Kern-Schaden, Sog-Menge, ZP-Gewinn) | Kampfsimulation, Flucht-Chance, Kern-Strategie |
| enemies | Werte, Schwächen/Resistenzen/Immunitäten, Aktionen mit Wahrscheinlichkeiten, Drops, Etagen | Element-Wahl, Todeszauber-Immunität, Gefahr vorab statt erst gelernt |
| items | Truhenverteilung nach Kategorie/Etage, Vorsehung/Iris-Schätze immer in der ersten Truhe | Truhenwert-Schätzung |
| weapons | u. a. Deadly Sword/Rod, Fatal Pick, Bruchteilwaffen (Dekarschwert) | Checkliste/Ausrüstung |
| capsules / feeding | Kapselwerte, Aktionen, Fluchtformel, Futter-Stufen | Abgleich mit unserer DE-gemessenen Futterregel (210/210) |
| numbers | Bruchteilschaden, Mehrfachziel-Chancen, Frame-Zahlen | Feintuning |

Bilder zu Sonderregeln (nur verlinkt):
- https://ref.ancientcave.net/img/patterns/mimics.png: Truhe gegen Mimic, Mimics auf Etage 7–9 (rot) und 29–31 (blau).
- https://ref.ancientcave.net/img/patterns/cyclops_vision.gif: Sichtfeld Zyklop, Kegel in Blickrichtung (beginnt 1 Feld vor ihm, 4 Reihen tief, bis 9 breit; eigene Spalte hervorgehoben).
- https://ref.ancientcave.net/img/patterns/archfiend_vision.gif: Sichtfeld Archfiend, 7×7-Quadrat um ihn (Radius 3), Zeile/Spalte hervorgehoben.

## 2. Google-Tabelle „Ancient Cave Guide“

- URL: https://docs.google.com/spreadsheets/d/1sz45yBONOMBdfs1yYovWCa438y_IlKJQfOcwv5_GAn0
- Öffentlich; einzelne Blätter als CSV lesbar über `.../export?format=csv&gid=<gid>`.
- Blätter (gid): Index 0, Intro 1407226097, 1-20 1380622001, 21-40 346118970, 41-60 915422166, 61-99 1473956195, BC 1314518532, GM 1648649185, Jelly K 1350422097, Jelly D 1690647723, Dmg Calc 377251974, Weap (A) 1262040971, Weap (B) 257773097, Spells 1333395131, Speedruns 2063763402, CMs 946642272, CM Spc 1366280881, CM Fd 1171582450, Status 1900098066, Rock/Rings 1321710052, Links 846420057.
- Charakter: älter, für Menschen geschrieben (Fließtext in Zellen, Strategie-Meinungen). Gegnerlisten je Etagenblock mit „Surprise Attack ja/nein“, Drops und Spezialaktionen. Teils eigene Tests („CM Feeding is horribly bugged“), daher bei Widerspruch die AC Reference bzw. unsere DE-Messung vorziehen.

### Formatierung = Information (29.11. ausgelesen)

Die Blätter 1-20 / 21-40 / 41-60 / 61-99 tragen zwei Merkmale nur als Formatierung. Lesbar über
`.../htmlview/sheet?headers=false&gid=<gid>` (CSS-Klassen der Zellen):

- **Lila Namensfeld = immun gegen Sofort-Tod** (Todesschwert, Todesrute, Hackebeil, Perish, Destroy):
  Red/Blue/Green/No Core, Skeleton, Ghoul, Zombie, Specter, Ochi Warrior, Jurahan, Dark Skull, Mummy, Vampire,
  Dark Spirit, Hades Skull, Demise, Nosferatu, Hade Chariot, Leech, Ghost Ship, Hades, Master of the Jellies (Boss).
- **Fette Beweglichkeit = meist schneller als die Gruppe** (Vorsicht oder meiden):
  Mega Moth, Mimic, Red Core, Wispy, Winger, Stinger, Dark Fly, Armor Bee, Specter, Lion, Ammonite, Blue Mimic,
  Blue Core, Tengu, Vampire, Assassin, Samurai, Green Core, Ninja, Brinz Lizard, Cokatoris, Waiban, Serfaco,
  Sly Fox, Crow, Green Dragon, No Core, Red/Black Dragon, Salamander, White Dragon, Leech, Archfiend, Hades,
  Wind Genie, Copper/Silver/Gold Dragon, Dark Summoner, Master of the Jellies.
  Gegenprobe DE: Ninja (178) und Meuchler (179) sind unsere zwei gemessen schnellen Feldgegner; beide fett.
- Englische Namen; Zuordnung zu DE-Arten-IDs noch offen (über Werte, nicht Namen).

### Blatt „GM“ (Go Mode)

Wann die Ausrüstung für den Endgegner (Master of the Jellies, Etage 99, immun gegen Sofort-Tod) reicht:
2 Bruchteil-Angreifer + 2 „Finisher“. Fast immer Dekar mit Dekarschwert. Beispiele (EN → DE-ROM-Name):
Old sword → Ahnenschwert, Myth blade → Mythenklinge, Gades blade → Gadesklinge, Lizard blow → Echsenex,
Sky sword → Zenitschwert, Cancer/Hidora/Gorgon rock → Krebsstein/Hydrastein/Gorgonstein, „3x“-Waffen für Maxim,
Zauber Zap und Trick (+20 % ANG für alle; DE-Namen noch nicht aus der ROM gelesen). Faustregel: ab dem dritten
oder vierten Teil keine Truhen mehr, direkt nach unten.

### Weitere Kernaussagen (Blätter Speedruns, Intro, BC, Rock/Rings, Spells; 29.11. gelesen)

- Any%: Maxim, Guy, Dekar, Artea. Größte Hürden: Ninjas (44–46), Erzunholde/Archfiends und Genies (72–87).
- Wichtigstes Item früh wie spät: **Todesrute (ab 5) / Hackebeil (ab 6) für Artea** – Artea ist am schnellsten und tötet starke Gegner, bevor sie dran sind. Todesschwert (ab 4) für Maxim deutlich schwächer (langsam) und hinderlich im Endkampf; „gut“ nur zwischen Etage 4 und 19, ab 20 die „schlechte“ Variante.
- Drop-Etagen: Dekarschwert ab 15, Ahnenschwert und Echsenex ab 50, Mythenklinge ab 60; Zauber auf jeder Etage. Ringe, Schilde, Stäbe, Helme in Truhen nur bis 9.
- Gegner: Mimics 7–9 (stumpf-rote Truhe), Wispy 13–15 und Winger 19–21 (schnell, gefährlich für niedrige Stufen), Bienen 23–26, Gigatruhe 29–31 (unbeweglich, oft in Gängen), Meuchler 37–39 (3 Felder je Schritt, Sofort-Tod), Eisengolem 46–48 (Sturm in der Zeile).
- Kerne: mit Magie töten (rot 11–13, blau 32–34, grün 41–43 – „nötig vor den Ninjas“).
- Heilzauber (Stark … Valor) schaden Untoten. Fake/Trick wirken voll auf alle Ziele → immer auf alle. Element-Ringe verdoppeln die Grundstärke ihrer Zauberschule.
- Überraschungsangriffe: freier Zug oder freie Flucht; bei gefährlichen Gegnern gezielt anstreben (Bewegungsmuster lernen).
- Blaue-Truhen-Ausrüstung mit Werten und IP (Blatt BC); Steine/Ringe mit IP-Effekten (Rock/Rings).

## 3. Video „Ancient Cave Speedrun Beginner Video-Tutorial“ (Notizen des Nutzers, 29.11.)

Strategie-Hinweise, **[Community-Strategie]**, nicht gemessen:

- Etage 1–4 keine Truhen öffnen (nur Kram), danach Truhen; Ziel: Heil-/Belebezauber und Todeswaffen (Deadly Sword, Deadly Rod, Fatal Pick: verflucht, aber laut Video ca. 80 % Sofort-Tod je Treffer). Ab ca. Etage 50 ohne Todeswaffe sehr zäh.
- Frühe Etagen so schnell wie möglich.
- Manche Gegner werden erst in Nähe aktiv; Golems: 25 % auf uns zu, 75 % stehen bleiben; Skorpione bewegen sich im 90°-Winkel zu unserer Bewegung.
- Kerne: 25 % bleiben im Kampf (75 % fliehen); beste EP-Quelle.
- Ab Etage 15 kann das Dekarschwert kommen (Bruchteilwaffe, ½ Schaden + 10 % Frontreihen-Bonus; z. B. 1000 KP → 500 + 50).
- Dekar und Guy vorne (obere Reihe im Menü), Maxim und Artea hinten.
- Waffenelemente zählen; viele Gegner feuerschwach; Wasser gegen Antares (Skorpion) um Etage 18.
- Seitlicher Kontakt: ca. 50 % Erstschlag (deckt sich mit „Free Turns“ der AC Reference).
- Stufe 11 auf Etage 12 ist gut; Stufe 3 zu schwach, ab Stufe 10 in Ordnung.
- Etage 9 ist die letzte mit Ringen, Schilden, Stäben, Helmen in Truhen (danach nur als Kampfbeute).
- Krebsstein: Bonus, gut für den Boss, kein Muss.
- Nach dem Kampf L statt A halten zum Weiterschalten.
- Etagen-Tafel 71–80: Gorgonen (Gorgonstein, 72–84), Vorsicht vor Erzunholden (72–87), Genies **immer von hinten** angreifen, Endkampf-Ausrüstung fertigstellen.
- Beobachtungen des Nutzers (29.11.): Läufer kämpfen extrem wenig (Endgegner mit Stufe 29). Hydras/Dinos (Etage 53–60) ziehen nur jede dritte Aktion; sie werden lange umrundet, um von hinten anzugreifen, dann mit Todeswaffe und Eiszauber bekämpft. Figuren mit Todeswaffe greifen andere Ziele an als die übrigen; die übrigen blocken teils. Fast nur Erstschlag-Angriffe.
- „Slashing“ und R halten zur Bewegungsmanipulation.

## Nachtrag 01.12.2026: AC Reference erneut ausgewertet [Community/US]

- **combat:** Schaden ×(1 + R + R_Ziel + D): hintere Reihe R = −0,25 (Angreifer und Ziel), Blocken D = −0,375 (also ×0,625). Schwäche ×2, Resistenz ×0,5. Flucht: eine Initiative für die ganze Gruppe aus kleinster/größter BEW (Schlafende/Gelähmte/Tote zählen nicht), Gegner normal. ZP-Gewinn `12 + GUT·256·(1−cos(π/2·Schaden/KP))/100`. Kern-Schaden `POWER/10 + 9·DFP_Basis/20`.
- **weapons:** Todesschwert (Maxim, Etage 4+), Todesrute (5+), Hackebeil (6+): Schatten, **Sofort-Tod 80 %** (AC-Fassung). Dekarschwert IP „Fatal Blow“ = ½ KP; Mythenklinge „Battle Fury“ = ¼ KP.
- **rings:** Ghost ring / Undead ring verhindern Tod; Mystery ring Schlaf; S-myst ring Schlaf+Stumm. Normale Ringe nur Etage 3–9 (Hipower ring 6–9: ANG 40, STR 40).
- **rocks:** frühe Steine Etage 5–9 (Eagle, Horse, Lion fang, Bee, Snake, Cancer rock 8–9).
- **enemies:** Tod: Meuchler (37–39, 12 % → 80 %), Ninja (44–46); Perish: Fiend (51–53, 14 %), Dark Sum'ner (87–98); Destroy: Black Dragon (60–73), Archfiend (73–87), Ice Roge (74–86); Verwirrung/Schlaf: Seirein (52–54), Moray Vine, Venus Fly, Mega Moth (7–11). Drops: Hidora Rock 7,5 % (Sea/High Hidora), Gorgon Rock 7,5 %, Cancer Rock (Cancer 26–30 5 %, Garbost 35–37 10 %).
- **status:** Schlaf/Lähmung/Verwirrung enden je Runde zu 14 %; Treffer vom Gegner löst Schlaf/Verwirrung zu 20 %, **Treffer von Verbündeten zu 100 %**.
- **floors:** Schatzraum-Etagen (6,25 %) bis 20 Gegner; Truhen zeilenweise oben links zuerst; Treppe/Start nur in Knotenmitte.
- **numbers:** Mehrziel-Zauber verteilen Schaden (2 Ziele 57 %, 3 → 50 %, 4 → 44 %, 5 → 41 %).
