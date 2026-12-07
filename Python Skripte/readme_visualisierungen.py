"""README-Visualisierungen aus den lokalen Labordaten (29.11.2026), jeweils Englisch und Deutsch.

Liest nur (Lufia_RAM_Lab: Etagen-Abzuege, Ereignisprotokolle, Gefahren-/Tempo-Gedaechtnis) und schreibt
zusammengefasste Bilder nach docs/images/. Rohdaten werden nicht kopiert.

    python "Python Skripte/readme_visualisierungen.py"

Benoetigt: numpy, matplotlib, pillow.
"""
from __future__ import annotations

import csv
import glob
import io
import re
from collections import defaultdict
from datetime import datetime
from pathlib import Path

import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402
from matplotlib.lines import Line2D  # noqa: E402
from matplotlib.patches import Patch  # noqa: E402
from PIL import Image  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
LAB = ROOT / 'Lufia_RAM_Lab'
OUT = ROOT / 'docs' / 'images'
OUT.mkdir(parents=True, exist_ok=True)

W, H = 96, 84
BG, PANEL, GRID = '#0f1620', '#16202c', '#22303f'
TXT, SUB = '#e8eef5', '#9fb0c3'
ACC = {'blue': '#3fa7ff', 'red': '#ff5d6c', 'gold': '#f2b544', 'green': '#3ccf8e', 'violet': '#b48cff',
       'cyan': '#4fd6e0', 'orange': '#ff9f45'}
plt.rcParams.update({'figure.facecolor': BG, 'axes.facecolor': PANEL, 'axes.edgecolor': GRID,
                     'axes.labelcolor': SUB, 'xtick.color': SUB, 'ytick.color': SUB, 'text.color': TXT,
                     'font.family': 'DejaVu Sans', 'axes.titleweight': 'bold', 'axes.titlesize': 13,
                     'grid.color': GRID, 'grid.linewidth': 0.6})

