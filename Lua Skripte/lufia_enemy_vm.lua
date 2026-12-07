-- LUFIA II (DE) - Gegner-Skript-VM der Ahnenhoehle (04./05.12.2026) [Nutzerplan Schritt 1 + 2].
-- Gemeinsames Modul fuer das Testskript (lufia_gegner_vorhersage.lua) und den Bot.
-- Rechnet je Aktion Maxims nach, was jedes Feldgegner-Skript tut (Zufallsbytes, Zeitgeber, Schritte,
-- Teleports) und liefert damit die Gegnerlage 1..H Aktionen voraus (M.forecast).
--
-- Reines Lua 5.4. Der BizHawk-Teil (M.read_world) bekommt seine Lesefunktionen uebergeben.
-- ROM: Es werden KEINE ROM-Bytes gespeichert; Skriptbytes liest der Aufrufer zur Laufzeit (world.rb).
--
-- Evidenz:
--  [US-Decomp]   Lufia2Decomp src/actor: actor_primary.c (alle Befehle), actor_action.c (Aktionskern D350,
--                Ziel C9C5/CA93), actor_frontend.c (C7F8: Zug-Marke, Zeitgeber, Freilauf 7E:1291),
--                actor_movement.c (Belegung FA3F), field_coordinate_math.c (Hoehe F988).
--  [DE-ROM]      Sprungtabelle 83:D469 (= US + 2), Musterbasis 91:9AFF; Befehlslaengen an allen 64 Mustern
--                geprueft (05.12.: jedes Skript laeuft ohne unbekannte Bytes durch, ausser leeren/NPC-Mustern).
--                Richtungstabellen nur als Bedeutung uebernommen (Gegenrichtung, hinter Maxim, Drehsinn).
--  [DE gemessen] manuell_*.csv 04.12. (Schatzraum, Drachenraum, 15 Muster): Vorgaenger-VM 99,7 %; Belegungsregeln
--                (Maxim zieht zuerst, frei gewordene Felder, Wiedererscheinen belegt erst danach).
--
-- Richtungscodes wie 7E:0692: 0 unten, 2 links, 4 oben, 6 rechts. Aktionen 0 hoch, 1 runter, 2 links, 3 rechts.
local M={}
M.VERSION='05.12.2026'
M.SCRIPT_BASE=0x9AFF            -- [DE-ROM] Bank 91: Mustertabelle und Sprungbasis (US: A1D4)
M.MAX_OPS=200                   -- Schutz gegen Endlosschleifen ohne Halt (im Spiel nicht vorhanden)
M.MAX_FREE=8                    -- Freilaeufe je Gegner und Aktion

local ACT_DIR={[0]=4,[1]=0,[2]=2,[3]=6}
local DIR_ACT={[0]=1,[2]=2,[4]=0,[6]=3}          -- [DE-ROM 83:C1A7] Blick -> Schrittaktion
local VEC={[0]={0,1},[2]={-1,0},[4]={0,-1},[6]={1,0}}
local FLEE={[0]=1,[1]=0,[2]=3,[3]=2}             -- [DE-ROM 83:CD2C] Gegenrichtung
local BEHIND={[0]=4,[2]=6,[4]=0,[6]=2}           -- [DE-ROM 83:CE6D] Befehl 3F: Feld HINTER Maxim
-- Steuerkreuz 7E:0047 & 0F (hoch 8, runter 4, links 2, rechts 1) -> Aktion; nur Einzelrichtungen
-- [DE-ROM 83:D449 / 83:D459]: 15 = Gegenrichtung, 3E = im Uhrzeigersinn. Mehrere Richtungen: Tabelle vom Aufrufer.
local PAD_15={[1]=2,[2]=3,[4]=0,[8]=1}
local PAD_3E={[1]=1,[2]=0,[4]=2,[8]=3}
local CLASS_OK={[0]=true,[1]=true,[7]=true}      -- [US-Decomp D391..D39B] Feldart am Ziel
M.ACT_DIR,M.DIR_ACT,M.VEC,M.FLEE,M.BEHIND=ACT_DIR,DIR_ACT,VEC,FLEE,BEHIND
M.CLASS_OK=CLASS_OK
M.HELD={Up=8,Down=4,Left=2,Right=1}
M.DIR_OF={Up=4,Down=0,Left=2,Right=6}

-- Befehle, die die VM exakt nachbaut. Herkunft: D = in DE-Laeufen bestaetigt (Schatz-/Drachenraum),
-- R = nur US-Decomp (Laenge/Ablauf an der DE-ROM geprueft, Verhalten noch nicht im Lauf gesehen).
M.OPS={[0x00]='D',[0x01]='D',[0x02]='D',[0x03]='D',[0x09]='D',[0x0A]='R',[0x0B]='R',[0x0C]='D',[0x0D]='R',
    [0x0E]='R',[0x10]='D',[0x12]='R',[0x15]='R',[0x16]='D',[0x17]='R',[0x1A]='D',[0x1B]='R',[0x1D]='R',
    [0x20]='R',[0x22]='D',[0x25]='R',[0x26]='R',[0x27]='R',[0x28]='D',[0x2A]='R',[0x30]='D',[0x31]='D',
    [0x32]='R',[0x33]='R',[0x34]='R',[0x35]='R',[0x36]='R',[0x37]='R',[0x38]='R',[0x39]='R',[0x3A]='R',
    [0x3B]='R',[0x3C]='D',[0x3D]='D',[0x3E]='R',[0x3F]='R',[0x40]='D',[0x41]='D',[0x42]='D',[0x43]='D',
    [0x46]='R',[0x47]='R'}

-- ===================== Zufall [US-Decomp random.c $80:832D; DE bestaetigt] =====================
function M.rng_refill(t)
    local c={}
    for k=0,54 do c[k]=t[k] end
    for i=0,23 do c[i]=c[i]~c[i+31] end
    for i=24,54 do c[i]=c[i]~c[i-24] end
    return c
end
function M.rng_new(t,idx)
    local c={}
    for k=0,54 do c[k]=t[k] end
    return {t=c,idx=idx,n=0}
end
-- Kopie, die die Tabelle teilt (Neufuellung legt eine neue Tabelle an, die alte bleibt unveraendert).
function M.rng_fork(g) return {t=g.t,idx=g.idx,n=g.n,lost=g.lost} end
function M.rng_next(g)
    g.idx=g.idx+1
    if g.idx>=55 then g.t=M.rng_refill(g.t);g.idx=0 end
    g.n=g.n+1
    return g.t[g.idx]
