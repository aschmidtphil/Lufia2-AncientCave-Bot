-- LUFIA II (DE) - Erstschlag-Testraum (29.11.2026) [Nutzerwunsch].
-- STARTDATEI NUR FUER DEN TESTRAUM (Erstschlag_Testraum_starten.bat). Nie zusammen mit dem Bot oder
-- dem Episodenbetrieb starten.
--
-- Ablauf je Versuch:
--   1. Kopie eines Etagen-Speicherstands laden (Etage 60 zuerst, dann 50, 40 - Kopien in
--      Lufia_RAM_Lab/testraum/states, damit der Episodenbetrieb die Vorlagen nicht ueberschreibt).
--   2. Zufallspause und 0-4 Schlaege auf der Stelle (B, Gegner ziehen) -> andere Gegnerstellungen.
--   3. Der Bot (unveraendert, mit LUFIA_TESTRAUM) jagt den naechsten Gegner mit der gewaehlten Strategie.
--   4. Bei Kampfbeginn: Eroeffnung 7E:11E7 (1 Erstschlag, 2 Ueberraschung, 3 normal) und Kontaktklasse
--      7F:F8A1 [US-Decomp, DE-Tabellen bytegleich] protokollieren, Punkte vergeben, neu laden.
-- Punkte [Nutzer]: Erstschlag +5, normal -1, Ueberraschung -10; dazu -0,05 je Jagdschritt.
-- Strategiewahl: UCB1 ueber die mittleren Punkte (erst jede Strategie einmal, dann lernend).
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
local function load_module(name)
    local f,err=loadfile(SCRIPT_DIR..name)
    if not f and package.config:sub(1,1)=='\\' then f,err=loadfile(legacy_path(SCRIPT_DIR..name)) end
    return f,err
end

local HOME=(os and os.getenv and os.getenv('USERPROFILE')) or '.'
local STATE_DIR=HOME..'\\Desktop\\BizHawk\\SNES\\State\\'
local CFG={
    BOT_FILE='lufia_ahnenhoehlen_bot_v1_7_9.lua',
    -- Vorlagen (vom Episodenbetrieb gespeichert); beim Start kopiert.
    STATES={{name='etage60',file=STATE_DIR..'Lufia (Germany).Etage60.State'},
            {name='etage50',file=STATE_DIR..'Lufia (Germany).Etage50.State'},
            {name='etage40',file=STATE_DIR..'Lufia (Germany).Etage40.State'}},
    TRIALS_PER_STATE=(os and os.getenv and tonumber(os.getenv('LUFIA_TESTRAUM_VERSUCHE') or '')) or 120,
    STRATEGIES={'direkt','hinten','schlagen','hinten_schlagen'},
    SCORE={[1]=5,[3]=-1,[2]=-10},
    STEP_COST=0.05,
    PRE_SWINGS={0,4},
    PRE_PAUSE={20,80},
    UCB_C=4.0,
    IDLE_LIMIT=25,           -- so viele Leerschlaege ohne erreichbaren Gegner, dann neu laden
    MAX_BOT_RESTARTS=30,
    OUT_DIR=SCRIPT_DIR..'../Lufia_RAM_Lab/testraum/',
}

local function r(a) return memory.read_u8(a,'WRAM') end
local function battle() return r(0x0A13)==0xFF end
local function log(s)
    local line='[TESTRAUM] '..s
    if console and console.log then console.log(line) else print(line) end
end
local function idle(n)
    for _=1,n do joypad.set({},1);emu.frameadvance() end
end
local function hold(b,n)
    for _=1,n do joypad.set(b,1);emu.frameadvance() end
end

pcall(function() math.randomseed(os.time()+math.floor((os.clock() or 0)*1000)) end)
local stamp=os.date('%Y%m%d_%H%M%S')
pcall(os.execute,'mkdir "'..legacy_path((CFG.OUT_DIR..'states'):gsub('/','\\'))..'" 2>nul')
pcall(os.execute,'mkdir "'..(CFG.OUT_DIR..'states'):gsub('/','\\')..'" 2>nul')