T = {
    'en': {
        'replay_title': 'Floor replay · run {run} · floor {floor}',
        'replay_sub': 'Tile colours = raw WRAM values (7E:4000) · path, enemies and chests read live from RAM',
        'step': 'step {k}/{n}', 'stairs': 'stairs',
        'leg_path': 'bot path', 'leg_enemy': 'enemy (trail)', 'leg_chest': 'chest', 'leg_fight': 'battle',
        'leg_stairs': 'stairs', 'leg_floor': 'floor (00)', 'leg_grass': 'grass, cuttable (bit 08)',
        'leg_grass2': 'grass on special tile (18/28)', 'leg_wall': 'wall (10/11)',
        'leg_door': 'door lane, sometimes wall (20/21)', 'leg_door2': 'door frame (30/31)',
        'prog_title': 'Deepest floor per run',
        'prog_sub': '{n} autonomous runs in the German ROM · in-game floor numbers · line = best run from floor 1',
        'prog_best': 'best from floor 1', 'prog_y': 'floor reached', 'prog_f1': 'start on floor 1',
        'prog_58': 'start from floor-57 save', 'prog_end': 'floor 99 = boss floor',
        'milestones': [('2026-11-11', 'navigation\n+ loop guard'), ('2026-11-15', 'battle\ncontroller'),
                       ('2026-11-19', 'danger\nmemory'), ('2026-11-22', 'clear mode\n(floors 1-20)'),
                       ('2026-11-25', 'capsule\nfeeding'), ('2026-11-26', 'flee deadly\n+ run chains'),
                       ('2026-11-28', 'chest tour +\nenemy speed'),
                       ('2026-12-05', 'dodge / back-\nattack logic'),
                       ('2026-12-06', 'IP farming\n+ boss mode')],
        'dang_title': 'Enemy danger map',
        'dang_sub': 'Learned from every battle: expected party-HP loss per enemy vs. floor · '
                    'size = battles seen · colour = field speed (tiles per move)',
        'dang_cb': 'tiles per move', 'dang_x': 'average floor of encounter',
        'dang_y': 'expected party-HP loss per enemy (%)',
        'dang_line': '"deadly" → flee, or fight all-out if the group is fast', 'tpm': 't/m',
        'surv_title': 'How far do runs from the floor-57 save get?',
        'surv_sub': '{n} runs, 5 series on 05 Dec 2026 · left: share of runs still alive · right: battles lost per battle',
        'surv_y': 'runs still alive (%)', 'surv_x': 'floor', 'haz_y': 'battles that wiped the party (%)',
        'haz_x': 'floor band', 'haz_n': '{w} of {n}', 'surv_99': '1 run reached floor 98',
        'ser_title': 'Five series, one change set each',
        'ser_sub': 'Each dot = one run from the floor-57 save · bar = median · ✕ = stopped by the loop guard',
        'ser_x': 'floor reached', 'ser_names': ['S1 baseline', 'S2 a/b/c dodging (v1)', 'S3 + pendulum fix',
                      'S4 + dodge rules, spells vs. immune', 'S5 + flee rules, loop-guard fix'],
        'con_title': 'How the field contact decides the battle opening',
        'con_sub': '{n} battles from the floor-57 runs · contact class read from RAM at the moment of contact',
        'con_names': {'7F': 'we hit its back', '3F': 'side contact', 'FF': 'head-on', 'BF': 'it hits our side',
                      '80': 'it hits our back'},
        'con_open': ['first strike', 'normal', 'surprised'], 'con_x': 'share of battles (%)',
        'rec_title': 'Record run · floor 1 → 98 in one go',
        'rec_sub': 'Run of {d} · {b} battles, {c} chests · every dot = one battle, coloured by how it opened · '
                   'right: battles per 10 floors',
        'rec_x': 'in-game time (minutes at 60 frames/s)', 'rec_y': 'floor', 'rec_band': 'battles per 10 floors',
        'rec_old': 'previous best from floor 1: 74', 'rec_end': 'floor 98 reached · saved, run ended before the boss floor',
        'rec_farm': 'IP farming: 2 dragons ("Rostdrache" in the German ROM)\nhit from behind · Dekar\'s IP gauge {a} → 255',
        'rec_saves': 'saves on 96, 97, 98', 'rec_boss': 'boss floor 99',
    },
    'de': {
        'replay_title': 'Etagen-Wiedergabe · Lauf {run} · Etage {floor}',
        'replay_sub': 'Kachelfarben = rohe WRAM-Werte (7E:4000) · Weg, Gegner und Truhen live aus dem RAM gelesen',
        'step': 'Schritt {k}/{n}', 'stairs': 'Treppe',
        'leg_path': 'Weg des Bots', 'leg_enemy': 'Gegner (Spur)', 'leg_chest': 'Truhe', 'leg_fight': 'Kampf',
        'leg_stairs': 'Treppe', 'leg_floor': 'Boden (00)', 'leg_grass': 'Gras, schneidbar (Bit 08)',
        'leg_grass2': 'Gras auf Sonderfeld (18/28)', 'leg_wall': 'Wand (10/11)',
        'leg_door': 'Türspur, teils Wand (20/21)', 'leg_door2': 'Türrahmen (30/31)',
        'prog_title': 'Tiefste Etage je Lauf',
        'prog_sub': '{n} autonome Läufe in der deutschen ROM · Etagen wie im Spiel angezeigt · Linie = bester Lauf ab Etage 1',
        'prog_best': 'bester Lauf ab Etage 1', 'prog_y': 'erreichte Etage', 'prog_f1': 'Start auf Etage 1',
        'prog_58': 'Start vom Speicherstand Etage 57', 'prog_end': 'Etage 99 = Bossetage',
        'milestones': [('2026-11-11', 'Navigation\n+ Schleifenschutz'), ('2026-11-15', 'Kampf-\nsteuerung'),
                       ('2026-11-19', 'Gefahren-\ngedächtnis'), ('2026-11-22', 'Räummodus\n(Etage 1-20)'),
                       ('2026-11-25', 'Kapsel-\nfüttern'), ('2026-11-26', 'Flucht vor Tödlichen\n+ Läufe in Folge'),
                       ('2026-11-28', 'Truhen-Rundtour\n+ Gegnertempo'),
                       ('2026-12-05', 'Ausweichen /\nRückenangriff'),
                       ('2026-12-06', 'IP-Farmen\n+ Boss-Modus')],
        'dang_title': 'Gefahrenkarte der Gegner',
        'dang_sub': 'Aus jedem Kampf gelernt: erwarteter KP-Verlust der Gruppe je Gegner · '
                    'Größe = Anzahl Kämpfe · Farbe = Tempo (Felder je Bewegung)',
        'dang_cb': 'Felder je Bewegung', 'dang_x': 'durchschnittliche Etage der Begegnung',
        'dang_y': 'erwarteter Gruppen-KP-Verlust je Gegner (%)',
        'dang_line': '„tödlich“ → fliehen, oder mit allem kämpfen, wenn der Trupp schnell ist', 'tpm': 'F/B',
        'surv_title': 'Wie weit kommen Läufe vom Speicherstand 57?',
        'surv_sub': '{n} Läufe, 5 Serien am 05.12.2026 · links: Anteil noch lebender Läufe · rechts: verlorene Kämpfe je Kampf',
        'surv_y': 'noch lebende Läufe (%)', 'surv_x': 'Etage', 'haz_y': 'Kämpfe mit Niederlage (%)',
        'haz_x': 'Etagenband', 'haz_n': '{w} von {n}', 'surv_99': '1 Lauf erreichte Etage 98',
        'ser_title': 'Fünf Serien, je ein Änderungspaket',
        'ser_sub': 'Punkt = ein Lauf vom Speicherstand 57 · Strich = Median · ✕ = vom Schleifenschutz gestoppt',
        'ser_x': 'erreichte Etage', 'ser_names': ['S1 Ausgangsstand', 'S2 Ausweichen a/b/c (v1)', 'S3 + Pendel-Fix',
                      'S4 + Ausweichregeln, Zauber gg. Immune', 'S5 + Fluchtregeln, Schleifenschutz-Fix'],
        'con_title': 'Wie der Feldkontakt den Kampfbeginn entscheidet',
        'con_sub': '{n} Kämpfe der Läufe ab Etage 57 · Kontaktklasse im Moment der Berührung aus dem RAM gelesen',
        'con_names': {'7F': 'wir treffen seinen Rücken', '3F': 'seitlicher Kontakt', 'FF': 'frontal',
                      'BF': 'er trifft unsere Seite', '80': 'er trifft unseren Rücken'},
        'con_open': ['Erstschlag', 'normal', 'überrascht'], 'con_x': 'Anteil der Kämpfe (%)',
        'rec_title': 'Rekordlauf · Etage 1 → 98 an einem Stück',
        'rec_sub': 'Lauf vom {d} · {b} Kämpfe, {c} Truhen · Punkt = ein Kampf, gefärbt nach dem Kampfbeginn · '
                   'rechts: Kämpfe je 10 Etagen',
        'rec_x': 'Spielzeit (Minuten bei 60 Bildern/s)', 'rec_y': 'Etage', 'rec_band': 'Kämpfe je 10 Etagen',
        'rec_old': 'bisher bester Lauf ab Etage 1: 74', 'rec_end': 'Etage 98 erreicht · gespeichert, Lauf vor der Bossetage beendet',
        'rec_farm': 'IP-Farmen: 2 Rostdrachen von hinten\nDekars IP-Anzeige {a} → 255',
        'rec_saves': 'Speicherstände auf 96, 97, 98', 'rec_boss': 'Bossetage 99',
    },
}


