# Läufe vom 13.11., Treppenhänger, Stat-Items, IP-Anzeige

Stand: **13.11.2026**. Geändert: Startdatei (`bottom_portal_on_edge`, `AUTO_STAT_ITEMS`),
`lufia_healing.lua` (Stat-Modus). Tests: `test_top_edge_route.py`, `test_healing.py`.
Vorher-Bundle: `local_audit/reference_before_portal_edge_20261113/`.
**232 Offline-Tests bestehen.**

## 1. Deutsche Laufergebnisse

| Lauf | Etagen | Ende |
|---|---:|---|
| 174642 | 30 | Tod im Kampf |
| 184831 | 4 | `stop_no_path` (Treppe 38,45) |
| 190517, 190742 | 1 | derselbe Hänger nach Neustart |
| 220200 | 21 | Tod im Kampf |
| 222233 | 8 | Lauf endet mitten in einer Bewegung, vermutlich manuell gestoppt |

**Erste deutsche Abnahme der Neuerungen vom 12.11.:**
- **Ringe/Steine:** 3× `accessory_equipped`, kein Fault. Thunder ring → Artea,
  Trick ring → Maxim, Twist jewel → Maxim. Der Menüweg aus der US-Decomp ist damit deutsch
  bestätigt. Die ROM-Validierung bestand in allen Läufen (`accessory_data valid`).
- **MP-Item:** Ex-Magic an Artea, MP 28 → 81 (= Maximum, also eine Untergrenze der Wirkung).
- **Kein Ergebnis:** Weder ein Heilfeld noch Miracle kamen vor.

## 2. Treppenhänger: Truhe unter einem Türportal

Die Karte der drei Hänger wurde am Snapshot nachgestellt.
- **Zugänge zum Treppenraum** (x=38..45, y=34..46): Es gibt nur zwei, die Gangzeile `y=34`
  von Westen und die Tür `x=38, y=29..32` von Norden.
- **Sperre:** Beide enden an (38,34), und dort steht eine **Truhe**. Ihr unteres Türportal
  (38,33) liegt in der Oberrand-Reihe `y=33`.
- **Modell:** Seitliche Schritte vom Portal auf die Oberrand-Reihe waren dort nicht erlaubt.
- **[DE]-Beleg:** In den Läufen gibt es 94 seitliche Schritte *auf* ein unteres Portal und 3
  *herunter*, alle im Spiel ausgeführt.

**Änderung, bewusst eng:** Ein unteres Portal (`10`), *unter dem eine Truhe steht*, gilt
horizontal als Oberrandfeld. Allgemein freigegeben hätte die Regel 84 von 231 Etagenrouten
verändert; eng gefasst sind es nur 4: die drei Hänger und eine weitere Etage mit derselben Lage.
Der Pfad führt über (37,33)→(38,33)→(39,33)→(39,34), 38 bzw. 63 Schritte. Schalter:
`TOP_EDGE_LOCAL_EXTENSIONS`.

## 3. Permanente Stat-Items

- IDs [ROM]: `011` Life, `012` Spell, `013` Power, `014` Speed, `015` Mind potion, `016` Brave.
- In den Läufen vom 10. bis 13.11. wurden etwa ein Dutzend gefunden und nie benutzt.
- **Verteilung** [Strategie, Nutzerwunsch: immer dieselbe Figur]:
  - Power, Speed, Brave und Life → **Dekar**
  - Spell und Mind → **Artea**
  - Ersatz, falls das Ziel fehlt oder gefallen ist: Maxim, danach die übrigen.
  - Festgelegt in `STAT_TARGETS` in `lufia_healing.lua`.
- **Ablauf:** Der bekannte deutsche Taschen-/Nutzweg; alle vorhandenen Exemplare werden
  in einem Durchgang benutzt.
- **Prüfung:** Genau ein Item weniger, andere Figuren unverändert, im 0xBE-Byte-Datensatz
  des Ziels hat sich etwas geändert. `stat_use` protokolliert die geänderten Offsets
  (`bytes=off:alt>neu`). Daraus folgen die deutschen Adressen von STR/AGL/INT/GUT, die noch
  unbekannt sind.
- **Fehler** stoppen den Lauf nicht, sofern das Feld wieder bereit ist; der Controller
  bleibt dann aus.
- *Offen:* Ob der Zielbildschirm wie bei Tränken aussieht (Cursor `0A`, 2×2). Er wird vor
  dem Bestätigen geprüft.

## 4. IP-Anzeige deutsch belegt

Das passive Protokoll aus 160 `battle_start`/`battle_end`-Einträgen zeigt:
- `Charakter+0xBC` beginnt bei 0, steigt über Kämpfe, bleibt zwischen Kämpfen erhalten und
  stoppt bei 255.
- Das ist die Zorn-/IP-Anzeige ([US]-Hypothese jetzt **[DE] gestützt**).
- In 68 Kampfstarts stand mindestens eine Figur auf 255; die IP blieben ungenutzt.

Für einen Kampfcontroller fehlen weiterhin deutsche Snapshots von Befehlsmenü, IP-Liste,
Zauberliste und Zielwahl im Kampf.