end
function M.rng_scale(g,a) return (a*M.rng_next(g))//256 end

-- ===================== Karte und Belegung =====================
-- world.map = {attr(x,y) -> Byte 7E:4000 | nil, class(x,y) -> Feldart | nil (optional),
--              dark(x,y) -> bool (optional), height(x,y) -> 0..3 (optional)}
-- world.occ[y*256+x] = true (belegt) / false (frei) ueberlagert Bit 0x01.
local function key(x,y) return y*256+x end
local function cell(w,x,y)
    local v=w.map.attr(x,y)
    if v==nil then return nil end
    local o=w.occ[key(x,y)]
    if o==true then v=v|1 elseif o==false then v=v&0xFE end
    return v
end
M.cell=cell
-- [US-Decomp actor_movement.c FA3F] 7F:E216 >= 2 belegt zusaetzlich x+1 (Bild 71..73 nie); die Sperrpruefung
-- nutzt 7F:E216 >= 2 fuer die zweite Spalte.
local function probe_wide(e) return (e.size or 0)>=2 end
local function marks_wide(e) local s=e.spr or 0; return (e.size or 0)>=2 and not (s>=0x71 and s<=0x73) end
M.probe_wide,M.marks_wide=probe_wide,marks_wide
local function occupy(w,x,y,on,wide)
    if x==0 and y==0 then return end               -- 0,0 = verschwunden
    w.occ[key(x,y)]=on
    if wide then w.occ[key(x+1,y)]=on end
end

-- [US-Decomp field_indexed_probes.c D8AB..D913 ueber Tabelle 83:D8A3 (JSR D89E)] Attributsperre fuer einen Schritt
-- von x,y in Richtung d: runter Ziel&9B, hoch eigenes&10 + Ziel&8B, links eigenes&20 + Ziel&8B, rechts Ziel&AB;
-- breit: Spalte x+1 mit, rechts Feld x+2. Ausserhalb der Karte = gesperrt.
function M.attr_blocked(w,x,y,d,wide)
    local function hit(cx,cy,m) local v=cell(w,cx,cy); return v==nil or (v&m)~=0 end
    if d==0 then return hit(x,y+1,0x9B) or (wide and hit(x+1,y+1,0x9B)) or false
    elseif d==4 then
        if hit(x,y,0x10) or (wide and hit(x+1,y,0x10)) then return true end
        return hit(x,y-1,0x8B) or (wide and hit(x+1,y-1,0x8B)) or false
    elseif d==2 then return hit(x,y,0x20) or hit(x-1,y,0x8B)
    elseif d==6 then return hit(wide and x+2 or x+1,y,0xAB) end
    return true
end
-- [US-Decomp actor_action.c D3B7/D3C5/D3D7/D3E5] Kasten 7F:E5F6/E61E/E646/E66E; Koordinate 0 sperrt immer.
local function box_ok(e,a)
    local b=e.box
    if a==0 then return e.y~=0 and e.y-1>=b[2]
    elseif a==1 then return e.y~=0 and ((b[4]-2)&0xFF)>=e.y
    elseif a==2 then return e.x~=0 and e.x-1>=b[1]
    elseif a==3 then return e.x~=0 and ((b[3]-2)&0xFF)>=e.x end
    return false
end
-- Aktionskern-Pruefung fuer Schritt a (vor dem Sekundaerskript): Kasten + Feldart.
local function core_ok(w,e,a)
    if (e.state or 0)&0x28~=0 then return true end
    if not box_ok(e,a) then return false,'kasten' end
    if w.map.class then
        local v=VEC[ACT_DIR[a]]
        local c=w.map.class(e.x+v[1],e.y+v[2])
        if c==nil or not CLASS_OK[c] then return false,'feldart' end
    end
    return true
end
-- Volle Schrittpruefung. true oder false,Grund. Blick danach: Kasten/Feldart unveraendert, Attribut -> Schrittrichtung.
function M.step_check(w,e,a)
    local ok,why=core_ok(w,e,a)
    if not ok then return false,why end
    if M.attr_blocked(w,e.x,e.y,ACT_DIR[a],probe_wide(e)) then return false,'attribut' end
    return true
end

-- ===================== Hilfen der Befehle =====================
local function op16(rb,c) return rb(c)|(rb(c+1)<<8) end
-- [US-Decomp CBEC] Befehl 31 je Achse, 8 Bit: lo=a-r-1; lo>=Maxim -> fern; nah wenn lo+2r+1 >= Maxim.
local function near8(a,lead,r)
    local lo=(a-r-1)&0xFF
    if lo>=lead then return false end
    return ((lo+((r<<1)&0xFF)+1)&0xFF)>=lead
end
-- [US-Decomp CCC1] Befehl 36/37: |Maxim - a| <= s (8 Bit) -> Sprung.
local function interval8(a,s,lead)
    local lo=(a-s-1)&0xFF
    if lo>=lead then return false end
    return ((a+s)&0xFF)>=lead
end
M.near8,M.interval8=near8,interval8
-- [US-Decomp C9C5] Schritt auf ein Feld zu; Umschaltbyte 7F:E5A6 ~= 0 -> erst senkrecht (dann 0),
-- sonst erst waagrecht (dann 0 - 1 = FF). Gleiches Feld: keine Aktion, Byte bleibt.
local function approach(e,px,py)
    local function vy() if e.y==py then return nil end return e.y>py and 0 or 1 end
    local function vx() if e.x==px then return nil end return e.x>px and 2 or 3 end
    local a
    if (e.rec0 or 0)~=0 then
        a=vy() or vx()
        if a then e.rec0=0 end
    else
        a=vx() or vy()
        if a then e.rec0=0xFF end
    end
    return a
end
M.approach=approach
-- Datensaetze der Befehle 20/25-27 [US-Decomp D27F]: 7F:E5A6 + k*28 + Platz.
local function rec_get(e,k)
    if k==0 then return e.rec0 or 0 elseif k==1 then return e.rec1 or 0
    elseif k>=2 and k<=5 then return e.box[k-1] end
    return nil
end
local function rec_set(e,k,v)
    if k==0 then e.rec0=v elseif k==1 then e.rec1=v else e.box[k-1]=v end
