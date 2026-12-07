-- LUFIA II (DE) - Spielaufnahme (06.12.2026) [Nutzer: "Spielstand laden, selbst spielen, Zornpunkte farmen und
-- Boss spielen - du siehst dir das danach an und guckst es ab"].
-- Drueckt NIE selbst Tasten und schreibt NIE in den Speicher. Nur lesen und protokollieren.
-- Start: Einstellungen.bat -> "Selbst spielen (Aufnahme)". Optional laedt das Skript zu Beginn den Start aus
-- LUFIA_AUFNAHME_START (Pfad zu einer .State-Datei oder F1..F9).
-- Ergebnis: Lufia_RAM_Lab\aufnahmen\spiel_<Zeit>.csv und spiel_<Zeit>_<Nr>_<Anlass>_WRAM.bin
-- Je Zeile: Bild;Ereignis;Tasten;Phase;Etage(RAM);x;y;Kampfmenue;Feldmenue;Gruppe;Gegner;Extra
--   Kampfmenue = Schritt 1BE8/Modus 24/Befehl 26/Seite 27/Cursor 12/Cursor 14/aktive Figur(id)/Zielmarken Gruppe|Gegner
--   Gruppe     = id:KP/max:MP/max:IP:Status je Figur (IP = 0..255, Status-Bit 4 = gefallen)
--   Gegner     = Platz:Art:Name:KP/max
-- RAM-Abzuege (128 KiB): Kampfbeginn/-ende, jedes A im Kampf, Beutel-/Ausruestungsaenderung, Etagenwechsel, Laden,
-- und Taste M auf der Tastatur (= Markierung "hier passiert etwas Wichtiges").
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
local function load_local(p)
    local f,err=loadfile(p)
    if not f and package.config:sub(1,1)=='\\' then f,err=loadfile(legacy_path(p)) end
    return assert(f,err)()
end
local core=load_local(SCRIPT_DIR..'lufia_monitor_core.lua')
local item_data=load_local(SCRIPT_DIR..'lufia_item_data.lua')

local function r(a) return memory.read_u8(a,'WRAM') end
local function word(a) return r(a)+256*r(a+1) end
local function battle() return r(0x0A13)==0xFF end

-- Deutsche Itemnamen nur zur Laufzeit lokal aus der ROM (nichts wird gespeichert ausser in der privaten Aufnahme).
local item_names={}
do
    local ok,names=pcall(item_data.parse_names,function(off) return memory.read_u8(off,'CARTROM') end)
    if ok and type(names)=='table' then item_names=names end
end
local function iname(id) return tostring(item_names[id] or ('#'..id)) end

local OUT_DIR=SCRIPT_DIR..'../Lufia_RAM_Lab/aufnahmen/'
pcall(os.execute,'mkdir "'..(OUT_DIR:gsub('/','\\'))..'" 2>nul')
pcall(os.execute,'mkdir "'..legacy_path(OUT_DIR:gsub('/','\\'))..'" 2>nul')
local stamp=os.date('%Y%m%d_%H%M%S')
local base=OUT_DIR..'spiel_'..stamp
local f=assert(open_file(base..'.csv','w'),'Aufnahmedatei nicht anlegbar: '..base..'.csv')
f:write('bild;ereignis;tasten;phase;etage;x;y;kampfmenue;feldmenue;gruppe;gegner;extra\n')

local NAMES={'Up','Down','Left','Right','A','B','X','Y','L','R','Start','Select'}
local function keys()
    local ok,j=pcall(joypad.get,1)
    if not ok or type(j)~='table' then return '' end
    local out={}
    for _,n in ipairs(NAMES) do if j[n] or j['P1 '..n] then out[#out+1]=n end end
    return table.concat(out,'+')
end
local function keyboard_m()
    local ok,k=pcall(input.get)
    return ok and type(k)=='table' and (k.M or k.m) and true or false
end

local function member_id(ptr)
    if ptr<0x0BAD then return -1 end
    local d=ptr-0x0BAD
    return d%0xBE==0 and d//0xBE or -1
end
local function battle_menu()
    local pm,em={},{}
    for _,a in ipairs({0x1BB3,0x1BB7,0x1BBB,0x1BBF}) do pm[#pm+1]=string.format('%02X',r(a)) end
    for _,a in ipairs({0x1BCB,0x1BCF,0x1BD3,0x1BD7,0x1BDB,0x1BDF}) do em[#em+1]=string.format('%02X',r(a)) end
    local ptr=word(0xD5)
    return string.format('%d/%02X/%d/%02X/%d/%d/%d/%s|%s',r(0x1BE8),r(0x24),r(0x26),r(0x27),r(0x12),r(0x14),
        member_id(ptr),table.concat(pm,''),table.concat(em,''))
end
local function field_menu(o)
    return string.format('%s/%s/%s/%s/%s/%s/%s',tostring(o.menu_cursor),tostring(o.menu_index),tostring(o.menu_marked),
        tostring(o.menu_record),tostring(o.menu_mode),tostring(o.menu_target_column),tostring(o.menu_target_row))
end
local function party(o)
    local t={}
    for _,c in ipairs(o.party or {}) do
        t[#t+1]=string.format('%d:%d/%d:%d/%d:%d:%02X',c.id,c.hp,c.max_hp,c.mp,c.max_mp,c.ptr and r(c.ptr+0xBC) or -1,c.status)
    end
    return table.concat(t,' ')
end
local function enemies(o)
    local t={}
    for _,e in ipairs(o.enemies or {}) do
        t[#t+1]=string.format('%d:%d:%s:%d/%d',e.slot,e.species_id or -1,
            tostring(e.name_valid and e.name or e.name_raw or '?'):gsub('[;|]',','),e.hp or 0,e.max_hp or 0)
    end
    return table.concat(t,' ')
end
local function inventory(o)
    local t={}
    for id,q in pairs(o.inventory or {}) do t[id]=q end
    return t
end
local function equipment(o)
    local t={}
    for _,c in ipairs(o.party or {}) do
        local e={}
        for _,it in ipairs(c.equipment or {}) do e[#e+1]=tostring(it.id or 0) end
        t[c.id]=table.concat(e,'/')
    end
    return t
end

local last_keys,last_o='',nil
local snaps,MAX_SNAPS=0,600
local function row(ev,o,extra)
    o=o or last_o
    if not o then return end
    f:write(table.concat({emu.framecount(),ev,last_keys,o.phase or '',o.floor_raw or '',o.x or '',o.y or '',
        battle() and battle_menu() or '',field_menu(o),party(o),enemies(o),((tostring(extra or '')):gsub('[\r\n;]',','))},';')..'\n')
end
local function snapshot(tag,o)
    if snaps>=MAX_SNAPS then return end
    snaps=snaps+1
    local path=string.format('%s_%04d_%s_WRAM.bin',base,snaps,tag)
    local out=open_file(path,'wb')
    if not out then return end
    for off=0,0x1FFFF,512 do
        local b={};for i=0,511 do b[#b+1]=string.char(r(off+i)) end
        out:write(table.concat(b))
    end
    out:close()
    row('ram_abzug',o,'nr='..snaps..';anlass='..tag)
end

-- Start laden (optional)
local start=os.getenv and os.getenv('LUFIA_AUFNAHME_START') or nil
if start and start~='' then
    local slot=start:match('^F(%d)$')
    local ok=slot and pcall(savestate.loadslot,tonumber(slot)) or (not slot and pcall(savestate.load,start))
    console.log('[AUFNAHME] Start '..(ok and 'geladen: ' or 'NICHT geladen: ')..start)
end
console.log('[AUFNAHME] Laeuft: '..base..'.csv')
console.log('[AUFNAHME] Einfach spielen. Taste M (Tastatur) = Markierung + RAM-Abzug. Zum Beenden Skript stoppen.')
if event and event.onexit then
    event.onexit(function() pcall(function() row('ende');f:flush();f:close() end) end)
end

local in_battle=false
local last_frame=nil
local last_inv,last_eq,last_floor,last_ip,last_ehp=nil,nil,nil,nil,nil
local m_down,a_down=false,false
local stats={battles=0,marks=0}
local tick=0
while true do
    local fr=emu.framecount()
    local o=nil
    local k=keys()
    local loaded=last_frame and (fr<last_frame or fr>last_frame+5)
    last_frame=fr
    tick=tick+1
    if k~=last_keys or loaded or tick%4==0 or not last_o then
        local ok,res=pcall(core.decode,r)
        if ok and res then o=res;last_o=res end
    end
    o=o or last_o
    if o then
        if loaded then row('geladen',o);snapshot('geladen',o);last_inv,last_eq=nil,nil;in_battle=battle() end
        if k~=last_keys then last_keys=k;row('tasten',o) end
        local b=battle()
        if b and not in_battle then
            in_battle=true
            local opening=r(0x11E7)
            for _=1,240 do
                opening=r(0x11E7)
                if opening>=1 and opening<=3 then break end
                emu.frameadvance()
            end
            stats.battles=stats.battles+1
            local ok,res=pcall(core.decode,r); if ok and res then o=res;last_o=res end
            row('kampf_beginn',o,string.format('kontakt=%02X;eroeffnung=%d',r(0x1F8A1),opening))
            snapshot('kampf_beginn',o)
        elseif not b and in_battle then
            in_battle=false;row('kampf_ende',o);snapshot('kampf_ende',o)
        end
        -- A im Kampf: Menuewahl festhalten (Flanke)
        local a=('+'..k..'+'):find('+A+',1,true)~=nil
        if b and a and not a_down then snapshot('kampf_A',o) end
        a_down=a
        -- Beutel / Ausruestung / IP / Etage
        local inv=inventory(o)
        if o.party_valid and last_inv then
            local diff={}
            for id,q in pairs(inv) do if (last_inv[id] or 0)~=q then diff[#diff+1]=string.format('%s %d>%d',iname(id),last_inv[id] or 0,q) end end
            for id,q in pairs(last_inv) do if inv[id]==nil then diff[#diff+1]=string.format('%s %d>0',iname(id),q) end end
            if #diff>0 then row('beutel',o,table.concat(diff,', '));snapshot('beutel',o) end
        end
        if o.party_valid then last_inv=inv end
        local eq=equipment(o)
        if o.party_valid and last_eq then
            local diff={}
            for id,e in pairs(eq) do if last_eq[id]~=e then diff[#diff+1]=string.format('id%d %s>%s',id,tostring(last_eq[id]),e) end end
            if #diff>0 then row('ausruestung',o,table.concat(diff,', '));snapshot('ausruestung',o) end
        end
        if o.party_valid then last_eq=eq end
        local ip={}
        for _,c in ipairs(o.party or {}) do if c.ptr then ip[#ip+1]=c.id..':'..r(c.ptr+0xBC) end end
        local ips=table.concat(ip,' ')
        if last_ip and ips~=last_ip then row('zornpunkte',o,ips) end
        last_ip=ips
        -- 06.12.: Gegner-KP-Aenderung im Kampf = Schaden je Aktion (Bosskampf: 9980 KP, 3 Runden)
        if b then
            local hp={}
            for _,e in ipairs(o.enemies or {}) do hp[#hp+1]=e.slot..':'..(e.hp or 0) end
            local hs=table.concat(hp,' ')
            if last_ehp and hs~=last_ehp and hs~='' then row('gegner_kp',o,last_ehp..' > '..hs) end
            last_ehp=hs
        else last_ehp=nil end
        if last_floor and o.floor_raw~=last_floor then row('etage',o,last_floor..'>'..tostring(o.floor_raw));snapshot('etage',o) end
        last_floor=o.floor_raw
        local m=keyboard_m()
        if m and not m_down then stats.marks=stats.marks+1;row('markierung',o,'nr='..stats.marks);snapshot('markierung',o) end
        m_down=m
    end
    if gui and gui.text then
        pcall(gui.text,4,4,string.format('AUFNAHME  Kaempfe %d  Markierungen %d  RAM-Abzuege %d/%d  (M = markieren)',
            stats.battles,stats.marks,snaps,MAX_SNAPS))
    end
    if tick%60==0 then f:flush() end
    emu.frameadvance()
end
