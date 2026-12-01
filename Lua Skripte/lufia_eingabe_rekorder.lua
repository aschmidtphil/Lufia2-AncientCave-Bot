-- LUFIA II (DE) - Eingabe-Rekorder (29.11.2026) [Nutzerwunsch: "aufnehmen, was ich druecke und was passiert"].
-- Gibt NIE selbst Tasten ein. Nur lesen und protokollieren. Start: Eingaben_aufnehmen.bat
-- Je Zeile: Bild, Ereignis, gedrueckte Tasten, Maxim (x,y,Blick), Feldgegner in Reichweite 8
-- (Platz:dx,dy,Blick,Muster,Groesse) und bei Kampfbeginn Kontaktklasse 7F:F8A1 + Eroeffnung 7E:11E7.
-- Ereignisse: tasten (Aenderung), schritt/drehung (Maxim), gegner (ein Gegner zog/drehte sich),
-- geladen (Speicherstand geladen), kampf (Kampfbeginn), kampf_ende.
-- Blick: 0 unten, 2 links, 4 oben, 6 rechts. Eroeffnung: 1 Erstschlag, 2 Ueberraschung, 3 normal.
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
local function r(a) return memory.read_u8(a,'WRAM') end
local function battle() return r(0x0A13)==0xFF end
local OUT_DIR=SCRIPT_DIR..'../Lufia_RAM_Lab/aufnahmen/'
pcall(os.execute,'mkdir "'..(OUT_DIR:gsub('/','\\'))..'" 2>nul')
pcall(os.execute,'mkdir "'..legacy_path(OUT_DIR:gsub('/','\\'))..'" 2>nul')
local stamp=os.date('%Y%m%d_%H%M%S')
local path=OUT_DIR..'eingaben_'..stamp..'.csv'
local f=assert(open_file(path,'w'),'Aufnahmedatei nicht anlegbar: '..path)
f:write('bild;ereignis;tasten;x;y;blick;gegner;extra\n')

local NAMES={'Up','Down','Left','Right','A','B','X','Y','L','R','Start','Select'}
local function keys()
    local ok,j=pcall(joypad.get,1)
    if not ok or type(j)~='table' then return '' end
    local out={}
    for _,n in ipairs(NAMES) do
        if j[n] or j['P1 '..n] then out[#out+1]=n end
    end
    return table.concat(out,'+')
end
local function enemies(px,py)
    local parts={}
    for i=8,39 do
        if r(0x0622+i)==0 then
            local dx,dy=r(0x06BA+i)-px,r(0x06E2+i)-py
            if math.abs(dx)+math.abs(dy)<=8 then
                parts[#parts+1]=string.format('%d:%d,%d,%d,%02X,%02X',i,dx,dy,r(0x0692+i),r(0x070A+i),r(0x1E216+i))
            end
        end
    end
    return table.concat(parts,'|')
end
local function enemy_sig()
    local t={}
    for i=8,39 do
        if r(0x0622+i)==0 then t[#t+1]=r(0x06BA+i)..','..r(0x06E2+i)..','..r(0x0692+i) end
    end
    return table.concat(t,'|')
end

local last_keys,last_x,last_y,last_f,last_sig,last_frame='',nil,nil,nil,nil,nil
local in_battle=false
local stats={battles=0,first=0,normal=0,surprise=0}
local function row(ev,extra)
    local px,py=r(0x06BA),r(0x06E2)
    f:write(table.concat({emu.framecount(),ev,last_keys,px,py,r(0x0692),enemies(px,py),extra or ''},';')..'\n')
end
console.log('[REKORDER] Aufnahme laeuft: '..path)
console.log('[REKORDER] Speicherstand laden und spielen. Zum Beenden das Skript stoppen.')
if event and event.onexit then event.onexit(function() pcall(function() f:flush();f:close() end) end) end

while true do
    local fr=emu.framecount()
    if last_frame and (fr<last_frame or fr>last_frame+5) then
        row('geladen');last_sig=nil;last_x=nil;in_battle=battle()
    end
    last_frame=fr
    local k=keys()
    if k~=last_keys then last_keys=k;row('tasten') end
    local b=battle()
    if b and not in_battle then
        in_battle=true
        local opening=r(0x11E7)
        local contact=r(0x1F8A1)
        for _=1,240 do
            opening=r(0x11E7)
            if opening>=1 and opening<=3 then break end
            emu.frameadvance()
        end
        stats.battles=stats.battles+1
        if opening==1 then stats.first=stats.first+1 elseif opening==2 then stats.surprise=stats.surprise+1
        elseif opening==3 then stats.normal=stats.normal+1 end
        row('kampf',string.format('kontakt=%02X;eroeffnung=%d;quelle=%d',contact,opening,r(0x1F8A3)))
        console.log(string.format('[REKORDER] Kampf %d: %s (Kontakt %02X)',stats.battles,
            opening==1 and 'ERSTSCHLAG' or opening==2 and 'Ueberraschung' or 'normal',contact))
        f:flush()
    elseif not b and in_battle then
        in_battle=false;row('kampf_ende');last_sig=nil;last_x=nil
    end
    if not b then
        local x,y,fa=r(0x06BA),r(0x06E2),r(0x0692)
        if last_x and (x~=last_x or y~=last_y) then row('schritt')
        elseif last_f and fa~=last_f then row('drehung') end
        last_x,last_y,last_f=x,y,fa
        local sig=enemy_sig()
        if last_sig and sig~=last_sig then row('gegner') end
        last_sig=sig
    end
    if gui and gui.text then
        pcall(gui.text,4,4,string.format('AUFNAHME  Kaempfe %d  Erstschlag %d  normal %d  Ueberraschung %d',
            stats.battles,stats.first,stats.normal,stats.surprise))
    end
    emu.frameadvance()
end
