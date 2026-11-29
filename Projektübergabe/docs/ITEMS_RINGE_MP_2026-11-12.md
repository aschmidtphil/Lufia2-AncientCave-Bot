# Items, Ringe/Steine und MP-Versorgung

Stand: **12.11.2026**. Startdatei unverändert `Lua Skripte/lufia_ahnenhoehlen_bot_v1_7_9.lua`;
sie lädt jetzt **zehn** Hilfsmodule (neu: `lufia_item_data.lua`).
Geändert: Startdatei, `lufia_healing.lua`, `lufia_equipment.lua`.
Neu: `lufia_item_data.lua`, `tests/test_accessories.py`.
Vorher-Bundle mit SHA-256: `local_audit/reference_before_accessories_mp_20261112/`.
**222 Offline-Tests bestehen. Keine dieser Änderungen ist im deutschen Emulator abgenommen.**

Evidenzklassen: **[DE]** deutsche Messung · **[ROM-DE]** lokal aus der deutschen ROM gelesen ·
**[US]** US-Decomp/US-ROM · **[Web]** Community-Liste · **[Strategie]** Annahme.

## 1. Was die Items bewirken

| Item (US-Name) | ID | Wirkung | Evidenz |
|---|---|---|---|
| Magic jar / Hi-Magic / Ex-Magic | `005`/`006`/`007` | stellen etwa 8 / 45 / 97 MP her, keine KP, beleben nicht | [Web]; DE nicht gemessen |
| Regain | `008` | belebt, +100 KP | [Web], [DE] Lauf 185603 |
| Miracle | `009` | belebt, 999 KP **und** 999 MP | [Web]; DE nicht gemessen |
| Potion / Hi-Potion / Ex-Potion | `002`–`004` | etwa 30 / 80 / 320 KP | [Web]; Kraftwasser [DE] |
| Life potion, Magic potion | `011`, `012` | max. KP bzw. MP dauerhaft +2…7 | [Web] |

Die Itemrecords [ROM-DE] enthalten nur Preis und Wirkungsskript, keine Heilmenge. Die
Menge muss deshalb im Spiel gemessen werden; der Bot protokolliert sie bei jeder Anwendung.

## 2. MP-Items und Miracle im Bot

- **MP-Items** werden nur benutzt, wenn der Feldzauberplan meldet, dass kein Zaubernder den
  nötigen Heil- oder Wiederbelebungszauber bezahlen kann. Ziel ist der Zaubernde mit dem
  niedrigsten MP-Anteil, der den Zauber kennt. Gewählt wird das kleinste Item, dessen
  Nennwert die Lücke deckt, sonst das größte vorhandene. Danach entscheidet der Bot neu,
  damit der Zauber heilt, bevor ein Trank verbraucht wird.
- Prüfung nach jeder Anwendung: genau ein Item weniger, MP des Ziels gestiegen, KP und
  Status aller Figuren und MP der anderen unverändert. Sonst `mp_fault` und kontrollierter Stopp.
- **Miracle** belebt nur, wenn kein Regain mehr vorhanden ist. Zusätzlich zu KP darf hier die
  MP des Ziels steigen.
- Reihenfolge: Feldzauber → Regain → Miracle → MP-Items → Kraftwasser/Hi/Ex-Potion.
- Menüweg: derselbe deutsch gemessene Taschen-/Nutzweg wie bei Kraftwasser und Regain.
- Schalter: `AUTO_MP_ITEMS`.
- *Offen:* Miracle auf einer lebenden Figur und alle Items im Kampf. Für Kampfaktionen
  gibt es keinen Controller.

## 3. Ringe und Steine

**Warum Optimal sie auslässt** [US]: `Lufia2MenuEquipStrongestItems` durchläuft nur die
Slots 0–3 (`EQUIPMENT_STRONGEST_LIMIT = 8` Byte). [DE] In 388 protokollierten Optimal-Prüfungen
aus 38 Aufnahmen blieben die Slots 5 und 6 immer unverändert.

**Itemdaten** [ROM-DE]: Die Records liegen wie in der US-Fassung bei `$96:CF69`; 510 von 512
sind byteidentisch. Gelesen werden Slotart, Charaktermaske (Bit = Charakter-ID), ATP/DFP/STR/
AGL/INT/GUT/MGR, IP-ID und das Fluchbit (`raw0 & 0x08`: Evil jewel/Perish, Dark mirror,
Tag ring). [DE] Alle 60 Slot/Item/Charakter-Kombinationen aus den Optimal-Ereignissen passen
zu diesen Daten. Im Bot liest `lufia_item_data.lua` die ROM nur (`CARTROM`). Vorschläge gibt es
erst, wenn jedes aktuell getragene Item zu Slot und Maske passt; sonst bleibt die Funktion aus.

