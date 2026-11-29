# Kampfcontroller: Heilung auf alle, Zorn-Attacken, Sog

Stand: **15.11.2026**. Vorher-Bundle: `local_audit/reference_before_battle_controller_20261115/`.
**260 Offline-Tests bestehen. Im Emulator noch nicht gelaufen.**
Neues Modul `lufia_battle_control.lua`, Schalter `AUTO_BATTLE_CONTROL = true` (Startdatei).

## Einbindung

- Die bisherige Kampfschleife fragt vor jedem blinden A den Controller.
- Steht ein Befehlsrad in Grundstellung (`0x24 = B6`, `0x26 = 3`, `0x00D5` = Datensatz einer
  Partyfigur), entscheidet er für **diese** Figur.
- Sonst oder ohne Anlass drückt die Schleife wie bisher A (normaler Angriff).
- Die Eingabereihenfolge spielt keine Rolle: Die Figur wird jedes Mal aus `0x00D5` gelesen.

## Entscheidungen [Strategie]

1. **Heilzauber auf alle:**
   - Anlass: mindestens zwei Lebende unter 50 % KP oder einer unter 30 %; höchstens einmal je Runde.
   - Zauber: Champion (16 MP, nur ab 300 KP Gesamtfehlbetrag), sonst Stärker (8 MP), sonst
     Strong (3 MP).
2. **Zorn-Attacke**, sobald die Anzeige (`+0xBC`) die Kosten der Attacke eines getragenen Teils
   deckt.
   - Nur Angriffs- und KP-Bruchteil-Klassen.
   - Die Wahl folgt den Klassenwerten der Itembewertung (Flächenangriff 45, Gegner-KP halbieren 90 …).
   - Kosten und Klasse kommen aus der deutschen ROM (Itemrecord-Feld IP, Tabelle `M.IP`).
3. **Sog** (Absorb): Figur mit Gruppenheilzauber, MP unter 30 % des Maximums, mindestens 2 MP;
   Ziel ist der vorgewählte Gegner.

Nicht enthalten: Wiederbelebung/Valor im Kampf, Items im Kampf, Angriffszauber, Flucht.

## Eingabe und Prüfung [DE-Messwerte, siehe KAMPFMENUE_LERNREKORDER_2026-11-15.md]

- **Zauber:**
  - Oben halten + A.
  - Warten auf `0x26 = 0` bei derselben Figur.
  - Cursor `0x12` auf den Platz des Zaubers im Zauber-Array der Figur bringen; jeder Schritt muss
    den Index ändern.
  - A, dann warten auf Modus `0x01`, Seite Party.
  - R, bis `0x1BB3/7/B/F` alle `0xFF` sind (höchstens 2 Versuche).
  - A.
- **Zorn:**
  - Unten halten + A.
  - Warten auf `0x26 = 6`.
  - Zeile `0x14` auf den Ausrüstungsslot bringen.
  - A; erscheint eine Gegnerwahl, A auf das vorgewählte Ziel.
- **Sog:** wie Zauber, dann Gegnerwahl (`0x82`/`0x81`, Seite `0x80`), A.
- **Angenommen** ist die Eingabe, sobald die Figur wechselt oder kein Eingabemodus mehr aktiv ist.
  Das gilt auch für die letzte Figur der Runde (Abbild 125: Modus `0x57`).
- **Abbruch vor dem letzten A:** B, bis das Befehlsrad derselben Figur in Grundstellung steht,
  dann normaler Angriff. Ereignis `battle_abort`.
- **Fehler nach dem letzten A:** Controller für den Rest des Laufs aus (`battle_control_off`);
  die alte A-Schleife läuft weiter.
- Ereignisse: `battle_plan`, `battle_input`, `battle_action`, `battle_abort`, `battle_control_off`.

## Prüfung an echten Daten [DE, offline]

- Lernaufnahme mit 158 Abbildern:
  - Das Befehlsrad wurde in 22 Abbildern erkannt, bei allen vier Figuren und auch in Kämpfen mit
    umgekehrter Reihenfolge.
  - Anderswo nicht.
- Zorn-Wahl mit deutschen ROM-Daten:
  - Dekar: stärkste Flächen-Attacke (Kosten 224).
  - Maxim: Stein-Slot (Chaoskralle).
  - Guy: Flächen-Attacke (64).
  - Das deckt sich mit den Entscheidungen des Nutzers.

## Offen

- Emulatorabnahme.
- Wiederbelebung (Valor/Rally) und Items im Kampf, insbesondere Zauberkrug/Zaubertrank, wenn
  Heiler keine MP haben.
- Angriffszauber gegen Gruppen; Entscheidung „Zorn sparen“ vs. „sofort“.
