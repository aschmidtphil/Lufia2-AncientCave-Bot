-- LUFIA II (DE) - Episodenbetrieb fuer RL-Datensammlung (18.11.2026).
-- STARTDATEI NUR FUER DEN EPISODENBETRIEB. Normales Spielen weiterhin mit
-- lufia_ahnenhoehlen_bot_v1_7_9.lua. Beide nie gleichzeitig starten.
--
-- Ablauf je Episode:
--   1. Spielstand-Slot 9 laden (Nutzer 18.11.: F9 = Stand vor dem Hoehleneingang).
--   2. Zufallspause, dann einzeln nach oben gehen, zwischen den Schritten Zufallspausen
--      (Nutzer: 3-4 Schritte; unterschiedliche Zeitpunkte sollen unterschiedliche Etagen ergeben -
--      ob das im deutschen Spiel wirkt, misst die Layout-Signatur je Episode).
--   3. Erst wenn Etage 1 sicher geladen ist (Kopfzeilen-Rohwert 2), den Bot frisch laden.
--   4. Ereignisse und Ergebnis gehen ueber lufia_rl_bridge.lua an Python (optional).
-- Liest WRAM nur; Eingaben nur beim Hineingehen. Der Bot spielt unveraendert.
local SCRIPT_DIR=(debug.getinfo(1,'S').source:gsub('^@','')):match('^(.*[/\\])') or './'
local function legacy_path(p)
    return (p:gsub('\195([\128-\191])',function(c) return string.char(c:byte()+64) end)
             :gsub('\194([\160-\191])',function(c) return c end))
end
local function load_module(name)
    local f,err=loadfile(SCRIPT_DIR..name)
    if not f and package.config:sub(1,1)=='\\' then f,err=loadfile(legacy_path(SCRIPT_DIR..name)) end
    return f,err
end

