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
        'prog_sub': '{n} autonomous runs in the German ROM · each dot = one run, line = running best',
        'prog_best': 'best so far', 'prog_y': 'dungeon floor reached',
        'milestones': [('2026-11-11', 'navigation\n+ loop guard'), ('2026-11-15', 'battle\ncontroller'),
                       ('2026-11-19', 'danger\nmemory'), ('2026-11-22', 'clear mode\n(floors 1-20)'),
                       ('2026-11-25', 'capsule\nfeeding'), ('2026-11-26', 'flee deadly\n+ run chains'),
                       ('2026-11-28', 'chest tour +\nenemy speed')],
        'dang_title': 'Enemy danger map',
        'dang_sub': 'Learned from every battle: expected party-HP loss per enemy vs. floor · '
                    'size = battles seen · colour = field speed (tiles per move)',
        'dang_cb': 'tiles per move', 'dang_x': 'average floor of encounter',
        'dang_y': 'expected party-HP loss per enemy (%)',
        'dang_line': '"deadly" → flee, or fight all-out if the group is fast', 'tpm': 't/m',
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
        'prog_sub': '{n} autonome Läufe in der deutschen ROM · Punkt = ein Lauf, Linie = bisher bester Wert',
        'prog_best': 'bisher beste Etage', 'prog_y': 'erreichte Etage',
        'milestones': [('2026-11-11', 'Navigation\n+ Schleifenschutz'), ('2026-11-15', 'Kampf-\nsteuerung'),
                       ('2026-11-19', 'Gefahren-\ngedächtnis'), ('2026-11-22', 'Räummodus\n(Etage 1-20)'),
                       ('2026-11-25', 'Kapsel-\nfüttern'), ('2026-11-26', 'Flucht vor Tödlichen\n+ Läufe in Folge'),
                       ('2026-11-28', 'Truhen-Rundtour\n+ Gegnertempo')],
        'dang_title': 'Gefahrenkarte der Gegner',
        'dang_sub': 'Aus jedem Kampf gelernt: erwarteter KP-Verlust der Gruppe je Gegner · '
                    'Größe = Anzahl Kämpfe · Farbe = Tempo (Felder je Bewegung)',
        'dang_cb': 'Felder je Bewegung', 'dang_x': 'durchschnittliche Etage der Begegnung',
        'dang_y': 'erwarteter Gruppen-KP-Verlust je Gegner (%)',
        'dang_line': '„tödlich“ → fliehen, oder mit allem kämpfen, wenn der Trupp schnell ist', 'tpm': 'F/B',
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
def run_depths():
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
    return sorted(runs)


def progress(runs, lang):
    t = T[lang]
    fig = plt.figure(figsize=(11, 5.6), dpi=110)
    ax = fig.add_axes([0.07, 0.12, 0.9, 0.7])
    title(fig, t['prog_title'], t['prog_sub'].format(n=len(runs)))
    tt = [r[0] for r in runs]
    fl = [r[1] for r in runs]
    ax.scatter(tt, fl, s=26, color=ACC['blue'], alpha=0.75, edgecolor='none', zorder=3)
    ax.step(tt, np.maximum.accumulate(fl), where='post', color=ACC['gold'], lw=2, zorder=4, label=t['prog_best'])
    for k, (d, lab) in enumerate(t['milestones']):
        x = datetime.strptime(d, '%Y-%m-%d')
        ax.axvline(x, color=ACC['violet'], alpha=0.35, lw=1, ls='--')
        ax.text(x, max(fl)*1.02+4+(9 if k % 2 else 0), lab, color=ACC['violet'], fontsize=7.5, ha='center', va='bottom')
    ax.set_ylim(0, max(fl)*1.02+26)
    ax.set_ylabel(t['prog_y'])
    ax.grid(True, axis='y')
    ax.legend(loc='upper left', frameon=False)
    fig.autofmt_xdate()
    fig.savefig(OUT/f'progress_{lang}.png', facecolor=BG)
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
    runs = run_depths()
    mem, tempo = load_danger()
    for lang in ('en', 'de'):
        floor_replay('run_20261128_204431', 14, lang)
        progress(runs, lang)
        danger(mem, tempo, lang)
    art = Path.home()/'Desktop'/'Bilder ChatGPT'
    if art.exists():
        hero(art/'Adventurers Over the Floating Realm.png', OUT/'hero_en.jpg')
        hero(art/'Heldenblick über das schwebende Reich.png', OUT/'hero_de.jpg')
    for p in sorted(OUT.iterdir()):
        print(p.name, f'{p.stat().st_size/1e3:.0f} kB')
