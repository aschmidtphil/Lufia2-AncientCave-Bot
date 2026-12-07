-- 23.11.2026 Kapselmonster fuettern. Nur Eingaben, schreibt nie in den Spiel-RAM.
-- Menueweg [Nutzer, DE]: Karte -> X -> zweimal runter (KAPSEL, links unter ZAUBER) -> A. Der Cursor
-- startet im Inventar. A waehlt ein Item, nochmal A verfuettert es. Mag das Monster das Item,
-- wechselt sein Wunsch; sonst "Pfui, Wuerg!" (Item weg, Wunsch bleibt).
-- RAM [US-Decomp wram.h, DE=US-Annahme 22.11.]: Wunsch 7E:11AD+2*id, Futterleiste 7E:11C2+id
-- (voll bei 0x20), Stufe 7E:11A6+id; dekodiert in lufia_monitor_core (o.capsule).
-- Inventarliste [Annahme]: dieselbe Liste wie TASCHE/NUTZ (1 Spalte x 6 Zeilen ueber 96 Plaetze,
-- lufia_healing.list_position). Weicht sie ab, wird nur protokolliert, sauber geschlossen und das
-- Fuettern fuer den Lauf abgeschaltet. Jeder Schritt wird am RAM geprueft (record_id = Item unter dem
-- Cursor), kein geratener Cursor.
local M={}
local function word(r,a) return r(a)+256*r(a+1) end
-- 25.11. Zauberfrucht (Magic fruit, 0x35) [Truecidation-Guide 2009 + US-Decomp CAPSULE_SPECIAL_FOOD=0x35]:
-- 8 von 32 Strichen in jeder Klasse, unabhaengig vom Wunsch -> immer zuerst verfuettern, solange
-- das Monster noch hungrig ist (Klasse 1-3; ab Klasse 4 "nicht mehr hungrig").
M.FRUIT=0x35
-- 25.11. Lauf 200224: der erste Druck im frisch geoeffneten Hauptmenue griff nicht (Frame 76) -> Fuettern
-- fuer den ganzen Lauf aus. Jetzt: kurz warten, Tastendruck bis zu move_retries Mal, Abschalten erst nach
-- max_faults sauber abgebrochenen Versuchen.
M.defaults={press_frames=3,release_frames=24,wait_frames=300,stable_frames=6,max_steps=110,read_frames=12,
    menu_settle=20,move_retries=3,max_faults=3,settle_frames=40,close_wait=180,feed_fruit=true,
    -- Nicht verfuettern [Strategie]: Heiltrank/Regain (8), Heilsirup/Miracle (9) beleben.
    keep={[8]=true,[9]=true},enabled=true,
    -- 27.11. [Nutzer]: alles im Beutel ist Futter (getragene Ausruestung liegt nicht im Beutel), ausser
    -- den Vorraeten, die der Bot selbst benutzt: KP/MP/Beleben 2-9, Gegengift 0x0A, Fluchheiler 0x2C,
    -- Stat-Items 0x11-0x16. Bis zu max_feeds Fuetterungen je Pruefung (je ein Menuebesuch).
    feed_surplus=true,max_feeds=8,max_value_mismatch=2,
    -- 27.11.: Fehler beim Nicht-Wunsch-Futter (Frucht/ueberzaehlig) schalten nur dieses ab, nicht die Wuensche.
    max_nonwish_faults=2,
    -- 27.11. [Nutzer]: Futterplan. Teures Futter hebt den Appetit (billiges bringt danach nichts mehr,
    -- Wuensche werden teurer). Darum frei nur: Wunsch und Futter genau auf Appetithoehe; alles darueber
    -- zurueckhalten, bis Leiste + Zurueckgehaltenes (aufsteigend gefuettert) 32 erreicht -> dann bis zur
    -- Entwicklung fuettern (danach faellt der Appetit wieder). plan=false: altes Verhalten (alles sofort).
    plan=true,meter_full=32,
    supplies={[2]=true,[3]=true,[4]=true,[5]=true,[6]=true,[7]=true,[8]=true,[9]=true,[0x0A]=true,
        [0x2C]=true,[0x11]=true,[0x12]=true,[0x13]=true,[0x14]=true,[0x15]=true,[0x16]=true}}

