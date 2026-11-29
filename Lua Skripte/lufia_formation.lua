-- 29.11.2026 Formation (Reihenfolge der Gruppe). Nur Tasten, nie RAM schreiben.
-- [Nutzer, DE-Menue diktiert]: X -> Hauptmenue (2x4; Tasche 0:0, Status 1:0, Zauber 0:1, Gruppe 1:1,
-- Ruestung 0:3). Gruppe + A -> Cursor auf der Figur oben links (2x2: oben links, oben rechts, unten links,
-- unten rechts). A markiert eine Figur, Cursor zur anderen, A tauscht beide; der Cursor bleibt in der
-- Auswahl. B mehrmals -> Karte. Vorne (obere Reihe) teilt mehr aus, hinten bekommt weniger Schaden;
-- die Reihenfolge bestimmt auch die Eingabereihenfolge im Kampf.
-- [DE-RAM, monitor_core]: Reihenfolge = 7E:0A7B+i (Figuren-IDs), Zeiger 7E:0A80+2i.
-- Jeder Tausch wird am RAM geprueft (genau die zwei Plaetze getauscht); sonst B, Abbruch, Modul aus.
local M={}
local function word(r,a) return r(a)+256*r(a+1) end
-- Ziel [Nutzer]: Dekar (5) oben links, Guy (2) oben rechts, Maxim (0) unten links, Artea (3) unten rechts.
M.TARGET={5,2,0,3}

