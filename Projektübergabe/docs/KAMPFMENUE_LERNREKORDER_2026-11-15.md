# Kampfmenü: Nutzeranleitung, Lernrekorder, Schleifen-Fix

Stand: **15.11.2026**. **250 Offline-Tests bestehen.** Im Emulator noch nicht gelaufen.

## Kampfmenü laut Nutzer [Nutzer, deutsche Screenshots]

1. **Startmenü** (drei Symbole übereinander):
   - Mitte: Kämpfen (Schwert).
   - Oben: Pfeile; Funktion laut Screenshot vermutlich Formation/Tausch, unbestätigt.
   - Unten: Flucht (Läufer).
   - Einmal A wählt Kämpfen; damit ist die Entscheidung gefallen.
2. **Befehlsrad je Figur** (Kreuz aus fünf Symbolen):

   | Taste | Befehl |
   |---|---|
   | A | Angriff |
   | Oben halten + A | Zauber |
   | Links halten + A | Item |
   | Unten halten + A | Zorn |
   | Rechts halten + A | Verteidigen |

3. **Angriff:** Danach steht der Cursor auf einem Gegner; Links/Rechts wählt einen anderen,
   A greift diesen an.
4. **Listen** (Zauber, Item, Zorn): Cursor wählen, A. Wenn das Ziel feststeht, genügt das; zum
   Beispiel trifft Bomber immer alle.
5. **Zielwahl:**
   - Start auf dem Gegner ganz links bzw. auf der Figur oben links.
   - L oder R wählt alle Gegner (Angriff, Schwächung) bzw. alle Figuren (Heilung, Stärkung).
   - Oder einzeln: A markiert, Richtungstaste zum nächsten Ziel, wieder A; noch einmal A führt aus.
6. Beobachtete Listen [DE]:
   - Item: Kraftwasser 12, Superwumme, Feuerball, Kraftsirup, Gegengift, Wumme.
   - Zauber Maxim: Donner, MP-Spalte 24.
   - Zorn:
     - Die Liste zeigt die sechs Ausrüstungsslots mit der Zorn-Attacke des jeweiligen Teils,
       z. B. „Kurzschwert Eisbombe“ und „Krabbeltöter Bomber“.
     - Leere Slots stehen dort als „Frei“, Teile ohne Attacke nur mit ihrem Namen.

Die US-Decomp passt dazu [US]: Taste L/R mit Maske `0x30` wählt im umschaltbaren Zielmodus alle.

## Warum noch kein Kampfcontroller

Drei Kampf-Snapshots liegen vor (Etagen 4–6), aber ohne Zuordnung zum jeweiligen Bildschirm.
Die US-Direct-Page-Adressen (`$24`/`$26`/`$47`) zeigen im Kampf keine erkennbare Bedeutung;
der Kampfcode nutzt vermutlich einen anderen Direct Page. Für geprüfte Eingaben (keine geratenen
Cursor) fehlen deshalb noch:
- Welche Figur ist am Zug?
- Welcher Befehl ist gewählt, welches Untermenü offen?
- Wo steht der Listencursor?
- Wie sind Zielmodus und markierte Ziele gesetzt?

## Lernrekorder (neu)

- Modul `lufia_battle_learn.lua`, Schalter `BATTLE_LEARN = true`.
- Läuft nur, solange der Bot pausiert ist, und gibt nie selbst Tasten ein.
- Erkennt Tastenkombinationen („Up+A“, „A > L > A“). 40 Frames nach dem Loslassen speichert er
  ein volles WRAM-Abbild.
- Dateien: `Lufia_RAM_Lab/battle_learn_<Zeit>.bin` (je 128 KiB) und `.csv` (Tasten, Phase,
  Offset); höchstens 250 Abbilder je Sitzung.
- Auswertung: `Python Skripte/analyze_battle_learn.py <Präfix>`. Es listet für jede
  Tastenfolge die Bytes, die jedes Mal gleich reagieren (fester Wert oder +1).

## Schleifen-Fix (Lauf 001421, Etage 2) [DE]