**Auswahl** [Strategie]: Der Bot greift nur mit A an. Deshalb zählen ATP, STR und DFP voll,
AGL, MGR und INT halb, GUT ein Viertel. INT zählt voll bei Figuren mit Feldheilzaubern.
IPs fließen noch nicht in die Bewertung ein. Verfluchte Items werden nie angelegt, verfluchte
getragene Items nie ersetzt. Pro Charakter gibt es höchstens zwei Wechsel je Durchgang.

**Menüweg** [US], deutsch noch nicht beobachtet:
1. Befehlszeile 0 „Ausrüsten“ im gemessenen 1×5-Menü.
2. Slotwähler Cursor `08`, 1×6, Zeile = Slot; `0x14ED` muss 0 sein, also Ausrüsten und
   nicht Ablegen oder Wegwerfen.
3. Itemliste Cursor `09`: `0x14EE` = Slot, Zeilen über den Zeiger an `$FC`, Anzahl `0x14B9`,
   Verfügbarkeit `0x9CF0`.
4. Navigation mit ±1-Prüfung.
5. Vor dem letzten A muss die Vorschau `0x0A06` das Zielitem zeigen.

Jede Abweichung vor diesem A führt zu B zurück ins Befehlsmenü. Die Ringfunktion wird dann
für die Sitzung abgeschaltet (`accessory_fault`), und Optimal läuft weiter. Nach dem A werden
Zielslot, unveränderte andere Slots und Itembilanz geprüft; ein Fehler ist ein harter Stopp.
Schalter: `AUTO_ACCESSORIES`.

**Funde** [DE]: Lauf 174655 hatte einen Muscle ring, Lauf 185603 schon auf Etage 1 ein
Gold eye (+20 ATP/DFP/STR/MGR). Beide blieben bisher ungenutzt.

## 4. Zorn-Attacken (IP)

- [US] Beim Öffnen der IP-Liste baut das Spiel bei `7E:DF00` je Ausrüstungsslot einen
  0x30-Byte-Eintrag. Darin stehen die IP-ID (+1), die Kosten (+5) und ob die IP nutzbar ist (+0).
  Nutzbar heißt: `Charakter+0xBC` ≥ Kosten.
- [ROM-DE] Jeder Ring und Stein hat eine IP-ID. Beispiele: Mind ring → Stronger (Heilung),
  S-mind ring → Champion, Gold eye → Stardust blow.
- Die IP-Recordtabelle (`$84:8F10`) liegt in der deutschen ROM an anderer Stelle; Kosten und
  deutsche Namen sind daher nicht aus der ROM belegt.
- **Neu, nur passiv:** `battle_start`/`battle_end` protokollieren `ip=id:wert` aus `+0xBC`.
- Für eine echte IP-Nutzung fehlen deutsche Kampfmenü-Messungen: Befehlscursor, IP-Liste,
  Zielwahl. Der Kampf läuft weiterhin mit A. Ohne diese Messungen gibt es keine IP-Eingaben.

## 5. Nächste deutsche Abnahme

1. Lauf mit einem Ring oder Stein im Inventar beobachten: `accessory_plan` → `accessory_equipped`
   oder `accessory_fault` mit Cursor und Raster. Ein Fault vor dem letzten A ist die gewünschte
   Messung und verändert nichts.
2. Bei einem Zaubernden ohne MP und vorhandenem Hi-/Ex-Magic: `mp_use` mit `mp=a>b` belegt die
   Menge. Ein Miracle-Fall belegt KP und MP.
3. `ip=`-Werte in Kämpfen sammeln. Für IP-Eingaben anschließend WRAM-Snapshots im
   Befehlsmenü und in der offenen IP-Liste, jeweils mit Bildschirmnotiz.

Quellen [Web]: Almar's Guides, Lufia II, Listen „Items“, „IP Techniques“ und „Accessories“.
Decomp: `Cellenseres/Lufia2Decomp`, Dateien `src/menu/menu_party_actions.c`,
`src/item/item_records.c` und `src/battle/battle_ip.c`.
