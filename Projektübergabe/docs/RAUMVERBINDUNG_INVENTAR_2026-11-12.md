# Raumverbindung, Inventarnavigation und Laufauswertung

Stand: **12.11.2026**. Startdatei unverändert `Lua Skripte/lufia_ahnenhoehlen_bot_v1_7_9.lua`.
Geändert: Startdatei (Oberrandregel) und `lufia_healing.lua` (Listennavigation).
Neu: `Python Skripte/replay_floor_route.py`, `tests/test_top_edge_route.py`.
Vorher-Bundle mit SHA-256: `local_audit/reference_before_room_inventory_20261112/`.
Validierung und Hashes: `local_audit/room_inventory_validation_20261112.json`.
**202 Offline-Tests bestehen. Keine dieser Änderungen ist im deutschen Emulator abgenommen.**

## 1. Etage 20: Ursache von `stop_no_path`

Wiedergabe der echten Lua-Routenregeln am Snapshot `run_20261111_174655`, Etage 20
(`replay_floor_route.py`): kein Pfad, 2.413 Knoten, Starttile `01`, Ziel `10` – identisch
zum Lauf.

Die Türspur `x=26, y=29..32` ist **nicht** die Trennstelle; Räume oberhalb und unterhalb
liegen beide auf der Zielseite. Die Startseite endet im einreihigen Gang `y=22, x=20..25`.
Seine Mündung in den Raum `x=26..33, y=22..28` belegt eine **Truhe `03` bei `(26,22)`**.
Der Weg führt über die obere Randreihe `y=21`, die die alte Regel an zwei Stellen nicht
als begehbar erkannte:

- `(25,21)` ist Gras `18` auf dem Oberrand (nach B wird es `10`),
- unter `(26,21)` liegt die Truhe statt Boden.

**Änderung:** `top_edge_10` behält die bisherige Regel und ergänzt genau diese zwei Fälle,
jeweils nur neben einem regulären Oberrandfeld derselben Reihe
(`TOP_EDGE_LOCAL_EXTENSIONS = true`, abschaltbar). Keine `00`-Flächen freigegeben,
keine Actorbits maskiert. Jede Bewegung wird weiterhin im Emulator geprüft.

**Ergebnis am Snapshot:** 100 Schritte über `(25,21)→(26,21)→(27,21)→(27,22)`, dann durch
die Türen `x=26` (`y=29..32`, `41..44`, `53..56`) zur Treppe `(8,63)`. Risikostufe 0, weil
Feldgegner bei `(13,64)` und `(14,63)` im Zielgang stehen.

**Evidenz:**
- *Deutsch gemessen:* In allen Aufnahmen vom 10./11.11. stehen 16 ausgeführte Schritte auf
  Oberrand-Gras `18` und hunderte waagerechte Schritte auf `10`-Oberrand. Ein Schritt
  über einer Truhe betraf nur das Treppenziel selbst.
- *Regressionsprüfung:* Von 98 Etagenstarts ändern sich 6 Routen. Zwei davon sind die
  Etage-20-Lage (inklusive Neustart 184509). Die übrigen vier planten früher senkrecht
  **durch** Gras in einer Wandreihe. In Lauf 094237/8 schnitt der echte Bot dort Gras,
  trat darauf und musste umkehren; die neue Route entspricht dem dann gelaufenen Umweg.
  Von 8.968 tatsächlich ausgeführten Schritten wird keiner neu verboten.
- *Offen:* der Gang über das Oberrandfeld oberhalb einer Truhe im Emulator.

## 2. Heilitem-Liste: direkte Navigation statt Durchmarkieren

**Deutsch gemessen:** Die Nutzliste hat das Raster 1×6, Cursor `09`, und `0x14B7 = 90`
(96 Zeilen, 4 Listen-Snapshots). Im Regain-Fall von Lauf 185603 markierte Zeile 0 den
Inventar-Offset 6 (Slot 3), Zeile 5 den Offset 16 (Slot 8); also gilt
`Slot = Oberkante + Zeile`. `0x14B3` ist dort nur die sichtbare Zeile.
*Quellengestützt (US):* Die Oberkante steht in `WRAM_MENU_LIST_TOP_ROW 0x14B5`. Deutsch
ist das noch nicht direkt gelesen; die vorhandenen Snapshots hatten Oberkante 0.

