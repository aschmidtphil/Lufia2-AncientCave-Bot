"""Auswertung des Lernrekorders (battle_learn_*.bin/.csv), nur lokal.

Für jeden Übergang (Abbild n-1 -> n, beschriftet mit den gedrückten Tasten) werden die
geänderten WRAM-Bytes gelistet. Danach werden Kandidaten gesucht, die sich bei
gleicher Tastenfolge immer gleich verhalten, zum Beispiel:
  - ein Byte, das bei "Up+A" (Zaubermenü) jedes Mal auf denselben Wert springt,
  - ein Byte, das bei "Down" in einer Liste jedes Mal um +1 wächst.

Beispiel:
  python -I "Python Skripte/analyze_battle_learn.py" Lufia_RAM_Lab/battle_learn_20261115_120000
"""
from __future__ import annotations

import collections
import csv
import sys
from pathlib import Path

SIZE = 0x20000
# Nur der CPU-Stapel wird ausgeblendet; Kampfpuffer können überall sonst liegen.
NOISY = [(0x0100, 0x0200)]


def noisy(a: int) -> bool:
    return any(lo <= a < hi for lo, hi in NOISY)


def load(prefix: str):
    rows = list(csv.DictReader(open(prefix + '.csv', encoding='utf-8')))
    data = Path(prefix + '.bin').read_bytes()
    snaps = [data[int(r['offset']):int(r['offset']) + SIZE] for r in rows]
    return rows, snaps


def main() -> int:
    prefix = sys.argv[1].removesuffix('.csv').removesuffix('.bin')
    rows, snaps = load(prefix)
    by_label = collections.defaultdict(list)
    for i in range(1, len(snaps)):
        a, b = snaps[i - 1], snaps[i]
        diff = [k for k in range(SIZE) if a[k] != b[k] and not noisy(k)]
        label = rows[i]['buttons']
        by_label[label].append((i, diff, a, b))
        print(f"#{i:03d} {label:<20} phase={rows[i]['phase']:<16} geändert={len(diff)}")
    print('\nKandidaten je Tastenfolge (in jedem Übergang gleich):')
    for label, items in sorted(by_label.items()):
        if len(items) < 2:
            continue
        common = set(items[0][1])
        for _, diff, _, _ in items[1:]:
            common &= set(diff)
        lines = []
        for k in sorted(common):
            deltas = {(b[k] - a[k]) % 256 for _, _, a, b in items}
            values = {b[k] for _, _, a, b in items}
            if len(values) == 1:
                lines.append(f"  {k:05X}: immer -> {values.pop():02X}")
            elif len(deltas) == 1:
                lines.append(f"  {k:05X}: immer +{deltas.pop()}")
        if lines:
            print(f"{label} ({len(items)}x):")
            print('\n'.join(lines[:40]))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