local CFG={
    SLOT=9,                  -- [Nutzerangabe] Stand vor dem Hoehleneingang
    EPISODES=0,              -- 0 = bis Python STOP sendet oder das Skript gestoppt wird
    START_PAUSE={0,180},     -- Frames ohne Eingabe nach dem Laden (Zufall)
    -- 19.11. [DE, Hypothese aus 7 Einstiegen]: zwei Episoden mit gleicher Pause zwischen Schritt 2
    -- und 3 (32) ergaben dieselbe Hoehle und einen identischen Lauf, obwohl alle anderen Pausen
    -- verschieden waren. Der Zufall scheint erst nach Schritt 2 zu laufen; 0-45 erlaubte dann nur
    -- ~46 Hoehlen. Breiter streuen (kostet ungebremst nur Sekundenbruchteile).
    STEP_PAUSE={0,600},      -- Frames zwischen zwei Schritten (Zufall)
    WALK_BUTTON='Up',
    WALK_MAX_STEPS=8,        -- Nutzer: 3-4 Schritte reichen; mehr = Fehler
    STEP_HOLD_MAX=40,        -- Frames Druck je Schritt, bis sich die Position aendert
    ENTER_WAIT_FRAMES=900,   -- auf voll geladene Etage 1 warten
    FLOOR1_RAW=2,            -- [Bot-Annahme, Laeufe bestaetigen Startetage 1] Etage = Rohwert-1
    MAX_ENTRY_FAULTS=3,      -- so viele Fehlversuche in Folge -> Betrieb beenden
    BOT_FILE='lufia_ahnenhoehlen_bot_v1_7_9.lua',
    USE_PYTHON=true,         -- ohne Python laufen die Episoden trotzdem (nur lokale Logs)
    STOP_IF_PYTHON_LOST=true,-- war Python verbunden und faellt aus: nach der Episode aufhoeren
    SOCKET_TIMEOUT_MS=5000,
    EVENT_OBS=true,          -- jedem Ereignis eine kompakte Beobachtung anhaengen
    -- 26.11. [Nutzer]: Laeufe in Folge. Nach einer Niederlage steht die Gruppe auf dem Ausgangs-
    -- teleporter; Gegenstaende aus blauen Truhen bleiben im Beutel. Statt Slot 9 zu laden, zu Fuss
    -- zum Eingang (Route siehe RETURN_ROUTE, 27.11. korrigiert) ->
    -- gleicher Punkt wie Slot 9, dann wie gewohnt hinein. Serie = so viele Laeufe in Folge; danach,
    -- bei Bot-Fehlern oder wenn der Rueckweg nicht am Slot-9-Punkt endet: Slot 9.
    CHAIN_RUNS=3,
    -- 27.11. [Nutzer, nachgesehen; DE-Test mit lufia_rueckweg_test.lua bestaetigt, Ende 00F0:13:10 =
    -- Slot-9-Punkt]: 5x Unten, zur Person hinwenden (6. Unten bewegt nicht), 0,5 s, A, 3 s, A, 2 s, A,
    -- 5x Unten, 10x Rechts, 3x Oben, 3x A (nach 2 A lief das Gespraech noch), 4x Oben.
    -- 'wait' = Frames ohne Eingabe (60 = 1 s); 'face' = kurz druecken ohne Bewegungspruefung.
    RETURN_ROUTE={{'Down',5},{'face','Down'},{'wait',30},{'A',1},{'wait',180},{'A',1},{'wait',120},{'A',1},
        {'Down',5},{'Right',10},{'Up',3},{'A',3},{'Up',4}},
    RETURN_SETTLE=180,       -- Frames nach Laufende, bevor der Rueckweg beginnt
    -- 26.11. [Nutzer]: Nach der Niederlage dauert es, bis die Gruppe wirklich auf dem Ausgangs-
    -- teleporter steht. Warten, bis die Karte die des Slot-9-Punkts ist und Position/Karte
    -- RETURN_STABLE Frames unveraendert bleiben (hoechstens RETURN_ARRIVE_MAX Frames).
    RETURN_STABLE=120,
    RETURN_ARRIVE_MAX=3600,
    RETURN_A_WAIT=90,        -- Frames zwischen zwei A beim Ansprechen
    RETURN_STEP_HOLD=40,     -- Frames Druck je Schritt, bis sich die Position aendert
    -- 28.11. [Nutzer]: Endlos-Modus. Nach jedem kompletten Lauf (Niederlage + bestaetigter Rueckweg,
    -- Gruppe steht am Slot-9-Punkt vor den Schritten nach oben) wird gespeichert; geladen wird kuenftig
    -- immer dieser Stand statt Slot 9 (blaue Items sammeln sich an). Alle Slots 0-9 sind belegt ->
    -- eigene Datei im BizHawk-State-Ordner (vorheriger Stand bleibt als .prev). Serie ohne Grenze.
    ENDLESS=true,
    ENDLESS_FILE=((os and os.getenv and os.getenv('USERPROFILE')) or '.')
        ..'\\Desktop\\BizHawk\\SNES\\State\\Lufia (Germany).Endlos.State',
    -- Laufbilanz ueber Sitzungen (eine Zeile je Lauf, status gezaehlt/verworfen/abgebrochen).
    STATS_FILE='../Lufia_RAM_Lab/endlos_bilanz.csv',
    -- 28.11. [Nutzer]: jeder zweite Lauf startet vom tiefsten Speicherstand (Etage 40, 50, ...; der Bot
    -- speichert sie, CHECKPOINT_* in der Bot-Datei). Unbegrenzt oft. false = aus.
    CHECKPOINT_EVERY_OTHER=false, -- 30.11. [Nutzer]: "starte ab Etage 1" (vorher true)
    CHECKPOINT_PREFIX=((os and os.getenv and os.getenv('USERPROFILE')) or '.')
        ..'\\Desktop\\BizHawk\\SNES\\State\\Lufia (Germany).'..((os and os.getenv and os.getenv('LUFIA_SPEICHER_TEST')=='1') and 'TestEtage' or 'Etage'),
    CHECKPOINT_FLOORS=(os and os.getenv and os.getenv('LUFIA_SPEICHER_TEST')=='1') and {2,3,4,5,6,7,8,9,10} or {40,50,60,70,80,90,100},
    -- 02.12. [Nutzer]: "Spielstand auf 70 laden und versuchen, bis 99 zu kommen" - jeder Lauf startet vom
    -- Speicherstand dieser Etage (Umgebungsvariable LUFIA_START_ETAGE, z. B. 70). nil = normal ab Etage 1.
    CHECKPOINT_START=(os and os.getenv and tonumber(os.getenv('LUFIA_START_ETAGE') or '')) or nil,
    -- 05.12. [Nutzer]: "den F1-Slot laden (2 Todeswaffen) und bis Etage 99 kommen" - jeder Lauf laedt diesen
    -- BizHawk-Schnellspeicher (Umgebungsvariable LUFIA_START_SLOT, 1-9). Muss in der Hoehle auf einer Etage stehen.
    START_SLOT=(os and os.getenv and tonumber(os.getenv('LUFIA_START_SLOT') or '')) or nil,
    -- 06.12. [Nutzer]: beliebige Speicherstand-Datei (Einstellungen: Endkampf-Speicherstand Etage 98/99, neuester).
    START_FILE=(os and os.getenv and os.getenv('LUFIA_START_DATEI')~='' and os.getenv('LUFIA_START_DATEI')) or nil,
    -- 05.12. Serienlaenge (RL_Datensammlung_starten.bat setzt LUFIA_EPISODES) - nur Anzeige im Monitor.
    SERIES_TOTAL=(os and os.getenv and tonumber(os.getenv('LUFIA_EPISODES') or '')) or 0,
    -- 29.11. Testmodus: schon der erste Lauf nutzt einen vorhandenen Test-Stand.
    CHECKPOINT_TEST=(os and os.getenv and os.getenv('LUFIA_SPEICHER_TEST')=='1'),
}

