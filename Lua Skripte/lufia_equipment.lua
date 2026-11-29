-- Bounded "Optimal" controller. Inputs only; never writes WRAM.
-- DE user-observed menu path + pinned US menu source. Needs emulator trial.
local M={}
local function word(r,a) return r(a)+256*r(a+1) end
local function field(o)
    return o.phase=='field_candidate' and o.text_flags==0 and o.service_bank==0x83
        and o.actor_flags%2==0
end
function M.menu(r)
    local cursor=word(r,0x14A9);local slot=cursor-5
    local m={cursor=cursor,index=word(r,0x14B3),member=r(0x22),ptr=word(r,0x2A)}
    if slot>=0 and slot<=5 then
        m.column,m.row=r(0x14D9+slot),r(0x14EB+slot)
        m.columns,m.rows=r(0x14F1+slot),r(0x14F7+slot)
        if m.columns>0 and m.rows>0 and m.column<m.columns and m.row<m.rows then
            m.selection_index=m.column+m.columns*m.row
        end
    end
    -- DE captures from 11 Nov: at picker 06, column/row are 0/0 while
    -- 14B3 still contains 6 from Ruestung. It is not the active cursor index.
    return m
end
local function totals(o)
    local t={}
    for id,qty in pairs(o.inventory) do t[id]=(t[id] or 0)+qty end
    for _,c in ipairs(o.party) do
        for _,e in ipairs(c.equipment) do if e.id~=0 then t[e.id]=(t[e.id] or 0)+1 end end
    end
    return t
end
function M.verify(before,after,member)
    if not after.party_valid or #before.party~=#after.party then return false,'party_changed' end
    local changed=0
    for i,c in ipairs(after.party) do
        local b=before.party[i]
        if not c.valid or c.id~=b.id or c.ptr~=b.ptr or c.status~=b.status
            or c.level~=b.level or c.xp~=b.xp then return false,'party_changed' end
        -- Derived maxima may change. Current KP/MP may only be clamped, not spent.
        if c.hp~=math.min(b.hp,c.max_hp) or c.mp~=math.min(b.mp,c.max_mp) then
            return false,'unexpected_resource_change'
        end
        for j,e in ipairs(c.equipment) do
            if e.id~=b.equipment[j].id then
                if member and i~=member then return false,'wrong_member_equipped' end
                changed=changed+1
            end
        end
    end
    local a,b=totals(before),totals(after)
    for id,qty in pairs(a) do if (b[id] or 0)~=qty then return false,'item_balance_changed' end end
    for id,qty in pairs(b) do if (a[id] or 0)~=qty then return false,'item_balance_changed' end end
    return true,changed
end
-- Equipment item list rows: inventory offsets behind long pointer DP $FC (US decomp).
function M.equipment_rows(read8)
    if read8(0xFE)~=0x7E then return nil,'row_list_bank' end
    local base=word(read8,0xFC)
    local rows={}
    for k=0,96 do
        local off=word(read8,(base+2*k)%0x10000)
        if off==0xFFFF then break end
        if k==96 or off%2~=0 or off>=192 then return nil,'row_list_invalid' end
        local raw=word(read8,0x0A8D+off)
        rows[#rows+1]={offset=off,id=raw%512,qty=math.floor(raw/512),
            available=read8(0x9CF0+2*k)==0x20}
    end
    if word(read8,0x14B9)~=#rows then return nil,'row_count_mismatch' end
    return rows
