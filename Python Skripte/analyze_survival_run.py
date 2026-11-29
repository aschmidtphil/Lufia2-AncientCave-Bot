"""Private run audit and a map of the final encounter. Never reads a ROM."""
from pathlib import Path
import argparse
import collections
import csv
import hashlib
import json
import os

ROOT = Path(__file__).resolve().parents[1]
NAMES = {0: 'Maxim', 5: 'Dekar', 1: 'Selan', 3: 'Artea'}


def party(raw):
    result = []
    for entry in raw.split(';'):
        values = list(map(int, entry.split(':')))
        if len(values) != 8:
            continue
        ident, hp, maximum, mp, max_mp, level, xp, status = values
        result.append(dict(id=ident, name=NAMES.get(ident, str(ident)), hp=hp,
                           max_hp=maximum, mp=mp, max_mp=max_mp, level=level, xp=xp, status=status))
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--run', default='run_20261111_094237')
    parser.add_argument('--trace', default='monitor_20261111_094237_000_trace.csv')
    args = parser.parse_args()
    lab = ROOT/'Lufia_RAM_Lab'
    output = next(ROOT.glob('Projekt*'))/'local_audit/research/strategy99_20261111'
    output.mkdir(parents=True, exist_ok=True)
    events_path = lab/(args.run+'_events.csv')
    events = list(csv.DictReader(events_path.open(encoding='utf-8-sig')))
    counts = collections.Counter(r['kind'] for r in events)
    battles = [r for r in events if r['kind'] == 'battle_start']
    floor = int(battles[-1]['floor'])
    groups, active, previous_field = [], None, None
    for row in csv.DictReader((lab/args.trace).open(encoding='utf-8-sig', errors='replace')):
        if row['marker'] == '255':
            if active is None:
                active = dict(first=row, before=previous_field, core_records=[])
            active['last'] = row
            if 'Lavaklotz' in row.get('enemy_names', '') and row['enemy_names'] not in active['core_records']:
                active['core_records'].append(row['enemy_names'])
        else:
            if active:
                groups.append(active)
                active = None
            if row['phase'] == 'field_candidate':
                previous_field = row
    final = groups[-1]
    before = party(final['before']['party'])
    _, origin = battles[-1]['details'].split('origin=', 1)
    x, y, direction, tx, ty = origin.split(';', 1)[0].split(':')  # 13.11.: ';ip=...' angehaengt
    x, y, tx, ty = map(int, [x, y, tx, ty])
    chests, blue = [], []
    for n in range(1, floor+1):
        h = (lab/f'{args.run}_floor_{n:02d}_cave_header.bin').read_bytes()
        for i in range(min(8, h[0x94])):
            raw = int.from_bytes(h[0xA6+2*i:0xA8+2*i], 'little')
            c = dict(observed_floor=n, index=i, raw=raw, x=h[0x96+i], y=h[0x9E+i])
            chests.append(c)
            if raw & 0x4000:
                blue.append(c)
    summary = dict(run=args.run, observed_floor=floor, battle_number=len(battles),
                   encounter_origin=[x, y], attempted_step=[tx, ty],
                   final_enemies=final['first']['enemy_names'], party_before=before,
                   kraftwasser_before=int(final['before']['kraftwasser']),
                   event_counts=dict(counts), visible_chest_entries=len(chests), blue_entries=blue,
                   confirmed_receipts=sum(r['kind'] == 'chest_opened' and 'received=true' in r['details'] for r in events),
                   lavaklotz_battles=[dict(battle=i+1, floor_raw=g['first']['floor_raw'],
                                          first=g['first']['enemy_names'], before=party(g['before']['party']))
                                     for i, g in enumerate(groups) if g['core_records']],
                   events_sha256=hashlib.sha256(events_path.read_bytes()).hexdigest())
    (output/'survival_run_audit.json').write_text(json.dumps(summary, ensure_ascii=False, indent=2)+'\n', encoding='utf-8')

    os.environ.setdefault('MPLCONFIGDIR', str(output/'mpl_config'))
    import matplotlib
    matplotlib.use('Agg')
    import matplotlib.pyplot as plt
    from matplotlib.colors import ListedColormap
    import numpy as np

    raw = (lab/f'{args.run}_floor_{floor:02d}_field_grid.bin').read_bytes()
    grid = np.frombuffer(raw[:8064], dtype=np.uint8).reshape(84, 96)
    colors = np.zeros_like(grid)
    colors[np.isin(grid, [0x10, 0x11])] = 1
    colors[np.isin(grid, [0x20, 0x21, 0x30, 0x31])] = 2
    colors[np.isin(grid, [0x08, 0x09, 0x18, 0x19])] = 3
    colors[np.isin(grid, [2, 3])] = 4
    structure = np.argwhere((grid != 0) & (np.indices(grid.shape)[1] >= 6))
    ymin, xmin = structure.min(axis=0)-2
    ymax, xmax = structure.max(axis=0)+2
    fig, (ax, info) = plt.subplots(1, 2, figsize=(14, 8), gridspec_kw={'width_ratios': [2.2, 1]})
    ax.imshow(colors, cmap=ListedColormap(['#edf1f5', '#45566c', '#dbb56f', '#66a381', '#ad7c44']),
              vmin=0, vmax=4, interpolation='nearest', origin='upper')
    moves = [r for r in events if r['floor'] == str(floor) and r['kind'] == 'move'][-80:]
    px, py = [int(r['x']) for r in moves], [int(r['y']) for r in moves]
    ax.plot(px, py, color='#1676c4', linewidth=2, marker='.', markersize=4, label='Protokollierter Weg')
    ax.scatter([x], [y], color='#b72335', s=100, zorder=5)
    ax.annotate('', xy=(tx, ty), xytext=(x, y), arrowprops=dict(color='#b72335', width=2.5, headwidth=10))
    ax.scatter([tx], [ty], marker='x', color='#b72335', s=130, linewidths=3, zorder=6)
    ax.annotate(f'Kampf {len(battles)}\n({x},{y}) → ({tx},{ty})', (tx, ty), xytext=(tx+3, ty+3),
                color='#b72335', fontsize=11, arrowprops=dict(arrowstyle='-', color='#b72335'))
    sx, sy = int(battles[-1]['stair_x']), int(battles[-1]['stair_y'])
    ax.scatter([sx], [sy], marker='s', s=90, color='#8b4bb4', label=f'Treppe ({sx},{sy})')
    ax.set_xlim(max(5, xmin), min(95, xmax));ax.set_ylim(min(83, ymax), max(0, ymin))
    ax.set_xlabel('X-Kachel');ax.set_ylabel('Y-Kachel');ax.legend(loc='upper left', fontsize=9)
    ax.set_title('Etagenstart-Kachelwerte und letzter aufgezeichneter Weg')
    info.axis('off')
    enemy_counts = collections.Counter()
    for entry in final['first']['enemy_names'].split(';'):
        parts = entry.split(':', 3)
        if len(parts) == 4:
            enemy_counts[(parts[1], parts[3].rsplit(':', 1)[0])] += 1
    labels = [f'{qty} × {name} (ID {ident})' for (ident, name), qty in enemy_counts.items()]
    lines = ['Letzte Begegnung', f'{floor}. beobachtete Etage · Kampf {len(battles)}', '',
             'Gegner: '+', '.join(labels), '', 'Party unmittelbar davor:']
    lines += [f"{p['name']:<6}  Lv {p['level']:>2}   KP {p['hp']:>3}/{p['max_hp']}" for p in before]
    lines += ['', 'Kraftwasser: 0', '', 'Rot: Begegnungsschritt', 'Blau: aufgezeichneter Weg',
              '', 'Kachelkarte aus dem Recorder;', 'keine originale Spielgrafik.']
    info.text(0, 0.96, '\n'.join(lines), va='top', fontsize=11, family='monospace', linespacing=1.55)
    fig.suptitle('Lufia II – Todesstelle des letzten Laufs', fontsize=17, fontweight='bold')
    fig.tight_layout(rect=(0, 0, 1, 0.95))
    fig.savefig(output/f'todesstelle_etage{floor}.png', dpi=170)
    fig.savefig(output/f'todesstelle_etage{floor}.svg')
    plt.close(fig)
    print(json.dumps({k:summary[k] for k in ['observed_floor','battle_number','encounter_origin','attempted_step',
                                           'final_enemies','kraftwasser_before','confirmed_receipts','visible_chest_entries','blue_entries']}, ensure_ascii=False))
    print('Private Karte und Audit erstellt.')


if __name__ == '__main__':
    main()
