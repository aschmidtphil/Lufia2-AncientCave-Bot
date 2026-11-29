"""Offline-Wiedergabe der Lua-Routenregeln gegen einen gespeicherten Etagen-Snapshot.

Liest die vom Recorder geschriebenen Binärdateien einer Etage (Feldraster,
Höhlenheader, Actors, ...), legt sie an ihre WRAM-Offsets und lädt die echte
Startdatei des Bots in lupa. Statt die Hauptschleife zu starten, werden die
internen Routenfunktionen zurückgegeben und mit Start/Treppe aus dem Snapshot
aufgerufen. Kein Emulator, keine ROM, keine Tasteneingaben.

Beispiel:
  python -I "Python Skripte/replay_floor_route.py" Lufia_RAM_Lab/run_20261111_174655 20
  python -I ... <prefix> <etage> --pos 8,27 --goal 8,63 --script lufia_ahnenhoehlen_bot_v1_7_9.lua
Ausgabe bleibt lokal (stdout); private Rohdaten werden nicht kopiert.
"""
from __future__ import annotations

import argparse
import sys
from contextlib import chdir
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LUA = ROOT / "Lua Skripte"
DEPS = next(ROOT.glob("Projekt*")) / "local_audit/python_deps"
if DEPS.is_dir():
    sys.path.insert(0, str(DEPS))
from lupa.lua54 import LuaRuntime  # noqa: E402

DUMPS = {  # Name im Recorder -> WRAM-Offset (siehe record_floor im Bot)
    "field_grid": 0x4000,
    "cave_header": 0x1E6A0,
    "room_grid": 0x1EA00,
    "shape_grid": 0x1EB00,
    "actors": 0x05F0,
    "field_encounters_candidate": 0x1F756,
    "cave_encounter_selectors_candidate": 0x1F966,
}
HOOK = "local ok,err=xpcall(run,debug.traceback)"
EXPORT = """
if __ROUTE_REPLAY then
    return {route=route,scan_doors=scan_doors,scan_bounds=scan_bounds,state=state,
        edge_allowed=edge_allowed,tile=tile,basetile=basetile,in_map_region=in_map_region,
        is_door_lane=is_door_lane,is_door_portal=is_door_portal,DIRS=DIRS,CFG=CFG,
        top_edge_10=top_edge_10,heal_tile=heal_tile,heal_tile_needed=heal_tile_needed,party_hp=party_hp,
        choose_hunt=choose_hunt,loot_edge=loot_edge,enemy_map=enemy_map,monitor_module=monitor_module,
        contact_facing=contact_facing}
end
"""


def load_snapshot(prefix: str, floor: int) -> bytearray:
    b = bytearray(131072)
    for name, addr in DUMPS.items():
        p = Path(f"{prefix}_floor_{floor:02d}_{name}.bin")
        if p.is_file():
            data = p.read_bytes()
            b[addr:addr + len(data)] = data
    b[0x6A] = 0x83  # Feldzustand wie im normalen Lauf
    return b


def load_bot(buf: bytearray, script_name: str, logs: list[str]):
    lua = LuaRuntime(unpack_returned_tuples=True)
    g = lua.globals()
    g.memory = lua.table_from({"read_u8": lambda a, d: buf[a]})
    g.joypad = lua.table_from({"set": lambda p, n: None})
    g.emu = lua.table_from({"framecount": lambda: 0, "frameadvance": lambda: None})
    g.console = lua.table_from({"log": lambda s: logs.append(str(s))})
    g.__ROUTE_REPLAY = True
    script = (LUA / script_name).read_text(encoding="utf-8")
    assert HOOK in script, "Startdatei hat keinen bekannten Einstiegspunkt"
    script = script.replace("DISPLAY_OVERLAY = true,", "DISPLAY_OVERLAY = false,")
    script = script.replace("RUN_RECORD = true,", "RUN_RECORD = false,")
    script = script.replace(HOOK, EXPORT + HOOK, 1)
    with chdir(LUA):
        return lua.eval("function(s) return assert(load(s,'main'))() end")(script)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("prefix")
    ap.add_argument("floor", type=int)
    ap.add_argument("--pos")
    ap.add_argument("--goal")
    ap.add_argument("--script", default="lufia_ahnenhoehlen_bot_v1_7_9.lua")
    a = ap.parse_args()
    buf = load_snapshot(a.prefix, a.floor)
    if a.pos:
        buf[0x6BA], buf[0x6E2] = map(int, a.pos.split(","))
    if a.goal:
        buf[0x1E6AB], buf[0x1E6AC] = map(int, a.goal.split(","))
    logs: list[str] = []
    bot = load_bot(buf, a.script, logs)
    logs.clear()
    bot.scan_doors()
    bot.scan_bounds()
    sx, sy, gx, gy = buf[0x6BA], buf[0x6E2], buf[0x1E6AB], buf[0x1E6AC]
    path, reason = bot.route(sx, sy, gx, gy)
    for line in logs:
        print(line)
    if path is None:
        print(f"ERGEBNIS: kein Pfad ({reason}) von ({sx},{sy}) nach ({gx},{gy})")
        return 1
    steps = [path[i + 1].name for i in range(len(path))]
    print(f"ERGEBNIS: Pfad mit {len(steps)} Schritten von ({sx},{sy}) nach ({gx},{gy})")
    x, y, trail = sx, sy, []
    for i in range(len(path)):
        d = path[i + 1]
        x, y = x + d.dx, y + d.dy
        trail.append(f"({x},{y})")
    print(" ".join(trail))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