-- Vorlagen kopieren (binaer). Fehlende Vorlagen werden uebersprungen.
local states={}
for _,s in ipairs(CFG.STATES) do
    local src=open_file(s.file,'rb')
    if src then
        local data=src:read('*a');src:close()
        local dst_path=CFG.OUT_DIR..'states/'..s.name..'.State'
        local dst=open_file(dst_path,'wb')
        if dst and data and #data>0 then
            dst:write(data);dst:close()
            states[#states+1]={name=s.name,file=dst_path}
            log('Vorlage kopiert: '..s.name..' ('..#data..' Bytes)')
        end
    else log('Vorlage fehlt: '..s.file) end
end
assert(#states>0,'Keine Speicherstand-Vorlage gefunden.')

local csv_path=CFG.OUT_DIR..'testraum_'..stamp..'.csv'
local summary_path=CFG.OUT_DIR..'testraum_'..stamp..'_bilanz.txt'
local csv=assert(open_file(csv_path,'w'))
csv:write('zeit;versuch;stand;strategie;wie;eroeffnung;punkte;kontakt;quelle;slot;muster;arten;gegner_blick;richtung;hinten;schritte;drehen;vorlauf_schlaege;vorher\n')
csv:flush()

local T={
    total=CFG.TRIALS_PER_STATE*#states,
    trial=0,
    state_index=1,
    pre_swings=0,
    stats={},        -- [strategie] = {n=,sum=,first=,normal=,surprise=}
    by_pattern={},   -- [muster..'|'..strategie] = gleiche Felder
    by_contact={},   -- [kontakt..'>'..eroeffnung] = Anzahl (Abgleich mit der Decomp-Tabelle)
    events={turn=0,turn_ok=0,miss=0,no_target=0},
    done=false,
}

local function bucket(tab,key)
    local b=tab[key]
    if not b then b={n=0,sum=0,first=0,normal=0,surprise=0,other=0};tab[key]=b end
    return b
end
local function add(b,opening,score)
    b.n=b.n+1;b.sum=b.sum+score
    if opening==1 then b.first=b.first+1 elseif opening==2 then b.surprise=b.surprise+1
    elseif opening==3 then b.normal=b.normal+1 else b.other=b.other+1 end
end

local function choose_strategy()
    local total=0
    for _,s in ipairs(CFG.STRATEGIES) do
        local b=T.stats[s]
        if not b or b.n==0 then return s end
        total=total+b.n
    end
    local best,best_v
    for _,s in ipairs(CFG.STRATEGIES) do
        local b=T.stats[s]
        local v=b.sum/b.n+CFG.UCB_C*math.sqrt(2*math.log(total)/b.n)
        if not best_v or v>best_v then best,best_v=s,v end
    end
    return best
end

local function write_summary()
    local f=open_file(summary_path,'w')
    if not f then return end
    local function line(name,b)
        f:write(string.format('%-28s n=%4d  Erstschlag=%3d (%3.0f%%)  normal=%3d  Ueberraschung=%3d  sonst=%d  Punkte/Versuch=%6.2f\n',
            name,b.n,b.first,b.n>0 and 100*b.first/b.n or 0,b.normal,b.surprise,b.other,b.n>0 and b.sum/b.n or 0))
    end
    f:write('Erstschlag-Testraum '..stamp..'  Versuche '..T.trial..'/'..T.total..'\n\nJe Strategie:\n')
    for _,s in ipairs(CFG.STRATEGIES) do if T.stats[s] then line(s,T.stats[s]) end end
    f:write('\nJe Bewegungsmuster (7E:070A) und Strategie:\n')
    local keys={};for k in pairs(T.by_pattern) do keys[#keys+1]=k end;table.sort(keys)
    for _,k in ipairs(keys) do line(k,T.by_pattern[k]) end
    f:write('\nKontaktklasse 7F:F8A1 > Eroeffnung 7E:11E7 (Decomp: 7F->1, 3F->1/3, BF->2/3, 80->2, sonst 3):\n')
    keys={};for k in pairs(T.by_contact) do keys[#keys+1]=k end;table.sort(keys)
    for _,k in ipairs(keys) do f:write(string.format('  %s  %d\n',k,T.by_contact[k])) end
    f:write(string.format('\nDrehen mit R: %d Versuche, %d ohne Schritt richtig gedreht. Schlag verfehlt: %d. Kein Ziel: %d.\n',
        T.events.turn,T.events.turn_ok,T.events.miss,T.events.no_target))
    f:close()
end

local TESTRAUM={strategy=CFG.STRATEGIES[1],idle_limit=CFG.IDLE_LIMIT}
local function current_state() return states[T.state_index] end

-- Stand laden, Zufallspause, 0-4 Schlaege auf der Stelle (nur ohne Gegner direkt daneben).
function TESTRAUM.reload(why)
    -- Fuenfmal in Folge kein erreichbarer Gegner: dieser Stand taugt nicht, naechsten nehmen.
    if why=='kein_ziel' then
        T.no_target_streak=(T.no_target_streak or 0)+1
        if T.no_target_streak>=5 then
            T.no_target_streak=0
            log('Stand '..current_state().name..': kein erreichbarer Gegner, naechster Stand.')
            T.total=T.total-(CFG.TRIALS_PER_STATE-(T.state_trials or 0))
            T.state_index=T.state_index+1;T.state_trials=0
            if T.state_index>#states or T.trial>=T.total then T.done=true;error('TESTRAUM_ENDE') end
        end
    elseif why=='kontakt' then T.no_target_streak=0 end
    for _=1,20 do
        local s=current_state()
        local ok=pcall(savestate.load,s.file)
        if not ok then error('Speicherstand nicht ladbar: '..s.file) end
        idle(math.random(CFG.PRE_PAUSE[1],CFG.PRE_PAUSE[2]))
        T.pre_swings=0
        local n=math.random(CFG.PRE_SWINGS[1],CFG.PRE_SWINGS[2])
        local px,py=r(0x06BA),r(0x06E2)
        for _=1,n do
            local adj=false
            for i=8,39 do
                if r(0x0622+i)==0 and math.abs(r(0x06BA+i)-px)+math.abs(r(0x06E2+i)-py)<=1 then adj=true end
            end
            if adj or battle() then break end
            hold({B=true},3);idle(14)
            T.pre_swings=T.pre_swings+1
        end
        idle(4)
        if not battle() then return end
        -- Gegner lief schon im Vorlauf in uns hinein: nur zaehlen, neu laden.
        log('Kampf im Vorlauf; neu laden.')
        for _=1,240 do if r(0x11E7)>=1 and r(0x11E7)<=3 then break end;idle(1) end
        T.by_contact[string.format('%02X>%d (vorlauf)',r(0x1F8A1),r(0x11E7))]=(T.by_contact[string.format('%02X>%d (vorlauf)',r(0x1F8A1),r(0x11E7))] or 0)+1
    end
    error('Speicherstand startet immer im Kampf.')
end

function TESTRAUM.contact(info)
    T.trial=T.trial+1
    local base=CFG.SCORE[info.opening] or 0
    local score=base-CFG.STEP_COST*(tonumber(info.steps) or 0)
    local st=TESTRAUM.strategy
    add(bucket(T.stats,st),info.opening,score)
    add(bucket(T.by_pattern,string.format('%02X',tonumber(info.pattern) or 255)..'|'..st),info.opening,score)
    local ck=string.format('%02X>%d',info.contact or 255,info.opening or -1)
    T.by_contact[ck]=(T.by_contact[ck] or 0)+1
    if info.turn then
        T.events.turn=T.events.turn+1
        local a,b,m=tostring(info.turn):match('^(%d+)>(%d+);moved=(%d)')
        if b and m=='0' and a~=b then T.events.turn_ok=T.events.turn_ok+1 end
    end
    local function c(v) return (tostring(v==nil and '' or v):gsub(';',',')) end
    csv:write(table.concat({os.date('%H:%M:%S'),T.trial,current_state().name,st,c(info.how),info.opening,
        string.format('%.2f',score),string.format('%02X',info.contact or 255),info.source,c(info.slot),
        info.pattern and string.format('%02X',info.pattern) or '',c(info.ids),c(info.enemy_facing),c(info.dir),
        c(info.behind),c(info.steps),c(info.turn),T.pre_swings,c(info.pre)},';')..'\n')
    csv:flush()
    log(string.format('Versuch %d/%d [%s] %s/%s: Eroeffnung %d (%s), Kontakt %02X, %.2f Punkte',T.trial,T.total,
        current_state().name,st,tostring(info.how),info.opening,
        info.opening==1 and 'ERSTSCHLAG' or info.opening==2 and 'Ueberraschung' or info.opening==3 and 'normal' or '?',
        info.contact or 255,score))
    write_summary()
    T.state_trials=(T.state_trials or 0)+1
    if T.state_trials>=CFG.TRIALS_PER_STATE then T.state_trials=0;T.state_index=T.state_index+1 end
    if T.trial>=T.total or T.state_index>#states then T.done=true;error('TESTRAUM_ENDE') end
    TESTRAUM.strategy=choose_strategy()
    TESTRAUM.reload('kontakt')
end

local episode={id=0,on_event=function(kind,details)
    if kind=='testraum_miss' then T.events.miss=T.events.miss+1
    elseif kind=='testraum_no_target' then T.events.no_target=T.events.no_target+1 end
end}

log(string.format('Start: %d Versuche (%d je Stand, %d Stand/Staende), Strategien %s. Ausgabe %s',
    T.total,CFG.TRIALS_PER_STATE,#states,table.concat(CFG.STRATEGIES,','),csv_path))
TESTRAUM.reload('start')
local restarts=0
while not T.done and restarts<=CFG.MAX_BOT_RESTARTS do
    _G.LUFIA_TESTRAUM=TESTRAUM
    _G.LUFIA_EPISODE=episode
    local chunk,err=load_module(CFG.BOT_FILE)
    local ok,run_err
    if chunk then ok,run_err=pcall(chunk) else ok,run_err=false,err end
    _G.LUFIA_TESTRAUM=nil;_G.LUFIA_EPISODE=nil
    if T.done then break end
    restarts=restarts+1
    log('Bot beendet ('..tostring(episode.final and episode.final.reason or run_err)..'); Neustart '..restarts..'/'..CFG.MAX_BOT_RESTARTS)
    TESTRAUM.reload('neustart')
end
write_summary()
csv:close()
log('ENDE: '..T.trial..' Versuche. Bilanz: '..summary_path)
while true do
    if gui and gui.text then pcall(gui.text,10,40,'Testraum fertig: '..T.trial..' Versuche') end
    emu.frameadvance()
end
