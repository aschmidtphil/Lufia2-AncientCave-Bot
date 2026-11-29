"""Episode data collector for lufia_rl_episoden.lua (stage 1: the rule bot plays).

Start THIS first, then EmuHawk with ``--socket_ip=127.0.0.1 --socket_port=<port>``,
then load ``Lua Skripte/lufia_rl_episoden.lua`` in the Lua console.

    python -m training.episode_server --episodes 3

Writes (local, private) to ``Lufia_RAM_Lab/rl/<session>/``:
- ``episode_0001.jsonl``: every message from Lua plus the computed reward terms
- ``episoden.csv``: one line per episode (floor, reason, reward, terms, layout)
"""
from __future__ import annotations

import argparse
import csv
import json
import selectors
import socket
import time
from collections import Counter
from pathlib import Path

from training.bizhawk_bridge import Connection, ProtocolError, listen, parse_lua_message
from training.event_rewards import EpisodeRewardTracker, RewardWeights

ROOT = Path(__file__).resolve().parents[1]
SUMMARY_FIELDS = ["episode", "started", "layout", "floor", "observed", "reason", "wiped",
                  "battles", "chests", "seconds", "reward", "terms", "counts", "events"]


class EpisodeCollector:
    """Protocol logic without sockets (unit-testable)."""

    def __init__(self, out_dir: Path, episodes: int = 0, weights: RewardWeights | None = None, log=print):
        self.out_dir = Path(out_dir)
        self.out_dir.mkdir(parents=True, exist_ok=True)
        self.limit = episodes
        self.tracker = EpisodeRewardTracker(weights)
        self.log = log
        self.done = 0
        self.layouts: Counter[str] = Counter()
        self.summaries: list[dict] = []
        self._file = None
        self._events = 0
        self._started = ""
        self.finished = False

    def handle(self, msg: dict) -> str | None:
        """Process one Lua message; return a reply text if Lua waits for one."""
        t = msg["type"]
        if t == "hello":
            self.log(f"EmuHawk verbunden (Slot {msg.get('slot')}, Bot {msg.get('bot')}).")
            return "OK"
        if t == "episode_start":
            self._close_file()
            self.tracker.start(msg)
            self.layouts[msg.get("layout", "?")] += 1
            self._events = 0
            self._started = time.strftime("%Y-%m-%d %H:%M:%S")
            ep = msg.get("episode", self.done + 1)
            self._file = open(self.out_dir / f"episode_{self.done + 1:04d}.jsonl", "w", encoding="utf-8")
            self._write(msg, None)
            self.log(f"Episode {ep} gestartet, Layout {msg.get('layout')} "
                     f"({len(self.layouts)} verschiedene / {sum(self.layouts.values())} Starts).")
            return None
        if t == "event":
            if not self.tracker.active:
                return None
            step = self.tracker.event(msg)
            self._events += 1
            self._write(msg, step)
            return None
        if t == "chain_return":
            # 26.11.: Rueckweg zum Eingang nach einer Niederlage (Laeufe in Folge).
            self.log(f"Rueckweg nach Episode {msg.get('episode')}: "
                     f"{'gelungen' if msg.get('ok') else 'nicht bestaetigt: ' + str(msg.get('reason'))}")
            return None
        if t == "endless_saved":
            # 28.11.: Endlos-Modus - Stand nach kompletten Lauf gespeichert.
            self.log(f"Endlos-Stand nach Episode {msg.get('episode')}: "
                     f"{'Generation ' + str(msg.get('generation')) if msg.get('ok') else 'NICHT gespeichert: ' + str(msg.get('reason'))}")
            return None
        if t == "entry_fault":
            self.log(f"Einstieg fehlgeschlagen: {msg.get('reason')} {msg.get('info')}")
            return None
        if t == "episode_end":
            step = self.tracker.end(msg) if self.tracker.active else None
            self._write(msg, step)
            self._close_file()
            self.done += 1
            summary = {
                "episode": self.done, "started": self._started, "layout": msg.get("layout"),
                "floor": msg.get("floor"), "observed": msg.get("observed"), "reason": msg.get("reason"),
                "wiped": bool(msg.get("wiped")), "battles": msg.get("battles"), "chests": msg.get("chests"),
                "seconds": msg.get("seconds"),
                "reward": round(self.tracker.total, 3) if step else "",
                "terms": json.dumps({k: round(v, 3) for k, v in self.tracker.totals.items()}, sort_keys=True) if step else "",
                "counts": json.dumps(self.tracker.counts, sort_keys=True) if step else "",
                "events": self._events,
            }
            self.summaries.append(summary)
            self._append_summary(summary)
            self.log(f"Episode {self.done} ENDE: Etage {summary['floor']} - {summary['reason']} | "
                     f"Belohnung {summary['reward']} {summary['terms']}")
            if self.limit > 0 and self.done >= self.limit:
                self.finished = True
                return "STOP"
            return "CONTINUE"
        self.log(f"Unbekannter Nachrichtentyp {t!r} ignoriert.")
        return None

    def _write(self, msg, step):
        if self._file is None:
            return
        row = dict(msg)
        if step is not None:
            row["reward"] = round(step.reward, 6)
            row["reward_terms"] = {k: round(v, 6) for k, v in step.terms.items()}
        self._file.write(json.dumps(row, ensure_ascii=False) + "\n")
        self._file.flush()

    def _close_file(self):
        if self._file is not None:
            self._file.close()
            self._file = None

    def _append_summary(self, summary):
        path = self.out_dir / "episoden.csv"
        new = not path.exists()
        with open(path, "a", newline="", encoding="utf-8") as f:
            w = csv.DictWriter(f, fieldnames=SUMMARY_FIELDS)
            if new:
                w.writeheader()
            w.writerow(summary)

    def close(self):
        self._close_file()