def title(fig, main, sub):
    fig.text(0.02, 0.975, main, fontsize=17, fontweight='bold', color=TXT, va='top')
    fig.text(0.02, 0.935, sub, fontsize=10, color=SUB, va='top')


# ---------------------------------------------------------------- Karte ---
TILE_COLORS = {0x00: '#1a2533', 0x01: '#1f2d3e', 0x02: '#1f2d3e', 0x03: ACC['gold'], 0x08: '#2c8f63',
               0x10: '#cfc4a6', 0x11: '#cfc4a6', 0x18: '#58c48f', 0x20: '#5d6e86', 0x21: '#5d6e86',
               0x28: '#58c48f', 0x30: '#a5674a', 0x31: '#a5674a'}


def tile_rgb(grid):
    rgb = np.zeros((H, W, 3))
    for y in range(H):
        for x in range(W):
            v = grid[y*W+x]
            c = TILE_COLORS.get(v) or TILE_COLORS.get(v & 0x3F) or '#2a394c'
            rgb[y, x] = matplotlib.colors.to_rgb(c)
    return rgb


def load_floor(run, floor):
    pre = str(LAB / f'{run}_floor_{floor:02d}_')
    grid = Path(pre+'field_grid.bin').read_bytes()
    head = Path(pre+'cave_header.bin').read_bytes()
    n = head[0x94]
    chests = [(head[0x96+i], head[0x9E+i]) for i in range(min(n, 8))]
    return grid, chests, (head[0x0B], head[0x0C]), (head[0x09], head[0x0A])


def enemies_field(text):
    out = {}
    for part in (text or '').split(';'):
        b = part.split(':')
        if len(b) == 3 and all(s.isdigit() for s in b):
            out[int(b[0])] = (int(b[1]), int(b[2]))
    return out


def floor_rows(run, floor):
    rows = list(csv.DictReader(open(LAB/f'{run}_events.csv', encoding='utf-8', errors='replace')))
    return [r for r in rows if r.get('floor') == str(floor)]


def crop_box(points, pad=4):
    xs = [p[0] for p in points]
    ys = [p[1] for p in points]
    return max(0, min(xs)-pad), min(W, max(xs)+pad+1), max(0, min(ys)-pad), min(H, max(ys)+pad+1)


def draw_map(ax, rgb, box):
    x0, x1, y0, y1 = box
    ax.imshow(rgb[y0:y1, x0:x1], extent=(x0-0.5, x1-0.5, y1-0.5, y0-0.5), interpolation='nearest')
    ax.set_xlim(x0-0.5, x1-0.5)
    ax.set_ylim(y1-0.5, y0-0.5)
    ax.set_xticks(range(x0, x1, 5))
    ax.set_yticks(range(y0, y1, 5))
    ax.tick_params(labelsize=7)
    for s in ax.spines.values():
        s.set_color(GRID)