- **Ursache:**
  - Die Truhenwahl zählt auch Gegner auf dem späteren Weg von der Truhe zur Treppe.
  - Gegner 11 pendelte zwischen (21,16) und (20,16). Die Party lag unter der Kampfgrenze von 70 %.
  - Deshalb wurde Truhe 1 abwechselnd gewählt und verworfen; der Bot pendelte zwischen (20,17)
    und (20,18), bis der Schleifenschutz stoppte.
- **Fix:**
  - Für das bereits gewählte Ziel zählen nur noch Gegner auf dem Hinweg (`enemies_on_to`).
  - Das gilt nur bei gesunder Party, nicht im Notfall-Heilmodus.
- Test: `test_chosen_target_ignores_enemy_on_later_way_to_stairs`.

## Läufe vom 14./15.11. [DE]

| Lauf | Ende | Kämpfe | Jagdziele |
|---|---|---:|---:|
| 154703 | Etage 21, Tod | 40 | 31 |
| 001421 | Etage 2, Schleifen-Stopp (behoben) | 3 | 2 |
| 001531 | bis Etage 18, vom Nutzer beendet | 49 | 38 |

`contact_facing` wurde 89-mal protokolliert. Ausgewertet ist es noch nicht; dafür fehlt bisher
eine Erkennung, wer im Kampf zuerst zieht.

## Auswertung der ersten Lernaufnahme (battle_learn_20261115_122548) [DE]

87 Abbilder, davon 63 im Kampf; zwei Kämpfe gegen Skorpione mit Nutzerbeschreibung.
Die Tastenfolgen der Abbilder passen zur Beschreibung.

| Adresse | Bedeutung | Beleg |
|---|---|---|
| `0x00D5/D6` | Datensatz der Figur, die gerade eingegeben wird (= Zeiger aus `0x0A80`): Maxim `0BAD`, Dekar `0F63`, Guy `0D29`, Artea `0DE7` | Kampf 1: Maxim, Dekar, Guy, Artea (zwei Runden); Kampf 2: Artea, Guy, Dekar, Maxim, genau wie beschrieben |
| `0x1BE8` (Spiegel `0x1FDB`) | Eingabeschritt 0–3 innerhalb der Runde | in beiden Kämpfen 0, 1, 2, 3 |
| `0x0024` | Menümodus: `0xB6` Befehlsrad/Liste; `0x82` Ziel ein Gegner; `0x81` Gegner umschaltbar (Zauber, L/R = alle); `0x01` Party umschaltbar (Stärker, L/R); `0x02` Party ein Ziel | Zielwahl-Abbilder 9–13, 28–40, 49–50, 80–81; passt zu US `TARGET_DP_MODE` |
| `0x0026` | im Befehlsrad: Befehlsgruppe (3 Grundstellung, 6 nach Unten+A = Zorn, 9 nach Links+A = Item); in der Zielwahl: Zielcursor | Abbilder 4–22, 75–76; Ziel 9–13 |
| `0x0027` | Zielseite: `0x80` Gegner, `0x00` Party | US `TARGET_DP_SIDE` |
| `0x0014` | Cursor in der Zorn-Liste (Slotnummer, freie Slots werden übersprungen) | 3× Oben: 5 → 3 → 2 → 0 |

Hinweise:
- Die Zielcursor-Werte springen nicht in 1er-Schritten (0 → 3 → 3 → 1 → 0 bei R, R, L, L).
  Es ist eine Gegnernummer, nicht die Bildschirmposition. Der Bot muss deshalb das Ziel über
  `0x0026` gegen die Gegnerliste prüfen, statt Schritte zu zählen.
- **Umgekehrte Eingabereihenfolge in Kampf 2:**
  - Kandidat für die Ursache ist `0x009A` (Kampf 1: 0, Kampf 2: 1, konstant über den ganzen
    Kampf); ebenso `0x002E` (2 → 1) und `0x003A` (1 → 2).
  - Kontakt vor Kampf 2: Maxim (21,26) blickt nach oben, Gegner 9 steht rechts daneben (22,26)
    und blickt nach links zu Maxim, also seitlich angelaufen.
  - Vor Kampf 1 stand Gegner 12 rechts neben Maxim und blickte von ihm weg.
  - Ob `0x009A` „Gegner im Vorteil“ bedeutet, ist mit zwei Kämpfen nicht zu klären. Ab jetzt
    wird es bei jedem Kampfbeginn mitprotokolliert.