function M.order(r)
    local n=r(0x0A7A)
    local t={}
    if n<1 or n>4 then return nil end
    for i=0,n-1 do t[#t+1]=r(0x0A7B+i) end
    return t
end

-- Gewuenschte Reihenfolge fuer die vorhandenen Figuren: Zielreihenfolge zuerst, Rest in alter Folge.
function M.desired(order,target)
    local present,used,out={}, {}, {}
    for _,id in ipairs(order) do present[id]=true end
    for _,id in ipairs(target or M.TARGET) do
        if present[id] then out[#out+1]=id;used[id]=true end
    end
    for _,id in ipairs(order) do if not used[id] then out[#out+1]=id end end
    return out
end

-- Tauschliste (0-basierte Plaetze), die order in desired ueberfuehrt.
function M.swaps(order,desired)
    local cur,list={},{}
    for i,v in ipairs(order) do cur[i]=v end
    for k=1,#desired do
        if cur[k]~=desired[k] then
            for j=k+1,#cur do
                if cur[j]==desired[k] then
                    list[#list+1]={k-1,j-1}
                    cur[k],cur[j]=cur[j],cur[k]
                    break
                end
            end
        end
    end
    return list,cur
end

local function same(a,b)
    if not a or not b or #a~=#b then return false end
    for i=1,#a do if a[i]~=b[i] then return false end end
    return true
end
M.same=same

function M.new(ctx,options)
    local cfg={press_frames=3,release_frames=24,wait_frames=360,stable_frames=8,max_frames=4000,target=M.TARGET}
    for k,v in pairs(options or {}) do cfg[k]=v end
    local self={enabled=true,disabled=false,done=false,last='Formation noch nicht geprueft',settings=cfg}
    local epoch,origin,frames
    local function emit(kind,details) if ctx.emit then ctx.emit(kind,details) end end
    local function fail(reason) error(reason,0) end
    local function field(o)
        return o.phase=='field_candidate' and o.text_flags==0 and o.service_bank==0x83 and o.actor_flags%2==0
    end
    local function observe()
        if ctx.epoch()~=epoch then fail('manual_takeover') end
        local o=ctx.observe()
        if o.battle then fail('battle_interrupted') end
        if o.signature~=origin.signature or o.floor_raw~=origin.floor_raw or o.x~=origin.x or o.y~=origin.y then
            fail('field_context_changed')
        end
        return o
    end
    local function step(pad)
        observe();frames=frames+1
        if frames>cfg.max_frames then fail('formation_frame_limit') end
        ctx.frame(pad or {});observe()
    end
    local function idle(n) for _=1,n do step({}) end end
    local function menu_open()
        local o=observe()
        return o.service_bank==0x82 and o.text_flags==0x30
    end
    local function cursor()
        return ctx.menu(ctx.read8)
    end
    local function stage(id,columns,rows)
        local m=cursor()
        return menu_open() and m.cursor==id and m.columns==columns and m.rows==rows
            and m.column~=nil and m.column>=0 and m.column<columns and m.row>=0 and m.row<rows
    end
    -- Figurenauswahl: irgendeine Untermenue-Ebene (nicht das Hauptmenue 05) mit 2x2-Raster.
    local function picker()
        local m=cursor()
        return menu_open() and m.cursor~=5 and m.columns==2 and m.rows==2
            and m.column~=nil and m.column>=0 and m.column<2 and m.row>=0 and m.row<2
    end
    local function wait(predicate,reason)
        local stable=0
        for _=1,cfg.wait_frames do
            if predicate() then stable=stable+1 else stable=0 end
            if stable>=cfg.stable_frames then return end
            step({})
        end
        local m=cursor()
        fail(reason..string.format(' cursor=%02X grid=%sx%s col=%s row=%s',m.cursor,
            tostring(m.columns),tostring(m.rows),tostring(m.column),tostring(m.row)))
    end
    local function tap(button)
        local m=cursor()
        emit('formation_input',string.format('%s;cursor=%02X;col=%s;row=%s',button,m.cursor,tostring(m.column),tostring(m.row)))
        for _=1,cfg.press_frames do step({[button]=true}) end
        idle(cfg.release_frames)
    end
    -- Cursor im Raster (id fest) auf x,y bringen; jeder Schritt muss den Cursor bewegen.
    local function grid(check,x,y,limit)
        for _=1,limit do
            if not check() then fail('formation_unexpected_grid') end
            local m=cursor()
            if m.column==x and m.row==y then return end
            local before=m.column..':'..m.row
            tap(m.column~=x and (m.column<x and 'Right' or 'Left') or (m.row<y and 'Down' or 'Up'))
            wait(function() local n=cursor();return check() and n.column..':'..n.row~=before end,'formation_cursor_stalled')
        end
        fail('formation_grid_limit')
    end
    local function close_menu()
        for _=1,8 do
            if field(observe()) then idle(12);return field(observe()) end
            if menu_open() then tap('B') else
                wait(function() return field(observe()) or menu_open() end,'formation_close_transition')
            end
            idle(24)
        end
        return field(observe())
    end
    function self.needed(o)
        if not self.enabled or self.disabled then return false end
        if not o or not o.party_valid or #o.party~=4 then return false end
        local order=M.order(ctx.read8)
        if not order or #order~=4 then return false end
        return not same(order,M.desired(order,cfg.target))
    end
    function self.run()
        local o=ctx.observe()
        if not self.needed(o) then return 'skipped' end
        if not field(o) or o.x==o.sx and o.y==o.sy then return 'skipped','field_not_ready' end
        epoch,origin,frames=ctx.epoch(),o,0
        local start=M.order(ctx.read8)
        local want=M.desired(start,cfg.target)
        local list=M.swaps(start,want)
        local ok,err=pcall(function()
            emit('formation_start',string.format('order=%s;want=%s;swaps=%d',table.concat(start,'/'),table.concat(want,'/'),#list))
            idle(12);tap('X');wait(function() return stage(5,2,4) end,'formation_main_menu_missing')
            grid(function() return stage(5,2,4) end,1,1,8) -- Gruppe
            tap('A');wait(picker,'formation_picker_missing')
            local first=cursor().cursor
            for _,sw in ipairs(list) do
                local a,b=sw[1],sw[2]
                local before=M.order(ctx.read8)
                grid(picker,a%2,math.floor(a/2),4)
                tap('A');wait(picker,'formation_mark_missing')
                local marked=cursor().cursor
                grid(picker,b%2,math.floor(b/2),4)
                local expect={}
                for i,v in ipairs(before) do expect[i]=v end
                expect[a+1],expect[b+1]=before[b+1],before[a+1]
                tap('A')
                wait(function() return same(M.order(ctx.read8),expect) end,'formation_swap_not_seen')
                -- Zeiger muessen zu den IDs passen (0BAD + id*0BE), sonst stimmt die Gruppe nicht.
                for i,id in ipairs(expect) do
                    if word(ctx.read8,0x0A80+2*(i-1))~=0x0BAD+id*0xBE then fail('formation_pointer_mismatch') end
                end
                emit('formation_swap',string.format('%d<>%d;order=%s;picker=%02X;marked=%02X',a,b,table.concat(expect,'/'),first,marked))
            end
            if not close_menu() then fail('formation_field_return_missing') end
            local final=M.order(ctx.read8)
            if not same(final,want) then fail('formation_final_mismatch') end
            self.done=true
            self.last='Formation: '..table.concat(final,'/')
            emit('formation_end','order='..table.concat(final,'/'))
        end)
        if ok then return 'done',#list end
        err=tostring(err)
        if err=='manual_takeover' or err=='battle_interrupted' then
            emit('formation_interrupted',err);return 'interrupted',err
        end
        self.disabled=true
        self.last='Formation aus: '..err
        emit('formation_fault',err)
        if ctx.epoch()==epoch then pcall(close_menu) end
        return 'fault',err
    end
    return self
end
return M