def floor_replay(run, floor, lang, frames=110):
    t = T[lang]
    grid, chests, stairs, spawn = load_floor(run, floor)
    rows = floor_rows(run, floor)
    path = [(int(r['x']), int(r['y'])) for r in rows if r['kind'] in ('move', 'floor_start') and r['x'].isdigit()]
    fights = [(int(r['x']), int(r['y'])) for r in rows if r['kind'] == 'battle_start']
    trails = defaultdict(list)
    for r in rows:
        if r['kind'] == 'move':
            for s, p in enemies_field(r.get('enemies')).items():
                trails[s].append(p)
    box = crop_box(path + chests + [stairs, spawn] + [p for tr in trails.values() for p in tr])
    rgb = tile_rgb(grid)
    legend = [Line2D([], [], color=ACC['cyan'], lw=2.2, label=t['leg_path']),
              Line2D([], [], marker='o', ls='', color=ACC['red'], mec='white', ms=8, label=t['leg_enemy']),
              Line2D([], [], marker='s', ls='', color=ACC['gold'], mec='#4a3410', ms=8, label=t['leg_chest']),
              Line2D([], [], marker='X', ls='', color=ACC['orange'], mec='black', ms=8, label=t['leg_fight']),
              Line2D([], [], marker='*', ls='', color=ACC['gold'], mec='white', ms=13, label=t['leg_stairs']),
              Patch(color=TILE_COLORS[0x00], label=t['leg_floor']), Patch(color=TILE_COLORS[0x08], label=t['leg_grass']),
              Patch(color=TILE_COLORS[0x18], label=t['leg_grass2']), Patch(color=TILE_COLORS[0x10], label=t['leg_wall']),
              Patch(color=TILE_COLORS[0x20], label=t['leg_door']), Patch(color=TILE_COLORS[0x30], label=t['leg_door2'])]

    def render(k):
        fig = plt.figure(figsize=(12.4, 8.2), dpi=100)
        ax = fig.add_axes([0.05, 0.08, 0.66, 0.78])
        title(fig, t['replay_title'].format(run=f'{run[10:12]}.{run[8:10]}.', floor=floor), t['replay_sub'])
        draw_map(ax, rgb, box)
        seg = path[:k]
        for tr in trails.values():
            tt = tr[:max(1, int(len(tr)*k/len(path)))]
            if len(tt) > 1:
                ax.plot(*zip(*tt), color=ACC['red'], alpha=0.35, lw=1.2)
            if tt:
                ax.scatter(*tt[-1], s=70, color=ACC['red'], edgecolor='white', lw=0.8, zorder=5)
        for c in chests:
            ax.scatter(*c, marker='s', s=90, color=ACC['gold'], edgecolor='#4a3410', lw=1, zorder=4)
        if len(seg) > 1:
            ax.plot(*zip(*seg), color=ACC['cyan'], lw=2.2, alpha=0.9, zorder=6)
        done = [f for f in fights if f in seg]
        if done:
            ax.scatter(*zip(*done), marker='X', s=80, color=ACC['orange'], edgecolor='black', lw=0.6, zorder=7)
        ax.scatter(*stairs, marker='*', s=260, color=ACC['gold'], edgecolor='white', lw=1, zorder=8)
        ax.annotate(t['stairs'], stairs, xytext=(6, 6), textcoords='offset points', color=ACC['gold'],
                    fontsize=9, fontweight='bold')
        if seg:
            ax.scatter(*seg[-1], s=150, color=ACC['blue'], edgecolor='white', lw=1.5, zorder=9)
        fig.legend(handles=legend, loc='center left', bbox_to_anchor=(0.73, 0.47), frameon=False, fontsize=9.5,
                   labelcolor=TXT, handlelength=1.6)
        fig.text(0.05, 0.03, t['step'].format(k=min(k, len(path)), n=len(path)), color=SUB, fontsize=9)
        return fig

    fig = render(len(path))
    fig.savefig(OUT/f'floor_replay_{lang}.png', facecolor=BG)
    plt.close(fig)
    imgs = []
    for k in np.unique(np.linspace(2, len(path), frames).astype(int)):
        fig = render(int(k))
        buf = io.BytesIO()
        fig.savefig(buf, format='png', facecolor=BG, dpi=64)
        plt.close(fig)
        imgs.append(Image.open(io.BytesIO(buf.getvalue())).convert('P', palette=Image.ADAPTIVE, colors=96))
    imgs[0].save(OUT/f'floor_replay_{lang}.gif', save_all=True, append_images=imgs[1:] + [imgs[-1]]*15,
                 duration=70, loop=0, optimize=True)


# ------------------------------------------------------------ Fortschritt ---
def run_table():
    """Laeufe aus lauf_uebersicht.csv; Etagen in Spielzaehlung = Bot-Zaehlung (RAM 7F:E696 - 1; 07.12. korrigiert)."""
    runs = []
    for r in csv.DictReader(open(LAB/'lauf_uebersicht.csv', encoding='utf-8', errors='replace')):
        if not (r.get('lauf') and r.get('startetage', '').isdigit() and r.get('erreichte_etage', '').isdigit()):
            continue
        start, end = int(r['startetage']), int(r['erreichte_etage'])
        if end - start < 1 and start <= 1:
            continue
        runs.append(dict(t=datetime.strptime(r['datum'], '%Y-%m-%d %H:%M'), start=start, end=end, id=r['lauf'],
                         reason=r.get('grund', '')))
    return sorted(runs, key=lambda r: r['t'])


def progress(runs, lang):
    t = T[lang]
    fig = plt.figure(figsize=(11, 5.8), dpi=110)
    ax = fig.add_axes([0.07, 0.12, 0.9, 0.68])
    title(fig, t['prog_title'], t['prog_sub'].format(n=len(runs)))
    f1 = [r for r in runs if r['start'] <= 1]
    deep = [r for r in runs if r['start'] > 1]
    ax.axhline(99, color=ACC['gold'], lw=1, ls=':', alpha=0.8)
    ax.text(f1[0]['t'], 100.5, t['prog_end'], color=ACC['gold'], fontsize=8, va='bottom')
    ax.scatter([r['t'] for r in f1], [r['end'] for r in f1], s=26, color=ACC['blue'], alpha=0.75,
               edgecolor='none', zorder=3, label=t['prog_f1'])
    ax.scatter([r['t'] for r in deep], [r['end'] for r in deep], s=30, color=ACC['violet'], alpha=0.85,
               edgecolor=PANEL, lw=0.8, zorder=3, marker='D', label=t['prog_58'])
    ax.step([r['t'] for r in f1], np.maximum.accumulate([r['end'] for r in f1]), where='post', color=ACC['blue'],
            lw=2, zorder=4, label=t['prog_best'])
    top = max(r['end'] for r in runs)
    for k, (d, lab) in enumerate(t['milestones']):
        x = datetime.strptime(d, '%Y-%m-%d')
        ax.axvline(x, color=SUB, alpha=0.3, lw=1, ls='--')
        ax.text(x, 106+(9 if k % 2 else 0), lab, color=SUB, fontsize=7.5, ha='center', va='bottom')
    ax.set_ylim(0, 128)
    ax.set_yticks([0, 20, 40, 60, 80, 99])
    ax.set_ylabel(t['prog_y'])
    ax.grid(True, axis='y')
    ax.legend(loc='lower left', frameon=False, fontsize=9)
    fig.autofmt_xdate()
    fig.savefig(OUT/f'progress_{lang}.png', facecolor=BG)
    plt.close(fig)


