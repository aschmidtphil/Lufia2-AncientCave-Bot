-- LUFIA II (DE) - Treppen-Sprinter v1.2 / BizHawk 2.11.1
-- Ziel: nur die Treppe erreichen, Kaempfe durch Flucht verlassen.
-- Beobachtet WRAM, SCHREIBT NICHT in den Spielspeicher. Joypad-Steuerung aktiv.
-- Exakt EIN steuerndes Lua-Skript gleichzeitig starten!
-- Getestete Speicher-Formel: Tile(x,y)=WRAM[0x4000+y*96+x].
-- Grenzwerte/Passierbarkeit sind Heuristiken. Unbekannte Kacheln werden gesperrt.
-- WARNUNG: Flee kann misslingen; nach Fehlschlaegen wird angehalten.

local CFG = {
    MAX_FLOORS = 20,                 -- Sicherheitslimit, kein automatischer Savestate-Reset
    MAX_ACTIONS = 3500,              -- pro Skriptstart
    MOVE_HOLD_MAX = 25,
    DOOR_EXTRA_TRIES = 4,             -- Tueren brauchen teils mehr als einen Bewegungsimpuls
    INIT_WAIT_FRAMES = 900,          -- Treppenheader 0,0 beim Start noch nicht bereit             -- Frames fuer 1 Kachel maximal
    RELEASE_FRAMES = 8,
    DOOR_WAIT_FRAMES = 12,
    GRASS_TURN_FRAMES = 2,
    GRASS_B_FRAMES = 3,
    GRASS_WAIT_FRAMES = 14,
    FLIGHT_START_DELAY = 90,
    FLIGHT_DOWN_FRAMES = 90,
    FLIGHT_CONFIRM_FRAMES = 3,
    FLIGHT_WAIT_FRAMES = 210,
    FLIGHT_MAX_TRIES = 3,
    TRANSITION_WAIT_FRAMES = 240,
    MAX_NO_PROGRESS = 16,
    LOG_EVERY_ACTION = true,
    DISPLAY_OVERLAY = true,
    -- Startet direkt aus der AKTUELLEN voll geladenen Etage.
    -- KEIN savestate.loadslot und KEIN automatischer Neustart.
}

local W, H = 96, 84
local DIRS = {
    {name='Up',dx=0,dy=-1}, {name='Right',dx=1,dy=0},
    {name='Down',dx=0,dy=1}, {name='Left',dx=-1,dy=0},
}
local function r(a) return memory.read_u8(a, 'WRAM') end
local function pos() return r(0x06BA),r(0x06E2) end
local function stairs() return r(0x1E6AB),r(0x1E6AC) end
local function spawn() return r(0x1E6A9),r(0x1E6AA) end
local function battle() return r(0x0A13)==0xFF end
local function valid(x,y) return x>=0 and x<W and y>=0 and y<H end
local function tile(x,y)
    if not valid(x,y) then return nil end
    return r(0x4000 + y*W + x)
end
local function key(x,y) return y*W+x end
local function log(s)
    if console and console.log then console.log('[TREPPE] '..s) else print('[TREPPE] '..s) end
end
local state={floor=1,actions=0,battles=0,blocked={},edgefails={},failures=0,last='Start',goalx=-1,goaly=-1}
local function overlay()
    if not CFG.DISPLAY_OVERLAY then return end
    local x,y=pos();local gx,gy=stairs()
    gui.text(4,10,string.format('TREPPEN-SPRINTER | Etage %d',state.floor))
    gui.text(4,24,string.format('Maxim (%d,%d) => Treppe (%d,%d)',x,y,gx,gy))
    gui.text(4,38,string.format('Aktionen %d | Kaempfe %d',state.actions,state.battles))
    gui.text(4,52,state.last)
end
local function frame(buttons)
    joypad.set(buttons or {},1)
    overlay()
    emu.frameadvance()
end
local function idle(n)
    for _=1,n do frame({}) end
end
local function hold(buttons,n)
    for _=1,n do frame(buttons) end
end
local function md(x,y,a,b) return math.abs(x-a)+math.abs(y-b) end