**Neuer Ablauf:** Zielslot aus dem Inventar bestimmen, dann ohne Markierung mit Up/Down
navigieren. Jeder Schritt muss den absoluten Index um genau 1 ändern. Weicht Cursor,
Raster oder Überlauf ab, erfolgt ein kontrollierter Abbruch ohne A. Danach **ein** A zum
Markieren. Der markierte Offset muss `2·Slot` sein und das Item zur ID passen; erst dann
folgt das zweite A. Bei Abweichung: `marked_slot_mismatch`, B und Abbruch, nichts
verbraucht. „Sort“ wird nicht verwendet. `heal_input` protokolliert jetzt `top` und
`overflow`, damit der nächste deutsche Lauf `0x14B5` belegt.

*Unverändert:* Der Zaubercontroller sucht im 2×6-Zauberraster weiterhin per
Markieren/Aufheben.

## 3. Neuester vollständiger Lauf `run_20261111_185603`

Zeitlich passt diese Aufnahme zum gemeldeten Etage-18-Versuch (Etage-18-Snapshot 19:20);
die Zuordnung ist nicht vom Nutzer bestätigt. Gestartet wurde auf Header-Rohwert 2
(Etage 1). Die letzte Etage ist Rohwert 24, also **Etage 23**. Der Lauf endet mit Tod
(Ausgang `(3,7)`), nicht mit einem Navigationsfehler.

- 80 empfangsbestätigte Truhen, 50 Kämpfe, 43 Optimal-Durchgänge.
- **Erster deutscher Feldzauber-Nachweis:** 15 Strong-Casts (Zauber `19`) durch Maxim
  und Artea. Jeweils genau 3 MP, Wirkung +42 bis +112 KP, kein `spell_fault`. Nach
  Etage 16 reichte das MP nicht mehr (Maxim 2, Artea 1).
- Ankunft auf Etage 23 mit 346/849 KP und ohne Heilitem. Kampf 1 gegen Gruselfliege,
  2× Powerstachel und Chaosbiene: drei Figuren fielen. Zwei Regain, Artea blieb tot.
  Kampf 2 gegen 3× Erdviper (je 150 KP) führte zum Party-Tod.
- **Nie genutzt:** 5× Miracle, 3× Ex-Magic, 1× Hi-Magic, Spell-/Life-Potion sowie ein
  gefundenes Stronger (Namen aus dem US-Katalog, Wirkungen deutsch nicht gemessen).
  MP-Items und Miracle sind der größte belegte Hebel für das Überleben.

## 4. Kampf/IP: nur Vorarbeit

US-Decomp: Die IP-Fertigkeitstabelle liegt bei `7E:DF00` (0x30 Byte je Eintrag). Die
Nutzbarkeit hängt dort von zwei Bytes `+1/+2` und dem Level gegenüber `+5` ab. Aktueller
IP-Stand, Kosten und deutsche Kampfmenü-Cursor sind **nicht bestimmt**; deshalb gibt es
keine Implementierung. Benötigt werden deutsche WRAM-Snapshots im Kampf: Befehlsmenü,
geöffnete IP-Liste (voll und leer), jeweils mit Bildschirmnotiz.

## 5. Laufzeit (Offline, nicht BizHawk)

Hostzeit in lupa mit Python-Speicherrückruf: `route()` 30–110 ms je Aufruf (sechs
Breitensuchen), `scan_doors()` rund 44 ms je Etage. Ein Schritt dauert im Lauf etwa 9
Frames. Ungebremst wäre die Routenberechnung daher der wahrscheinliche Engpass. Zuerst in
BizHawk mit `os.clock` um `route()` messen, dann zum Beispiel Kachelzugriffe je Planung
puffern. Gegnerpositionen dabei weiter frisch lesen.
