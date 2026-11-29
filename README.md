<div align="center">

# Lufia2-AncientCave-Bot

**An autonomous Lua bot that dives into the Ancient Cave of *Lufia II* (German SNES version), built by reverse-engineering the game's RAM live in the emulator.**

🇬🇧 English · [🇩🇪 Deutsch](README.de.md)

![License: MIT](https://img.shields.io/badge/license-MIT-3fa7ff) ![Lua](https://img.shields.io/badge/Lua-5.4-2c2d72) ![BizHawk](https://img.shields.io/badge/emulator-BizHawk-ff9f45) ![Python](https://img.shields.io/badge/Python-3.10%2B-3ccf8e) ![Best floor](https://img.shields.io/badge/best%20floor-65%20%2F%2099-f2b544)

<img src="docs/images/floor_replay.gif" width="640" alt="Replay of one floor: the bot's path, enemy trails, chests and the stairs, all read from WRAM">

<sub>One floor as the bot sees it: raw tile values from WRAM, its own path (cyan), enemy trails (red), chests (gold), battles (✕) and the stairs (★).</sub>

</div>

---

## What is this?

The **Ancient Cave** is a randomly generated, 99-floor dungeon in *Lufia II: Rise of the Sinistrals*. Every run starts at level 1 with nothing. You find gear in chests, fight your way down and lose everything when the party falls.

This project teaches a bot to do that **on its own**:

- **It only uses the controller.** It presses buttons through BizHawk's joypad API and **never writes to game memory**.
- **It reads the game state from RAM.** Map, party, enemies, menus and battle turn order all come from live WRAM.
- **It runs on the German ROM.** Every address and menu path was measured there. Findings from the US decompilation are kept separate as hypotheses until the German game confirms them.
- **It learns from experience.** It keeps memories of enemy danger and enemy speed, and logs every run for a reinforcement-learning pipeline.

> **Best run so far: floor 65.** Recent runs regularly reach floors 45–58.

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
| 🔁 **Run chains** | After a defeat it walks from the exit back to the entrance and starts the next run. Every 10 floors from floor 40 it saves the game, and every second run starts from the deepest save. |
| 📈 **RL data pipeline** | Python episode server, event rewards, per-run statistics and per-floor navigation metrics. |

## Visual lab notes

<p align="center"><img src="docs/images/progress.png" width="880" alt="Deepest floor per run over time with milestones"></p>

**Deepest floor per run.** Each dot is one autonomous run, and the line is the best result so far. The dashed lines mark when the main features arrived.

<p align="center"><img src="docs/images/enemy_danger.png" width="880" alt="Enemy danger map"></p>

**Enemy danger map.** Each dot is an enemy species: the floor where it usually appears, the party HP it costs per individual, how many battles it was seen in (size) and how fast it moves on the field (colour). Everything was learned from the bot's own battles.

<p align="center"><img src="docs/images/capsule_feeding.png" width="880" alt="Capsule monster feeding progress and prediction accuracy"></p>

**Capsule monster.** The feeding rule from the US decompilation (item value → tier → bars per form, with "craving" resets after an evolution) holds exactly in the German ROM: 210 of 210 feedings matched the prediction.

<p align="center"><img src="docs/images/navigation_steps.png" width="880" alt="Steps per floor by goal vs. ideal chest tour"></p>

**Where do the steps go?** Steps per floor split by goal, compared with a good tour over the chests that were actually opened. This measurement drove the switch to tour planning and to hunting enemies only near the route.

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
4. **Collect data over many runs:** `RL_Datensammlung_starten.bat [episodes]` starts the Python episode server and BizHawk with `lufia_rl_episoden.lua`. Adjust the paths to BizHawk and the ROM at the top of the `.bat` file.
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

- ✅ Stable runs into floors 40–65, run chains, deep save points.
- 🔄 A "stair sprinter" mode from floor 65 or once a gear checklist is complete (Dekar blade, heal and revive spells, capsule monster form 4).
- 🔄 Smarter hunting of enemies that run away; a boss strategy for the bottom floor.
- 🔭 Train a strategic RL agent on the collected episodes.

## Disclaimer

This is a fan and research project for education. It is not affiliated with Taito, Neverland or Nintendo. *Lufia* is a trademark of its respective owners. Do not ask for ROMs.

## License

[MIT](LICENSE) © 2026 [aschmidtphil](https://github.com/aschmidtphil). You are free to use, change and share the code; please keep the copyright notice and credit this repository as your source.
