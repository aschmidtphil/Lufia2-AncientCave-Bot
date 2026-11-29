-- LUFIA II (DE) - RL-Bruecke (18.11.2026): Lua -> Python ueber BizHawks comm.socketServer*.
-- [quellengestuetzt, BizHawk 2.11.1 SocketServer.cs/CommLuaLibrary.cs] EmuHawk verbindet sich
-- schon beim PROGRAMMSTART als TCP-Client zu --socket_ip/--socket_port; Nachrichten haben die
-- Form "<Bytelaenge> <Text>". Python muss daher VOR EmuHawk lauschen. socketServerSetPort
-- verbindet erneut (z. B. wenn Python neu gestartet wurde).
-- Diese Bruecke beobachtet und protokolliert nur; der Bot entscheidet weiter selbst.
-- Faellt die Verbindung aus, wird nur die Bruecke abgeschaltet (kein Botstopp).
local M={PROTOCOL=1}

local function escape(s)
    s=tostring(s)
    -- Nur ASCII ausgeben: Bytes >127 (z. B. ROM-Namen) als \u00XX (Latin-1-Lesart). Damit
    -- stimmen Lua-Bytelaenge, .NET-UTF-8-Laenge und Python-Dekodierung immer ueberein.
    return (s:gsub('[%c"\\\128-\255]',function(c)
        if c=='"' then return '\\"' elseif c=='\\' then return '\\\\'
        elseif c=='\n' then return '\\n' elseif c=='\r' then return '\\r' elseif c=='\t' then return '\\t' end
        return string.format('\\u%04x',c:byte())
    end))
end

local function is_array(t)
    local n=0
    for k in pairs(t) do
        if type(k)~='number' or k<1 or k%1~=0 then return false end
        n=n+1
    end
    for i=1,n do if t[i]==nil then return false end end
    return true,n
end

function M.encode(v,depth)
    depth=depth or 0
    if depth>12 then error('RL-Bruecke: zu tief verschachtelt') end
    local t=type(v)
    if v==nil then return 'null'
    elseif t=='boolean' then return v and 'true' or 'false'
    elseif t=='number' then
        if v~=v or v==math.huge or v==-math.huge then return 'null' end
        if math.type and math.type(v)=='integer' or v%1==0 and math.abs(v)<2^53 then
            return string.format('%d',v)
        end
        return string.format('%.6g',v)
    elseif t=='string' then return '"'..escape(v)..'"'
    elseif t=='table' then
        local arr,n=is_array(v)
        local parts={}
        if arr and n>0 then
            for i=1,n do parts[i]=M.encode(v[i],depth+1) end
            return '['..table.concat(parts,',')..']'
        end
        local keys={}
        for k in pairs(v) do keys[#keys+1]=tostring(k) end
        if #keys==0 then return '{}' end
        table.sort(keys)
        for _,k in ipairs(keys) do
            local val=v[k]; if val==nil then val=v[tonumber(k)] end
            parts[#parts+1]='"'..escape(k)..'":'..M.encode(val,depth+1)
        end
        return '{'..table.concat(parts,',')..'}'
    end
    return '"'..escape(tostring(v))..'"'
end

-- Antworten von Python: "BEFEHL schluessel=wert schluessel=wert" (bewusst ohne JSON-Parser).
function M.parse_reply(s)
    if type(s)~='string' or s=='' then return nil end
    local cmd=s:match('^%s*(%u[%u_]*)')
    if not cmd then return nil end
    local args={}
    for k,v in s:gmatch('([%w_]+)=([^%s]+)') do args[k]=tonumber(v) or v end
    return {cmd=cmd,args=args}
end

-- Kompakte Beobachtung aus lufia_monitor_core.decode (nur gelesene WRAM-Werte).
function M.observe(o)
    if type(o)~='table' then return nil end
    local party={}
    for _,c in ipairs(o.party or {}) do
        party[#party+1]={id=c.id,hp=c.hp,max_hp=c.max_hp,mp=c.mp,max_mp=c.max_mp,
            level=c.level,status=c.status,valid=c.valid and true or false}
    end
    local closed,blue_closed=0,0
    for _,c in ipairs(o.chests or {}) do
        if not c.open then
            closed=closed+1
            if c.blue then blue_closed=blue_closed+1 end
        end
    end
    return {x=o.x,y=o.y,stairs={o.sx,o.sy},battle=o.battle and true or false,
        floor_raw=o.floor_raw,party_valid=o.party_valid and true or false,party=party,
        chests_valid=o.chests_valid and true or false,chest_count=o.chest_count,
        chests_closed=closed,blue_closed=blue_closed,
        enemy_present=o.enemy_present,enemy_alive=o.enemy_alive}
end

-- cfg.comm: BizHawks comm-Tabelle (in Tests ein Ersatz); cfg.log(text)
function M.new(cfg)
    cfg=cfg or {}
    local comm=cfg.comm
    local b={active=false,reason='not_started',seq=0,sent=0,failed=0}
    local function log(s) if cfg.log then pcall(cfg.log,'RL-Bruecke: '..s) end end
    function b.disable(reason)
        if b.active then log('abgeschaltet ('..tostring(reason)..')') end
        b.active=false;b.reason=reason
    end
    local function raw_send(text)
        local ok,n=pcall(comm.socketServerSend,text)
        return ok and type(n)=='number' and n>0
    end
    function b.send(msg)
        if not b.active then return false end
        b.seq=b.seq+1
        msg.v=M.PROTOCOL;msg.seq=b.seq
        local ok,text=pcall(M.encode,msg)
        if not ok then log('Kodierfehler: '..tostring(text));return false end
        if raw_send(text) then b.sent=b.sent+1;return true end
        b.failed=b.failed+1
        b.disable('send_failed')
        return false
    end
    -- Senden und auf genau eine Antwort warten (nur an Episodengrenzen, nie pro Frame).
    function b.request(msg)
        if not b.send(msg) then return nil,b.reason end
        local ok,reply=pcall(comm.socketServerResponse)
        local parsed=ok and M.parse_reply(reply)
        if not parsed then
            b.disable(ok and 'no_reply' or 'receive_error')
            return nil,b.reason
        end
        return parsed
    end
    function b.connect(hello)
        -- Nur Vorhandensein pruefen: NLua/lupa liefern Funktionen teils als userdata.
        if type(comm)~='table' or comm.socketServerSend==nil or comm.socketServerResponse==nil then
            b.reason='no_comm_api';log('BizHawk-comm-API fehlt');return false
        end
        if comm.socketServerSetTimeout then pcall(comm.socketServerSetTimeout,cfg.timeout_ms or 5000) end
        local info=comm.socketServerGetInfo and select(2,pcall(comm.socketServerGetInfo)) or ''
        if cfg.reconnect and comm.socketServerSetPort and comm.socketServerGetPort then
            -- Setter loest in BizHawk Connect() aus; Fehler (Python nicht da) abfangen.
            local okp,port=pcall(comm.socketServerGetPort)
            if okp and port then pcall(comm.socketServerSetPort,port) end
        end
        b.active=true;b.reason='connecting'
        local reply,why=b.request(hello or {type='hello'})
        if not reply or reply.cmd~='OK' then
            b.active=false;b.reason=reply and ('rejected_'..reply.cmd) or why
            log('keine Verbindung zu Python ('..tostring(b.reason)..'; '..tostring(info)..'). '
                ..'EmuHawk mit --socket_ip=127.0.0.1 --socket_port=PORT starten, Python vorher.')
            return false
        end
        b.reason='connected';log('verbunden '..tostring(info))
        return true
    end
    return b
end

return M
