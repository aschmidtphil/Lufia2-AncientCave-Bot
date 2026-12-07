-- 02.12.2026 Feldgegner: Bewegungsvorhersage je Muster und Ausweich-/Anlauf-Planung (nur lesen, keine RAM-Schreibzugriffe).
--
-- Quellen:
--  [Community/US] ref.ancientcave.net "Encounters/Patterns" (Muster-Adresse 7E:070A+Platz, Regeln je Muster).
--  [DE gemessen] 199.866 Spielerschritte aus run_*_events.csv (20.11.-02.12.) mit Gegnerlagen je Schritt:
--    * "Proximity" = groessere Achsenentfernung (max(|dx|,|dy|)) zu unserem NEUEN Feld: Muster 13 zieht bis 3
--      in 84 % der Schritte auf uns zu, ab 4 nie (Manhattan-Abstand trennt nicht).
--    * "auf den Spieler zu": meist die Achse mit dem groesseren Abstand (66-80 %), sonst die andere.
--    * 0B 0-0-1 (Pause 2 in 81 %), 1E immer im Uhrzeigersinn zu unserem Schritt, 0D immer entgegengesetzt,
--      16 in Naehe immer weg, 31/34/35 fast jeden Schritt (Hindernislaeufer), weit entfernte Gegner ziehen selten
--      (Raum-Regel der Referenz: "(re)entering a room resets the pattern").
--  [US-Decomp, DE-ROM bytegleich] Kontaktklasse 7F:F8A1 = Spieler[(Blick - Richtung zum Gegner)&6]
--    + Gegner[(Richtung - Gegnerblick + 4)&6]; Spieler zugewandt 127/seitlich 63/Ruecken 0, Gegner abgewandt 0/
--    seitlich -64/zugewandt -128. 7F sicherer Erstschlag, 3F 50 %, BF 50 % Ueberraschung, 80 sichere Ueberraschung.
--  [DE Testraum] steht ein Gegner direkt neben Maxim, loest die naechste Aktion den Kampf aus - mit den Blicken von
--    diesem Moment. Darum zaehlt hier: nach unserem Schritt + Gegnerzug Abstand <= 1 -> Kontakt mit den jetzigen Blicken.
--
-- Blickcodes wie 7E:0692: 0 unten, 2 links, 4 oben, 6 rechts.
local M={}
local VEC={[0]={0,1},[2]={-1,0},[4]={0,-1},[6]={1,0}}
M.VEC=VEC
local function code_of(dx,dy)
    if dx==0 and dy==1 then return 0 elseif dx==-1 and dy==0 then return 2
    elseif dx==0 and dy==-1 then return 4 elseif dx==1 and dy==0 then return 6 end
    return nil
end
M.code_of=code_of
local function cw(c) return (c+2)%8 end   -- im Uhrzeigersinn (Bildschirm): unten->links->oben->rechts
local function ccw(c) return (c+6)%8 end
M.cw,M.ccw=cw,ccw
local function back(c) return (c+4)%8 end
local function cheb(ax,ay,bx,by) return math.max(math.abs(ax-bx),math.abs(ay-by)) end
local function manh(ax,ay,bx,by) return math.abs(ax-bx)+math.abs(ay-by) end
M.cheb=cheb

