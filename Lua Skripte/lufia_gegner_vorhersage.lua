-- LUFIA II (DE) - Gegnerbewegungs-Vorhersage mit Live-Pruefung (04.12.2026) [Nutzerwunsch].
-- EIGENSTAENDIGES TESTSKRIPT. Nicht zusammen mit dem Bot, dem Testraum oder dem Episodenbetrieb starten.
-- Start: Gegnervorhersage_starten.bat (oder in BizHawk: Lua-Konsole -> dieses Skript oeffnen).
--
-- Ablauf je Runde:
--   1. Vorausschau (Stufe 1): Zustand per memorysavestate sichern, die naechsten HORIZONT geplanten Aktionen
--      probeweise ausfuehren (jeweils mit derselben Wartezeit davor wie echt), Lagen lesen, Zustand zurueckladen.
--   2. Overlay: fuer jeden Gegner OB / WANN (+1, +2, ...) / WOHIN er sich bewegt.
--   3. WARTEN Bilder warten (PAL 50 = 1 Sekunde), dann fuehrt Maxim die Aktion wirklich aus.
--   4. Vergleich Soll (Vorausschau) gegen Ist -> "Vorhersage stimmt" / "stimmt NICHT" mit Soll/Ist je Gegner.
--   5. Zeile in Lufia_RAM_Lab/gegnervorhersage/vorhersage_<zeit>.csv.
-- Stufe 2 (Modell aus Zufall + Gegnerskript, ohne Vorausschau) ist noch nicht eingebaut -> Anzeige "unbekannt".
--
-- ADRESSEN (Evidenz wie im Repo; WRAM-Offsets, 7F:xxxx = 0x1xxxx):
--   [DE gemessen, Bot]  Maxim x/y 7E:06BA/7E:06E2, Blick 7E:0692 (0 unten, 2 links, 4 oben, 6 rechts)
--   [DE gemessen, Bot]  Feldfiguren Platz 8..39: aktiv wenn 7E:0622+i == 0, x/y 7E:06BA+i / 7E:06E2+i,
--                       Blick 7E:0692+i, Muster 7E:070A+i (3886/3886 Figuren passend)
--   [DE gemessen, Bot]  Kampf 7E:0A13 == FF; Feld bereit: 7E:006A == 83, 7E:0562 == 0, 7E:0622 Bit0 == 0
--   [DE gemessen, Bot]  Treppe 7F:E6AB/7F:E6AC; Groesse 7F:E216+i (Bedeutung offen)
--   [DE Testraum, Bot]  Zeitgeber 7F:E3C6+i (fuer Muster 0B genutzt; US: actor_frontend.c $83:C82E Timer je Platz)
--   [US-Decomp, DE teils bestaetigt 30.11. (Hydra 6/6 Richtungen)] Zufall: Tabelle 7E:0521 (55 Bytes),
--                       Zeiger 7E:0559, Arbeitsbyte 7E:0558; Ziehen: Zeiger+1, ab 55 Neufuellung und Zeiger 0.
--                       Dieses Skript prueft das je Runde weiter: Zeigerbereich 0..54 und - wenn der Zeiger
--                       ueberlaeuft - ob die Tabelle danach genau der nachgebauten Neufuellung entspricht.
--   [DE gemessen, Bot]  Schwertschlag = SNES-Taste B (Grasschnitt "Gras entfernt" im Bot).
--
-- Grundannahme der Stufe 1: Die Emulation ist deterministisch - gleicher Zustand + gleiche Eingaben = gleiches
-- Ergebnis. Stimmt Stufe 1 einmal NICHT, ist das selbst ein Befund (z. B. falsche Adresse oder Eingabe-Timing).

local CFG={
    -- Speicherstaende (BizHawk-Schnellspeicher F1..F10). [Nutzer 04.12.]: F7 und F8 = Raum mit einem Gegner.
    SLOTS={7},               -- 04.12. [Nutzer]: nur F7 (neuer Raum: Fliege, Pilz, Blob), einmal laden
    RUNDEN_JE_STAND=0,      -- danach naechster Stand aus SLOTS (0 = nie wechseln)
    WARTEN=50,               -- Bilder vor jeder Aktion (DE = PAL 50 Hz -> 1 Sekunde)
    NACHLAUF=50,             -- Bilder nach der Aktion, bevor "Ist" gelesen wird
    HORIZONT=4,              -- so viele kommende Aktionen sagt die Vorausschau voraus (+1 .. +HORIZONT)
    -- Abfolge der Aktionen (wird wiederholt): 'B' = Schwertschlag, 'Up'/'Down'/'Left'/'Right' = ein Schritt.
    -- 04.12. [Nutzer]: feste Folge. 'TurnRight' = R halten + Rechts = nur Blick nach rechts (zaehlt nicht als Aktion).
    AKTIONEN={'Left','B','Down','TurnRight','Right','Up','Left','B'},
    -- 04.12. [Lauf 190014, F8]: Bei streng abwechselnder Folge fiel der "1"-Takt des Gegners (Muster 1B, 1-0)
    -- immer auf den Schlag -> Takt und Aktionsart nicht trennbar. true = feste Zufallsfolge statt AKTIONEN
    -- (Hälfte Schlag, Hälfte Schritt in Zufallsrichtung); die Vorausschau kennt die Folge, Stufe 1 bleibt gültig.
    ZUFALLS_FOLGE=false,
    ZUFALLS_LAENGE=400,
    B_BILDER=3,              -- wie Bot (GRASS_B_FRAMES)
    SCHRITT_MAX_BILDER=16,   -- Richtung halten, bis Maxim das Feld wechselt (wie Testraum)
    MIN_ABSTAND=2,           -- nie auf ein Feld, nach dem ein Gegner <= 1 entfernt steht (naechste Aktion = Kampf)
    SCHNELLE_VORAUSSCHAU=true, -- Vorausschau unsichtbar und ohne Bildbremse
    BEREIT_BILDER=20,        -- nach dem Laden so viele Bilder ununterbrochen "Feld bereit"
    -- 04.12. [Nutzer]: "wie der Kampfmonitor und etwas langsamer". Eigenes Fenster mit Karte, Vorhersage je
    -- Gegner und Soll/Ist. Langsamer wird nur die Wiedergabe (BizHawk-Tempo), NICHT die Spielbilder - die
    -- Messung bleibt damit vergleichbar (WARTEN/NACHLAUF unveraendert). Pause: BizHawk-Pause-Taste.
    MONITOR=true,
    TEMPO_PROZENT=30,        -- Wiedergabetempo ausserhalb der Vorausschau (100 = normal)
    KARTE_RADIUS_X=10,       -- Kartenausschnitt um Maxim (Felder)
    KARTE_RADIUS_Y=7,
    MONITOR_ALLE_BILDER=6,   -- Fenster alle n Bilder neu zeichnen
    -- 04.12. [Nutzer]: 'manuell' = du steuerst Maxim, der Bot sagt fuer jeden moeglichen Zug vorher (kein Laden,
    -- keine Vorausschau -> kein "Springen"); 'auto' = feste Aktionsfolge wie bisher.
    MODUS='manuell',
    ANSICHT='einfach',       -- 'einfach' = Maxims Move + je Gegner ein Satz; 'voll' = Detailansicht
    FESTE_FOLGE=true,        -- nie ueberspringen/neu laden; droht laut Vorausschau ein Kampf -> anhalten
    PAUSE_ZUM_ABGLEICH=true, -- nach jeder Vorhersage BizHawk pausieren; weiter mit der Pause-Taste
    NAH=8,                   -- Gegner bis zu diesem Abstand werden angezeigt/bewertet
}
do
    local s=os and os.getenv and os.getenv('LUFIA_VORHERSAGE_SLOT')
    if s and tonumber(s) then CFG.SLOTS={tonumber(s)} end
end

local M={}
local NAMES={[0]='unten',[2]='links',[4]='oben',[6]='rechts'}
local ACT_NAME={B='Schlag',Up='Schritt hoch',Down='Schritt runter',Left='Schritt links',Right='Schritt rechts',
    TurnUp='R + hoch (nur Blick)',TurnDown='R + runter (nur Blick)',TurnLeft='R + links (nur Blick)',TurnRight='R + rechts (nur Blick)'}
local STEP_VEC={Up={0,-1},Down={0,1},Left={-1,0},Right={1,0}}
local SYM={['0,1']='D',['0,-1']='U',['-1,0']='L',['1,0']='R'}
local SYM_NAME={D='runter',U='hoch',L='links',R='rechts'}
M.CFG=CFG

-- [US-Decomp random.c, $80:832D] Neufuellung der 55-Byte-Tabelle (0-basiert).
function M.rng_refill(t)
    local c={}
    for k=0,54 do c[k]=t[k] end
    for i=0,23 do c[i]=c[i]~c[i+31] end
    for i=24,54 do c[i]=c[i]~c[i-24] end
    return c
end
-- Gezogene Bytes zwischen zwei Zeigerstaenden, wenn hoechstens eine Neufuellung dazwischen lag.
function M.rng_used(before,after)
    if before==nil or after==nil then return nil end
    if after>=before then return after-before,false end
    return 55-before+after,true
end
-- Spur einer Figur zwischen zwei Lagen: '.' gleich, 't' nur Drehung, U/D/L/R Schritt, 'j' Sprung, 'x' weg.
function M.track(a,b)
    if a and not b then return 'x' end
    if not a or not b then return '?' end
    if a.x==b.x and a.y==b.y then return a.f==b.f and '.' or 't' end
    return SYM[(b.x-a.x)..','..(b.y-a.y)] or 'j'
end
function M.same(a,b)
    if (a==nil)~=(b==nil) then return false end
    if not a then return true end
    return a.x==b.x and a.y==b.y and a.f==b.f