# ------------------------------------------------- Laeufe ab Etage 57 (RAM 58) ---
DEEP_DAY = '2026-12-05'   # Serien S1-S5 je 10 Laeufe vom Speicherstand Etage 57 (Datei Etage58, RAM 58), in zeitlicher Reihenfolge


def deep_runs(runs):
    out = [dict(r) for r in runs if r['start'] == 57 and r['t'].strftime('%Y-%m-%d') == DEEP_DAY]
    for k, r in enumerate(out):
        r['series'] = k // 10
        r['battles'] = []
        cur = None
        for e in csv.DictReader(open(LAB/f"{r['id']}_events.csv", encoding='utf-8', errors='replace')):
            if e['kind'] == 'battle_start':
                m = re.search(r'contact=([0-9A-F]+);opening=(\d)', e['details'])
                cur = dict(floor=56+int(e['floor']), contact=m.group(1) if m else '?',
                           opening=int(m.group(2)) if m else 0, wiped=False)
                r['battles'].append(cur)
            elif e['kind'] == 'battle_summary' and cur is not None:
                cur['wiped'] = 'wiped=1' in e['details']
    return out


def survival(deep, lang):
    t = T[lang]
    fig = plt.figure(figsize=(11, 5.6), dpi=110)
    ax = fig.add_axes([0.07, 0.12, 0.55, 0.7])
    hx = fig.add_axes([0.71, 0.12, 0.27, 0.7])
    title(fig, t['surv_title'], t['surv_sub'].format(n=len(deep)))
    floors = np.arange(57, 99)
    alive = [100*sum(r['end'] >= f for r in deep)/len(deep) for f in floors]
    ax.fill_between(floors, alive, step='post', color=ACC['cyan'], alpha=0.18, lw=0)
    ax.step(floors, alive, where='post', color=ACC['cyan'], lw=2)
    for f in (70, 80, 90):
        v = alive[f-57]
        ax.scatter(f, v, s=40, color=ACC['cyan'], edgecolor=PANEL, lw=2, zorder=5)
        ax.annotate(f'{v:.0f} %', (f, v), xytext=(6, 6), textcoords='offset points', fontsize=9, color=TXT)
    ax.annotate(t['surv_99'], (98, alive[-1]), xytext=(-30, 70), textcoords='offset points', ha='right',
                fontsize=9, color=ACC['gold'], arrowprops=dict(arrowstyle='-', color=ACC['gold'], lw=0.8))
    ax.set_xlim(57, 99)
    ax.set_ylim(0, 105)
    ax.set_xlabel(t['surv_x'])
    ax.set_ylabel(t['surv_y'])
    ax.grid(True, axis='y')
    bands = [(57, 69), (70, 79), (80, 89), (90, 98)]
    rates, labels = [], []
    for a, b in bands:
        bt = [x for r in deep for x in r['battles'] if a <= x['floor'] <= b]
        w = sum(x['wiped'] for x in bt)
        rates.append(100*w/max(1, len(bt)))
        labels.append((w, len(bt)))
    ys = np.arange(len(bands))
    hx.barh(ys, rates, height=0.6, color=ACC['red'], alpha=0.85)
    for y, v, (w, n) in zip(ys, rates, labels):
        hx.text(v+1, y, f"{v:.0f} %  ({t['haz_n'].format(w=w, n=n)})", va='center', fontsize=8.5, color=TXT)
    hx.set_yticks(ys)
    hx.set_yticklabels([f'{a}–{b}' for a, b in bands])
    hx.invert_yaxis()
    hx.set_xlim(0, max(rates)*1.9)
    hx.set_xlabel(t['haz_y'])
    hx.grid(True, axis='x')
    fig.savefig(OUT/f'deep_survival_{lang}.png', facecolor=BG)
    plt.close(fig)


def series(deep, lang):
    t = T[lang]
    fig = plt.figure(figsize=(11, 5.6), dpi=110)
    ax = fig.add_axes([0.27, 0.11, 0.7, 0.7])
    title(fig, t['ser_title'], t['ser_sub'])
    n = max(r['series'] for r in deep)+1
    rng = np.random.default_rng(3)
    for k in range(n):
        rs = [r for r in deep if r['series'] == k]
        y = n-1-k
        stuck = ['Schleifenschutz' in r['reason'] for r in rs]
        ends = np.array([r['end'] for r in rs])
        jit = rng.uniform(-0.17, 0.17, len(rs))
        col = ACC['cyan'] if k == n-1 else ACC['blue']
        ax.scatter(ends[~np.array(stuck)], (y+jit)[~np.array(stuck)], s=46, color=col, edgecolor=PANEL, lw=1.5,
                   zorder=4)
        if any(stuck):
            ax.scatter(ends[np.array(stuck)], (y+jit)[np.array(stuck)], s=46, marker='X', color=ACC['orange'],
                       edgecolor=PANEL, lw=0.8, zorder=4)
        med = float(np.median(ends))
        ax.plot([med, med], [y-0.3, y+0.3], color=TXT, lw=2.2, zorder=5)
        ax.text(med, y+0.33, f'{med:g}', ha='center', va='bottom', fontsize=8.5, color=TXT)
    ax.axvline(99, color=ACC['gold'], lw=1, ls=':')
    ax.set_yticks(range(n))
    ax.set_yticklabels(list(reversed(t['ser_names'][:n])), fontsize=9.5)
    ax.set_xlim(56, 101)
    ax.set_ylim(-0.6, n-0.25)
    ax.set_xlabel(t['ser_x'])
    ax.grid(True, axis='x')
    fig.savefig(OUT/f'deep_series_{lang}.png', facecolor=BG)
    plt.close(fig)


