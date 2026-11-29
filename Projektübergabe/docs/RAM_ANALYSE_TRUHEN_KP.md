# Lufia-II-RAM-Labor: Truhen, Inventar und Heilung – 07.11.2026

## Datengrundlage
Fünf vollständige WRAM-Snapshots à 131072 Bytes aus `lufia_chest_lab_20261107_171534`. Messungen 01/02: vor/nach blauer Truhe. Messungen 02/03: vor/nach brauner Truhe. Messungen 04/05: Maxim 33/62 → 62/62 durch Kraftwasser im geöffneten Inventar.

## Truhentabelle

- Anzahl `7F:E734` (u8): **5**
- Öffnungsstatus `7F:E733` (u8, Bitmaske): **00 → 01 → 05**
- X `7F:E736+i`; Y `7F:E73E+i`; Belohnung `7F:E746+2*i` (little-endian u16)
- Blau-Markierung im Belohnungswort: `0x4000` (Index 0 nachgewiesen; im Decomp `CAVE_CHEST_ITEM_FLAG` dokumentiert).

| Index | X,Y | Belohnungswort | Gegenstand | Blau? | Nach Snapshot 03 geöffnet? |
|---|---|---|---|---|---|
| 0 | 18,27 | 0x4108 | Blitzschild / Bolt shield | Ja | Ja |
| 1 | 37,22 | 0x801D | Rally (Zauber, EN) | Nein | Nein |
| 2 | 9,43 | 0x0143 | Ohrschmuck / Ear jewel | Nein | Ja |
| 3 | 21,51 | 0x800E | Drowsy (Zauber, EN) | Nein | Nein |
| 4 | 10,61 | 0x0041 | Kukri (EN) | Nein | Nein |

**Nachweis:** Index 0 geöffnet zwischen 01 und 02, Index 2 zwischen 02 und 03. Die Kacheln bei den fünf Truhenpositionen behielten zwischen Snapshots 01, 02 und 03 `0x03`; für den Öffnungszustand die Bitmaske nutzen, nicht `0x03` allein. Snapshot 04/05: Menü ist geöffnet, Feldkartenpuffer nicht als normale Karte interpretieren.

## Inventar

Jeder der 96 Slots ab `7E:0A8D` ist ein u16-LE-Wort: `item_id = word & 0x01FF`, `anzahl = word >> 9`. Das wurde an allen drei konkreten Items und dem Verbrauch bestätigt.

| Snapshot | Slot 0 Kraftwasser | Slot 1 Blitzschild | Slot 2 Ohrschmuck |
|---|---|---|---|
| 1 | `0x1402` (10×, ID `0x002`) | `0x0000` | `0x0000` |
| 2 | `0x1402` (10×, ID `0x002`) | `0x0308` | `0x0000` |
| 3 | `0x1402` (10×, ID `0x002`) | `0x0308` | `0x0343` |
| 4 | `0x1402` (10×, ID `0x002`) | `0x0308` | `0x0343` |
| 5 | `0x1202` (9×, ID `0x002`) | `0x0308` | `0x0343` |

## KP der vier aktiven Charaktere

Charakterdatensatzabstand `0xBE` Bytes; maximale KP jeweils `aktuelle KP + 0x14`. Zuordnung validiert durch die zuvor beobachteten Live-Werte.

| Charakter | KP-Adresse | Max-KP-Adresse | Snapshot 04 | Snapshot 05 |
|---|---|---|---|---|
| Maxim | `7E:0BBE` | `7E:0BD2` | 33/62 | 62/62 |
| Selan | `7E:0C7C` | `7E:0C90` | 28/45 | 28/45 |
| Artea | `7E:0DF8` | `7E:0E0C` | 32/81 | 32/81 |
| Dekar | `7E:0F74` | `7E:0F88` | 38/102 | 38/102 |

## Kontrollierte Unterschiede

- 01→02: 2215 geänderte Bytes in 7E, 587 in 7F; Inventar Slot 1 von leer nach `0x0308`; Bit 0 in `7F:E733` gesetzt.
- 02→03: 3546 in 7E, 1461 in 7F (einschließlich Bewegung); Inventar Slot 2 von leer nach `0x0343`; zusätzlich Bit 2 in `7F:E733` gesetzt.
- 04→05: 197 in 7E, 27 in 7F; `7E:0BBE` von `0x0021` zu `0x003E`; Kraftwasser `0x1402` zu `0x1202`; maximale KP unverändert `0x003E`.

## Verbleibende Fragen

- Truhen-Interaktionssequenz (Richtung/A-Timing) und sichere Auswahl eines Umwegs.
- Zuverlässige Erkennung, ob der Bot nach einem Kampf wieder in der Oberwelt ist.
- Die anderen Party-Slots bei veränderten Teamzusammenstellungen und der Fall, dass ein Charakter besiegt ist.
- Was bei mehr als acht Truhen, Sonderräumen oder auf anderen Etagen passiert. Diese Struktur ist für die aktuelle Etage und durch das Decomp-Projekt für die normale Höhle gestützt.

## Quellen (ergänzend zu den Nutzer-Snapshots)

- `Lufia2Decomp/src/cave/wram.h`: https://github.com/Cellenseres/Lufia2Decomp/blob/main/src/cave/wram.h
- `Archipelago/worlds/lufia2ac/Items.py`: https://git.hollymcfarland.com/monorail/Archipelago/src/commit/445c9b22d6cfb9b8ff4e76b91995d08abf154ff5/worlds/lufia2ac/Items.py
- Lufia II GameFAQs RAM-Diskussion: https://gamefaqs.gamespot.com/boards/588451-lufia-ii-rise-of-the-sinistrals/45244637
