<div align="center">

<img src="docs/images/hero_de.jpg" width="100%" alt="Heldenblick über das schwebende Reich (KI-generiertes Bild)">

# Lufia2-AncientCave-Bot

**Ein autonomer Lua-Bot für die Ahnenhöhle in *Lufia II* (deutsche SNES-Fassung), entstanden durch Reverse Engineering des Spielspeichers direkt im Emulator.**

[🇬🇧 English](README.md) · 🇩🇪 Deutsch

![Lizenz: MIT](https://img.shields.io/badge/Lizenz-MIT-3fa7ff) ![Lua](https://img.shields.io/badge/Lua-5.4-2c2d72) ![BizHawk](https://img.shields.io/badge/Emulator-BizHawk-ff9f45) ![Python](https://img.shields.io/badge/Python-3.10%2B-3ccf8e) ![Beste Etage ab 1](https://img.shields.io/badge/ab%20Etage%201-98%20%2F%2099-f2b544)

<img src="docs/images/floor_replay_de.gif" width="820" alt="Wiedergabe einer Etage: Weg des Bots, Gegnerspuren, Truhen und Treppe, alles aus dem WRAM gelesen">

<sub>Eine Etage aus Sicht des Bots: rohe Kachelwerte aus dem WRAM, sein Weg, die Spuren der Gegner, Truhen, Kämpfe und die Treppe. Alle 7 Truhen in 188 Schritten geöffnet; eine gute Tour über sie bräuchte 184.</sub>

</div>

---

## Worum geht es?

Die **Ahnenhöhle** ist ein zufällig erzeugter Dungeon mit 99 Etagen in *Lufia II*. Jeder Lauf beginnt auf Stufe 1 und ohne Ausrüstung. Gegenstände findet man in Truhen, man kämpft sich nach unten, und fällt die Gruppe, ist alles weg.

Dieses Projekt bringt einem Bot bei, das **selbstständig** zu tun:

- **Er spielt nur über den Controller.** Er drückt Tasten über die Joypad-Schnittstelle von BizHawk und **schreibt nie in den Spielspeicher**.
- **Er liest den Spielzustand aus dem RAM.** Karte, Gruppe, Gegner, Menüs und die Zugreihenfolge im Kampf kommen direkt aus dem WRAM.
- **Er läuft auf der deutschen ROM.** Jede Adresse und jeder Menüweg wurde dort gemessen. Erkenntnisse aus der US-Decompilierung gelten als Hypothese, bis das deutsche Spiel sie bestätigt.
- **Er lernt dazu.** Er führt ein Gedächtnis für die Gefahr und das Tempo der Gegner und protokolliert jeden Lauf für eine Reinforcement-Learning-Pipeline.

> **Bester Lauf ab Etage 1: Etage 98.** Am 07.12.2026 kam der Bot in einem einzigen Lauf von Etage 1 bis **Etage 98**, der letzten Etage vor der Bossetage 99: 101 Kämpfe, 113 Truhen, 81 Minuten Echtzeit. Der bisher beste Lauf ab Etage 1 endete auf Etage 74 (Etagen wie im Spiel angezeigt).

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
| 👑 **IP-Farmen und Boss-Modus** | Auf den Etagen 96–98 greift er Rostdrachen von hinten an und lässt ihre Angriffe die IP-Anzeigen füllen, vor allem Dekars. Im Bossraum legt er die Ausrüstung mit dem meisten Schaden an, füttert das Kapselmonster, wirkt Furie und zählt den Schaden je Figur und Runde, denn der Endgegner flieht nach drei Runden. |
| 🔁 **Läufe in Folge** | Nach einer Niederlage läuft er vom Ausgang zum Eingang und startet den nächsten Lauf. Ab Etage 40 speichert er alle 10 Etagen, und jeder zweite Lauf startet vom tiefsten Stand. |
| 📈 **RL-Datenpipeline** | Python-Episodenserver, Ereignis-Belohnungen, Laufbilanz und Wegmessung je Etage. |

## Laborbilder

<p align="center"><img src="docs/images/record_run_de.png" width="880" alt="Rekordlauf von Etage 1 bis 98: Etage über der Spielzeit mit jedem Kampf, dazu Kämpfe je 10 Etagen"></p>

**Rekordlauf, Etage 1 → 98.** Jeder Punkt ist ein Kampf, gefärbt nach dem Kampfbeginn. Die meisten Kämpfe beginnen frontal und normal; die grünen Erstschläge stammen aus Angriffen von hinten. Auf Etage 95 traf der Bot zwei Rostdrachen von hinten und blockte ihre Angriffe, bis Dekars IP-Anzeige von 139 auf 255 stand. Auf Etage 98 speicherte er und beendete den Lauf, statt die Treppe zur Bossetage zu nehmen: Der Etagenzähler im RAM steht dort schon auf 99, und der Bot hielt die Etage für die Bossetage. Das ist inzwischen behoben; jetzt kämpft er nach der Treppe direkt gegen den Endgegner.

<p align="center"><img src="docs/images/record_atlas_de.png" width="100%" alt="Alle Etagen des Rekordlaufs als Kachelkarten mit dem Weg des Bots, Kämpfen und Treppen"></p>

**Alle Etagen des Rekordlaufs.** Jede Kachelkarte liest der Bot direkt aus dem WRAM, sobald er die Etage betritt. Die türkise Linie ist der Weg, den er tatsächlich gegangen ist, ✕ ein Kampf, ★ die Treppe. Manche Etagen sind ein einziger großer Raum, andere Labyrinthe mit vielen Türen; das letzte Bild ist Etage 98, auf der er gespeichert hat.

<p align="center"><img src="docs/images/progress_de.png" width="880" alt="Tiefste Etage je Lauf mit Meilensteinen"></p>

**Tiefste Etage je Lauf.** Blaue Punkte sind Läufe ab Etage 1, violette Rauten Läufe vom Speicherstand auf Etage 57. Die Linie ist der beste Lauf ab Etage 1. Die gestrichelten Linien zeigen, wann die wichtigsten Funktionen dazukamen.

<p align="center"><img src="docs/images/deep_survival_de.png" width="880" alt="Überlebenskurve der Läufe ab Speicherstand 57 und Niederlagenquote je Etagenband"></p>

**Wie weit kommen tiefe Läufe?** Von 50 Läufen ab dem Speicherstand 57 leben auf Etage 70 noch 46 %, auf Etage 80 noch 22 % und auf Etage 90 noch 16 %. Auf den Etagen 57–69 geht ein einzelner Kampf selten verloren (5 %), aber es sind viele Kämpfe. Ab Etage 90 endet fast jeder dritte Kampf mit einer Niederlage.

<p align="center"><img src="docs/images/deep_series_de.png" width="880" alt="Endetage jedes Laufs in fünf Testserien"></p>

**Fünf Serien, je ein Änderungspaket.** Jede Serie umfasst 10 Läufe vom selben Speicherstand. Die erste Version der Ausweichlogik (S2) blieb in Pendelbewegungen hängen. Spätere Korrekturen haben das behoben. Bei 10 Läufen je Serie schwankt der Median um etwa ±3–4 Etagen, die Serien zeigen also Tendenzen, keine Beweise.

<p align="center"><img src="docs/images/contact_opening_de.png" width="880" alt="Kampfbeginn je Kontaktklasse"></p>

**Der Feldkontakt entscheidet den Kampfbeginn.** Wer einen Gegner von hinten berührt, bekommt immer den Erstschlag, bei seitlichem Kontakt in der Hälfte der Fälle. Berührt ein Gegner die Gruppe von hinten, ist sie immer überrascht. Deshalb weicht der Bot Gegnern aus und versucht, einen unvermeidbaren Kampf von hinten zu beginnen.

<p align="center"><img src="docs/images/enemy_danger_de.png" width="880" alt="Gefahrenkarte der Gegner"></p>

**Gefahrenkarte.** Jeder Punkt ist eine Gegnerart: auf welcher Etage sie meist auftaucht, wie viel Gruppen-KP sie je Exemplar kostet, wie oft sie bekämpft wurde (Größe) und wie schnell sie sich auf der Karte bewegt (Farbe). Alles stammt aus den eigenen Kämpfen des Bots.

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
4. **Viele Läufe sammeln:** `Werkzeuge/RL_Datensammlung_starten.bat [Episoden]` startet den Python-Episodenserver und BizHawk mit `lufia_rl_episoden.lua`. Die Pfade zu BizHawk und ROM stehen oben in der `.bat`.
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

- ✅ Etage 98 ab Etage 1 erreicht (07.12.2026); Läufe in Folge, Speicherstände in der Tiefe.
- ✅ Ab Speicherstand 57: Ausweichen mit Rückenangriffen, Fluchtregeln gegen soforttod-immune Trupps, Etage 98 einmal erreicht.
- 🔄 „Treppensprinter“-Modus ab Etage 65 oder sobald die Checkliste erfüllt ist (Dekarschwert, Heil- und Belebezauber, Kapselmonster Klasse 4).
- 🔄 Endkampf: Der Boss-Modus steht (Ausrüstung, Kapsel, Furie, Schadenszähler); als Nächstes folgt der erste Versuch, vom Speicherstand auf Etage 98 über die Treppe direkt in den Endkampf.
- 🔄 Weniger Tode in Frontalkämpfen; bessere Jagd auf fliehende Gegner.
- 🔭 Einen strategischen RL-Agenten auf den gesammelten Episoden trainieren.

## Hinweis

Fan- und Forschungsprojekt zu Lernzwecken. Das Titelbild ist KI-generiert und stammt nicht aus dem Spiel. Keine Verbindung zu Taito, Neverland oder Nintendo. *Lufia* ist eine Marke der jeweiligen Rechteinhaber. Bitte nicht nach ROMs fragen.

## Lizenz

[MIT](LICENSE) © 2026 [aschmidtphil](https://github.com/aschmidtphil). Frei nutzen, ändern und weitergeben, mit Copyright-Vermerk und Verweis auf dieses Repository als Quelle.
