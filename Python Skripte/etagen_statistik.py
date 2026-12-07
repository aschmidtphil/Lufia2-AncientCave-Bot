"""02.12.2026 [Nutzer]: Truhen und Kaempfe je Etage ueber alle bzw. die letzten Laeufe.

Liest Lufia_RAM_Lab/rl/session_*/episode_*.jsonl (+ episoden.csv) und schreibt eine eigenstaendige
HTML-Seite (Daten eingebettet, nur lokal - private Logs nicht veroeffentlichen):
    python "Python Skripte/etagen_statistik.py"  ->  Lufia_RAM_Lab/auswertung/etagen_statistik.html
Je Etage: geoeffnete Truhen, vorhandene Truhen (Etagenbeginn), Kaempfe, davon Fluchten.
"""
import collections
import csv
import glob
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RL = os.path.join(ROOT, 'Lufia_RAM_Lab', 'rl')
OUT = os.path.join(ROOT, 'Lufia_RAM_Lab', 'auswertung', 'etagen_statistik.html')
KINDS = ('"kind": "settings"', '"kind": "chest_opened"', '"kind": "battle_start"', '"kind": "floor_start"', '"kind": "battle_end"')


def episode(path):
    floors = collections.defaultdict(lambda: [0, 0, 0, None])  # truhen, kaempfe, fluchten, vorhanden
    start = None
    label = 'ohne Fenster'
    for line in open(path, encoding='utf-8'):
        if start is None and '"entry"' in line[:400]:
            e = json.loads(line)
            m = re.match(r'etage(\d+)', (e.get('entry') or {}).get('source') or '')
            start = int(m.group(1)) if m else 1
        if not any(k in line for k in KINDS):
            continue
        e = json.loads(line)
        fl, k = e.get('floor'), e.get('kind')
        if k == 'settings':
            m = re.match(r'label=([^;]*)', e.get('details') or '')
            label = (m.group(1).strip() if m else '') or 'Standard'
            continue
        if fl is None:
            continue
        d = floors[fl]
        if k == 'chest_opened':
            d[0] += 1
        elif k == 'battle_start':
            d[1] += 1
        elif k == 'battle_end' and (e.get('details') or '').startswith('fled'):
            d[2] += 1
        elif k == 'floor_start' and d[3] is None:
            d[3] = (e.get('obs') or {}).get('chest_count')
    return start or 1, floors, label


def collect():
    runs = []
    for sdir in sorted(glob.glob(os.path.join(RL, 'session_*'))):
        sess = os.path.basename(sdir)[8:]
        meta = {}
        p = os.path.join(sdir, 'episoden.csv')
        if os.path.exists(p):
            for row in csv.DictReader(open(p, encoding='utf-8')):
                meta[int(row['episode'])] = row
        for f in sorted(glob.glob(os.path.join(sdir, 'episode_*.jsonl'))):
            ep = int(re.search(r'(\d+)\.jsonl$', f).group(1))
            start, floors, label = episode(f)
            if not floors:
                continue
            m = meta.get(ep, {})
            end = int(m['floor']) if m.get('floor') else max(floors)
            # Etagen ausserhalb des Laufs (z. B. Etage 0 beim Rueckweg) weglassen.
            fl = {k: v for k, v in floors.items() if start <= k <= end}
            runs.append({'id': f'{sess[:8]}-{sess[9:13]} E{ep}', 'date': sess[:8], 'start': start, 'end': end,
                         'label': label,
                         'reason': (m.get('reason') or '').replace('(zurueck am Hoehleneingang)', '').strip(),
                         'f': {str(k): v for k, v in sorted(fl.items())}})
    return runs


def main():
    runs = collect()
    html = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'etagen_statistik_vorlage.html'),
                encoding='utf-8').read()
    html = html.replace('/*__DATEN__*/[]', json.dumps(runs, separators=(',', ':')))
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    open(OUT, 'w', encoding='utf-8').write(html)
    print(f'{len(runs)} Laeufe -> {OUT}')


if __name__ == '__main__':
    sys.exit(main())
