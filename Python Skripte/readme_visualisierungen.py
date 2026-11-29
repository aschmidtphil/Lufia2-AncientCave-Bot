"""README-Visualisierungen aus den lokalen Labordaten (29.11.2026).

Liest nur (Lufia_RAM_Lab: Etagen-Abzuege, Ereignisprotokolle, Gefahren-/Tempo-Gedaechtnis) und schreibt
zusammengefasste Bilder nach docs/images/. Rohdaten werden nicht kopiert.

    python "Python Skripte/readme_visualisierungen.py"

Benoetigt: numpy, matplotlib, pillow.
"""
from __future__ import annotations

import csv
import glob
import io
import os
import re
from collections import defaultdict
from datetime import datetime
from pathlib import Path

import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402
from matplotlib.colors import ListedColormap  # noqa: E402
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


def title(fig, main, sub):
    fig.text(0.02, 0.975, main, fontsize=17, fontweight='bold', color=TXT, va='top')
    fig.text(0.02, 0.935, sub, fontsize=10, color=SUB, va='top')


# ---------------------------------------------------------------- Karte ---
TILE_COLORS = {0x00: '#1a2533', 0x01: '#1f2d3e', 0x02: '#1f2d3e', 0x03: ACC['gold'], 0x08: '#2c8f63',
               0x10: '#cfc4a6', 0x11: '#cfc4a6', 0x18: '#58c48f', 0x20: '#5d6e86', 0x21: '#5d6e86',
               0x28: '#58c48f', 0x30: '#a5674a'}


def tile_rgb(grid):
    rgb = np.zeros((H, W, 3))
    for y in range(H):
        for x in range(W):
            v = grid[y*W+x]
            c = TILE_COLORS.get(v) or TILE_COLORS.get(v & 0x3F) or '#2a394c'
            rgb[y, x] = matplotlib.colors.to_rgb(c)
    return rgb


def load_floor(run, floor):
    pre = LAB / f'{run}_floor_{floor:02d}_'
    grid = (Path(str(pre)+'field_grid.bin')).read_bytes()
    head = (Path(str(pre)+'cave_header.bin')).read_bytes()
    n = head[0x94]
    chests = [(head[0x96+i], head[0x9E+i]) for i in range(min(n, 8))]
    stairs = (head[0x0B], head[0x0C])
    spawn = (head[0x09], head[0x0A])
    return grid, chests, stairs, spawn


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