def contacts(deep, lang):
    t = T[lang]
    order = ['7F', '3F', 'FF', 'BF', '80']
    cnt = {c: [0, 0, 0] for c in order}
    for r in deep:
        for b in r['battles']:
            if b['contact'] in cnt and b['opening'] in (1, 3, 2):
                cnt[b['contact']][{1: 0, 3: 1, 2: 2}[b['opening']]] += 1
    total = sum(sum(v) for v in cnt.values())
    fig = plt.figure(figsize=(11, 5.6), dpi=110)
    ax = fig.add_axes([0.25, 0.18, 0.66, 0.62])
    title(fig, t['con_title'], t['con_sub'].format(n=total))
    cols = [ACC['green'], '#5d6e86', ACC['red']]
    for y, c in enumerate(order):
        n = sum(cnt[c])
        left = 0
        for j in range(3):
            v = 100*cnt[c][j]/max(1, n)
            if v > 0:
                ax.barh(y, v, left=left, height=0.62, color=cols[j], edgecolor=PANEL, lw=2)
                if v >= 9:
                    ax.text(left+v/2, y, f'{v:.0f} %', ha='center', va='center', fontsize=9, color='white',
                            fontweight='bold')
            left += v
        ax.text(101, y, f'n={n}', va='center', fontsize=8.5, color=SUB)
    ax.set_yticks(range(len(order)))
    ax.set_yticklabels([f"{t['con_names'][c]}  ({c})" for c in order], fontsize=9.5)
    ax.invert_yaxis()
    ax.set_xlim(0, 100)
    ax.set_xlabel(t['con_x'])
    ax.legend(handles=[Patch(color=cols[j], label=t['con_open'][j]) for j in range(3)], loc='upper center',
              bbox_to_anchor=(0.5, -0.17), ncol=3, frameon=False, fontsize=9)
    for sp in ax.spines.values():
        sp.set_visible(False)
    fig.savefig(OUT/f'contact_opening_{lang}.png', facecolor=BG)
    plt.close(fig)


# ------------------------------------------------------------ Rekordlauf ---
RECORD_RUN = 'run_20261207_091723'   # erster Lauf ab Etage 1 bis zur Endetage (07.12.2026)
OPEN_COLS = {1: ACC['green'], 3: '#7d8ea6', 2: ACC['red']}


def record_events(run):
    ev = dict(floors=[], battles=[], farm=None, chests=0)
    for e in csv.DictReader(open(LAB/f'{run}_events.csv', encoding='utf-8', errors='replace')):
        if not e['frame'].isdigit() or not e['floor'].isdigit():
            continue
        # Protokollspalte = Bot-Zaehlung = Spiel-Etage (07.12. korrigiert)
        t, fl, d = int(e['frame'])/3600, int(e['floor']), e['details']
        if e['kind'] == 'floor_start':
            ev['floors'].append((t, fl))
        elif e['kind'] == 'battle_start':
            m = re.search(r'opening=(\d)', d)
            ev['battles'].append(dict(t=t, floor=fl, opening=int(m.group(1)) if m else 3))
        elif e['kind'] == 'ipfarm_start' and ev['farm'] is None:
            m = re.search(r'zorn=5:(\d+)', d)
            ev['farm'] = dict(t=t, floor=fl, start=int(m.group(1)) if m else 0)
        elif e['kind'] == 'boss_save' and 'etage=99' in d:
            ev['end'] = (t, fl)
        elif e['kind'] == 'nav_floor':
            m = re.search(r'chests=(\d+)/', d)
            ev['chests'] += int(m.group(1)) if m else 0
    return ev


