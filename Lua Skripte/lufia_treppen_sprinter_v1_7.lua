-- LUFIA II (DE) - Treppen-Sprinter v1.7 (Tuermuster A/B) / BizHawk 2.11.1
-- Ziel: nur die Treppe erreichen, Kaempfe durch Flucht verlassen.
-- Beobachtet WRAM, SCHREIBT NICHT in den Spielspeicher. Joypad-Steuerung aktiv.
-- Exakt EIN steuerndes Lua-Skript gleichzeitig starten!
-- Getestete Speicher-Formel: Tile(x,y)=WRAM[0x4000+y*96+x].
-- Grenzwerte/Passierbarkeit sind Heuristiken. Unbekannte Kacheln werden gesperrt.
-- WARNUNG: Flee kann misslingen; nach Fehlschlaegen wird angehalten.

local CFG = {
    TARGET_FLOOR = 10,               -- ab erster beobachteter Etage neun erfolgreiche Wechsel
    MAX_FLOORS = 10,                 -- Stop nach der 10. Etage, kein Savestate-Reset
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
    TRANSITION_WAIT_FRAMES = 900,
    MAP_CHECK_EVERY = 8,       -- mindestens 8 Frames zwischen Plausibilitaetschecks
    MAP_STABLE_CHECKS = 4,    -- vier konsekutive gleiche Checks
    MAP_MIN_STRUCTURE = 12,  -- verhindert vermeintlich fertige leere 00-Karten
    MAP_MIN_KNOWN_RATIO = 0.985, -- Laden: untypische Bytes werden abgewiesen
    MAX_NO_PROGRESS = 16,
    LOG_EVERY_ACTION = true,
    DISPLAY_OVERLAY = true,
    MAP_BORDER_MARGIN = 4, -- Sicherheitsrand um relevante Strukturkacheln
    IGNORE_STATIC_LEFT_STRIP = 6, -- wiederkehrender Sonderbereich x<6
    STOP_ON_EXIT_COORD = true, -- Ausgangs-Teleporter nach Tod (3,7), empirisch
    ENEMY_AVOIDANCE = true, -- nur nachweislich aktive Actor-Slots 8..39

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
local state={floor=1,actions=0,battles=0,blocked={},edgefails={},failures=0,last='Start',goalx=-1,goaly=-1, doors={},doorlanes={},doorportals={},doorcount=0, lastsig='', bounds=nil}
local function overlay()
    if not CFG.DISPLAY_OVERLAY then return end
    local x,y=pos();local gx,gy=stairs()
    gui.text(4,10,string.format('TREPPEN-SPRINTER v1.7 | Etage %d/10',state.floor))
    gui.text(4,24,string.format('Maxim (%d,%d) => Treppe (%d,%d)',x,y,gx,gy))
    gui.text(4,38,string.format('Aktionen %d | Kaempfe %d | Tueren %d',state.actions,state.battles,state.doorcount))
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

-- Zwei Muster im Spiel verifiziert: Durchgang ist die LINKE der zwei Spalten.
-- A: links 20 20 20 20 / rechts 30 20 20 20.
-- B: links 20 20 30 20 / rechts 30 20 20 20.
-- Nur reale Kachelwerte mit dem bekannten Actor-Belegungsbit normalisieren;
-- KEIN allgemeines & 0xFE, weil etwa 03 (Truhe) keine Boden-Kachel ist.
local function basetile(v)
    if v==0x01 then return 0x00 end
    if v==0x11 then return 0x10 end
    if v==0x21 then return 0x20 end
    return v
end
local function scan_doors()
    state.doors={};state.doorlanes={};state.doorportals={};state.doorcount=0
    for y=0,H-4 do
        for x=0,W-2 do
            local a={};local b={}
            for i=0,3 do
                a[i+1]=basetile(tile(x,y+i))
                b[i+1]=basetile(tile(x+1,y+i))
            end
            local right = b[1]==0x30 and b[2]==0x20 and b[3]==0x20 and b[4]==0x20
            local isA = a[1]==0x20 and a[2]==0x20 and a[3]==0x20 and a[4]==0x20
            local isB = a[1]==0x20 and a[2]==0x20 and a[3]==0x30 and a[4]==0x20
            if right and (isA or isB) then
                local typeid=isA and 'A' or 'B'
                local d={x=x,y=y,kind=typeid}
                state.doors[#state.doors+1]=d
                -- Untere und obere Eintrittszellen werden NICHT als Tuer angenommen.
                -- Sondern nur die 4 beobachteten Achsen-Kacheln.
                for i=0,3 do state.doorlanes[key(x,y+i)] = true end
                -- Die erste Kachel vor/nach der vierteiligen Tuer kann 10/11
                -- enthalten (geschlossene Tuer). Sie ist dann trotzdem
                -- laengs passierbar. NUR lokal an erkannten Tueren freigeben.
                if y>0 then state.doorportals[key(x,y-1)] = true end
                if y+4<H then state.doorportals[key(x,y+4)] = true end
                state.doorcount=state.doorcount+1
            end
        end
    end
    log('Tuermuster A/B: '..state.doorcount..' Treffer (einschl. ungepruefter Randkandidaten).')
    for _,d in ipairs(state.doors) do
        log(string.format('  Tuer %s: linke Spur x=%d y=%d..%d',d.kind,d.x,d.y,d.y+3))
    end
end
-- KONSERVATIVE KARTENGRENZE: Das Feld-Grid enthaelt enorme 00-Flaechen,
-- die nicht automatisch Hoehlenboden sind. Wir legen um die tatsaechlichen
-- Wand-/Tuer-Strukturen einer Etage eine begrenzte Navigationsregion.
-- Der wiederkehrende Sonderbereich links (x<6) ist kein erkannter Raum.
-- Das ist bewusst noch KEIN vollstaendiger Raum-/Kollisionsdecoder.
local function scan_bounds()
    local xlo,xhi,ylo,yhi = W,-1,H,-1
    local count=0
    for y=0,H-1 do
        for x=CFG.IGNORE_STATIC_LEFT_STRIP,W-1 do
            local b=basetile(tile(x,y))
            if b==0x10 or b==0x20 or b==0x30 or b==0x18 or b==0x28 then
                count=count+1
                if x<xlo then xlo=x end
                if x>xhi then xhi=x end
                if y<ylo then ylo=y end
                if y>yhi then yhi=y end
            end
        end
    end
    local px,py=pos(); local gx,gy=stairs(); local sx,sy=spawn()
    -- Nicht vorzeitig einengen, wenn der Etagen-Header weiter reicht als
    -- die aktuell dargestellten Wandattribute.
    if count<CFG.MAP_MIN_STRUCTURE or xhi<0 then
        state.bounds=nil
        log('WARNUNG: keine belastbare Strukturbegrenzung; sichere Suche nur mit sonstigen Regeln')
        return
    end
    for _,v in ipairs({{px,py},{gx,gy},{sx,sy}}) do
        if valid(v[1],v[2]) then
            xlo=math.min(xlo,v[1]); xhi=math.max(xhi,v[1])
            ylo=math.min(ylo,v[2]); yhi=math.max(yhi,v[2])
        end
    end
    local margin=CFG.MAP_BORDER_MARGIN
    state.bounds={xmin=math.max(CFG.IGNORE_STATIC_LEFT_STRIP,xlo-margin),
        xmax=math.min(W-1,xhi+margin),ymin=math.max(0,ylo-margin),
        ymax=math.min(H-1,yhi+margin),struct=count}
    local b=state.bounds
    log(string.format('Kartenregion: x=%d..%d, y=%d..%d (%d Strukturkacheln, Rand %d); Sonderstreifen x<%d ausgeschlossen',
        b.xmin,b.xmax,b.ymin,b.ymax,b.struct,margin,CFG.IGNORE_STATIC_LEFT_STRIP))
end
local function in_map_region(x,y)
    if not valid(x,y) then return false end
    if state.bounds==nil then return x>=CFG.IGNORE_STATIC_LEFT_STRIP end
    local b=state.bounds
    return x>=b.xmin and x<=b.xmax and y>=b.ymin and y<=b.ymax
end
local function is_exit_after_death()
    if not CFG.STOP_ON_EXIT_COORD then return false end
    local x,y=pos()
    -- Beobachteter Ausgangsort. Ein Treffer nach einem Kampf ist ein
    -- Abbruchsignal, kein gueltiger Knoten der Hoehlenkarte.
    return x==3 and y==7
end
local function ensure_not_dead(where)
    if is_exit_after_death() then
        log('VERSUCH BEENDET: Maxim auf Ausgangsteleporter (3,7) nach '..where..'. Vermutlich in der Ahnenhoehle gestorben.')
        error('Ausgang der Ahnenhoehle erreicht; Navigation gestoppt.')
    end
end

local function is_door_lane(x,y) return state.doorlanes[key(x,y)] == true end
local function is_door_portal(x,y) return state.doorportals[key(x,y)] == true end
local function is_door_connector(x,y) return is_door_lane(x,y) or is_door_portal(x,y) end
local function cost(v,x,y,gx,gy)
    if x==gx and y==gy then return 1 end
    if v==nil then return nil end
    local b=basetile(v)
    if is_door_lane(x,y) then return 2 end
    if is_door_portal(x,y) and (b==0x00 or b==0x10 or b==0x20) then return 2 end
    if b==0x00 then return 1 end
    if b==0x08 or b==0x18 then return 5 end
    -- 0x10 bleibt ausserhalb des Treppenziels gesperrt; es ist Wand-/Strukturwert.
    -- Nicht erkannte 0x20-Kacheln koennen reale Durchgaenge sein.
    -- Sie bleiben ein teurer Fallback, da die Mustersuche nicht alle Tueren
    -- aller Etagen nachweislich erkennt. Die Kollisionspruefung ist entscheidend.
    if b==0x20 then return 28 end
    return nil
end
-- Kein seitliches Verlassen/Betreten der linken Durchgangsspur.
-- Auch benachbarte 0x20-Wandstreifen nicht einfach quer betreten.
local function edge_allowed(x,y,nx,ny,dir)
    local lane_a=is_door_lane(x,y)
    local lane_b=is_door_lane(nx,ny)
    local portal_a=is_door_portal(x,y)
    local portal_b=is_door_portal(nx,ny)
    local va=basetile(tile(x,y))
    local vb=basetile(tile(nx,ny))

    -- Entlang einer erkannten Tuer fahren, niemals seitlich aus der
    -- zweispaltigen Struktur durch eine Wand treten.
    if lane_a or lane_b then
        return dir.dx==0 and x==nx
    end
    -- Ein gesperrtes 10-Feld wird NUR direkt ober-/unterhalb einer
    -- nachgewiesenen Tuer freigeschaltet. Kein seitlicher Eintritt in
    -- diese zusaetzliche Kachel, solange sie eine 10-Wandkennung traegt.
    if dir.dx~=0 and ((portal_a and va==0x10)
                     or (portal_b and vb==0x10)) then
        return false
    end
    if dir.dx~=0 then
        local raw_from=tile(x,y)
        -- Bei noch nicht erkanntem Durchgang mit Maxim auf 21
        -- ausschliesslich die reale aktuelle Austrittsbewegung testen.
        local actualx,actualy=pos()
        local exit_from_current_actor=(x==actualx and y==actualy
            and raw_from==0x21 and vb==0x00)
        if (va==0x20 or vb==0x20 or va==0x30 or vb==0x30)
            and not exit_from_current_actor then return false end
    end
    return true
end
local function edgekey(x,y,dir) return tostring(key(x,y))..'/'..dir.name end
local function heuristic(x,y,gx,gy) return md(x,y,gx,gy) end
-- Gegnerpositionen aus den Field-Actor-Slots (nur aktive Zustandskennung 00).
-- Slot-Bedeutung und Kollisionsradien sind noch empirisch: keine Garantie,
-- dass jede Begegnung vorher erkannt wird.
local function enemy_map()
    local danger,count={},0
    if not CFG.ENEMY_AVOIDANCE then return danger,0 end
    for i=8,39 do
        local status=r(0x0622+i)
        local x,y=r(0x06BA+i),r(0x06E2+i)
        if status==0x00 and in_map_region(x,y) then
            danger[#danger+1]={x=x,y=y}
        end
    end
    return danger,#danger
end
local function is_enemy_risk(x,y,enemies,level)
    if level==0 then return false end
    for _,e in ipairs(enemies) do
        local dist=md(x,y,e.x,e.y)
        if dist==0 or (level==2 and dist==1) then return true end
    end
    return false
end


-- Robuste Breitensuche: bei 8064 Zellen schnell, keine Heap-/Prioritaetsfehler.
-- Passierbarkeit streng, erst im zweiten Versuch optional unbekannte 20-Spuren.
-- Nur die erste Aktion der gefundenen Route wird ausgefuehrt; dann erneut planen.
local function route(sx,sy,gx,gy)
    if not valid(sx,sy) or not valid(gx,gy) then
        return nil,'Koordinaten ungueltig'
    end
    if not in_map_region(sx,sy) or not in_map_region(gx,gy) then
        return nil,'Start oder Treppe ausserhalb der abgeleiteten Kartenregion'
    end
    local start,target=key(sx,sy),key(gx,gy)
    if start==target then return {},nil end
    local enemies,n_enemy=enemy_map()
    local function search(allow_unknown20,enemy_safety)
        local queue={{x=sx,y=sy,id=start}}
        local head=1
        local seen={[start]=true}
        local came,stepdir={},{}
        local explored=0
        while head<=#queue do
            local p=queue[head];head=head+1;explored=explored+1
            if p.id==target then
                local path={}
                local id=target
                while id~=start do
                    if not stepdir[id] or not came[id] then
                        return nil,explored,'Pfad-Rekonstruktion fehlgeschlagen'
                    end
                    table.insert(path,1,stepdir[id])
                    id=came[id]
                end
                return path,explored,nil
            end
            for _,dir in ipairs(DIRS) do
                local nx,ny=p.x+dir.dx,p.y+dir.dy
                if in_map_region(nx,ny) and edge_allowed(p.x,p.y,nx,ny,dir)
                    and not state.blocked[edgekey(p.x,p.y,dir)] then
                    local dest=basetile(tile(nx,ny))
                    local isgoal=(nx==gx and ny==gy)
                    local allowed=isgoal or is_door_lane(nx,ny)
                        or (is_door_portal(nx,ny) and (dest==0x00 or dest==0x10 or dest==0x20))
                        or dest==0x00 or dest==0x08 or dest==0x18
                        or (allow_unknown20 and dest==0x20)
                    local nid=key(nx,ny)
                    if allowed and not seen[nid] and (isgoal or not is_enemy_risk(nx,ny,enemies,enemy_safety)) then
                        seen[nid]=true
                        came[nid]=p.id
                        stepdir[nid]=dir
                        queue[#queue+1]={x=nx,y=ny,id=nid}
                    end
                end
            end
        end
        return nil,explored,nil
    end
    local strict,nstrict,err=search(false,2)
    if strict then
        if state.actions==0 then log('Pfadtest strikt: '..#strict..' Schritte, '..nstrict..' Knoten untersucht') end
        return strict,nil
    end
    local relaxed,nrelaxed,err2=search(true,2)
    if relaxed then
        log(string.format('WARNUNG: Nur Fallback-Pfad (unbekannte 20-Werte): %d Schritte; strikt %d Knoten',#relaxed,nstrict))
        return relaxed,nil
    end
    -- Engstelle mit einem aktiven Gegner: schrittweise weniger konservativ
    -- planen, damit der Bot nicht wegen eines einzelnen Monsters abbricht.
    local no_adj,nadj=search(true,1)
    if no_adj then
        log(string.format('WARNUNG: Weg nur nahe an Gegnern moeglich (%d aktiv): %d Schritte',n_enemy,#no_adj))
        return no_adj,nil
    end
    local risky,nrisky=search(true,0)
    if risky then
        log(string.format('WARNUNG: Kein gegnerfreier Pfad (%d aktiv); Risikoroute: %d Schritte',n_enemy,#risky))
        return risky,nil
    end
    log(string.format('DIAGNOSE: Kein Pfad; strikt=%d, Fallback=%d, ohne Nachbarzone=%d, Risiko=%d Knoten, Starttile=%02X, Ziel=%02X, Tuerspuren=%d, Gegner=%d',
        nstrict,nrelaxed,nadj,nrisky,tile(sx,sy) or 0,tile(gx,gy) or 0,state.doorcount,n_enemy))
    for _,dir in ipairs(DIRS) do
        local nx,ny=sx+dir.dx,sy+dir.dy
        if valid(nx,ny) then
            log(string.format('  Nachbar %s: (%d,%d) tile=%02X door=%s edge=%s blocked=%s',
                dir.name,nx,ny,tile(nx,ny) or 0,
                tostring(is_door_lane(nx,ny)),tostring(edge_allowed(sx,sy,nx,ny,dir)),
                tostring(state.blocked[edgekey(sx,sy,dir)]==true)))
        end
    end
    return nil,err or err2 or 'Kein erreichbarer Pfad (auch mit Fallback)'
end

-- Schon aus v3: Down halten, Down+A kurz bestaetigen.
-- Nicht jedes Fluchtmenue muss gleich funktionieren, daher begrenzte Versuche.
local function flee()
    state.battles=state.battles+1
    state.last='KAMPF: Fluchtversuch'; log('Kampf '..state.battles..' | Flucht')
    idle(CFG.FLIGHT_START_DELAY)
    ensure_not_dead('Kampfstart')
    if not battle() then return true end
    for attempt=1,CFG.FLIGHT_MAX_TRIES do
        hold({Down=true},CFG.FLIGHT_DOWN_FRAMES)
        hold({Down=true,A=true},CFG.FLIGHT_CONFIRM_FRAMES)
        idle(CFG.FLIGHT_WAIT_FRAMES)
        if not battle() then
            log('Kampf nach Fluchtversuch '..attempt..' beendet (Ausgang nicht eindeutig)')
            idle(35)
            ensure_not_dead('Fluchtversuch')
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
    local tries=(basetile(v)==0x20 or is_door_connector(tx,ty)) and CFG.DOOR_EXTRA_TRIES or 2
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
        if basetile(v)==0x20 then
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
-- WICHTIG: Beim Stockwerkswechsel sind Header und Spielerkoordinaten frueher
-- gueltig als die aus 7E:4000 aufgebaute Attributkarte. Eine A*-Route auf
-- teilweise geladenem Raster produziert beliebige Werte wie 0F/A3/F5.
-- Keine einzelnen Tuermuster als Bereitschaftskriterium: manche Etagen
-- enthalten wenige oder noch unbekannte Tuertypen.
local function map_probe()
    local total,known,structure = 0,0,0
    local hash = 2166136261
    for y=0,H-1 do
        for x=0,W-1 do
            local v=tile(x,y)
            total=total+1
            -- Es gibt auch 02 (Truhe unbesetzt) und 28 (Gras + 20).
            local ok=(v==0x00 or v==0x01 or v==0x02 or v==0x03
                or v==0x08 or v==0x10 or v==0x11 or v==0x18
                or v==0x20 or v==0x21 or v==0x28 or v==0x30)
            if ok then known=known+1 end
            if v==0x10 or v==0x11 or v==0x20 or v==0x21
                or v==0x30 then structure=structure+1 end
            -- Numerischer Fingerabdruck, nicht kryptographisch.
            hash=(hash*33+v) % 2147483647
        end
    end
    local px,py=pos();local gx,gy=stairs();local sx,sy=spawn()
    local actor_tile=valid(px,py) and tile(px,py) or nil
    local target_tile=valid(gx,gy) and tile(gx,gy) or nil
    local actor_ok=(actor_tile==0x01 or actor_tile==0x11
        or actor_tile==0x21 or actor_tile==0x03)
    local target_ok=(target_tile==0x10 or target_tile==0x11
        or target_tile==0x00 or target_tile==0x01 or target_tile==0x20)
    local ready=valid(px,py) and valid(gx,gy) and valid(sx,sy)
        and (gx~=0 or gy~=0) and (sx~=0 or sy~=0)
        and not battle() and actor_ok and target_ok
        and known/total >= CFG.MAP_MIN_KNOWN_RATIO
        and structure >= CFG.MAP_MIN_STRUCTURE
    return ready,hash,known,total,structure,actor_tile,target_tile
end

local function await_map_ready(reason,limit)
    local lastsig,last_hash=nil,nil
    local streak=0
    for i=1,limit do
        frame({})
        if i%CFG.MAP_CHECK_EVERY==0 then
            local ok,hash,known,total,structure,actor_tile,target_tile=map_probe()
            local sig=signature()
            if ok and sig==lastsig and hash==last_hash then
                streak=streak+1
            elseif ok then
                streak=1
            else
                streak=0
            end
            lastsig,last_hash=sig,hash
            if streak>=CFG.MAP_STABLE_CHECKS then
                log(string.format('Karte geladen/stabil (%s): %d/%d bekannte Bytes, %d Strukturwerte; %d Checks',
                    reason,known,total,structure,streak))
                return true
            end
            if i%80==0 then
                log(string.format('Warte Karte (%s) %d/%d Frames | ok=%s bekannte=%d/%d Struktur=%d Spieler=%02X Treppe=%02X',
                    reason,i,limit,tostring(ok),known,total,structure,actor_tile or 0,target_tile or 0))
            end
        end
    end
    log('STOP: Kartendaten nach '..limit..' Frames nicht plausibel/stabil ('..reason..')')
    return false
end

local function await_floor(old_sig,oldx,oldy)
    state.last='Treppe / Etagenwechsel'
    log('Treppe erreicht/ausgeloest: warte auf neue Etage ...')
    for i=1,CFG.TRANSITION_WAIT_FRAMES do
        frame({})
        if battle() then return 'battle' end
        local x,y=pos()
        if signature()~=old_sig and valid(x,y) and md(x,y,oldx,oldy)>3 then
            -- Header signalisiert neue Etage; erst die komplette Karte laden lassen.
            if await_map_ready('Etagenwechsel',CFG.INIT_WAIT_FRAMES) then
                return 'floor'
            end
            return 'not_ready'
        end
    end
    return 'unknown'
end

log('Treppen-Sprinter v1.7 gestartet. Tuerportale + Kartenregion gegen falschen 00-Aussenraum.')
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
assert(await_map_ready('Skriptstart',CFG.INIT_WAIT_FRAMES),
    'Kartenraster beim Skriptstart ungueltig oder noch nicht bereit.')
scan_doors()
scan_bounds()
x0,y0=pos();gx0,gy0=stairs()
log(string.format('Start (%d,%d), Treppe (%d,%d); RAM-Treppe wird bei jedem Schritt neu gelesen.',x0,y0,gx0,gy0))

while state.actions < CFG.MAX_ACTIONS and state.floor < CFG.TARGET_FLOOR do
    if battle() then flee() end
    ensure_not_dead('Wegsuche')
    local x,y=pos();local gx,gy=stairs()
    if not valid(x,y) or not valid(gx,gy) then
        state.last='Uebergang: warte'
        idle(30)
    else
        if signature()~=old_sig then
            log('Header-Ziel geaendert: '..old_sig..' -> '..signature())
            old_sig=signature();state.blocked={};state.edgefails={};state.failures=0
            assert(await_map_ready('Headerwechsel',CFG.INIT_WAIT_FRAMES),
                'Kartenraster bei Headerwechsel nicht bereit.')
            state.floor=state.floor+1
            scan_doors()
            scan_bounds()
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
                scan_doors()
                scan_bounds()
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
                flee();ensure_not_dead('Kampfende');state.failures=0
            elseif result=='moved' then
                state.failures=0
                local nx,ny=pos()
                if md(nx,ny,x,y)>4 or signature()~=old_sig then
                    log('Moeglicher Stockwerkswechsel '..x..','..y..' -> '..nx..','..ny)
                    -- Koordinatensprung kann Raumwechsel oder Treppe sein.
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
                    local maxfailed=(basetile(v)==0x20 or is_door_connector(x,y) or is_door_connector(x+dir.dx,y+dir.dy)) and 2 or 1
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
if state.floor>=CFG.TARGET_FLOOR then
    log('ZIEL ERREICHT: Etage '..state.floor..' (ab erster beobachteter Etage gezaehlt).')
else
    log('SICHERHEITSSTOPP: Aktionen='..state.actions..' Etage='..state.floor..'.')
end
joypad.set({},1)
