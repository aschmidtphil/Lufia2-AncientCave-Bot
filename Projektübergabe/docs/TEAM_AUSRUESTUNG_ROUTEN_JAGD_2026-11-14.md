# Team-Ausrüstung, Truhenrundgang, Frühphase, Gegnerjagd, Erstschlag, Kampfmenü

Stand: **14.11.2026**. Vorher-Bundle: `local_audit/reference_before_team_equipment_routing_20261114/`.
**247 Offline-Tests bestehen. Im deutschen Emulator noch nicht gelaufen.**

Evidenz: [DE] = deutsche Messung, [US] = US-Decomp (Cellenseres/Lufia2Decomp, Commit 6fc15bb),
[Strategie] = Annahme, [Nutzer] = Beobachtung des Nutzers.

## 1. Ausrüstung

Befunde aus den Läufen vom 14.11. [DE]:
- Auf Etage 1 öffnete der Bot das Menü für alle vier Figuren, obwohl nichts im Inventar lag.
- Ringe und Steine waren gesperrt („too_little_equipment_evidence“), bis jemand zwei Teile trug.
- Lauf 112719, Etage 7: Ringtausch bei Maxim (149 → 14B) abgebrochen mit „accessory_preview_mismatch“.
  Danach war die Ringfunktion für den Rest des Laufs aus.
  - Snapshot mark 44237 zeigt: Liste korrekt (eine Zeile, 14B, verfügbar), aber `0x0A06` = 149,
    also noch das getragene Teil.

Änderungen:
- **Kein Menügang ohne Ausrüstung im Inventar** (`lufia_equipment.lua`, Rückgabe
  `skipped/no_equipment_in_inventory`). Neue Funde lösen den Gang wie bisher aus.
- **Ringe/Steine ab Laufbeginn:** Stimmt der ROM-Fingerabdruck, gelten die Itemdaten auch
  ohne getragene Teile. Falsch getragene Teile stoppen weiterhin.
- **Tausch:** Die Vorschau darf beim Tausch noch das alte Teil zeigen. Hauptbeleg bleiben Zeile,
  Zeiger und Verfügbarkeit; nach dem A wird das angelegte Teil geprüft.
- **Verteilung aufs ganze Team** (`plan_team`) [Strategie]:
  - Alle Kombinationen aus Mitglied, Slot und Item werden nach Gewinn sortiert und gierig
    vergeben, jedes Exemplar nur einmal.
  - Ein zweiter Ring geht an das Mitglied mit dem größten Nutzen, statt bei Maxim einen kleinen
    Tausch auszulösen.
  - Grenze: Bereits getragene Teile werden nicht zwischen Mitgliedern umverteilt.
- Waffen, Rüstung, Helm und Schild legt weiterhin „Optimal“ für jedes Mitglied an
  (alle vier Figuren, bisher schon).

## 2. Heilzauber auf mehrere Ziele

US-Decomp `battle_targets.c` [US]:
- Zielmodus im Direct Page `$24`: `&3 == 2` ein Ziel, `&3 == 3` Party-Auswahl, `&3 == 1`
  umschaltbar.
- Taste mit Maske `0x30` (L oder R) schaltet im Modus 1 auf „alle“ einer Seite um. Das passt zur
  Nutzerbeobachtung.
- A markiert das Ziel unter dem Cursor; B hebt eine Markierung auf. Ist nichts markiert, bricht
  B die Zielwahl ab. Dafür gibt es pro Ziel ein Byte „ausgewählt“.
- Cursor `$26`, Seite `$27` (0 Party, `$80` Gegner). Das sind Direct-Page-Werte; die
  absolute Adresse hängt vom DP-Register ab und ist **deutsch noch nicht gemessen**.

Nutzen [Strategie]:
- Valor (30 MP) und Champion bei mehreren Verletzten auf alle.
- Rally bzw. Strong auf alle, wenn mindestens drei Figuren unter etwa 60 % sind.

Umsetzung erst mit der deutschen Tastenfolge und Snapshots des Nutzers.

## 3. Frühphase: Truhen und Kämpfe

- `lufia_loot_values.lua`, `early`:
  - Bis Dungeon-Etage 15: max_detour 250, bis 4 Gegnerfelder am Weg, geringere Umweg- und
    Gegnerkosten.
  - Truhenbonus: 100 auf Etage 1, je Etage 5 weniger (Etage 15: 30, ab Etage 21: 0).
  - Die Gesundheitsgrenzen gelten weiter.
