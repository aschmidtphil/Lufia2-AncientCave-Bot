-- LUFIA II (DE) - v1.7.8: gruendliches Looten, deutsche Kampfnamen, Optimal (Test)
-- Ziel: Treppen-Sprinter mit einfachem A-Angriff, Fallback-Flucht und Run-Recorder.
-- Beobachtet WRAM, SCHREIBT NICHT in den Spielspeicher. Joypad-Steuerung aktiv.
-- Exakt EIN steuerndes Lua-Skript gleichzeitig starten!
-- Getestete Speicher-Formel: Tile(x,y)=WRAM[0x4000+y*96+x].
-- Grenzwerte/Passierbarkeit sind Heuristiken. Unbekannte Kacheln werden gesperrt.
-- WARNUNG: Flee kann misslingen; nach Fehlschlaegen wird angehalten.

local script_source=debug.getinfo(1,'S').source:gsub('^@','')
-- BizHawk loads the entry script as chunk "main", with its folder as CWD.
-- loadfile/dofile callers can still provide an explicit source path.
local SCRIPT_DIR=script_source:match('^(.*[/\\])') or './'
local function legacy_path(p)
    return (p:gsub('\195([\128-\191])',function(c) return string.char(c:byte()+64) end)
             :gsub('\194([\160-\191])',function(c) return c end))