local function open_file(p,mode)
    local f,err=io.open(p,mode)
    if not f and package.config:sub(1,1)=='\\' then f,err=io.open(legacy_path(p),mode) end
    return f,err
end
local function r(a) return memory.read_u8(a,'WRAM') end
local function word(a) return r(a)+256*r(a+1) end
local function log(s)
    local line='[EPISODEN] '..s
    if console and console.log then console.log(line) else print(line) end
end
local function idle(n,label)
    for _=1,n do
        joypad.set({},1)
        if label and gui and gui.text then gui.text(4,10,label) end
        emu.frameadvance()
    end
end

local core_loader,core_err=load_module('lufia_monitor_core.lua')
local core=core_loader and core_loader() or nil
if not core then log('Monitor-Kern nicht geladen ('..tostring(core_err)..'); Ereignisse ohne Beobachtung.') end
local bridge_loader,bridge_err=load_module('lufia_rl_bridge.lua')
local bridge_module=assert(bridge_loader,bridge_err)()

local function observe()
    if not core then return nil end
    local ok,o=pcall(core.decode,r)
    if not ok then return nil end
    return bridge_module.observe(o)
end

-- Layout-Fingerabdruck der Etage 1: Treppe, Startfeld, Truhen, Raumraster 7F:EA00.
local function layout_signature()
    local h=0
    for i=0,255 do h=(h*31+r(0x1EA00+i))%4294967296 end
    for i=0,31 do h=(h*31+r(0x1E733+i))%4294967296 end
    return string.format('%02X%02X-%02X%02X-%d-%08X',r(0x1E6AB),r(0x1E6AC),r(0x1E6A9),r(0x1E6AA),r(0x1E734),h)
end

local function floor_ready()
    local px,py=r(0x06BA),r(0x06E2)
    local sx,sy=r(0x1E6AB),r(0x1E6AC)
    local ox,oy=r(0x1E6A9),r(0x1E6AA)
    return r(0x0A13)~=0xFF and px<96 and py<84 and sx<96 and sy<84 and ox<96 and oy<84
        and not (sx==0 and sy==0) and not (ox==0 and oy==0)
end

local slot_point=nil   -- Karte/Position direkt nach dem Laden von Slot 9 (Ziel des Rueckwegs)

-- 28.11. Endlos-Stand: Datei + Begleitdatei (.txt: Generation, Punkt, Zeit).
local endless={}
function endless.read_meta()
    local f=open_file(CFG.ENDLESS_FILE..'.txt','r')
    if not f then return nil end
    local m={}
    for line in f:lines() do local k,v=line:match('^([%w_]+)=(.*)$');if k then m[k]=v end end
    f:close()
    m.generation=tonumber(m.generation);m.map=tonumber(m.map);m.x=tonumber(m.x);m.y=tonumber(m.y)
    if not (m.generation and m.map and m.x and m.y) then return nil end
    local st=open_file(CFG.ENDLESS_FILE,'rb')
    if not st then return nil end
    st:close()
    return m
end
function endless.save(point,info)
    local old=endless.read_meta()
    local gen=(old and old.generation or 0)+1
    -- vorherigen Stand als .prev behalten
    local src=open_file(CFG.ENDLESS_FILE,'rb')
    if src then
        local data=src:read('*a');src:close()
        local dst=open_file(CFG.ENDLESS_FILE..'.prev','wb')
        if dst then dst:write(data);dst:close() end
    end
    local ok=pcall(savestate.save,CFG.ENDLESS_FILE)
    local check=ok and open_file(CFG.ENDLESS_FILE,'rb')
    if not check then return false,'speichern_fehlgeschlagen' end
    check:close()
    local f=open_file(CFG.ENDLESS_FILE..'.txt','w')
    if not f then return false,'meta_nicht_schreibbar' end
    f:write(string.format('generation=%d\nmap=%d\nx=%d\ny=%d\nsaved=%s\n%s',gen,point.map,point.x,point.y,
        os.date('%Y-%m-%d %H:%M:%S'),info or ''))
    f:close()
    return true,gen
end