def record_run(run, lang):
    t = T[lang]
    ev = record_events(run)
    pts = ev['floors'] + [ev['end']]
    fig = plt.figure(figsize=(11.5, 6.4), dpi=110)
    ax = fig.add_axes([0.07, 0.12, 0.64, 0.7])
    bx = fig.add_axes([0.76, 0.12, 0.21, 0.7], sharey=ax)
    day = f'{run[10:12]}.{run[8:10]}.{run[4:8]}' if lang == 'de' else f'{run[4:8]}-{run[8:10]}-{run[10:12]}'
    title(fig, t['rec_title'], t['rec_sub'].format(d=day, b=len(ev['battles']), c=ev['chests']))
    ax.axhline(74, color=SUB, lw=1, ls='--', alpha=0.6)
    ax.axhline(99, color=ACC['gold'], lw=1, ls=':', alpha=0.8)
    ax.text(2, 98.6, t['rec_boss'], color=ACC['gold'], fontsize=8.5, va='bottom')
    ax.text(2, 73, t['rec_old'], color=SUB, fontsize=8.5, va='bottom')
    xs, ys = zip(*pts)
    ax.fill_between(xs, ys, 101, step='post', color=ACC['blue'], alpha=0.10, lw=0)
    ax.step(xs, ys, where='post', color=ACC['blue'], lw=2, zorder=3)
    for k in (1, 3, 2):
        b = [x for x in ev['battles'] if x['opening'] == k]
        ax.scatter([x['t'] for x in b], [x['floor'] for x in b], s=34, color=OPEN_COLS[k], edgecolor=PANEL,
                   lw=1.2, zorder=4, label=t['con_open'][{1: 0, 3: 1, 2: 2}[k]])
    end = ev['end']
    ax.scatter(*end, marker='*', s=320, color=ACC['gold'], edgecolor='white', lw=1, zorder=6)
    ax.annotate(t['rec_end'], end, xytext=(end[0]-14, 95.5), textcoords='data', ha='right', va='center',
                color=ACC['gold'], fontsize=9.5, fontweight='bold')
    if ev['farm']:
        f = ev['farm']
        ax.annotate(t['rec_farm'].format(a=f['start']), (f['t'], f['floor']), xytext=(f['t']-108, 84),
                    textcoords='data', color=ACC['violet'], fontsize=8.5, ha='left', va='center',
                    arrowprops=dict(arrowstyle='-', color=ACC['violet'], lw=0.8))
    ax.set_ylim(101, 0)
    ax.set_yticks([1, 20, 40, 60, 74, 98])
    ax.set_xlim(0, end[0]*1.02)
    ax.set_xlabel(t['rec_x'])
    ax.set_ylabel(t['rec_y'])
    ax.grid(True, axis='y')
    ax.legend(loc='lower left', bbox_to_anchor=(0, 0.07), frameon=False, fontsize=9, title=None)
    # rechts: Kaempfe je 10 Etagen, gestapelt nach Kampfbeginn
    for lo in range(1, 100, 10):
        left = 0
        for k in (1, 3, 2):
            n = sum(1 for x in ev['battles'] if lo <= x['floor'] < lo+10 and x['opening'] == k)
            if n:
                bx.barh(lo+4.5, n, left=left, height=8.4, color=OPEN_COLS[k], edgecolor=PANEL, lw=2)
            left += n
        bx.text(left+0.4, lo+4.5, str(left), va='center', fontsize=8.5, color=TXT)
    bx.set_xlabel(t['rec_band'])
    bx.tick_params(labelleft=False)
    bx.grid(True, axis='x')
    bx.set_xlim(0, bx.get_xlim()[1]*1.12)
    fig.savefig(OUT/f'record_run_{lang}.png', facecolor=BG)
    plt.close(fig)


ATLAS_T = {
    'en': dict(title='Every floor of the record run', sub='98 floors as the bot saw them · raw WRAM tiles · '
               'cyan = its path, ✕ = battle, ★ = stairs · violet frame = IP farming, gold frame = floor 98 (saved, last floor before the boss floor)',
               lab='F{f}'),
    'de': dict(title='Alle Etagen des Rekordlaufs', sub='98 Etagen aus Sicht des Bots · rohe WRAM-Kacheln · '
               'türkis = sein Weg, ✕ = Kampf, ★ = Treppe · violetter Rahmen = IP-Farmen, goldener Rahmen = Etage 98 (gespeichert, letzte Etage vor der Bossetage)',
               lab='E{f}'),
}


