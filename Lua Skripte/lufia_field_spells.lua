-- Field spells, experimental US menu protocol with read-only DE state checks.
-- No battle inputs and no WRAM writes. One selected character per cast.
local M={}
-- prior = Startschaetzung der Heilmenge [Hypothese aus DE-Laeufen bis 15.11.: Strong
-- Maxim 42-58, Artea 65-171; Staerker 58-221]. Ab der ersten Messung im Lauf gilt die Messung.
M.spells={[0x19]={name='Strong',mp=3,prior=40},[0x1A]={name='Stronger',mp=8,prior=110},
    -- Helfer/Rally: belebt mit 100 KP [DE gemessen 19.11., 6x hp=0>100 fuer 10 MP]; heilt Lebende
    -- ~100 einzeln, auf alle ~25 je Ziel [Nutzer 19.11.]. Nur Rueckfall, wenn nichts Effizienteres geht.
    [0x1B]={name='Champion',mp=16,prior=250},[0x1D]={name='Rally',mp=10,prior=100},[0x1E]={name='Valor',mp=30,prior=80},
    -- 18.11. Serum: ID 0x1C aus der US-Tabelle (einziger Entgiftungszauber dort; bisher stimmten alle
    -- 6 im DE-Lauf belegten Zauber-IDs mit US ueberein) [Annahme bis Gegenbeleg]; 2 MP laut Nutzer.
    -- Wirkt laut Spielbeschreibung nur mit gewisser Chance -> begrenzte Wiederholung.
    [0x1C]={name='Serum',mp=2}}
local function poisoned(c) return not (c.hp==0 or math.floor(c.status/4)%2==1) and c.status%2==1 end
M.poisoned=poisoned
local function word(r,a) return r(a)+256*r(a+1) end
local function down(c) return c.hp==0 or math.floor(c.status/4)%2==1 end
local function knows(c,id)
    for _,s in ipairs(c.spells) do if s==id then return true end end
    return false
end
local defaults={party_threshold=0.60,critical_threshold=0.35,target_fraction=0.75,
    rally_reserve=10,press_frames=3,release_frames=24,wait_frames=300,
    stable_frames=8,settle_frames=60,max_uses=40,max_seek=40,
    -- 22.11. [Nutzer + DE Lauf 191756]: Teilgruppen ueber R (alle) + B (abwaehlen) + A auf Markiertem;
    -- A auf ein unmarkiertes Ziel wirkt sofort einzeln. "Auf alle" nur ab group_min_targets lohnenden
    -- Zielen [Nutzer: nur die Verletzten heilen]; zwei/drei Verletzte -> Teilgruppe oder einzeln.
    skip_above=0.95,min_use=0.5,group=true,group_ratio=0.5,subset=true,group_min_targets=3,cure=true,cure_tries=3,
    rally_heal=true,
    -- 20.11. [Nutzer]: Helfer auch beim Auffuellen (mit vollen KP in Kaempfe), aber nur, wenn kein
    -- anderer Heilzauber bezahlbar ist. Die Belebungsreserve (rally_reserve) bleibt. Abschaltbar.
    rally_top_off=true,
    -- 22.11. [Nutzer]: Kampfreserve fuer eine Gruppenheilung (Staerker 8, sonst Strong 3, sonst
    -- Champion 16), aber erst, wenn keine MP-Items (5-7) mehr da sind - vorher die aufbrauchen.
    -- Mit der Belebungsreserve nicht addiert: es gilt die groessere (ein gemeinsamer MP-Topf).
    battle_reserve=true,
    -- 27.11. [Nutzer]: Champion heilt einzeln 999 - auf niedrigen Etagen Verschwendung. Champion immer
    -- auf alle (einzeln nur im Notfall, wenn "auf alle" nicht geht: Gefallene/Status). Beim Nachheilen
    -- (top_off) nur, wenn der Gruppe zusammen mindestens champion_topoff_min der Max-KP fehlen oder
    -- ein Lebender unter champion_topoff_member steht.
    champion_all=true,champion_topoff_min=0.25,champion_topoff_member=0.60}
local function config(options)
    local c={};for k,v in pairs(defaults) do c[k]=v end
    for k,v in pairs(options or {}) do c[k]=v end
    assert(c.party_threshold>0 and c.party_threshold<=c.target_fraction and c.target_fraction<=1)
    assert(c.critical_threshold>0 and c.critical_threshold<=c.target_fraction and c.rally_reserve>=0)
    return c
end
-- Erwartete Heilung eines Zaubers durch diese Figur (gemessen im Lauf, sonst prior).
function M.heal_estimate(amounts,caster_id,spell)
    local t=amounts and amounts[caster_id]
    local v=t and t[spell]
    if v then return v.hp,v.exact end
    return M.spells[spell].prior or 0,nil
