# Lufia II – Tür-/Wand-Topologiediagnose

Hinweis: Die Kartenzeichen sind Rohwert-Klassen, keine vollständig bewiesene Kollisionstabelle.
Legende: `.`=00/01/11/21, `|`=20, `-`=10, `+`=30, `g`=08/18, `C`=03.

## Kritischer Ausschnitt aus Snapshot 0066

```text
         2       
      78901234567
 32 | ..|..|.....
 33 | ..|..--g---
 34 | ..|..Y.....
 35 | ..-|+----|+
 36 | ...MX....||
 37 | ...||....||
 38 | ...||....||
 39 | ---.-|..+.-
 40 | .....|..|..
 41 | --|..|..-|+
```

M=(20,36), X=(21,36) und Y=(22,34): im früheren Sprinter-Log sind Schritte in Richtung X/Y gescheitert.
Das Muster zeigt, dass 0x20 kein universell passierbares Feld ist.
Es ist plausibel, dass die begehbare Verbindung richtungs- oder strukturabhängig ist.

## Beispiel-Rohwerte um die Hindernisse

| Koordinate | Raw | Kontext |
|---|---|---|
| (20,35) | `20` | Betretener Durchgang |
| (20,36) | `20` | Maxim; senkrechter Weg |
| (21,36) | `20` | Seitlich blockiertes Ziel |
| (21,34) | `00` | Position vor weiterer Blockade |
| (22,34) | `00` | Seitlich blockiertes Ziel |

## Offline-A*-Vergleich

Für jede gespeicherte Etage wird die Zielerreichbarkeit mit verschiedenen Heuristiken gerechnet.
Das ist **keine** Bestätigung einer funktionierenden Türerkennung.

| Snapshot | Start | Ziel | Heuristik | Pfadkosten | Knoten | Laufzeit (Median, ms) |
|---|---|---|---|---:|---:|---:|
| 0058 | (20, 27) | (14, 15) | `baseline` | 48 | 170 | 0.287 |
| 0058 | (20, 27) | (14, 15) | `vertical_20` | 26 | 62 | 0.094 |
| 0058 | (20, 27) | (14, 15) | `no_20` | kein Pfad | 58 | 0.084 |
| 0059 | (38, 57) | (8, 75) | `baseline` | 72 | 728 | 1.337 |
| 0059 | (38, 57) | (8, 75) | `vertical_20` | 58 | 559 | 1.044 |
| 0059 | (38, 57) | (8, 75) | `no_20` | 108 | 1716 | 3.183 |
| 0066 | (20, 45) | (14, 27) | `baseline` | 42 | 106 | 0.183 |
| 0066 | (20, 45) | (14, 27) | `vertical_20` | 28 | 81 | 0.132 |
| 0066 | (20, 45) | (14, 27) | `no_20` | kein Pfad | 28 | 0.039 |

## Schlussfolgerungen

- **Bestätigt:** 96 Bytes pro Zeile und bekannte Wand-/Belegungswerte liefern die sichtbare Geometrie.
- **Bestätigt:** Bisherige Bot-Regel `0x20` immer betretbar führt zu falschen Kanten.
- **Aus dem Log abgeleitet:** Tür-/Wand-Passierbarkeit muss mindestens von der Bewegungsrichtung und Nachbarschaft abhängen.
- **Noch offen:** genaue Kodierung der dreikacheligen Türen. `vertical_20` ist nur eine kontrollierte Hypothese.
- **Nächster Test:** Türen aus verifizierten Passagekoordinaten markieren, bevor eine neue Kollisionsregel ins aktive Lua-Steuerskript übernommen wird.

Die Offline-Berechnung der Karte benötigt kein PNG. Einmalige RAM-Abfrage: 8192 Bytes; A* nur wenige Tausend Knoten. Die Laufzeiten oben stammen aus Python, Lua in BizHawk muss separat gemessen werden.
