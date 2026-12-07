<div align="center">

<img src="docs/images/hero_en.jpg" width="100%" alt="Adventurers over the floating realm (AI-generated artwork)">

# Lufia2-AncientCave-Bot

**An autonomous Lua bot that dives into the Ancient Cave of *Lufia II* (German SNES version), built by reverse-engineering the game's RAM live in the emulator.**

🇬🇧 English · [🇩🇪 Deutsch](README.de.md)

![License: MIT](https://img.shields.io/badge/license-MIT-3fa7ff) ![Lua](https://img.shields.io/badge/Lua-5.4-2c2d72) ![BizHawk](https://img.shields.io/badge/emulator-BizHawk-ff9f45) ![Python](https://img.shields.io/badge/Python-3.10%2B-3ccf8e) ![Best floor from 1](https://img.shields.io/badge/best%20from%20floor%201-98%20%2F%2099-f2b544)

<img src="docs/images/floor_replay_en.gif" width="820" alt="Replay of one floor: the bot's path, enemy trails, chests and the stairs, all read from WRAM">

<sub>One floor as the bot sees it: raw tile values from WRAM, its own path, enemy trails, chests, battles and the stairs. All 7 chests opened in 188 steps; a good tour over them would take 184.</sub>

</div>

---

## What is this?

The **Ancient Cave** is a randomly generated, 99-floor dungeon in *Lufia II: Rise of the Sinistrals*. Every run starts at level 1 with nothing. You find gear in chests, fight your way down and lose everything when the party falls.

This project teaches a bot to do that **on its own**:

- **It only uses the controller.** It presses buttons through BizHawk's joypad API and **never writes to game memory**.
- **It reads the game state from RAM.** Map, party, enemies, menus and battle turn order all come from live WRAM.
- **It runs on the German ROM.** Every address and menu path was measured there. Findings from the US decompilation are kept separate as hypotheses until the German game confirms them.
- **It learns from experience.** It keeps memories of enemy danger and enemy speed, and logs every run for a reinforcement-learning pipeline.

> **Best run from floor 1: floor 98.** On 7 Dec 2026 the bot went from floor 1 to **floor 98**, the last floor before the boss floor 99, in a single run: 101 battles, 113 chests, 81 minutes of real time. The previous best from floor 1 was floor 74 (floors in in-game numbering).

## Highlights

| | |
|---|---|
| 🗺️ **Navigation on the RAM map** | Pathfinding on the 96-byte-per-row tile grid (`7E:4000`): directional wall edges, door lanes, stair-trigger guard, loop protection and bounded recovery routes. |
| 📦 **Chest tour** | Plans a tour (nearest neighbour + 2-opt on real path lengths) over every chest worth opening and ends at the stairs. It never overrides a target it is already walking to. |
| ⚔️ **Battle controller** | Group heals, rage (IP) attacks, absorb-MP loops and an **all-out mode** (strongest area spell) against groups the danger memory marks as deadly. |
| 🧠 **Danger memory** | Learns the expected party-HP loss per enemy species from every battle. Deadly groups are avoided, fled from, or fought all-out. |
| 🏃 **Enemy speed** | Measures how many tiles each species moves per bot step. Fast deadly groups (Ninja: 1.8 tiles per move) would catch up anyway, so the bot fights them instead of fleeing. |
| 🐾 **Capsule monster** | Feeds surplus items using the game's own feeding rule, read from the ROM tables. 210 of 210 predictions matched the measured gain. It holds back expensive food until it is enough to evolve. |
| 🛡️ **Gear and supplies** | Uses the in-game "Optimal" equipment, rings and stones, healing and field spells, antidotes and curse removal, and verifies every menu step against RAM. |
| 👑 **IP farming and boss mode** | On floors 96–98 it hunts dragons ("Rostdrache") from behind and lets their attacks fill the IP gauges, above all Dekar's. In the boss room it switches to maximum-damage gear, feeds the capsule monster, casts Trick ("Furie") and counts the damage per character and round, because the boss flees after three rounds. |
| 🔁 **Run chains** | After a defeat it walks from the exit back to the entrance and starts the next run. Every 10 floors from floor 40 it saves the game, and every second run starts from the deepest save. |
| 📈 **RL data pipeline** | Python episode server, event rewards, per-run statistics and per-floor navigation metrics. |

## Visual lab notes

<p align="center"><img src="docs/images/record_run_en.png" width="880" alt="Record run from floor 1 to floor 98: floor over in-game time with every battle, and battles per 10 floors"></p>

**Record run, floor 1 → 98.** Every dot is one battle, coloured by how it opened. Most battles start head-on with a normal opening; the green first strikes come from back attacks. On floor 95 the bot hit two dragons from behind and blocked through their attacks until Dekar's IP gauge went from 139 to 255. On floor 98 it saved and ended the run instead of taking the stairs to the boss floor: the floor counter in RAM already reads 99 there, so the bot mistook it for the boss floor. That is fixed now; after the stairs it goes straight into the boss fight.

<p align="center"><img src="docs/images/record_atlas_en.png" width="100%" alt="All floors of the record run as tile maps with the bot's path, battles and stairs"></p>

**Every floor of the record run.** Each tile map is read straight from WRAM when the bot arrives on the floor. The cyan line is the path it actually walked, ✕ marks a battle, ★ the stairs. Some floors are one big room, others are mazes with many doors; the last frame is floor 98, where the bot saved the game.

<p align="center"><img src="docs/images/progress_en.png" width="880" alt="Deepest floor per run over time with milestones"></p>

**Deepest floor per run.** Blue dots are runs from floor 1, violet diamonds are runs from a floor-57 save. The line is the best run from floor 1. The dashed lines mark when the main features arrived.

<p align="center"><img src="docs/images/deep_survival_en.png" width="880" alt="Survival curve of runs from the floor-57 save and battle loss rate per floor band"></p>

**How far do deep runs get?** Of 50 runs from the floor-57 save, 46 % are still alive on floor 70, 22 % on floor 80 and 16 % on floor 90. A single battle is rarely lost on floors 57–69 (5 %), but there are many of them. From floor 90, almost one battle in three wipes the party.

<p align="center"><img src="docs/images/deep_series_en.png" width="880" alt="End floor of every run in five test series"></p>

**Five series, one change set each.** Each series is 10 runs from the same save. The first version of the dodge logic (S2) got stuck in pendulum moves. Later fixes removed that. With 10 runs per series, medians vary by about ±3–4 floors, so the series show trends rather than proof.

<p align="center"><img src="docs/images/contact_opening_en.png" width="880" alt="Battle opening by field contact class"></p>

**Field contact decides the opening.** Touching an enemy from behind always gives a first strike. Side contact gives one half of the time. An enemy that touches the party from behind always surprises it. This is why the bot dodges enemies and, when a fight cannot be avoided, tries to approach from behind.

<p align="center"><img src="docs/images/enemy_danger_en.png" width="880" alt="Enemy danger map"></p>

**Enemy danger map.** Each dot is an enemy species: the floor where it usually appears, the party HP it costs per individual, how many battles it was seen in (size) and how fast it moves on the field (colour). Everything was learned from the bot's own battles.

## How it works

```mermaid
flowchart LR
    subgraph BizHawk["BizHawk (SNES core)"]
        WRAM[(WRAM)]
        PAD[joypad]
    end
    subgraph Lua["Lua (read RAM, press buttons)"]
        MON[monitor_core<br/>decode map · party · enemies · menus]
        BOT[ahnenhoehlen_bot<br/>decision loop]
        NAV[navigation guard<br/>+ chest tour + hunting]
        FIGHT[battle_control<br/>+ battle_log memory]
        CARE[healing · field_spells<br/>equipment · capsule_feed]
        RUN[rl_episoden<br/>entry · walk back · saves]
    end
    subgraph Py["Python"]
        SRV[episode_server<br/>rewards · statistics]
    end
    WRAM --> MON --> BOT
    BOT --> NAV & FIGHT & CARE
    NAV & FIGHT & CARE --> PAD
    RUN --> BOT
    RUN <-->|socket JSON| SRV
```

## Research method: keep the evidence apart

Every finding in the code and in the notes carries its source:

- **[DE]**: measured in the German ROM (RAM snapshots, run logs, emulator tests).
- **[US-Decomp]**: taken from the US decompilation; it stays a hypothesis until the German game confirms it.
- **[Strategy]**: a design choice, not a fact about the game.

A selection of the addresses the bot uses:

| Address | Meaning | Evidence |
|---|---|---|
| `7E:06BA / 7E:06E2` (+slot) | x / y of Maxim and the field actors (slots 8–39) | DE |
| `7E:4000` | tile grid, 96 bytes per row | DE |
| `7F:E6A0` | cave header: floor raw `7F:E696`, stairs `7F:E6AB/AC`, chests `7F:E736/E73E` | DE |
| `7F:EA00 / 7F:EB00` | room id grid / shape code grid | DE |
| `7F:F756` | field encounter groups → species per field actor | DE (477/478 contacts) |
| `7E:0A8D` | inventory, 96 slots (`id + count·512`) | DE |
| `7E:1B8C` + pointer `7E:00D5` | battle turn queue; `0x10` = capsule monster, `01/02/04/08` = party slots | US-Decomp, DE-confirmed for the capsule |
| `7E:11A3 / 11A4 / 11A6+id / 11C2+id` | active capsule, form, craving, meter | US-Decomp, DE-confirmed |
| `7F:F8A2` | battle result (`2` = fled) | DE |

## Getting started

> ⚠️ **No ROM or save states are included.** You need your own legally obtained copy of *Lufia II* (German SNES version).

1. Install [BizHawk](https://tasvideos.org/BizHawk) and load `Lufia (Germany).sfc`.
2. Make a save state **in slot 9** right in front of the Ancient Cave entrance.
3. **Play a single run:** in BizHawk's Lua console start `Lua Skripte/lufia_ahnenhoehlen_bot_v1_7_9.lua`. It loads the other modules by itself.
4. **Collect data over many runs:** `Werkzeuge/RL_Datensammlung_starten.bat [episodes]` starts the Python episode server and BizHawk with `lufia_rl_episoden.lua`. Adjust the paths to BizHawk and the ROM at the top of the `.bat` file.
5. **Offline tests (no emulator needed):**
   ```bash
   pip install -r requirements.txt
   python -m unittest discover -s tests
   ```
   Tests that need private RAM captures or the ROM skip themselves.
6. **Redraw the figures from your own logs:** `python "Python Skripte/readme_visualisierungen.py"`.

## Repository layout

```
Lua Skripte/        Lua bot and modules (BizHawk), plus older versions kept for regression tests
training/           Python episode server, rewards, rescoring
tests/              offline tests (Python + lupa running the real Lua code)
Python Skripte/     analysis scripts and the README figures
Projektübergabe/docs/  detailed research notes (German), incl. PROJEKTSTAND.md
docs/images/        figures used in this README
```

Most code comments and research notes are in **German**, because the bot targets the German ROM.

## Status and next steps

- ✅ Floor 98 reached from floor 1 (7 Dec 2026); run chains, deep save points.
- ✅ From a floor-57 save: dodging with back attacks, flee rules against instant-death-immune groups, floor 98 reached once.
- 🔄 A "stair sprinter" mode from floor 65 or once a gear checklist is complete (Dekar blade, heal and revive spells, capsule monster form 4).
- 🔄 Boss fight: the boss mode is built (gear, capsule, Trick, damage meter); next is the first attempt from the floor-98 save, down the stairs and straight into the boss fight.
- 🔄 Fewer deaths in head-on battles; smarter hunting of enemies that run away.
- 🔭 Train a strategic RL agent on the collected episodes.

## Disclaimer

This is a fan and research project for education. The title artwork is AI-generated and not taken from the game. It is not affiliated with Taito, Neverland or Nintendo. *Lufia* is a trademark of its respective owners. Do not ask for ROMs.

## License

[MIT](LICENSE) © 2026 [aschmidtphil](https://github.com/aschmidtphil). You are free to use, change and share the code; please keep the copyright notice and credit this repository as your source.