end
-- Vergleich zweier Gegnerlisten (Platz -> {x,y,f}); liefert ok, Anzahl, Abweichungen als Text.
function M.compare(soll,ist)
    local diffs,n={},0
    local seen={}
    for i,e in pairs(soll) do
        seen[i]=true;n=n+1
        if not M.same(e,ist[i]) then diffs[#diffs+1]={slot=i,soll=e,ist=ist[i]} end
    end
    for i,e in pairs(ist) do
        if not seen[i] then n=n+1;diffs[#diffs+1]={slot=i,soll=nil,ist=e} end
    end
    table.sort(diffs,function(a,b) return a.slot<b.slot end)
    return #diffs==0,n,diffs
end
function M.fmt_pos(e)
    if not e then return 'weg' end
    return string.format('%d,%d %s',e.x,e.y,NAMES[e.f] or ('?'..tostring(e.f)))
end
-- Beschreibung OB/WANN/WOHIN aus der Vorausschau: frames[0]=jetzt, frames[k]=nach Aktion +k.
function M.describe(slot,frames,horizon)
    local spur={}
    local first
    for k=1,horizon do
        local fr=frames[k]
        if not fr then break end
        local s=fr.battle and '!' or M.track(frames[k-1].enemies[slot],fr.enemies[slot])
        spur[#spur+1]=s
        if not first and s~='.' then first={k=k,s=s,e=fr.enemies[slot]} end
    end
    local txt
    if not first then
        txt=string.format('bewegt sich in den naechsten %d Aktionen nicht',#spur)
    elseif first.s=='!' then
        txt=string.format('+%d: Kampf',first.k)
    elseif first.s=='t' then
        txt=string.format('+%d: dreht nach %s',first.k,NAMES[first.e.f] or '?')
    elseif first.s=='x' then
        txt=string.format('+%d: verschwindet',first.k)
    elseif SYM_NAME[first.s] then
        txt=string.format('+%d: Schritt %s nach %d,%d',first.k,SYM_NAME[first.s],first.e.x,first.e.y)
    else
        txt=string.format('+%d: Sprung nach %s',first.k,M.fmt_pos(first.e))
    end
    return txt,table.concat(spur,' ')
end
-- 04.12. [Nutzer: "wo steht, wie der Gegner als naechstes agiert?"] Ganze Saetze je Aktion +k.
local ACT_WORD={B='Schlag',Up='Schritt hoch',Down='Schritt runter',Left='Schritt links',Right='Schritt rechts',
    TurnUp='Blick hoch',TurnDown='Blick runter',TurnLeft='Blick links',TurnRight='Blick rechts'}
local DIR_WORD={U='oben',D='unten',L='links',R='rechts'}
function M.step_text(s,e)
    if s=='.' then return 'bleibt stehen' end
    if s=='!' then return 'KAMPF beginnt' end
    if s=='x' then return 'verschwindet' end
    if s=='t' then return 'dreht sich nach '..(NAMES[e and e.f] or '?')..' (kein Schritt)' end
    if DIR_WORD[s] then return string.format('geht 1 Feld nach %s (auf %d,%d)',DIR_WORD[s],e.x,e.y) end
    return 'springt auf '..M.fmt_pos(e)
end
-- Liefert Ueberschrift ("Naechster Zug: ...") und je Aktion eine Zeile "+k (Aktion): Satz".
function M.next_moves(slot,frames,horizon)
    local lines,head={},nil
    for k=1,horizon do
        local fr=frames[k]
        if not fr then break end
        local s=fr.battle and '!' or M.track(frames[k-1].enemies[slot],fr.enemies[slot])
        local t=M.step_text(s,fr.enemies[slot])
        lines[#lines+1]={k=k,s=s,t=string.format('+%d (%s): %s',k,ACT_WORD[fr.action] or tostring(fr.action),t)}
        if not head and s~='.' then
            head=string.format('Naechster Zug bei +%d (%s): %s',k,ACT_WORD[fr.action] or tostring(fr.action),t)
        end
    end
    head=head or string.format('Bewegt sich bei den naechsten %d Aktionen nicht',#lines)
    return head,lines
end
-- 04.12. Stufe 2 = Bot-Modell (lufia_enemy_motion.step). Ausgaenge {x,y,face,p} nach Lage+Blick zusammenfassen,
-- absteigend nach p. SICHER ab dieser Wahrscheinlichkeit.
M.SICHER=0.95
function M.outcomes(list)
    local agg,out={},{}
    for _,o in ipairs(list or {}) do
        local k=o.x..','..o.y..','..o.face..(o.anyf and '*' or '')
        if not agg[k] then agg[k]={x=o.x,y=o.y,f=o.face,anyf=o.anyf,p=0};out[#out+1]=agg[k] end
        agg[k].p=agg[k].p+(o.p or 0)
    end
    table.sort(out,function(a,b) return a.p>b.p end)
    return out
end
-- Bewertung gegen das echte Ergebnis: top, p(Ist), richtig (Lage+Blick), sicher, Lage richtig.
function M.eval_model(outs,ist)
    local top=outs[1]
    local p_ist=0
    for _,o in ipairs(outs) do
        if ist and o.x==ist.x and o.y==ist.y and (o.anyf or o.f==ist.f) then p_ist=p_ist+o.p end
    end
    local right=top~=nil and ist~=nil and top.x==ist.x and top.y==ist.y and (top.anyf or top.f==ist.f)
    local pos_right=top~=nil and ist~=nil and top.x==ist.x and top.y==ist.y
    return {top=top,p_ist=p_ist,right=right,pos_right=pos_right,sure=top~=nil and top.p>=M.SICHER}
end
-- Satz fuer einen Modellausgang relativ zur Ausgangslage e.
function M.outcome_text(e,o)
    if not o then return 'keine Aussage' end
    return M.step_text(M.track(e,{x=o.x,y=o.y,f=o.f}),{x=o.x,y=o.y,f=o.f})
end
function M.short_text(s,e)
    if s=='.' then return 'bleibt' end
    if s=='!' then return 'KAMPF' end
    if s=='x' then return 'weg' end
    if s=='t' then return 'dreht '..(NAMES[e and e.f] or '?') end
    if DIR_WORD[s] then return string.format('%s (%d,%d)',DIR_WORD[s],e.x,e.y) end
    return 'Sprung '..M.fmt_pos(e)
end
function M.simple_text(s,e)
    if s=='.' then return 'keine Bewegung (bleibt stehen)' end
    if s=='!' then return 'KAMPF' end
    if s=='x' then return 'verschwindet' end
    if s=='t' then return 'dreht sich nach '..(NAMES[e and e.f] or '?')..' (kein Schritt)' end
    if s=='U' then return 'hoch' elseif s=='D' then return 'runter' elseif s=='L' then return 'links' elseif s=='R' then return 'rechts' end
    return 'springt nach '..M.fmt_pos(e)
end
-- Lage des Gegners von Maxim aus: oben/unten/links/rechts, schraeg als "oben links" usw.
function M.where(dx,dy)
    local v=dy<0 and 'oben' or dy>0 and 'unten' or nil
    local h=dx<0 and 'links' or dx>0 and 'rechts' or nil
    if v and h then
        if math.abs(dy)>=2*math.abs(dx) then return v end
        if math.abs(dx)>=2*math.abs(dy) then return h end
        return v..' '..h
    end
    return v or h or 'hier'
end
-- 04.12. Zusammenfassung fuer die einfache Ansicht: bleibt / bestimmter Zug / "bewegt sich, Richtung unklar".
-- Letzteres, wenn das Modell eher einen Zug erwartet (>= 50 %), aber keine Richtung >= 50 % hat (z. B. Muster 0B:
-- Richtung kommt aus der Zufallstabelle, die das Modell noch nicht liest).
function M.summary(outs,e)
    local top=outs[1]
    if not top then return {kind='none',text='keine Aussage',p=0} end
    local p_stay=0
    for _,o in ipairs(outs) do if o.x==e.x and o.y==e.y then p_stay=p_stay+o.p end end
    local s1=M.track(e,{x=top.x,y=top.y,f=top.f})
    if s1~='.' and s1~='t' and top.p<0.5 and 1-p_stay>=0.5 then
        return {kind='move_unknown',text='bewegt sich - Richtung unklar (Zufall)',p=1-p_stay}
    end
    return {kind=s1=='.' and 'stay' or 'move',s=s1,text=M.simple_text(s1,{x=top.x,y=top.y,f=top.f}),p=top.p,top=top}
end
-- 04.12. [DE Gegnervorhersage F7, Lauf 201239: 5/5 Zuege; Hydra 30.11.: 6/6] Muster 0B: zieht ein Gegner
-- in dieser Aktion (Zeitgeber 7F:E3C6 == 1), nimmt er ein Zufallsbyte; mehrere 0B-Zieher in Platz-Reihenfolge
-- (kleinster Platz = 1. Byte nach dem Zeiger). Richtung = Byte*4/256: 0 hoch, 1 runter, 2 links, 3 rechts.
-- Gesperrtes Zielfeld: offen (einmal weder Schritt noch Drehung gesehen) -> unsicher.
M.RNG_FACE={[0]=4,[1]=0,[2]=2,[3]=6}
function M.rng_peek(t,idx,n)
    local c={};for k=0,54 do c[k]=t[k] end
    local b
    for _=1,n do
        idx=idx+1
        if idx>=55 then c=M.rng_refill(c);idx=0 end
        b=c[idx]
    end
    return b
end
-- list: Platz -> {pat,timer,...}; nah(i) -> bool. Liefert Platz -> Blickcode der gezogenen Richtung.
-- 04.12. [DE Lauf 203418, 69/70]: JEDER nahe 0B-Gegner mit Zeitgeber 0 oder 1 zieht ein Byte, in
-- Platzreihenfolge. Zeitgeber 1 = Richtungsbyte (Schritt), Zeitgeber 0 = Byte ohne Bewegung.
-- Vorher nur die Zieher mit Zeitgeber 1 gezaehlt -> Blob (Platz 12) las das Byte des Moskitos.
function M.rng_dirs_0B(list,t,idx,nah)
    local out={}
    for i,pl in pairs(M.rng_plan(list,t,idx,nah)) do
        if pl.face and list[i].pat==0x0B then out[i]=pl.face end
    end
    return out
end
-- 04.12. [DE Lauf manuell_204939, Kaefer Platz 21 = Muster 0F]: zieht bei Zeitgeber 0 oder 1 ein Byte b.
-- b<63 -> 1 Schritt auf Maxim zu, und zwar quer zur eigenen Blickrichtung (Blick hoch/runter -> waagrecht),
-- Zeitgeber bleibt 0 (kann gleich wieder ziehen). Sonst noch 1 Byte, kein Schritt, Zeitgeber -> 2.
-- 23/23 Entscheidungen, 13/13 Richtungen (Maxim-Lage NACH seinem Zug; vorher/nachher war nie verschieden).
-- Alle nahen 0B/0F-Gegner ziehen gemeinsam in Platzreihenfolge (Blob Platz 24 hinter Kaefer 21: 10/10).
-- Liefert Platz -> {face=c} (versucht Schritt), {stay=true} (sicher kein Schritt) oder {unknown=true}.
M.CHASE_LIMIT=0x3F   -- 04.12. [DE-ROM Skript 0F: 30 | 28 3F -> Byte>=63 kein Schritt | 10 Schritt zu Maxim]
function M.rng_plan(list,t,idx,nah,mx,my)
    local users={}
    for i,e in pairs(list) do
        if (e.pat==0x0B or e.pat==0x0F) and (e.timer==0 or e.timer==1) and (not nah or nah(i,e)) then
            users[#users+1]=i end
    end
    table.sort(users)
    local out,n={},0
    for _,i in ipairs(users) do
        local e=list[i]
        n=n+1
        local b=M.rng_peek(t,idx,n)
        if e.pat==0x0B then
            out[i]=e.timer==1 and {face=M.RNG_FACE[math.floor(b*4/256)]} or {stay=true}
        elseif b<M.CHASE_LIMIT then
            local c
            if e.f==0 or e.f==4 then
                if mx and mx>e.x then c=6 elseif mx and mx<e.x then c=2 end
            else
                if my and my>e.y then c=0 elseif my and my<e.y then c=4 end
            end
            out[i]=c and {face=c} or {unknown=true}
        else
            n=n+1
            out[i]={stay=true}
        end
    end
    return out
end
-- 04.12. Skript-VM der Feldgegner [DE-ROM Bank 91 + US-Decomp actor_primary.c/actor_frontend.c].
-- Je Aktion: Zeitgeber>0 -> -1, nur bei 0 laeuft das Skript bis zum naechsten Halt. Alle Gegner in
-- Platzreihenfolge ziehen aus derselben Zufallsreihe. Ruhende Gegner (Flag 0736 Bit 6) laufen nicht.
-- Geprueft am Schatzraum-Lauf manuell_214216: alle Skriptzeiger/Zeitgeber und Bytezahlen ausser Teleports exakt.
M.SCRIPT_BASE=0x9AFF
function M.rng_new(t,idx)
    local c={};for k=0,54 do c[k]=t[k] end
    return {t=c,idx=idx,n=0}
end
function M.rng_next(g)
    g.idx=g.idx+1
    if g.idx>=55 then g.t=M.rng_refill(g.t);g.idx=0 end
    g.n=g.n+1
    return g.t[g.idx]
end
function M.rng_scale(g,a) return math.floor(a*M.rng_next(g)/256) end
-- 04.12. Gegnerschritt wie im Spiel [US-Decomp actor_action.c D350, field_indexed_probes.c D8AB..D913]:
-- 1) Kasten: hoch y-1>=min_y, runter max_y-2>=y, links x-1>=min_x, rechts max_x-2>=x (Koordinate 0 sperrt);
-- 2) Feldart der Kachel am Ziel (7F:D03E-Tabelle) muss 0, 1 oder 7 sein - Tueren/Eingaenge nicht;
-- 3) Attributbits 7E:4000: runter Ziel&9B, hoch eigenes&10 + Ziel&8B, links eigenes&20 + Ziel&8B, rechts Ziel&AB;
--    2 breit (7F:E216>=2): Spalte x+1 mitpruefen, rechts Feld x+2.
-- Teleport-Lauf [Decomp CDF6] nutzt nur 3) (plus Hoehe, nicht nachgebaut) -> teleport=true.
local function band(a,b)
    local res,p=0,1
    while a>0 and b>0 do
        if a%2==1 and b%2==1 then res=res+p end
        a,b,p=math.floor(a/2),math.floor(b/2),p*2
    end
    return res
end
M.band=band
M.ENEMY_CLASS_OK={[0]=true,[1]=true,[7]=true}
function M.enemy_step_ok(cell,meta,x,y,nx,ny,span,box,teleport)
    local wide=(span or 1)>=2
    local function hit(cx,cy,m) local v=cell(cx,cy); return v==nil or band(v,m)~=0 end
    if not teleport then
        if box then
            if ny<y and (y==0 or y-1<box[2]) then return false end
            if ny>y and (y==0 or box[4]-2<y) then return false end
            if nx<x and (x==0 or x-1<box[1]) then return false end
            if nx>x and (x==0 or box[3]-2<x) then return false end
        end
        local c=meta and meta(nx,ny)
        if c~=nil and not M.ENEMY_CLASS_OK[c] then return false end
    end
    if ny>y then
        return not (hit(nx,ny,0x9B) or (wide and hit(nx+1,ny,0x9B)))
    elseif ny<y then
        if hit(x,y,0x10) or (wide and hit(x+1,y,0x10)) then return false end
        return not (hit(nx,ny,0x8B) or (wide and hit(nx+1,ny,0x8B)))
    elseif nx<x then
        return not (hit(x,y,0x20) or hit(nx,ny,0x8B))
    elseif nx>x then
        return not hit(wide and nx+1 or nx,ny,0xAB)
    end
    return true
end
local VM_STEP={[0]=4,[1]=0,[2]=2,[3]=6}      -- Befehl 00..03 -> Blickcode
local VM_VEC={[0]={0,1},[2]={-1,0},[4]={0,-1},[6]={1,0}}
-- Lauf messen [Decomp CDF6]: Schritte bis gesperrt oder ausserhalb des Aktorkastens.
local function vm_measure(ctx,x,y,face,box)
    local v=VM_VEC[face];local n=0
    for _=1,64 do
        local nx,ny=x+v[1],y+v[2]
        if not ctx.pass(x,y,nx,ny) then break end
        x,y=nx,ny
        if box and (x<box[1] or x>=box[3] or y<box[2] or y>=box[4]) then break end
        n=n+1
    end
    return n
end
-- Teleport-Achse [Decomp CEA8]: Richtung (1 Byte), Lauf messen, sonst Gegenrichtung;
-- Lauf >= minr -> Weite = Zufall + minr (2. Byte), sonst bleibt die Achse unveraendert.
local function vm_axis(ctx,g,x,y,axis,maxr,minr,box)
    local face=M.rng_scale(g,2)*4+axis
    local run=vm_measure(ctx,x,y,face,box)
    if run<minr then face=(face+4)%8;run=vm_measure(ctx,x,y,face,box) end
    if run>=minr then
        local a=run
        if run>=maxr then a=maxr-minr end
        a=(a-1)%256
        local steps=M.rng_scale(g,a)+minr
        local v=VM_VEC[face]
        x,y=x+v[1]*steps,y+v[2]*steps
    end
    return x,y
end
local function op16(ctx,c) return ctx.rb(c)+256*ctx.rb(c+1) end
-- e: {slot,cur,timer,x,y,f,flags}; wird veraendert. Liefert Ereignis {kind=...}.
function M.vm_run(e,g,ctx)
    local ev={}
    if e.flags and e.flags%128>=64 then ev.kind='ruht';return ev end
    if e.timer>0 then
        e.timer=e.timer-1
        if e.timer~=0 then ev.kind='wartet';return ev end
    end
    for _=1,40 do
        local c=e.cur;local op=ctx.rb(c)
        if op==0x30 then
            -- 04.12. [US-Decomp CBB7; DE Schatzraum 225919 Zug 16: Minotaurus 25,52 schlaeft ein]: Kachelwort
            -- unter dem Gegner, oberes Byte &30 == 30 -> Flag 0736|40, Zeiger bleibt, ruht.
            if ctx.dormant and ctx.dormant(e.x,e.y) then ev.kind='ruht';return ev end
            e.cur=c+1
        elseif op<=3 then ev.kind='step';ev.face=VM_STEP[op];e.cur=c+1;return ev
        elseif op==0x09 then
            e.timer=M.rng_scale(g,ctx.rb(c+1))+ctx.rb(c+2);e.cur=c+3
            ev.kind=ev.kind or 'wartet';return ev
        elseif op==0x16 then ev.kind='step';ev.face=VM_STEP[M.rng_scale(g,4)];e.cur=c+1;return ev
        elseif op==0x22 then e.cur=op16(ctx,c+1)
        elseif op==0x28 then
            if M.rng_next(g)>=ctx.rb(c+1) then e.cur=op16(ctx,c+2) else e.cur=c+4 end
        elseif op==0x10 then ev.kind='zu';e.cur=c+1;return ev
        elseif op==0x31 then
            local r=ctx.rb(c+1)
            if math.abs(e.x-ctx.mx)<=r and math.abs(e.y-ctx.my)<=r then e.cur=c+4 else e.cur=op16(ctx,c+2) end
        elseif op==0x43 or op==0x41 then
            local lead=op==0x41
            local x,y,maxr,minr=e.x,e.y,0x10,2
            if lead then x,y,maxr,minr=ctx.mx,ctx.my,ctx.rb(c+1),ctx.rb(c+2) end
            local box=ctx.box and ctx.box(e.slot)
            x,y=vm_axis(ctx,g,x,y,0,maxr,minr,box)
            x,y=vm_axis(ctx,g,x,y,2,maxr,minr,box)
            ev.tp=true
            if not lead then e.cur=c+1;ev.dest={x=x,y=y}
            elseif not box or (x>=box[1] and x<box[3] and y>=box[2] and y<box[4]) then e.cur=c+5;ev.dest={x=x,y=y}
            else e.cur=op16(ctx,c+3) end
        elseif op==0x42 then ev.kind='weg';e.cur=c+1
        elseif op==0x40 then
            ev.kind='auf';ev.appear=ctx.scratch and ctx.scratch(e.slot) or ev.dest;e.cur=c+1
            if ev.appear then e.x,e.y=ev.appear.x,ev.appear.y end
        elseif op==0x3E then ev.kind='rel';e.cur=c+1;return ev
        -- 04.12. [US-Decomp CD32/CD4F/C8EE/D176; DE Drachenraum 223040: Goldgolem Muster 1D]
        elseif op==0x3C then ev.kind='dreht';ev.face=(e.f+2)%8;e.f=ev.face;e.cur=c+1;return ev
        elseif op==0x3D then
            -- Maxim "vor" dem Gegner (nur Halbebene in Blickrichtung, echt groesser) -> Sprung, sonst +3
            local f=e.f;local ahead=(f==0 and ctx.my>e.y) or (f==2 and e.x>ctx.mx) or (f==4 and e.y>ctx.my) or (f==6 and ctx.mx>e.x)
            if ahead then e.cur=op16(ctx,c+1) else e.cur=c+3 end
        elseif op==0x0C then e.speed=ctx.rb(c+1);e.cur=c+2   -- Tempo 7F:E4DE, kein Halt
        elseif op==0x1A then e.cur=c+2                         -- 7E:1291 setzen, kein Halt
        else ev.kind='unbekannt';ev.op=op;return ev end
    end
    ev.kind='schleife';return ev
end
-- Alle Gegner einer Aktion: Platz -> Ereignis; .bytes = verbrauchte Zufallswerte; .broken ab unbekanntem Befehl.
function M.vm_plan(list,t,idx,ctx)
    local g=M.rng_new(t,idx)
    local keys={}
    for i in pairs(list) do keys[#keys+1]=i end
    table.sort(keys)
    local out={};local broken=false
    for _,i in ipairs(keys) do
        local s=list[i]
        if s.cur then
            local e={slot=i,cur=s.cur,timer=s.timer or 0,x=s.x,y=s.y,f=s.f,flags=s.flags,speed=s.speed}
            local ev=M.vm_run(e,g,ctx)
            if M.vm_fast(e,ev) then ev.second=M.vm_run(e,g,ctx) end
            ev.cur,ev.timer=e.cur,e.timer
            if ev.kind=='unbekannt' or ev.kind=='schleife' then broken=true end
            ev.unsure=broken and ev.kind~='ruht' and ev.kind~='wartet'
            out[i]=ev
        end
    end
    out.bytes=g.n
    return out
end
-- 04.12. [DE Drachenraum 223040 Zug 81: Goldgolem 37,18 -> 36,17, Zeiger 206 -> 208]: Mit Tempo 0C 10
-- ist ein Schritt in halber Zeit fertig -> das Skript laeuft in derselben Aktion noch einmal.
function M.vm_fast(e,ev) return (ev.kind=='step' or ev.kind=='zu') and (e.speed or 0)>=0x10 end
-- Schritt zu Maxim [Decomp C9C5]: Umschaltbyte 7F:E5A6 ~= 0 -> erst senkrecht, sonst erst waagrecht;
-- auf gleicher Hoehe die andere Achse. Ohne Umschaltbyte: quer zur Blickrichtung (Messregel 13/13).
function M.chase_face(e,mx,my)
    local vfirst
    if e.claim~=nil then vfirst=e.claim~=0 else vfirst=(e.f==2 or e.f==6) end
    local function vert() if my>e.y then return 0 elseif my<e.y then return 4 end end
    local function horz() if mx>e.x then return 6 elseif mx<e.x then return 2 end end
    if vfirst then return vert() or horz() else return horz() or vert() end
end
-- 04.12. [DE Lauf 220122: 5 Aktionen mit 23-49 Zufallswerten, alle Skripte mehrfach weiter]: Haben die Gegner
-- in einer Aktion mehr als einmal (bzw. bei Drehen ueberhaupt) gezogen? Pruefbar an Gegnern mit Zeitgeber >= 2:
-- die duerfen nur 1 herunterzaehlen und ihr Skript nicht bewegen. ticks = erwartete Durchlaeufe (1, Drehen 0).
-- 05.12. Rueckgabe false | 'mehr' (zu viele Durchlaeufe) | 'keine' (erwartet 1, aber nichts gezaehlt).
function M.extra_ticks(before,after,ticks)
    local none=false
    for i,e in pairs(before) do
        local o=after[i]
        if o and e.cur and o.cur and not (e.flags and e.flags%128>=64) and e.timer>=2 then
            if o.cur==e.cur and o.timer==e.timer and ticks==1 then none=true
            elseif o.cur~=e.cur or o.timer~=e.timer-ticks then return 'mehr' end
        end
    end
    return none and 'keine' or false
end
function M.fmt_enemies(list)
    local keys={}
    for i in pairs(list) do keys[#keys+1]=i end
    table.sort(keys)
    local out={}
    for _,i in ipairs(keys) do
        local e=list[i]
        local x=string.format('%d:%d,%d,%d,m%02X,t%d',i,e.x,e.y,e.f,e.pat or 0,e.timer or 0)
        -- 04.12. Skriptzeiger (Abstand zu 91:9AFF) und Aktorflags 0736 fuer den Skript-Nachbau mitschreiben
        if e.cur then x=x..string.format(',c%03X,g%02X',e.cur,e.flags or 0) end
        -- Kasten, Teleportziel, Umschaltbyte (fuer Nachrechnen der Begehbarkeit)
        if e.box then x=x..string.format(',b%d-%d-%d-%d,s%d-%d,k%02X',e.box[1],e.box[2],e.box[3],e.box[4],
            e.scratch and e.scratch.x or 0,e.scratch and e.scratch.y or 0,e.claim or 0) end
        if e.zug then x=x..',z'..e.zug..string.format(',w%02X',e.size or 0) end
        out[#out+1]=x
    end
    return table.concat(out,' ')
end

-- Ab hier nur in BizHawk.
if not (emu and joypad and memory) then return M end

local SCRIPT_DIR=(debug.getinfo(1,'S').source:gsub('^@','')):match('^(.*[/\\])') or './'
local function legacy_path(p)
    return (p:gsub('\195([\128-\191])',function(c) return string.char(c:byte()+64) end)
             :gsub('\194([\160-\191])',function(c) return c end))
end
local function open_file(p,mode)
    local f,err=io.open(p,mode)
    if not f and package.config:sub(1,1)=='\\' then f,err=io.open(legacy_path(p),mode) end
    return f,err
end
local OUT_DIR=SCRIPT_DIR..'../Lufia_RAM_Lab/gegnervorhersage/'
pcall(os.execute,'mkdir "'..legacy_path(OUT_DIR:gsub('/','\\'))..'" 2>nul')
pcall(os.execute,'mkdir "'..OUT_DIR:gsub('/','\\')..'" 2>nul')

local function r(a) return memory.read_u8(a,'WRAM') end
local function battle() return r(0x0A13)==0xFF end
local function field_ready() return not battle() and r(0x006A)==0x83 and r(0x0562)==0 and r(0x0622)%2==0 end
local function log(s)
    local line='[VORHERSAGE] '..s
    if console and console.log then console.log(line) else print(line) end
end

-- Overlay: wird jedes Bild neu gezeichnet (BizHawk loescht gui.text je Bild).
local overlay={lines={},quiet=false}
local function draw()
    if overlay.quiet or not (gui and gui.text) then return end
    for k,l in ipairs(overlay.lines) do pcall(gui.text,4,4+14*(k-1),l.t,l.c) end
end
local MON={tick=function() end}
local function frame(b)
    joypad.set(b or {},1)
    draw()
    if not overlay.quiet then MON.tick() end
    emu.frameadvance()
end
local function idle(n) for _=1,n do frame({}) end end
local function hold(b,n) for _=1,n do frame(b) end end

local function player() return {x=r(0x06BA),y=r(0x06E2),f=r(0x0692)} end
local function enemies()
    local s={}
    for i=8,39 do
        if r(0x0622+i)==0 then
            -- 04.12. [DE-ROM, US-Decomp actor_primary.c]: Skriptzeiger 7F:E506+3*Platz (Bank 91), Basis 91:9AFF.
            local cur=(r(0x1E506+3*i)+256*r(0x1E507+3*i)-0x9AFF)%0x10000
            s[i]={x=r(0x06BA+i),y=r(0x06E2+i),f=r(0x0692+i),pat=r(0x070A+i),timer=r(0x1E3C6+i),size=r(0x1E216+i),speed=r(0x1E4DE+i),
                cur=cur,flags=r(0x0736+i),claim=r(0x1E5A6+i),
                box={r(0x1E5F6+i),r(0x1E61E+i),r(0x1E646+i),r(0x1E66E+i)},
                scratch={x=r(0x1DB4C+2*i),y=r(0x1DB4D+2*i)}}
        end
    end
    return s
end
local function rng()
    local t={}
    for k=0,54 do t[k]=r(0x0521+k) end
    return t,r(0x0559),r(0x0558)
end
local function rng_hex(t)
    local o={}
    for k=0,54 do o[#o+1]=string.format('%02X',t[k]) end
    return table.concat(o)
end
local function stairs() return r(0x1E6AB),r(0x1E6AC) end
local function min_dist(px,py,list)
    local m=99
    for _,e in pairs(list) do
        m=math.min(m,math.abs(e.x-px)+math.abs(e.y-py))
        if math.floor((e.size or 0)/2)%2==1 then m=math.min(m,math.abs(e.x+1-px)+math.abs(e.y-py)) end -- 2 breit
    end
    return m
end

-- Eine Aktion ausfuehren (echt oder in der Vorausschau - identische Eingaben).
local function do_action(a,timing)
    local p0=player()
    local t0=timing and {} or nil
    local base=timing and enemies() or nil
    local n=0
    local function watch()
        if not t0 then return end
        n=n+1
        for i,e in pairs(base) do
            local x,y,f=r(0x06BA+i),r(0x06E2+i),r(0x0692+i)
            local cur=t0[i] or {}
            if f~=(cur.lf or e.f) then cur.face_first=cur.face_first or n;cur.face_last=n end
            if x~=(cur.lx or e.x) or y~=(cur.ly or e.y) then cur.pos_first=cur.pos_first or n;cur.pos_last=n end
            cur.lx,cur.ly,cur.lf=x,y,f
            t0[i]=cur
        end
    end
    if a=='B' then
        for _=1,CFG.B_BILDER do frame({B=true});watch() end
    elseif a:sub(1,4)=='Turn' then
        -- [DE Testraum 29.11.]: R halten + Richtung = nur Blick, kein Schritt; Gegner ziehen dabei nicht.
        local d=a:sub(5)
        for _=1,3 do frame({R=true});watch() end
        local b={R=true};b[d]=true
        for _=1,6 do frame(b);watch() end
        for _=1,2 do frame({R=true});watch() end
    else
        local b={};b[a]=true
        for _=1,CFG.SCHRITT_MAX_BILDER do
            frame(b);watch()
            if r(0x06BA)~=p0.x or r(0x06E2)~=p0.y or battle() then break end
        end
    end
    local fought=battle()
    for _=1,CFG.NACHLAUF do
        if fought then break end
        frame({});watch()
        fought=battle()
    end
    local p1=player()
    return {battle=fought,moved=(p1.x~=p0.x or p1.y~=p0.y),player=p1,timing=t0}
end

local function set_fast(on)
    if not CFG.SCHNELLE_VORAUSSCHAU then return end
    overlay.quiet=on
    if client and client.invisibleemulation then pcall(client.invisibleemulation,on) end
    if emu.limitframerate then pcall(emu.limitframerate,not on) end
    if client and client.speedmode then pcall(client.speedmode,on and 6400 or CFG.TEMPO_PROZENT) end
end
if client and client.speedmode then pcall(client.speedmode,CFG.TEMPO_PROZENT) end
if event and event.onexit then
    event.onexit(function()
        if client and client.speedmode then pcall(client.speedmode,100) end
        if emu.limitframerate then pcall(emu.limitframerate,true) end
        if client and client.invisibleemulation then pcall(client.invisibleemulation,false) end
        if MON.form then pcall(forms.destroy,MON.form) end
    end)
end

local S={round=0,plan_pos=1,stand=1,stand_rounds=0,stats={ok=0,n=0},ahead={},pending={},executed={},epoch=0,
    rng_checks={ok=0,n=0},last=nil,outlook_ok=0,outlook_n=0}
-- ===================== Monitor-Fenster (nur Anzeige, keine Spieleingabe) =====================
local PATTERNS={}
do
    local f=loadfile(SCRIPT_DIR..'lufia_enemy_patterns.lua')
    if not f and package.config:sub(1,1)=='\\' then f=loadfile(legacy_path(SCRIPT_DIR..'lufia_enemy_patterns.lua')) end
    local ok,mod=pcall(function() return f and f() end)
    if ok and type(mod)=='table' and mod.patterns then PATTERNS=mod.patterns end
end
local MOTION
do
    local f=loadfile(SCRIPT_DIR..'lufia_enemy_motion.lua')
    if not f and package.config:sub(1,1)=='\\' then f=loadfile(legacy_path(SCRIPT_DIR..'lufia_enemy_motion.lua')) end
    local ok,mod=pcall(function() return f and f() end)
    if ok and type(mod)=='table' and mod.step then MOTION=mod else log('Bot-Modell lufia_enemy_motion.lua nicht geladen') end
end
-- 05.12. Gemeinsame Gegner-Skript-VM (auch fuer den Bot): lufia_enemy_vm.lua. Fehlt sie oder ist die ROM nicht
-- lesbar, laeuft der alte Weg (M.vm_run + Bot-Modell) weiter.
local VM,VMIO
do
    local g=rawget(_G,'LUFIA_ENEMY_VM')
    if type(g)=='table' and g.simulate then VM=g
    else
        local f=loadfile(SCRIPT_DIR..'lufia_enemy_vm.lua')
        if not f and package.config:sub(1,1)=='\\' then f=loadfile(legacy_path(SCRIPT_DIR..'lufia_enemy_vm.lua')) end
        local ok,mod=pcall(function() return f and f() end)
        if ok and type(mod)=='table' and mod.simulate then VM=mod end
    end
    if VM then VMIO=VM.bizhawk_io(memory) else log('Gegner-VM lufia_enemy_vm.lua nicht geladen - alter Weg') end
end
local VM_READY=nil
local function vm_world()
    if not VM then return nil end
    if VM_READY==nil then
        VM_READY=VM.rom_ok(VMIO)
        log(VM_READY and 'Gegner-VM bereit (Skripte aus der ROM lesbar)' or 'Gegner-VM: ROM-Skripte nicht lesbar - alter Weg')
    end
    if not VM_READY then return nil end
    local ok,w=pcall(VM.read_world,VMIO)
    if not ok then log('Gegner-VM: Lesen fehlgeschlagen: '..tostring(w));return nil end
    return w
end
local WALK={[0x00]=true,[0x08]=true,[0x10]=true,[0x18]=true,[0x20]=true,[0x28]=true,[0x30]=true,[0x38]=true}
local function tilebase(v)
    if v and v%2==1 and v<=0x39 then return v-1 end
    return v
end
local view={phase='Start',history={},dirty=true}
-- Stufe 2: Passierbarkeit fuer Gegnerschritte wie im Bot vereinfacht (Kantenwand-Modell, Gras/Figuren sperren,
-- Tueren NICHT nachgebaut) - Abweichungen davon zeigen sich als Modellfehler.
local function map_w() local w=r(0x05B9); return w>0 and w or 96 end
local function tile_at(x,y) local w=map_w(); if x<0 or y<0 or x>=w or y>=84 then return nil end return r(0x4000+y*w+x) end
-- occ (optional): Feld 'x,y' -> true (jetzt belegt) / false (jetzt frei), fuer Gegner, die in derselben
-- Aktion schon vorher gezogen haben [04.12. DE Lauf 220122: Minotauren/Blobs laufen in frei gewordene Felder].
local function r16(a) return r(a)+256*r(a+1) end
-- 04.12. Feldart der Kachel [US-Decomp actor_movement.c FB71]: Zellwort 7F:(Basis[05AA]+2*(y*B+x)) & 3FF,
-- dann Byte 7F:(Wort + Tabelle 7F:D03E). Breite B aus 7E:05B9 (Ahnenhoehle 96).
-- Schlaf-Test fuer Befehl 30: oberes Byte des Zellworts &30 == 30.
local function cell_dormant(x,y)
    if x<0 or y<0 or x>=map_w() or y>=84 then return false end
    local base=r16(0x1D008+r16(0x05AA))
    local hi=r(0x10000+(base+2*(y*map_w()+x)+1)%0x10000)
    return hi%0x40>=0x30
end
local function meta_class(x,y)
    if x<0 or y<0 or x>=map_w() or y>=84 then return nil end
    local base=r16(0x1D008+r16(0x05AA))
    local a=(base+2*(y*map_w()+x))%0x10000
    local cw=r16(0x10000+a)%0x400
    return r(0x10000+(r16(0x1D03E)+cw)%0x10000)
end
-- Begehbarkeit fuer Gegner wie im Spiel (M.enemy_step_ok); occ wie oben, Maxims Feld gesperrt.
-- Aufruf pass(x,y,nx,ny[,span,box]); teleport=true: nur Attributbits (Teleport-Lauf).
local function enemy_pass(px,py,occ,teleport)
    local function cell(cx,cy)
        local v=tile_at(cx,cy)
        if not v then return nil end
        local o=occ and occ[cx..','..cy]
        if o==true and v%2==0 then v=v+1 elseif o==false and v%2==1 then v=v-1 end
        if cx==px and cy==py and v%2==0 then v=v+1 end
        return v
    end
    return function(x,y,nx,ny,span,box)
        return M.enemy_step_ok(cell,meta_class,x,y,nx,ny,span,box,teleport)
    end
end
M._meta_class=meta_class
-- Maxims eigener Schritt (vereinfacht wie bisher; Maxim darf in Tueren/Eingaenge).
local function player_pass(px,py,occ)
    return function(x,y,nx,ny)
        local v=tile_at(nx,ny)
        local o=occ and occ[nx..','..ny]
        if not v or o==true then return false end
        if v%2==1 and o~=false then return false end          -- Figur darauf
        local b=tilebase(v)
        if not WALK[b] or b%0x10==8 then return false end     -- Wand oder Gras
        if nx==px and ny==py then return false end
        local a=tilebase(tile_at(x,y) or 0)
        if ny<y and a%0x20>=0x10 then return false end
        if ny>y and b%0x20>=0x10 then return false end
        if nx<x and a>=0x20 then return false end
        if nx>x and b>=0x20 then return false end
        return true
    end
end
local DIR_CODE={Up=4,Down=0,Left=2,Right=6}
-- 04.12. Gegner-Skripte aus der ROM (Bank 91, LoROM). Nur gelesen, nichts gespeichert.
local ROM_CACHE={}
local ROM_OK=nil
local function rom_script(off)
    local v=ROM_CACHE[off]
    if v then return v end
    local a=M.SCRIPT_BASE+off
    local ok,b=pcall(memory.read_u8,0x11*0x8000+(a-0x8000),'CARTROM')
    if not ok then ok,b=pcall(memory.read_u8,0x910000+a,'System Bus') end
    if not ok then error('ROM nicht lesbar') end
    ROM_CACHE[off]=b
    return b
end
local function vm_ready()
    if ROM_OK==nil then ROM_OK=pcall(rom_script,0x00C0) and rom_script(0x00C0)==0x30 end
    return ROM_OK
end
local function vm_ctx(list,p_after,pass,tpass)
    return {rb=rom_script,mx=p_after.x,my=p_after.y,pass=tpass or pass,dormant=cell_dormant,
        box=function(i) return list[i] and list[i].box end,
        scratch=function(i) return list[i] and list[i].scratch end}
end
-- Bot-Modell fuer Aktion a; p_after = Maxims Feld danach. Liefert slot -> Ausgaenge (sortiert).
local VEC_OF={[0]={0,1},[2]={-1,0},[4]={0,-1},[6]={1,0}}
-- 04.12. Ein Gegner nach Skript-Ereignis ev aufloesen; occ fortschreiben.
local function vm_resolve(e,ev,p_after,pass,occ)
    local k=ev.kind
    local function move(x0,y0,x1,y1)
        if x0~=0 or y0~=0 then occ[x0..','..y0]=false end
        if x1~=0 or y1~=0 then occ[x1..','..y1]=true end
    end
    if k=='step' and ev.appear then
        -- [DE Lauf 220122, 13/13]: Nachtgeist zieht nach dem Wiedererscheinen noch eine Richtung, bleibt aber stehen.
        move(e.x,e.y,0,0)
        return {{x=ev.appear.x,y=ev.appear.y,face=e.f,p=1}}
    elseif k=='step' or k=='zu' then
        local c=ev.face
        if k=='zu' then c=M.chase_face(e,p_after.x,p_after.y) end
        local v=c and VEC_OF[c]
        if not v then return {{x=e.x,y=e.y,face=e.f,anyf=true,p=0.5}} end
        if pass(e.x,e.y,e.x+v[1],e.y+v[2],e.size,e.box) then
            move(e.x,e.y,e.x+v[1],e.y+v[2])
            return {{x=e.x+v[1],y=e.y+v[2],face=c,p=1}}
        end
        return {{x=e.x,y=e.y,face=e.f,anyf=true,p=1}}
    elseif k=='wartet' or k=='ruht' then return {{x=e.x,y=e.y,face=e.f,p=1}}
    elseif k=='dreht' then return {{x=e.x,y=e.y,face=ev.face,p=1}}
    elseif k=='weg' then move(e.x,e.y,0,0);return {{x=0,y=0,face=e.f,anyf=true,p=1}}
    -- 04.12. [DE Schatzraum 225919 Zug 40: Minotaurus laeuft auf das Feld, auf dem der Kuerbis gerade
    -- erscheint]: Wiedererscheinen belegt das Feld in dieser Aktion noch nicht.
    elseif k=='auf' and ev.appear then move(e.x,e.y,0,0)
        return {{x=ev.appear.x,y=ev.appear.y,face=e.f,anyf=true,p=1}}
    end
    return nil   -- 'rel' (Muster 1E) und Unbekanntes: Bot-Modell
end
-- 05.12. Aktion -> Schritt fuer die gemeinsame VM (p_after = Maxims Feld danach).
local function vm_step_for(a,p_after)
    if a:sub(1,4)=='Turn' then return {kind='turn',x=p_after.x,y=p_after.y,f=VM.DIR_OF[a:sub(5)],held=0} end
    if a=='B' then return {kind='B',x=p_after.x,y=p_after.y,held=0} end
    return {kind='step',x=p_after.x,y=p_after.y,f=VM.DIR_OF[a],held=VM.HELD[a] or 0}
end
local function vm_predict(world,step)
    local w=VM.clone(world)
    local res=VM.simulate(w,step)
    return {snap=VM.snapshot(w,res),res=res,idx=w.g.idx,lost=w.g.lost,bytes=w.g.n,unsure=w.unsure,world=w}
end
local function motion_guess(e,a,p_after)
    if a:sub(1,4)=='Turn' then return M.outcomes({{x=e.x,y=e.y,face=e.f,p=1}}) end
    if not MOTION then return {} end
    local ok,res=pcall(MOTION.step,{x=e.x,y=e.y,face=e.f,pattern=e.pat,timer=e.timer},
        {px=p_after.x,py=p_after.y,step=DIR_CODE[a],pass=enemy_pass(p_after.x,p_after.y)})
    return ok and M.outcomes(res) or {}
end
local function model_predict(list,a,p_after,rt,ri,p_before,world)
    local out={}
    -- 05.12. Neuer Weg: ganze Aktion in der gemeinsamen VM (alle Gegner, Belegung, Zufall, Freilauf).
    -- Gegner ohne sichere Aussage (unbekannter Befehl, Zufall danach verloren): Bot-Modell als Notloesung.
    -- Nur die Lage ist unsicher (Raumwechsel / Schritt gegen Wand): VM-Ergebnis mit p=0.5 (= "unsicher").
    if world and VM then
        local ok,v=pcall(vm_predict,world,vm_step_for(a,p_after))
        if ok then
            for i,e in pairs(list) do
                local s=v.snap[i]
                local we=VM.find(v.world,i)
                if s and we and not we.unsure then
                    out[i]=M.outcomes({{x=s.x,y=s.y,face=s.f,anyf=s.fany,p=s.unsure and 0.5 or 1}})
                else out[i]=motion_guess(e,a,p_after) end
            end
            out._vm=v
            return out
        end
        log('Gegner-VM Fehler: '..tostring(v))
    end
    if not MOTION then return out end
    local occ={}
    -- Maxim zieht zuerst: sein altes Feld ist fuer die Gegner frei, das neue belegt.
    if p_before and (p_before.x~=p_after.x or p_before.y~=p_after.y) then occ[p_before.x..','..p_before.y]=false end
    local pass=enemy_pass(p_after.x,p_after.y,occ)
    -- Zufallsrichtung fuer Muster 0B (nur wenn Tabelle mitgegeben; Drehen mit R zieht keinen Zufall)
    local plan={}
    local vplan=nil
    if rt and ri and a:sub(1,4)~='Turn' then
        if vm_ready() then
            -- 04.12. Gegner der Reihe nach: Skript laufen lassen und sofort aufloesen (Belegung fuer die naechsten).
            local ok,res=pcall(function()
                local ctx=vm_ctx(list,p_after,pass,enemy_pass(p_after.x,p_after.y,occ,true))
                local g=M.rng_new(rt,ri)
                local keys={}
                for i in pairs(list) do keys[#keys+1]=i end
                table.sort(keys)
                local vp={};local broken=false
                for _,i in ipairs(keys) do
                    local s0=list[i]
                    if s0.cur then
                        local e={slot=i,cur=s0.cur,timer=s0.timer or 0,x=s0.x,y=s0.y,f=s0.f,flags=s0.flags,speed=s0.speed}
                        local ev=M.vm_run(e,g,ctx)
                        if ev.kind=='unbekannt' or ev.kind=='schleife' then broken=true end
                        ev.unsure=broken and ev.kind~='ruht' and ev.kind~='wartet'
                        if not ev.unsure then ev.res=vm_resolve(s0,ev,p_after,pass,occ) end
                        if ev.res and M.vm_fast(e,ev) then
                            -- zweiter Lauf vom neuen Feld; Umschaltbyte wechselt nach jedem Schritt zu Maxim
                            local t=ev.res[1]
                            local s1={x=t.x,y=t.y,f=t.face,size=s0.size,box=s0.box,
                                claim=ev.kind=='zu' and ((s0.claim or 0)==0 and 255 or 0) or s0.claim}
                            e.x,e.y,e.f=t.x,t.y,t.face
                            local ev2=M.vm_run(e,g,ctx)
                            if ev2.kind=='unbekannt' or ev2.kind=='schleife' then broken=true;ev.res=nil;ev.unsure=true
                            else ev.res=vm_resolve(s1,ev2,p_after,pass,occ) or ev.res end
                        end
                        vp[i]=ev
                    end
                end
                return vp
            end)
            if ok then vplan=res end
        end
        if not vplan then
            plan=M.rng_plan(list,rt,ri,function(_,e)
                return math.max(math.abs(e.x-p_after.x),math.abs(e.y-p_after.y))<=CFG.NAH end,p_after.x,p_after.y)
        end
    end
    for i,e in pairs(list) do
        local ok,res
        if a:sub(1,4)=='Turn' then ok,res=true,{{x=e.x,y=e.y,face=e.f,p=1}}   -- [DE 29.11.]: Drehen bewegt keinen Gegner
        else ok,res=pcall(MOTION.step,{x=e.x,y=e.y,face=e.f,pattern=e.pat,timer=e.timer},
            {px=p_after.x,py=p_after.y,step=DIR_CODE[a],pass=pass}) end
        local ev=vplan and vplan[i]
        if ev and ev.res then ok,res=true,ev.res end
        local pl=plan[i]
        if pl and pl.face then
            local c=pl.face;local v=VEC_OF[c]
            if pass(e.x,e.y,e.x+v[1],e.y+v[2],e.size,e.box) then ok,res=true,{{x=e.x+v[1],y=e.y+v[2],face=c,p=1}}
            -- 04.12. Nutzer: gesperrt -> bleibt stehen sicher; Blick mal gedreht, mal nicht (Moskito-Bild
            -- zeigt ohnehin immer nach unten) -> Blick wird nicht gewertet.
            else ok,res=true,{{x=e.x,y=e.y,face=e.f,anyf=true,p=1}} end
        elseif pl and pl.stay then ok,res=true,{{x=e.x,y=e.y,face=e.f,p=1}}
        end
        out[i]=ok and M.outcomes(res) or {}
    end
    return out
end
local function near(e,p) return math.max(math.abs(e.x-p.x),math.abs(e.y-p.y))<=CFG.NAH end
S.model={}      -- Muster -> {n,sr,sf,ur,uf}
S.model_all={n=0,sr=0,sf=0,ur=0,uf=0}
S.mk={}          -- Horizont k -> {n,sr,sf,ur,uf} (Zugfolge des Bot-Modells)
S.mpending={}    -- festgeschriebene Modell-Vorhersagen, die noch faellig werden
-- 04.12. [Nutzer-Plan]: Bot liest Lage/Muster, sagt die Zugfolge +1..+H voraus ("bleibt, bleibt, rechts"),
-- dann wird je faelliger Aktion verglichen. Kette = jeweils wahrscheinlichster Ausgang; p_kette = Produkt.
local function model_chain(list,frames)
    local chains={}
    if not MOTION then return chains end
    for i,e in pairs(list) do
        local es={x=e.x,y=e.y,face=e.f,pattern=e.pat,timer=e.timer}
        local cum=1
        local ch={}
        for k=1,CFG.HORIZONT do
            local fr=frames[k]
            if not fr or fr.battle then break end
            local ok,res
            if fr.action:sub(1,4)=='Turn' then ok,res=true,{{x=es.x,y=es.y,face=es.face,p=1}}
            else ok,res=pcall(MOTION.step,es,{px=fr.player.x,py=fr.player.y,step=DIR_CODE[fr.action],
                pass=enemy_pass(fr.player.x,fr.player.y)}) end
            local outs=ok and M.outcomes(res) or {}
            local top=outs[1]
            if not top then break end
            cum=cum*top.p
            ch[k]={top=top,p=top.p,cum=cum,action=fr.action,from={x=es.x,y=es.y,f=es.face}}
            local nt=fr.action:sub(1,4)=='Turn' and es.timer or (MOTION.next_timer and MOTION.next_timer(e.pat,es.timer) or nil)
            es={x=top.x,y=top.y,face=top.f,pattern=e.pat,timer=nt}
        end
        chains[i]=ch
    end
    return chains
end
local TRACK_WORD={['.']='-',t='dreht',U='hoch',D='runter',L='links',R='rechts',x='weg',j='Sprung',['!']='KAMPF'}
local ACT_SHORT={B='Schlag',Up='hoch',Down='runter',Left='links',Right='rechts',TurnUp='Blick hoch',TurnDown='Blick runter',
    TurnLeft='Blick links',TurnRight='Blick rechts'}

local function mon_init()
    if not CFG.MONITOR or not (forms and forms.newform and forms.pictureBox and forms.drawText) then return end
    local ok,err=pcall(function()
        local C={}
        local function color(name,r_,g,b)
            local okc,c=pcall(forms.createcolor,r_,g,b,255)
            C[name]=okc and c or (0xFF000000+r_*65536+g*256+b)
        end
        color('bg',250,250,252);color('ink',20,24,31);color('muted',96,104,116);color('line',200,206,214)
        color('card',255,255,255);color('head',22,48,92);color('white',255,255,255)
        color('good',30,120,48);color('goodbg',220,242,224);color('bad',176,32,32);color('badbg',250,224,224)
        color('wall',70,74,84);color('floor',236,238,242);color('grass',206,232,196);color('void',40,42,48)
        color('maxim',22,92,170);color('enemy',190,40,40);color('far',150,150,158);color('pred',230,140,0)
        color('pred2',225,190,40);color('warn',176,84,0);color('warnbg',255,240,214);color('stairs',150,104,0);color('track',226,230,236);color('wait',22,92,170)
        local okc,clear=pcall(forms.createcolor,0,0,0,0)
        C.clear=okc and clear or 0x00000000
        MON.C=C
        local simple=CFG.ANSICHT=='einfach'
        MON.form=forms.newform(simple and 900 or 1080,simple and 660 or 760,'Lufia II - Gegnervorhersage',function() MON.closed=true end)
        MON.canvas=forms.pictureBox(MON.form,8,8,simple and 868 or 1048,simple and 612 or 712)
        pcall(forms.setDefaultTextBackground,MON.canvas,C.clear)
    end)
    if not ok then log('Monitor nicht verfuegbar: '..tostring(err));MON.form=nil end
end

local function ascii(t)
    t=tostring(t or '')
    return (t:gsub('\195\164','ae'):gsub('\195\182','oe'):gsub('\195\188','ue'):gsub('\195\159','ss')
        :gsub('\195\132','Ae'):gsub('\195\150','Oe'):gsub('\195\156','Ue'):gsub('\226\137\164','<='):gsub('[\128-\255]','?'))
end
local function mon_render()
    if not MON.form or MON.closed then return end
    local C,cv=MON.C,MON.canvas
    local function text(x,y,msg,col,size,style)
        forms.drawText(cv,x,y,ascii(msg),col or C.ink,C.clear,size or 11,'Segoe UI',style or 'Regular')
    end
    local function rect(x,y,w,h,fill,line) forms.drawRectangle(cv,x,y,w,h,line or fill,fill) end
    local function frect(x,y,w,h,line) forms.drawRectangle(cv,x,y,w,h,line) end
    local function ln(x1,y1,x2,y2,col) forms.drawLine(cv,x1,y1,x2,y2,col) end
    local function pct(p) return math.floor(100*(p or 0)+0.5) end
    forms.clear(cv,C.bg)
    -- Kopf: die eigentliche Frage
    local A=S.model_all
    rect(0,0,1048,50,C.head)
    text(14,4,'Kann der Bot die Gegner vorhersagen?',C.white,16,'Bold')
    local parts={}
    for k=1,CFG.HORIZONT do
        local st=S.mk[k]
        if st then parts[#parts+1]=string.format('+%d: %d sicher richtig, %d sicher FALSCH, %d unsicher',k,st.sr,st.sf,st.ur+st.uf) end
    end
    text(14,28,#parts>0 and table.concat(parts,'   |   ') or 'Bot-Modell: noch keine faelligen Vorhersagen',C.white,9,'Bold')
    text(700,6,string.format('Kontrolle Vorausschau: %d/%d',S.stats.ok,S.stats.n),C.white,10)
    text(880,6,string.format('F%d  Runde %d',CFG.SLOTS[S.stand] or 0,S.round),C.white,10)
    local frames=view.frames
    -- Karte
    local RX,RY=CFG.KARTE_RADIUS_X,CFG.KARTE_RADIUS_Y
    local CS=20
    local MX,MY=12,58
    local p=frames and frames[0] and frames[0].player or player()
    local function cell(x,y) return MX+(x-p.x+RX)*CS,MY+(y-p.y+RY)*CS end
    local function inside(x,y) return math.abs(x-p.x)<=RX and math.abs(y-p.y)<=RY end
    local gx,gy=stairs()
    for yy=p.y-RY,p.y+RY do
        for xx=p.x-RX,p.x+RX do
            local cx,cy=cell(xx,yy)
            local v=tile_at(xx,yy)
            if not v then rect(cx,cy,CS,CS,C.void)
            else
                local b=tilebase(v)
                if not WALK[b] then rect(cx,cy,CS,CS,C.wall,C.wall)
                else
                    rect(cx,cy,CS,CS,b%0x10==8 and C.grass or C.floor,C.line)
                    if b%0x20>=0x10 then rect(cx,cy,CS,3,C.wall) end
                    if b>=0x20 then rect(cx,cy,3,CS,C.wall) end
                end
                if xx==gx and yy==gy then rect(cx+3,cy+3,CS-6,CS-6,C.stairs);text(cx+5,cy+2,'T',C.white,8,'Bold') end
            end
        end
    end
    -- Vorhersage des Bot-Modells fuer +1 (orange = sicher, gelb = unsicher), letzte Abweichung rot
    if view.model then
        for i,outs in pairs(view.model) do
            local o=outs[1]
            local e=frames and frames[0].enemies[i]
            if o and e and (o.x~=e.x or o.y~=e.y or o.f~=e.f) and inside(o.x,o.y) then
                local cx,cy=cell(o.x,o.y)
                local col=o.p>=M.SICHER and C.pred or C.pred2
                frect(cx+1,cy+1,CS-3,CS-3,col);frect(cx+2,cy+2,CS-5,CS-5,col)
                if inside(e.x,e.y) then local ax,ay=cell(e.x,e.y);ln(ax+CS/2,ay+CS/2,cx+CS/2,cy+CS/2,col) end
            end
        end
    end
    for _,lm in pairs(S.last_model or {}) do
        if lm.near and not lm.ev.right and lm.ev.top and inside(lm.ev.top.x,lm.ev.top.y) then
            local cx,cy=cell(lm.ev.top.x,lm.ev.top.y)
            ln(cx+2,cy+2,cx+CS-3,cy+CS-3,C.bad);ln(cx+CS-3,cy+2,cx+2,cy+CS-3,C.bad)
        end
    end
    local now=frames and frames[0] and frames[0].enemies or enemies()
    local VEC4={[0]={0,1},[2]={-1,0},[4]={0,-1},[6]={1,0}}
    for i,e in pairs(now) do
        if inside(e.x,e.y) then
            local cx,cy=cell(e.x,e.y)
            local w=(math.floor((e.size or 0)/2)%2==1) and 2*CS or CS
            rect(cx+2,cy+2,w-4,CS-4,C.enemy)
            text(cx+3,cy+2,tostring(i),C.white,8,'Bold')
            local d=VEC4[e.f]
            if d then ln(cx+CS/2,cy+CS/2,cx+CS/2+d[1]*CS/2,cy+CS/2+d[2]*CS/2,C.ink) end
        end
    end
    do
        local cx,cy=cell(p.x,p.y)
        forms.drawEllipse(cv,cx+4,cy+4,CS-8,CS-8,C.maxim,C.maxim)
    end
    local LY=MY+(2*RY+1)*CS+2
    text(MX,LY,'Rot = Gegner (Zahl = Platz, Strich = Blick)   blau = Maxim   T = Treppe',C.muted,8)
    text(MX,LY+14,'Orange = Bot-Modell sicher (+1)   gelb = unsicher   rotes X = Modell lag falsch',C.muted,8)
    -- je Muster
    local TY=LY+34
    rect(MX,TY,420,150,C.card,C.line)
    text(MX+8,TY+3,'JE GEGNERMUSTER (Bot-Modell)',C.muted,9,'Bold')
    text(MX+8,TY+20,'Muster    Faelle   sicher+richtig   sicher+FALSCH   unsicher',C.muted,9)
    local pats={}
    for pat in pairs(S.model) do pats[#pats+1]=pat end
    table.sort(pats)
    for k,pat in ipairs(pats) do
        if k>6 then break end
        local st=S.model[pat]
        local y=TY+20+k*18
        text(MX+8,y,string.format('%02X',pat),C.ink,10,'Bold')
        text(MX+76,y,tostring(st.n),C.ink,10)
        text(MX+140,y,tostring(st.sr),C.good,10,'Bold')
        text(MX+250,y,tostring(st.sf),st.sf>0 and C.bad or C.muted,10,'Bold')
        text(MX+350,y,tostring(st.ur+st.uf),(st.ur+st.uf)>0 and C.warn or C.muted,10,'Bold')
    end
    if #pats==0 then text(MX+8,TY+40,'noch keine Daten',C.muted,10) end
    -- Verlauf
    local HY=TY+158
    rect(MX,HY,420,704-HY,C.card,C.line)
    text(MX+8,HY+3,'VERLAUF (Bot-Modell gegen Ist)',C.muted,9,'Bold')
    local rows=math.floor((704-HY-22)/15)
    for k=1,math.min(#view.history,rows) do
        local h=view.history[#view.history-k+1]
        text(MX+8,HY+6+k*15,h.t,h.ok and C.good or (h.warn and C.warn or C.bad),7,h.ok and 'Regular' or 'Bold')
    end
    -- rechte Spalte: Gegnerkarten
    local X,W=446,594
    rect(X,58,W,34,C.card,C.line)
    text(X+10,64,view.phase or '',C.muted,11)
    if view.wait_total and view.wait_total>0 then
        local f=math.max(0,math.min(1,1-(view.wait_left or 0)/view.wait_total))
        rect(X+330,68,W-342,12,C.track,C.line)
        if f>0 then rect(X+330,68,math.max(2,math.floor((W-342)*f)),12,C.wait) end
    end
    local list={}
    for i,e in pairs(now) do list[#list+1]={i=i,e=e,d=math.max(math.abs(e.x-p.x),math.abs(e.y-p.y))} end
    table.sort(list,function(a,b) return a.d<b.d end)
    local shown,far=0,0
    local y=100
    for _,it in ipairs(list) do
        if it.d>8 then far=far+1
        elseif shown<2 then
            shown=shown+1
            local h=290
            rect(X,y,W,h,C.card,C.line)
            local e=it.e
            text(X+12,y+6,string.format('GEGNER Platz %d   -   Muster %02X   -   Abstand %d   -   schaut %s',it.i,e.pat or 0,it.d,NAMES[e.f] or '?'),C.head,12,'Bold')
            local rule=PATTERNS[e.pat or -1]
            text(X+12,y+26,rule and ('Regel [Community]: '..rule.rules:sub(1,95)) or 'Regel unbekannt',C.muted,8)
            -- Zugfolge des Bot-Modells
            text(X+12,y+44,'BOT-VORHERSAGE (nur Regeln, ohne Blick in die Zukunft)',C.muted,9,'Bold')
            local ch=view.chains and view.chains[it.i] or {}
            local bw=math.floor((W-24)/CFG.HORIZONT)
            for k=1,CFG.HORIZONT do
                local c=ch[k]
                local bx=X+12+(k-1)*bw
                if c then
                    local sure=c.cum>=M.SICHER
                    local sx=M.track(c.from,{x=c.top.x,y=c.top.y,f=c.top.f})
                    rect(bx,y+62,bw-6,72,sure and C.goodbg or C.warnbg,C.line)
                    text(bx+6,y+64,string.format('+%d  bei %s',k,ACT_SHORT[c.action] or c.action),C.muted,9,'Bold')
                    text(bx+6,y+82,M.short_text(sx,c.top),sx=='.' and C.ink or C.head,12,'Bold')
                    text(bx+6,y+108,sure and string.format('sicher %d %%',pct(c.cum)) or string.format('unsicher %d %%',pct(c.cum)),
                        sure and C.good or C.warn,9,'Bold')
                else rect(bx,y+62,bw-6,72,C.track,C.line) end
            end
            -- Kontrolle aus der Vorausschau (klein)
            local kt={}
            if frames then
                for k=1,CFG.HORIZONT do
                    local fr=frames[k]
                    if not fr then break end
                    local s1=fr.battle and '!' or M.track(frames[k-1].enemies[it.i],fr.enemies[it.i])
                    kt[#kt+1]='+'..k..' '..M.short_text(s1,fr.enemies[it.i])
                end
            end
            text(X+12,y+140,'Kontrolle (Emulator-Vorausschau):  '..table.concat(kt,'   '),C.muted,9)
            -- gerade faellig gewordene Vorhersagen
            text(X+12,y+162,'GERADE GEPRUEFT'..(S.last_action and (' (nach '..S.last_action..')') or '')..':',C.muted,9,'Bold')
            local due=S.due_now and S.due_now[it.i] or {}
            if #due==0 then text(X+22,y+182,'noch nichts faellig',C.muted,10) end
            local lm=S.last_model and S.last_model[it.i]
            for j,d in ipairs(due) do
                if j>4 then break end
                local yy=y+180+(j-1)*21
                local good=d.right and d.sure
                rect(X+12,yy,W-24,19,good and C.goodbg or (d.right and C.warnbg or C.badbg))
                local pred=M.short_text(M.track(d.c.from,{x=d.c.top.x,y=d.c.top.y,f=d.c.top.f}),d.c.top)
                local ist=lm and M.short_text(M.track(lm.e,d.ist),d.ist) or M.fmt_pos(d.ist)
                text(X+18,yy+1,string.format('+%d aus Runde %d:  vorhergesagt %s  |  Ist %s',d.k,d.round,pred,ist),C.ink,9)
                text(X+W-150,yy+1,good and 'RICHTIG' or (d.right and 'richtig, unsicher' or 'FALSCH'),
                    good and C.good or (d.right and C.warn or C.bad),10,'Bold')
            end
            local t=S.last_timing and S.last_timing[it.i]
            local tt='Zeitpunkt der letzten Bewegung: keine'
            if t and (t.face_first or t.pos_first) then
                tt=string.format('Zeitpunkt nach Tastendruck: Blick Bild %s, Lage Bild %s (gelesen nach Bild %d)',
                    t.face_first and (t.face_first..'-'..t.face_last) or '-',t.pos_first and (t.pos_first..'-'..t.pos_last) or '-',
                    CFG.NACHLAUF)
            end
            text(X+12,y+268,tt,C.muted,8)
            y=y+h+8
        end
    end
    if shown==0 then text(X+12,y+10,'Kein Gegner bis Abstand 8.',C.muted,12) end
    if far>0 then text(X+12,694,string.format('%d weitere Gegner weiter als 8 Felder (werden nicht bewertet).',far),C.muted,8) end
    forms.refresh(cv)
end
-- 04.12. [Nutzer]: einfache Ansicht - "Maxims naechster Move" + je Gegner ein Satz, danach Abgleich.
local SPECIES_NAME={}
do
    local f=open_file(SCRIPT_DIR..'../Lufia_RAM_Lab/gegner_gefahr.txt','r')
    if f then
        for l in f:lines() do
            local id,name=l:match('^(%d+);[^;]*;[^;]*;[^;]*;[^;]*;[^;]*;[^;]*;[^;]*;([^\r]*)')
            if id and name and name~='' then SPECIES_NAME[tonumber(id)]=name:gsub('%(','oe') end
        end
        f:close()
    end
end
local function group_name(slot)
    local actor=r(0x05FA+slot)
    local names,seen={},{}
    if actor>=0x50 and actor<0x70 then
        for j=0,5 do
            local id=r(0x1F756+10*(actor-0x50)+j)
            if id~=0xFF and id<=223 and not seen[id] then
                seen[id]=true
                names[#names+1]=SPECIES_NAME[id] or ('Art '..id)
            end
        end
    end
    return #names>0 and table.concat(names,'/') or ('Platz '..slot)
end
local function enemy_label(i,e,p)
    return M.where(e.x-p.x,e.y-p.y)..' '..group_name(i)
end
local function mon_render_simple()
    if not MON.form or MON.closed then return end
    local C,cv=MON.C,MON.canvas
    local function text(x,y,msg,col,size,style)
        forms.drawText(cv,x,y,ascii(msg),col or C.ink,C.clear,size or 11,'Segoe UI',style or 'Regular')
    end
    local function rect(x,y,w,h,fill,line) forms.drawRectangle(cv,x,y,w,h,line or fill,fill) end
    local function pct(p) return math.floor(100*(p or 0)+0.5) end
    local WW=868
    forms.clear(cv,C.bg)
    rect(0,0,WW,44,C.head)
    text(14,8,string.format('Gegnervorhersage   -   Runde %d   -   F%d',S.round,CFG.SLOTS[S.stand] or 0),C.white,15,'Bold')
    if view.paused then text(560,12,'PAUSE - weiter mit BizHawk-Pause-Taste',C.white,10,'Bold') end
    if view.stopped then
        text(14,60,view.stopped,C.bad,14,'Bold')
        forms.refresh(cv);return
    end
    local frames=view.frames
    text(14,54,'Maxims naechster Move:',C.muted,12)
    text(14,72,view.next_action and (ACT_NAME[view.next_action] or view.next_action) or '...',C.head,24,'Bold')
    -- Vorhersage
    local y=122
    rect(8,y,WW-16,250,C.card,C.line)
    text(18,y+6,'SO BEWEGEN SICH DIE GEGNER (Vorhersage des Bots, nur aus seinen Regeln)',C.muted,10,'Bold')
    if frames then
        local p=frames[0].player
        local list={}
        for i,e in pairs(frames[0].enemies) do
            if near(e,p) then list[#list+1]={i=i,e=e,d=math.abs(e.x-p.x)+math.abs(e.y-p.y)} end
        end
        table.sort(list,function(a,b) return a.d<b.d end)
        if #list==0 then text(18,y+34,'Kein Gegner in der Naehe.',C.muted,13) end
        for n,it in ipairs(list) do
            if n>5 then break end
            local yy=y+28+(n-1)*44
            local outs=view.model and view.model[it.i] or {}
            local sm=M.summary(outs,it.e)
            local sure=sm.p>=M.SICHER and sm.kind~='move_unknown'
            text(18,yy,enemy_label(it.i,it.e,p)..':',C.ink,15,'Bold')
            text(330,yy,sm.text,C.head,sm.kind=='move_unknown' and 12 or 15,'Bold')
            text(700,yy+2,sm.kind=='none' and '' or (sure and 'Bot ist sicher' or string.format('Bot unsicher (%d %%)',pct(sm.p))),
                sure and C.good or C.warn,10,'Bold')
            local ctrl=frames[1] and (frames[1].battle and '!' or M.track(it.e,frames[1].enemies[it.i]))
            text(330,yy+22,string.format('Platz %d, Muster %02X   |   Kontrolle (Emulator): %s',it.i,it.e.pat or 0,
                ctrl and M.simple_text(ctrl,frames[1].enemies[it.i]) or '-'),C.muted,8)
        end
    else text(18,y+34,'(rechne ...)',C.muted,13) end
    -- letzter Move
    y=380
    rect(8,y,WW-16,190,C.card,C.line)
    text(18,y+6,'LETZTER MOVE'..(S.last_action and (': '..S.last_action) or '')..'  -  SO WAR ES',C.muted,10,'Bold')
    for n,row in ipairs(S.last_rows or {}) do
        if n>5 then break end
        local yy=y+28+(n-1)*30
        local good=row.right
        rect(14,yy-2,WW-28,26,good and (row.sure and C.goodbg or C.warnbg) or (row.part and C.warnbg or C.badbg))
        text(20,yy+2,row.label..':',C.ink,11,'Bold')
        text(240,yy+2,'vorhergesagt: '..row.pred,C.ink,row.pred:len()>28 and 9 or 11)
        text(540,yy+2,'tatsaechlich: '..row.ist,C.ink,11)
        text(WW-110,yy+2,good and 'RICHTIG' or (row.part and 'TEILS' or 'FALSCH'),good and C.good or (row.part and C.warn or C.bad),12,'Bold')
    end
    if not S.last_rows then text(18,y+30,'noch keiner',C.muted,12) end
    -- Bilanz
    local A=S.model_all
    text(14,y+196,string.format('Bisher: %d von %d Vorhersagen richtig   (sicher und richtig %d  |  sicher und FALSCH %d  |  unsicher %d)',
        A.sr+A.ur,A.n,A.sr,A.sf,A.ur+A.uf),C.ink,10,'Bold')
    forms.refresh(cv)
end
-- 04.12. [Nutzer]: "einfach Maxim selbst steuern und der Bot sagt vorher". Fenster fuer den Modus 'manuell'.
local MAN={state='warten',preds=nil,rows=nil,last=nil,n=0,frame_note=''}
local MAN_ACTIONS={'Left','Right','Up','Down','B'}
local MAN_LABEL={Left='links gehst',Right='rechts gehst',Up='hoch gehst',Down='runter gehst',B='schlaegst'}
local function short_sm(sm)
    if sm.kind=='stay' then return 'bleibt stehen' end
    if sm.kind=='move_unknown' then return 'zieht - Richtung offen' end
    return sm.text
end
local function mon_render_manual()
    if not MON.form or MON.closed then return end
    local C,cv=MON.C,MON.canvas
    local function text(x,y,msg,col,size,style)
        forms.drawText(cv,x,y,ascii(msg),col or C.ink,C.clear,size or 11,'Segoe UI',style or 'Regular')
    end
    local function rect(x,y,w,h,fill,line) forms.drawRectangle(cv,x,y,w,h,line or fill,fill) end
    local function pct(p) return math.floor(100*(p or 0)+0.5) end
    local WW=868
    forms.clear(cv,C.bg)
    rect(0,0,WW,44,C.head)
    local A=S.model_all
    text(14,8,'Gegnervorhersage - du steuerst Maxim',C.white,15,'Bold')
    text(520,12,string.format('Zuege %d   |   Bot richtig %d von %d',MAN.n,A.sr+A.ur,A.n),C.white,10,'Bold')
    local st=MAN.state=='warten' and 'Bereit - mach deinen Zug (einmal kurz tippen)' or
        (MAN.state=='zug' and 'Dein Zug laeuft ...' or (MAN.state=='kampf' and 'Kampf - Vorhersage pausiert' or MAN.state))
    text(14,52,st,MAN.state=='warten' and C.good or C.muted,13,'Bold')
    -- Tabelle: je moeglichem Zug, was jeder Gegner tut
    local P=MAN.preds
    local y=80
    rect(8,y,WW-16,250,C.card,C.line)
    text(18,y+6,'WAS DIE GEGNER TUN WERDEN - je nachdem, was du machst (Bot-Modell, nur Regeln)',C.muted,10,'Bold')
    if P and #P.list>0 then
        local cols=math.min(#P.list,3)
        local cw=math.floor((WW-200)/cols)
        for c=1,cols do
            local it=P.list[c]
            text(190+(c-1)*cw,y+28,it.label,C.ink,11,'Bold')
            text(190+(c-1)*cw,y+46,string.format('Platz %d, Muster %02X',it.i,it.e.pat or 0),C.muted,8)
        end
        for r_,a in ipairs(MAN_ACTIONS) do
            local yy=y+66+(r_-1)*34
            rect(14,yy-2,WW-28,30,r_%2==0 and C.track or C.card)
            text(20,yy+4,'Wenn du '..MAN_LABEL[a]..':',C.ink,11,'Bold')
            for c=1,cols do
                local it=P.list[c]
                local sm=P.by_action[a][it.i]
                local sure=sm.p>=M.SICHER and sm.kind~='move_unknown'
                text(190+(c-1)*cw,yy+2,short_sm(sm),sure and C.good or C.warn,11,'Bold')
                text(190+(c-1)*cw,yy+18,sure and 'sicher' or string.format('unsicher (%d %%)',pct(sm.p)),C.muted,7)
            end
        end
    else text(18,y+34,P and 'Kein Gegner in der Naehe.' or 'warte auf ruhiges Feld ...',C.muted,12) end
    -- letzter Zug
    y=340
    rect(8,y,WW-16,200,C.card,C.line)
    text(18,y+6,'DEIN LETZTER ZUG'..(MAN.last and (': '..MAN.last) or '')..'  -  SO WAR ES',C.muted,10,'Bold')
    for n,row in ipairs(MAN.rows or {}) do
        if n>5 then break end
        local yy=y+28+(n-1)*30
        local good=row.right
        rect(14,yy-2,WW-28,26,good and (row.sure and C.goodbg or C.warnbg) or (row.part and C.warnbg or C.badbg))
        text(20,yy+2,row.label..':',C.ink,11,'Bold')
        text(240,yy+2,'vorhergesagt: '..row.pred,C.ink,row.pred:len()>28 and 9 or 11)
        text(540,yy+2,'tatsaechlich: '..row.ist,C.ink,11)
        text(WW-110,yy+2,good and 'RICHTIG' or (row.part and 'TEILS' or 'FALSCH'),good and C.good or (row.part and C.warn or C.bad),12,'Bold')
    end
    if MAN.note then text(18,y+178,MAN.note,C.muted,9) end
    if not MAN.rows and not MAN.note then text(18,y+30,'noch keiner',C.muted,12) end
    text(14,552,'Wertung: RICHTIG = Bot lag richtig  |  TEILS = Zug richtig erkannt, Richtung war offen  |  FALSCH = Bot lag daneben',C.muted,9)
    text(14,570,'Mehrere Schritte am Stueck, Kaempfe und Neuladen werden nicht gewertet. Gelesen wird, wenn 40 Bilder lang alles ruhig ist.',C.muted,9)
    -- 05.12. Rueckblick: Trefferquote der Vorausschau ueber k Zuege (VM, ohne Nachsehen)
    local vm_txt=VM_READY and 'VM aktiv' or (VM and 'VM wartet' or 'VM fehlt - alter Weg')
    text(14,588,'Rueckblick (VM sagt k Zuege voraus): '..(MAN.rb_line or 'noch keine Kette')..
        (MAN.rb_break and ('   [Kette neu: '..MAN.rb_break..']') or '')..'   |   '..vm_txt,C.ink,9,'Bold')
    forms.refresh(cv)
end
MON.render=function() local ok,err=pcall(CFG.MODUS=='manuell' and mon_render_manual or (CFG.ANSICHT=='einfach' and mon_render_simple or mon_render));if not ok then log('Monitor: '..tostring(err));MON.form=nil end end
MON.n=0
MON.tick=function()
    if not MON.form then return end
    MON.n=MON.n+1
    if view.dirty or (CFG.MODUS~='manuell' and MON.n%CFG.MONITOR_ALLE_BILDER==0) then view.dirty=false;MON.render() end
end
mon_init()


if CFG.ZUFALLS_FOLGE then
    pcall(function() math.randomseed(os.time()) end)
    local dirs={'Up','Down','Left','Right'}
    local seq={}
    for k=1,CFG.ZUFALLS_LAENGE do seq[k]=math.random()<0.5 and 'B' or dirs[math.random(1,4)] end
    CFG.AKTIONEN=seq
    log('Zufallsfolge: '..table.concat(seq,',',1,math.min(20,#seq))..' ...')
end
local function action_at(pos) return CFG.AKTIONEN[((pos-1)%#CFG.AKTIONEN)+1] end

-- Stufe 1: Vorausschau ueber die naechsten HORIZONT Aktionen ab plan_pos.
local function lookahead(pos)
    local id=memorysavestate.savecorestate()
    set_fast(true)
    local frames={[0]={enemies=enemies(),player=player()}}
    local ok,err=pcall(function()
        for k=1,CFG.HORIZONT do
            local a=action_at(pos+k-1)
            idle(CFG.WARTEN)
            local res=do_action(a)
            local gx,gy=stairs()
            frames[k]={action=a,enemies=res.battle and frames[k-1].enemies or enemies(),player=res.player,
                battle=res.battle,moved=res.moved,on_stairs=(res.player.x==gx and res.player.y==gy)}
            if res.battle or frames[k].on_stairs then break end
        end
    end)
    memorysavestate.loadcorestate(id)
    memorysavestate.removestate(id)
    set_fast(false)
    if not ok then log('Vorausschau-Fehler: '..tostring(err)) end
    return frames
end
-- Ist Aktion +1 sicher? (kein Kampf, keine Treppe, danach kein Gegner direkt daneben)
local function safe(frames)
    local f=frames[1]
    if not f or f.battle or f.on_stairs then return false,f and (f.battle and 'kampf' or 'treppe') or 'fehler' end
    if min_dist(f.player.x,f.player.y,f.enemies)<CFG.MIN_ABSTAND then return false,'gegner_daneben' end
    return true
end

local function load_stand()
    local slot=CFG.SLOTS[S.stand]
    log('Lade Schnellspeicher '..slot)
    view.phase='Lade Speicherstand F'..slot;view.frames=nil;view.wait_total=nil;view.dirty=true
    savestate.loadslot(slot)
    local good=0
    for _=1,600 do
        frame({})
        if field_ready() then good=good+1 else good=0 end
        if good>=CFG.BEREIT_BILDER then break end
    end
    S.epoch=S.epoch+1
    S.pending={};S.executed={};S.stand_rounds=0
end

local stamp=os.date('%Y%m%d_%H%M%S')
local csv_path=OUT_DIR..'vorhersage_'..stamp..'.csv'
local csv={write=function() end,flush=function() end}
if CFG.MODUS~='manuell' then
csv=assert(open_file(csv_path,'w'))
csv:write(table.concat({'zeit','runde','bild','stand','aktion','plan_pos','uebersprungen','maxim_vorher','maxim_nachher',
    'maxim_bewegt','kampf','rng_zeiger_vorher','rng_zeiger_nachher','rng_gezogen','rng_neufuellung','rng_neufuellung_passt',
    'rng_tabelle_vorher','gegner_vorher','gegner_nachher','aenderung_in_wartezeit','vorhersage_plus1','ergebnis',
    'abweichungen','ausblick','ausblick_pruefung','stufe2_botmodell','zeitpunkt_bilder','modell_zugfolge_geprueft'},';')..'\n')
csv:flush()
log('Protokoll: '..csv_path)
end

local function color(ok) return ok and 0xFF60FF60 or 0xFFFF6060 end
local function build_overlay(frames,next_a,last)
    local L={}
    local function add(t,c) L[#L+1]={t=t,c=c} end
    add(string.format('Gegnervorhersage | Runde %d | F%d | naechste Aktion: %s',S.round,CFG.SLOTS[S.stand],
        ACT_NAME[next_a] or next_a),0xFFFFFFFF)
    if last then
        if last.ok then add(string.format('Letzte Aktion (%s): Vorhersage stimmt (%d Gegner)',last.action,last.n),color(true))
        else
            add(string.format('Letzte Aktion (%s): Vorhersage stimmt NICHT',last.action),color(false))
            for k,d in ipairs(last.diffs) do
                if k>4 then break end
                add(string.format('  Platz %d: Soll %s | Ist %s',d.slot,M.fmt_pos(d.soll),M.fmt_pos(d.ist)),color(false))
            end
        end
    end
    add('Naechste Vorhersage (Stufe 1, Vorausschau):',0xFFFFFF80)
    local p=frames[0].player
    local keys={}
    for i in pairs(frames[0].enemies) do keys[#keys+1]=i end
    table.sort(keys)
    for _,i in ipairs(keys) do
        local e=frames[0].enemies[i]
        local txt,spur=M.describe(i,frames,CFG.HORIZONT)
        add(string.format('  Platz %d M%02X (%+d|%+d) %s: %s  [%s]',i,e.pat,e.x-p.x,e.y-p.y,NAMES[e.f] or '?',txt,spur),
            0xFFFFFFFF)
    end
    if #keys==0 then add('  keine Feldgegner aktiv',0xFFFFFFFF) end
    add('Stufe 2 (Modell): unbekannt',0xFFA0A0A0)
    local _,idx=rng()
    add(string.format('Zufall: Zeiger %d | Treffer +1: %d/%d | Neufuellung geprueft: %d/%d',idx,S.stats.ok,S.stats.n,
        S.rng_checks.ok,S.rng_checks.n),0xFFA0A0A0)
    overlay.lines=L
end

local function round()
    if #CFG.SLOTS>1 and CFG.RUNDEN_JE_STAND>0 and S.stand_rounds>=CFG.RUNDEN_JE_STAND then
        S.stand=S.stand%#CFG.SLOTS+1;load_stand()
    end
    -- sichere naechste Aktion suchen (Vorausschau sagt Kampf/Treppe/Nachbarfeld vorher -> ueberspringen)
    local frames,skipped
    if CFG.FESTE_FOLGE then
        frames=lookahead(S.plan_pos)
        local f1=frames[1]
        if not f1 or f1.battle or f1.on_stairs then
            local why=not f1 and 'Vorausschau fehlgeschlagen' or (f1.battle and 'loest einen KAMPF aus' or 'fuehrt auf die Treppe')
            view.stopped=string.format('Angehalten: Maxims naechster Move (%s) %s. Stand bitte neu laden.',
                ACT_NAME[action_at(S.plan_pos)] or action_at(S.plan_pos),why)
            log(view.stopped);view.dirty=true;MON.render()
            overlay.lines={{t=view.stopped,c=0xFFFF6060}}
            while true do frame({}) end
        end
    end
    for _=1,(CFG.FESTE_FOLGE and 0 or math.min(#CFG.AKTIONEN,8)) do
        frames=lookahead(S.plan_pos)
        local ok,why=safe(frames)
        if ok then break end
        skipped=(skipped and skipped..',' or '')..action_at(S.plan_pos)..':'..why
        S.plan_pos=S.plan_pos+1
        frames=nil
    end
    if not frames then
        log('Keine sichere Aktion -> Stand neu laden')
        load_stand()
        return
    end
    S.round=S.round+1;S.stand_rounds=S.stand_rounds+1
    local a=action_at(S.plan_pos)
    build_overlay(frames,a,S.last)
    if MON.form then
        -- Im Spielbild nur: naechste Aktion + naechster Zug des naechsten Gegners
        local best,bd
        for i,e in pairs(frames[0].enemies) do
            local d=math.max(math.abs(e.x-frames[0].player.x),math.abs(e.y-frames[0].player.y))
            if not bd or d<bd then best,bd=i,d end
        end
        overlay.lines={overlay.lines[1]}
        S.overlay_best=best
    end
    view.frames=frames;view.phase='Maxim gleich: '..(ACT_NAME[a] or a);view.dirty=true
    -- Stufe 2: was das Bot-Modell (ohne Vorausschau) fuer diese Aktion erwartet
    local rt0,ri0=rng()
    local model=model_predict(frames[0].enemies,a,frames[1].player,rt0,ri0,frames[0].player)
    view.model=model
    local chains=model_chain(frames[0].enemies,frames)
    view.chains=chains
    for i,ch in pairs(chains) do
        for k,c in pairs(ch) do
            local seq={}
            for j=1,k do seq[j]=frames[j].action end
            S.mpending[#S.mpending+1]={due=#S.executed+k,base=#S.executed,seq=seq,slot=i,k=k,c=c,round=S.round,
                near=near(frames[0].enemies[i],frames[0].player)}
        end
    end
    if MON.form and S.overlay_best and model[S.overlay_best] then
        local o=model[S.overlay_best][1]
        overlay.lines[2]={t=string.format('Gegner %d laut Bot-Modell: %s (%s)',S.overlay_best,
            M.outcome_text(frames[0].enemies[S.overlay_best],o),o and (o.p>=M.SICHER and 'sicher' or
            string.format('unsicher %d %%',math.floor(100*o.p+0.5))) or '-'),c=0xFFFFD060}
    end
    -- Ausblick fuer spaetere Pruefung merken (+2..: nur gueltig, wenn genau diese Aktionen folgen)
    local seq={}
    for k=1,CFG.HORIZONT do
        if not frames[k] then break end
        seq[k]=frames[k].action
        if k>=2 and not frames[k].battle then
            S.pending[#S.pending+1]={due=#S.executed+k,base=#S.executed,seq={table.unpack(seq,1,k)},enemies=frames[k].enemies,k=k}
        end
    end
    -- warten (1 s), dabei Aenderungen in der Wartezeit erfassen
    local before_wait=enemies()
    view.next_action=a
    if CFG.ANSICHT=='einfach' then
        local L={{t='Maxims naechster Move: '..(ACT_NAME[a] or a),c=0xFFFFFFFF}}
        local p=frames[0].player
        for i,e in pairs(frames[0].enemies) do
            if near(e,p) then
                L[#L+1]={t=enemy_label(i,e,p)..': '..M.summary(model[i] or {},e).text,c=0xFFFFD060}
            end
        end
        overlay.lines=L
    end
    if CFG.PAUSE_ZUM_ABGLEICH and client and client.pause then
        view.paused=true;view.dirty=true;MON.render()
        pcall(client.pause)
    end
    view.wait_total=CFG.WARTEN
    for k=1,CFG.WARTEN do view.wait_left=CFG.WARTEN-k;frame({});view.paused=false end
    view.wait_total=nil;view.phase='Jetzt: '..(ACT_NAME[a] or a)..' ...';view.dirty=true
    local e0=enemies()
    local wait_change=not select(1,M.compare(before_wait,e0))
    local p0=player()
    local t0,i0=rng()
    local f0=emu.framecount()
    local res=do_action(a,true)
    local e1=res.battle and e0 or enemies()
    local t1,i1=rng()
    S.executed[#S.executed+1]=a
    -- Vergleich +1
    local soll=frames[1].enemies
    local ok,n,diffs=M.compare(soll,e1)
    if res.battle~=(frames[1].battle==true) then ok=false end
    S.stats.n=S.stats.n+1;if ok then S.stats.ok=S.stats.ok+1 end
    -- Stufe 2 bewerten (nur Gegner bis Abstand 8 = Raum des Modells)
    local s2,last_model={},{}
    for i,e in pairs(e0) do
        local outs=model[i] or {}
        local ev=M.eval_model(outs,e1[i])
        local nah=near(e,p0)
        last_model[i]={ev=ev,outs=outs,e=e,ist=e1[i],near=nah,soll1=soll[i]}
        if nah then
            local st=S.model[e.pat] or {n=0,sr=0,sf=0,ur=0,uf=0}
            S.model[e.pat]=st
            for _,t in ipairs({st,S.model_all}) do
                t.n=t.n+1
                if ev.sure then if ev.right then t.sr=t.sr+1 else t.sf=t.sf+1 end
                else if ev.right then t.ur=t.ur+1 else t.uf=t.uf+1 end end
            end
        end
        s2[#s2+1]=string.format('%d:%s%s p=%.2f ist=%s %s%s',i,ev.top and string.format('%d,%d,%d',ev.top.x,ev.top.y,ev.top.f) or '-',
            nah and '' or '(fern)',ev.top and ev.top.p or 0,e1[i] and string.format('%d,%d,%d',e1[i].x,e1[i].y,e1[i].f) or 'weg',
            ev.right and 'richtig' or 'falsch',ev.sure and '/sicher' or '/unsicher')
    end
    local timing={}
    for i,t in pairs(res.timing or {}) do
        if t.face_first or t.pos_first then
            timing[#timing+1]=string.format('%d:blick%s lage%s',i,t.face_first and (t.face_first..'-'..t.face_last) or '-',
                t.pos_first and (t.pos_first..'-'..t.pos_last) or '-')
        end
    end
    -- Zufall pruefen
    local used,wrapped=M.rng_used(i0,i1)
    local refill_ok=''
    if i0>54 or i1>54 then refill_ok='zeiger_ausserhalb'
    elseif wrapped then
        local c=M.rng_refill(t0);local same=true
        for k=0,54 do if c[k]~=t1[k] then same=false;break end end
        refill_ok=same and 'ja' or 'nein'
        S.rng_checks.n=S.rng_checks.n+1;if same then S.rng_checks.ok=S.rng_checks.ok+1 end
    end
    -- fruehere Ausblicke, die jetzt faellig sind
    local checks={}
    local keep={}
    for _,pd in ipairs(S.pending) do
        if pd.due==#S.executed then
            local match=true
            for k,act in ipairs(pd.seq) do if S.executed[pd.base+k]~=act then match=false end end
            if match then
                local o=M.compare(pd.enemies,e1)
                checks[#checks+1]='+'..pd.k..'='..(o and 'ok' or 'falsch')
                S.outlook_n=S.outlook_n+1;if o then S.outlook_ok=S.outlook_ok+1 end
            else checks[#checks+1]='+'..pd.k..'=andere_aktionen' end
        elseif pd.due>#S.executed then keep[#keep+1]=pd end
    end
    S.pending=keep
    -- faellige Modell-Vorhersagen (Zugfolge) pruefen
    local due_now={}
    local mkeep={}
    for _,pd in ipairs(S.mpending) do
        if pd.due==#S.executed then
            local match=true
            for k,act in ipairs(pd.seq) do if S.executed[pd.base+k]~=act then match=false end end
            if match and pd.near then
                local ist=e1[pd.slot]
                local t=pd.c.top
                local right=ist~=nil and t.x==ist.x and t.y==ist.y and (t.anyf or t.f==ist.f)
                local sure=pd.c.cum>=M.SICHER
                local st=S.mk[pd.k] or {n=0,sr=0,sf=0,ur=0,uf=0}
                S.mk[pd.k]=st
                st.n=st.n+1
                if sure then if right then st.sr=st.sr+1 else st.sf=st.sf+1 end
                else if right then st.ur=st.ur+1 else st.uf=st.uf+1 end end
                due_now[pd.slot]=due_now[pd.slot] or {}
                table.insert(due_now[pd.slot],{k=pd.k,round=pd.round,c=pd.c,ist=ist,right=right,sure=sure})
            end
        elseif pd.due>#S.executed then mkeep[#mkeep+1]=pd end
    end
    S.mpending=mkeep
    for _,l in pairs(due_now) do table.sort(l,function(a,b) return a.k<b.k end) end
    S.due_now=due_now
    -- Ausblick-Text
    local outlook={}
    for i in pairs(frames[0].enemies) do
        local txt,spur=M.describe(i,frames,CFG.HORIZONT)
        outlook[#outlook+1]=i..':'..spur:gsub(' ','')
    end
    local dtxt={}
    for _,d in ipairs(diffs) do dtxt[#dtxt+1]=string.format('%d soll %s ist %s',d.slot,M.fmt_pos(d.soll),M.fmt_pos(d.ist)) end
    S.last={ok=ok,n=n,diffs=diffs,action=ACT_NAME[a] or a,
        rng=string.format('Zeiger %d -> %d, %s Byte(s) gezogen%s',i0,i1,tostring(used),
            refill_ok~='' and (', Neufuellung passt: '..refill_ok) or '')}
    local moved={}
    for _,d in ipairs(diffs) do moved[#moved+1]='Platz '..d.slot end
    local mv={}
    for i,e in pairs(e0) do
        local s1=M.track(e,e1[i])
        if s1~='.' then mv[#mv+1]=string.format('%d %s',i,TRACK_WORD[s1] or s1) end
    end
    do
        local w={}
        for i,e in pairs(e0) do
            local s1=M.track(e,e1[i])
            if s1~='.' then w[#w+1]='Platz '..i..' '..M.step_text(s1,e1[i]) end
        end
        S.last.what=#w>0 and (table.concat(w,'; ')..' - wie vorhergesagt.') or 'Kein Gegner hat sich bewegt - wie vorhergesagt.'
    end
    S.last_model=last_model;S.last_timing=res.timing;S.last_action=ACT_NAME[a] or a
    S.last_rows={}
    for i,lm in pairs(last_model) do
        if lm.near then
            local sm=M.summary(lm.outs,lm.e)
            local si=M.track(lm.e,lm.ist)
            local moved=lm.ist and (lm.ist.x~=lm.e.x or lm.ist.y~=lm.e.y)
            local right,part=lm.ev.right,false
            if sm.kind=='move_unknown' then right=false;part=moved==true end
            S.last_rows[#S.last_rows+1]={label=enemy_label(i,lm.e,p0),d=math.abs(lm.e.x-p0.x)+math.abs(lm.e.y-p0.y),
                pred=sm.text,ist=M.simple_text(si,lm.ist),right=right,part=part,sure=lm.ev.sure and sm.kind~='move_unknown'}
        end
    end
    table.sort(S.last_rows,function(x,y) return x.d<y.d end)
    local due_txt={}
    for i,l in pairs(S.due_now or {}) do
        local e_from=e0[i]
        for _,d in ipairs(l) do
            local pred=M.short_text(M.track(d.c.from,{x=d.c.top.x,y=d.c.top.y,f=d.c.top.f}),d.c.top)
            local ist=M.short_text(M.track(e_from,d.ist),d.ist)
            due_txt[#due_txt+1]=string.format('%d:+%d(R%d) %s %s ist %s %s',i,d.k,d.round,pred,d.sure and 'sicher' or 'unsicher',
                ist,d.right and 'richtig' or 'falsch')
            view.history[#view.history+1]={ok=d.right and d.sure,warn=d.right and not d.sure,t=string.format(
                'R%d Platz %d: +%d-Vorhersage aus R%d: %s (%s)  |  Ist: %s  ->  %s',S.round,i,d.k,d.round,pred,
                d.sure and 'sicher' or string.format('%d %%',math.floor(100*d.c.cum+0.5)),ist,
                d.right and (d.sure and 'RICHTIG' or 'richtig, aber unsicher') or 'FALSCH')}
        end
    end
    if #view.history>200 then table.remove(view.history,1) end
    view.phase='Ergebnis: '..(ok and 'Vorhersage stimmt' or 'Vorhersage stimmt NICHT');view.dirty=true
    csv:write(table.concat({os.date('%H:%M:%S'),S.round,f0,'F'..CFG.SLOTS[S.stand],a,S.plan_pos,skipped or '',
        string.format('%d,%d,%d',p0.x,p0.y,p0.f),string.format('%d,%d,%d',res.player.x,res.player.y,res.player.f),
        res.moved and 1 or 0,res.battle and 1 or 0,i0,i1,used or '',wrapped and 1 or 0,refill_ok,rng_hex(t0),
        M.fmt_enemies(e0),M.fmt_enemies(e1),wait_change and 1 or 0,M.fmt_enemies(soll),ok and 'stimmt' or 'stimmt_nicht',
        table.concat(dtxt,' | '),table.concat(outlook,' '),table.concat(checks,' '),table.concat(s2,' | '),table.concat(timing,' '),table.concat(due_txt,' | ')},';')..'\n')
    csv:flush()
    log(string.format('Runde %d %s: %s, Zufall %d->%d (%s gezogen)%s',S.round,a,ok and 'stimmt' or 'stimmt NICHT',
        i0,i1,tostring(used),#checks>0 and (' Ausblick '..table.concat(checks,' ')) or ''))
    S.plan_pos=S.plan_pos+1
    if res.battle then
        log('Kampf ausgeloest -> Stand neu laden')
        load_stand()
    end
end

-- ===================== Modus 'manuell': Nutzer steuert, Bot sagt vorher =====================
local function manual_main()
    if client and client.speedmode then pcall(client.speedmode,100) end
    local mcsv_path=OUT_DIR..'manuell_'..stamp..'.csv'
    local mcsv=assert(open_file(mcsv_path,'w'))
    mcsv:write('zeit;nr;bild;aktion;maxim_vorher;maxim_nachher;rng_zeiger_vorher;rng_zeiger_nachher;gegner_vorher;gegner_nachher;modell;wertung;zeitpunkt_bilder;rng_tabelle_vorher;vm_zeiger;vm_hinweis;rueckblick\n')
    mcsv:flush()
    log('Modus manuell. Protokoll: '..mcsv_path)
    local function mframe()
        draw()
        MON.tick()
        emu.frameadvance()
    end
    local DIRS={'Up','Down','Left','Right'}
    local VEC={Up={0,-1},Down={0,1},Left={-1,0},Right={1,0}}
    local function held()
        local ok,j=pcall(joypad.get,1)
        j=ok and j or {}
        local h={}
        for _,k in ipairs({'Up','Down','Left','Right','B','R','A','X','Y','L'}) do
            if j[k] or j['P1 '..k] then h[k]=true end
        end
        return h
    end
    local function any(h) for _ in pairs(h) do return true end return false end
    -- Maxims Zielfeld fuer einen Schritt (vereinfacht: begehbar, kein Gras, keine Figur, Kantenwand)
    local function target(p,a)
        local v=VEC[a]
        if not v then return {x=p.x,y=p.y} end
        local nx,ny=p.x+v[1],p.y+v[2]
        local pass=player_pass(-1,-1)
        if pass(p.x,p.y,nx,ny) then return {x=nx,y=ny} end
        return {x=p.x,y=p.y}
    end
    -- 05.12. RUECKBLICK [Nutzerplan Schritt 2]: Fuer die Vorausschau des Bots (6-8 Aktionen ohne Nachsehen)
    -- wird nach jedem gewerteten Zug geprueft: Haette die VM vor k Zuegen (k=1..8) mit Maxims echten Aktionen
    -- genau diese Lage vorhergesagt? Verglichen werden die nahen Gegner (Lage + Blick) und der Zufallszeiger.
    -- Kette reisst bei nicht gewerteten Zuegen, Kaempfen und Neuladen (dann faengt sie neu an).
    local RB_MAX=8
    S.rb_hist={}
    S.rb_stat={}
    MAN.rb_line=nil
    local function rb_reset(why)
        if #S.rb_hist>0 then MAN.rb_break=why end
        S.rb_hist={}
    end
    local function rb_eval()
        local H=S.rb_hist
        local n=#H
        local last=H[n]
        local parts={}
        for k=1,math.min(RB_MAX,n) do
            local steps={}
            for j=n-k+1,n do steps[#steps+1]=H[j].step end
            local ok,frames,wend=pcall(VM.forecast,H[n-k+1].world,steps,{stop_on_contact=false})
            local fr=ok and frames[k]
            if fr then
                local st=S.rb_stat[k] or {ok=0,bad=0,uns=0,uok=0,zn=0,zok=0,zug=0,zugok=0}
                S.rb_stat[k]=st
                local good,bad,uns,uok=0,0,0,0
                local wrong={}
                for slot,pe in pairs(fr.enemies) do
                    local ist=last.ist[slot]
                    if near(pe,last.p) or (ist and near(ist,last.p)) then
                        local j=VM.judge(pe,ist)
                        if j=='ok' then good=good+1
                        elseif j=='falsch' then bad=bad+1;wrong[#wrong+1]=slot
                        else uns=uns+1;if j=='unsicher_ok' then uok=uok+1 end end
                    end
                end
                st.ok,st.bad,st.uns,st.uok=st.ok+good,st.bad+bad,st.uns+uns,st.uok+uok
                local z='?'
                if not wend.g.lost then
                    st.zn=st.zn+1
                    if wend.g.idx==last.ridx then st.zok=st.zok+1;z='+' else z='-' end
                end
                st.zug=st.zug+1
                if bad==0 then st.zugok=st.zugok+1 end
                parts[#parts+1]=string.format('k%d %d/%d%s z%s%s',k,good,good+bad,uns>0 and string.format('(u%d davon %d ok)',uns,uok) or '',z,
                    #wrong>0 and (' falsch:'..table.concat(wrong,',')) or '')
            elseif not ok then parts[#parts+1]=string.format('k%d Fehler %s',k,tostring(frames)) end
        end
        return table.concat(parts,' | ')
    end
    local function rb_summary()
        local t={}
        for k=1,RB_MAX do
            local st=S.rb_stat[k]
            if st and st.zug>0 then
                local n=st.ok+st.bad
                t[#t+1]=string.format('+%d: %d%%',k,n>0 and math.floor(100*st.ok/n+0.5) or 100)
            end
        end
        return #t>0 and table.concat(t,'  ') or nil
    end
    local function predict_all()
        local list0=enemies()
        local p=player()
        local rt,ri=rng()
        -- 05.12. Welt fuer die VM im selben Bild lesen (Karte, Zufall, alle Gegnerfelder).
        local world=vm_world()
        local P={by_action={},list={},p=p,enemies=list0,rng=ri,rngt=rt,world=world}
        -- 04.12. Fuer die CSV: z = je Richtung U/D/L/R (gross = Schritt erlaubt, klein = gesperrt) + Feldart des
        -- Zielfelds, dann a = Attributbyte des eigenen Felds.
        if world then pcall(function()
            for i,e in pairs(list0) do
                local we=VM.find(world,i)
                if we and (e.x~=0 or e.y~=0) then e.zug=VM.zfield(world,we) end
            end
        end) else pcall(function()
            local ps=enemy_pass(p.x,p.y)
            for _,e in pairs(list0) do
                if e.x~=0 or e.y~=0 then
                    local z=''
                    for _,d in ipairs({{'U',0,-1},{'D',0,1},{'L',-1,0},{'R',1,0}}) do
                        local c=meta_class(e.x+d[2],e.y+d[3])
                        z=z..(ps(e.x,e.y,e.x+d[2],e.y+d[3],e.size,e.box) and d[1] or d[1]:lower())..(c and string.format('%02X',c) or '??')
                    end
                    e.zug=z..string.format('a%02X',tile_at(e.x,e.y) or 0)
                end
            end
        end) end
        for i,e in pairs(list0) do
            if near(e,p) then P.list[#P.list+1]={i=i,e=e,label=enemy_label(i,e,p),d=math.abs(e.x-p.x)+math.abs(e.y-p.y)} end
        end
        table.sort(P.list,function(a,b) return a.d<b.d end)
        P.raw={}
        for _,a in ipairs(MAN_ACTIONS) do
            local m=model_predict(list0,a,target(p,a),rt,ri,p,world)
            P.raw[a]=m
            P.by_action[a]={}
            for i,e in pairs(list0) do P.by_action[a][i]=M.summary(m[i] or {},e) end
        end
        return P
    end
    local function sig()
        local p=player()
        local t={p.x,p.y,p.f}
        for i,e in pairs(enemies()) do t[#t+1]=i..':'..e.x..','..e.y..','..e.f end
        return table.concat(t,'|')
    end
    -- auf ruhiges Feld warten
    local function settle(n)
        local quiet,last=0,nil
        while quiet<n do
            mframe()
            local s=sig()
            if field_ready() and not any(held()) and s==last then quiet=quiet+1 else quiet=0 end
            last=s
        end
    end
    settle(20)
    MAN.preds=predict_all();MAN.state='warten';view.dirty=true
    local pre,seen,quiet,last_sig,timing,start_frame,nframes
    while true do
        mframe()
        if MAN.state=='warten' then
            local h=held()
            if battle() then MAN.state='kampf';rb_reset('Kampf');view.dirty=true
            elseif any(h) and field_ready() then
                -- Zug beginnt: Ausgangslage festhalten
                local _,ridx=rng()
                pre={p=MAN.preds.p,enemies=MAN.preds.enemies,preds=MAN.preds,rng=MAN.preds.rng or ridx,frame=emu.framecount()}
                seen=h;quiet=0;last_sig=nil;timing={};nframes=0
                MAN.state='zug';view.dirty=true
            else
                -- ohne Eingabe veraendert (z. B. Speicherstand geladen) -> neu vorhersagen
                local p=player()
                if p.x~=MAN.preds.p.x or p.y~=MAN.preds.p.y or p.f~=MAN.preds.p.f then
                    settle(20);rb_reset('neu geladen');MAN.preds=predict_all();MAN.note='Lage hat sich ohne Zug geaendert (neu geladen?) - neu vorhergesagt.'
                    MAN.rows=nil;view.dirty=true
                end
            end
        elseif MAN.state=='zug' then
            nframes=nframes+1
            for k in pairs(held()) do seen[k]=true end
            for i,e in pairs(pre.enemies) do
                local x,y,f=r(0x06BA+i),r(0x06E2+i),r(0x0692+i)
                local t=timing[i] or {}
                if f~=(t.lf or e.f) then t.face_first=t.face_first or nframes;t.face_last=nframes end
                if x~=(t.lx or e.x) or y~=(t.ly or e.y) then t.pos_first=t.pos_first or nframes;t.pos_last=nframes end
                t.lx,t.ly,t.lf=x,y,f;timing[i]=t
            end
            if battle() then
                MAN.n=MAN.n+1;MAN.last='Kampf ausgeloest';MAN.rows=nil;MAN.note='Kampf - nicht gewertet.'
                MAN.state='kampf';rb_reset('Kampf');view.dirty=true
            else
                local s=sig()
                if field_ready() and not any(held()) and s==last_sig then quiet=quiet+1 else quiet=0 end
                last_sig=s
                if quiet>=40 then
                    -- Zug auswerten
                    local p1=player();local e1=enemies();local _,ridx1=rng()
                    local dx,dy=p1.x-pre.p.x,p1.y-pre.p.y
                    local a,note
                    if math.abs(dx)+math.abs(dy)>1 then note='mehrere Schritte am Stueck - nicht gewertet.'
                    elseif math.abs(dx)+math.abs(dy)==1 then
                        a=dx==1 and 'Right' or dx==-1 and 'Left' or dy==1 and 'Down' or 'Up'
                    elseif seen.R then
                        for _,d in ipairs(DIRS) do if seen[d] then a='Turn'..d end end
                        a=a or nil;note=a and nil or 'nur R - nicht gewertet.'
                    elseif seen.B then a='B'
                    else
                        for _,d in ipairs(DIRS) do if seen[d] then a=d end end
                        if a then note='Schritt ging nicht (Wand?) - gewertet als Schrittversuch.' else note='andere Taste - nicht gewertet.' end
                    end
                    local notoken=false
                    if a then
                        local xt=M.extra_ticks(pre.enemies,e1,a:sub(1,4)=='Turn' and 0 or 1)
                        -- 05.12. [offen seit 223040 Zug 59] Schlag ohne Gegnerzug: nicht werten, Kette laeuft weiter.
                        if xt=='keine' and a=='B' then notoken=true
                        elseif xt=='keine' then note='Gegner haben in diesem Zug nicht gezogen - nicht gewertet.';a=nil
                        elseif xt then note='Gegner haben in diesem Zug mehrfach gezogen - nicht gewertet.';a=nil end
                    end
                    MAN.n=MAN.n+1
                    MAN.note=note
                    local rows,mod={},{}
                    local vmnote,vmz,rbtxt={},'',''
                    if a then
                        MAN.last=(ACT_NAME[a] or a)
                        -- 04.12. [Nutzer: Waldpilz 'vorhergesagt: keine Bewegung' stimmte nicht mit der Tabelle]:
                        -- nach dem Zug liegt der Gegner auf seinem Zielfeld (Belegungsbit) -> damals gerechnete Vorhersage nehmen.
                        local m=pre.preds.raw[a] or model_predict(pre.enemies,a,{x=p1.x,y=p1.y})
                        -- 05.12. VM: mit Maxims ECHTEM Zielfeld nachrechnen (Welt von vor dem Zug, Karte als Kopie
                        -- -> deterministisch, kein Lesen nach dem Zug).
                        if pre.preds.world then
                            local tgt=pre.preds.raw[a] and pre.preds.raw[a]._vm and pre.preds.raw[a]._vm.world.maxim
                            if tgt and (tgt.x~=p1.x or tgt.y~=p1.y) then vmnote[#vmnote+1]='Zielfeld geschaetzt '..tgt.x..','..tgt.y end
                            m=model_predict(pre.enemies,a,{x=p1.x,y=p1.y},nil,nil,pre.p,pre.preds.world)
                        end
                        local v=m._vm
                        local step=v and vm_step_for(a,{x=p1.x,y=p1.y})
                        if v then
                            -- Zufallszeiger: Soll (VM) gegen Ist
                            vmz=string.format('%d%s/%d',v.idx,v.lost and '?' or '',ridx1)
                            if not v.lost and v.idx~=ridx1 then vmnote[#vmnote+1]='Zeiger soll '..v.idx..' ist '..ridx1 end
                            for k,c in pairs(v.world.unknown or {}) do vmnote[#vmnote+1]=k..' x'..c end
                            -- [offen seit 223040 Zug 59] Schlag ohne Gegnerzug? Nichts hat sich geaendert (Zeiger,
                            -- Zeitgeber, Skriptzeiger, Lagen), obwohl die VM einen Durchlauf erwartet.
                            if a=='B' then
                                local expect=v.bytes>0
                                for i,e in pairs(pre.enemies) do
                                    local s=v.snap[i]
                                    if s and (s.x~=e.x or s.y~=e.y or (not s.fany and s.f~=e.f) or s.cur~=e.cur or s.timer~=e.timer) then expect=true end
                                end
                                local same=ridx1==pre.rng
                                for i,e in pairs(pre.enemies) do
                                    local q=e1[i]
                                    if not q or q.x~=e.x or q.y~=e.y or q.f~=e.f or q.cur~=e.cur or q.timer~=e.timer then same=false end
                                end
                                if expect and same then notoken=true end
                            end
                        end
                        if notoken then
                            for k=#vmnote,1,-1 do if vmnote[k]:sub(1,11)=='Zeiger soll' then table.remove(vmnote,k) end end
                            vmnote[#vmnote+1]='Schlag ohne Gegnerzug - nicht gewertet'
                            MAN.last='Schlag ohne Gegnerzug (nicht gewertet)'
                            step=step and {kind='turn',x=p1.x,y=p1.y,held=0}   -- Kette: keine Zug-Marke
                        end
                        if step and pre.preds.world then
                            S.rb_hist[#S.rb_hist+1]={world=pre.preds.world,step=step,ist=e1,p=pre.p,ridx=ridx1}
                            while #S.rb_hist>RB_MAX do table.remove(S.rb_hist,1) end
                            local okr,txt=pcall(rb_eval)
                            rbtxt=okr and txt or ('Fehler '..tostring(txt))
                            MAN.rb_line=rb_summary();MAN.rb_break=nil
                        else rb_reset('ohne VM') end
                        for i,e in pairs(notoken and {} or pre.enemies) do
                            local outs=m[i] or {}
                            local ev=M.eval_model(outs,e1[i])
                            local sm=M.summary(outs,e)
                            local moved=e1[i] and (e1[i].x~=e.x or e1[i].y~=e.y)
                            local right,part=ev.right,false
                            if sm.kind=='move_unknown' then right=false;part=moved==true end
                            if near(e,pre.p) then
                                local st=S.model[e.pat] or {n=0,sr=0,sf=0,ur=0,uf=0}
                                S.model[e.pat]=st
                                for _,t in ipairs({st,S.model_all}) do
                                    t.n=t.n+1
                                    if ev.sure then if ev.right then t.sr=t.sr+1 else t.sf=t.sf+1 end
                                    else if ev.right then t.ur=t.ur+1 else t.uf=t.uf+1 end end
                                end
                                rows[#rows+1]={label=enemy_label(i,e,pre.p),d=math.abs(e.x-pre.p.x)+math.abs(e.y-pre.p.y),
                                    pred=sm.text,ist=M.simple_text(M.track(e,e1[i]),e1[i]),right=right,part=part,
                                    sure=ev.sure and sm.kind~='move_unknown'}
                            end
                            local vb=v and v.res[i]
                            mod[#mod+1]=string.format('%d:%s p=%.2f %s%s',i,sm.text,sm.p,right and 'richtig' or (part and 'teils' or 'falsch'),
                                vb and string.format(' v%d%s',vb.bytes or 0,vb.err and ('!'..vb.err) or '') or '')
                        end
                        table.sort(rows,function(x,y) return x.d<y.d end)
                    else MAN.last='(nicht gewertet)';rb_reset(note or 'nicht gewertet') end
                    MAN.rows=a and rows or nil
                    local tm={}
                    for i,t in pairs(timing) do
                        if t.face_first or t.pos_first then
                            tm[#tm+1]=string.format('%d:blick%s lage%s',i,t.face_first and (t.face_first..'-'..t.face_last) or '-',
                                t.pos_first and (t.pos_first..'-'..t.pos_last) or '-')
                        end
                    end
                    local wert={}
                    for _,row in ipairs(rows) do wert[#wert+1]=row.label..'='..(row.right and 'richtig' or (row.part and 'teils' or 'falsch')) end
                    mcsv:write(table.concat({os.date('%H:%M:%S'),MAN.n,pre.frame,a or ('-'..(note or '')),
                        string.format('%d,%d,%d',pre.p.x,pre.p.y,pre.p.f),string.format('%d,%d,%d',p1.x,p1.y,p1.f),
                        pre.rng,ridx1,M.fmt_enemies(pre.enemies),M.fmt_enemies(e1),table.concat(mod,' | '),
                        table.concat(wert,' '),table.concat(tm,' '),pre.preds.rngt and rng_hex(pre.preds.rngt) or '',
                        vmz,table.concat(vmnote,', '),rbtxt},';')..'\n')
                    mcsv:flush()
                    log(string.format('Zug %d: %s %s',MAN.n,a or '-',table.concat(wert,' '))..(#vmnote>0 and (' ['..table.concat(vmnote,', ')..']') or ''))
                    if #vmnote>0 then MAN.note=((MAN.note and (MAN.note..' ')) or '')..'VM: '..table.concat(vmnote,', ') end
                    MAN.preds=predict_all();MAN.state='warten';view.dirty=true
                end
            end
        elseif MAN.state=='kampf' then
            if not battle() then settle(40);MAN.preds=predict_all();MAN.state='warten';view.dirty=true end
        end
    end
end
if CFG.MODUS=='manuell' then
    S.stand=1
    manual_main()
end
load_stand()
-- Zeiger muss ohne Eingabe stehen bleiben [DE 30.11.: 60 Bilder]; hier noch einmal festhalten.
do
    local _,a=rng();idle(60);local _,b=rng()
    log(string.format('Zufallszeiger ohne Eingabe: %d -> %d (%s)',a,b,a==b and 'steht' or 'LAEUFT - Annahme pruefen!'))
end
while true do
    local ok,err=pcall(round)
    if not ok then
        log('Fehler: '..tostring(err))
        overlay.lines={{t='Fehler: '..tostring(err),c=0xFFFF6060}}
        idle(120)
        if CFG.FESTE_FOLGE then
            view.stopped='Fehler: '..tostring(err);view.dirty=true;MON.render()
            while true do frame({}) end
        end
        load_stand()
    end
end