-- 26.11. Rueckweg vom Ausgangsteleporter zum Slot-9-Punkt. true oder false,grund.
local function walk_back()
    idle(CFG.RETURN_SETTLE,'Rueckweg: warten')
    if not slot_point then return false,'slot_punkt_unbekannt' end
    local stable,last,waited=0,nil,0
    while stable<CFG.RETURN_STABLE do
        if waited>=CFG.RETURN_ARRIVE_MAX then
            return false,string.format('teleporter_nicht_erreicht_%04X_%d_%d',word(0x05AC),r(0x06BA),r(0x06E2))
        end
        local now=string.format('%04X:%d:%d',word(0x05AC),r(0x06BA),r(0x06E2))
        if word(0x05AC)==slot_point.map and now==last then stable=stable+1 else stable=0 end
        last=now
        idle(1,'Rueckweg: warten auf Ausgangsteleporter');waited=waited+1
    end
    log(string.format('Rueckweg: Start bei %s nach %d Frames Warten.',last,waited+CFG.RETURN_SETTLE))
    for _,leg in ipairs(CFG.RETURN_ROUTE) do
        local key,n=leg[1],leg[2]
        if key=='wait' then idle(n,'Rueckweg: warten '..n);n=0 end
        if key=='face' then
            for _=1,8 do joypad.set({[n]=true},1);emu.frameadvance() end
            idle(4);n=0
        end
        for k=1,n do
            if key=='A' then
                joypad.set({A=true},1);emu.frameadvance();emu.frameadvance();emu.frameadvance()
                idle(CFG.RETURN_A_WAIT,'Rueckweg: A '..k..'/'..n)
            else
                local x0,y0,m0=r(0x06BA),r(0x06E2),word(0x05AC)
                local held=0
                repeat
                    joypad.set({[key]=true},1)
                    emu.frameadvance();held=held+1
                until held>=CFG.RETURN_STEP_HOLD or r(0x06BA)~=x0 or r(0x06E2)~=y0 or word(0x05AC)~=m0
                idle(4,'Rueckweg: '..key..' '..k..'/'..n)
                if r(0x06BA)==x0 and r(0x06E2)==y0 and word(0x05AC)==m0 then
                    -- Ueberblendung/Text: kurz warten und einmal nachfassen
                    idle(60)
                    held=0
                    repeat
                        joypad.set({[key]=true},1)
                        emu.frameadvance();held=held+1
                    until held>=CFG.RETURN_STEP_HOLD or r(0x06BA)~=x0 or r(0x06E2)~=y0 or word(0x05AC)~=m0
                    idle(4)
                    if r(0x06BA)==x0 and r(0x06E2)==y0 and word(0x05AC)==m0 then
                        return false,string.format('schritt_%s_%d_ohne_bewegung_%d_%d',key,k,x0,y0)
                    end
                end
            end
        end
    end
    idle(30)
    local here={map=word(0x05AC),x=r(0x06BA),y=r(0x06E2)}
    if here.map~=slot_point.map or here.x~=slot_point.x or here.y~=slot_point.y then
        return false,string.format('ziel_%04X_%d_%d_statt_%04X_%d_%d',here.map,here.x,here.y,
            slot_point.map,slot_point.x,slot_point.y)
    end
    return true
end