def floor_replay(run, floor, png, gif, frames=110):
    grid, chests, stairs, spawn = load_floor(run, floor)
    rows = floor_rows(run, floor)
    path = [(int(r['x']), int(r['y'])) for r in rows if r['kind'] in ('move', 'floor_start') and r['x'].isdigit()]
    opened = [(int(r['x']), int(r['y'])) for r in rows if r['kind'] == 'chest_opened']
    fights = [(int(r['x']), int(r['y'])) for r in rows if r['kind'] == 'battle_start']
    trails = defaultdict(list)
    for r in rows:
        if r['kind'] == 'move':
            for s, p in enemies_field(r.get('enemies')).items():
                trails[s].append(p)
    pts = path + chests + [stairs, spawn] + [p for t in trails.values() for p in t]
    box = crop_box(pts)
    rgb = tile_rgb(grid)

    def render(k, final=False):
        fig = plt.figure(figsize=(9.2, 8.2), dpi=100)
        ax = fig.add_axes([0.06, 0.08, 0.9, 0.78])
        title(fig, f'Floor replay · run {run[4:12]} · floor {floor}',
              'Tile colours = raw WRAM values (7E:4000) · path, enemies and chests read live from RAM')
        draw_map(ax, rgb, box)
        seg = path[:k]
        for s, t in trails.items():
            tt = t[:max(1, int(len(t)*k/len(path)))]
            if len(tt) > 1:
                ax.plot(*zip(*tt), color=ACC['red'], alpha=0.35, lw=1.2)
            if tt:
                ax.scatter(*tt[-1], s=70, color=ACC['red'], edgecolor='white', lw=0.8, zorder=5)
        for c in chests:
            got = c in [o for o in opened] or any(abs(c[0]-o[0])+abs(c[1]-o[1]) <= 1 for o in opened[:sum(1 for p in seg if p in opened) or 0])
            ax.scatter(*c, marker='s', s=90, color=ACC['gold'], edgecolor='#4a3410', lw=1, zorder=4)
        if len(seg) > 1:
            xs, ys = zip(*seg)
            ax.plot(xs, ys, color=ACC['cyan'], lw=2.2, alpha=0.9, zorder=6)
        f_done = [f for f in fights if f in seg]
        if f_done:
            ax.scatter(*zip(*f_done), marker='X', s=80, color=ACC['orange'], edgecolor='black', lw=0.6, zorder=7)
        ax.scatter(*stairs, marker='*', s=260, color=ACC['gold'], edgecolor='white', lw=1, zorder=8)
        ax.annotate('stairs', stairs, xytext=(6, 6), textcoords='offset points', color=ACC['gold'], fontsize=9, fontweight='bold')
        if seg:
            ax.scatter(*seg[-1], s=150, color=ACC['blue'], edgecolor='white', lw=1.5, zorder=9)
        fig.text(0.06, 0.03, f'step {min(k, len(path))}/{len(path)}   ·   '
                 '— bot path   ● enemies (trails)   ■ chests   ✕ battles   ★ stairs', color=SUB, fontsize=9)
        return fig

    fig = render(len(path), True)
    fig.savefig(png, facecolor=BG)
    plt.close(fig)
    imgs = []
    ks = np.unique(np.linspace(2, len(path), frames).astype(int))
    for k in ks:
        fig = render(int(k))
        buf = io.BytesIO()
        fig.savefig(buf, format='png', facecolor=BG, dpi=70)
        plt.close(fig)
        imgs.append(Image.open(io.BytesIO(buf.getvalue())).convert('P', palette=Image.ADAPTIVE, colors=96))
    imgs[0].save(gif, save_all=True, append_images=imgs[1:] + [imgs[-1]]*15, duration=70, loop=0, optimize=True)


# ------------------------------------------------------------ Fortschritt ---
MILESTONES = [('2026-11-11', 'v1.7.9 navigation\n+ loop guard'), ('2026-11-15', 'battle\ncontroller'),
              ('2026-11-19', 'danger\nmemory'), ('2026-11-22', 'clear mode\n(floors 1-20)'),
              ('2026-11-25', 'capsule\nfeeding'), ('2026-11-26', 'flee deadly\n+ run chains'),
              ('2026-11-28', 'chest tour +\nenemy speed')]


def progress(png):
    runs = []
    for f in glob.glob(str(LAB/'run_*_events.csv')):
        m = re.search(r'run_(\d{8})_(\d{6})_events', f)
        best = 0
        with open(f, encoding='utf-8', errors='replace') as fh:
            for r in csv.DictReader(fh):
                try:
                    best = max(best, int(r.get('floor') or 0))
                except ValueError:
                    pass
        if best >= 2:
            runs.append((datetime.strptime(m.group(1)+m.group(2), '%Y%m%d%H%M%S'), best))
    runs.sort()
    fig = plt.figure(figsize=(11, 5.6), dpi=110)
    ax = fig.add_axes([0.07, 0.12, 0.9, 0.7])
    title(fig, 'Deepest floor per run', f'{len(runs)} autonomous runs in the German ROM · each dot = one run, '
          'line = running best')
    t = [r[0] for r in runs]
    fl = [r[1] for r in runs]
    ax.scatter(t, fl, s=26, color=ACC['blue'], alpha=0.75, edgecolor='none', zorder=3)
    ax.step(t, np.maximum.accumulate(fl), where='post', color=ACC['gold'], lw=2, zorder=4, label='best so far')
    for k, (d, lab) in enumerate(MILESTONES):
        x = datetime.strptime(d, '%Y-%m-%d')
        ax.axvline(x, color=ACC['violet'], alpha=0.35, lw=1, ls='--')
        ax.text(x, max(fl)*1.02+4+(9 if k % 2 else 0), lab, color=ACC['violet'], fontsize=7.5,
                ha='center', va='bottom')
    ax.set_ylim(0, max(fl)*1.02+26)
    ax.set_ylabel('dungeon floor reached')
    ax.grid(True, axis='y')
    ax.legend(loc='upper left', frameon=False)
    fig.autofmt_xdate()
    fig.savefig(png, facecolor=BG)
    plt.close(fig)


