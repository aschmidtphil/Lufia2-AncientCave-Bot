# Automatische Itembewertung aus ROM-Werten und Zorn-Attacken

Stand: **13.11.2026**. Geändert: `lufia_item_data.lua`, `lufia_loot.lua`, `lufia_loot_values.lua`, Startdatei.
Tests: `tests/test_accessories.py` (Bewertung an der lokalen deutschen ROM).
Vorher-Bundle: `local_audit/reference_before_item_valuation_20261113/`.
**237 Offline-Tests bestehen. Im deutschen Emulator noch nicht gelaufen.**
Prüfliste für den Nutzer: `local_audit/Itembewertung_Pruefliste_2026-11-13.xlsx` (lokal, aus der ROM abgeleitet).

## Datenquellen

| Daten | Quelle | Evidenz |
|---|---|---|
| Deutsche Itemnamen | ROM, Tabelle Datei `0xF5ED5`, 12 Zeichen je ID | [ROM-DE]; Umlaute `<`=ä, `(`=ö, `;`=ü, `|`=ß |
| ATP/DFP/STR/AGL/INT/GUT/MGR, Träger, Fluch, IP-ID | Itemrecords `$96:CF69` | [ROM-DE]; 60 Optimal-Kombinationen [DE] passen |
| IP-Namen deutsch und Kosten | IP-Tabelle Datei `0x20F11` (`$84:8F11`) | [ROM-DE]; Kosten identisch zu US |
| IP-Wirkung, Klassen | Almar's Guides (IP Techniques) | [Web], Einschätzung [Strategie] |

## Bewertung

- **Potenzial eines Teils:** Statwert plus IP-Wert.
  - Statwert: ATP, STR und DFP zählen 1, AGL, INT und MGR 0,5, GUT 0,25; INT zählt bei Heilern 1.
  - IP-Wert: Klassenwert mal Kostenfaktor `1,3 − 0,6·Kosten/255`.
- **IP-Klassen** (Grundwerte, einstellbar):
  - halbiert Gegner-KP 90 · Party voll heilen 80 · Wiederbelebung 60
  - Party heilen 55 · Gegner −1/4 55 · starker Flächenangriff 55 · Flächenangriff 45
  - MP auffüllen 40 · Gegner −1/6 40 · starker Einzelangriff 35
  - Einzelheilung 30 · Sofort-Tod 30 · Gegner −1/8 30 · Einzelangriff 20
  - Stärkung 10 · Schwächung 8 · Status heilen 5
- **Truhenwert** eines Ausrüstungsteils:
  - Verbesserung des Potenzials für den besten Träger **in der aktuellen Party**, verglichen
    mit dem Besten, was er trägt oder schon im Inventar hat.
  - Wert = `5 + 115·(1 − e^(−Verbesserung/80))`, also höchstens 120.
  - Kein Träger in der Party, keine Verbesserung, weiteres Exemplar oder verflucht → **2**
    (später Kapselfutter).
- **Feste Ausnahmen** (`overrides`): Dekarschwert, erstes Exemplar mit Dekar in der Party
  → 100, sonst 2.
- **Ringe/Steine:** Die Ringwahl nutzt dieselben Gewichte und berücksichtigt jetzt auch die IP.
- **Wann die Bewertung greift:** Ab dem Höhlenstart, sobald der ROM-Fingerabdruck stimmt
  (Dekarschwert, Goldauge, Hexenring, Kraftwasser). Sonst gelten die alten Pauschalwerte
  (Waffe 30 usw.).
- **Steine-Lücke behoben:** Steine bekommen jetzt einen echten Wert statt 8.

## Beispiele (Höhlenstart, Party Maxim/Dekar/Selan/Artea ohne Ausrüstung)

| Item | ATP | Zorn-Attacke | alt | neu |
|---|---:|---|---:|---:|
| Bratpfanne | 4 | – | 2 | 11 |
| Kurzschwert | 42 | Eisbombe | 30 | 68 |
| Kampfdegen | 114 | Donnerschlag | 30 | 99 |
| Dekarschwert | 188 | Todeskuss | 30 | 100 (fest) |
| Leinenmantel | DFP 6 | – | 35 | 13 |
| Muskelring | 20 | Panzer | 25 | 43 |
| Goldauge | 20 (+DFP/STR/MGR 20) | Sternenstaub | 8 | 86 |

## Grenzen

- Die Bewertung entscheidet nur, welche Truhe sich lohnt. Was angelegt wird, wählt weiterhin
  „Optimal“ (Waffen nach ATP+STR, ohne IP); Ringe/Steine wählt der Bot nach Stats + IP.
- IP-Wirkungen sind deutsch nicht gemessen, und der Bot setzt IP im Kampf noch nicht ein.
- Elemente, Resistenzen und Sondereffekte einzelner Teile kennt die Bewertung noch nicht.