def serve(collector: EpisodeCollector, srv: socket.socket, log=print, poll=1.0) -> None:
    sel = selectors.DefaultSelector()
    srv.setblocking(False)
    sel.register(srv, selectors.EVENT_READ, None)
    try:
        while not collector.finished:
            for key, _ in sel.select(timeout=poll):
                if key.data is None:
                    sock, addr = srv.accept()
                    sock.setblocking(True)
                    sock.settimeout(10)
                    sel.register(sock, selectors.EVENT_READ, Connection(sock))
                    log(f"Verbindung von {addr[0]}:{addr[1]}")
                    continue
                conn: Connection = key.data
                try:
                    data = conn.sock.recv(65536)
                    if not data:
                        raise ConnectionError("closed by EmuHawk")
                    for text in conn.decoder.feed(data):
                        reply = collector.handle(parse_lua_message(text))
                        if reply is not None:
                            conn.reply(reply)
                except (OSError, ConnectionError, ProtocolError, ValueError) as e:
                    log(f"Verbindung beendet: {e}")
                    sel.unregister(conn.sock)
                    conn.close()
    finally:
        for key in list(sel.get_map().values()):
            if key.data is not None:
                key.data.close()
        sel.close()
        collector.close()


def main(argv=None):
    ap = argparse.ArgumentParser(description="Lufia II Episoden-Datensammler (Python-Seite der RL-Bruecke)")
    ap.add_argument("--port", type=int, default=47911)
    ap.add_argument("--episodes", type=int, default=0, help="0 = unbegrenzt (Strg+C beendet)")
    ap.add_argument("--out", type=Path, default=None)
    args = ap.parse_args(argv)
    out = args.out or ROOT / "Lufia_RAM_Lab" / "rl" / time.strftime("session_%Y%m%d_%H%M%S")
    collector = EpisodeCollector(out, args.episodes)
    srv = listen("127.0.0.1", args.port)
    print(f"Warte auf EmuHawk auf 127.0.0.1:{args.port}. Ausgabe: {out}")
    print(f"EmuHawk starten mit: --socket_ip=127.0.0.1 --socket_port={args.port}")
    try:
        serve(collector, srv)
    except KeyboardInterrupt:
        print("Abgebrochen.")
    finally:
        srv.close()
    print(f"{collector.done} Episode(n), {len(collector.layouts)} verschiedene Etage-1-Layouts.")


if __name__ == "__main__":
    main()