- Noch offen:
  - Code des Zauberbefehls in `0x0026`: Oben+A war nie allein aufgenommen.
  - Cursor in Zauber- und Itemliste.
  - Markierte Ziele bei Einzelauswahl.

## Nutzerhinweise vom 15.11. (nach der ersten Auswertung) [Nutzer]

- **Cursor merken sich ihre Position** in den einzelnen Menüs. Der Controller darf also nie von
  einer Startposition ausgehen, sondern muss den Cursor vor jedem A lesen.
- **Überraschungsangriff auch von der Seite:**
  - Maxim lief nach oben in einen stehenden Gegner, der nach links blickte, also seitlich zu
    Maxim stand.
  - Der Gegner bekam den Überraschungsangriff.
  - „Von hinten“ ist also nicht die ganze Regel. Das Anlaufen von hinten (`HUNT_FROM_BEHIND`)
    bleibt Hypothese; die Werte `enc=` und `contact_facing` im Protokoll sollen das klären.
- **Sog** (Artea) saugt MP vom Gegner und ist ein guter MP-Nachschub. Er sollte im späteren
  Kampfcontroller berücksichtigt werden.
- **Zauberkrug/Zaubertrank** füllen MP auf. Das Feld nutzt sie schon (`AUTO_MP_ITEMS`):
  - Sie kommen zum Einsatz, wenn ein Heilzauber vorhanden ist, die MP aber nicht reichen.
  - Belegt [DE]: Zaubersirup 28 → 81 MP und 28 → 118 MP, Zauberkrug 21 → 29 MP (Lauf 001531).
  - Im Kampf noch nicht.

## Zweite Lernaufnahme (Abbilder 88–158, gleiche Datei) [DE]

Kämpfe:
- **A:** Artea Sog auf Kampfoger, Dekar Feuersturm.
- **B:** Artea Stärker auf alle, Maxim Chaoskralle; Runde 2 mit Positionstausch Maxim/Dekar,
  Artea Aquata.

| Adresse | Bedeutung | Beleg |
|---|---|---|
| `0x0026` im Befehlsrad | 3 Grundstellung/Angriff, **0 Zauberliste** (Oben+A), 6 Zorn (Unten+A), 9 Item (Links+A) | Abbilder 109, 114, 117, 119, 129, 145 |
| `0x0012` | Cursor-Index in der Liste: Zauberliste zweispaltig (rechts +1, links −1, unten +2, oben −2); Zorn-Liste einspaltig in 2er-Schritten | 109–111, 145–153, 138–141 |
| `0x0014` | Zeile in der Liste | dieselben Abbilder |
| `0x0A64…` | **Eingabereihenfolge im Kampf** (Datensatzzeiger, 4 Figuren, dann `10DF`/`161B`) | normal M-D-G-A; umgekehrt A-G-D-M; nach Positionstausch A-G-M-D |
| `0x130A` | 1 bei umgekehrter Reihenfolge, sonst 0 (ebenso `0x13B6` 0/1, `0x153D/E` 3,2 / 0,5) | 4 Kämpfe |
| `0x009A` | **widerlegt** als Kampfart-Merkmal (0 in Kampf B, trotz Umkehrung) | Kampf B |

Kontakt und Umkehrung (Blickrichtung `0x0692+Slot`):

| Kampf | Maxim blickt | Gegner relativ | Gegner blickt | `0x130A` |
|---|---|---|---|---:|
| 1 | oben | rechts daneben | rechts (weg) | 0 |
| A | links | darüber | rechts (seitlich) | 0 |
| 2 | oben | rechts daneben | links (zu Maxim) | 1 |
| B | oben | rechts daneben | links (zu Maxim) | 1 |

- Kampf B ist der vom Nutzer gemeldete Überraschungsangriff des Gegners.
- **Hypothese:** Der Gegner überrascht, wenn er Maxim zugewandt ist, Maxim aber nicht zu ihm
  blickt. Dann steht `0x130A=1`, und die Eingabe läuft umgekehrt.
- Nur vier Kämpfe; ab jetzt protokolliert der Bot `surprise_candidate` und `first=` bei jedem
  Kampf.
- **Für den Controller unwichtig:** Er liest die aktive Figur immer aus `0x00D5` und hängt nicht
  von der Reihenfolge ab.