-- Muster -> Verhalten. rate = Zugwahrscheinlichkeit je Spielerschritt (DE gemessen in der Naehe, Abstand 2-4),
-- wenn die Regel keinen festen Takt vorgibt. wake = ab dieser Proximity (Chebyshev) "wach" (Regel der Referenz).
M.PATTERNS={
    [0x0B]={kind='seq',rate=0.33},                       -- Sequenz 0-0-1, zufaellig (Hydra, Gelees ...)
    [0x26]={kind='random',rate=0.45,axis='h'},           -- 0-1, meist waagerecht (Spinne, Ramia)
    [0x2B]={kind='random',rate=0.40},                    -- 0-0-1-2-1 (Stachel, Tengu)
    [0x33]={kind='random',rate=0.30},                    -- Zombie (Tuer-Regel unbekannt -> zufaellig)
    [0x22]={kind='random',rate=0.25},                    -- Kuerbiskopf (teleportiert gelegentlich)
    [0x2A]={kind='random',rate=0.45},                    -- zieht zu anderen Gegnern (Index unbekannt)
    [0x2F]={kind='random',rate=0.50,axis='v'},           -- Aal
    [0x38]={kind='cycle',rate=0.85},                     -- L3 U3 R3 D3 (Riesenpilz)
    [0x2E]={kind='cycle',rate=0.85},                     -- R8 D8 L8 U8 (Minotaurus)
    [0x0E]={kind='static'},                              -- Blauer Mimic, Geisterschiff
    [0x0F]={kind='toward',rate=0.15},                    -- 24,6 % ein Schritt zu uns, sonst 0-0
    [0x0C]={kind='toward',rate=0.75,steps=2},            -- Meuchler: Verzoegerung, 2 Schritte zu uns
    [0x10]={kind='toward',rate=0.85,mix=0.5},            -- 1-1: erst zu uns, dann zufaellig (Samurai, Garbost)
    [0x14]={kind='line',rate=0.30,axis='h',line='x'},    -- Bueffel: gleiche Spalte -> 2 Schritte, sonst waagerecht
    [0x15]={kind='line',rate=0.30,axis='v',line='y'},    -- Eisengolem/Glotzer: gleiche Zeile -> 2, sonst senkrecht
    [0x29]={kind='near_toward',wake=2,rate=0.60,idle=0.25,axis='v'},
    [0x28]={kind='near_toward',wake=2,rate=0.50,idle=0.25,axis='h'},
    [0x23]={kind='toward',rate=0.45,axis='h'},
    [0x16]={kind='shy',rate=0.55},                       -- Fledermaus, Kobold: in Naehe weg, sonst 0-0-1 zu uns
    [0x13]={kind='near_toward',wake=3,rate=0.85},        -- Wildpferd ...: bis 3 zu uns, sonst nichts
    [0x17]={kind='near_toward',wake=3,rate=0.85,sticky=true}, -- Mimic, Medusa ...: einmal wach -> immer zu uns
    [0x1C]={kind='near_toward',wake=4,rate=0.60,sticky=true}, -- Zyklop, Ent (Sicht 4)
    [0x1D]={kind='near_toward',wake=4,rate=0.50,steps=2},     -- Goldgolem (Sicht 4, 2 Schritte)
    [0x1B]={kind='away',rate=0.45},                      -- Echse, Kloetze: weg von uns
    [0x2C]={kind='near_toward',wake=3,rate=0.80,idle=0.30,away=true}, -- Hund ...: bis 3 zu uns, sonst weg
    [0x31]={kind='wall',rate=0.85,order={'ccw','fwd','cw','back'}}, -- Hindernislaeufer
    [0x34]={kind='wall',rate=0.95,turn='cw'},
    [0x35]={kind='wall',rate=0.95,turn='ccw'},
    [0x36]={kind='wall',rate=0.95,turn='both'},
    -- Relativlaeufer: Richtung fest (DE 100 %), aber nicht jeder Schritt bewegt sie (DE in Naehe 0,5-0,65).
    [0x0D]={kind='relative',turn='back',rate=0.55},      -- entgegengesetzt zu unserem Schritt (Troll ...)
    -- 04.12. [DE Gegnervorhersage F7, 76/76 + 9/9; Nutzer: "76/76 ist sicher"]: zieht bei JEDEM Schritt (Nahbereich).
    -- Die fruehere 0,70 stammte aus Bot-Logs (Lesezeitpunkt/zweigeteilte Zuege vermutet). Weit weg (>8) gilt FAR_RATE.
    [0x1E]={kind='relative',turn='cw',rate=1.0},         -- im Uhrzeigersinn zu unserem Schritt (Skorpion, Waldpilz ...)
    [0x24]={kind='random',rate=0.30},
    [0x27]={kind='random',rate=0.30},                    -- teleportiert bei Naehe 4 (2 Felder neben uns)
}
local DEFAULT={kind='random',rate=0.30}
M.FAR_RATE=0.10 -- Proximity > 8: meist anderer Raum, zieht selten (DE 0,03-0,19)

