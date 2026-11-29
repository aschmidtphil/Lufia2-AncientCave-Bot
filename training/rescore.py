"""Recompute rewards for a recorded session with the current reward rules.

    python -m training.rescore Lufia_RAM_Lab/rl/session_20261119_094307
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

from training.event_rewards import EpisodeRewardTracker, RewardWeights


def rescore_file(path: Path, weights: RewardWeights | None = None) -> EpisodeRewardTracker:
    t = EpisodeRewardTracker(weights)
    with open(path, encoding="utf-8") as f:
        for line in f:
            msg = json.loads(line)
            kind = msg.get("type")
            if kind == "episode_start":
                t.start(msg)
            elif kind == "event" and t.active:
                t.event(msg)
            elif kind == "episode_end" and t.active:
                t.end(msg)
    return t


def main(argv=None):
    argv = argv if argv is not None else sys.argv[1:]
    session = Path(argv[0])
    for path in sorted(session.glob("episode_*.jsonl")):
        t = rescore_file(path)
        terms = {k: round(v, 2) for k, v in sorted(t.totals.items())}
        print(f"{path.name}: Etage {t.max_floor}, Belohnung {t.total:.2f} {terms}")


if __name__ == "__main__":
    main()
