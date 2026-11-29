"""Summarize read-only monitor traces and compare manual screen markers.

No emulator, ROM, network or non-stdlib dependencies. Does not modify input files.
"""
from __future__ import annotations

import argparse
import csv
import json
from pathlib import Path


EXPECTED = {
    "EP-Screen": {"results_candidate"},
    "Level-up": {"results_candidate"},
    "Kampf": {"battle", "enemies_down_candidate", "victory_candidate"},
    "Feld": {"field_candidate"},
    "Flucht": {"escape_candidate", "field_candidate"},
}


def summarize(path: Path) -> dict:
    with path.open(encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream)
        required = {"seq", "frame", "kind", "details", "phase"}
        if not required.issubset(reader.fieldnames or ()):
            raise ValueError("Keine Live-Monitor-CSV: erforderliche Spalten fehlen.")
        rows = list(reader)
    phases = []
    marks = []
    levels = []
    for row in rows:
        seq, frame = int(row["seq"]), int(row["frame"])
        if row["kind"] == "phase_change":
            phases.append({"seq": seq, "frame": frame, "phase": row["phase"]})
        elif row["kind"] == "level_change_candidate":
            levels.append({"seq": seq, "frame": frame, "change": row["details"]})
        elif row["kind"] == "user_mark":
            expected = EXPECTED.get(row["details"])
            marks.append({
                "seq": seq, "frame": frame, "label": row["details"], "phase": row["phase"],
                "candidate_matches_mark": row["phase"] in expected if expected else None,
                "raw": {key: row.get(key) for key in [
                    "marker", "text_flags", "control", "result", "result_window",
                    "enemy_present", "enemy_alive", "enemy_records_valid", "xp_reward",
                ]},
            })
    return {
        "source_name": path.name,
        "rows": len(rows), "phase_changes": phases,
        "manual_marks": marks, "level_changes": levels,
        "ended_cleanly": bool(rows and rows[-1]["kind"] == "monitor_end"),
        "limitation": "Einzelmarkierungen pruefen Kandidaten. Keine vollstaendige Ground Truth oder Genauigkeitsquote. Levelanstieg beweist nicht den genauen sichtbaren Dialog.",
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("trace", type=Path)
    parser.add_argument("--json-out", type=Path, help="Optionaler neuer Bericht; vorhandene Dateien werden nicht ersetzt.")
    args = parser.parse_args()
    result = summarize(args.trace)
    print(f"{result['source_name']}: {result['rows']} Zeilen, sauber beendet: {result['ended_cleanly']}")
    for mark in result["manual_marks"]:
        verdict = {True: "passt", False: "ABWEICHUNG", None: "ohne automatische Vergleichsregel"}[mark["candidate_matches_mark"]]
        print(f"Frame {mark['frame']}: {mark['label']} -> {mark['phase']} ({verdict})")
    for level in result["level_changes"]:
        print(f"Level-Kandidat Frame {level['frame']}: {level['change']}")
    print(result["limitation"])
    if args.json_out:
        with args.json_out.open("x", encoding="utf-8") as stream:
            json.dump(result, stream, indent=2, ensure_ascii=False)
            stream.write("\n")


if __name__ == "__main__":
    main()