end
-- [US-Decomp CDF6] Lauf: Schritte ab x,y in Richtung d bis Attributsperre, Suchkasten [min,max) oder andere Hoehe.
local function measure(w,x,y,d,wide,box,h0)
    local v=VEC[d];local n=0
    local height=w.map.height
    for _=1,255 do
        if M.attr_blocked(w,x,y,d,wide) then break end
        x,y=x+v[1],y+v[2]
        if x<box[1] or x>=box[3] or y<box[2] or y>=box[4] then break end
        if height and height(x,y)~=h0 then break end
        n=n+1
    end
    return n
end
-- [US-Decomp CEA8] Teleport-Achse: Richtung (1 Byte), Lauf messen, zu kurz -> Gegenrichtung;
-- Lauf >= min -> Weite = Zufall(min(Lauf, max-min) - 1) + min (2. Byte), sonst bleibt die Achse.
local function wander_axis(w,e,g,ox,oy,axis,maxr,minr)
    local wide=probe_wide(e)
    local h0=w.map.height and w.map.height(ox,oy)
    local d=M.rng_scale(g,2)*4+axis
    local run=measure(w,ox,oy,d,wide,e.box,h0)
    if run<minr then d=(d+4)&6;run=measure(w,ox,oy,d,wide,e.box,h0) end
    if run>=minr then
        local a=run
        if a>=maxr then a=(maxr-minr)&0xFF end
        a=(a-1)&0xFF
        local steps=(M.rng_scale(g,a)+minr)&0xFF
        if steps==0 then steps=256 end
        local v=VEC[d]
        ox,oy=(ox+v[1]*steps)&0xFF,(oy+v[2]*steps)&0xFF
    end
    return ox,oy
end