-- Die 0x20-Kachel erscheint sowohl an Waenden als auch an Tueren.
-- Hohe Kosten: nur betreten, wenn wirklich notwendig. Erfolgloser Versuch sperrt die Kante.
-- 0x10 ist ueberwiegend Wand, kann aber die Treppe selbst tragen.
local function cost(v,x,y,gx,gy)
    if x==gx and y==gy then return 1 end
    if v==0x00 or v==0x01 or v==0x11 or v==0x21 then return 1 end
    if v==0x08 or v==0x18 then return 5 end -- Gras abschlagen
    if v==0x20 then return 17 end -- moegliche geschlossene Tuer ODER Wand
    return nil -- u.a. 10, 30, 03 (Truhe), 02, unbekannte Daten
end
local function edgekey(x,y,dir) return tostring(key(x,y))..'/'..dir.name end
local function heuristic(x,y,gx,gy) return md(x,y,gx,gy) end

-- A* mit binaerem Heap; wird nach jedem Schritt neu gerechnet.
local function route(sx,sy,gx,gy)
    if not valid(sx,sy) or not valid(gx,gy) then return nil,'Koordinaten ungueltig' end
    local start, target = key(sx,sy), key(gx,gy)
    if start==target then return {},nil end
    local heap={}
    local function push(item)
        local i=#heap+1
        while i>1 do
            local parent=math.floor(i/2)
            if heap[parent].f<=item.f then break end
            heap[i]=heap[parent]; i=parent
        end
        heap[i]=item
    end
    local function pop()
        local out=heap[1];local last=heap[#heap];heap[#heap]=nil
        if #heap>0 then
            local i=1
            while i*2<=#heap do
                local c=i*2
                if c<#heap and heap[c+1].f<heap[c].f then c=c+1 end
                if last.f<=heap[c].f then break end
                heap[i]=heap[c];i=c
            end
            heap[i]=last
        end
        return out
    end
    local best, came, stepdir = {[start]=0}, {}, {}
    push({id=start,x=sx,y=sy,g=0,f=heuristic(sx,sy,gx,gy)})
    local iters=0
    while #heap>0 and iters<9000 do
        iters=iters+1
        local p=pop()
        if p.g==best[p.id] then
            if p.id==target then
                local result={};local n=target
                while n~=start do
                    table.insert(result,1,stepdir[n])
                    n=came[n]
                    if not n then return nil,'Pfad-Rekonstruktion fehlgeschlagen' end
                end
                return result,nil
            end
            for _,dir in ipairs(DIRS) do
                local nx,ny=p.x+dir.dx,p.y+dir.dy
                if valid(nx,ny) and not state.blocked[edgekey(p.x,p.y,dir)] then
                    local c=cost(tile(nx,ny),nx,ny,gx,gy)
                    if c then
                        local nk=key(nx,ny);local ng=p.g+c
                        if ng < (best[nk] or math.huge) then
                            best[nk]=ng;came[nk]=p.id;stepdir[nk]=dir
                            push({id=nk,x=nx,y=ny,g=ng,f=ng+heuristic(nx,ny,gx,gy)})
                        end
                    end
                end
            end
        end
    end
    return nil,'Kein Pfad mit aktueller Passierbarkeits-Heuristik'
end

-- Schon aus v3: Down halten, Down+A kurz bestaetigen.
-- Nicht jedes Fluchtmenue muss gleich funktionieren, daher begrenzte Versuche.
local function flee()
    state.battles=state.battles+1
    state.last='KAMPF: Fluchtversuch'; log('Kampf '..state.battles..' | Flucht')
    idle(CFG.FLIGHT_START_DELAY)
    if not battle() then return true end
    for attempt=1,CFG.FLIGHT_MAX_TRIES do
        hold({Down=true},CFG.FLIGHT_DOWN_FRAMES)
        hold({Down=true,A=true},CFG.FLIGHT_CONFIRM_FRAMES)
        idle(CFG.FLIGHT_WAIT_FRAMES)
        if not battle() then
            log('Kampf nach Fluchtversuch '..attempt..' beendet (Ausgang nicht eindeutig)')
            idle(35)
            return true
        end
        log('Fluchtversuch '..attempt..' ohne Ende des Kampfmarkers')
    end
    error('Flucht nicht bestaetigt; Bot aus Sicherheitsgruenden angehalten.')
end

local function grass_cut(x,y,dir)
    local tx,ty=x+dir.dx,y+dir.dy
    local before=tile(tx,ty)
    if before~=0x08 and before~=0x18 then return true end
    state.last='Gras bei '..tx..','..ty
    log(string.format('Gras %d,%d (%02X): B',tx,ty,before))
    -- Antippen der Richtung richtet Maxim aus (kann je nach Eingabetiming bewegen).
    hold({[dir.name]=true},CFG.GRASS_TURN_FRAMES)
    idle(5)
    local nx,ny=pos()
    if nx~=x or ny~=y then return true end -- bewegt: naechste Runde neu planen
    hold({B=true},CFG.GRASS_B_FRAMES) -- SNES B, unabhaengig von Tastaturbelegung
    idle(CFG.GRASS_WAIT_FRAMES)
    local after=tile(tx,ty)
    if after==0x08 or after==0x18 then
        log('Gras noch da; erneut pruefen. (B in BizHawk belegt?)')
        return false
    end
    log(string.format('Gras entfernt: %02X -> %02X',before,after or 0))
    return true
end

local function do_move(dir,gx,gy)
    local x,y=pos()
    local tx,ty=x+dir.dx,y+dir.dy
    if not valid(tx,ty) then return 'blocked' end
    local v=tile(tx,ty)
    if v==0x08 or v==0x18 then
        grass_cut(x,y,dir)
        if battle() then return 'battle' end
        local nx,ny=pos()
        if nx~=x or ny~=y then return 'moved' end
        if tile(tx,ty)==0x08 or tile(tx,ty)==0x18 then
            return 'retry'
        end
    end
    state.last='Laufen '..dir.name
    -- Bei 0x20 (oft Tueren, gelegentlich Wand) wiederholte, getrennte
    -- Bewegungspulse. Die Tueroeffnung und der eigentliche Schritt koennen
    -- zwei getrennte Tasteneingaben erfordern.
    local tries=(v==0x20) and CFG.DOOR_EXTRA_TRIES or 2
    for attempt=1,tries do
        for _=1,CFG.MOVE_HOLD_MAX do
            frame({[dir.name]=true})
            if battle() then return 'battle' end
            local nx,ny=pos()
            if nx~=x or ny~=y then
                idle(CFG.RELEASE_FRAMES)
                return 'moved'
            end
        end
        idle(CFG.DOOR_WAIT_FRAMES)
        if battle() then return 'battle' end
        local nx,ny=pos()
        if nx~=x or ny~=y then return 'moved' end
        if v==0x20 then
            log(string.format('Tuer/Wand? bei (%d,%d), Versuch %d/%d, Zielwert=%02X',
                tx,ty,attempt,tries,tile(tx,ty) or 0))
        end
    end
    -- Nicht blind A druecken: A koennte eine Truhe/Dialog oeffnen, obwohl
    -- der Treppensprinter diese Objekte ignorieren soll.
    return 'blocked'
end

local function signature()
    local gx,gy=stairs();local sx,sy=spawn()
    return string.format('%d,%d/%d,%d',gx,gy,sx,sy)
end
local function await_floor(old_sig,oldx,oldy)
    state.last='Treppe / Etagenwechsel'
    log('Treppe erreicht/ausgeloest: warte auf neue Etage ...')
    for i=1,CFG.TRANSITION_WAIT_FRAMES do
        frame({})
        if battle() then return 'battle' end
        local x,y=pos()
        if signature()~=old_sig and valid(x,y) and md(x,y,oldx,oldy)>3 then
            idle(30)
            return 'floor'
        end
    end
    return 'unknown'
end

log('Treppen-Sprinter v1.2 gestartet. Kein Savestate-Reset, aktuelle Etage.')
log('Nur Sprinter als steuerndes Lua-Skript benutzen; Lab/Overlay optional.')
local old_sig=signature()
local x0,y0=pos()
local gx0,gy0=stairs()
local function ready()
    local px,py=pos()
    local tx,ty=stairs()
    local ox,oy=spawn()
    return valid(px,py) and valid(tx,ty) and not (tx==0 and ty==0)
        and valid(ox,oy) and not (ox==0 and oy==0)
        and not battle()
end
if not ready() then
    log('Treppenkoordinaten noch nicht gueltig (z.B. 0,0). Warte auf geladene Etage ...')
    for i=1,CFG.INIT_WAIT_FRAMES do
        frame({})
        if ready() then break end
    end
end
assert(ready(), 'Keine voll geladene Ahnenhoehlen-Etage erkannt: bitte im Dungeon starten.')
old_sig=signature()
x0,y0=pos();gx0,gy0=stairs()
log(string.format('Start (%d,%d), Treppe (%d,%d); RAM-Treppe wird bei jedem Schritt neu gelesen.',x0,y0,gx0,gy0))

while state.actions < CFG.MAX_ACTIONS and state.floor<=CFG.MAX_FLOORS do
    if battle() then flee() end
    local x,y=pos();local gx,gy=stairs()
    if not valid(x,y) or not valid(gx,gy) then
        state.last='Uebergang: warte'
        idle(30)
    else
        if signature()~=old_sig then
            log('Header-Ziel geaendert: '..old_sig..' -> '..signature())
            old_sig=signature();state.blocked={};state.edgefails={};state.failures=0
            state.floor=state.floor+1
        end
        local path,reason=route(x,y,gx,gy)
        if not path then
            log('STOP: '..reason..string.format(' | pos=(%d,%d) stair=(%d,%d)',x,y,gx,gy))
            error('Pfad nicht gefunden; keine zufaelligen Bewegungen ausgefuehrt.')
        end
        if #path==0 then
            local outcome=await_floor(old_sig,x,y)
            if outcome=='battle' then flee()
            elseif outcome=='floor' then
                local ns=signature()
                log('Neue Etage erkannt: '..ns)
                state.floor=state.floor+1
                old_sig=ns
                state.blocked={};state.edgefails={};state.failures=0
            else
                -- Auf dem Trigger oder im Ladebildschirm. Nicht blind weiterlaufen.
                error('Auf Treppe, aber kein abgeschlossener Wechsel in Wartefrist.')
            end
        else
            local dir=path[1]
            if CFG.LOG_EVERY_ACTION then
                log(string.format('Pos=(%d,%d) Ziel=(%d,%d) Pfad=%d | %s -> %02X',
                  x,y,gx,gy,#path,dir.name,tile(x+dir.dx,y+dir.dy) or 0))
            end
            local result=do_move(dir,gx,gy)
            state.actions=state.actions+1
            if result=='battle' then
                flee();state.failures=0
            elseif result=='moved' then
                state.failures=0
                local nx,ny=pos()
                if md(nx,ny,x,y)>4 or signature()~=old_sig then
                    log('Moeglicher Stockwerkswechsel '..x..','..y..' -> '..nx..','..ny)
                    -- abwarten bis die neuen Kartenwerte stabil sind
                    idle(55)
                end
            else
                state.failures=state.failures+1
                if result=='blocked' then
                    local ek=edgekey(x,y,dir)
                    local n=(state.edgefails[ek] or 0)+1
                    state.edgefails[ek]=n
                    -- Eine Wand nicht ewig probieren; bei einer moeglichen Tuer
                    -- laenger testen, bevor man den Weg endgueltig ausschliesst.
                    local v=tile(x+dir.dx,y+dir.dy)
                    local maxfailed=(v==0x20) and 2 or 1
                    if n>=maxfailed then
                        state.blocked[ek]=true
                        log(string.format('Kante gesperrt nach %d Pruefung(en): %d,%d %s (Wert %02X)',
                            n,x,y,dir.name,v or 0))
                    else
                        log(string.format('Kante noch nicht gesperrt: %d,%d %s (%d/%d)',
                            x,y,dir.name,n,maxfailed))
                    end
                end
                if state.failures>=CFG.MAX_NO_PROGRESS then
                    error('Zu viele Aktionen ohne Fortschritt; Bot angehalten.')
                end
            end
        end
    end
end
log('Limit erreicht. Aktionen='..state.actions..' Etagen='..state.floor..'.')
joypad.set({},1)