end
function M.new(ctx,options)
    local cfg={interval_floors=3,press_frames=3,release_frames=24,wait_frames=360,
        stable_frames=8,settle_frames=90,max_frames=6500,accessory_frames=9000}
    for k,v in pairs(options or {}) do cfg[k]=v end
    local self={active=false,enabled=true,disabled=false,pending=false,last_floor=nil,
        last='Optimal noch nicht geprueft',settings=cfg}
    function self.note_loot(c,received)
        if received and c.kind=='item' and c.id>=0x037 then self.pending=true end
    end
    function self.due(floor)
        return self.enabled and not self.disabled
            and (self.pending or self.last_floor==nil or floor-self.last_floor>=cfg.interval_floors)
    end
    local epoch,origin,frames
    local function emit(kind,details) if ctx.emit then ctx.emit(kind,details) end end
    local function fail(reason) error(reason,0) end
    local function observe()
        if ctx.epoch()~=epoch then fail('manual_takeover') end
        local o=ctx.observe()
        if o.battle then fail('battle_interrupted') end
        if o.signature~=origin.signature or o.floor_raw~=origin.floor_raw or o.map_id~=origin.map_id
            or o.x~=origin.x or o.y~=origin.y then fail('field_context_changed') end
        if not o.party_valid or #o.party~=#origin.party then fail('party_changed') end
        for i,c in ipairs(o.party) do
            local b=origin.party[i]
            if c.id~=b.id or c.ptr~=b.ptr or c.status~=b.status or c.level~=b.level or c.xp~=b.xp then
                fail('party_changed')
            end
        end
        return o
    end
    local function step(pad)
        observe();frames=frames+1
        if frames>cfg.max_frames+(ctx.accessory_plan and cfg.accessory_frames or 0) then fail('equipment_frame_limit') end
        ctx.frame(pad or {});observe()
    end
    local function idle(n) for _=1,n do step({}) end end
    local function menu()
        local o=observe()
        return o.service_bank==0x82 and o.text_flags==0x30
    end
    local function stage(cursor,columns,rows)
        local m=M.menu(ctx.read8)
        return menu() and m.cursor==cursor and m.columns==columns and m.rows==rows
            and m.column>=0 and m.column<columns and m.row>=0 and m.row<rows
    end
    local function wait(predicate,reason)
        local stable=0
        for _=1,cfg.wait_frames do
            if predicate() then stable=stable+1 else stable=0 end
            if stable>=cfg.stable_frames then return end
            step({})
        end
        local m=M.menu(ctx.read8)
        fail(reason..string.format(' cursor=%02X grid=%sx%s col=%s row=%s selection=%s global=%d member=%d ptr=%04X',
            m.cursor,tostring(m.columns),tostring(m.rows),tostring(m.column),tostring(m.row),
            tostring(m.selection_index),m.index,m.member,m.ptr))
    end
    local function tap(button)
        local m=M.menu(ctx.read8)
        emit('equipment_input',string.format('%s;cursor=%02X;col=%s;row=%s;selection=%s;global=%d;member=%d;ptr=%04X',
            button,m.cursor,tostring(m.column),tostring(m.row),tostring(m.selection_index),m.index,m.member,m.ptr))
        for _=1,cfg.press_frames do step({[button]=true}) end
        idle(cfg.release_frames)
    end
    local function grid(cursor,columns,rows,x,y)
        for _=1,columns+rows do
            if not stage(cursor,columns,rows) then fail('equipment_unexpected_grid') end
            local m=M.menu(ctx.read8)
            if m.column==x and m.row==y then return end
            local before=m.column..':'..m.row
            tap(m.column~=x and (m.column<x and 'Right' or 'Left') or (m.row<y and 'Down' or 'Up'))
            wait(function()
                local n=M.menu(ctx.read8)
                return stage(cursor,columns,rows) and n.column..':'..n.row~=before
            end,'equipment_cursor_stalled')
        end
        fail('equipment_grid_limit')
    end
    local function member_selection()
        local m=M.menu(ctx.read8)
        -- The native picker is distinct from the item-target grid. Accept its
        -- bounded geometry and check the selected party pointer after confirming.
        return m.columns and m.columns>=1 and m.columns<=2
            and m.rows>=1 and m.rows<=6 and m.columns*m.rows>=#origin.party
            and stage(6,m.columns,m.rows)
    end
    local function commands(index)
        local m=M.menu(ctx.read8)
        -- DE captures 09:36:27 / 09:36:58 show cursor 07 as 1x5,
        -- with Maxim's member index 0 and record pointer 0BAD.
        -- Optimal remains the user-observed second entry (local index 1).
        return (stage(7,1,5) or stage(7,1,3) or stage(7,3,1))
            and m.member==index-1 and m.ptr==origin.party[index].ptr
    end
    local function select_optimal(index)
        if not commands(index) then fail('equipment_member_mismatch') end
        local m=M.menu(ctx.read8)
        grid(7,m.columns,m.rows,m.columns==1 and 0 or 1,m.columns==1 and 1 or 0)
        if not commands(index) or M.menu(ctx.read8).selection_index~=1 then fail('not_optimal_command') end
    end
    local function close_menu()
        for _=1,6 do
            if field(observe()) then idle(12);return field(observe()) end
            if menu() then tap('B') else
                wait(function() return field(observe()) or menu() end,'equipment_close_transition')
            end
            idle(24)
        end
        return field(observe())
    end
    -- Rings/jewels (slots 5/6). Optimal ignores them (US decomp: Equip Strongest
    -- stops after 4 slots; DE runs: 388 Optimal checks never touched slot 5/6).
    -- US-source protocol, not yet seen in DE: command row 0 = equip -> slot picker
    -- cursor 08 (1x6, row = slot, action row 14ED = 0) -> item list cursor 09 (14EE = slot,
    -- rows from long pointer DP $FC, preview writes the highlighted item to 0A06).
    -- Every A is preceded by these checks; a mismatch before the final A backs out with B.
    local function r16(a) return word(ctx.read8,a) end
    local function member_bound(i)
        return ctx.read8(0x22)==i-1 and r16(0x2A)==origin.party[i].ptr
    end
    local function slot_picker(i)
        return stage(8,1,6) and member_bound(i) and ctx.read8(0x14ED)==0
    end
    local function item_picker(i,slot)
        local m=M.menu(ctx.read8)
        return menu() and m.cursor==9 and m.columns==1 and m.rows>=1 and m.rows<=6
            and m.column==0 and m.row>=0 and m.row<m.rows and member_bound(i)
            and ctx.read8(0x14EE)==slot-1 and ctx.read8(0x14ED)==0
    end
    local function item_position()
        local m=M.menu(ctx.read8)
        return r16(0x14B5)+m.row
    end
    local function back_to_commands(i)
        for _=1,4 do
            local ok,err=pcall(wait,function() return commands(i) end,'accessory_return_missing')
            if ok then return true end
            if err=='manual_takeover' or err=='battle_interrupted' then error(err,0) end
            if menu() then tap('B') end
        end
        return false
    end
    -- [DE gemessen 14.11., Snapshot monitor_20261114_112718 mark 44237]: beim Tausch
    -- (Slot belegt, Cursor noch nicht bewegt) steht in 0A06 das getragene Teil (149),
    -- waehrend Zeile, Zeiger und Verfuegbarkeit das neue Teil (14B) zeigen. Die Zeile bleibt
    -- der Hauptbeleg; nach dem A wird das angelegte Teil ohnehin geprueft.
    local function preview_ok(preview,ch)
        return preview==ch.to or ch.from~=0 and preview==ch.from
    end
    local function apply_accessory(i,ch)
        local confirmed=false
        local ok,err=pcall(function()
            if not commands(i) then fail('accessory_member_mismatch') end
            local m=M.menu(ctx.read8)
            grid(7,m.columns,m.rows,0,0)
            if not commands(i) or M.menu(ctx.read8).selection_index~=0 then fail('accessory_not_equip_command') end
            local before=observe()
            tap('A');wait(function() return slot_picker(i) end,'accessory_slot_picker_missing')
            grid(8,1,6,0,ch.slot-1)
            if not slot_picker(i) or M.menu(ctx.read8).row~=ch.slot-1 then fail('accessory_slot_mismatch') end
            tap('A');wait(function() return item_picker(i,ch.slot) end,'accessory_item_list_missing')
            local rows,why=M.equipment_rows(ctx.read8)
            if not rows then fail('accessory_'..why) end
            local target
            for k,row in ipairs(rows) do if row.id==ch.to and row.qty>0 then target=k-1;break end end
            if not target then fail('accessory_item_not_listed') end
            for _=1,#rows+1 do
                local now=item_position()
                if now==target then break end
                local dir=now<target and 'Down' or 'Up'
                tap(dir)
                wait(function() return item_picker(i,ch.slot) and item_position()~=now end,'accessory_cursor_stalled')
                if item_position()~=now+(dir=='Down' and 1 or -1) then fail('accessory_list_step_mismatch') end
            end
            rows=M.equipment_rows(ctx.read8)
            if item_position()~=target or not rows or not rows[target+1] or rows[target+1].id~=ch.to
                or not rows[target+1].available or not preview_ok(r16(0x0A06)%512,ch) or not item_picker(i,ch.slot) then
                fail('accessory_preview_mismatch')
            end
            confirmed=true
            tap('A')
            wait(function() return slot_picker(i) and observe().party[i].equipment[ch.slot].id==ch.to end,'accessory_not_equipped')
            idle(cfg.settle_frames)
            local after=observe()
            local verified,delta=M.verify(before,after,i)
            if not verified then fail(delta) end
            for j,e in ipairs(after.party[i].equipment) do
                local expected=j==ch.slot and ch.to or before.party[i].equipment[j].id
                if e.id~=expected or delta~=1 then fail('accessory_wrong_slot_changed') end
            end
            emit('accessory_equipped',string.format('id=%d;slot=%d;%03X>%03X;gain=%.1f;ip=%d',
                origin.party[i].id,ch.slot,ch.from,ch.to,ch.gain,ch.ip or 0))
            tap('B')
            if not back_to_commands(i) then fail('accessory_return_missing') end
        end)
        if ok then return true end
        err=tostring(err)
        if confirmed or err=='manual_takeover' or err=='battle_interrupted' then error(err,0) end
        -- Nothing was confirmed: back out, keep Optimal running, stop only accessories.
        self.accessories_disabled=true
        emit('accessory_fault',err)
        if not back_to_commands(i) then fail('accessory_backout_failed '..err) end
        return false
    end
    local function accessories(i)
        if not ctx.accessory_plan or self.accessories_disabled then return 0 end
        local done=0
        for _=1,2 do
            local ch,why=ctx.accessory_plan(observe(),i)
            if not ch then
                if why and why~='no_better_accessory' then emit('accessory_skipped',why) end
                return done
            end
            emit('accessory_plan',string.format('id=%d;slot=%d;%03X>%03X;gain=%.1f;ip=%d',
                origin.party[i].id,ch.slot,ch.from,ch.to,ch.gain,ch.ip or 0))
            self.last=string.format('Ring/Stein: %s Slot %d',origin.party[i].name,ch.slot)
            if not apply_accessory(i,ch) then return done end
            done=done+1
        end
        return done
    end
    function self.run(floor)
        if not self.due(floor) then return 'skipped' end
        local o=ctx.observe()
        if not field(o) or not o.party_valid or #o.party==0 or o.x==o.sx and o.y==o.sy then
            return 'skipped','field_not_ready'
        end
        for _,c in ipairs(o.party) do if not c.valid then return 'skipped','invalid_party' end end
        -- 14.11.: Optimal und Ringwahl legen nur Teile aus dem Inventar an. Ohne ein
        -- einziges Ausruestungsteil im Inventar (Laufbeginn) ist der Menuegang nutzlos.
        local spare=false
        for id,qty in pairs(o.inventory or {}) do
            if id>=0x037 and qty>0 then spare=true;break end
        end
        if not spare then
            self.pending=false;self.last_floor=floor
            self.last='Optimal uebersprungen: keine Ausruestung im Inventar'
            return 'skipped','no_equipment_in_inventory'
        end
        epoch,origin,frames=ctx.epoch(),o,0
        self.active=true
        local changes=0
        local ok,err=pcall(function()
            emit('equipment_start',self.pending and 'new_equipment' or 'periodic')
            self.last='Optimal: Menue oeffnen'
            -- Let the previous tile movement finish before entering a menu.
            idle(12);tap('X');wait(function() return stage(5,2,4) end,'equipment_main_menu_missing')
            grid(5,2,4,0,3) -- Ruestung, including a remembered main-menu cursor.
            tap('A');wait(member_selection,'equipment_party_picker_missing')
            local picker=M.menu(ctx.read8)
            grid(6,picker.columns,picker.rows,0,0)
            if M.menu(ctx.read8).selection_index~=0 then fail('equipment_first_member_mismatch') end
            tap('A');wait(function() return commands(1) end,'equipment_commands_missing')
            for i,c in ipairs(origin.party) do
                self.last='Optimal: '..c.name
                select_optimal(i)
                local before=observe()
                tap('A');idle(cfg.settle_frames)
                wait(function() return commands(i) and M.menu(ctx.read8).selection_index==1 end,'optimal_did_not_return')
                local after=observe()
                local verified,delta=M.verify(before,after,i)
                if not verified then fail(delta) end
                changes=changes+delta
                local slots={}
                for j,e in ipairs(after.party[i].equipment) do
                    slots[#slots+1]=string.format('%d:%03X>%03X',j,before.party[i].equipment[j].id,e.id)
                end
                -- No delta is allowed when already equipped optimally; report that
                -- as a checked command, never invent an improvement.
                emit('equipment_checked',string.format('id=%d;changed=%d;slots=%s',c.id,delta,table.concat(slots,'|')))
                changes=changes+accessories(i)
                if i<#origin.party then
                    tap('R');wait(function() return commands(i+1) end,'equipment_member_cycle_failed')
                end
            end
            if not close_menu() then fail('equipment_field_return_missing') end
            local verified,why=M.verify(origin,observe())
            if not verified then fail(why) end
            self.pending=false;self.last_floor=floor
            self.last='Optimal geprueft: '..changes..' Slotwechsel'
            emit('equipment_end','changed='..changes..';floor='..floor)
        end)
        self.active=false
        if not ok then
            self.last='Optimal gestoppt: '..tostring(err)
            if tostring(err)=='manual_takeover' or tostring(err)=='battle_interrupted' then
                emit('equipment_interrupted',tostring(err));return 'interrupted',tostring(err)
            end
            self.disabled=true;emit('equipment_fault',tostring(err))
            if ctx.epoch()==epoch then pcall(close_menu) end
            return 'fault',tostring(err)
        end
        return 'optimized',changes
    end
    return self
end
return M