-- ===================== Ein Skriptdurchlauf =====================
-- Laeuft bis zum Halt (Commit) [US-Decomp actor_primary.c]. Veraendert e. Liefert die zuletzt im Aktionskern
-- eingetragene Aktion (spaetere ersetzen fruehere) und ggf. einen Fehlertext (unbekannter Befehl usw.).
local function run(w,e,g,ctx)
    local rb=ctx.rb
    local act=nil
    local function action(a)
        if a>=4 then act={code=a};return end
        if core_ok(w,e,a) then act={code=a} end      -- abgelehnt: kein Sekundaerskript, Blick bleibt
    end
    for _=1,M.MAX_OPS do
        local c=e.cur
        local op=rb(c)
        if op==nil then return act,'ROM' end
        if w.trace then w.trace[#w.trace+1]={e.slot,op} end
        if op<=3 then action(op);e.cur=c+1;return act
        elseif op==0x30 then
            -- [US-Decomp CBB7] Schlaf-Feld (Zellwort oben &30 == 30): Flag 0736|40, Zeiger bleibt, Halt.
            local dark
            if w.map.dark then dark=w.map.dark(e.x,e.y) else dark=false end
            if dark then e.flags=(e.flags or 0)|0x40;e.sleep=true;return act end
            e.cur=c+1
        elseif op==0x09 then e.timer=(M.rng_scale(g,rb(c+1))+rb(c+2))&0xFF;e.cur=c+3;return act
        elseif op==0x16 then action(M.rng_scale(g,4));e.cur=c+1;return act
        elseif op==0x22 then e.cur=op16(rb,c+1)
        elseif op==0x28 then
            if M.rng_next(g)>=rb(c+1) then e.cur=op16(rb,c+2) else e.cur=c+4 end
        elseif op==0x10 then
            local a=approach(e,ctx.mx,ctx.my)
            if a then action(a) end
            e.cur=c+1;return act
        elseif op==0x31 then
            local r=rb(c+1)
            if near8(e.x,ctx.mx,r) and near8(e.y,ctx.my,r) then e.cur=c+4 else e.cur=op16(rb,c+2) end
        elseif op==0x0A or op==0x17 then return act        -- Halt, Zeiger bleibt
        elseif op==0x0B then e.timer=((((M.rng_scale(g,rb(c+2))+rb(c+1))&0xFF)<<3)&0xFF);e.cur=c+3;return act
        elseif op==0x0C then e.speed=rb(c+1);e.cur=c+2
        elseif op==0x0D then e.flags=(e.flags or 0)|2;e.cur=c+1
        elseif op==0x0E then e.flags=(e.flags or 0)&0xFD;e.cur=c+1
        elseif op==0x12 then
            local px,py=rb(c+1),rb(c+2)
            if e.x~=px then action(e.x>px and 2 or 3);return act
            elseif e.y~=py then action(e.y>py and 0 or 1);return act end
            e.cur=c+3
        elseif op==0x15 or op==0x3E then
            local nib=(ctx.held or 0)&0x0F
            if nib~=0 then
                local tab=op==0x15 and (ctx.pad15 or PAD_15) or (ctx.pad3e or PAD_3E)
                local a=tab[nib]
                if a==nil then return act,'Steuerkreuz' end
                action(a)
            end
            e.cur=c+1;return act
        elseif op==0x1A then e.free=rb(c+1)&7;e.cur=c+2    -- Freilauf-Zaehler 7E:1291 & 7
        elseif op==0x1B then e.timer=rb(c+1);e.cur=c+2;return act
        elseif op==0x1D then e.cur=c+2                     -- Ton
        elseif op==0x20 then
            -- [DE-ROM 83:D212 gelesen] Vergleich Datensatz k mit v: 0: r-1>=v, 1/4: r>=v, 2: r==v, 3: r+1>=v, sonst r~=v
            local r=rec_get(e,rb(c+1))
            if r==nil then return act,'Datensatz' end
            local mode,v=rb(c+2),rb(c+3)
            local take
            if mode==0 then take=((r-1)&0xFF)>=v
            elseif mode==1 or mode==4 then take=r>=v
            elseif mode==2 then take=r==v
            elseif mode==3 then take=((r+1)&0xFF)>=v
            else take=r~=v end
            e.cur=take and op16(rb,c+4) or c+6
        elseif op==0x25 or op==0x26 or op==0x27 then
            local k,v=rb(c+1),rb(c+2)
            local r=rec_get(e,k)
            if r==nil then return act,'Datensatz' end
            if op==0x25 then r=v elseif op==0x26 then r=(r+v)&0xFF else r=(r-v)&0xFF end
            rec_set(e,k,r);e.cur=c+3
        elseif op==0x2A then e.cur=op16(rb,c+1+(ctx.mf or 0))  -- Sprung je Maxims Blick
        elseif op==0x32 then e.cur=(e.x==ctx.mx) and op16(rb,c+1) or c+3
        elseif op==0x33 then e.cur=(e.y==ctx.my) and op16(rb,c+1) or c+3
        elseif op==0x34 then if e.x~=ctx.mx then action(e.x>ctx.mx and 2 or 3) end;e.cur=c+1
        elseif op==0x35 then if e.y~=ctx.my then action(e.y>ctx.my and 0 or 1) end;e.cur=c+1
        elseif op==0x36 then e.cur=interval8(e.x,rb(c+1),ctx.mx) and op16(rb,c+2) or c+4
        elseif op==0x37 then e.cur=interval8(e.y,rb(c+1),ctx.my) and op16(rb,c+2) or c+4
        elseif op==0x38 then
            local a=approach(e,ctx.mx,ctx.my)
            if a then action(FLEE[a]) end
            e.cur=c+1
        elseif op==0x39 then
            if e.x~=ctx.mx then action(FLEE[e.x>ctx.mx and 2 or 3]) else action(M.rng_scale(g,2)+2) end
            e.cur=c+1
        elseif op==0x3A then
            if e.y~=ctx.my then action(FLEE[e.y>ctx.my and 0 or 1]) else action(M.rng_scale(g,2)) end
            e.cur=c+1
        elseif op==0x3B then e.cur=c+1;return act
        elseif op==0x3C then e.f=(e.f+2)&7;action((DIR_ACT[e.f] or 0)+0x24);e.cur=c+1;return act
        elseif op==0x3D then
            local f=e.f
            local ahead=(f==0 and ctx.my>e.y) or (f==2 and e.x>ctx.mx) or (f==4 and e.y>ctx.my) or (f==6 and ctx.mx>e.x)
            e.cur=ahead and op16(rb,c+1) or c+3
        elseif op==0x3F then
            -- [US-Decomp CDA5] Ziel n Felder HINTER Maxim (Gegenrichtung seines Blicks), Lauf muss reichen.
            local n=rb(c+1)
            local d=BEHIND[ctx.mf or -1]
            if d==nil then return act,'Blick' end
            local h0=w.map.height and w.map.height(ctx.mx,ctx.my)
            if measure(w,ctx.mx,ctx.my,d,probe_wide(e),{0,0,255,255},h0)<n then e.cur=op16(rb,c+2)
            else
                local v=VEC[d]
                e.sa={x=(ctx.mx+v[1]*n)&0xFF,y=(ctx.my+v[2]*n)&0xFF};e.cur=c+4
            end
        elseif op==0x40 then action(0x60);e.cur=c+1         -- Erscheinen auf Merkfeld A
        elseif op==0x41 or op==0x43 then
            local ox,oy,maxr,minr
            if op==0x43 then ox,oy,maxr,minr=e.x,e.y,0x10,2 else ox,oy,maxr,minr=ctx.mx,ctx.my,rb(c+1),rb(c+2) end
            ox,oy=wander_axis(w,e,g,ox,oy,0,maxr,minr)
            ox,oy=wander_axis(w,e,g,ox,oy,2,maxr,minr)
            if op==0x43 then e.sa={x=ox,y=oy};e.cur=c+1
            else
                local b=e.box
                if ox>=b[1] and ox<b[3] and oy>=b[2] and oy<b[4] then e.sa={x=ox,y=oy};e.cur=c+5
                else e.cur=op16(rb,c+3) end
            end
        elseif op==0x42 then e.sb={x=e.x,y=e.y};action(0x5F);e.cur=c+1   -- Verschwinden
        elseif op==0x46 then
            -- [US-Decomp D03F] Sprung, wenn Schritt in Richtung d gesperrt (Attribut) oder Kastenrand.
            local d=rb(c+1)
            if VEC[d]==nil then return act,'Richtung' end
            local ok=not M.attr_blocked(w,e.x,e.y,d,probe_wide(e))
            if ok then
                local b=e.box
                if d==0 then ok=((b[4]-1)&0xFF)>e.y
                elseif d==4 then ok=e.y>b[2]
                elseif d==2 then ok=e.x>b[1]
                else ok=((b[3]-1)&0xFF)>e.x end
            end
            e.cur=ok and c+4 or op16(rb,c+2)
        elseif op==0x47 then
            e.timer=rb(c+1)
            local tx,ty=e.rec0 or 0,e.rec1 or 0
            if e.x~=tx then action(e.x>tx and 2 or 3);return act
            elseif e.y~=ty then action(e.y>ty and 0 or 1);return act end
            e.cur=c+2
        else
            return act,string.format('Befehl %02X',op)
        end
    end
    return act,'Schleife'
end
M._run=run

-- Aktion nach dem Durchlauf aufloesen (Sekundaerskript): Schritt, Drehung, Verschwinden, Erscheinen.
local function resolve(w,e,act,out)
    if not act then return end
    local a=act.code
    if a<=3 then
        local d=ACT_DIR[a]
        e.f=d
        if M.attr_blocked(w,e.x,e.y,d,probe_wide(e)) then out.bumped=true;return end
        local v=VEC[d]
        occupy(w,e.x,e.y,false,marks_wide(e))
        e.x,e.y=e.x+v[1],e.y+v[2]
        occupy(w,e.x,e.y,true,marks_wide(e))
        out.moved=true
    elseif a>=0x24 and a<=0x27 then out.turned=true   -- Blick setzt Befehl 3C selbst
    elseif a==0x5F then
        occupy(w,e.x,e.y,false,marks_wide(e))
        e.x,e.y=0,0;out.fany=true;out.gone=true
    elseif a==0x60 then
        local s=e.sa
        if not s then out.err='Merkfeld';return end
        occupy(w,e.x,e.y,false,marks_wide(e))
        e.x,e.y=s.x,s.y;out.fany=true;out.appear=true
        -- [DE Schatzraum 225919 Zug 40] belegt erst nach den anderen Gegnern dieser Aktion
        w.pending[#w.pending+1]={e.x,e.y,marks_wide(e)}
    else out.err=string.format('Aktion %02X',a) end
end

-- ===================== Welt =====================
-- world = {map=..., rb=function(off)->Skriptbyte, g=Zufall, occ={}, maxim={x,y,f},
--          list={Gegner nach Platz sortiert}, pad15=, pad3e=}
-- Gegner e = {slot,x,y,f,pat,cur,timer,flags,state,size,spr,speed,free,rec0,rec1,box={4},sa={x,y},sb={x,y}}
local function copy_e(e)
    local c={}
    for k,v in pairs(e) do c[k]=v end
    c.box={e.box[1],e.box[2],e.box[3],e.box[4]}
    if e.sa then c.sa={x=e.sa.x,y=e.sa.y} end
    if e.sb then c.sb={x=e.sb.x,y=e.sb.y} end
    return c
end
function M.new_world(t)
    local w={map=t.map,rb=t.rb,g=t.g or M.rng_new(t.rng,t.rng_idx),occ={},pending={},
        maxim={x=t.maxim.x,y=t.maxim.y,f=t.maxim.f},list={},pad15=t.pad15,pad3e=t.pad3e,unknown={},unsure=nil}
    for _,e in ipairs(t.enemies or {}) do
        local c=copy_e(e)
        c.box=e.box and {e.box[1],e.box[2],e.box[3],e.box[4]} or {0,0,255,255}
        c.timer=c.timer or 0;c.free=c.free or 0;c.f=c.f or 0
        w.list[#w.list+1]=c
    end
    table.sort(w.list,function(a,b) return a.slot<b.slot end)
    return w
end
function M.clone(w)
    local c={map=w.map,rb=w.rb,g=M.rng_fork(w.g),occ={},pending={},maxim={x=w.maxim.x,y=w.maxim.y,f=w.maxim.f},
        list={},pad15=w.pad15,pad3e=w.pad3e,unknown=w.unknown,unsure=w.unsure}
    for k,v in pairs(w.occ) do c.occ[k]=v end
    for i,e in ipairs(w.list) do c.list[i]=copy_e(e) end
    return c
end
function M.find(w,slot)
    for _,e in ipairs(w.list) do if e.slot==slot then return e end end
    return nil
end

-- Ein Durchlauf mit Buchfuehrung (Unsicherheit, unbekannte Befehle).
local function tick(w,e,ctx,out)
    local lost=w.g.lost
    local n0=w.g.n
    local act,err=run(w,e,w.g,ctx)
    out.bytes=(out.bytes or 0)+(w.g.n-n0)
    if err then
        out.err=err;w.g.lost=true;e.unsure=err
        w.unknown[err]=(w.unknown[err] or 0)+1
        return
    end
    if lost and w.g.n~=n0 then e.unsure=e.unsure or 'Zufall'; out.err='Zufall' end
    resolve(w,e,act,out)
    if out.err and not e.unsure then e.unsure=out.err;w.g.lost=true end
end

-- Eine Aktion Maxims nachrechnen. step = {kind='step'|'B'|'turn', x,y,f = Maxim danach, held = Steuerkreuz-Bits}.
-- kind 'step' ohne Feldwechsel (gegen Wand) wird wie 'B' gerechnet (Zug-Marke), aber als unsicher markiert.
-- Liefert out[slot] = {moved,bumped,turned,gone,appear,fany,err,ran,free}.
function M.simulate(w,step)
    local m=w.maxim
    local res={}
    local nx,ny=step.x or m.x,step.y or m.y
    local moved=nx~=m.x or ny~=m.y
    if moved then
        -- [DE gemessen 04.12.] Maxim zieht zuerst: altes Feld frei, neues belegt.
        occupy(w,m.x,m.y,false,false)
        occupy(w,nx,ny,true,false)
        if w.map.dark and w.map.dark(nx,ny) then w.unsure=w.unsure or 'Raumwechsel' end
    elseif step.kind=='step' then w.unsure=w.unsure or 'Schritt gegen Wand' end
    m.x,m.y,m.f=nx,ny,step.f or m.f
    -- [DE Testraum 29.11.] Drehen (R + Richtung) gibt keine Zug-Marke.
    if step.kind=='turn' then return res end
    local ctx={rb=w.rb,mx=m.x,my=m.y,mf=m.f,held=step.held or 0,pad15=w.pad15,pad3e=w.pad3e}
    -- [US-Decomp C7F8] Zug-Marke in Platzreihenfolge: Zeitgeber > 0 -> -1, Skript nur bei (dann) 0.
    -- [DE gemessen 225919 Zug 1: Platz 22 (c531) und 24 (c0F5) mit Flag 0736|40 laufen nicht, obwohl ihr
    -- Zeiger nicht auf Befehl 30 steht] Schlafende Gegner bekommen keinen Durchlauf (auch kein Zeitgeber).
    for _,e in ipairs(w.list) do
        local out={}
        res[e.slot]=out
        local go=(e.flags or 0)&0x40==0
        if not go then out.sleep=true;e.sleep=true
        elseif e.timer>0 then e.timer=e.timer-1;go=e.timer==0 end
        if go then out.ran=true;tick(w,e,ctx,out) end
    end
    -- [US-Decomp C801] Freilauf 7E:1291&7: nach dem Schritt, ohne Marke und Zeitgeber (Goldgolem 1A 01).
    for _,e in ipairs(w.list) do
        local n=0
        while e.free>0 and n<M.MAX_FREE and (e.flags or 0)&0x40==0 do
            n=n+1;e.free=e.free-1
            local out=res[e.slot]
            out.free=(out.free or 0)+1
            local o2={}
            tick(w,e,ctx,o2)
            for k,v in pairs(o2) do if v then out[k]=v end end
        end
    end
    for _,p in ipairs(w.pending) do occupy(w,p[1],p[2],true,p[3]) end
    w.pending={}
    return res
end

-- [US-Decomp, DE-ROM bytegleich; wie lufia_enemy_motion.lua] Kontaktklasse aus den Blicken.
function M.contact_class(pf,px,py,ef,ex,ey)
    local dx,dy=ex-px,ey-py
    if dx==0 and dy==0 then dx,dy=1,0 end
    local d
    if dx==0 and dy==1 then d=0 elseif dx==-1 and dy==0 then d=2 elseif dx==0 and dy==-1 then d=4
    elseif dx==1 and dy==0 then d=6 else return nil end
    local pd=(pf-d)%8
    local pv=pd==0 and 127 or pd==4 and 0 or 63
    local ed=(d-ef+4)%8
    local ev=ed==4 and 0 or ed==0 and -128 or -64
    local s=pv+ev
    return s==127 and '7F' or s==63 and '3F' or s==-65 and 'BF' or s==-128 and '80' or 'normal'
end
-- Gegner direkt neben Maxim (Manhattan <= 1, breit auch x+1) -> naechste Aktion = Kampf [DE Testraum].
function M.contacts(w)
    local m=w.maxim
    local out={}
    for _,e in ipairs(w.list) do
        if not (e.x==0 and e.y==0) then
            local tx,ty
            if math.abs(e.x-m.x)+math.abs(e.y-m.y)<=1 then tx,ty=e.x,e.y
            elseif probe_wide(e) and math.abs(e.x+1-m.x)+math.abs(e.y-m.y)<=1 then tx,ty=e.x+1,e.y end
            if tx then out[#out+1]={slot=e.slot,x=tx,y=ty,cls=M.contact_class(m.f,m.x,m.y,e.f,tx,ty),unsure=e.unsure} end
        end
    end
    return out
end

-- Lage aller Gegner als Tabelle Platz -> {x,y,f,fany,unsure,cur,timer}.
function M.snapshot(w,res)
    local s={}
    for _,e in ipairs(w.list) do
        local o=res and res[e.slot]
        s[e.slot]={x=e.x,y=e.y,f=e.f,cur=e.cur,timer=e.timer,fany=o and o.fany or nil,
            unsure=e.unsure or (w.unsure and 'Raum') or nil,sleep=e.sleep}
    end
    return s
end

-- Vorausschau: steps[k] wie bei M.simulate. Die Welt wird kopiert (Original bleibt).
-- Liefert frames[k] = {enemies=snapshot, contacts={...}, unsure=Grund|nil, res=...}; stop_on_contact (Standard true)
-- beendet nach dem ersten Kontakt (dann beginnt der Kampf).
function M.forecast(world,steps,opts)
    opts=opts or {}
    local w=M.clone(world)
    local frames={}
    for k,st in ipairs(steps) do
        local res=M.simulate(w,st)
        local fr={enemies=M.snapshot(w,res),contacts=M.contacts(w),unsure=w.unsure,res=res,
            maxim={x=w.maxim.x,y=w.maxim.y,f=w.maxim.f},bytes=w.g.n}
        frames[k]=fr
        if #fr.contacts>0 and opts.stop_on_contact~=false then break end
    end
    return frames,w
end

-- ===================== Planung (Bot) =====================
-- 05.12. [Nutzer: "Ausweichen viel praeziser", "Kaempfe moeglichst von hinten beginnen"]
-- Baumsuche ueber Maxims Aktionsfolgen mit der exakten VM. Kontakt = nach einer Aktion steht ein Gegner direkt
-- neben Maxim [DE Testraum: die naechste Aktion loest den Kampf aus, mit den Blicken dieses Moments]; Klasse aus
-- den Blicken nach der Aktion (Maxim blickt in seine letzte Schrittrichtung -> 7F nur bei geradem Anlauf von hinten).
-- Schlechtigkeit wie lufia_enemy_motion.lua: 7F sicherer Erstschlag ... 80 sichere Ueberraschung.
M.BAD={['7F']=0,['3F']=0.25,normal=0.5,BF=0.75,['80']=1}
M.WANT={['7F']=-3,['3F']=-1.2,normal=-0.3,BF=0.6,['80']=1.2}
M.PLAN_ACTIONS={{name='Up',d=4},{name='Right',d=6},{name='Down',d=0},{name='Left',d=2},{name='wait'}}
local function cheb(ax,ay,bx,by) return math.max(math.abs(ax-bx),math.abs(ay-by)) end
-- opts: H (Tiefe, Standard 4), can(x,y,nx,ny) Maxim darf gehen, dist(x,y) Schritte zum Ziel (nil = unerreichbar),
-- want(slot) Wunschgegner (Jagd), cost (Kampf, Standard 1), bad_w (Ueberraschungsgewicht, 2), want_cls (Klasse ->
-- Kosten fuer Wunschkontakte, Standard M.WANT), multi_cost (zweiter Trupp im selben Kontakt, = cost),
-- progress_w (0.15), wait_cost (0.05), unsure_cost (Naehe <= 2 zu unsicherem Gegner, 0.5), decay (0.9 je Tiefe),
-- max_nodes (4000), only_want (nur Folgen, die mit einem Wunschkontakt enden; Zweige ohne Chance abgeschnitten),
-- accept (Klassen fuer only_want, Standard alle mit Kosten < 0).
-- Liefert best, by_first[name] = {name,score,contact (1 = Folge endet in ungewolltem Kampf),cls,slot,depth,
-- want (Wunschkontakt), progress,cost,unsure}, info {nodes,cut}.
function M.plan(world,opts)
    opts=opts or {}
    local H=opts.H or 4
    local base,bad_w=opts.cost or 1,opts.bad_w or 2
    local want_cls=opts.want_cls or M.WANT
    local multi=opts.multi_cost or base
    local pw,wc=opts.progress_w or 0.15,opts.wait_cost or 0.05
    local uc,decay=opts.unsure_cost or 0.5,opts.decay or 0.9
    local nc2,nc3=opts.near_cost or 0,opts.near_cost3 or 0
    local max_nodes=opts.max_nodes or 4000
    local want=opts.want or function() return false end
    local only=opts.only_want
    local accept=opts.accept
    local can=opts.can or function() return true end
    local m0=world.maxim
    local d0=opts.dist and opts.dist(m0.x,m0.y)
    local by_first={}
    local info={nodes=0,cut=false}
    local wanted={}
    for _,e in ipairs(world.list) do if want(e.slot) then wanted[#wanted+1]=e.slot end end
    local function record(first,rec)
        local b=by_first[first]
        if not b or rec.score<b.score then by_first[first]=rec end
    end
    local function progress_of(x,y)
        if not opts.dist then return 0 end
        local d1=opts.dist(x,y)
        if d0 and d1 then return d0-d1 end
        return -1
    end
    local function need_want(w)
        -- kleinste Entfernung (Manhattan bis Nachbarfeld) zu einem Wunschgegner
        local m=w.maxim
        local best=math.huge
        for _,s in ipairs(wanted) do
            local e=M.find(w,s)
            if e and not (e.x==0 and e.y==0) then
                local d=math.abs(e.x-m.x)+math.abs(e.y-m.y)-1
                if d<best then best=d end
            end
        end
        return best
    end
    local function rec(w,depth,cost,waits,first,unsure)
        if depth==H or info.nodes>=max_nodes then
            if depth<H then info.cut=true end
            if not only then
                local pr=progress_of(w.maxim.x,w.maxim.y)
                -- 05.12. Abstand halten: wache Gegner nahe am Ende der Folge (Falle schliesst sich erst danach)
                local near=0
                if nc2>0 or nc3>0 then
                    local m=w.maxim
                    for _,e in ipairs(w.list) do
                        if (e.flags or 0)&0x40==0 and not (e.x==0 and e.y==0) then
                            local d=cheb(e.x,e.y,m.x,m.y)
                            if d<=2 then near=near+nc2 elseif d<=3 then near=near+nc3 end
                        end
                    end
                end
                record(first,{name=first,score=cost+near-pw*pr+wc*waits,contact=0,depth=depth,progress=pr,cost=cost,
                    unsure=unsure,near=near})
            end
            return
        end
        if only and need_want(w)>(H-depth)+1 then return end
        local m=w.maxim
        for _,a in ipairs(M.PLAN_ACTIONS) do
            local step
            if a.d then
                local v=VEC[a.d]
                local nx,ny=m.x+v[1],m.y+v[2]
                if can(m.x,m.y,nx,ny) then step={kind='step',x=nx,y=ny,f=a.d,held=M.HELD[a.name]} end
            else step={kind='B',x=m.x,y=m.y,held=0} end
            if step then
                info.nodes=info.nodes+1
                local w2=M.clone(w)
                M.simulate(w2,step)
                local f1=first or a.name
                local k=decay^depth
                local cs=M.contacts(w2)
                local wt=waits+(a.d and 0 or 1)
                if #cs>0 then
                    local c,wanted_hit,cls,slot,bad=0,false,nil,nil,false
                    for i,ct in ipairs(cs) do
                        local cl=ct.cls or 'normal'
                        if want(ct.slot) then
                            c=c+(want_cls[cl] or 0);wanted_hit=true
                            if not accept or accept[cl] then cls,slot=cl,ct.slot end
                        else c=c+base+bad_w*(M.BAD[cl] or 0.5);bad=true;cls=cls or cl;slot=slot or ct.slot end
                        if i>1 then c=c+multi end
                        if ct.unsure then c=c+uc end
                    end
                    local pr=progress_of(w2.maxim.x,w2.maxim.y)
                    local ok_want=wanted_hit and not bad and (not accept or accept[cls])
                    if not only or ok_want then
                        record(f1,{name=f1,score=cost+c*k-pw*pr+wc*wt+(only and 0.05*depth or 0),contact=bad and 1 or 0,
                            cls=cls,slot=slot,depth=depth+1,want=ok_want,progress=pr,cost=cost+c*k,unsure=unsure})
                    end
                else
                    local u=unsure
                    local add=0
                    for _,e in ipairs(w2.list) do
                        if (e.unsure or w2.unsure) and not (e.x==0 and e.y==0)
                            and cheb(e.x,e.y,w2.maxim.x,w2.maxim.y)<=2 then add=add+uc;u=e.unsure or w2.unsure end
                    end
                    rec(w2,depth+1,cost+add*k,wt,f1,u)
                end
            end
        end
    end
    rec(world,0,0,0,nil,nil)
    local best
    for name,r in pairs(by_first) do
        if not best or r.score<best.score or (r.score==best.score and name<best.name) then best=r end
    end
    return best,by_first,info
end

-- Vergleich Vorhersage (snapshot-Eintrag) gegen Ist {x,y,f}: 'ok', 'falsch', 'unsicher'.
function M.judge(p,ist)
    if not p then return 'unsicher' end
    if not ist then return (p.x==0 and p.y==0) and 'ok' or 'falsch' end
    local ok=p.x==ist.x and p.y==ist.y and (p.fany or p.f==ist.f)
    if p.unsure then return ok and 'unsicher_ok' or 'unsicher' end
    return ok and 'ok' or 'falsch'
end

-- Feldprobe fuer das CSV-Feld z: je Richtung Grossbuchstabe = Schritt moeglich, klein = gesperrt, dazu Feldart.
function M.zfield(w,e)
    local z=''
    for _,d in ipairs({{'U',0},{'D',1},{'L',2},{'R',3}}) do
        local v=VEC[ACT_DIR[d[2]]]
        local c=w.map.class and w.map.class(e.x+v[1],e.y+v[2])
        z=z..(M.step_check(w,e,d[2]) and d[1] or d[1]:lower())..(c and string.format('%02X',c) or '??')
    end
    local a=cell(w,e.x,e.y)
    return z..string.format('a%02X',a or 0)
end

-- ===================== BizHawk-Lesen =====================
-- io = {r=function(adr)->Byte WRAM (7F = 0x1xxxx), bulk=function(adr,n)->Tabelle 0-basiert|nil (optional),
--       rom=function(off)->Skriptbyte (Bank 91, Abstand zu 9AFF), rom83=function(adr)->Byte|nil (optional)}
-- Liest Karte (einmal je Aufruf als Kopie), Zufall, Maxim und alle Feldfiguren 8..39 mit 7E:0622 == 0.
local function bulk_read(io,adr,n)
    if io.bulk then
        local ok,t=pcall(io.bulk,adr,n)
        if ok and t then return t end
    end
    local t={}
    for i=0,n-1 do t[i]=io.r(adr+i) end
    return t
end
M.bulk_read=bulk_read
function M.read_map(io)
    local r=io.r
    local w=r(0x05B9);if w==0 then w=96 end
    local h=84
    local n=w*h
    local attr=bulk_read(io,0x4000,n)
    local function r16(a) return r(a)|(r(a+1)<<8) end
    local base=r16(0x1D008+r16(0x05AA))
    local ctab=r16(0x1D03E)
    -- 05.12. Zellwoerter und Feldarttabelle aendern sich nur mit der Etage: io.map_key() (vom Aufrufer, z. B.
    -- Etagennummer) -> Zwischenspeicher io.map_cache. Attribute (Belegung) werden immer neu gelesen.
    local key=io.map_key and io.map_key()
    local mc=io.map_cache
    local cells,classes
    if key~=nil and mc and mc.key==key and mc.base==base and mc.ctab==ctab and mc.w==w then
        cells,classes=mc.cells,mc.classes
    else
        cells=bulk_read(io,0x10000+base,2*n)       -- Zellwoerter (Basis + 2*(y*B+x)), 7F-Bank
        classes=bulk_read(io,0x10000+ctab,0x400)
        if key~=nil then io.map_cache={key=key,base=base,ctab=ctab,w=w,cells=cells,classes=classes} end
    end
    local function idx(x,y) if x<0 or y<0 or x>=w or y>=h then return nil end return y*w+x end
    local map={w=w,h=h}
    function map.attr(x,y) local i=idx(x,y);return i and attr[i] end
    function map.class(x,y)
        local i=idx(x,y);if not i then return nil end
        local cw=(cells[2*i]|(cells[2*i+1]<<8))&0x3FF
        return classes[cw]
    end
    function map.dark(x,y) local i=idx(x,y);if not i then return false end return (cells[2*i+1]&0x30)==0x30 end
    function map.height(x,y) local i=idx(x,y);if not i then return 0 end return cells[2*i+1]>>6 end
    return map
end
function M.read_enemies(io)
    local r=io.r
    local list={}
    for i=8,39 do
        if r(0x0622+i)==0 then
            local cur=((r(0x1E506+3*i)|(r(0x1E507+3*i)<<8))-M.SCRIPT_BASE)&0xFFFF
            list[#list+1]={slot=i,x=r(0x06BA+i),y=r(0x06E2+i),f=r(0x0692+i),pat=r(0x070A+i),cur=cur,
                timer=r(0x1E3C6+i),flags=r(0x0736+i),state=r(0x0622+i),size=r(0x1E216+i),spr=r(0x05D2+i),
                speed=r(0x1E4DE+i),free=r(0x1291+i)&7,rec0=r(0x1E5A6+i),rec1=r(0x1E5CE+i),
                box={r(0x1E5F6+i),r(0x1E61E+i),r(0x1E646+i),r(0x1E66E+i)},
                sa={x=r(0x1DB4C+2*i),y=r(0x1DB4D+2*i)},sb={x=r(0x1DB9C+2*i),y=r(0x1DB9D+2*i)}}
        end
    end
    return list
end
function M.read_world(io,map)
    local r=io.r
    local t={}
    for k=0,54 do t[k]=r(0x0521+k) end
    local pad15,pad3e
    if io.rom83 then
        local ok=pcall(function()
            local a,b={}, {}
            for k=1,15 do a[k]=io.rom83(0xD449+k);b[k]=io.rom83(0xD459+k) end
            for k=1,15 do if a[k]==nil or a[k]>3 or b[k]==nil or b[k]>3 then error('Tabelle') end end
            pad15,pad3e=a,b
        end)
        if not ok then pad15,pad3e=nil,nil end
    end
    return M.new_world({map=map or M.read_map(io),rb=io.rom,rng=t,rng_idx=r(0x0559),
        maxim={x=r(0x06BA),y=r(0x06E2),f=r(0x0692)},enemies=M.read_enemies(io),pad15=pad15,pad3e=pad3e})
end
-- Adapter fuer BizHawk (memory.*). Skriptbytes werden je Abstand zwischengespeichert (nur im Speicher).
function M.bizhawk_io(memory)
    local cache={}
    local function r(a) return memory.read_u8(a,'WRAM') end
    local function bulk(a,n)
        if memory.read_bytes_as_array then
            local t=memory.read_bytes_as_array(a,n,'WRAM')
            local o={}
            for i=1,n do o[i-1]=t[i] end
            return o
        end
        if memory.readbyterange then
            local t=memory.readbyterange(a,n,'WRAM')
            local o={}
            if t[0]~=nil then for i=0,n-1 do o[i]=t[i] end
            elseif t[a]~=nil then for i=0,n-1 do o[i]=t[a+i] end
            else for i=0,n-1 do o[i]=t[i+1] end end
            if o[n-1]==nil then return nil end
            return o
        end
        return nil
    end
    local function rom(off)
        local v=cache[off]
        if v then return v end
        local a=(M.SCRIPT_BASE+off)&0xFFFF
        if a<0x8000 then return nil end
        local ok,b=pcall(memory.read_u8,0x11*0x8000+(a-0x8000),'CARTROM')
        if not ok then ok,b=pcall(memory.read_u8,0x910000+a,'System Bus') end
        if not ok then return nil end
        cache[off]=b
        return b
    end
    local function rom83(a)
        local ok,b=pcall(memory.read_u8,3*0x8000+(a-0x8000),'CARTROM')
        if not ok then ok,b=pcall(memory.read_u8,0x830000+a,'System Bus') end
        return ok and b or nil
    end
    return {r=r,bulk=bulk,rom=rom,rom83=rom83}
end
-- Skripte lesbar? [DE-ROM] Muster 0B beginnt bei Abstand 0C0 mit Befehl 30.
function M.rom_ok(io)
    local ok,v=pcall(io.rom,0x00C0)
    return ok and v==0x30
end

-- Bot-Hilfe: Maxims Aktionsfolge (Namen 'Up','Down','Left','Right','B'/'wait','Turn..') in steps umwandeln.
-- can(x,y,nx,ny) = Maxim darf gehen (vom Aufrufer). Gesperrter Schritt -> Maxim bleibt (kind 'step', unsicher).
function M.steps_from_actions(x,y,f,names,can)
    local steps={}
    for k,a in ipairs(names) do
        local d=M.DIR_OF[a]
        if d then
            local v=VEC[d]
            local nx,ny=x+v[1],y+v[2]
            if not can or can(x,y,nx,ny) then x,y=nx,ny end
            f=d
            steps[k]={kind='step',x=x,y=y,f=f,held=M.HELD[a]}
        elseif type(a)=='string' and a:sub(1,4)=='Turn' then
            f=M.DIR_OF[a:sub(5)] or f
            steps[k]={kind='turn',x=x,y=y,f=f,held=0}
        else
            steps[k]={kind='B',x=x,y=y,f=f,held=0}
        end
    end
    return steps
end

return M