end
-- Heilung je Ziel bei n Zielen (Schluessel spell+0x100*n; n=nil: alter Schluessel spell+0x100).
-- Ohne Messung [Hypothese]: Anteil min(1, group_ratio*4/n) vom Einzelwert -> n=4: 0.5 (DE-Puffer
-- 128 vorher, 64 je Ziel nach Staerker auf alle; Nutzer "jeder 64"), n=2: 1.0, n=3: 0.67
-- (Nutzer 17.11.: weniger Ziele = mehr Heilung je Ziel; genaue Teilung DE ungemessen).
-- Valor: voller Einzelwert je Ziel (Nutzer 17.11.: "heilt eh 500 auf alle").
function M.group_estimate(amounts,caster_id,spell,ratio,n)
    local t=amounts and amounts[caster_id]
    local v=t and t[spell+0x100*(n or 1)]
    if v then return v.hp,v.exact end
    -- Helfer teilt die Menge auf die Ziele auf [Nutzer: 100 einzeln, 25 je Ziel bei vier].
    local share=spell==0x1E and 1 or spell==0x1D and 1/(n or 4) or math.min(1,(ratio or 0.5)*4/(n or 4))
    return math.floor(M.heal_estimate(amounts,caster_id,spell)*share),nil
end
-- Nur Gift (Bit 0) [LEdit-RAM-Karte, DE-ROM laut Autor; von uns ungemessen] blockiert Gruppenheilung nicht.
local function group_status_ok(c) return c.status==0 or c.status==1 end
-- Messung eintragen. Ungekappt (Ziel nicht voll) = genauer Wert; gekappt = nur Untergrenze,
-- senkt also nie die bisherige Schaetzung (floor). Fehler bis 15.11. abends korrigiert.
function M.learn(amounts,caster_id,key,gained,capped,floor)
    if not amounts or not gained or gained<=0 then return end
    local t=amounts[caster_id] or {};amounts[caster_id]=t
    local v=t[key]
    if not capped then t[key]={hp=gained,exact=true}
    elseif not v then t[key]={hp=math.max(gained,floor or 0),exact=false}
    elseif gained>v.hp then t[key]={hp=gained,exact=false} end
