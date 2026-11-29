<div align="center">

# Lufia2-AncientCave-Bot

**Ein autonomer Lua-Bot für die Ahnenhöhle in *Lufia II* (deutsche SNES-Fassung), entstanden durch Reverse Engineering des Spielspeichers direkt im Emulator.**

[🇬🇧 English](README.md) · 🇩🇪 Deutsch

![Lizenz: MIT](https://img.shields.io/badge/Lizenz-MIT-3fa7ff) ![Lua](https://img.shields.io/badge/Lua-5.4-2c2d72) ![BizHawk](https://img.shields.io/badge/Emulator-BizHawk-ff9f45) ![Python](https://img.shields.io/badge/Python-3.10%2B-3ccf8e) ![Beste Etage](https://img.shields.io/badge/beste%20Etage-65%20%2F%2099-f2b544)

<img src="docs/images/floor_replay.gif" width="640" alt="Wiedergabe einer Etage: Weg des Bots, Gegnerspuren, Truhen und Treppe, alles aus dem WRAM gelesen">

<sub>Eine Etage aus Sicht des Bots: rohe Kachelwerte aus dem WRAM, sein Weg (türkis), Spuren der Gegner (rot), Truhen (gold), Kämpfe (✕) und die Treppe (★).</sub>

</div>

---

## Worum geht es?

Die **Ahnenhöhle** ist ein zufällig erzeugter Dungeon mit 99 Etagen in *Lufia II*. Jeder Lauf beginnt auf Stufe 1 und ohne Ausrüstung. Gegenstände findet man in Truhen, man kämpft sich nach unten, und fällt die Gruppe, ist alles weg.

Dieses Projekt bringt einem Bot bei, das **selbstständig** zu tun:

- **Er spielt nur über den Controller.** Er drückt Tasten über die Joypad-Schnittstelle von BizHawk und **schreibt nie in den Spielspeicher**.
- **Er liest den Spielzustand aus dem RAM.** Karte, Gruppe, Gegner, Menüs und die Zugreihenfolge im Kampf kommen direkt aus dem WRAM.
- **Er läuft auf der deutschen ROM.** Jede Adresse und jeder Menüweg wurde dort gemessen. Erkenntnisse aus der US-Decompilierung gelten als Hypothese, bis das deutsche Spiel sie bestätigt.
- **Er lernt dazu.** Er führt ein Gedächtnis für die Gefahr und das Tempo der Gegner und protokolliert jeden Lauf für eine Reinforcement-Learning-Pipeline.

> **Bester Lauf bisher: Etage 65.** Aktuelle Läufe erreichen regelmäßig Etage 45–58.

## Was der Bot kann

| | |
|---|---|
| 🗺️ **Navigation auf der RAM-Karte** | Wegsuche auf dem Kachelraster (`7E:4000`, 96 Bytes je Zeile): gerichtete Wandkanten, Türspuren, Schutz vor ungewolltem Treppenbetreten, Schleifenschutz und begrenzte Erholungswege. |
| 📦 **Truhen-Rundtour** | Plant eine Tour über alle lohnenden Truhen bis zur Treppe (nächster Nachbar + 2-opt auf echten Wegstrecken). Ein Ziel, zu dem er schon unterwegs ist, überschreibt er nie. |
| ⚔️ **Kampfsteuerung** | Heilen auf alle, Zornattacken, MP-Sog und ein **Alles-raushauen-Modus** (stärkster Flächenzauber) gegen Trupps, die das Gefahrengedächtnis als tödlich einstuft. |
| 🧠 **Gefahrengedächtnis** | Lernt aus jedem Kampf den erwarteten KP-Verlust je Gegnerart. Tödlichen Trupps weicht er aus, flieht vor ihnen oder kämpft mit allem. |
| 🏃 **Gegnertempo** | Misst, wie viele Felder sich jede Art je Bot-Schritt bewegt. Schnelle tödliche Trupps (Ninja: 1,8 Felder je Bewegung) würden ihn ohnehin einholen, deshalb kämpft er gegen sie, statt zu fliehen. |
| 🐾 **Kapselmonster** | Füttert überzählige Gegenstände nach der Futterregel des Spiels, gelesen aus den ROM-Tabellen. 210 von 210 Vorhersagen trafen exakt. Teures Futter hält er zurück, bis es für die Entwicklung reicht. |
| 🛡️ **Ausrüstung und Versorgung** | „Optimal“-Ausrüstung, Ringe und Steine, Heil- und Feldzauber, Gegengift und Fluchheiler, jeder Menüschritt am RAM geprüft. |
| 🔁 **Läufe in Folge** | Nach einer Niederlage läuft er vom Ausgang zum Eingang und startet den nächsten Lauf. Ab Etage 40 speichert er alle 10 Etagen, und jeder zweite Lauf startet vom tiefsten Stand. |
| 📈 **RL-Datenpipeline** | Python-Episodenserver, Ereignis-Belohnungen, Laufbilanz und Wegmessung je Etage. |

## Laborbilder

<p align="center"><img src="docs/images/progress.png" width="880" alt="Tiefste Etage je Lauf mit Meilensteinen"></p>

**Tiefste Etage je Lauf.** Jeder Punkt ist ein autonomer Lauf, die Linie der jeweils beste Wert. Die gestrichelten Linien zeigen, wann die wichtigsten Funktionen dazukamen.

<p align="center"><img src="docs/images/enemy_danger.png" width="880" alt="Gefahrenkarte der Gegner"></p>

**Gefahrenkarte.** Jeder Punkt ist eine Gegnerart: auf welcher Etage sie meist auftaucht, wie viel Gruppen-KP sie je Exemplar kostet, wie oft sie bekämpft wurde (Größe) und wie schnell sie sich auf der Karte bewegt (Farbe). Alles stammt aus den eigenen Kämpfen des Bots.

<p align="center"><img src="docs/images/capsule_feeding.png" width="880" alt="Kapselmonster: Fortschritt und Vorhersagegenauigkeit"></p>

**Kapselmonster.** Die Futterregel aus der US-Decompilierung (Itemwert → Stufe → Balken je Klasse, Appetit wird nach einer Entwicklung zurückgesetzt) gilt in der deutschen ROM exakt: 210 von 210 Fütterungen wie vorhergesagt.

<p align="center"><img src="docs/images/navigation_steps.png" width="880" alt="Schritte je Etage nach Ziel im Vergleich zur idealen Truhentour"></p>

**Wohin gehen die Schritte?** Die Schritte je Etage nach Ziel, im Vergleich zu einer guten Tour über die tatsächlich geöffneten Truhen. Diese Messung führte zur Rundtour und zur Jagd nur noch am Weg.

## Aufbau

```mermaid
flowchart LR
    subgraph BizHawk["BizHawk (SNES-Kern)"]
        WRAM[(WRAM)]
        PAD[Joypad]
    end
    subgraph Lua["Lua (RAM lesen, Tasten drücken)"]
        MON[monitor_core<br/>Karte · Gruppe · Gegner · Menüs]
        BOT[ahnenhoehlen_bot<br/>Entscheidungsschleife]
        NAV[navigation guard<br/>+ Rundtour + Jagd]
        FIGHT[battle_control<br/>+ battle_log-Gedächtnis]
        CARE[healing · field_spells<br/>equipment · capsule_feed]
        RUN[rl_episoden<br/>Einstieg · Rückweg · Speicherstände]
    end
    subgraph Py["Python"]
        SRV[episode_server<br/>Belohnungen · Statistik]
    end
    WRAM --> MON --> BOT
    BOT --> NAV & FIGHT & CARE
    NAV & FIGHT & CARE --> PAD
    RUN --> BOT
    RUN <-->|Socket JSON| SRV
```

## Arbeitsweise: Belege getrennt halten

Jede Erkenntnis im Code und in den Notizen nennt ihre Quelle:

- **[DE]**: in der deutschen ROM gemessen (RAM-Abzüge, Laufprotokolle, Emulatortests).
- **[US-Decomp]**: aus der US-Decompilierung übernommen; das bleibt eine Hypothese, bis das deutsche Spiel es bestätigt.
- **[Strategie]**: eine Entwurfsentscheidung, keine Tatsache über das Spiel.

Eine Auswahl der Adressen, die der Bot nutzt:

| Adresse | Bedeutung | Beleg |
|---|---|---|
| `7E:06BA / 7E:06E2` (+Platz) | x / y von Maxim und den Feldfiguren (Plätze 8–39) | DE |
| `7E:4000` | Kachelraster, 96 Bytes je Zeile | DE |
| `7F:E6A0` | Höhlenkopf: Etagen-Rohwert `7F:E696`, Treppe `7F:E6AB/AC`, Truhen `7F:E736/E73E` | DE |
| `7F:EA00 / 7F:EB00` | Raumkennungen / Formcodes | DE |
| `7F:F756` | Begegnungsgruppen → Gegnerart je Feldfigur | DE (477/478 Kontakte) |
| `7E:0A8D` | Inventar, 96 Plätze (`id + Anzahl·512`) | DE |
| `7E:1B8C` + Zeiger `7E:00D5` | Zugwarteschlange im Kampf; `0x10` = Kapselmonster, `01/02/04/08` = Gruppenplätze | US-Decomp, für die Kapsel DE-bestätigt |
| `7E:11A3 / 11A4 / 11A6+id / 11C2+id` | aktive Kapsel, Klasse, Appetit, Futterleiste | US-Decomp, DE-bestätigt |
| `7F:F8A2` | Kampfergebnis (`2` = geflohen) | DE |

## Loslegen

> ⚠️ **Es sind keine ROM und keine Spielstände enthalten.** Du brauchst eine eigene, legal erworbene deutsche *Lufia II*-Kopie.

1. [BizHawk](https://tasvideos.org/BizHawk) installieren und `Lufia (Germany).sfc` laden.
2. **In Slot 9** einen Spielstand direkt vor dem Eingang der Ahnenhöhle anlegen.
3. **Einen einzelnen Lauf spielen:** In der Lua-Konsole von BizHawk `Lua Skripte/lufia_ahnenhoehlen_bot_v1_7_9.lua` starten. Die übrigen Module lädt es selbst.
4. **Viele Läufe sammeln:** `RL_Datensammlung_starten.bat [Episoden]` startet den Python-Episodenserver und BizHawk mit `lufia_rl_episoden.lua`. Die Pfade zu BizHawk und ROM stehen oben in der `.bat`.
5. **Offline-Tests (ohne Emulator):**
   ```bash
   pip install -r requirements.txt
   python -m unittest discover -s tests
   ```
   Tests, die private RAM-Abzüge oder die ROM brauchen, überspringen sich selbst.
6. **Die Bilder aus eigenen Protokollen neu zeichnen:** `python "Python Skripte/readme_visualisierungen.py"`.

## Ordner

```
Lua Skripte/        Lua-Bot und Module (BizHawk), dazu ältere Fassungen für Regressionstests
training/           Python-Episodenserver, Belohnungen, Neubewertung
tests/              Offline-Tests (Python + lupa führen den echten Lua-Code aus)
Python Skripte/     Auswertungen und die README-Bilder
Projektübergabe/docs/  ausführliche Forschungsnotizen, u. a. PROJEKTSTAND.md
docs/images/        Bilder dieser README
docs/ENTWICKLUNGSNOTIZEN.md  frühere interne Projektseite
```

## Stand und nächste Schritte

- ✅ Stabile Läufe bis Etage 40–65, Läufe in Folge, Speicherstände in der Tiefe.
- 🔄 „Treppensprinter“-Modus ab Etage 65 oder sobald die Checkliste erfüllt ist (Dekarschwert, Heil- und Belebezauber, Kapselmonster Klasse 4).
- 🔄 Bessere Jagd auf fliehende Gegner; Strategie für den Bosskampf ganz unten.
- 🔭 Einen strategischen RL-Agenten auf den gesammelten Episoden trainieren.

## Hinweis

Fan- und Forschungsprojekt zu Lernzwecken. Keine Verbindung zu Taito, Neverland oder Nintendo. *Lufia* ist eine Marke der jeweiligen Rechteinhaber. Bitte nicht nach ROMs fragen.

## Lizenz

[MIT](LICENSE) © 2026 [aschmidtphil](https://github.com/aschmidtphil). Frei nutzen, ändern und weitergeben, mit Copyright-Vermerk und Verweis auf dieses Repository als Quelle.