# ------------------------------------------------------- Gegner-Gefahr ---
def danger(png):
    mem = {}
    for line in open(LAB/'gegner_gefahr.txt', encoding='utf-8', errors='replace'):
        f = line.strip().split(';')
        if f and f[0].isdigit() and int(f[1]) >= 3:
            b = int(f[1])
            mem[f[0]] = dict(battles=b, loss=float(f[2])/b, floor=float(f[7])/b, wipes=int(f[6]), name=f[8] if len(f) > 8 else '')
    tempo = {}
    if (LAB/'gegner_tempo.txt').exists():
        for line in open(LAB/'gegner_tempo.txt', encoding='utf-8', errors='replace'):
            f = line.strip().split(';')
            if f and f[0].isdigit() and int(f[1]) >= 10:
                tempo[f[0]] = int(f[2])/int(f[1])
    ids = list(mem)
    x = np.array([mem[i]['floor'] for i in ids])
    y = np.array([mem[i]['loss']*100 for i in ids])
    s = np.array([20+mem[i]['battles']*1.2 for i in ids])
    c = np.array([tempo.get(i, np.nan) for i in ids])
    fig = plt.figure(figsize=(11, 6.2), dpi=110)
    ax = fig.add_axes([0.07, 0.11, 0.8, 0.72])
    title(fig, 'Enemy danger map', 'Learned from every battle: expected party-HP loss per enemy vs. floor · '
          'size = battles seen · colour = field speed (tiles per move)')
    known = ~np.isnan(c)
    ax.scatter(x[~known], y[~known], s=s[~known], color='#53647a', alpha=0.6, edgecolor='none')
    sc = ax.scatter(x[known], y[known], s=s[known], c=c[known], cmap='plasma', vmin=1.0, vmax=1.9,
                    alpha=0.9, edgecolor='white', lw=0.4)
    cax = fig.add_axes([0.89, 0.11, 0.018, 0.72])
    cb = fig.colorbar(sc, cax=cax)
    cb.set_label('tiles per move', color=SUB)
    cb.outline.set_edgecolor(GRID)
    top = sorted(ids, key=lambda i: -mem[i]['loss'])[:9]
    for i in set(top) | {k for k in ('178', '179', '172') if k in mem}:
        # DE-ROM-Zeichensatz: Umlaute werden beim Einlesen nicht abgebildet (z. B. 'Liebesw rger').
        lab = {'Liebesw rger': 'Liebeswürger'}.get(mem[i]['name'], mem[i]['name']) or f'#{i}'
        extra = f'  ({tempo[i]:.1f} t/m)' if i in tempo and tempo[i] >= 1.5 else ''
        ax.annotate(lab+extra, (mem[i]['floor'], mem[i]['loss']*100), xytext=(7, 4), textcoords='offset points',
                    fontsize=8.5, color=TXT)
    ax.axhline(30, color=ACC['red'], ls='--', lw=1, alpha=0.7)
    ax.text(1, 31, '"deadly" threshold → flee, or fight all-out if the group is fast', color=ACC['red'], fontsize=8)
    ax.set_xlabel('average floor of encounter')
    ax.set_ylabel('expected party-HP loss per enemy (%)')
    ax.grid(True)
    fig.savefig(png, facecolor=BG)
    plt.close(fig)