- **Gegnerjagd** (`AUTO_HUNT`, Startdatei) [Strategie, Nutzerwunsch]:
  - Bis Etage 15, wenn die Party mindestens 70 % KP hat, jedes Mitglied mindestens 50 % und
    niemand K.O. ist.
  - Nächster Gegner bis 30 Schritte; liegt eine Truhe als Ziel an, nur bis 8 Schritte und nur,
    wenn er näher ist als die Truhe.
  - Grenzen: 25 Züge je Gegner, 120 je Etage; bei einem Schleifensignal ruht die Jagd auf
    dieser Etage.
  - Wege kommen aus der vorhandenen Truhen-Wegsuche, ohne zusätzliche Suche.
  - Offline an 30 Etagen-Dumps aus zwei Läufen geprüft: auf 26 Etagen ein Ziel, alle Wege
    enden auf dem Gegner, Rechenzeit unter 1 ms.
  - Ereignisse: `hunt_target`, `hunt_given_up`, `hunt_paused`.

## 4. Truhen am Weg

- `analyze_routes` liefert neu `path_to` (Weg zu beliebigem Feld) und `steps_between`
  (Rückwärtssuche vom Ziel, einmal je Ziel, nie über die Treppe).
- `loot.choose`:
  - Eine andere zulässige Truhe wird zuerst geöffnet, wenn der Weg pos → Truhe → Ziel höchstens
    `pickup_max_extra = 6` Schritte länger ist als der direkte Weg.
  - Wiederholt angewandt ergibt das einen Rundgang statt Hin- und Herlaufens.
  - Das Ereignis `loot_target` enthält dann `pickup_via` und `extra`.

## 5. Blickrichtung und Erstschlag

- **Blickrichtung [DE]:** Byte `0x0692 + Slot`, Werte nur 0/2/4/6 (unten, links, oben, rechts).
  - Slot 0 ist Maxim, 8–39 sind Gegner.
  - Zuordnung aus 39 Stichproben (letzte Bewegung vor 19 WRAM-Snapshots), 74 % passend.
    Abweichungen sind vermutlich Drehungen ohne Schritt.
  - In den Etagenstart-Dumps blicken 2023 von 2086 Gegnern nach unten (Wert 0).
- **Erstschlag:**
  - Mechanik [Nutzer]: Wer dem anderen in den Rücken läuft, bekommt den Erstschlag.
  - In der US-Decomp habe ich die Entscheidung nicht gefunden: `battle_encounter_state.c` und
    `battle_turn_order.c` enthalten sie nicht.
  - Deutsch ist sie nicht gemessen.
- **Zugreihenfolge [US]:**
  - Gegner bekommen Basispriorität + Bonus plus Zufallsanteil, Party-Mitglieder Basispriorität
    + Bonus ohne Zufall.
  - Den Bezug zur Beweglichkeit zeigt der gelesene Ausschnitt nicht.
- **Umgesetzt [Hypothese]:**
  - Die Jagd läuft das Feld hinter dem Gegner an, wenn der Umweg höchstens 6 Schritte beträgt
    (`HUNT_FROM_BEHIND`).
  - Bei jedem Kontakt schreibt der Bot `contact_facing` mit den Blickrichtungen vor dem Schritt
    (Maxim und Gegner im Abstand ≤ 1), Zugrichtung, Zielart und dem Flag „von hinten“.
  - Damit lässt sich nach einigen Läufen prüfen, ob „von hinten“ wirklich den Erstschlag bringt.
- **Offen:** Gegnerangriffe in den Rücken vermeiden. Das braucht den gemessenen Erstschlag-Zusammenhang.

## 6. Kampf- und Zaubermenü

- [DE] Die Feldmenü-Variablen (Cursor `0x14A9` usw.) bleiben im Kampf stehen
  (28 366 Kampf-Samples, Cursor immer 0). Das Kampfmenü nutzt eigene Variablen.
- [US] Befehlswahl `$81:CB77`: Direct Page `$47` → Tabelle `$81:B576` → gewählter Wert `$26`.
  Die Zielwahl nutzt `$24`/`$26`/`$27` (siehe Abschnitt 2). Die Befehlsreihenfolge steht in der
  Tabelle, nicht im gelesenen Quelltext.
- Weiter nötig: Kampf-Snapshots des Nutzers mit Tastennotiz. Daraus lassen sich die absoluten
  WRAM-Stellen für Befehl, Zauberliste, Ziel und „alle“ bestimmen.

## Zurückrollen

- Einzeln abschaltbar:
  - `AUTO_HUNT=false` bzw. `HUNT_FROM_BEHIND=false`
  - `early=nil` in `lufia_loot_values.lua`
  - `pickup_max_extra=nil`
- Alles zusammen: Dateien aus dem Vorher-Bundle zurückkopieren.