-- 27.11. Naechstes Futter aus dem Beutel [Regel US-Decomp, Tabellen DE-ROM; siehe lufia_item_data].
-- food(id) -> {tier=0..15|nil,value=...}; bars(form,tier,wish) -> Balken. Nur Stufe >= Appetit (sonst
-- verbraucht ohne Wirkung). Reihenfolge: Wunsch zuerst, sonst aufsteigend nach Stufe/Wert, damit der
-- Appetit langsam steigt und moeglichst viele Teile noch Balken bringen. Liefert id,tier,bars,wish.
-- protected(id): nie verfuettern (27.11. Nutzer: Items aus blauen Truhen).
function M.choose_food(o,food,bars,cfg,skip,protected)
    local cap=o.capsule
    if not cap or not cap.form or cap.form>=4 or not food or not bars then return nil end
    local craving=cap.craving or 0
    local best
    local list={}
    for id,q in pairs(o.inventory or {}) do
        if q>0 and id~=M.FRUIT and not cfg.supplies[id] and not cfg.keep[id] and not (skip and skip[id])
            and not (protected and protected(id)) then
            local f=food(id)
            if f and f.tier and f.tier>=craving then
                local wish=id==cap.wants
                local b=bars(cap.form,f.tier,wish)
                if b>0 then
                    local cand={id=id,tier=f.tier,value=f.value or 0,bars=b,wish=wish,q=q}
                    list[#list+1]=cand
                    local better=not best
                        or (cand.wish and not best.wish)
                        or (cand.wish==best.wish and (cand.tier<best.tier
                            or cand.tier==best.tier and (cand.value<best.value or cand.value==best.value and cand.id<best.id)))
                    if better then best=cand end
                end
            end
        end
    end
    if not best or best.wish or cfg.plan==false then return best end
    -- Futterplan: Futter auf Appetithoehe hebt nichts -> frei.
    local free
    for _,c in ipairs(list) do
        if c.tier==craving and (not free or c.value<free.value or c.value==free.value and c.id<free.id) then free=c end
    end
    if free then free.reason='free';return free end
    -- Sonst nur, wenn alles zusammen (aufsteigend, Appetit steigt mit) die Leiste fuellt.
    table.sort(list,function(a,b)
        if a.tier~=b.tier then return a.tier<b.tier end
        if a.value~=b.value then return a.value<b.value end
        return a.id<b.id
    end)
    local total,c=cap.meter or 0,craving
    for _,it in ipairs(list) do
        for _=1,it.q do
            if it.tier>=c then total=total+bars(cap.form,it.tier,false);c=it.tier end
        end
    end
    if total>=(cfg.meter_full or 32) then best.reason='evolve';best.plan_total=total;return best end
    return nil,'hold',total
end

-- Inventarplatz (0..95) des Items oder nil.
function M.slot_of(r,item)
    for k=0,95 do
        local raw=word(r,0x0A8D+2*k)
        if raw%512==item and math.floor(raw/512)>0 then return k end
    end
end

function M.state_text(o,names)
    local cap=o.capsule
    if not cap or not cap.wants then return nil end
    return string.format('id=%d;form=%d;craving=%d;level=%d;wants=%d;name=%s;meter=%d/32;have=%d',
        cap.id,cap.form,cap.stored_form or -1,cap.level or 0,cap.wants,
        names and names[cap.wants] or '?',cap.meter or -1,(o.inventory or {})[cap.wants] or 0)
end

-- ctx: read8, observe, frame(pad), epoch, menu(r), list_position(r), emit, names() (DE-Itemnamen).
function M.new(ctx,options)
    local cfg={};for k,v in pairs(M.defaults) do cfg[k]=v end
    for k,v in pairs(options or {}) do cfg[k]=v end
    local self={disabled=not cfg.enabled,settings=cfg,fed=0,faults=0,last='Noch nicht gefuettert',tried={}}
    local r=ctx.read8
    local origin,epoch,frames,allowed_item
    local function emit(kind,details) if ctx.emit then ctx.emit(kind,details) end end
    local function fail(reason) error(reason,0) end
    local function field(o)
        return o.phase=='field_candidate' and o.service_bank==0x83 and o.text_flags==0 and o.actor_flags%2==0
    end
    local function observe()
        if ctx.epoch()~=epoch then fail('manual_takeover') end
        local o=ctx.observe()
        if o.battle then fail('battle_interrupted') end
        if o.signature~=origin.signature or o.floor_raw~=origin.floor_raw or o.x~=origin.x or o.y~=origin.y then
            fail('field_context_changed') end
        if not o.party_valid or #o.party~=#origin.party then fail('party_changed') end
        for i,c in ipairs(o.party) do
            local b=origin.party[i]
            if c.id~=b.id or c.hp~=b.hp or c.mp~=b.mp or c.status~=b.status then fail('party_changed') end
        end
        for id,q in pairs(origin.inventory) do
            local now=o.inventory[id] or 0
            if now~=q and not (id==allowed_item and now==q-1) then fail('capsule_inventory_changed') end
        end
        for id,q in pairs(o.inventory) do if origin.inventory[id]==nil then fail('capsule_inventory_changed') end end
        return o
    end
    local function step(pad)
        observe();frames=frames+1
        if frames>12000 then fail('capsule_frame_limit') end
        ctx.frame(pad or {})
    end
    local function idle(n) for _=1,n do step({}) end end
    local function menu() return ctx.menu(r) end
    local function wait(pred,reason)
        local stable=0
        for _=1,cfg.wait_frames do
            if pred() then stable=stable+1 else stable=0 end
            if stable>=cfg.stable_frames then return end
            step({})
        end
        local m=menu()
        fail(string.format('%s cursor=%02X grid=%dx%d col=%d row=%d top=%d record=%d marked=%d',reason,
            m.cursor,m.columns,m.rows,m.column,m.row,m.top or -1,m.record_id or -1,m.marked or -1))
    end
    local function tap(key)
        local m=menu()
        emit('capsule_input',string.format('%s;cursor=%02X;col=%d;row=%d;top=%d;record=%d;marked=%d',
            key,m.cursor,m.column,m.row,m.top or -1,m.record_id or -1,m.marked or -1))
        for _=1,cfg.press_frames do step({[key]=true}) end
        idle(cfg.release_frames)
    end
    local function main_stage()
        local o=observe();local m=menu()
        return o.service_bank==0x82 and m.cursor==5 and m.columns==2 and m.rows==4 and m.selection_index~=nil
    end
    local function close()
        -- 27.11.: 20 Versuche - nach einem Klassenwechsel laeuft erst die Verwandlung (Texte, B blaettert).
        for _=1,20 do
            local o=ctx.observe()
            if field(o) then idle(12);return field(ctx.observe()) end
            tap('B');idle(12)
        end
        return field(ctx.observe())
    end
    -- 25.11. [DE, Snapshots 221948/222554 + Nutzer]: 7E:11AD ist nur ein Zwischenspeicher, den das Spiel
    -- beim Oeffnen des Kapselmenues fuellt; der echte Wunsch wechselt nach jedem Kampf. Darum nach jedem
    -- Kampf (und einmal zu Beginn) kurz ins Menue schauen, den Wunsch lesen und gleich fuettern, wenn wir
    -- das Item haben; sonst wieder schliessen.
    -- 27.11. [Nutzer]: Auswahl nach KAPSEL = "Futter / Weiter / Name" (DE-Log: cursor=06, Raster 3x1);
    -- Weiter = Kapselmonster wechseln. Der Cursor merkt sich die letzte Spalte -> vor A immer auf die
    -- gewuenschte Spalte stellen (Futter 0, Weiter 1) und am Menue-RAM pruefen.
    local function select_column(target)
        for _=1,4 do
            local m=menu()
            if m.column==target then return end
            local prev=m.column
            local key=m.column<target and 'Right' or 'Left'
            local moved=false
            for attempt=1,cfg.move_retries do
                tap(key)
                moved=pcall(wait,function() return menu().column~=prev end,'capsule_select_cursor_stalled')
                if moved then break end
                emit('capsule_input_retry',string.format('%s;attempt=%d',key,attempt))
            end
            if not moved then fail('capsule_select_cursor_stalled') end
        end
        if menu().column~=target then fail('capsule_select_position col='..tostring(menu().column)) end
    end
    local function open_menu(mode)
        idle(12)
        tap('X');wait(main_stage,'capsule_main_missing')
        idle(cfg.menu_settle)
        -- KAPSEL = linke Spalte, dritte Zeile (TASCHE 0,0 / ZAUBER 0,1 / KAPSEL 0,2 / RUESTUNG 0,3).
        for _=1,8 do
            local m=menu()
            if m.column==0 and m.row==2 then break end
            local prev=m.column..':'..m.row
            local key=m.column~=0 and 'Left' or (m.row<2 and 'Down' or 'Up')
            local moved=false
            for attempt=1,cfg.move_retries do
                tap(key)
                moved=pcall(wait,function() local n=menu();return main_stage() and n.column..':'..n.row~=prev end,'capsule_main_cursor_stalled')
                if moved then break end
                emit('capsule_input_retry',string.format('%s;attempt=%d',key,attempt))
            end
            if not moved then fail('capsule_main_cursor_stalled') end
        end
        local m=menu()
        if m.column~=0 or m.row~=2 then fail('capsule_main_position') end
        local cap_before=r(0x11A3)
        tap('A')
        -- 25.11. [Nutzer]: Nach KAPSEL kommt erst die Auswahl des Kapselmonsters (Cursor auf dem aktiven),
        -- ein zweites A oeffnet das Futtermenue. Vorher hatte ein doppelt erkanntes A bei 400 % das
        -- verdeckt. Zwischenstufe protokollieren; das aktive Monster darf sich dabei nicht aendern.
        wait(function() return ctx.list_position(r)~=nil or not main_stage() end,'capsule_select_missing')
        if not ctx.list_position(r) then
            idle(cfg.menu_settle)
            local sm=menu()
            emit('capsule_select_stage',string.format('cursor=%02X;grid=%dx%d;col=%d;row=%d;capsule=%d',
                sm.cursor,sm.columns,sm.rows,sm.column,sm.row,r(0x11A3)))
            if sm.columns==3 and sm.rows==1 then select_column(mode=='switch' and 1 or 0)
            elseif mode=='switch' then fail('capsule_select_layout') end
            tap('A')
            if mode=='switch' then return cap_before end
        elseif mode=='switch' then fail('capsule_select_missing_for_switch') end
        wait(function() return ctx.list_position(r)~=nil end,'capsule_list_unknown')
        if r(0x11A3)~=cap_before then fail(string.format('capsule_changed %d>%d',cap_before,r(0x11A3))) end
        idle(cfg.read_frames)
    end
    local function feed(cap,slot,item)
        item=item or cap.wants
        for _=1,cfg.max_steps do
            local pos=ctx.list_position(r)
            if not pos then fail('capsule_list_lost') end
            if pos.absolute==slot then break end
            local before=pos.absolute
            tap(slot>before and 'Down' or 'Up')
            wait(function() local q=ctx.list_position(r);return q~=nil and q.absolute~=before end,'capsule_list_stalled')
        end
        local pos=ctx.list_position(r)
        if not pos or pos.absolute~=slot then fail('capsule_list_seek_limit') end
        -- 27.11. [DE-Lauf 203732]: im Futtermenue steht an 0x0A06 (record_id) der Wunsch, nicht das Item
        -- unter dem Cursor (blieb 168 bei 4 Zeilen Cursorweg). Fuer den Wunsch bleibt die Pruefung; fuer
        -- anderes Futter: Beutelplatz unter dem Cursor muss das Item sein, und nach dem ersten A muss
        -- marked=2*Platz sein ([DE] Peitsche Platz 4 -> marked=8), sonst B ohne Fuettern.
        local wish=item==cap.wants
        if wish and menu().record_id~=item then fail('capsule_record_mismatch record='..tostring(menu().record_id)) end
        local raw=word(r,0x0A8D+2*slot)
        if raw%512~=item or math.floor(raw/512)==0 then fail(string.format('capsule_slot_mismatch slot=%d raw=%04X',slot,raw)) end
        local before=observe()
        local q0=before.inventory[item] or 0
        tap('A') -- waehlen
        local consumed=false
        wait(function()
            local o=observe()
            if (o.inventory[item] or 0)<q0 then consumed=true;return true end
            return menu().marked~=255 and menu().marked~=nil
        end,'capsule_item_not_selected')
        if not consumed and not wish and menu().marked~=2*slot then
            fail(string.format('capsule_marked_mismatch marked=%d slot=%d',menu().marked or -1,slot))
        end
        if not consumed then
            tap('A') -- verfuettern
            wait(function() return (observe().inventory[item] or 0)<q0 end,'capsule_not_fed')
        end
        idle(60)
        return before.capsule,ctx.observe().capsule
    end
    -- Ein Menuebesuch: Wunsch lesen, ggf. fuettern, schliessen. Liefert 'peeked' oder 'fed'.
    local function visit(names)
        open_menu()
        local o=observe()
        local cap=o.capsule
        local st=M.state_text(o,names)
        if st then self.last_state=st;emit('capsule_state',st) end
        local wants=cap and cap.wants or 0
        if wants~=self.last_wants then self.tried={};self.last_wants=wants end
        local fslot=cfg.feed_fruit and not self.nonwish_off and cap and cap.form and cap.form<4 and M.slot_of(r,M.FRUIT) or nil
        if fslot then
            allowed_item=M.FRUIT
            local fname=names and names[M.FRUIT] or 'Zauberfrucht'
            emit('capsule_feed_start',string.format('item=%d;name=%s;slot=%d;meter=%d;fruit=1',M.FRUIT,fname,fslot,cap.meter or -1))
            self.nonwish_try=M.FRUIT~=cap.wants
            local b,a=feed(cap,fslot,M.FRUIT)
            self.nonwish_try=false
            if not close() then fail('capsule_close_failed') end
            self.fed=self.fed+1
            self.last=fname..' verfuettert'
            emit('capsule_fed',string.format('item=%d;name=%s;fruit=1;meter=%d>%d;wants=%d>%d;form=%d>%d',
                M.FRUIT,fname,b.meter or -1,a and a.meter or -1,b.wants,a and a.wants or -1,
                b.form or -1,a and a.form or -1))
            return 'fed',M.FRUIT
        end
        -- 27.11.: ueberzaehliges Futter nach Appetit/Wert (Wunsch zuerst), sobald die Ausruestung fertig ist.
        local settled=not ctx.equipment_settled or ctx.equipment_settled()
        if cfg.feed_surplus and not self.surplus_off and not self.nonwish_off and settled and ctx.food and ctx.bars then
            -- Ein Wunsch, der schon einmal "Pfui" war, zaehlt nicht als Wunsch (bleibt aber normales Futter).
            local skip=nil
            if wants>0 and self.tried[wants] then skip={[wants]=true} end
            local pick,why,total=M.choose_food(o,ctx.food,ctx.bars,cfg,skip,ctx.protected)
            if not pick and why=='hold' and self.hold_total~=total then
                self.hold_total=total
                emit('capsule_hold',string.format('meter=%d;planned=%d;craving=%d',cap.meter or -1,total,cap.craving or -1))
            end
            if pick then
                local pslot=M.slot_of(r,pick.id)
                if pslot then
                    allowed_item=pick.id
                    local name=names and names[pick.id] or tostring(pick.id)
                    emit('capsule_feed_start',string.format('item=%d;name=%s;slot=%d;meter=%d;craving=%d;tier=%d;value=%d;predicted=%d;wish=%d;reason=%s',
                        pick.id,name,pslot,cap.meter or -1,cap.craving or -1,pick.tier,pick.value,pick.bars,pick.wish and 1 or 0,
                        pick.reason or (pick.wish and 'wish' or 'any')))
                    self.nonwish_try=not pick.wish
                    local b,a=feed(cap,pslot,pick.id)
                    self.nonwish_try=false
                    if not close() then fail('capsule_close_failed') end
                    self.fed=self.fed+1
                    local gained=a and b and ((a.form or 0)>(b.form or 0) and 32 or (a.meter or 0)-(b.meter or 0)) or -1
                    if pick.wish and a and a.wants==b.wants then self.tried[pick.id]=true end
                    -- Plausibilitaet der Futterregel im DE-Spiel: bleibt die Leiste trotz Vorhersage
                    -- mehrfach stehen, nur noch Wunsch-Fuettern wie bisher.
                    if pick.bars>0 and gained==0 then
                        self.mismatch=(self.mismatch or 0)+1
                        if self.mismatch>=cfg.max_value_mismatch then self.surplus_off=true end
                    end
                    self.last=string.format('%s verfuettert (+%d, erwartet %d)',name,gained,pick.bars)
                    emit('capsule_fed',string.format('item=%d;name=%s;surplus=1;wish=%d;predicted=%d;gained=%d;meter=%d>%d;craving=%d>%d;wants=%d>%d;form=%d>%d;surplus_off=%d',
                        pick.id,name,pick.wish and 1 or 0,pick.bars,gained,b.meter or -1,a and a.meter or -1,
                        b.craving or -1,a and a.craving or -1,b.wants,a and a.wants or -1,b.form or -1,a and a.form or -1,
                        self.surplus_off and 1 or 0))
                    return 'fed',pick.id
                end
            end
        end
        local slot=wants>0 and not cfg.keep[wants] and not cfg.supplies[wants] and not self.tried[wants]
            and not (ctx.protected and ctx.protected(wants)) and M.slot_of(r,wants) or nil
        if not slot then
            if not close() then fail('capsule_close_failed') end
            return 'peeked',wants
        end
        allowed_item=wants
        local name=names and names[wants] or tostring(wants)
        emit('capsule_feed_start',string.format('item=%d;name=%s;slot=%d;meter=%d',wants,name,slot,cap.meter or -1))
        local b,a=feed(cap,slot)
        if not close() then fail('capsule_close_failed') end
        local liked=a and a.wants~=b.wants
        if not liked then self.tried[wants]=true end
        self.fed=self.fed+1
        self.last=string.format('%s verfuettert (%s)',name,liked and 'gemocht' or 'Pfui')
        emit('capsule_fed',string.format('item=%d;name=%s;liked=%d;meter=%d>%d;wants=%d>%d;form=%d>%d',
            wants,name,liked and 1 or 0,b.meter or -1,a and a.meter or -1,b.wants,a and a.wants or -1,
            b.stored_form or -1,a and a.stored_form or -1))
        return 'fed',wants
    end
    -- 27.11. [Nutzer]: Kapselmonster wechseln. X, KAPSEL, A, "Weiter", A -> Auswahl (Avor..Gordo von links
    -- nach rechts = id 0..6 [Nutzer; DE-Log: Fran=5, Avor=0]; Cursor startet auf dem aktiven), Links/Rechts,
    -- A bestaetigt, B zurueck, B Karte. Erfolg nur, wenn 7E:11A3 danach die Ziel-id ist.
    function self.switch(target)
        local o=ctx.observe()
        if o.battle or not field(o) then return 'skipped','not_field' end
        origin,epoch,frames,allowed_item=o,ctx.epoch(),0,nil
        local ok,res=pcall(function()
            local before=r(0x11A3)
            if before==target then return 'already' end
            open_menu('switch')
            -- Auswahlbild: warten, bis das Futter/Weiter/Name-Raster weg ist.
            wait(function() local m=menu();return not (m.cursor==6 and m.columns==3 and m.rows==1) end,'capsule_switch_screen_missing')
            idle(cfg.menu_settle)
            local m=menu()
            emit('capsule_switch_screen',string.format('cursor=%02X;grid=%dx%d;col=%d;row=%d;capsule=%d;target=%d',
                m.cursor,m.columns or -1,m.rows or -1,m.column or -1,m.row or -1,before,target))
            local key=target>before and 'Right' or 'Left'
            for _=1,math.abs(target-before) do tap(key);idle(cfg.menu_settle) end
            tap('A')
            idle(30)
            local now=r(0x11A3)
            if not close() then fail('capsule_close_failed') end
            if now~=target and r(0x11A3)~=target then fail(string.format('capsule_switch_mismatch now=%d target=%d',r(0x11A3),target)) end
            return 'switched'
        end)
        if not ok then
            pcall(close)
            emit('capsule_switch_fault',tostring(res)..';capsule='..r(0x11A3))
            return 'fault',res
        end
        emit('capsule_switched',string.format('%s;capsule=%d;target=%d',res,r(0x11A3),target))
        return res
    end
    function self.run()
        if self.disabled then return 'disabled' end
        if self.switch_target~=nil and not self.switch_done then
            local o0=ctx.observe()
            if not o0.battle and field(o0) then
                self.switch_done=true
                self.switch(self.switch_target)
            end
        end
        local o=ctx.observe()
        if o.battle or not field(o) then return 'skipped','not_field' end
        local cap=o.capsule
        if not cap or not cap.valid then return 'skipped','no_capsule' end
        local battles=ctx.battles and ctx.battles() or 0
        if self.checked_battles==battles then return 'skipped','checked' end
        -- 02.12. [DE-Laeufe 20261127-1202: 19 von 20 field_context_changed direkt nach Kampfende]: erst
        -- besuchen, wenn Position/Karte settle_frames Bilder lang gleich sind; sonst spaeter erneut.
        if (cfg.settle_frames or 0)>0 then
            local o1,st=ctx.observe(),0
            for _=1,cfg.settle_frames*4 do
                ctx.frame({})
                local o2=ctx.observe()
                if o2.battle then return 'skipped','battle' end
                if field(o2) and o2.x==o1.x and o2.y==o1.y and o2.signature==o1.signature
                    and o2.floor_raw==o1.floor_raw then st=st+1 else st=0 end
                o1=o2
                if st>=cfg.settle_frames then break end
            end
            if st<cfg.settle_frames then return 'skipped','settling' end
        end
        local names=ctx.names and ctx.names() or nil
        local ok,res,wants
        local feeds,first=0,nil
        -- Weitere Besuche nur, wenn ueberzaehliges Futter moeglich ist (sonst wie bisher einer je Kampf).
        local multi=cfg.feed_surplus and ctx.food~=nil
        repeat
            o=ctx.observe()
            if o.battle or not field(o) then break end
            origin,epoch,frames,allowed_item=o,ctx.epoch(),0,nil
            self.nonwish_try=false
            ok,res,wants=pcall(visit,names)
            if ok and res=='fed' then feeds=feeds+1;first=first or wants end
        until not ok or res~='fed' or feeds>=cfg.max_feeds or not multi or self.surplus_off or self.nonwish_off
        if feeds>0 and ok then res,wants='fed',first end
        self.checked_battles=battles
        if not ok then
            local why=tostring(res)
            local nonwish=self.nonwish_try
            self.nonwish_try=false
            -- 02.12.: nach dem Schliessen bis close_wait Bilder auf das Feld warten (vorher sofort geprueft ->
            -- nach Kampfende "nicht geschlossen" und Fuettern fuer den ganzen Lauf aus).
            local closed=pcall(close)
            if closed then
                closed=false
                for _=1,(cfg.close_wait or 0)+1 do
                    if field(ctx.observe()) then closed=true;break end
                    ctx.frame({})
                end
            end
            if nonwish and closed and not why:find('capsule_changed',1,true) then
                -- Nur Frucht/ueberzaehliges Futter betroffen: das zaehlt getrennt; Wuensche laufen weiter.
                self.nonwish_faults=(self.nonwish_faults or 0)+1
                if self.nonwish_faults>=cfg.max_nonwish_faults then self.nonwish_off=true end
                emit('capsule_fault',string.format('%s;nonwish=1;nonwish_faults=%d;nonwish_off=%d;faults=%d;disabled=0',
                    why,self.nonwish_faults,self.nonwish_off and 1 or 0,self.faults))
                self.last=(self.nonwish_off and 'Nur noch Wunsch-Fuettern: ' or 'Futter-Fehler: ')..why
                if feeds>0 then return 'fed',first end
                return 'fault',why
            end
            self.faults=self.faults+1
            if not closed or self.faults>=cfg.max_faults or why:find('capsule_changed',1,true) then self.disabled=true end
            emit('capsule_fault',string.format('%s;faults=%d;disabled=%d',why,self.faults,self.disabled and 1 or 0))
            self.last=(self.disabled and 'Fuettern aus: ' or 'Fuettern-Fehler (naechster Versuch nach dem Kampf): ')..why
            return 'fault',why
        end
        return res,wants
    end
    return self
end
return M