# ----------------------------------------------------------- Kapsel ---
def capsule(png, run='run_20261127_233746'):
    rows = list(csv.DictReader(open(LAB/f'{run}_events.csv', encoding='utf-8', errors='replace')))
    pts = []
    for r in rows:
        if r['kind'] == 'capsule_state':
            m = re.search(r'form=(\d+);craving=(\d+).*meter=(\d+)/32', r['details'])
            if m:
                pts.append((int(r['floor']), int(m.group(1)), int(m.group(3)), int(m.group(2))))
    pred = []
    for f in glob.glob(str(LAB/'run_*_events.csv')):
        with open(f, encoding='utf-8', errors='replace') as fh:
            for r in csv.DictReader(fh):
                if r.get('kind') == 'capsule_fed':
                    m = re.search(r'predicted=(\d+);gained=(-?\d+)', r.get('details') or '')
                    if m and int(m.group(2)) >= 0:
                        pred.append((int(m.group(1)), int(m.group(2))))
    fig = plt.figure(figsize=(12, 5.4), dpi=110)
    title(fig, 'Capsule monster: feeding by the ROM rule',
          'Left: evolution progress over one run (form × 32 + meter bars) · right: predicted vs. measured bars per fed item')
    ax = fig.add_axes([0.06, 0.12, 0.56, 0.7])
    fl = [p[0] for p in pts]
    prog = [(p[1]-1)*32+p[2] for p in pts]
    ax.step(fl, prog, where='post', color=ACC['green'], lw=2.2)
    for lvl in (32, 64, 96):
        ax.axhline(lvl, color=ACC['violet'], ls='--', lw=1, alpha=0.6)
        ax.text(max(fl)+0.5 if fl else 1, lvl+1, f'form {lvl//32+1}', color=ACC['violet'], fontsize=8)
    ax.set_xlabel('dungeon floor')
    ax.set_ylabel('progress (bars)')
    ax.grid(True)
    ax2 = fig.add_axes([0.7, 0.12, 0.27, 0.7])
    if pred:
        cnt = defaultdict(int)
        for p in pred:
            cnt[p] += 1
        ks = list(cnt)
        ax2.scatter([k[0] for k in ks], [k[1] for k in ks], s=[30+cnt[k]*12 for k in ks], color=ACC['gold'],
                    edgecolor='white', lw=0.5, zorder=3)
        mx = max(max(k) for k in ks)+1
        ax2.plot([0, mx], [0, mx], color=SUB, ls='--', lw=1)
        hit = sum(1 for p in pred if p[0] == p[1])
        ax2.set_title(f'{hit}/{len(pred)} exact', color=TXT, fontsize=11)
    ax2.set_xlabel('predicted bars')
    ax2.set_ylabel('measured bars')
    ax2.grid(True)
    fig.savefig(png, facecolor=BG)
    plt.close(fig)


# ---------------------------------------------------------- Navigation ---
def navigation(png, run='run_20261128_113656'):
    rows = [r for r in csv.DictReader(open(LAB/f'{run}_events.csv', encoding='utf-8', errors='replace'))
            if r['kind'] == 'nav_floor']
    data = []
    for r in rows:
        d = dict(kv.split('=', 1) for kv in r['details'].split(';') if '=' in kv)
        if d.get('reason') != 'floor':
            continue
        data.append((int(d['floor']), int(d.get('chest', 0)), int(d.get('hunt', 0)), int(d.get('stairs', 0)),
                     int(d['tour']) if d.get('tour', '').isdigit() else np.nan))
    fl = np.array([d[0] for d in data])
    ch, hu, st, tour = (np.array([d[i] for d in data], dtype=float) for i in (1, 2, 3, 4))
    fig = plt.figure(figsize=(11, 5.4), dpi=110)
    ax = fig.add_axes([0.07, 0.12, 0.9, 0.7])
    title(fig, 'Where do the steps go?', 'Steps per floor by goal vs. a good chest tour '
          '(nearest neighbour + 2-opt on real path lengths, start → opened chests → stairs)')
    ax.bar(fl, ch, color=ACC['gold'], label='to chests')
    ax.bar(fl, st, bottom=ch, color=ACC['blue'], label='to stairs')
    ax.bar(fl, hu, bottom=ch+st, color=ACC['red'], alpha=0.85, label='hunting enemies')
    ax.plot(fl, tour, color='white', marker='o', ms=4, lw=1.5, label='ideal chest tour')
    ax.set_xlabel('floor')
    ax.set_ylabel('steps')
    ax.legend(frameon=False, ncol=4, loc='upper left')
    ax.grid(True, axis='y')
    fig.savefig(png, facecolor=BG)
    plt.close(fig)


if __name__ == '__main__':
    floor_replay('run_20261128_113656', 7, OUT/'floor_replay.png', OUT/'floor_replay.gif')
    progress(OUT/'progress.png')
    danger(OUT/'enemy_danger.png')
    capsule(OUT/'capsule_feeding.png')
    navigation(OUT/'navigation_steps.png')
    for p in sorted(OUT.iterdir()):
        print(p.name, f'{p.stat().st_size/1e3:.0f} kB')