end
local native_io=io
local io={open=function(p,mode)
    local f,err=native_io.open(p,mode)
    if not f and package.config:sub(1,1)=='\\' then f,err=native_io.open(legacy_path(p),mode) end
    return f,err
end}
local monitor=nil
local monitor_failed=false
local CFG = {
    TARGET_FLOOR = 40,              -- gezaehlt ab erster beobachteter Etage
    LOOT_TARGET_FLOOR = true,       -- auch Ziel-Etage einsammeln, dann vor Abstieg stoppen
    START_DUNGEON_FLOOR = nil,      -- optional echte Startetage; sonst Header-Rohwert minus 1
    MAX_ACTIONS = 20000,            -- pro Skriptstart, mehr Weg fuer Truhen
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
    STAIR_INITIAL_WAIT_FRAMES = 90,
    STAIR_MAX_RETRIES = 2,
    FIELD_RESUME_WAIT_FRAMES = 900,
    SOFT_BLOCK_FRAMES = 120,
    NO_PATH_RECOVERY_LIMIT = 2,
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
    REMEMBER_BATTLE_EDGES = true, -- fuehrt nach einer Flucht nicht wieder in dieselbe Begegnung
    MAX_REPEAT_ENCOUNTERS = 1, -- danach Kante fuer restliche Etage sperren
    -- EXPERIMENT: Bei Erstkontakt A statt Flucht. In BizHawk testen!
    COMBAT_MODE = 'attack', -- 'attack' oder 'flee'
    ATTACK_START_DELAY = 105, -- bei Ueberraschungsangriff zunaechst Gegneraktionen abwarten
    ATTACK_A_PRESS_FRAMES = 3,
    ATTACK_A_RELEASE_FRAMES = 13, -- einzelne A-Tastendruecke, kein Dauerdruck im Menue
    ATTACK_FIRST_ROUND_A = 5, -- vier aktive Charaktere + Kampfmenue
    ATTACK_NEXT_ROUND_A = 4,
    ATTACK_ROUND_WAIT = 180, -- laengere Kampfanimationen mit grosser Gruppe
    ATTACK_MAX_CYCLES = 100, -- lange Kaempfe/Ergebnisdialoge, nicht bestaetigte Runden
    ATTACK_RESULTS_HOLD_A = 90, -- Ergebnistexte / Level-up fortschalten
    ATTACK_MAX_SAME_EDGE = 4, -- falls Gegner trotz Angriff nicht verschwindet
    -- Experimentelle Hypothese: einige 10-Reihen am oberen Raumrand sind betretbar.
    -- Jede Bewegung wird weiterhin im Emulator verifiziert und bei Blockade gesperrt.
    TRY_TOP_EDGE_10 = true, -- nur horizontal und von Raumseite; nicht durch obere Wand hinaus
    RISK_NEAR_PENALTY = 7, -- kurze Wege durch Gegner-Nachbarschaft gegen lange Umwege
    RISK_ON_PENALTY = 17, -- Pfad direkt auf Gegnerfeld
    FALLBACK_20_PENALTY = 10, -- unbekannte 20-Durchgaenge bevorzugt vermeiden
    REVERSE_STEP_PENALTY = 28, -- Replanning: direktes Zuruecklaufen entmutigen
    RUN_RECORD = true, -- schreibt CSV-Ereignisse und Binaer-Snapshots
    AUTO_HEAL = true,
    AUTO_LOOT = true, -- wertvolle, modellseitig erreichbare Truhen; Gewichte in lufia_loot_values.lua
    AUTO_EQUIP = true,
    EQUIP_INTERVAL_FLOORS = 3,
    HEAL_PARTY_THRESHOLD = 0.60,
    HEAL_CRITICAL_THRESHOLD = 0.35,
    HEAL_TARGET_FRACTION = 0.75,
    RUN_ROOT = SCRIPT_DIR..'../Lufia_RAM_Lab/',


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
local function field_input_blocked()
    -- US item-message routine sets actor flag 01 for its input wait, then clears it.
    -- Text flags/service bank alone can still look like the normal field here.
    return not battle() and (r(0x006A)~=0x83 or r(0x0562)~=0 or r(0x0622)%2==1)
end
local function valid(x,y) return x>=0 and x<W and y>=0 and y<H end
local function tile(x,y)
    if not valid(x,y) then return nil end
    return r(0x4000 + y*W + x)
end
local function key(x,y) return y*W+x end
local function log(s)
    if console and console.log then console.log('[TREPPE] '..s) else print('[TREPPE] '..s) end
end
local state={floor=1,actions=0,battles=0,blocked={},edgefails={},failures=0,last='Start',goalx=-1,goaly=-1, doors={},doorlanes={},doorportals={},doorcount=0, lastsig='', bounds=nil, framecount=0, danger_edges={},safety_mode=2, last_move_attempt=nil, last_battle_origin=nil,last_move_from=nil,attack_repeat={}}
state.soft_blocked={}
state.no_path_recoveries=0
state.manual_pause=false
state.input_epoch=0
local function overlay()
    if not CFG.DISPLAY_OVERLAY then return end
    local x,y=pos();local gx,gy=stairs()
    gui.text(4,10,string.format('AHNENHOEHLE v1.7.8 | beobachtet %d/%d',state.floor,CFG.TARGET_FLOOR))
    gui.text(4,24,string.format('Maxim (%d,%d) => Treppe (%d,%d)',x,y,gx,gy))
    gui.text(4,38,string.format('Aktionen %d | Kaempfe %d | Tueren %d',state.actions,state.battles,state.doorcount))
    gui.text(4,52,state.last)
end
local function raw_frame(buttons)
    state.framecount=state.framecount+1
    joypad.set(buttons or {},1)
    overlay()
    if monitor and not monitor_failed then
        local ok,err=pcall(monitor.tick)
        if not ok then
            monitor_failed=true
            log('MONITOR deaktiviert: '..tostring(err))
            pcall(monitor.finish,'Diagnosefehler: '..tostring(err))
        end
    end
    emu.frameadvance()
end
local function frame(buttons)
    local paused=false
    while state.manual_pause do
        paused=true
        raw_frame({})
    end
    if paused then
        state.input_epoch=state.input_epoch+1
        -- Discard the command planned before a manual takeover.
        raw_frame({})
        return
    end
    raw_frame(buttons)
end
local function idle(n)
    for _=1,n do frame({}) end
end
local function hold(buttons,n)
    local epoch=state.input_epoch
    for _=1,n do
        frame(buttons)
        if state.input_epoch~=epoch then return false end
    end
    return true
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
        -- record_event is defined later; deaths also visible in battle_end + (3,7)

        error('Ausgang der Ahnenhoehle erreicht; Navigation gestoppt.')
    end
end

local function is_door_lane(x,y) return state.doorlanes[key(x,y)] == true end
local function is_door_portal(x,y) return state.doorportals[key(x,y)] == true end
local function is_door_connector(x,y) return is_door_lane(x,y) or is_door_portal(x,y) end

-- Experimenteller Oberrand: durchgehende horizontale 10-Reihe, unmittelbar
-- darunter ein Bodenfeld. Das ist KEINE bestaetigte Kollisionsregel.
-- Die Regel erlaubt Bewegung nur IN oder AUS dieser oberen Reihe auf der
-- Boden-Seite; niemals nach oben durch die dahinterliegende Wand.
local function top_edge_10(x,y)
    if not CFG.TRY_TOP_EDGE_10 or not valid(x,y) or y==0 or y>=H-1 then return false end
    if is_door_connector(x,y) then return false end
    if basetile(tile(x,y))~=0x10 then return false end
    local below=basetile(tile(x,y+1))
    if below~=0x00 and below~=0x08 and below~=0x18 then return false end
    local left=(x>0 and basetile(tile(x-1,y))==0x10)
    local right=(x+1<W and basetile(tile(x+1,y))==0x10)
    return left or right
end
local function top_edge_step(x,y,nx,ny,dir)
    if dir.dx~=0 then
        return top_edge_10(x,y) and top_edge_10(nx,ny)
    end
    -- Vertikal ausschliesslich Zugang von der Rauminnenseite (unterhalb).
    return dir.dx==0 and x==nx and
        ((ny==y-1 and top_edge_10(nx,ny) and basetile(tile(x,y))==0x00)
         or (ny==y+1 and top_edge_10(x,y) and basetile(tile(nx,ny))==0x00))
end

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
    if top_edge_step(x,y,nx,ny,dir) then return true end
    -- Oberrand 10 bildet eine betretbare vordere Reihe, keine Oeffnung
    -- nach oben in den eigentlichen Wand-/Aussenbereich.
    if top_edge_10(x,y) and dir.dy==-1 and not is_door_connector(nx,ny) then
        return false
    end
    -- Ebenso kein Eintritt aus der Wandseite von oben auf eine 10-Oberrandreihe.
    if top_edge_10(nx,ny) and dir.dy==1 and not is_door_connector(x,y) then
        return false
    end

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
local function edge_is_blocked(x,y,dir)
    local k=edgekey(x,y,dir)
    if state.blocked[k] then return true end
    local expiry=state.soft_blocked[k]
    if expiry and expiry>state.framecount then return true end
    state.soft_blocked[k]=nil
    return false
end
local function clear_soft_blocks()
    for k in pairs(state.soft_blocked) do state.edgefails[k]=nil end
    state.soft_blocked={}
    state.failures=0
end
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
-- RECORDER: Datei-IO flach im vorhandenen Lab-Ordner, ohne mkdir/OS-Shell.
-- Dateipraefix erlaubt Python, jeden Run spaeter in Unterordner zu importieren.
local recorder={prefix=nil,handle=nil,seq=0,enabled=false}
local function record_safe(s)
    s=tostring(s or '')
    return (s:gsub('[\r\n,]', ' '))
end
local function record_enemies()
    local e={}
    for i=8,39 do
        local status=r(0x0622+i)
        if status==0 then
            local x,y=r(0x06BA+i),r(0x06E2+i)
            if in_map_region(x,y) then
                e[#e+1]=string.format('%d:%d:%d',i,x,y)
            end
        end
    end
    return table.concat(e,';')
end
local function record_event(kind,details)
    if not recorder.enabled or not recorder.handle then return end
    recorder.seq=recorder.seq+1
    local px,py=pos();local gx,gy=stairs()
    local line=string.format('%d,%d,%d,%s,%d,%d,%d,%d,%s,%s\n',
        recorder.seq,state.framecount,state.floor,record_safe(kind),px,py,gx,gy,
        record_safe(details),record_safe(record_enemies()))
    recorder.handle:write(line)
    recorder.handle:flush()
end
local function record_dump(name,addr,len)
    if not recorder.enabled then return end
    local filename=recorder.prefix..string.format('_floor_%02d_%s.bin',state.floor,name)
    local f,err=io.open(filename,'wb')
    if not f then log('RECORDER: Snapshot gescheitert: '..tostring(err));return end
    -- Byte-String-Blöcke vermeiden 8192 einzelne Datei-Writes.
    local chunk={}
    for i=0,len-1 do
        chunk[#chunk+1]=string.char(r(addr+i))
        if #chunk>=512 then
            f:write(table.concat(chunk));chunk={}
        end
    end
    if #chunk>0 then f:write(table.concat(chunk)) end
    f:close()
end
local function record_floor(reason)
    if not recorder.enabled then return end
    record_dump('field_grid',0x4000,8192)
    record_dump('cave_header',0x1E6A0,256)
    record_dump('room_grid',0x1EA00,256)
    record_dump('shape_grid',0x1EB00,256)
    record_dump('actors',0x05F0,512)
    record_event('floor_start',reason)
    log('RECORDER: Etage '..state.floor..' gespeichert')
end
local function record_start()
    if not CFG.RUN_RECORD then return end
    local suffix
    if os and os.date then suffix=os.date('%Y%m%d_%H%M%S') else suffix='manual' end
    local basename=CFG.RUN_ROOT..'run_'..suffix
    -- bei Neustart in derselben Sekunde eine vorhandene Datei niemals ueberschreiben
    for i=0,99 do
        local candidate=basename..(i>0 and ('_'..i) or '')
        local existing=io.open(candidate..'_events.csv','r')
        if existing then existing:close() else
            local f,err=io.open(candidate..'_events.csv','w')
            if f then
                recorder.prefix=candidate;recorder.handle=f;recorder.enabled=true
                f:write('seq,frame,floor,kind,x,y,stair_x,stair_y,details,enemies\n')
                f:flush()
                log('RECORDER: '..candidate..'_events.csv')
                return
            else
                log('RECORDER nicht aktiviert: '..tostring(err))
                return
            end
        end
    end
    log('RECORDER: Kein freier Dateiname')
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
                    and not edge_is_blocked(p.x,p.y,dir)
                    and not state.danger_edges[edgekey(p.x,p.y,dir)] then
                    local dest=basetile(tile(nx,ny))
                    local isgoal=(nx==gx and ny==gy)
                    local allowed=isgoal or is_door_lane(nx,ny)
                        or (is_door_portal(nx,ny) and (dest==0x00 or dest==0x10 or dest==0x20))
                        or dest==0x00 or dest==0x08 or dest==0x18
                        or (top_edge_10(nx,ny) and top_edge_step(p.x,p.y,nx,ny,dir))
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
    -- Alle Risikostufen abwaegen, statt immer die strengste erfolgreiche
    -- BFS zu waehlen. Sonst kann der Weg nach EINEM Schritt von 41 auf
    -- 90 springen und unmittelbar wieder zurueck zeigen (Routenflattern).
    -- Jede BFS liefert fuer sich einen kuerzesten ungewichteten Weg.
    -- Der Vergleich zwischen den Risikostufen ist eine explizite Heuristik.
    local candidates={}
    local explored={}
    for _,safety in ipairs({2,1,0}) do
        local p,n=search(false,safety)
        explored[safety]=n
        if p then candidates[#candidates+1]={path=p,safety=safety,unknown=false} end
        local fallback,n2=search(true,safety)
        explored['fallback'..safety]=n2
        if fallback then candidates[#candidates+1]={path=fallback,safety=safety,unknown=true} end
    end
    local best,bestscore=nil,math.huge
    for _,c in ipairs(candidates) do
        local score=#c.path
        if c.safety==1 then score=score+CFG.RISK_NEAR_PENALTY
        elseif c.safety==0 then score=score+CFG.RISK_ON_PENALTY end
        if c.unknown then score=score+CFG.FALLBACK_20_PENALTY end
        local first=c.path[1]
        if first and state.last_move_from
            and sx+first.dx==state.last_move_from.x
            and sy+first.dy==state.last_move_from.y then
            score=score+CFG.REVERSE_STEP_PENALTY
        end
        if score<bestscore then best=c;bestscore=score end
    end
    if best then
        if monitor then
            local spawnx,spawny=spawn()
            monitor.set_plan({action=best.path[1] and best.path[1].name or 'Treppe abwarten',
                steps=#best.path,score=bestscore,safety=best.safety,unknown=best.unknown,x=sx,y=sy,
                signature=string.format('%d,%d/%d,%d',gx,gy,spawnx,spawny)})
        end
        state.safety_mode=best.safety
        if state.actions==0 then
            log(string.format('Pfadtest: %d Schritte, Risiko=%d, unbekannte20=%s, Score=%.1f',
                #best.path,best.safety,tostring(best.unknown),bestscore))
        end
        if state.last_plan_safety~=best.safety or state.last_plan_unknown~=best.unknown then
            if best.safety<2 or best.unknown then
                log(string.format('Routenwahl: %d Schritte, Risikostufe %d, 20-Fallback=%s',
                    #best.path,best.safety,tostring(best.unknown)))
            end
            state.last_plan_safety=best.safety
            state.last_plan_unknown=best.unknown
        end
        return best.path,nil
    end
    local nstrict=explored[2] or 0
    local nrelaxed=explored.fallback2 or 0
    local nadj=explored.fallback1 or 0
    local nrisky=explored.fallback0 or 0
    local n_enemy=#enemies
    local err,err2=nil,nil
    log(string.format('DIAGNOSE: Kein Pfad; strikt=%d, Fallback=%d, ohne Nachbarzone=%d, Risiko=%d Knoten, Starttile=%02X, Ziel=%02X, Tuerspuren=%d, Gegner=%d',
        nstrict,nrelaxed,nadj,nrisky,tile(sx,sy) or 0,tile(gx,gy) or 0,state.doorcount,n_enemy))
    for _,dir in ipairs(DIRS) do
        local nx,ny=sx+dir.dx,sy+dir.dy
        if valid(nx,ny) then
            log(string.format('  Nachbar %s: (%d,%d) tile=%02X door=%s edge=%s blocked=%s',
                dir.name,nx,ny,tile(nx,ny) or 0,
                tostring(is_door_lane(nx,ny)),tostring(edge_allowed(sx,sy,nx,ny,dir)),
                tostring(edge_is_blocked(sx,sy,dir))))
        end
    end
    return nil,err or err2 or 'Kein erreichbarer Pfad (auch mit Fallback)'
end

-- Schon aus v3: Down halten, Down+A kurz bestaetigen.
-- Nicht jedes Fluchtmenue muss gleich funktionieren, daher begrenzte Versuche.
local function flee()
    state.battles=state.battles+1
    state.last='KAMPF: Fluchtversuch'; log('Kampf '..state.battles..' | Flucht')
    record_event('battle_start',state.last_battle_origin or '')
    idle(CFG.FLIGHT_START_DELAY)
    ensure_not_dead('Kampfstart')
    if not battle() then return true end
    for attempt=1,CFG.FLIGHT_MAX_TRIES do
        hold({Down=true},CFG.FLIGHT_DOWN_FRAMES)
        hold({Down=true,A=true},CFG.FLIGHT_CONFIRM_FRAMES)
        idle(CFG.FLIGHT_WAIT_FRAMES)
        if not battle() then
            log('Kampf nach Fluchtversuch '..attempt..' beendet (Ausgang nicht eindeutig)')
            record_event('battle_end','escape_input_cycles='..attempt)
            idle(35)
            ensure_not_dead('Fluchtversuch')
            return true
        end
        log('Fluchtversuch '..attempt..' ohne Ende des Kampfmarkers')
        record_event('escape_input_cycle','cycle='..attempt)
    end
    error('Flucht nicht bestaetigt; Bot aus Sicherheitsgruenden angehalten.')
end

-- A-Angriff fuer die Vierergruppe. Menueabfolge ist durch Nutzer getestet,
-- aber die Tasten werden nicht mit dem Kampfrunden-Zustand synchronisiert:
-- deshalb nur eine experimentelle Erstversion mit Obergrenzen.
local function attack_combat()
    state.battles=state.battles+1
    state.last='KAMPF: Angreifen (A)'
    log('Kampf '..state.battles..' | A-Angriff (experimentell)')
    record_event('battle_start','attack;origin='..(state.last_battle_origin or ''))
    idle(CFG.ATTACK_START_DELAY)
    ensure_not_dead('Kampfstart')
    if not battle() then
        record_event('battle_end','battle_ended_during_start_wait')
        return true
    end
    -- Bei langen Animationsketten koennen Eingabezyklen ins Leere laufen.
    -- Die Obergrenze ist deshalb bewusst hoeher; Sieg/Tod wird separat
    -- ueber das Ende des Kampfmarkers und den Ausgangsteleporter geprueft.
    for cycle=1,CFG.ATTACK_MAX_CYCLES do
        local presses = (cycle==1) and CFG.ATTACK_FIRST_ROUND_A or CFG.ATTACK_NEXT_ROUND_A
        for _=1,presses do
            if not battle() then break end
            hold({A=true},CFG.ATTACK_A_PRESS_FRAMES)
            idle(CFG.ATTACK_A_RELEASE_FRAMES)
        end
        if not battle() then break end
        idle(CFG.ATTACK_ROUND_WAIT)
        if not battle() then break end
        if cycle==1 or cycle%5==0 then
            log('Kampf aktiv nach Eingabezyklus '..cycle..' (keine bestaetigte Spielrunde)')
            record_event('attack_cycle','cycle='..cycle)
        end
    end
    if battle() then
        record_event('attack_timeout','cycles='..CFG.ATTACK_MAX_CYCLES)
        error('A-Angriff: Kampfmarker bleibt aktiv; Sicherheitsstopp nach maximalen Eingabezyklen.')
    end
    -- Level-Up / EP-Texte koennen nach dem Kampfmarker erscheinen.
    -- Kurzer A-Hold; anschließend Controller freigeben, damit kein A-Dauerfeuer
    -- auf der Feldkarte Truhen oder Dialoge oeffnet.
    hold({A=true},CFG.ATTACK_RESULTS_HOLD_A)
    idle(25)
    ensure_not_dead('Kampfende')
    record_event('battle_end','attack;result_unverified')
    log('Kampfmarker beendet; A fuer Ergebnis/Level-Up gehalten. Sieg nicht separat verifiziert.')
    return true
end
local function resolve_battle()
    if CFG.COMBAT_MODE=='attack' then return attack_combat() end
    return flee()
end

local function remember_encounter()
    local a=state.last_move_attempt
    if CFG.COMBAT_MODE=='attack' then
        if a then
            local k=tostring(key(a.x,a.y))..'/'..a.dir
            state.attack_repeat[k]=(state.attack_repeat[k] or 0)+1
            state.last_battle_origin=string.format('%d:%d:%s:%d:%d',a.x,a.y,a.dir,a.tx,a.ty)
            record_event('attack_encounter',state.last_battle_origin)
            if state.attack_repeat[k]>CFG.ATTACK_MAX_SAME_EDGE then
                error('Mehrfacher Kampf an derselben Kante ohne Vorankommen; Sicherheitsstopp.')
            end
            state.last_move_attempt=nil
        end
        return
    end
    if not a or not CFG.REMEMBER_BATTLE_EDGES then return end
    local px,py=pos()
    -- Nur die zuletzt angesteuerte Kante markieren, wenn Maxim am Ausgangspunkt
    -- blieb oder im Kampf darauf zurueckgesetzt wurde. Bei Vorwaertsbewegung
    -- waere die Kante nicht notwendigerweise die Ursache.
    if px~=a.x or py~=a.y then
        record_event('encounter_unlocated','last='..a.x..':'..a.y..':'..a.dir)
        state.last_move_attempt=nil
        return
    end
    local k=tostring(key(a.x,a.y))..'/'..a.dir
    local n=(state.danger_edges[k] or 0)+1
    state.danger_edges[k]=n
    state.last_battle_origin=string.format('%d:%d:%s:%d:%d',a.x,a.y,a.dir,a.tx,a.ty)
    log('GEGNER-ENGSTELLE: Kante '..state.last_battle_origin..' nach Kampf gesperrt; alternative Route suchen.')
    record_event('encounter_edge_blocked',state.last_battle_origin)
    state.last_move_attempt=nil
end

local function grass_cut(x,y,dir)
    local epoch=state.input_epoch
    local tx,ty=x+dir.dx,y+dir.dy
    local before=tile(tx,ty)
    if before~=0x08 and before~=0x18 then return true end
    state.last='Gras bei '..tx..','..ty
    log(string.format('Gras %d,%d (%02X): B',tx,ty,before))
    -- Antippen der Richtung richtet Maxim aus (kann je nach Eingabetiming bewegen).
    hold({[dir.name]=true},CFG.GRASS_TURN_FRAMES)
    idle(5)
    if state.input_epoch~=epoch or field_input_blocked() or battle() then return false end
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
    record_event('grass_cut',string.format('%d:%d',tx,ty))
    return true
end

local function do_move(dir,gx,gy)
    if field_input_blocked() then return 'paused' end
    local epoch=state.input_epoch
    local chest_mask=r(0x1E733)
    local function interrupted()
        return state.input_epoch~=epoch or r(0x1E733)~=chest_mask or field_input_blocked()
    end
    local x,y=pos()
    local tx,ty=x+dir.dx,y+dir.dy
    if not valid(tx,ty) then return 'blocked' end
    local v=tile(tx,ty)
    state.last_move_attempt={x=x,y=y,tx=tx,ty=ty,dir=dir.name}
    if v==0x08 or v==0x18 then
        grass_cut(x,y,dir)
        if battle() then return 'battle' end
        if interrupted() then return 'paused' end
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
            if interrupted() then return 'paused' end
            local nx,ny=pos()
            if nx~=x or ny~=y then
                idle(CFG.RELEASE_FRAMES)
                return 'moved'
            end
        end
        idle(CFG.DOOR_WAIT_FRAMES)
        if battle() then return 'battle' end
        if interrupted() then return 'paused' end
        local nx,ny=pos()
        if nx~=x or ny~=y then return 'moved' end
        if basetile(v)==0x20 then
            log(string.format('Tuer/Wand? bei (%d,%d), Versuch %d/%d, Zielwert=%02X',
                tx,ty,attempt,tries,tile(tx,ty) or 0))
        end
    end
    -- Nicht blind A druecken: A koennte eine Truhe/Dialog oeffnen, obwohl
    -- der Treppensprinter diese Objekte ignorieren soll.
    if interrupted() then return 'paused' end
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
        and not battle() and not field_input_blocked() and actor_ok and target_ok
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

local function await_field_control(reason)
    state.last='Warte Feld: '..reason
    record_event('field_wait',reason)
    for _=1,CFG.FIELD_RESUME_WAIT_FRAMES do
        frame({})
        if battle() then return 'battle' end
        if not field_input_blocked() then
            if await_map_ready(reason,CFG.INIT_WAIT_FRAMES) then
                clear_soft_blocks()
                return 'ready'
            end
            return 'not_ready'
        end
    end
    return 'timeout'
end

local function await_floor(old_sig,oldx,oldy,limit)
    state.last='Treppe / Etagenwechsel'
    log('Treppe erreicht/ausgeloest: warte auf neue Etage ...')
    for i=1,(limit or CFG.TRANSITION_WAIT_FRAMES) do
        frame({})
        if battle() then return 'battle' end
        local x,y=pos()
        if signature()~=old_sig and valid(x,y) then
            -- Header signalisiert neue Etage; erst die komplette Karte laden lassen.
            if await_map_ready('Etagenwechsel',CFG.INIT_WAIT_FRAMES) then
                return 'floor'
            end
            return 'not_ready'
        end
        if field_input_blocked() then return 'paused' end
        if valid(x,y) and (x~=oldx or y~=oldy) then
            record_event('stairs_wait_interrupted','position='..x..':'..y)
            return 'replan'
        end
    end
    return 'unknown'
end

-- Read-only diagnostics reuse this bot's directed collision rules.
-- Candidate battle phases do NOT alter combat timing or controller decisions.
local monitor_loader,monitor_load_error=loadfile(SCRIPT_DIR..'lufia_live_monitor.lua')
if not monitor_loader and package.config:sub(1,1)=='\\' then
    monitor_loader,monitor_load_error=loadfile(legacy_path(SCRIPT_DIR..'lufia_live_monitor.lua'))
end
local monitor_module=assert(monitor_loader,monitor_load_error)()
local retry_loader,retry_error=loadfile(SCRIPT_DIR..'lufia_stair_retry.lua')
if not retry_loader and package.config:sub(1,1)=='\\' then
    retry_loader,retry_error=loadfile(legacy_path(SCRIPT_DIR..'lufia_stair_retry.lua'))
end
local stair_retry=assert(retry_loader,retry_error)()
local heal_loader,heal_error=loadfile(SCRIPT_DIR..'lufia_healing.lua')
if not heal_loader and package.config:sub(1,1)=='\\' then
    heal_loader,heal_error=loadfile(legacy_path(SCRIPT_DIR..'lufia_healing.lua'))
end
local healing_module=assert(heal_loader,heal_error)()
local function load_strategy(name)
    local f,err=loadfile(SCRIPT_DIR..name)
    if not f and package.config:sub(1,1)=='\\' then f,err=loadfile(legacy_path(SCRIPT_DIR..name)) end
    return assert(f,err)()
end
local loot_module=load_strategy('lufia_loot.lua')
local loot_values=load_strategy('lufia_loot_values.lua')
local equipment_module=load_strategy('lufia_equipment.lua')
state.loot={enabled=CFG.AUTO_LOOT,points=0,ranks={}}
local function loot_edge(x,y,nx,ny,dir)
    if not in_map_region(x,y) or not in_map_region(nx,ny) then return false end
    if not edge_allowed(x,y,nx,ny,dir) or edge_is_blocked(x,y,dir)
        or state.danger_edges[edgekey(x,y,dir)] then return false end
    local dest=basetile(tile(nx,ny));local gx,gy=stairs()
    -- Loot detours never introduce the unknown-20 fallback used by the stair route.
    return (nx==gx and ny==gy) or is_door_lane(nx,ny)
        or (is_door_portal(nx,ny) and (dest==0 or dest==0x10 or dest==0x20))
        or dest==0 or dest==0x08 or dest==0x18
        or (top_edge_10(nx,ny) and top_edge_step(x,y,nx,ny,dir))
end
state.stair_retries=0
state.spawned_on_stairs=false

local function retrigger_stair(old_sig,x,y)
    if state.stair_retries>=CFG.STAIR_MAX_RETRIES then
        record_event('stop_stair_retry_limit','attempts='..state.stair_retries)
        error('Treppenwechsel trotz begrenztem Weg-/Zurueck-Test nicht bestaetigt.')
    end
    state.stair_retries=state.stair_retries+1
    state.spawned_on_stairs=false
    log('TREPPEN-RETRY '..state.stair_retries..': sicheres Nachbarfeld und zurueck; links bevorzugt.')
    record_event('stair_retry_start','attempt='..state.stair_retries)
    local result=stair_retry.attempt({
        pos=pos,stairs=stairs,signature=signature,
        ready=function() return not battle() and not field_input_blocked() and map_probe() end,
        record=record_event,
        can_leave=function(px,py,nx,ny,dir)
            if not in_map_region(nx,ny) or is_door_connector(nx,ny) then return false end
            local v=basetile(tile(nx,ny))
            if v~=0 and not (v==0x10 and top_edge_step(px,py,nx,ny,dir)) then return false end
            local back={name=dir.back,dx=-dir.dx,dy=-dir.dy}
            if not edge_allowed(px,py,nx,ny,dir) or not edge_allowed(nx,ny,px,py,back)
                or edge_is_blocked(px,py,dir) or edge_is_blocked(nx,ny,back)
                or state.danger_edges[edgekey(px,py,dir)] then return false end
            local enemies=enemy_map()
            for _,e in ipairs(enemies) do if md(nx,ny,e.x,e.y)<=1 then return false end end
            return true
        end,
        move=function(dir,gx,gy)
            if state.actions>=CFG.MAX_ACTIONS then error('Aktionslimit beim Treppen-Retry erreicht.') end
            state.actions=state.actions+1
            return do_move(dir,gx,gy)
        end,
    })
    if result=='returned' or result=='changed' then
        local outcome=await_floor(old_sig,x,y)
        if outcome=='unknown' and state.stair_retries<CFG.STAIR_MAX_RETRIES then
            return retrigger_stair(old_sig,x,y)
        end
        return outcome
    elseif result=='no_safe_neighbor' then
        record_event('stop_stair_no_safe_neighbor','')
        error('Kein sicheres Nachbarfeld fuer Treppen-Retry; keine blinden Eingaben.')
    end
    return result
end
monitor=monitor_module.new({
    output_dir=CFG.RUN_ROOT,
    route_options={enemy_cost=12,near_cost=1},
    toggle_pause=function()
        state.manual_pause=not state.manual_pause
        return state.manual_pause
    end,
    context=function() return state end,
    enemies=function() local e=enemy_map();return e end,
    edge=function(x,y,nx,ny,dir)
        if not in_map_region(x,y) or not in_map_region(nx,ny) then return false end
        if not edge_allowed(x,y,nx,ny,dir) or edge_is_blocked(x,y,dir)
            or state.danger_edges[edgekey(x,y,dir)] then return false end
        local dest=basetile(tile(nx,ny));local gx,gy=stairs()
        return (nx==gx and ny==gy) or is_door_lane(nx,ny)
            or (is_door_portal(nx,ny) and (dest==0 or dest==0x10 or dest==0x20))
            or dest==0 or dest==0x08 or dest==0x18
            or (top_edge_10(nx,ny) and top_edge_step(x,y,nx,ny,dir))
            or (state.last_plan_unknown==true and dest==0x20)
    end,
})
local healer=healing_module.new({
    read8=r,
    observe=function() return monitor_module.core.decode(r) end,
    epoch=function() return state.input_epoch end,
    frame=frame,
    emit=function(kind,details)
        state.last='HEILUNG: '..kind
        record_event(kind,details)
        if kind~='heal_input' then log('HEILUNG '..kind..': '..details) end
        pcall(monitor.event,kind,details,monitor_module.core.decode(r))
        if kind=='heal_fault' then pcall(monitor.mark,'Heilung Fehler') end
    end,
},{party_threshold=CFG.HEAL_PARTY_THRESHOLD,critical_threshold=CFG.HEAL_CRITICAL_THRESHOLD,
    target_fraction=CFG.HEAL_TARGET_FRACTION})
healer.enabled=CFG.AUTO_HEAL
state.healing=healer
local equipment=equipment_module.new({read8=r,frame=frame,
    observe=function() return monitor_module.core.decode(r) end,
    epoch=function() return state.input_epoch end,
    emit=function(kind,details)
        state.last='AUSRUESTUNG: '..kind
        record_event(kind,details)
        if kind~='equipment_input' then log('AUSRUESTUNG '..kind..': '..details) end
        pcall(monitor.event,kind,details,monitor_module.core.decode(r))
        if kind=='equipment_fault' then pcall(monitor.mark,'Ausrüstung Fehler') end
    end,
},{interval_floors=CFG.EQUIP_INTERVAL_FLOORS})
equipment.enabled=CFG.AUTO_EQUIP
state.equipment=equipment
local cleaned=false
local function cleanup(reason)
    if cleaned then return end
    cleaned=true
    pcall(joypad.set,{},1)
    if recorder.handle then
        pcall(function() recorder.handle:flush();recorder.handle:close() end)
        recorder.handle=nil;recorder.enabled=false
    end
    pcall(monitor.finish,reason)
end
if event and event.onexit then event.onexit(function() cleanup('Lua gestoppt') end,'Lufia Bot+Monitor Abschluss') end
local function run()
log('v1.7.8 + Live-Monitor gestartet. Heilung: '..tostring(CFG.AUTO_HEAL)..'; Truhen: '..tostring(CFG.AUTO_LOOT)..'; Optimal: '..tostring(CFG.AUTO_EQUIP))
log('Kampfmodus: '..CFG.COMBAT_MODE..' | kontrollierter 10-Oberrand: '..tostring(CFG.TRY_TOP_EDGE_10)..' | risikogewichtete Wege')
log('Nur dieses Skript mit Frame-/Controller-Steuerung starten; Monitor wird automatisch geladen.')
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
record_start()
record_floor('script_start')
local monitor_ok,monitor_error=pcall(monitor.tick,true)
if not monitor_ok then
    monitor_failed=true
    log('MONITOR deaktiviert: '..tostring(monitor_error))
    pcall(monitor.finish,'Diagnosefehler: '..tostring(monitor_error))
end
x0,y0=pos();gx0,gy0=stairs()
state.spawned_on_stairs=(x0==gx0 and y0==gy0)
local last_open_mask=r(0x1E733)
log(string.format('Start (%d,%d), Treppe (%d,%d); RAM-Treppe wird bei jedem Schritt neu gelesen.',x0,y0,gx0,gy0))

while state.actions < CFG.MAX_ACTIONS
    and (state.floor<CFG.TARGET_FLOOR or CFG.LOOT_TARGET_FLOOR and state.floor==CFG.TARGET_FLOOR) do
    if state.manual_pause then frame({}) end -- re-observe after manual takeover
    if battle() then remember_encounter();resolve_battle() end
    if field_input_blocked() then
        local resumed=await_field_control('Dialog/Menue/Laden')
        if resumed=='battle' then remember_encounter();resolve_battle()
        elseif resumed~='ready' then
            record_event('stop_field_wait',resumed)
            error('Feldsteuerung nicht wieder bereit. Dialog/Menue manuell schliessen und neu starten.')
        end
    end
    ensure_not_dead('Wegsuche')
    if r(0x1E733)~=last_open_mask then
        record_event('chest_context_changed',last_open_mask..'>'..r(0x1E733))
        clear_soft_blocks()
        last_open_mask=r(0x1E733)
    end
    local x,y=pos();local gx,gy=stairs()
    if not valid(x,y) or not valid(gx,gy) then
        state.last='Uebergang: warte'
        idle(30)
    else
        if signature()~=old_sig then
            log('Header-Ziel geaendert: '..old_sig..' -> '..signature())
            old_sig=signature();state.blocked={};state.edgefails={};state.danger_edges={};state.safety_mode=2;state.attack_repeat={};state.failures=0;state.last_move_from=nil;state.last_plan_safety=nil
            assert(await_map_ready('Headerwechsel',CFG.INIT_WAIT_FRAMES),
                'Kartenraster bei Headerwechsel nicht bereit.')
            state.floor=state.floor+1
            clear_soft_blocks();state.no_path_recoveries=0
            state.stair_retries=0;state.last_move_attempt=nil
            scan_doors()
            scan_bounds()
            record_floor('header_change')
            x,y=pos();gx,gy=stairs()
            state.spawned_on_stairs=(x==gx and y==gy)
            if state.floor>=CFG.TARGET_FLOOR and not CFG.LOOT_TARGET_FLOOR then break end
        end
        if CFG.AUTO_HEAL then
            local outcome,detail=healer.run()
            if outcome=='fault' then
                error('Heilung kontrolliert gestoppt: '..tostring(detail)..'. Details im Recorder/Monitor.')
            elseif outcome=='healed' then
                clear_soft_blocks()
                assert(await_map_ready('Nach Heilung',CFG.INIT_WAIT_FRAMES),'Karte nach Heilmenue nicht bereit.')
                x,y=pos();gx,gy=stairs()
            end
        end
        if CFG.AUTO_EQUIP then
            local outcome,detail=equipment.run(state.floor)
            if outcome=='fault' then
                error('Optimal kontrolliert gestoppt: '..tostring(detail)..'. Details im Monitor.')
            elseif outcome=='interrupted' then
                goto next_decision
            elseif outcome=='optimized' then
                clear_soft_blocks()
                assert(await_map_ready('Nach Optimal',CFG.INIT_WAIT_FRAMES),'Karte nach Ausruestung nicht bereit.')
                x,y=pos();gx,gy=stairs()
            end
        end
        -- Bereits beobachtete blockierte 10-Kanten bleiben dauerhaft blockiert.
        local path,reason=route(x,y,gx,gy)
        if not path and next(state.soft_blocked) and state.no_path_recoveries<CFG.NO_PATH_RECOVERY_LIMIT then
            state.no_path_recoveries=state.no_path_recoveries+1
            record_event('wait_temporary_blocks','attempt='..state.no_path_recoveries)
            log('Kein Pfad wegen temporaerer Blockaden: Controller frei, begrenzt warten.')
            idle(CFG.SOFT_BLOCK_FRAMES)
            if field_input_blocked() then
                local resumed=await_field_control('Interaktion nach Bewegungssperre')
                if resumed~='ready' then error('Interaktion nicht beendet; kontrollierter Stopp.') end
            end
            assert(await_map_ready('Neue Wegpruefung',CFG.INIT_WAIT_FRAMES),'Karte nach Unterbrechung nicht bereit.')
            clear_soft_blocks()
            x,y=pos();gx,gy=stairs()
            path,reason=route(x,y,gx,gy)
        end
        if not path then
            log('STOP: '..reason..string.format(' | pos=(%d,%d) stair=(%d,%d)',x,y,gx,gy))
            if next(state.danger_edges) then log('ENGSTELLE: Kampf oder bewusstes Weglocken erforderlich; wiederholte Kampfkante bleibt gesperrt.') end
            record_event('stop_no_path',reason)
            error('Pfad nicht gefunden; keine zufaelligen Bewegungen ausgefuehrt.')
        end
        local loot_choice,loot_handled
        if CFG.AUTO_LOOT and #path>0 then
            local o=monitor_module.core.decode(r)
            o.loot_floor=CFG.START_DUNGEON_FLOOR and CFG.START_DUNGEON_FLOOR+state.floor-1
                or (o.floor_raw>1 and o.floor_raw-1 or state.floor)
            local enemies=enemy_map()
            local analysis=monitor_module.core.analyze_routes(o,loot_edge,enemies,{enemy_cost=12,near_cost=1})
            local ranks
            loot_choice,ranks=loot_module.choose(o,analysis,state.loot,loot_values)
            state.loot.ranks=ranks
            if loot_choice then
                local c=loot_choice.chest
                local old_selected=state.loot.selected
                state.loot.selected=c.index
                if old_selected~=c.index then
                    local details=string.format('index=%d;%s;value=%.1f;detour=%d;score=%.1f',
                        c.index,c.name,loot_choice.value,loot_choice.route.detour,loot_choice.score)
                    record_event('loot_target',details);log('TRUHE '..details)
                end
                if #loot_choice.route.path>0 then
                    path=loot_choice.route.path
                    monitor.set_plan({action='Truhe '..c.index..': '..path[1].name,steps=#path,
                        score=loot_choice.score,safety=2,unknown=false,x=x,y=y,signature=o.signature})
                else
                    loot_handled=true;state.actions=state.actions+1
                    record_event('chest_attempt','index='..c.index..';raw='..c.raw)
                    local outcome,detail=loot_module.open({read8=r,frame=frame,
                        observe=function() return monitor_module.core.decode(r) end,
                        epoch=function() return state.input_epoch end},c)
                    state.loot.target=nil;state.loot.selected=nil
                    state.loot.failed[c.index]=true -- one bounded interaction per chest per floor
                    if outcome=='opened' then
                        equipment.note_loot(c,detail.received)
                        local points=0
                        if detail.received and not state.loot.credited[c.index] then
                            points=loot_choice.value;state.loot.credited[c.index]=true
                            state.loot.points=state.loot.points+points
                        end
                        local details=string.format('index=%d;%s;received=%s;points=%.1f;mask=%d',
                            c.index,c.name,tostring(detail.received),points,detail.mask or o.open_mask)
                        record_event('chest_opened',details);log('TRUHE offen: '..details)
                        clear_soft_blocks()
                        assert(await_map_ready('Nach Truhe',CFG.INIT_WAIT_FRAMES),'Karte nach Truhe nicht bereit.')
                    elseif outcome=='battle' then remember_encounter();resolve_battle()
                    elseif outcome=='paused' or outcome=='skipped' then record_event('chest_interrupted',outcome..':'..tostring(detail))
                    elseif outcome=='opening_not_observed' then
                        record_event('chest_skipped',outcome);log('TRUHE nicht bestaetigt; weiter zur Treppe.')
                    else
                        record_event('chest_fault',outcome);pcall(monitor.mark,'Truhe Fehler')
                        error('Truheninteraktion kontrolliert gestoppt: '..outcome)
                    end
                end
            else state.loot.selected=nil end
        end
        if not loot_handled and not loot_choice and state.floor>=CFG.TARGET_FLOOR and CFG.LOOT_TARGET_FLOOR then
            state.goal_complete=true
            record_event('target_floor_collected','observed_floor='..state.floor)
            break
        end
        if loot_handled then
            idle(1) -- fresh field/party/chest observation before another plan
        elseif #path==0 then
            local outcome
            if state.spawned_on_stairs then outcome=retrigger_stair(old_sig,x,y)
            else
                outcome=await_floor(old_sig,x,y,CFG.STAIR_INITIAL_WAIT_FRAMES)
                if outcome=='unknown' then outcome=retrigger_stair(old_sig,x,y) end
            end
            if outcome=='battle' then remember_encounter();resolve_battle()
            elseif outcome=='floor' then
                local ns=signature()
                log('Neue Etage erkannt: '..ns)
                record_event('floor_change',ns)
                state.floor=state.floor+1
                clear_soft_blocks();state.no_path_recoveries=0
                state.stair_retries=0;state.last_move_attempt=nil
                old_sig=ns
                state.blocked={};state.edgefails={};state.danger_edges={};state.safety_mode=2;state.attack_repeat={};state.failures=0;state.last_move_from=nil;state.last_plan_safety=nil
                scan_doors()
                scan_bounds()
                record_floor('stairs')
                local px,py=pos();local tx,ty=stairs()
                state.spawned_on_stairs=(px==tx and py==ty)
            elseif outcome=='replan' or outcome=='paused' then
                state.last_move_attempt=nil
                state.last='Treppenwarten unterbrochen; Zustand neu pruefen'
                idle(1)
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
                remember_encounter()
                resolve_battle();ensure_not_dead('Kampfende');state.failures=0
            elseif result=='paused' then
                state.last_move_attempt=nil
                clear_soft_blocks()
                record_event('move_paused','field_not_ready')
                idle(1)
            elseif result=='moved' then
                if loot_choice then state.loot.moves=state.loot.moves+1 end
                state.failures=0
                state.no_path_recoveries=0
                state.last_move_from={x=x,y=y}
                local nx,ny=pos()
                record_event('move',dir.name)
                state.last_move_attempt=nil
                if md(nx,ny,x,y)>4 or signature()~=old_sig then
                    log('Moeglicher Stockwerkswechsel '..x..','..y..' -> '..nx..','..ny)
                    -- Koordinatensprung kann Raumwechsel oder Treppe sein.
                    idle(55)
                end
            else
                state.last_move_attempt=nil
                state.failures=state.failures+1
                if result=='blocked' then
                    local ek=edgekey(x,y,dir)
                    local n=(state.edgefails[ek] or 0)+1
                    state.edgefails[ek]=n
                    -- Eine Wand nicht ewig probieren; bei einer moeglichen Tuer
                    -- laenger testen, bevor man den Weg endgueltig ausschliesst.
                    local v=tile(x+dir.dx,y+dir.dy)
                    local maxfailed=(basetile(v)==0x20 or is_door_connector(x,y) or is_door_connector(x+dir.dx,y+dir.dy)) and 2 or 1
                    local structural=(basetile(v)==0x10 or basetile(v)==0x20 or basetile(v)==0x30)
                    if not structural then
                        state.soft_blocked[ek]=state.framecount+CFG.SOFT_BLOCK_FRAMES
                        record_event('temporary_edge_blocked',x..':'..y..':'..dir.name)
                        log('Bodenkante nur voruebergehend gesperrt: '..x..','..y..' '..dir.name)
                    elseif n>=maxfailed then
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
    ::next_decision::
end
if state.goal_complete or state.floor>=CFG.TARGET_FLOOR and not CFG.LOOT_TARGET_FLOOR then
    log('ZIEL ERREICHT: Etage '..state.floor..(state.goal_complete and ' nach Truhenauswahl.' or ' bei Ankunft.'))
    record_event('success','observed_floor='..state.floor..';loot_target_floor='..tostring(CFG.LOOT_TARGET_FLOOR))
else
    log('SICHERHEITSSTOPP: Aktionen='..state.actions..' Etage='..state.floor..'.')
    record_event('stop_limit','actions='..state.actions)
end
end
local ok,err=xpcall(run,debug.traceback)
if not ok then
    pcall(record_event,'stop_error',tostring(err))
    log(tostring(err))
end
cleanup(ok and 'Bot beendet' or 'Botfehler')
if not ok then error(err) end
