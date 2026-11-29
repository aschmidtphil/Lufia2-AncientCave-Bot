"""Offline-Diagnose fuer Lufia II WRAM Tile-Topologie (Python 3, stdlib).
Laedt vorhandene Lab-Dumps, untersucht 0x20-Spalten und misst A*-Laufzeiten.
KEINE verifizierte Tueren-Erkennung / KEINE Bot-Steuerung.
"""
from collections import Counter
from pathlib import Path
from heapq import heappush, heappop
from time import perf_counter
from zipfile import ZipFile
import csv

W,H=96,84
ROOT=Path(__file__).resolve().parent.parent/'Lufia_RAM_Lab'
ZIP=ROOT/'lufia_lab_0065_staged_objs_7FD680.zip'
DIRS=[(0,-1,'U'),(1,0,'R'),(0,1,'D'),(-1,0,'L')]


def load_snapshot(num):
    name=f'lufia_lab_{num:04d}_field_grid_7E4000.bin'
    f=ROOT/name
    if f.is_file(): data=f.read_bytes()
    elif ZIP.is_file():
        with ZipFile(ZIP) as z:data=z.read(name)
    else:raise FileNotFoundError(name)
    assert len(data)==8192,(name,len(data))
    return data

def tile(data,x,y):return data[y*W+x] if 0<=x<W and 0<=y<H else None

def classify(value):
    if value in (0,1,17,33):return '.'
    if value in (8,24):return 'g'
    if value==3:return 'C'
    if value==16:return '-'
    if value==32:return '|'
    if value==48:return '+'
    if value is None:return ' '
    return '?'

def crop(data, xmin,xmax,ymin,ymax,points=None):
    points=points or {}
    lines=['      '+''.join(str(x//10%10) if x%10==0 else ' ' for x in range(xmin,xmax+1)),
           '      '+''.join(str(x%10) for x in range(xmin,xmax+1))]
    for y in range(ymin,ymax+1):
        s=''.join(points.get((x,y),classify(tile(data,x,y))) for x in range(xmin,xmax+1))
        lines.append(f'{y:3d} | {s}')
    return '\n'.join(lines)

def astar(data,start,goal,mode):
    (sx,sy),(gx,gy)=start,goal
    def md(x,y):return abs(x-gx)+abs(y-gy)
    heap=[(md(sx,sy),0,sx,sy)]
    best={start:0};seen=set();it=0
    while heap:
        f,g,x,y=heappop(heap);it+=1
        if (x,y) in seen:continue
        seen.add((x,y))
        if (x,y)==goal:return g,it
        for dx,dy,_ in DIRS:
            nx,ny=x+dx,y+dy;v=tile(data,nx,ny)
            if v is None:continue
            if (nx,ny)==goal:cost=1
            elif v in (0,1,17,33):cost=1
            elif v in (8,24):cost=5
            elif v==32:
                if mode=='baseline':cost=17
                elif mode=='vertical_20':cost=3 if dy!=0 else None
                else:cost=None
            else:cost=None
            if cost is None:continue
            ng=g+cost
            if ng<best.get((nx,ny),float('inf')):
                best[(nx,ny)]=ng
                heappush(heap,(ng+md(nx,ny),ng,nx,ny))
    return None,it

def report(output=None):
    d66=load_snapshot(66)
    lines=['# Lufia II – Tür-/Wand-Topologiediagnose',
    '', 'Hinweis: Die Kartenzeichen sind Rohwert-Klassen, keine vollständig bewiesene Kollisionstabelle.',
    'Legende: `.`=00/01/11/21, `|`=20, `-`=10, `+`=30, `g`=08/18, `C`=03.',
    '', '## Kritischer Ausschnitt aus Snapshot 0066',
    '', '```text',crop(d66,17,27,32,41,{(20,36):'M',(21,36):'X',(22,34):'Y'}),'```',
    '', 'M=(20,36), X=(21,36) und Y=(22,34): im früheren Sprinter-Log sind Schritte in Richtung X/Y gescheitert.',
    'Das Muster zeigt, dass 0x20 kein universell passierbares Feld ist.',
    'Es ist plausibel, dass die begehbare Verbindung richtungs- oder strukturabhängig ist.',
    '', '## Beispiel-Rohwerte um die Hindernisse', '',
    '| Koordinate | Raw | Kontext |','|---|---|---|']
    for x,y,why in [(20,35,'Betretener Durchgang'),(20,36,'Maxim; senkrechter Weg'),(21,36,'Seitlich blockiertes Ziel'),(21,34,'Position vor weiterer Blockade'),(22,34,'Seitlich blockiertes Ziel')]:
        lines.append(f'| ({x},{y}) | `{tile(d66,x,y):02X}` | {why} |')
    lines+=['', '## Offline-A*-Vergleich',
            '', 'Für jede gespeicherte Etage wird die Zielerreichbarkeit mit verschiedenen Heuristiken gerechnet.',
            'Das ist **keine** Bestätigung einer funktionierenden Türerkennung.','',
            '| Snapshot | Start | Ziel | Heuristik | Pfadkosten | Knoten | Laufzeit (Median, ms) |',
            '|---|---|---|---|---:|---:|---:|']
    configs=[(58,(20,27),(14,15)),(59,(38,57),(8,75)),(66,(20,45),(14,27))]
    timings=[]
    for num,start,goal in configs:
        try:d=load_snapshot(num)
        except FileNotFoundError:continue
        for mode in ('baseline','vertical_20','no_20'):
            times=[];ans=None
            for i in range(100):
                t=perf_counter(); ans=astar(d,start,goal,mode);times.append((perf_counter()-t)*1000)
            ms=sorted(times)[len(times)//2]
            lines.append(f'| {num:04d} | {start} | {goal} | `{mode}` | {ans[0] if ans[0] is not None else "kein Pfad"} | {ans[1]} | {ms:.3f} |')
            timings.append(ms)
    lines += ['', '## Schlussfolgerungen',
    '', '- **Bestätigt:** 96 Bytes pro Zeile und bekannte Wand-/Belegungswerte liefern die sichtbare Geometrie.',
    '- **Bestätigt:** Bisherige Bot-Regel `0x20` immer betretbar führt zu falschen Kanten.',
    '- **Aus dem Log abgeleitet:** Tür-/Wand-Passierbarkeit muss mindestens von der Bewegungsrichtung und Nachbarschaft abhängen.',
    '- **Noch offen:** genaue Kodierung der dreikacheligen Türen. `vertical_20` ist nur eine kontrollierte Hypothese.',
    '- **Nächster Test:** Türen aus verifizierten Passagekoordinaten markieren, bevor eine neue Kollisionsregel ins aktive Lua-Steuerskript übernommen wird.',
    '', 'Die Offline-Berechnung der Karte benötigt kein PNG. Einmalige RAM-Abfrage: 8192 Bytes; A* nur wenige Tausend Knoten. Die Laufzeiten oben stammen aus Python, Lua in BizHawk muss separat gemessen werden.',
    ]
    text='\n'.join(lines)+'\n'
    if output is not None:
        Path(output).write_text(text,encoding='utf-8')
    print(text,end='')

if __name__=='__main__':
    import argparse
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--data-dir',type=Path,default=ROOT,
                        help='Ordner mit Lab-Dumps (Standard: Lufia_RAM_Lab im Projekt).')
    parser.add_argument('--output',type=Path,
                        help='Optionaler Berichtspfad; ohne diese Option nur Konsolenausgabe.')
    args=parser.parse_args()
    ROOT=args.data_dir
    ZIP=ROOT/'lufia_lab_0065_staged_objs_7FD680.zip'
    report(args.output)