local function add(out,x,y,face,p,extra)
    if p<=0 then return end
    for _,o in ipairs(out) do
        if o.x==x and o.y==y and o.face==face then o.p=o.p+p;return end
    end
    local o={x=x,y=y,face=face,p=p}
    if extra then for k,v in pairs(extra) do o[k]=v end end
    out[#out+1]=o
end
-- Ein (oder zwei) Schritte in Richtung c; gesperrt -> stehen, Blick in die Richtung (DE: "gegen Wand nur Drehung").
local function go(out,e,c,p,steps,pass)
    local x,y=e.x,e.y
    for _=1,steps or 1 do
        local v=VEC[c]
        if pass(x,y,x+v[1],y+v[2]) then x,y=x+v[1],y+v[2] else break end
    end
    add(out,x,y,c,p,e.keep)
end
-- Richtungen, die den Abstand zum Spieler verkleinern (bzw. vergroessern), mit Gewicht fuer die groessere Achse.
local function toward_dirs(e,px,py,away,axis)
    local dx,dy=px-e.x,py-e.y
    if away then dx,dy=-dx,-dy end
    local list={}
    local hx=dx>0 and 6 or dx<0 and 2 or nil
    local vy=dy>0 and 0 or dy<0 and 4 or nil
    if axis=='h' then vy=nil elseif axis=='v' then hx=nil end
    if hx and vy then
        local big_h=math.abs(dx)>=math.abs(dy)
        list[#list+1]={hx,big_h and 0.7 or 0.3};list[#list+1]={vy,big_h and 0.3 or 0.7}
    elseif hx then list[1]={hx,1}
    elseif vy then list[1]={vy,1}
    elseif away then -- genau auf uns (gleiches Feld) -> zufaellig
        for _,c in ipairs({0,2,4,6}) do list[#list+1]={c,0.25} end
    end
    return list
end
-- Ein oder zwei Schritte zu uns hin (bzw. weg); der zweite Schritt waehlt seine Richtung neu.
local function chase(out,e,px,py,p,steps,pass,away,axis)
    for _,d in ipairs(toward_dirs(e,px,py,away,axis)) do
        local v=VEC[d[1]]
        if pass(e.x,e.y,e.x+v[1],e.y+v[2]) then
            local e2={x=e.x+v[1],y=e.y+v[2],keep=e.keep}
            if (steps or 1)>=2 and not (e2.x==px and e2.y==py) then
                local dirs2=toward_dirs(e2,px,py,away,axis)
                if #dirs2==0 then add(out,e2.x,e2.y,d[1],p*d[2],e.keep) end
                for _,d2 in ipairs(dirs2) do go(out,e2,d2[1],p*d[2]*d2[2],1,pass) end
            else add(out,e2.x,e2.y,d[1],p*d[2],e.keep) end
        else add(out,e.x,e.y,d[1],p*d[2],e.keep) end
    end
end
local function random_dirs(axis)
    if axis=='h' then return {{2,0.45},{6,0.45},{0,0.05},{4,0.05}} end
    if axis=='v' then return {{0,0.45},{4,0.45},{2,0.05},{6,0.05}} end
    return {{0,0.25},{2,0.25},{4,0.25},{6,0.25}}
end

-- e: {x,y,face,pattern,timer,active}; ctx: {px,py (unser Feld NACH dem Schritt), step (Blickcode unseres Schritts
-- oder nil bei Schlag/Warten), pass(x,y,nx,ny) fuer Gegnerschritte}. Liefert Liste {x,y,face,p}.
function M.step(e,ctx)
    local out={}
    local pass=ctx.pass or function() return true end
    local P=M.PATTERNS[e.pattern or -1] or DEFAULT
    local face=e.face or 0
    local prox=cheb(e.x,e.y,ctx.px,ctx.py)
    local kind=P.kind
    local function stay(p) add(out,e.x,e.y,face,p,e.keep) end
    if kind=='static' then stay(1);return out end
    if kind=='relative' then
        -- zieht nur, wenn wir uns bewegt haben; Richtung relativ zu unserem Schritt (DE 100 %).
        if ctx.step==nil then stay(1);return out end
        local c=P.turn=='cw' and cw(ctx.step) or back(ctx.step)
        local v=VEC[c]
        local rate=prox>8 and M.FAR_RATE or (P.rate or 1)
        if pass(e.x,e.y,e.x+v[1],e.y+v[2]) then add(out,e.x+v[1],e.y+v[2],c,rate,e.keep);stay(1-rate) else stay(1) end
        return out
    end
    if prox>8 and not e.active then
        -- weit weg (meist anderer Raum): selten, dann zufaellig
        stay(1-M.FAR_RATE)
        for _,d in ipairs(random_dirs()) do go(out,e,d[1],M.FAR_RATE*d[2],1,pass) end
        return out
    end
    local rate=P.rate or 0.3
    -- Takt aus dem Zeitgeber 7F:E3C6 [DE Testraum, Muster 0B]: 1 = zieht mit unserer naechsten Aktion;
    -- danach 0 -> 2 -> 1 (Folge 0-0-1). Fortschreibung in M.next_timer.
    if kind=='seq' and e.timer~=nil then rate=(e.timer==1) and 0.9 or 0.05 end
    if kind=='wall' then
        -- Hindernislaeufer: Blick bestimmt den Weg (deterministisch bis auf die Zugrate).
        local function free(c) local v=VEC[c];return pass(e.x,e.y,e.x+v[1],e.y+v[2]) end
        local tried
        if P.order then
            for _,w in ipairs(P.order) do
                local c=w=='ccw' and ccw(face) or w=='fwd' and face or w=='cw' and cw(face) or back(face)
                if free(c) then tried=c;break end
            end
        elseif free(face) then tried=face
        else
            local turns=P.turn=='both' and {cw,ccw} or {P.turn=='cw' and cw or ccw}
            local share=1/#turns
            for _,t in ipairs(turns) do
                local c=face
                for _=1,3 do c=t(c);if free(c) then break end end
                if free(c) then go(out,e,c,rate*share,1,pass) else add(out,e.x,e.y,c,rate*share,e.keep) end
            end
            stay(1-rate);return out
        end
        if tried then go(out,e,tried,rate,1,pass) else add(out,e.x,e.y,face,rate,e.keep) end
        stay(1-rate);return out
    end
    if kind=='cycle' then
        go(out,e,face,rate*0.8,1,pass);go(out,e,cw(face),rate*0.2,1,pass);stay(1-rate);return out
    end
    if kind=='line' then
        local on_line=(P.line=='x' and e.x==ctx.px) or (P.line=='y' and e.y==ctx.py)
        if on_line then
            chase(out,e,ctx.px,ctx.py,0.9,2,pass)
            stay(0.1);return out
        end
        chase(out,e,ctx.px,ctx.py,rate,1,pass,false,P.axis)
        stay(1-rate);return out
    end
    if kind=='near_toward' then
        local awake=prox<=(P.wake or 3) or (P.sticky and e.active)
        if awake then
            chase(out,e,ctx.px,ctx.py,rate,P.steps,pass)
            stay(1-rate);return out
        end
        local idle=P.idle or 0
        if idle>0 then
            chase(out,e,ctx.px,ctx.py,idle,1,pass,P.away,(not P.away) and P.axis or nil)
        end
        stay(1-idle);return out
    end
    if kind=='toward' then
        local mix=P.mix or 0
        chase(out,e,ctx.px,ctx.py,rate*(1-mix),P.steps,pass,false,P.axis)
        if mix>0 then for _,d in ipairs(random_dirs()) do go(out,e,d[1],rate*mix*d[2],1,pass) end end
        stay(1-rate);return out
    end
    if kind=='shy' then
        -- Muster 16: gleiche Zeile/Spalte -> quer ausweichen; in Naehe (<=1 je Achse) weg; sonst 0-0-1 zu uns.
        local dirs
        if e.y==ctx.py then dirs={{0,0.5},{4,0.5}}
        elseif e.x==ctx.px then dirs={{2,0.5},{6,0.5}}
        elseif prox<=3 then dirs=toward_dirs(e,ctx.px,ctx.py,true)
        else dirs=toward_dirs(e,ctx.px,ctx.py) end
        for _,d in ipairs(dirs) do go(out,e,d[1],rate*d[2],1,pass) end
        stay(1-rate);return out
    end
    if kind=='away' then
        local n=prox<=2 and 2 or 1
        chase(out,e,ctx.px,ctx.py,rate,n,pass,true)
        stay(1-rate);return out
    end
    -- zufaellig (seq/random)
    for _,d in ipairs(random_dirs(P.axis)) do go(out,e,d[1],rate*d[2],1,pass) end
    stay(1-rate)
    return out
end

-- Kontaktklasse aus Blicken (Spieler pf, Gegner ef) und Lage. Gleiches Feld: als stuende der Spieler links daneben.
-- Liefert Klasse ('7F','3F','normal','BF','80') und Schlechtigkeit 0..1.
local BAD={['7F']=0,['3F']=0.25,normal=0.5,BF=0.75,['80']=1}
M.BAD=BAD
function M.contact_class(pf,px,py,ef,ex,ey)
    local dx,dy=ex-px,ey-py
    if dx==0 and dy==0 then dx,dy=1,0 end
    local d=code_of(dx,dy)
    if not d then return nil end
    local pd=(pf-d)%8
    local pv=pd==0 and 127 or pd==4 and 0 or 63
    local ed=(d-ef+4)%8
    local ev=ed==4 and 0 or ed==0 and -128 or -64
    local s=pv+ev
    local cls=s==127 and '7F' or s==63 and '3F' or s==-65 and 'BF' or s==-128 and '80' or 'normal'
    return cls,BAD[cls]
end
-- Zeitgeber nach einer unserer Aktionen (nur Muster 0B belegt): 1 -> 0 (zieht), 0 -> 2, 2 -> 1.
function M.next_timer(pattern,t)
    if t==nil or (M.PATTERNS[pattern or -1] or {}).kind~='seq' then return nil end
    if t==1 then return 0 elseif t==0 then return 2 elseif t==2 then return 1 end
    return nil
end
local function touching(px,py,o,wide)
    if manh(px,py,o.x,o.y)<=1 then return o.x,o.y end
    if wide and manh(px,py,o.x+1,o.y)<=1 then return o.x+1,o.y end
    return nil
end

-- Verteilung eines Gegners einen Schritt weiter (wir stehen danach bei me={x,y,face,step}).
-- Liefert neue Verteilung (ohne Kontaktzweige, nicht normiert = "noch kein Kontakt"), Kontaktmasse, mittlere Schlechtigkeit.
local function advance(e,dist,timer,me,pass)
    local nxt={}
    local hit,bad=0,0
    local P=M.PATTERNS[e.pattern or -1] or {}
    for _,s in ipairs(dist) do
        local act=s.active or (cheb(s.x,s.y,me.x,me.y)<=(P.wake or 0))
        local es={x=s.x,y=s.y,face=s.face,pattern=e.pattern,timer=timer,active=act}
        for _,o in ipairs(M.step(es,{px=me.x,py=me.y,step=me.step,pass=pass})) do
            local p=s.p*o.p
            local tx,ty=touching(me.x,me.y,o,e.wide)
            if tx then
                local _,b=M.contact_class(me.face,me.x,me.y,o.face,tx,ty)
                hit=hit+p;bad=bad+p*(b or 0.5)
            elseif p>=0.01 then -- unwahrscheinliche Zweige abschneiden (Laufzeit)
                local merged=false
                for _,q in ipairs(nxt) do
                    if q.x==o.x and q.y==o.y and q.face==o.face then q.p=q.p+p;merged=true;break end
                end
                if not merged then nxt[#nxt+1]={x=o.x,y=o.y,face=o.face,p=p,active=act} end
            end
        end
    end
    return nxt,hit,hit>0 and bad/hit or 0
end
M.advance=advance

-- Aktionen: 4 Schritte + 'wait' (Schlag ins Leere: Gegner ziehen, wir bleiben).
M.ACTIONS={{name='Up',c=4},{name='Right',c=6},{name='Down',c=0},{name='Left',c=2},{name='wait'}}
local function memo(f)
    local c={}
    return function(x,y,nx,ny)
        local k=((y*128+x)*128+ny)*128+nx
        local v=c[k]
        if v==nil then v=f(x,y,nx,ny) and true or false;c[k]=v end
        return v
    end
end
-- Beste erste Aktion ueber alle Folgen der Laenge H (Baumsuche, offene Schleife; nach jedem Schritt neu geplant).
-- opts: x,y,face, enemies{x,y,face,pattern,timer,wide,active,slot}, H, can(x,y,nx,ny) fuer uns, epass fuer Gegner,
-- dist(x,y) Schritte zum Ziel, cost (Kampf), bad_w (Ueberraschungsgewicht), want(e) Ziel-Gegner + want_cost,
-- progress_w (Wert je Schritt naeher am Ziel), wait_cost. Liefert bestes {name,score,contact,cost,progress} und je
-- erster Aktion das beste Ergebnis.
function M.plan(opts)
    local H=opts.H or 3
    local enemies=opts.enemies or {}
    local can,epass=memo(opts.can),memo(opts.epass or function() return true end)
    local bad_w,base,want_cost=opts.bad_w or 2,opts.cost or 1,opts.want_cost or -1
    local pw,wc=opts.progress_w or 0.15,opts.wait_cost or 0.05
    local d0=opts.dist and opts.dist(opts.x,opts.y)
    local wants={}
    for i,e in ipairs(enemies) do wants[i]=opts.want and opts.want(e) or false end
    local best_by_first={}
    -- S[i] = Masse "Gegner i hat noch keinen Kontakt"; Erstkontakt von i bei k ~ hit_i(k) * prod_{j~=i} S_j(k-1).
    local function rec(depth,x,y,face,dists,timers,S,cost,waits,first)
        if depth==H then
            local progress=0
            if opts.dist then
                local d1=opts.dist(x,y)
                if d0 and d1 then progress=d0-d1 else progress=-1 end
            end
            local alive=1
            for i=1,#enemies do alive=alive*S[i] end
            local score=cost-pw*progress+wc*waits
            local b=best_by_first[first]
            if not b or score<b.score then
                best_by_first[first]={score=score,contact=1-alive,cost=cost,progress=progress,name=first}
            end
            return
        end
        for _,a in ipairs(M.ACTIONS) do
            local nx,ny,nf,step=x,y,face,nil
            local ok=true
            if a.c then
                local v=VEC[a.c]
                if can(x,y,x+v[1],y+v[2]) then nx,ny,nf,step=x+v[1],y+v[2],a.c,a.c else ok=false end
            end
            if ok then
                local me={x=nx,y=ny,face=nf,step=step}
                local nd,nt,nS={}, {}, {}
                local c=cost
                local hits={}
                for i,e in ipairs(enemies) do
                    local d2,hit,bad=advance(e,dists[i],timers[i],me,epass)
                    nd[i]=d2;nt[i]=M.next_timer(e.pattern,timers[i])
                    hits[i]={hit,bad}
                end
                for i=1,#enemies do
                    local hit,bad=hits[i][1],hits[i][2]
                    if hit>0 then
                        local others=1
                        for j=1,#enemies do if j~=i then others=others*S[j] end end
                        c=c+hit*others*((wants[i] and want_cost or base)+bad_w*bad)
                    end
                    nS[i]=S[i]-hit
                    if nS[i]<0 then nS[i]=0 end
                end
                rec(depth+1,nx,ny,nf,nd,nt,nS,c,waits+(a.c and 0 or 1),first or a.name)
            end
        end
    end
    local dists,timers,S={}, {}, {}
    for i,e in ipairs(enemies) do
        dists[i]={{x=e.x,y=e.y,face=e.face or 0,p=1,active=e.active}}
        timers[i]=e.timer;S[i]=1
    end
    rec(0,opts.x,opts.y,opts.face or 0,dists,timers,S,0,0,nil)
    local best
    for name,r in pairs(best_by_first) do
        if not best or r.score<best.score or (r.score==best.score and name<best.name) then best=r end
    end
    return best,best_by_first
end
return M