-- Gibt true,info oder false,grund zurueck. on_foot: kein Laden, Gruppe steht schon am Slot-9-Punkt.
local function enter_cave(ep,on_foot)
    local source=on_foot and 'zu_fuss' or ('slot'..CFG.SLOT)
    local generation=nil
    if not on_foot then
        local meta=CFG.ENDLESS and endless.read_meta()
        local done=false
        if meta then
            local okl=pcall(savestate.load,CFG.ENDLESS_FILE)
            idle(2)
            if okl and word(0x05AC)==meta.map and r(0x06BA)==meta.x and r(0x06E2)==meta.y then
                slot_point={map=meta.map,x=meta.x,y=meta.y}
                source='endlos';generation=meta.generation;done=true
            else
                log(string.format('Endlos-Stand passt nicht (geladen %04X:%d:%d, erwartet %04X:%d:%d): Slot %d.',
                    word(0x05AC),r(0x06BA),r(0x06E2),meta.map,meta.x,meta.y,CFG.SLOT))
            end
        end
        if not done then
            local loaded=savestate.loadslot(CFG.SLOT)
            if loaded==false then return false,'slot_'..CFG.SLOT..'_nicht_ladbar',true end
            idle(2)
            slot_point={map=word(0x05AC),x=r(0x06BA),y=r(0x06E2)}
        end
    end
    local start={map=word(0x05AC),raw=r(0x1E696),x=r(0x06BA),y=r(0x06E2)}
    local pauses={}
    local p0=math.random(CFG.START_PAUSE[1],CFG.START_PAUSE[2])
    pauses[#pauses+1]=p0
    idle(p0,'Episode '..ep..': Zufallspause '..p0)
    local transition=false
    local steps=0
    for step=1,CFG.WALK_MAX_STEPS do
        steps=step
        local x0,y0=r(0x06BA),r(0x06E2)
        local held=0
        repeat
            joypad.set({[CFG.WALK_BUTTON]=true},1)
            emu.frameadvance();held=held+1
        until held>=CFG.STEP_HOLD_MAX or r(0x06BA)~=x0 or r(0x06E2)~=y0
            or word(0x05AC)~=start.map or r(0x1E696)~=start.raw
        idle(4)
        local x,y=r(0x06BA),r(0x06E2)
        if word(0x05AC)~=start.map or r(0x1E696)~=start.raw
            or math.abs(x-x0)+math.abs(y-y0)>2 then
            transition=true;break
        end
        local p=math.random(CFG.STEP_PAUSE[1],CFG.STEP_PAUSE[2])
        pauses[#pauses+1]=p
        idle(p,'Episode '..ep..': Schritt '..step..', Pause '..p)
    end
    -- Auch ohne sichtbaren Sprung kann die Ueberblendung noch laufen: auf Etage 1 warten.
    local ready=false
    for _=1,CFG.ENTER_WAIT_FRAMES do
        if r(0x1E696)==CFG.FLOOR1_RAW and floor_ready()
            and (transition or word(0x05AC)~=start.map) then ready=true;break end
        idle(1)
    end
    local info={steps=steps,pauses=pauses,start_map=start.map,map=word(0x05AC),
        floor_raw=r(0x1E696),transition=transition,on_foot=on_foot and true or false,
        source=source,generation=generation}
    if not ready then return false,'etage1_nicht_erkannt',false,info end
    return true,info
end

local function count_true(t) local n=0 for _ in pairs(t) do n=n+1 end return n end

-- 28.11. Tiefster vorhandener Speicherstand (Datei + .txt mit floor/floor_raw) oder nil.
local function deepest_checkpoint()
    local best
    for _,fl in ipairs(CFG.CHECKPOINT_FLOORS) do
        local path=CFG.CHECKPOINT_PREFIX..fl..'.State'
        local st=open_file(path,'rb')
        local meta=st and open_file(path..'.txt','r')
        if st then st:close() end
        if meta then
            local m={}
            for line in meta:lines() do local k,v=line:match('^([%w_]+)=(.*)$');if k then m[k]=v end end
            meta:close()
            local raw=tonumber(m.floor_raw)
            if raw then best={floor=fl,floor_raw=raw,path=path} end
        end
    end
    return best
end
-- 02.12. Bestimmter Speicherstand (CFG.CHECKPOINT_START) oder nil.
local function fixed_checkpoint(fl)
    local path=CFG.CHECKPOINT_PREFIX..fl..'.State'
    local st=open_file(path,'rb')
    local meta=st and open_file(path..'.txt','r')
    if st then st:close() end
    if not meta then return nil end
    local m={}
    for line in meta:lines() do local k,v=line:match('^([%w_]+)=(.*)$');if k then m[k]=v end end
    meta:close()
    local raw=tonumber(m.floor_raw)
    return raw and {floor=fl,floor_raw=raw,path=path} or nil
end
-- Vom Speicherstand starten: laden, Zufallspause, auf voll geladene Etage warten.
local function enter_checkpoint(ep,cp)
    local ok=pcall(savestate.load,cp.path)
    idle(2)
    if not ok then return false,'speicherstand_nicht_ladbar' end
    local p0=math.random(CFG.START_PAUSE[1],CFG.START_PAUSE[2])
    idle(p0,'Episode '..ep..': Speicherstand Etage '..cp.floor..', Pause '..p0)
    for _=1,CFG.ENTER_WAIT_FRAMES do
        if r(0x1E696)==cp.floor_raw and floor_ready() then
            return true,{steps=0,pauses={p0},start_map=word(0x05AC),map=word(0x05AC),floor_raw=r(0x1E696),
                transition=false,on_foot=false,source='etage'..cp.floor,generation=nil}
        end
        idle(1)
    end
    return false,'speicherstand_etage_nicht_erkannt'
end

-- 05.12. Vom Schnellspeicher-Slot starten (CFG.START_SLOT): laden, Zufallspause, auf voll geladene Etage warten.
local function enter_slot(ep,slot)
    local ok,loaded=pcall(savestate.loadslot,slot)
    idle(2)
    if not ok or loaded==false then return false,'slot_'..slot..'_nicht_ladbar' end
    local p0=math.random(CFG.START_PAUSE[1],CFG.START_PAUSE[2])
    idle(p0,'Episode '..ep..': Slot F'..slot..', Pause '..p0)
    for _=1,CFG.ENTER_WAIT_FRAMES do
        if r(0x1E696)>=CFG.FLOOR1_RAW and floor_ready() then
            return true,{steps=0,pauses={p0},start_map=word(0x05AC),map=word(0x05AC),floor_raw=r(0x1E696),
                transition=false,on_foot=false,source='slot'..slot,generation=nil}
        end
        idle(1)
    end
    return false,'slot_'..slot..'_keine_etage'
end

-- 06.12. Von einer Speicherstand-Datei starten (CFG.START_FILE): laden, Zufallspause, auf voll geladene Etage warten.
local function enter_file(ep,path)
    local ok=pcall(savestate.load,path)
    idle(2)
    if not ok then return false,'datei_nicht_ladbar' end
    local p0=math.random(CFG.START_PAUSE[1],CFG.START_PAUSE[2])
    idle(p0,'Episode '..ep..': Datei '..tostring(path):match('[^\\/]+$')..', Pause '..p0)
    for _=1,CFG.ENTER_WAIT_FRAMES do
        if r(0x1E696)>=CFG.FLOOR1_RAW and floor_ready() then
            return true,{steps=0,pauses={p0},start_map=word(0x05AC),map=word(0x05AC),floor_raw=r(0x1E696),
                transition=false,on_foot=false,source='datei',generation=nil}
        end
        idle(1)
    end
    return false,'datei_keine_etage'
end

-- 28.11. Startstand eines Laufs (vergleichbar machen): Beutel, Ausruestung, Stufen, Kapsel.
local function start_state()
    if not core then return {} end
    local ok,o=pcall(core.decode,r)
    if not ok or not o then return {} end
    local inv={}
    for id,q in pairs(o.inventory or {}) do inv[#inv+1]=string.format('%d:%d',id,q) end
    table.sort(inv)
    local party={}
    for _,c in ipairs(o.party or {}) do
        local eq={}
        for _,e in ipairs(c.equipment or {}) do eq[#eq+1]=tostring(e.id) end
        party[#party+1]=string.format('%d@%d[%s]',c.id or -1,c.level or 0,table.concat(eq,'/'))
    end
    local cap=o.capsule or {}
    return {inventory=table.concat(inv,' '),party=table.concat(party,' '),
        capsule=string.format('%s:%s:%s',tostring(cap.id),tostring(cap.form),tostring(cap.level))}
end

-- 28.11. Laufbilanz anhaengen (CSV, ueber Sitzungen). status: gezaehlt / verworfen / abgebrochen.
local function append_stats(row)
    local path=SCRIPT_DIR..CFG.STATS_FILE
    local f=open_file(path,'r')
    local fresh=not f
    if f then f:close() end
    f=open_file(path,'a')
    if not f then return false end
    local cols={'sitzung','episode','serie','quelle','generation','status','etage','grund','start_beutel',
        'start_gruppe','start_kapsel','kapsel_bilanz'}
    if fresh then f:write(table.concat(cols,';')..'\n') end
    local out={}
    for _,c in ipairs(cols) do out[#out+1]=(tostring(row[c] or '')):gsub('[;\r\n]',',') end
    f:write(table.concat(out,';')..'\n')
    f:close()
    return true
end

local function main()
    math.randomseed(os.time()+math.floor((os.clock()*1000)%100000))
    local bridge=bridge_module.new({comm=comm,log=log,timeout_ms=CFG.SOCKET_TIMEOUT_MS,reconnect=true})
    local python=false
    if CFG.USE_PYTHON then
        python=bridge.connect({type='hello',slot=CFG.SLOT,bot=CFG.BOT_FILE,
            pause_range={CFG.START_PAUSE[1],CFG.START_PAUSE[2],CFG.STEP_PAUSE[1],CFG.STEP_PAUSE[2]}})
        if not python then log('Weiter ohne Python: Episoden laufen, Daten nur lokal im Lab-Ordner.') end
    end
    local layouts={}
    local faults=0
    local ep=0
    local chain=0          -- Laeufe in der aktuellen Serie
    local on_foot=false    -- naechster Einstieg zu Fuss (nach Niederlage und gelungenem Rueckweg)
    local last_walk=nil    -- Ergebnis des letzten Rueckwegs (geht mit episode_start ins Protokoll)
    local session=os.date('%Y%m%d_%H%M%S')
    local chain_limit=CFG.ENDLESS and math.huge or CFG.CHAIN_RUNS
    while CFG.EPISODES<=0 or ep<CFG.EPISODES do
        ep=ep+1
        if not on_foot then chain=0 end
        chain=chain+1
        local ok,info,fatal,detail
        -- 28.11.: jeder zweite Lauf vom tiefsten Speicherstand (falls vorhanden).
        local cp=CFG.CHECKPOINT_START and fixed_checkpoint(CFG.CHECKPOINT_START)
            or CFG.CHECKPOINT_EVERY_OTHER and (ep%2==0 or CFG.CHECKPOINT_TEST) and deepest_checkpoint() or nil
        if CFG.START_FILE then
            ok,info=enter_file(ep,CFG.START_FILE)
            on_foot=false;chain=1
            if not ok then fatal=true end
        elseif CFG.START_SLOT then
            ok,info=enter_slot(ep,CFG.START_SLOT)
            on_foot=false;chain=1
            if not ok then fatal=true end
        elseif CFG.CHECKPOINT_START and not cp then
            -- 06.12.: fest gewaehlter Speicherstand fehlt -> anhalten statt ab Etage 1 loszulaufen.
            ok,info,fatal=false,'speicherstand_etage'..CFG.CHECKPOINT_START..'_fehlt',true
        elseif cp then
            ok,info=enter_checkpoint(ep,cp)
            if ok then on_foot=false;chain=1
            elseif CFG.CHECKPOINT_START then fatal=true
            else
                log('Episode '..ep..': Speicherstand Etage '..cp.floor..' nicht nutzbar ('..tostring(info)..'), normaler Einstieg.')
                ok,info,fatal,detail=enter_cave(ep,false)
                on_foot=false
            end
        else
            ok,info,fatal,detail=enter_cave(ep,on_foot)
        end
        if not ok and on_foot then
            log('Episode '..ep..': Einstieg zu Fuss fehlgeschlagen ('..tostring(info)..'), neu laden.')
            on_foot=false;chain=1
            ok,info,fatal,detail=enter_cave(ep,false)
        end
        on_foot=false
        if not ok then
            faults=faults+1
            log(string.format('Episode %d: Einstieg fehlgeschlagen (%s), Versuch %d/%d.',ep,tostring(info),faults,CFG.MAX_ENTRY_FAULTS))
            bridge.send({type='entry_fault',episode=ep,reason=info,info=detail})
            if fatal or faults>=CFG.MAX_ENTRY_FAULTS then
                log('Episodenbetrieb beendet: '..(CFG.CHECKPOINT_START and not CFG.START_SLOT and ('Speicherstand Etage '..CFG.CHECKPOINT_START) or ('Slot '..(CFG.START_SLOT or CFG.SLOT)))..' pruefen ('..tostring(info)..').')
                break
            end
            ep=ep-1
        else
            faults=0
            local sig=layout_signature()
            layouts[sig]=true
            local where=info.on_foot and ' (zu Fuss)' or info.source=='endlos'
                and (' (Endlos-Stand '..tostring(info.generation)..')')
                or tostring(info.source):match('^etage') and (' (Speicherstand '..info.source..')')
                or tostring(info.source):match('^slot') and (' (Schnellspeicher '..info.source..')')
                or (' (Slot '..CFG.SLOT..')')
            log(string.format('Episode %d: Etage 1 erreicht nach %d Schritten; Layout %s (%d verschiedene bisher); Serie Lauf %d/%s%s.',
                ep,info.steps,sig,count_true(layouts),chain,CFG.ENDLESS and 'endlos' or tostring(CFG.CHAIN_RUNS),where))
            local start=start_state()
            bridge.send({type='episode_start',episode=ep,layout=sig,entry=info,chain=chain,walk_back=last_walk,
                start_state=start,frame=emu.framecount(),obs=observe()})
            last_walk=nil
            local episode={id=ep,layout=sig,chain=chain,total=CFG.SERIES_TOTAL}   -- total: Serienlaenge fuer den Monitor
            local capsule_lines={}
            episode.on_event=function(kind,details,floor,frame)
                -- 28.11. letzte Kapselbilanz je id:Klasse fuer die Laufzeile merken.
                if kind=='capsule_stats' then
                    local key=tostring(details):match('(id=%d+;form=%d+)')
                    if key then capsule_lines[key]=(tostring(details):gsub('^reason=%w+;','')) end
                end
                if not bridge.active then return end
                bridge.send({type='event',episode=ep,kind=kind,details=details,floor=floor,frame=frame,
                    obs=CFG.EVENT_OBS and observe() or nil})
            end
            _G.LUFIA_EPISODE=episode
            local chunk,err=load_module(CFG.BOT_FILE)
            local run_ok,run_err
            if chunk then run_ok,run_err=pcall(chunk) else run_ok,run_err=false,err end
            _G.LUFIA_EPISODE=nil
            local final=episode.final or {}
            local reason=final.reason or tostring(run_err)
            local wiped=reason:find('Gruppe besiegt',1,true)~=nil
            log(string.format('Episode %d ENDE: Etage %s - %s',ep,tostring(final.floor or '?'),reason))
            local was_connected=bridge.active
            local reply=nil
            if was_connected then
                reply=bridge.request({type='episode_end',episode=ep,layout=sig,floor=final.floor,
                    observed=final.observed,reason=reason,wiped=wiped,success=final.success or false,
                    battles=final.battles,chests=final.chests,seconds=final.seconds,
                    frame=emu.framecount(),obs=observe()})
            end
            if reply and reply.cmd=='STOP' then log('Python: STOP.');break end
            if python and not bridge.active and CFG.STOP_IF_PYTHON_LOST then
                log('Verbindung zu Python verloren ('..tostring(bridge.reason)..'): Episodenbetrieb endet.')
                break
            end
            local caps={}
            for _,l in pairs(capsule_lines) do caps[#caps+1]=l end
            table.sort(caps)
            local row={sitzung=session,episode=ep,serie=chain,quelle=info.source,generation=info.generation,
                etage=final.floor,grund=reason,start_beutel=start.inventory,start_gruppe=start.party,
                start_kapsel=start.capsule,kapsel_bilanz=table.concat(caps,' | ')}
            -- 05.12. [Nutzer]: letzte Etage erreicht, Endkampf-Speicherstand liegt vor.
            -- 06.12. [Nutzer]: Serie laeuft danach weiter (Speicherstaende tragen Zeitstempel, nichts wird ueberschrieben).
            local endetage=reason:find('Endetage erreicht',1,true)~=nil
            if endetage then
                row.status='endetage';append_stats(row)
                log('Endetage erreicht: Speicherstand fuer den Endkampf angelegt, Serie laeuft weiter.')
            end
            -- 06.12. [Nutzer]: Endkampf-Uebung ab Etage 99 - eigenes Ergebnis, Serie laeuft (laedt den Stand neu).
            if not endetage and reason:find('Endkampf:',1,true)==1 then
                endetage=true
                row.status='endkampf';append_stats(row)
                log('Endkampf-Uebung beendet: '..reason)
            end
            if reason:find('Bosslogik fehlt noch',1,true) then
                row.status='abgebrochen';append_stats(row)
                log('Start auf Etage 99 ohne Bosslogik: Serie endet.')
                break
            end
            if reason=='Manuell gestoppt' then
                row.status='abgebrochen';append_stats(row)
                break
            end
            if not endetage then
            -- 26.11.: Serie fortsetzen, wenn die Gruppe besiegt wurde (nicht bei Bot-Fehlern).
            local more=CFG.EPISODES<=0 or ep<CFG.EPISODES
            -- 28.11.: Ohne Niederlage (Bot-Fehler) wird neu geladen -> Fortschritt des Laufs verworfen.
            row.status='verworfen'
            -- 05.12.: Start vom Speicherstand/Slot -> naechster Lauf laedt ihn ohnehin; kein Rueckweg (und kein
            -- Ueberschreiben des Endlos-Stands).
            local fixed_start=CFG.START_FILE or CFG.START_SLOT or CFG.CHECKPOINT_START
            if wiped and fixed_start then row.status='gezaehlt'
            elseif wiped and chain<chain_limit and more then
                local x0,y0,m0=r(0x06BA),r(0x06E2),word(0x05AC)
                local okw,why=walk_back()
                last_walk={ok=okw,reason=why,from=string.format('%04X:%d:%d',m0,x0,y0),
                    target=slot_point and string.format('%04X:%d:%d',slot_point.map,slot_point.x,slot_point.y) or nil}
                if okw then
                    on_foot=true
                    row.status='gezaehlt'
                    log('Rueckweg zum Eingang gelungen: naechster Lauf in Folge ('..(chain+1)..'/'..(CFG.ENDLESS and 'endlos' or CFG.CHAIN_RUNS)..').')
                    if CFG.ENDLESS then
                        local oks,gen=endless.save(slot_point,string.format('session=%s\nepisode=%d\n',session,ep))
                        last_walk.saved=oks and gen or nil
                        log(oks and ('Endlos-Stand gespeichert (Generation '..gen..').')
                            or ('Endlos-Stand NICHT gespeichert ('..tostring(gen)..').'))
                        bridge.send({type='endless_saved',episode=ep,ok=oks,generation=oks and gen or nil,reason=not oks and gen or nil})
                    end
                else
                    log('Rueckweg nicht bestaetigt ('..tostring(why)..'): naechster Lauf mit Slot '..CFG.SLOT..'.')
                end
                bridge.send({type='chain_return',episode=ep,ok=okw,reason=why})
            elseif wiped and not more then row.status='gezaehlt' end
            append_stats(row)
            end -- not endetage
        end
    end
    log(string.format('Episodenbetrieb Ende: %d Episode(n), %d verschiedene Etage-1-Layouts.',ep,count_true(layouts)))
end

if event and event.onexit then
    event.onexit(function()
        local e=rawget(_G,'LUFIA_EPISODE')
        if type(e)=='table' and e.cleanup then pcall(e.cleanup,'Lua gestoppt') end
    end,'Lufia Episodenbetrieb Abschluss')
end
local ok,err=xpcall(main,debug.traceback)
pcall(joypad.set,{},1)
if not ok then log(tostring(err));error(err) end
