-- Lernrekorder fuer Kampf- und Menuezustaende (15.11.2026). Nur lesen, keine Eingaben.
-- Laeuft nur, solange der Bot pausiert ist und der Nutzer selbst spielt. Jede
-- Tastenkombination (z. B. "oben halten + A") wird erkannt; sobald alle Tasten
-- losgelassen sind und settle_frames vergangen sind, wird ein volles WRAM-Abbild (128 KiB)
-- mit der Tastenfolge gespeichert. So entstehen beschriftete Zustandsfolgen, aus denen
-- sich Cursor, Untermenue, Ziel und aktive Figur offline bestimmen lassen.
local M={}
M.BUTTONS={'Up','Down','Left','Right','A','B','X','Y','L','R','Start','Select'}

function M.new(ctx,options)
    local cfg={settle_frames=40,max_records=250}
    for k,v in pairs(options or {}) do cfg[k]=v end
    local self={records=0,enabled=true,error=nil,last=nil}
    local chord,quiet,pending,baseline_done=nil,0,nil,false
    local bin,index,prefix

    local function open_files()
        if bin or self.error then return bin~=nil end
        local stamp=os.date('%Y%m%d_%H%M%S')
        prefix=(ctx.root or '')..'battle_learn_'..stamp
        local exists=io.open(prefix..'.bin','rb')
        if exists then exists:close();self.error='Dateiname belegt';return false end
        bin=io.open(prefix..'.bin','wb')
        index=io.open(prefix..'.csv','w')
        if not bin or not index then self.error='Dateien nicht beschreibbar';return false end
        index:write('seq,frame,buttons,phase,battle,offset\n');index:flush()
        return true
    end
    local function wram()
        if ctx.read_range then
            local ok,data=pcall(ctx.read_range,0,0x20000)
            if ok and data and #data==0x20000 then return data end
        end
        local parts={}
        for off=0,0x1FFFF,512 do
            local b={};for i=0,511 do b[#b+1]=string.char(ctx.read8(off+i)) end
            parts[#parts+1]=table.concat(b)
        end
        return table.concat(parts)
    end
    local function dump(label)
        if self.records>=cfg.max_records or not open_files() then return end
        local offset=bin:seek('end')
        local data=wram()
        local o=ctx.observe and ctx.observe() or {}
        bin:write(data);bin:flush()
        self.records=self.records+1
        index:write(string.format('%d,%d,%s,%s,%s,%d\n',self.records,ctx.framecount(),label,
            tostring(o.phase or ''),tostring(o.battle or false),offset))
        index:flush()
        self.last=label
        if ctx.emit then ctx.emit('learn_snapshot',string.format('seq=%d;buttons=%s;phase=%s',
            self.records,label,tostring(o.phase or ''))) end
    end
    -- Einmal je Pausen-Frame aufrufen.
    function self.tick()
        if not self.enabled or self.error then return end
        if not baseline_done then baseline_done=true;dump('start') end
        local pad=ctx.joypad() or {}
        local held={}
        for _,b in ipairs(M.BUTTONS) do if pad[b] then held[#held+1]=b end end
        if #held>0 then
            chord=chord or {order={},seen={}}
            for _,b in ipairs(held) do
                if not chord.seen[b] then chord.seen[b]=true;chord.order[#chord.order+1]=b end
            end
            quiet=0
        elseif chord then
            local label=table.concat(chord.order,'+')
            -- Schnelle Folgen vor dem Abbild bleiben vollstaendig: "Up+A > A".
            pending=pending and (pending..' > '..label) or label
            chord=nil;quiet=0
        elseif pending then
            quiet=quiet+1
            if quiet>=cfg.settle_frames then dump(pending);pending=nil end
        end
    end
    function self.close()
        if bin then bin:close();bin=nil end
        if index then index:close();index=nil end
    end
    return self
end
return M
