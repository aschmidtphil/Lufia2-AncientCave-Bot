"""Print the enemy danger memory written by lufia_battle_log.lua.

    python -m training.danger_report [Lufia_RAM_Lab/gegner_gefahr.txt]

Columns: species id, name (from the battle record), battles, expected party damage per
enemy individual (fraction of party max HP), area attacks per battle, enemy actions per
battle, largest single hit (fraction of a member's max HP, pure groups only), wipes, mean floor.
"""
from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def parse(text: str) -> list[dict]:
    rows = []
    for line in text.splitlines():
        if not line or line.startswith("#"):
            continue
        f = line.split(";")
        if len(f) < 8:
            continue
        battles = int(f[1]) or 1
        rows.append({"id": int(f[0]), "name": f[8] if len(f) > 8 else "", "battles": int(f[1]),
                     "per_enemy": float(f[2]) / battles, "aoe": float(f[3]) / battles,
                     "actions": float(f[4]) / battles, "max_hit": float(f[5]), "wipes": int(f[6]),
                     "floor": float(f[7]) / battles})
    return rows


def main(argv=None):
    argv = argv if argv is not None else sys.argv[1:]
    path = Path(argv[0]) if argv else ROOT / "Lufia_RAM_Lab" / "gegner_gefahr.txt"
    if not path.exists():
        print(f"Noch kein Gefahrengedaechtnis: {path}")
        return
    rows = sorted(parse(path.read_text(encoding="utf-8")), key=lambda r: -r["per_enemy"])
    print(f"{'Art':>4} {'Name':<16} {'Kaempfe':>7} {'Schaden/Gegner':>14} {'Flaeche':>7} {'Aktionen':>8} {'MaxTreffer':>10} {'Tode':>4} {'Etage':>5}")
    for r in rows:
        print(f"{r['id']:>4} {r['name'][:16]:<16} {r['battles']:>7} {r['per_enemy']*100:>13.1f}% {r['aoe']:>7.2f} "
              f"{r['actions']:>8.2f} {r['max_hit']*100:>9.0f}% {r['wipes']:>4} {r['floor']:>5.1f}")


if __name__ == "__main__":
    main()
