-- LUFIA II (DE) - Rueckweg-Test (27.11.2026). Sonderskript, nur zum Zuschauen.
-- Laedt Slot 1 (Nutzer: Stand auf dem Ausgangsteleporter), geht den Rueckweg zum Slot-9-Punkt
-- und haelt dort an. Kein Bot, kein Python. Route wie RETURN_ROUTE in lufia_rl_episoden.lua.
local SLOT=1
-- 27.11. [DE-Test]: der 6. Unten-Druck bewegt nicht (Figur steht bei 3,12 vor der Person) -
-- 'face' = nur hinwenden, kurz druecken ohne Bewegungspruefung.
local ROUTE={{'Down',5},{'face','Down'},{'wait',30},{'A',1},{'wait',180},{'A',1},{'wait',120},{'A',1},
    {'Down',5},{'Right',10},{'Up',3},{'A',3},{'Up',4}}   -- 27.11. [DE-Test]: nach 2 A lief das Gespraech noch
local A_WAIT=90        -- Frames zwischen zwei A ohne eigene Pause
local STEP_HOLD=40     -- Frames Druck je Schritt, bis sich die Position aendert

local function r(a) return memory.read_u8(a,'WRAM') end
local function word(a) return r(a)+256*r(a+1) end
local function pos() return string.format('%04X:%d:%d',word(0x05AC),r(0x06BA),r(0x06E2)) end
local function log(s) console.log('[RUECKWEG-TEST] '..s) end
local function idle(n,label)
    for _=1,n do joypad.set({},1);if label then gui.text(4,10,label) end;emu.frameadvance() end
end
local function step(key,label)
    local x0,y0,m0=r(0x06BA),r(0x06E2),word(0x05AC)
    for try=1,2 do
        local held=0
        repeat joypad.set({[key]=true},1);gui.text(4,10,label);emu.frameadvance();held=held+1
        until held>=STEP_HOLD or r(0x06BA)~=x0 or r(0x06E2)~=y0 or word(0x05AC)~=m0
        idle(4)
        if r(0x06BA)~=x0 or r(0x06E2)~=y0 or word(0x05AC)~=m0 then return true end
        idle(60)
    end
    return false
end

if savestate.loadslot(SLOT)==false then log('Slot '..SLOT..' nicht ladbar.');return end
idle(2)
-- Warten, bis die Figur ruhig steht (120 Frames gleiche Position).
local stable,last=0,nil
while stable<120 do
    local now=pos();if now==last then stable=stable+1 else stable=0 end;last=now
    idle(1,'warten auf Stillstand')
end
log('Start bei '..pos())
local ok=true
for i,leg in ipairs(ROUTE) do
    local key,n=leg[1],leg[2]
    if key=='wait' then idle(n,'warten '..n..' Frames')
    elseif key=='face' then
        for _=1,8 do joypad.set({[n]=true},1);gui.text(4,10,'hinwenden '..n);emu.frameadvance() end
        idle(4)
    elseif key=='A' then
        for k=1,n do
            joypad.set({A=true},1);emu.frameadvance();emu.frameadvance();emu.frameadvance()
            if k<n then idle(A_WAIT,'A '..k..'/'..n) end
        end
        idle(A_WAIT,'A fertig')
    else
        for k=1,n do
            if not step(key,key..' '..k..'/'..n) then
                log(string.format('Abschnitt %d: %s %d/%d ohne Bewegung bei %s - Abbruch.',i,key,k,n,pos()))
                ok=false;break
            end
        end
    end
    if not ok then break end
    log(string.format('Abschnitt %d (%s %s) fertig, Position %s',i,key,tostring(n),pos()))
end
idle(30)
log((ok and 'Rueckweg zu Ende' or 'Rueckweg abgebrochen')..', Position '..pos()..
    ' (Slot-9-Punkt im Lauf 27.11. war 00F0:13:10).')
joypad.set({},1)