end
function M.plan(o,options)
    local cfg=config(options)
    if not o.party_valid or #o.party==0 then return nil,'invalid_party' end
    local hp,mx,critical=0,0,false
    local fallen,injured,wounded={},{},{}
    -- 15.11. [Strategie]: top_off = ab einer Etage jede lohnende Wunde schliessen, ohne Valor;
    -- die Rally-Reserve bleibt bestehen.
    local target=cfg.top_off and 1 or cfg.target_fraction
    for i,c in ipairs(o.party) do
        if not c.valid or not c.extended_valid then return nil,'invalid_party' end
        hp=hp+c.hp;mx=mx+c.max_hp
        if down(c) then fallen[#fallen+1]={index=i-1,id=c.id}
        else
            critical=critical or c.hp/c.max_hp<cfg.critical_threshold
            local t={index=i-1,id=c.id,fraction=c.hp/c.max_hp,deficit=c.max_hp-c.hp}
            if c.hp<c.max_hp*target then injured[#injured+1]=t end
            if t.deficit>0 then wounded[#wounded+1]=t end
        end
    end
    table.sort(injured,function(a,b)
        if a.fraction==b.fraction then return a.index<b.index end
        return a.fraction<b.fraction
    end)
    local mp_items=0
    for _,id in ipairs({5,6,7}) do mp_items=mp_items+((o.inventory or {})[id] or 0) end
    local function reserve_for(c,revive)
        if revive or critical then return 0 end
        local rally=knows(c,0x1D) and cfg.rally_reserve or 0
        local fight=0
        if cfg.battle_reserve and mp_items==0 then
            fight=knows(c,0x1A) and 8 or knows(c,0x19) and 3 or knows(c,0x1B) and 16 or 0
        end
        return math.max(rally,fight)
    end
    local function available(ids,target,revive)
        for _,id in ipairs(ids) do
            for i,c in ipairs(o.party) do
                -- Unknown status effects are left to the item controller.
                if not down(c) and c.status==0 and knows(c,id) then
                    local reserve=reserve_for(c,revive)
                    if c.mp>=M.spells[id].mp+reserve then
                        return {spell=id,caster=i-1,target=target.index,target_id=target.id,
                            revive=revive,cost=M.spells[id].mp,name=M.spells[id].name}
                    end
                end
            end
        end
    end
    -- 15.11. Effizienteste Einzelheilung: hoechste nutzbare KP je MP (Ueberheilung zaehlt
    -- nicht), bei Gleichstand das groessere Loch. worth() filtert nicht lohnende Wunden.
    local function better(score,deficit,best)
        return not best or score>best.score+1e-9 or math.abs(score-best.score)<=1e-9 and deficit>best.deficit
    end
    local all_clean=true
    for _,c in ipairs(o.party) do if not group_status_ok(c) then all_clean=false end end
    local champ_group_ok=cfg.champion_all and cfg.group and #fallen==0 and all_clean
    local champ_topoff_ok=mx>0 and (mx-hp)/mx>=cfg.champion_topoff_min
    for _,c in ipairs(o.party) do
        if not down(c) and c.hp<c.max_hp*cfg.champion_topoff_member then champ_topoff_ok=true end
    end
    local function best_heal(targets,ids,worth,group_targets,group_ids)
        local best,wanted=nil,false
        local topping=worth~=nil
        for _,t in ipairs(targets) do
            for _,id in ipairs(ids) do
                -- Champion einzeln nur im Notfall ohne "auf alle"-Moeglichkeit.
                local skip=cfg.champion_all and id==0x1B and (champ_group_ok or topping)
                for i,c in ipairs(o.party) do
                    if not skip and not down(c) and c.status==0 and knows(c,id) then
                        local h=M.heal_estimate(cfg.amounts,c.id,id)
                        local useful=math.min(h,t.deficit)
                        if not worth or worth(t,useful,h) then
                            wanted=true
                            local cost=M.spells[id].mp
                            local reserve=reserve_for(c)
                            if c.mp>=cost+reserve then
                                local score=useful/cost
                                if better(score,t.deficit,best) then
                                    best={score=score,deficit=t.deficit,spell=id,caster=i-1,target=t.index,
                                        target_id=t.id,revive=false,cost=cost,name=M.spells[id].name,expected=h}
                                end
                            end
                        end
                    end
                end
            end
        end
        -- Mehrere Ziele [17.11.]: alle per R (DE-Menue gemessen) oder eine Teilmenge per A-Markierung
        -- (Nutzerbeschreibung, DE ungemessen; abschaltbar). Nur ohne Gefallene, mind. zwei lohnende Ziele.
        if group_targets and cfg.group and #fallen==0 and #group_targets>=1 then
            local clean=true
            for _,c in ipairs(o.party) do if not group_status_ok(c) then clean=false end end
            local sets={}
            local alive={}
            for i,c in ipairs(o.party) do alive[#alive+1]={index=i-1,id=c.id,deficit=c.max_hp-c.hp,fraction=c.hp/c.max_hp} end
            local by_index={}
            for _,t in ipairs(group_targets) do by_index[t.index]=t end
            for k,a in ipairs(alive) do if by_index[a.index] then alive[k]=by_index[a.index] end end
            sets[1]={all=true,targets=alive}
            if cfg.subset and #group_targets<#o.party then
                local m=#group_targets
                for mask=1,2^m-1 do
                    local sub={}
                    for b=0,m-1 do if math.floor(mask/2^b)%2==1 then sub[#sub+1]=group_targets[b+1] end end
                    if #sub>=2 then sets[#sets+1]={all=false,targets=sub} end
                end
            end
            for _,id in ipairs(clean and (group_ids or ids) or {}) do
                local champ=cfg.champion_all and id==0x1B
                local champ_off=champ and topping and not champ_topoff_ok
                for i,c in ipairs(o.party) do
                    if not champ_off and not down(c) and c.status==0 and knows(c,id) then
                        local cost=M.spells[id].mp
                        local reserve=reserve_for(c)
                        for _,set in ipairs(sets) do
                            local n=#set.targets
                            local h=M.group_estimate(cfg.amounts,c.id,id,cfg.group_ratio,n)
                            local useful,worthy,deficit=0,0,0
                            for _,t in ipairs(set.targets) do
                                local u=math.min(h,t.deficit)
                                useful=useful+u;deficit=deficit+t.deficit
                                if t.deficit>0 and (not worth or worth(t,u,h)) then worthy=worthy+1 end
                            end
                            local need=champ and 1 or (set.all and cfg.group_min_targets or 2)
                            if (not champ or set.all) and (champ or #group_targets>=2) and worthy>=need and h>0 then
                                wanted=true
                                local score=useful/cost
                                if c.mp>=cost+reserve and better(score,deficit,best) then
                                    local list={}
                                    for _,t in ipairs(set.targets) do list[#list+1]={index=t.index,id=t.id} end
                                    table.sort(list,function(a,b) return a.index<b.index end)
                                    best={score=score,deficit=deficit,spell=id,caster=i-1,target=list[1].index,
                                        target_id=list[1].id,revive=false,cost=cost,group=set.all,subset=not set.all and list or nil,
                                        n=n,name=M.spells[id].name..(set.all and ' auf alle' or (' auf '..n)),expected=h}
                                end
                            end
                        end
                    end
                end
            end
        end
        return best,wanted
    end
    if #fallen>0 then
        local p=available({0x1D,0x1E},fallen[1],true)
        if p then return p end
    end
    -- 18.11. Gift: Serum vor dem Heilen (Zaubernder ohne Status, Rally-Reserve nur, wenn niemand kritisch).
    if cfg.cure then
        for _,c in ipairs(o.party) do
            if cfg.cure_attempts and not poisoned(c) then cfg.cure_attempts[c.id]=nil end
        end
        for i,c in ipairs(o.party) do
            if poisoned(c) and (cfg.cure_attempts or {})[c.id] ~= nil and cfg.cure_attempts[c.id]>=cfg.cure_tries then
                -- genug Fehlversuche: dem Gegengift-Item ueberlassen
            elseif poisoned(c) then
                for j,k in ipairs(o.party) do
                    if not down(k) and k.status==0 and knows(k,0x1C) then
                        local reserve=reserve_for(k)
                        if k.mp>=M.spells[0x1C].mp+reserve then
                            return {spell=0x1C,caster=j-1,target=i-1,target_id=c.id,revive=false,cure=true,
                                cost=M.spells[0x1C].mp,name='Serum'}
                        end
                    end
                end
            end
        end
    end
    local urgent=critical or hp/mx<cfg.party_threshold
    if #injured>0 and urgent then
        -- Dringend: zuerst der Schwaechste (Anteil), Zauber nach Effizienz, Valor erlaubt.
        -- Gruppenzauber nur, wenn niemand kritisch ist (dann zaehlt das schwaechste Ziel).
        local p=best_heal({injured[1]},{0x19,0x1A,0x1B,0x1E},nil,wounded)
        -- 19.11. [Nutzer]: ohne anderen bezahlbaren Heilzauber auch mit Helfer heilen.
        if not p and cfg.rally_heal then p=best_heal({injured[1]},{0x1D},nil,wounded,{0x1D}) end
        if p then p.top_off=false;return p end
        return nil,'no_affordable_healing_spell'
    end
    if cfg.top_off and #wounded>0 then
        -- Unter skip_above immer heilen; darueber nur, wenn der Zauber zu mindestens
        -- min_use genutzt wird (2 von 300 fehlend: kein Zauber; 30 fehlend, Strong 55: ja).
        -- Valor (30 MP) beim Nachheilen nur auf mehrere Ziele, nie einzeln.
        -- 25.11. [Nutzer + Kampfdaten]: top_off_below = Etagenschwelle; eine Figur darueber gilt beim
        -- Auffuellen als fit und wird nicht per Zauber geheilt (nil = wie bisher: alles unter skip_above).
        local function worth(t,useful,h)
            if cfg.top_off_below and t.fraction>=cfg.top_off_below then return false end
            return t.fraction<cfg.skip_above or useful>=cfg.min_use*h
        end
        local p,wanted=best_heal(wounded,{0x19,0x1A,0x1B},worth,wounded,{0x19,0x1A,0x1B,0x1E})
        -- 29.11. [Nutzer, Lauf 110825: 48x Helfer, 13x Champion]: Helfer heilt ~100 einzeln (aufgeteilt auf
        -- mehrere Ziele); 2x Helfer = 20 MP, Champion 16 MP heilt alle. Ist Champion bezahlbar, beim
        -- Nachheilen keinen Helfer nehmen (lieber warten, bis sich Champion lohnt).
        local champ_affordable=false
        for _,c in ipairs(o.party) do
            if not down(c) and c.status==0 and knows(c,0x1B) and c.mp>=M.spells[0x1B].mp then champ_affordable=true end
        end
        if not p and cfg.rally_heal and cfg.rally_top_off and not champ_affordable then
            local q,w2=best_heal(wounded,{0x1D},worth,wounded,{0x1D})
            p,wanted=q,wanted or w2
        end
        if p then p.top_off=true;return p end
        if wanted then return nil,'no_affordable_healing_spell' end
    end
    return nil,#fallen>0 and 'no_affordable_revival_spell' or 'healthy'
end
-- Wofuer ein MP-Item noetig ist ('healing'/'revival') oder nil. Beim reinen Vollheilen
-- (top_off, nichts dringend) erst, wenn auch ohne Rally-Reserve niemand mehr heilen kann.
function M.mp_need(o,options)
    local p,why=M.plan(o,options)
    if p then return nil end
    if why=='no_affordable_revival_spell' then return 'revival' end
    if why~='no_affordable_healing_spell' then return nil end
    local cfg=config(options)
    if cfg.top_off then
        cfg.top_off=false
        local _,base_why=M.plan(o,cfg)
        if base_why=='no_affordable_revival_spell' then return 'revival' end
        if base_why~='no_affordable_healing_spell' then
            cfg.top_off=true;cfg.rally_reserve=0;cfg.battle_reserve=false
            if M.plan(o,cfg) then return nil end
        end
    end
    return 'healing'
end

-- ctx supplies the same observed menu decoder as lufia_healing, plus exclusive frame control.
function M.new(ctx,options)
    local cfg=config(options)
    cfg.amounts=cfg.amounts or {} -- gemessene Heilmengen je Figur und Zauber (pro Lauf)
    local self={active=false,disabled=false,used=0,name='Heilzauber',settings=cfg,last='Noch kein Zaubereinsatz'}
    local origin,epoch,allowed,frames
    local cure_allowed={}
    cfg.cure_attempts=cfg.cure_attempts or {}
    local function emit(kind,details) if ctx.emit then ctx.emit(kind,details) end end
    local function fail(reason) error(reason,0) end
    local function field(o)
        return o.phase=='field_candidate' and o.service_bank==0x83 and o.text_flags==0 and o.actor_flags%2==0
    end
    local function observe()
        if ctx.epoch()~=epoch then fail('manual_takeover') end
        local o=ctx.observe()
        if o.battle then fail('battle_interrupted') end
        if o.signature~=origin.signature or o.floor_raw~=origin.floor_raw or o.map_id~=origin.map_id
            or o.x~=origin.x or o.y~=origin.y then fail('field_context_changed') end
        if not o.party_valid or #o.party~=#origin.party then fail('party_changed') end
        for i,c in ipairs(o.party) do
            local b=origin.party[i]
            local revived=allowed[c.id] and down(b) and c.hp>0 and not down(c)
                and c.status==b.status-(math.floor(b.status/4)%2==1 and 4 or 0)
                or cure_allowed[c.id] and b.status%2==1 and c.status==b.status-1
            if not c.valid or not c.extended_valid or c.id~=b.id or c.ptr~=b.ptr or c.max_hp~=b.max_hp
                or c.status~=b.status and not revived then fail('party_changed') end
        end
        return o
    end
    local function step(pad)
        observe();frames=frames+1
        if frames>24000 then fail('spell_frame_limit') end
        ctx.frame(pad or {});observe()
    end
    local function idle(n) for _=1,n do step({}) end end
    local function menu() return ctx.menu(ctx.read8) end
    local function stage(cursor,columns,rows)
        local o=observe();local m=menu()
        return o.service_bank==0x82 and o.text_flags==0x30 and m.cursor==cursor
            and m.columns==columns and m.rows==rows and m.selection_index~=nil
    end
    local function wait(predicate,reason)
        local stable=0
        for _=1,cfg.wait_frames do
            if predicate() then stable=stable+1 else stable=0 end
            if stable>=cfg.stable_frames then return end
            step({})
        end
        local m=menu()
        fail(string.format('%s cursor=%02X grid=%dx%d col=%d row=%d mode=%d spell=%02X',
            reason,m.cursor,m.columns,m.rows,m.column,m.row,m.mode,ctx.read8(0xA0B)))
    end
    local function tap(key)
        local m=menu()
        emit('spell_input',string.format('%s;cursor=%02X;col=%d;row=%d;marked=%d',key,m.cursor,m.column,m.row,m.marked))
        for _=1,cfg.press_frames do step({[key]=true}) end
        idle(cfg.release_frames)
    end
    local function grid(cursor,columns,rows,x,y)
        for _=1,columns+rows do
            if not stage(cursor,columns,rows) then fail('spell_unexpected_grid') end
            local m=menu()
            if m.column==x and m.row==y then return end
            local previous=m.column..':'..m.row
            tap(m.column~=x and (m.column<x and 'Right' or 'Left') or (m.row<y and 'Down' or 'Up'))
            wait(function() local n=menu();return stage(cursor,columns,rows) and n.column..':'..n.row~=previous end,'spell_cursor_stalled')
        end
        fail('spell_grid_limit')
    end
    local function close()
        for _=1,9 do
            if field(observe()) then idle(12);return field(observe()) end
            local o=observe()
            if o.service_bank==0x82 and o.text_flags==0x30 then tap('B');idle(24)
            else wait(function() local n=observe();return field(n) or n.service_bank==0x82 and n.text_flags==0x30 end,'spell_close_transition') end
        end
        return field(observe())
    end
    local function caster_bound(p)
        -- 0A03 is a party-slot bitmask, not a species/character ID. The MP debit
        -- resolves its lowest set bit through the menu party pointers (81:FAF5).
        return word(ctx.read8,0x151B)==p.caster and ctx.read8(0xA03)==2^p.caster
            and ctx.read8(0xA13)<0x80 and word(ctx.read8,0x2A)==origin.party[p.caster+1].ptr+0x96
    end
    local function commands() return stage(7,2,1) or stage(7,3,1) end
    local function target_ready(p)
        local m=menu()
        return stage(10,2,2) and m.mode==2 and m.selection_mode==0x18
            and ctx.read8(0xA0B)==p.spell and caster_bound(p)
            and ctx.read8(0xB77+13)==p.cost and math.floor(ctx.read8(0xB77+9)/0x40)%2==1
    end
    local function select(p)
        idle(12);tap('X');wait(function() return stage(5,2,4) end,'spell_main_missing')
        grid(5,2,4,0,1) -- Zauber, main-menu index 2 in the US dispatcher.
        tap('A')
        wait(function()
            local m=menu()
            return m.cursor==6 and (stage(6,2,2) or stage(6,1,#origin.party) or stage(6,#origin.party,1))
        end,'spell_caster_picker_missing')
        local m=menu()
        grid(6,m.columns,m.rows,p.caster%m.columns,math.floor(p.caster/m.columns))
        if menu().selection_index~=p.caster then fail('spell_caster_index_mismatch') end
        tap('A')
        wait(function() return (commands() or stage(9,2,6)) and menu().mode==2 and caster_bound(p) end,'spell_list_missing')
        if commands() then grid(7,menu().columns,1,0,0);tap('A') end -- NUTZ only.
        wait(function() return stage(9,2,6) and caster_bound(p) end,'spell_use_list_missing')
        local desired
        local ptr=origin.party[p.caster+1].ptr+0x96
        for slot=0,35 do if ctx.read8(ptr+slot)==p.spell then desired=slot;break end end
        if not desired then fail('spell_missing_from_caster') end
        local previous
        for _=1,cfg.max_seek do
            local n=menu()
            if not stage(9,2,6) or n.mode~=2 or n.marked~=255 or ctx.read8(0x14DB)~=0 or not caster_bound(p) then fail('spell_unclean_use_list') end
            tap('A') -- First A marks a spell; it does not cast it.
            wait(function() return stage(9,2,6) and menu().marked~=255 end,'spell_not_marked')
            local marked=menu().marked
            if marked>70 or marked%2~=0 then fail('spell_invalid_slot') end
            local slot=math.floor(marked/2)
            if ctx.read8(ptr+slot)==p.spell then
                tap('A');wait(function() return target_ready(p) end,'spell_target_missing');return
            end
            if previous==marked then fail('spell_list_stalled') end
            previous=marked
            tap('B');wait(function() return stage(9,2,6) and menu().marked==255 end,'spell_unmark_failed')
            tap(slot%2~=desired%2 and (desired%2==1 and 'Right' or 'Left') or (slot<desired and 'Down' or 'Up'))
        end
        fail('spell_seek_limit')
    end
    local function verify_group(before,after,p)
        for id,qty in pairs(before.inventory) do if after.inventory[id]~=qty then fail('spell_inventory_changed') end end
        for id,qty in pairs(after.inventory) do if before.inventory[id]~=qty then fail('spell_inventory_changed') end end
        local gained=false
        for i,c in ipairs(after.party) do
            local b=before.party[i]
            if c.mp~=b.mp-(i==p.caster+1 and p.cost or 0) then fail('spell_wrong_mp_consumption') end
            if c.hp<b.hp or c.status~=b.status or down(c)~=down(b) then fail('spell_group_wrong_effect') end
            if p.subset and c.hp~=b.hp then
                local chosen=false
                for _,t in ipairs(p.subset) do if t.index==i-1 then chosen=true end end
                if not chosen then fail('spell_subset_wrong_target') end
            end
            if c.hp>b.hp then gained=true end
            if c.max_mp~=b.max_mp or c.level~=b.level or c.xp~=b.xp then fail('spell_party_changed') end
            for j,e in ipairs(c.equipment) do if e.raw~=b.equipment[j].raw then fail('spell_equipment_changed') end end
        end
        if not gained then fail('spell_effect_missing') end
    end
    local function verify(before,after,p)
        for id,qty in pairs(before.inventory) do if after.inventory[id]~=qty then fail('spell_inventory_changed') end end
        for id,qty in pairs(after.inventory) do if before.inventory[id]~=qty then fail('spell_inventory_changed') end end
        for i,c in ipairs(after.party) do
            local b=before.party[i]
            if c.mp~=b.mp-(i==p.caster+1 and p.cost or 0) then fail('spell_wrong_mp_consumption') end
            if i==p.target+1 and p.cure then
                if c.hp~=b.hp or not (c.status==b.status or c.status==b.status-1 and b.status%2==1) then fail('spell_cure_wrong_effect') end
            elseif i==p.target+1 then
                if c.hp<=b.hp or p.revive and down(c) then fail('spell_effect_missing') end
            elseif c.hp~=b.hp or c.status~=b.status then fail('spell_wrong_target') end
            if c.max_mp~=b.max_mp or c.level~=b.level or c.xp~=b.xp then fail('spell_party_changed') end
            for j,e in ipairs(c.equipment) do if e.raw~=b.equipment[j].raw then fail('spell_equipment_changed') end end
            if #c.spells~=#b.spells then fail('spell_list_changed') end
            for j,id in ipairs(c.spells) do if id~=b.spells[j] then fail('spell_list_changed') end end
        end
    end
    function self.run()
        if self.disabled then return 'disabled' end
        local o=ctx.observe();local p,reason=M.plan(o,cfg)
        if not p then return 'skipped',reason end
        if not field(o) or o.x==o.sx and o.y==o.sy then return 'skipped','field_not_ready' end
        origin,epoch,allowed,frames=o,ctx.epoch(),{},0
        self.used=0;self.active=true
        local ok,err=pcall(function()
            local selected
            -- 19.11. Nach einem Zauber auf alle/Teilauswahl bleiben die Zielmarken 0x11E4.. stehen
            -- [DE gemessen, Episode 142558/2, Etage 28: Gruppe -> Einzel = spell_targets_not_clear].
            -- Darum vor dem naechsten Zauber Menue schliessen und neu waehlen.
            local marks_dirty=false
            while p and self.used<cfg.max_uses do
                self.current=p
                if not selected or marks_dirty or selected.spell~=p.spell or selected.caster~=p.caster then
                    marks_dirty=false
                    if selected and not close() then fail('spell_field_return_missing') end
                    select(p);selected=p
                end
                wait(function() return target_ready(p) end,'spell_target_lost')
                if p.subset then
                    -- 22.11. Teilauswahl [Nutzer, DE]: A auf ein unmarkiertes Ziel wirkt sofort einzeln
                    -- (Lauf 191756 Etage 5). Darum: R markiert alle (0x11E4+Platz = 01, DE gemessen),
                    -- B waehlt jedes Nicht-Ziel ab, A auf einem markierten Ziel wirkt auf alle markierten.
                    -- Verlaesst B das Zielraster, ist noch nichts verbraucht: Teilauswahl fuer den Lauf aus.
                    for i=0,#origin.party-1 do if ctx.read8(0x11E4+i)~=0 then fail('spell_targets_not_clear') end end
                    local before=observe()
                    local cb=before.party[p.caster+1]
                    local chosen={}
                    for _,t in ipairs(p.subset) do chosen[t.index]=true end
                    tap('R')
                    wait(function()
                        if not target_ready(p) then return false end
                        for i=0,#origin.party-1 do if ctx.read8(0x11E4+i)~=1 then return false end end
                        return true
                    end,'spell_group_not_marked')
                    emit('spell_start',string.format('spell=%02X;caster=%d;target=subset;n=%d;mp=%d;top_off=%d',
                        p.spell,cb.id,#p.subset,p.cost,p.top_off and 1 or 0))
                    local left_grid=false
                    for i=0,#origin.party-1 do
                        if not chosen[i] then
                            grid(10,2,2,i%2,math.floor(i/2))
                            if not target_ready(p) or menu().selection_index~=i then fail('spell_target_index_mismatch') end
                            tap('B')
                            local ok_b=pcall(wait,function()
                                if not target_ready(p) then return false end
                                for j=0,#origin.party-1 do
                                    local want=(chosen[j] or j>i) and 1 or 0
                                    if ctx.read8(0x11E4+j)~=want then return false end
                                end
                                return true
                            end,'spell_subset_unmark_failed')
                            if not ok_b then
                                if observe().party[p.caster+1].mp<cb.mp then fail('spell_subset_cast_on_b') end
                                left_grid=true;break
                            end
                        end
                    end
                    if left_grid then
                        cfg.subset=false
                        emit('spell_subset_unsupported','b_left_target;spell='..string.format('%02X',p.spell))
                        marks_dirty=true
                        p=M.plan(observe(),cfg)
                        goto continue
                    end
                    local first=p.subset[1]
                    grid(10,2,2,first.index%2,math.floor(first.index/2))
                    if not target_ready(p) or menu().selection_index~=first.index
                        or ctx.read8(0x11E4+first.index)~=1 then fail('spell_target_index_mismatch') end
                    self.last=string.format('Heilung: %s',p.name)
                    tap('A') -- Cursor steht auf dem zuletzt markierten Ziel: zaubern.
                    wait(function()
                        local a=observe()
                        if a.party[p.caster+1].mp>=cb.mp then return false end
                        for i,c in ipairs(a.party) do if c.hp>before.party[i].hp then return true end end
                        return false
                    end,'spell_effect_not_observed')
                    idle(cfg.settle_frames)
                    local after=observe();verify_group(before,after,p)
                    self.used=self.used+1
                    local parts={}
                    for _,t in ipairs(p.subset) do
                        local b,c=before.party[t.index+1],after.party[t.index+1]
                        if c.hp>b.hp then M.learn(cfg.amounts,cb.id,p.spell+0x100*#p.subset,c.hp-b.hp,c.hp>=c.max_hp,p.expected) end
                        parts[#parts+1]=string.format('%d:%d>%d/%d',c.id,b.hp,c.hp,c.max_hp)
                    end
                    emit('heal_use',string.format('spell=%02X;caster=%d;id=subset;n=%d;mp=%d>%d;expected=%s;level=%d;int=%d;buffer=%d;targets=%s',
                        p.spell,cb.id,#p.subset,cb.mp,after.party[p.caster+1].mp,tostring(p.expected),cb.level or -1,
                        word(ctx.read8,cb.ptr+0x31),word(ctx.read8,0xA38),table.concat(parts,'|')))
                    marks_dirty=true
                    p=M.plan(after,cfg)
                    goto continue
                end
                if p.group then
                    for i=0,#origin.party-1 do if ctx.read8(0x11E4+i)~=0 then fail('spell_targets_not_clear') end end
                    local before=observe()
                    -- R markiert alle: 0x11E4+i = 01 je Partyplatz [DE, battle_learn_20261115_164027, 2x].
                    tap('R')
                    wait(function()
                        if not target_ready(p) then return false end
                        for i=0,#origin.party-1 do if ctx.read8(0x11E4+i)~=1 then return false end end
                        return true
                    end,'spell_group_not_marked')
                    self.last=string.format('Heilung: %s',p.name)
                    emit('spell_start',string.format('spell=%02X;caster=%d;target=all;mp=%d;top_off=%d;group=1',
                        p.spell,before.party[p.caster+1].id,p.cost,p.top_off and 1 or 0))
                    tap('A')
                    wait(function()
                        local a=observe()
                        if a.party[p.caster+1].mp>=before.party[p.caster+1].mp then return false end
                        for i,c in ipairs(a.party) do if c.hp>before.party[i].hp then return true end end
                        return false
                    end,'spell_effect_not_observed')
                    idle(cfg.settle_frames)
                    local after=observe();verify_group(before,after,p)
                    self.used=self.used+1
                    local cb=before.party[p.caster+1]
                    local parts={}
                    for i,c in ipairs(after.party) do
                        local b=before.party[i]
                        local capped=c.hp>=c.max_hp
                        if c.hp>b.hp then M.learn(cfg.amounts,cb.id,p.spell+0x100*(p.n or #after.party),c.hp-b.hp,capped,p.expected) end
                        parts[#parts+1]=string.format('%d:%d>%d/%d',c.id,b.hp,c.hp,c.max_hp)
                    end
                    emit('heal_use',string.format('spell=%02X;caster=%d;id=all;group=1;mp=%d>%d;expected=%s;level=%d;int=%d;buffer=%d;targets=%s',
                        p.spell,cb.id,cb.mp,after.party[p.caster+1].mp,tostring(p.expected),cb.level or -1,
                        word(ctx.read8,cb.ptr+0x31),word(ctx.read8,0xA38),table.concat(parts,'|')))
                    marks_dirty=true
                    p=M.plan(after,cfg)
                    goto continue
                end
                grid(10,2,2,p.target%2,math.floor(p.target/2))
                if not target_ready(p) or menu().selection_index~=p.target then fail('spell_target_index_mismatch') end
                for i=0,#origin.party-1 do if ctx.read8(0x11E4+i)~=0 then fail('spell_targets_not_clear') end end
                local before=observe()
                if p.revive then allowed[p.target_id]=true end
                if p.cure then cure_allowed[p.target_id]=true end
                self.last=string.format('%s: %s auf %s',p.revive and 'Wiederbelebung' or 'Heilung',p.name,before.party[p.target+1].name)
                emit('spell_start',string.format('spell=%02X;caster=%d;target=%d;mp=%d;top_off=%d',p.spell,before.party[p.caster+1].id,p.target_id,p.cost,p.top_off and 1 or 0))
                tap('A')
                wait(function()
                    local a=observe()
                    if p.cure then return a.party[p.caster+1].mp<before.party[p.caster+1].mp end
                    return a.party[p.caster+1].mp<before.party[p.caster+1].mp and a.party[p.target+1].hp>before.party[p.target+1].hp
                end,'spell_effect_not_observed')
                idle(cfg.settle_frames)
                local after=observe();verify(before,after,p)
                self.used=self.used+1
                local tb,ta,cb=before.party[p.target+1],after.party[p.target+1],before.party[p.caster+1]
                if p.cure then
                    cfg.cure_attempts[p.target_id]=(cfg.cure_attempts[p.target_id] or 0)+1
                    local cured=ta.status%2==0
                    if cured then cfg.cure_attempts[p.target_id]=nil end
                    emit('cure_use',string.format('spell=1C;caster=%d;id=%d;status=%02X>%02X;cured=%d;mp=%d>%d',
                        cb.id,p.target_id,tb.status,ta.status,cured and 1 or 0,cb.mp,after.party[p.caster+1].mp))
                    p=M.plan(after,cfg)
                    goto continue
                end
                local capped=ta.hp>=ta.max_hp
                if not p.revive then M.learn(cfg.amounts,cb.id,p.spell,ta.hp-tb.hp,capped,p.expected) end
                -- INT des Zaubernden: Datensatz +0x31 (Wort, mit Ausruestung) [DE, 3 Figuren x 7 Werte
                -- gegen Statusbildschirm, 15.11.]; fuer die Heilformel mitprotokolliert.
                emit(p.revive and 'revive_use' or 'heal_use',string.format('spell=%02X;caster=%d;id=%d;hp=%d>%d;mp=%d>%d;max=%d;capped=%d;expected=%s;level=%d;int=%d;buffer=%d',
                    p.spell,cb.id,p.target_id,tb.hp,ta.hp,cb.mp,after.party[p.caster+1].mp,
                    ta.max_hp,capped and 1 or 0,tostring(p.expected),cb.level or -1,
                    word(ctx.read8,cb.ptr+0x31),word(ctx.read8,0xA38)))
                p=M.plan(after,cfg)
                ::continue::
            end
            if p then fail('spell_use_limit') end
            if not close() then fail('spell_field_return_missing') end
            self.last='Zauberversorgung beendet: '..self.used
            emit('spell_end','used='..self.used)
        end)
        self.active=false
        -- 18.11.: Serum beruht auf der US-ID-Annahme. Scheitert es (z. B. andere Kosten im Menue),
        -- nur Serum abschalten, Menue schliessen; Heilzauber bleiben aktiv, Gegengift uebernimmt.
        if not ok and self.current and self.current.cure and ctx.epoch()==epoch
            and tostring(err)~='manual_takeover' and tostring(err)~='battle_interrupted' then
            local okc,closed=pcall(close)
            if okc and closed then
                cfg.cure=false;self.current=nil
                self.last='Serum abgeschaltet: '..tostring(err)
                emit('cure_spell_disabled',tostring(err))
                return 'skipped','serum_disabled'
            end
        end
        if not ok then
            self.disabled=true;self.last='Zauber gestoppt: '..tostring(err)
            emit('spell_fault',tostring(err))
            if ctx.epoch()==epoch then pcall(close) end
            return 'fault',tostring(err)
        end
        return 'healed',self.used
    end
    return self
end
return M