def record_atlas(run, lang, cols=14):
    t = ATLAS_T[lang]
    by = defaultdict(list)
    for e in csv.DictReader(open(LAB/f'{run}_events.csv', encoding='utf-8', errors='replace')):
        if e['floor'].isdigit():
            by[int(e['floor'])].append(e)
    farm = next((f for f, rows in by.items() if any(r['kind'] == 'ipfarm_start' for r in rows)), None)
    floors = [f for f in sorted(by) if (LAB/f'{run}_floor_{f:02d}_field_grid.bin').exists()]
    rows_n = -(-len(floors)//cols)
    fig = plt.figure(figsize=(16, 2+rows_n*1.32), dpi=110)
    title(fig, t['title'], t['sub'])
    top, gap = 0.9, 0.004
    cw, ch = (0.99-0.01)/cols, (top-0.01)/rows_n
    for k, f in enumerate(floors):
        grid, chests, stairs, spawn = load_floor(run, f)
        rows = by[f]
        path = [(int(r['x']), int(r['y'])) for r in rows if r['kind'] in ('move', 'floor_start') and r['x'].isdigit()]
        fights = [(int(r['x']), int(r['y'])) for r in rows if r['kind'] == 'battle_start' and r['x'].isdigit()]
        box = crop_box(path + [stairs, spawn], pad=2)
        ax = fig.add_axes([0.01+(k % cols)*cw+gap, top-(k//cols+1)*ch+gap, cw-2*gap, ch-2*gap])
        x0, x1, y0, y1 = box
        ax.imshow(tile_rgb(grid)[y0:y1, x0:x1], extent=(x0-0.5, x1-0.5, y1-0.5, y0-0.5), interpolation='nearest')
        if len(path) > 1:
            ax.plot(*zip(*path), color=ACC['cyan'], lw=0.9, alpha=0.95)
        if fights:
            ax.scatter(*zip(*fights), marker='X', s=14, color=ACC['orange'], edgecolor='black', lw=0.3, zorder=5)
        ax.scatter(*stairs, marker='*', s=36, color=ACC['gold'], edgecolor='white', lw=0.4, zorder=6)
        ax.set_xlim(x0-0.5, x1-0.5)
        ax.set_ylim(y1-0.5, y0-0.5)
        ax.set_xticks([])
        ax.set_yticks([])
        edge = ACC['violet'] if f == farm else ACC['gold'] if f == floors[-1] else GRID
        for s in ax.spines.values():
            s.set_color(edge)
            s.set_linewidth(2.2 if edge != GRID else 0.6)
        ax.text(0.04, 0.96, t['lab'].format(f=f), transform=ax.transAxes, fontsize=7, color='white', va='top',
                fontweight='bold', bbox=dict(boxstyle='round,pad=0.15', fc=BG, ec='none', alpha=0.75))
    fig.savefig(OUT/f'record_atlas_{lang}.png', facecolor=BG)
    plt.close(fig)


# ------------------------------------------------------- Gegner-Gefahr ---
def load_danger():
    mem = {}
    for line in open(LAB/'gegner_gefahr.txt', encoding='utf-8', errors='replace'):
        f = line.strip().split(';')
        if f and f[0].isdigit() and int(f[1]) >= 3:
            b = int(f[1])
            name = f[8] if len(f) > 8 else ''
            # DE-ROM-Zeichensatz: Umlaute werden beim Einlesen nicht abgebildet (z. B. 'Liebesw rger').
            name = {'Liebesw rger': 'Liebeswürger'}.get(name, name)
            mem[f[0]] = dict(battles=b, loss=float(f[2])/b, floor=float(f[7])/b, name=name)
    tempo = {}
    if (LAB/'gegner_tempo.txt').exists():
        for line in open(LAB/'gegner_tempo.txt', encoding='utf-8', errors='replace'):
            f = line.strip().split(';')
            if f and f[0].isdigit() and int(f[1]) >= 10:
                tempo[f[0]] = int(f[2])/int(f[1])
    return mem, tempo


def danger(mem, tempo, lang):
    t = T[lang]
    ids = list(mem)
    x = np.array([mem[i]['floor'] for i in ids])
    y = np.array([mem[i]['loss']*100 for i in ids])
    s = np.array([20+mem[i]['battles']*1.2 for i in ids])
    c = np.array([tempo.get(i, np.nan) for i in ids])
    fig = plt.figure(figsize=(11, 6.2), dpi=110)
    ax = fig.add_axes([0.07, 0.11, 0.8, 0.72])
    title(fig, t['dang_title'], t['dang_sub'])
    known = ~np.isnan(c)
    ax.scatter(x[~known], y[~known], s=s[~known], color='#53647a', alpha=0.6, edgecolor='none')
    sc = ax.scatter(x[known], y[known], s=s[known], c=c[known], cmap='plasma', vmin=1.0, vmax=1.9,
                    alpha=0.9, edgecolor='white', lw=0.4)
    cax = fig.add_axes([0.89, 0.11, 0.018, 0.72])
    cb = fig.colorbar(sc, cax=cax)
    cb.set_label(t['dang_cb'], color=SUB)
    cb.outline.set_edgecolor(GRID)
    top = sorted(ids, key=lambda i: -mem[i]['loss'])[:9]
    for i in set(top) | {k for k in ('178', '179', '172') if k in mem}:
        extra = f"  ({tempo[i]:.1f} {t['tpm']})" if i in tempo and tempo[i] >= 1.5 else ''
        ax.annotate((mem[i]['name'] or f'#{i}')+extra, (mem[i]['floor'], mem[i]['loss']*100), xytext=(7, 4),
                    textcoords='offset points', fontsize=8.5, color=TXT)
    ax.axhline(30, color=ACC['red'], ls='--', lw=1, alpha=0.7)
    ax.text(1, 31, t['dang_line'], color=ACC['red'], fontsize=8)
    ax.set_xlabel(t['dang_x'])
    ax.set_ylabel(t['dang_y'])
    ax.grid(True)
    fig.savefig(OUT/f'enemy_danger_{lang}.png', facecolor=BG)
    plt.close(fig)


# --------------------------------------------------------- Titelbilder ---
def hero(src, dst, width=1400):
    im = Image.open(src).convert('RGB')
    if im.width > width:
        im = im.resize((width, round(im.height*width/im.width)), Image.LANCZOS)
    im.save(dst, quality=84, optimize=True, progressive=True)


if __name__ == '__main__':
    runs = run_table()
    deep = deep_runs(runs)
    mem, tempo = load_danger()
    for lang in ('en', 'de'):
        floor_replay('run_20261128_204431', 14, lang)
        progress(runs, lang)
        survival(deep, lang)
        series(deep, lang)
        contacts(deep, lang)
        record_run(RECORD_RUN, lang)
        record_atlas(RECORD_RUN, lang)
        danger(mem, tempo, lang)
    art = Path.home()/'Desktop'/'Bilder ChatGPT'
    if art.exists():
        hero(art/'Adventurers Over the Floating Realm.png', OUT/'hero_en.jpg')
        hero(art/'Heldenblick über das schwebende Reich.png', OUT/'hero_de.jpg')
    for p in sorted(OUT.iterdir()):
        print(p.name, f'{p.stat().st_size/1e3:.0f} kB')
