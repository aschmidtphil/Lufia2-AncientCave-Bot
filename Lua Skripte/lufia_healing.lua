-- Field healing: pure policy + bounded, observed menu actions. Never writes WRAM.
-- HP/inventory verified in DE captures. Menu stages are US-source candidates;
-- target cursor 0A / 2x2 is also present in DE before/after-healing captures.
local M={}
local function word(r,a) return r(a)+256*r(a+1) end
local function down(c) return c.hp==0 or math.floor(c.status/4)%2==1 end
local resource_names={[2]='Kraftwasser',[3]='Hi-Potion [EN]',[4]='Ex-Potion [EN]',[8]='Regain [EN]',
    [5]='Magic jar [EN]',[6]='Hi-Magic [EN]',[7]='Ex-Magic [EN]',[9]='Miracle [EN]',
    [0x11]='Life potion [EN]',[0x12]='Spell potion [EN]',[0x13]='Power potion [EN]',
    [0x14]='Speed potion [EN]',[0x15]='Mind potion [EN]',[0x16]='Brave [EN]',
    [0x0A]='Gegengift',[0x2C]='Fluchheiler'} -- 0x0A: US Antidote; DE-Name wird vor Aktivierung aus der ROM geprueft
-- Item modes. Regain/Miracle revive (item texts: Regain 100 KP, Miracle 999 KP+MP,
-- community lists; DE: Regain measured, Miracle not yet). MP items: wiki nominal
-- values ~8/45/97 MP, not measured in DE; used only to pick the smallest sufficient one.
local modes={[2]='hp',[3]='hp',[4]='hp',[8]='revive',[9]='revive',[5]='mp',[6]='mp',[7]='mp',
    [0x11]='stat',[0x12]='stat',[0x13]='stat',[0x14]='stat',[0x15]='stat',[0x16]='stat',[0x0A]='cure',
    [0x2C]='curse'}
-- 17.11. Gift = Statusbit 0 (Wert 01) [LEdit-RAM-Karte, DE-ROM laut Autor; von uns noch ungemessen].
local function poisoned(c) return not down(c) and c.status%2==1 end
M.poisoned=poisoned
-- 26.11. [Nutzer]: Fluchheiler (0x2C) loest den Fluch, sobald eine Figur ein verfluchtes Teil traegt.
-- Verflucht = ROM-Itemrecord Byte 0 Bit 3 [DE-ROM offline gelesen: 12 Teile, je verflucht N und
-- normal N+1 mit gleichem Namen]. Menueweg wie ein Trank (nur Figur waehlen) = Annahme des Nutzers,
-- im DE-Spiel noch ungeprueft; jede Abweichung endet als sauberer Fehler mit geschlossenem Menue.
M.CURSED_DEFAULT={[69]=true,[76]=true,[86]=true,[88]=true,[92]=true,[125]=true,[146]=true,[162]=true,
    [210]=true,[267]=true,[381]=true,[462]=true}
local function cursed_ids(c,set)
    local t={}
    for _,e in ipairs(c.equipment or {}) do if set[e.id] then t[#t+1]=e.id end end
    return t
end
M.cursed_ids=cursed_ids
-- 29.11. Todesschwert 0x045, Todesrute 0x07D, Hackebeil 0x092 (DE-ROM-Namen, ROM-Fluchbit gesetzt).
M.KEEP_CURSED_DEFAULT={[0x045]=true,[0x07D]=true,[0x092]=true}
-- 01.12. [Nutzer]: Fluchheiler aufbewahren und erst auf Etage 99 (vor dem Endgegner) nutzen, damit Maxim/Artea
-- ihre Todeswaffe gegen die beste Waffe tauschen koennen. Bis dahin bleiben so viele Fluchheiler im Beutel,
-- wie Figuren eine Todeswaffe tragen (andere Flueche nur mit Ueberschuss).
M.RELEASE_DEADLY_FROM_FLOOR=99
-- 13.11. Permanente Stat-Items (IDs aus der ROM; Wirkung laut Itemtexten, DE nicht gemessen).
-- Strategie (Nutzerwunsch): immer dieselbe Figur. Koerper/KP -> Dekar(5), Geist/MP -> Artea(3),
-- danach Ersatz in dieser Reihenfolge. Charakter-IDs wie im Monitor.
M.STAT_TARGETS={[0x11]={5,0,3,1},[0x13]={5,0,3,1},[0x14]={5,0,3,1},[0x16]={5,0,3,1},
    [0x12]={3,0,5,1},[0x15]={3,0,5,1}}
M.MP_NOMINAL={[5]=8,[6]=45,[7]=97}
M.MP_ORDER={5,6,7}
-- US spell records (also used by lufia_field_spells): field healing / revival costs.
-- 19.11.: Helfer (0x1D) heilt als Rueckfall (lufia_field_spells rally_heal) -> zaehlt als Heilzauber.
M.HEAL_SPELLS={[0x19]=3,[0x1A]=8,[0x1B]=16,[0x1D]=10,[0x1E]=30}
M.REVIVE_SPELLS={[0x1D]=10,[0x1E]=30}
-- 24.11. [Nutzer]: Ohne Heilzauber in der Gruppe KP-Traenke schon unter 90 % (Gruppe) bzw. fuer jedes
-- Mitglied unter 90 %, solange mindestens no_spell_min_stock KP-Traenke (2-4) da sind. Anlass: Laeufe
-- 22./23.11. ohne Heilzauber starben mit 30-66 % KP an Gegnern auf dem Weg (Etage 15/20/21).
local HEAL_SPELLS={0x19,0x1A,0x1B,0x1D,0x1E}
local HEAL_SPELL_MP={[0x19]=3,[0x1A]=8,[0x1B]=16,[0x1D]=10,[0x1E]=30} -- DE-ROM-Zaubertabelle
-- Opt-in (nil = aus), damit aeltere Bot-Fassungen unveraendert bleiben; v1.7.9 setzt 0.90.
-- 24.11. [Nutzer]: Heilsirup (9) auch zum Heilen einer lebenden Figur unter heal_critical_below, wenn
-- kein KP-Trank (2-4) und kein bezahlbarer Heilzauber da ist (Lauf 210046: Maxim 3 Etagen mit 7/108 KP,
-- Heilsirup im Beutel). Heiltrank (8) bleibt zum Beleben. Opt-in (nil = aus); v1.7.9 setzt 0.25.
-- 25.11. [Nutzer]: min_missing = Ziel nur, wenn ihm mindestens so viele KP fehlen (Kraftwasser: 30, sonst
-- verpufft der Trank fuer 5-10 KP auf den ersten Etagen). Kritische Figuren (< critical_threshold)
-- bleiben Ziel. Opt-in (nil = aus); v1.7.9 setzt es nur fuer Kraftwasser.
local defaults={no_spell_threshold=nil,no_spell_min_stock=3,heal_critical_below=nil,min_missing=nil,
    party_threshold=0.60,critical_threshold=0.35,target_fraction=0.75,
    press_frames=3,release_frames=24,wait_frames=300,stable_frames=8,settle_frames=60,max_uses=40,max_seek=96,item_id=2,
    -- 19.11. [Nutzer]: MP-Items freizuegig nutzen (MP heilen viel effizienter als Traenke), aber
    -- nicht verschwenden: Heiler unter mp_refill_below auffuellen, nur mit einem Item, das nicht
    -- mehr herstellt als fehlt (Mengen MP_NOMINAL [Web, DE ungemessen]).
    mp_proactive=true,mp_refill_below=0.60}
M.defaults=defaults -- Tests koennen Einzelregeln abschalten
function M.config(options)
    local cfg={};for k,v in pairs(defaults) do cfg[k]=v end
    for k,v in pairs(options or {}) do cfg[k]=v end
    assert(cfg.party_threshold>0 and cfg.party_threshold<=cfg.target_fraction and cfg.target_fraction<=1)
    assert(cfg.critical_threshold>0 and cfg.critical_threshold<=cfg.target_fraction)
    assert(resource_names[cfg.item_id],'unsupported field recovery item')
    cfg.mode=modes[cfg.item_id]
    cfg.revive=cfg.mode=='revive'
    return cfg
end
local function knows(c,id)
    for _,s in ipairs(c.spells or {}) do if s==id then return true end end
    return false
end
-- Smallest MP item whose nominal value covers the deficit, else the largest in stock.
function M.choose_mp_item(inventory,deficit)
    local largest
    for _,id in ipairs(M.MP_ORDER) do
        if (inventory[id] or 0)>0 then
            if M.MP_NOMINAL[id]>=deficit then return id end
            largest=id
        end
    end
    return largest
end
-- MP refill target: a living, status-free member who knows a spell of the requested
-- set but cannot pay any of them now. Lowest MP fraction first.
-- Groesstes vorraetiges MP-Item, das hoechstens das Defizit auffuellt (keine Verschwendung).
function M.choose_mp_refill(inventory,deficit)
    local best
    for _,id in ipairs(M.MP_ORDER) do
        if (inventory[id] or 0)>0 and M.MP_NOMINAL[id]<=deficit then best=id end
    end
    return best
end
local function proactive_plan(o,cfg,p)
    for i,c in ipairs(o.party) do
        if not c.valid or not c.extended_valid then p.reason='invalid_party';p.targets={};return p end
        if not down(c) and c.status==0 and c.max_mp>0 and c.mp/c.max_mp<cfg.mp_refill_below then
            local healer=false
            for id in pairs(M.HEAL_SPELLS) do if knows(c,id) then healer=true end end
            if healer then
                p.targets[#p.targets+1]={index=i-1,id=c.id,name=c.name,hp=c.hp,max_hp=c.max_hp,
                    mp=c.mp,max_mp=c.max_mp,fraction=c.mp/c.max_mp}
            end
        end
    end
    table.sort(p.targets,function(a,b)
        if a.fraction==b.fraction then return a.index<b.index end
        return a.fraction<b.fraction
    end)
    for k,t in ipairs(p.targets) do
        local chosen=M.choose_mp_refill(o.inventory,t.max_mp-t.mp)
        if chosen then
            if chosen~=cfg.item_id then p.reason='other_mp_item_preferred';p.targets={};return p end
            -- dieser Heiler zuerst (falls ein schwaecherer Heiler kein passendes Item hatte)
            table.remove(p.targets,k);table.insert(p.targets,1,t)
            p.needed=true;p.reason='mp_refill_proactive';return p
        end
    end
    p.targets={};p.reason='no_mp_refill_needed'
    return p
end
local function mp_plan(o,cfg,p)
    local reason=cfg.mp_trigger and cfg.mp_trigger(o)
    if reason~='healing' and reason~='revival' then
        if cfg.mp_proactive then return proactive_plan(o,cfg,p) end
        p.reason='spells_affordable';return p
    end
    local set=reason=='revival' and M.REVIVE_SPELLS or M.HEAL_SPELLS
    for i,c in ipairs(o.party) do
        if not c.valid or not c.extended_valid then p.reason='invalid_party';p.targets={};return p end
        if not down(c) and c.status==0 and c.max_mp>c.mp then
            local cheapest
            for id,cost in pairs(set) do
                if knows(c,id) and cost<=c.max_mp and (not cheapest or cost<cheapest) then cheapest=cost end
            end
            if cheapest and c.mp<cheapest then
                p.targets[#p.targets+1]={index=i-1,id=c.id,name=c.name,hp=c.hp,max_hp=c.max_hp,
                    mp=c.mp,max_mp=c.max_mp,fraction=c.mp/c.max_mp}
            end
        end
    end
    table.sort(p.targets,function(a,b)
        if a.fraction==b.fraction then return a.index<b.index end
        return a.fraction<b.fraction
    end)
    if #p.targets==0 then p.reason='no_mp_target';return p end
    local t=p.targets[1]
    local chosen=M.choose_mp_item(o.inventory,t.max_mp-t.mp)
    if not chosen then p.reason='no_mp_item';return p end
    if chosen~=cfg.item_id then p.reason='other_mp_item_preferred';p.targets={};return p end
    p.needed=true;p.reason='caster_out_of_mp_'..reason
    return p
end
function M.plan(o,options)
    local cfg=M.config(options)
    local p={needed=false,hp=0,max_hp=0,stock=o.inventory[cfg.item_id] or 0,targets={},reason='healthy',item_id=cfg.item_id}
    if not o.party_valid or #o.party==0 then p.reason='invalid_party';return p end
    if cfg.mode=='mp' then
        if p.stock==0 then p.reason='no_recovery_item';return p end
        return mp_plan(o,cfg,p)
    end
    if cfg.mode=='cure' then
        for i,c in ipairs(o.party) do
            if not c.valid then p.reason='invalid_party';p.targets={};return p end
            if poisoned(c) then p.targets[#p.targets+1]={index=i-1,id=c.id,name=c.name,hp=c.hp,max_hp=c.max_hp} end
        end
        if #p.targets==0 then return p end
        if p.stock==0 then p.reason='no_recovery_item';return p end
        p.needed=true;p.reason='poisoned_member';return p
    end
    if cfg.mode=='curse' then
        local set=cfg.cursed or M.CURSED_DEFAULT
        -- 29.11. [Nutzer + Community]: Todeswaffen wirken nur verflucht; wer eine traegt, bekommt keinen
        -- Fluchheiler (er hebt den Fluch aller Teile der Figur auf).
        local keep=cfg.keep_cursed or M.KEEP_CURSED_DEFAULT
        -- 07.12. [Nutzer: 99 = Bossetage; DE Lauf 091723: RAM 99 schon auf der normalen Etage 98]: Spiel-Etage =
        -- RAM-1, im Bossraum (Karte F1) 99 -> Todeswaffen erst im Bossraum entfluchen.
        local floor=o.floor_raw and o.floor_raw>1 and (o.map_id==0xF1 and o.floor_raw or o.floor_raw-1) or nil
        local release=floor~=nil and floor>=(cfg.release_deadly_from_floor or M.RELEASE_DEADLY_FROM_FLOOR)
        local reserve=0
        if release then keep={} else
            for _,c in ipairs(o.party) do if c.valid and #cursed_ids(c,M.KEEP_CURSED_DEFAULT)>0 then reserve=reserve+1 end end
        end
        for i,c in ipairs(o.party) do
            if not c.valid then p.reason='invalid_party';p.targets={};return p end
            if not down(c) and #cursed_ids(c,set)>0 and #cursed_ids(c,keep)==0 then
                p.targets[#p.targets+1]={index=i-1,id=c.id,name=c.name,hp=c.hp,max_hp=c.max_hp}
            end
        end
        if #p.targets==0 then p.reason='no_cursed_item';return p end
        if p.stock==0 then p.reason='no_recovery_item';return p end
        if p.stock<=reserve then p.reason='reserved_for_boss';p.targets={};return p end
        p.needed=true;p.reason=release and 'boss_release' or 'cursed_equipment';return p
    end
    if cfg.mode=='stat' then
        if p.stock==0 then p.reason='no_recovery_item';return p end
        for _,cid in ipairs(cfg.stat_targets or M.STAT_TARGETS[cfg.item_id]) do
            for i,c in ipairs(o.party) do
                if c.id==cid and c.valid and not down(c) and c.status==0 then
                    p.targets={{index=i-1,id=c.id,name=c.name,hp=c.hp,max_hp=c.max_hp}}
                    p.needed=true;p.reason='stat_item';return p
                end
            end
        end
        p.reason='no_stat_target';return p
    end
    -- Heilsirup als Heilung: nur ohne Gefallene (sonst normales Beleben), ohne KP-Trank und ohne
    -- bezahlbaren Heilzauber; Ziel ist die schwaechste lebende Figur unter heal_critical_below.
    if cfg.revive and cfg.item_id==9 and cfg.heal_critical_below then
        local fallen,low,low_i=false,nil,nil
        local spell_ok=false
        for i,c in ipairs(o.party) do
            if not c.valid then p.reason='invalid_party';return p end
            if down(c) then fallen=true
            else
                local f=c.max_hp>0 and c.hp/c.max_hp or 1
                if f<cfg.heal_critical_below and (not low or f<low) then low,low_i=f,i end
                if c.status==0 then
                    for id,mp in pairs(HEAL_SPELL_MP) do if knows(c,id) and c.mp>=mp then spell_ok=true end end
                end
            end
        end
        local potions=(o.inventory[2] or 0)+(o.inventory[3] or 0)+(o.inventory[4] or 0)
        if not fallen and low_i and potions==0 and not spell_ok then
            local c=o.party[low_i]
            for _,cc in ipairs(o.party) do p.hp=p.hp+cc.hp;p.max_hp=p.max_hp+cc.max_hp end
            p.fraction=p.hp/p.max_hp
            p.targets={{index=low_i-1,id=c.id,name=c.name,hp=c.hp,max_hp=c.max_hp,fraction=low,living=true}}
            if p.stock==0 then p.reason='no_recovery_item';return p end
            p.needed=true;p.reason='miracle_heal_critical';return p
        end
    end
    -- 05.12. [Nutzer, Serie 5 Lauf 9: Maxim/Artea ohne MP, 11 Heilsirup im Beutel]: Heilsirup fuellt auch MP auf.
    -- Nur ohne Gefallene, ohne andere MP-Items, mit mindestens miracle_mp_min_stock Heilsirupen (Reserve zum
    -- Beleben bleibt); Ziel ist der Heilkundige mit dem kleinsten MP-Anteil unter miracle_mp_below.
    if cfg.revive and cfg.item_id==9 and cfg.miracle_mp_below and p.stock>=(cfg.miracle_mp_min_stock or 4) then
        local fallen,low,low_i=false,nil,nil
        for i,c in ipairs(o.party) do
            if not c.valid then p.reason='invalid_party';return p end
            if down(c) then fallen=true
            elseif c.status==0 and c.max_mp>0 then
                local healer=false
                for id in pairs(HEAL_SPELL_MP) do if knows(c,id) then healer=true end end
                local f=c.mp/c.max_mp
                if healer and f<cfg.miracle_mp_below and (not low or f<low) then low,low_i=f,i end
            end
        end
        local mp_items=(o.inventory[5] or 0)+(o.inventory[6] or 0)+(o.inventory[7] or 0)
        if not fallen and low_i and mp_items==0 then
            local c=o.party[low_i]
            for _,cc in ipairs(o.party) do p.hp=p.hp+cc.hp;p.max_hp=p.max_hp+cc.max_hp end
            p.fraction=p.hp/p.max_hp
            p.targets={{index=low_i-1,id=c.id,name=c.name,hp=c.hp,max_hp=c.max_hp,fraction=low,living=true}}
            p.needed=true;p.reason='miracle_mp_refill';return p
        end
    end
    -- Miracle is kept while a cheaper revival item is in stock.
    for _,id in ipairs(cfg.defer_to or {}) do
        if (o.inventory[id] or 0)>0 then p.reason='deferred_to_'..id;return p end
    end
    local critical=false
    local threshold,target=cfg.party_threshold,cfg.target_fraction
    if cfg.mode=='hp' and cfg.no_spell_threshold then
        local healer=false
        for _,c in ipairs(o.party) do
            if not down(c) then for _,id in ipairs(HEAL_SPELLS) do if knows(c,id) then healer=true end end end
        end
        local stock=(o.inventory[2] or 0)+(o.inventory[3] or 0)+(o.inventory[4] or 0)
        if not healer and stock>=cfg.no_spell_min_stock then
            threshold=math.max(threshold,cfg.no_spell_threshold)
            target=math.max(target,cfg.no_spell_threshold)
            p.no_spell=true
        end
    end
    for i,c in ipairs(o.party) do
        if not c.valid then p.reason='invalid_party';return p end
        p.hp=p.hp+c.hp;p.max_hp=p.max_hp+c.max_hp
        if cfg.revive and down(c) then
            p.targets[#p.targets+1]={index=i-1,id=c.id,name=c.name,hp=c.hp,max_hp=c.max_hp,fraction=0}
        elseif not cfg.revive and not down(c) then
            if c.hp/c.max_hp<cfg.critical_threshold then critical=true end
            local worth=not cfg.min_missing or c.max_hp-c.hp>=cfg.min_missing
                or c.hp/c.max_hp<cfg.critical_threshold
            if c.hp/c.max_hp<target and worth then
                p.targets[#p.targets+1]={index=i-1,id=c.id,name=c.name,hp=c.hp,max_hp=c.max_hp,
                    fraction=c.hp/c.max_hp}
            end
        end
    end
    p.fraction=p.hp/p.max_hp
    table.sort(p.targets,function(a,b)
        if a.fraction==b.fraction then return a.index<b.index end
        return a.fraction<b.fraction
    end)
    if #p.targets==0 then return p end
    if p.stock==0 then p.reason=cfg.item_id==2 and 'no_kraftwasser' or 'no_recovery_item';return p end
    if cfg.revive then p.needed=true;p.reason='fallen_member';return p end
    if p.fraction<threshold or critical or p.no_spell then
        p.needed=true;p.reason=critical and 'critical_member' or p.no_spell and 'no_heal_spell_below_90'
            or 'party_below_threshold'
    end
    return p
end
function M.menu(r)
    local cursor=word(r,0x14A9)
    local slot=cursor-5
    local m={cursor=cursor,index=word(r,0x14B3),marked=word(r,0x14AF),
        mode=r(0x09D1),record_id=word(r,0x0A06)%512,selection_mode=r(0x14BF),
        top=word(r,0x14B5),column=-1,row=-1,columns=0,rows=0}
    if slot>=0 and slot<=5 then
        m.column=r(0x14D9+slot);m.row=r(0x14EB+slot)
        m.columns=r(0x14F1+slot);m.rows=r(0x14F7+slot)
        if m.columns>0 and m.rows>0 and m.column<m.columns and m.row<m.rows then
            m.selection_index=m.column+m.columns*m.row
        end
    end
    return m
end
-- Bag USE list only: 1 column x 6 visible rows over all 96 inventory slots.
-- Returns nil instead of guessing when cursor, grid or overflow differ.
M.LIST_ROWS=96;M.LIST_VISIBLE=6
function M.list_position(r)
    local m=M.menu(r)
    if m.cursor~=9 or m.columns~=1 or m.rows~=M.LIST_VISIBLE or m.column~=0 then return nil end
    if m.row<0 or m.row>=M.LIST_VISIBLE then return nil end
    local overflow=word(r,0x14B7)
    if overflow~=M.LIST_ROWS-M.LIST_VISIBLE then return nil end
    if m.top<0 or m.top>overflow then return nil end
    return {absolute=m.top+m.row,top=m.top,row=m.row,overflow=overflow}
end

-- ctx: observe(), read8(), frame(buttons), epoch(), emit(kind,details).
-- frame belongs exclusively to the bot, so navigation cannot run concurrently.
function M.new(ctx,options)
    local cfg=M.config(options)
    local self={active=false,used=0,last='Noch keine Anwendung: '..resource_names[cfg.item_id],
        disabled=false,settings=cfg,name=resource_names[cfg.item_id],revival_allowed={}}
    local epoch,origin,initial_party,owned
    local function emit(k,s)
        if cfg.revive then k=k:gsub('^heal_','revive_') end
        if cfg.mode=='mp' then k=k:gsub('^heal_','mp_') end
        if cfg.mode=='stat' then k=k:gsub('^heal_','stat_') end
        if cfg.mode=='cure' then k=k:gsub('^heal_','cure_') end
        if cfg.mode=='curse' then k=k:gsub('^heal_','curse_') end
        if ctx.emit then ctx.emit(k,s..';item='..cfg.item_id) end
    end
    local function fail(reason) error(reason,0) end
    local function observe()
        local o=ctx.observe()
        if ctx.epoch()~=epoch then fail('manual_takeover') end
        if o.battle then fail('battle_interrupted') end
        if o.signature~=origin.signature or o.floor_raw~=origin.floor_raw or o.map_id~=origin.map_id
            or o.x~=origin.x or o.y~=origin.y then fail('field_context_changed') end
        if not o.party_valid or #o.party~=#initial_party then fail('party_changed') end
        for i,c in ipairs(o.party) do
            local initial=initial_party[i]
            local expected_status=c.status==initial.status
                or cfg.revive and self.revival_allowed[c.id] and initial.hp==0
                    and math.floor(initial.status/4)%2==1 and c.status==initial.status-4 and c.hp>0
                or cfg.mode=='cure' and initial.status%2==1 and c.status==initial.status-1
            local max_ok=c.max_hp==initial.max_hp
                or cfg.mode=='stat' and c.id==self.stat_target and c.max_hp>initial.max_hp
            if not c.valid or c.id~=initial.id or c.ptr~=initial.ptr or not max_ok
                or not expected_status then fail('party_changed') end
        end
        return o
    end
    local function step(buttons)
        observe();ctx.frame(buttons or {});observe()
    end
    local function idle(n) for _=1,n do step({}) end end
    local function tap(button)
        local m=M.menu(ctx.read8)
        emit('heal_input',string.format('%s;cursor=%02X;index=%d;marked=%d;col=%d;row=%d;mode=%d;record=%03X;top=%d;overflow=%d',
            button,m.cursor,m.index,m.marked,m.column,m.row,m.mode,m.record_id,m.top,word(ctx.read8,0x14B7)))
        for _=1,cfg.press_frames do step({[button]=true}) end
        idle(cfg.release_frames)
    end
    local function is_field(o)
        return o.phase=='field_candidate' and o.text_flags==0 and o.service_bank==0x83
            and o.actor_flags%2==0
    end
    local function is_menu(o) return o.service_bank==0x82 and o.text_flags==0x30 end
    local function stage(cursor,columns,rows)
        local o=observe();local m=M.menu(ctx.read8)
        return is_menu(o) and m.cursor==cursor and m.columns==columns and m.rows==rows
            and m.column>=0 and m.column<columns and m.row>=0 and m.row<rows
    end
    local function wait_for(predicate,reason)
        local streak=0
        for _=1,cfg.wait_frames do
            if predicate() then streak=streak+1 else streak=0 end
            if streak>=cfg.stable_frames then return end
            step({})
        end
        local m=M.menu(ctx.read8)
        fail(reason..string.format(' cursor=%02X grid=%dx%d col=%d row=%d mode=%02X record=%03X',
            m.cursor,m.columns,m.rows,m.column,m.row,m.mode,m.record_id))
    end
    local function grid(cursor,columns,rows,x,y)
        for _=1,columns+rows do
            if not stage(cursor,columns,rows) then fail('unexpected_grid') end
            local m=M.menu(ctx.read8)
            if m.column==x and m.row==y then return end
            local before=m.column..':'..m.row
            tap(m.column~=x and (m.column<x and 'Right' or 'Left') or (m.row<y and 'Down' or 'Up'))
            wait_for(function()
                local now=M.menu(ctx.read8)
                return stage(cursor,columns,rows) and now.column..':'..now.row~=before
            end,'cursor_did_not_move')
        end
        fail('grid_limit')
    end
    local function target_ready()
        local m=M.menu(ctx.read8)
        return stage(10,2,2) and m.mode==0 and m.selection_mode==2 and m.record_id==cfg.item_id
    end
    local function close_menu()
        for _=1,7 do
            local o=observe()
            if is_field(o) then idle(12);return is_field(observe()) end
            if not is_menu(o) then
                wait_for(function() local n=observe();return is_field(n) or is_menu(n) end,'close_transition')
            else
                tap('B');idle(cfg.settle_frames)
            end
        end
        return is_field(observe())
    end
    local function select_resource()
        -- DE traces can already be in the target grid after a remembered selection.
        if target_ready() then
            local marked=M.menu(ctx.read8).marked
            if marked<=190 and marked%2==0 and word(ctx.read8,0x0A8D+marked)%512==cfg.item_id then return end
            fail('unverified_existing_target')
        end
        wait_for(function() return stage(9,1,6) end,'item_list_not_ready')
        local desired
        for slot=0,95 do
            local raw=word(ctx.read8,0x0A8D+2*slot)
            if raw%512==cfg.item_id and math.floor(raw/512)>0 then desired=slot;break end
        end
        if not desired then fail('recovery_item_missing') end
        local function clean_list()
            local m=M.menu(ctx.read8)
            if m.mode~=0 or ctx.read8(0x14DB)~=0 or m.marked~=0xFF then fail('not_clean_use_list') end
        end
        -- Navigate without marking: absolute row = list top + visible row.
        -- DE: list geometry 1x6 with overflow 90 (96 rows); Regain run 185603
        -- showed visible row r -> slot top+r. 14B5 as top row is US-source based,
        -- so the single mark below is still compared before any confirmation.
        for _=1,cfg.max_seek+1 do
            clean_list()
            local now=M.list_position(ctx.read8)
            if not now then fail('list_position_unknown') end
            if now.absolute==desired then break end
            local direction=now.absolute<desired and 'Down' or 'Up'
            tap(direction)
            wait_for(function()
                local n=M.list_position(ctx.read8)
                return stage(9,1,6) and n and n.absolute~=now.absolute
            end,'list_cursor_did_not_move')
            local moved=M.list_position(ctx.read8)
            if moved.absolute~=now.absolute+(direction=='Down' and 1 or -1) then fail('list_step_mismatch') end
        end
        local here=M.list_position(ctx.read8)
        if not here or here.absolute~=desired then fail('inventory_seek_limit') end
        clean_list()
        -- One A marks only the computed slot; the second A opens its use.
        tap('A')
        wait_for(function() return stage(9,1,6) and M.menu(ctx.read8).marked~=0xFF end,'item_not_marked')
        local m=M.menu(ctx.read8)
        if m.marked~=2*desired then fail(string.format('marked_slot_mismatch marked=%d expected=%d',m.marked,2*desired)) end
        local raw=word(ctx.read8,0x0A8D+m.marked)
        if raw%512~=cfg.item_id or math.floor(raw/512)==0 then fail('marked_item_mismatch') end
        local after=M.list_position(ctx.read8)
        if not after or after.absolute~=desired then fail('list_moved_while_marking') end
        tap('A')
        wait_for(target_ready,'recovery_target_not_ready')
    end
    local function record_bytes(ptr)
        local t={}
        for k=0,0xBD do t[k]=ctx.read8(ptr+k) end
        return t
    end
    local function verify_stat(before,after,index,raw_before)
        if (before.inventory[cfg.item_id] or 0)-(after.inventory[cfg.item_id] or 0)~=1 then fail('wrong_item_consumption') end
        for id,qty in pairs(before.inventory) do
            if id~=cfg.item_id and after.inventory[id]~=qty then fail('other_inventory_changed') end
        end
        for id,qty in pairs(after.inventory) do
            if id~=cfg.item_id and before.inventory[id]~=qty then fail('other_inventory_changed') end
        end
        local changed={}
        for i,c in ipairs(after.party) do
            local b=before.party[i]
            if c.status~=b.status or c.level~=b.level or c.xp~=b.xp then fail('unexpected_party_change') end
            if i~=index+1 then
                if c.hp~=b.hp or c.mp~=b.mp or c.max_hp~=b.max_hp or c.max_mp~=b.max_mp then fail('wrong_character_changed') end
            else
                local now=record_bytes(c.ptr)
                for k=0,0xBD do
                    if now[k]~=raw_before[k] then changed[#changed+1]=string.format('%02X:%d>%d',k,raw_before[k],now[k]) end
                end
            end
        end
        if #changed==0 then fail('no_stat_change_observed') end
        return table.concat(changed,'|')
    end
    local function equip_key(c)
        local t={}
        for _,e in ipairs(c.equipment or {}) do t[#t+1]=e.id end
        return table.concat(t,',')
    end
    local function verify_curse(before,after,index)
        if (before.inventory[cfg.item_id] or 0)-(after.inventory[cfg.item_id] or 0)~=1 then fail('wrong_item_consumption') end
        local set=cfg.cursed or M.CURSED_DEFAULT
        for i,c in ipairs(after.party) do
            local b=before.party[i]
            if c.hp~=b.hp or c.mp~=b.mp or c.status~=b.status or c.max_hp~=b.max_hp or c.max_mp~=b.max_mp
                or c.level~=b.level then fail('unexpected_party_change') end
            if i==index+1 then
                if #cursed_ids(c,set)>=#cursed_ids(b,set) then fail('curse_not_lifted') end
            elseif equip_key(c)~=equip_key(b) then fail('wrong_character_changed') end
        end
        return equip_key(before.party[index+1])..'>'..equip_key(after.party[index+1])
    end
    local function verify_use(before,after,index)
        if (before.inventory[cfg.item_id] or 0)-(after.inventory[cfg.item_id] or 0)~=1 then fail('wrong_item_consumption') end
        for id,qty in pairs(before.inventory) do
            if id~=cfg.item_id and after.inventory[id]~=qty then fail('other_inventory_changed') end
        end
        for id,qty in pairs(after.inventory) do
            if id~=cfg.item_id and before.inventory[id]~=qty then fail('other_inventory_changed') end
        end
        for i,c in ipairs(after.party) do
            local b=before.party[i]
            local target=i==index+1
            if target and cfg.mode=='mp' then
                if c.mp<=b.mp then fail('no_target_mp_recovery') end
                if c.hp~=b.hp or c.status~=b.status then fail('unexpected_party_change') end
            elseif target and cfg.mode=='cure' then
                if not (b.status%2==1 and c.status==b.status-1) then fail('poison_not_cured') end
                if c.hp<b.hp then fail('unexpected_party_change') end
            elseif target then
                -- 06.12. [Serie ab 58]: Heilsirup als MP-Auffuellung trifft Ziele mit vollen KP -> nur MP steigen.
                local miracle_mp=cfg.revive and cfg.item_id==9 and self.living_target and c.mp>b.mp
                if c.hp<=b.hp and not miracle_mp then fail('no_target_healing') end
                if cfg.revive and not self.living_target and (not down(b) or down(c)) then fail('revival_not_observed') end
                if self.living_target and (down(b) or down(c)) then fail('unexpected_party_change') end
            elseif c.hp~=b.hp or c.status~=b.status then fail('wrong_character_healed') end
            -- Only an MP item, or Miracle (999 KP+MP per item text), may raise target MP.
            local mp_allowed=target and (cfg.mode=='mp' or cfg.item_id==9 and c.mp>=b.mp)
            if not mp_allowed and c.mp~=b.mp then fail('unexpected_party_change') end
            if c.max_mp~=b.max_mp or c.level~=b.level or c.xp~=b.xp then fail('unexpected_party_change') end
        end
    end
    local function effect_seen(before,after,index)
        if (after.inventory[cfg.item_id] or 0)>=(before.inventory[cfg.item_id] or 0) then return false end
        if cfg.mode=='stat' or cfg.mode=='curse' then return true end
        local a,b=after.party[index+1],before.party[index+1]
        if cfg.mode=='mp' then return a.mp>b.mp end
        if cfg.mode=='cure' then return a.status%2==0 end
        -- 06.12. [Serie ab 58, alle 10 Laeufe gestoppt]: Heilsirup zum MP-Auffuellen trifft Ziele mit vollen KP;
        -- dort steigen nur die MP. Weniger Heilsirup im Beutel bleibt Pflicht (erste Zeile).
        if cfg.revive and cfg.item_id==9 then return a.hp>b.hp or a.mp>b.mp end
        return a.hp>b.hp
    end
    function self.run()
        if self.disabled then return 'disabled' end
        local o=ctx.observe();local plan=M.plan(o,cfg)
        if not plan.needed then return 'skipped',plan.reason end
        if not is_field(o) or o.x==o.sx and o.y==o.sy then return 'skipped','field_not_ready' end
        epoch=ctx.epoch();origin=o;initial_party=o.party;owned=false
        self.active=true;self.used=0;self.revival_allowed={}
        local ok,err=pcall(function()
            emit('heal_start',string.format('%s;party=%d/%d;stock=%d',plan.reason,plan.hp,plan.max_hp,plan.stock))
            self.last='Heilmenue oeffnen';owned=true
            tap('X');wait_for(function() return stage(5,2,4) end,'main_menu_not_ready')
            grid(5,2,4,0,0) -- Tasche; cursor may have been remembered elsewhere.
            tap('A')
            -- DE failure recordings prove that Tasche may immediately activate
            -- cursor 09. Do not wait exclusively for the optional command cursor 07.
            wait_for(function()
                return stage(7,3,1) and M.menu(ctx.read8).mode==0
                    or stage(9,1,6) and M.menu(ctx.read8).mode==0 or target_ready()
            end,'bag_not_ready')
            if stage(7,3,1) then
                grid(7,3,1,0,0) -- NUTZ; never confirm SORT or WEG.
                tap('A')
            end
            select_resource()
            while self.used<cfg.max_uses do
                o=observe();local remaining=M.plan(o,cfg)
                if (o.inventory[cfg.item_id] or 0)==0 or #remaining.targets==0 then break end
                wait_for(target_ready,'target_selection_lost')
                local target=remaining.targets[1]
                grid(10,2,2,target.index%2,math.floor(target.index/2))
                if not target_ready() or M.menu(ctx.read8).selection_index~=target.index then fail('target_index_mismatch') end
                local before=observe()
                local raw_before=record_bytes(before.party[target.index+1].ptr)
                self.stat_target=cfg.mode=='stat' and target.id or nil
                local verb=cfg.mode=='curse' and 'Fluch loesen' or cfg.mode=='cure' and 'Gegengift' or cfg.mode=='stat' and 'Stat-Item' or cfg.revive and 'Wiederbelebung' or cfg.mode=='mp' and 'MP' or 'Heilung'
                self.last=string.format('%s: %s mit %s (%d/%d KP, %d MP)',verb,
                    target.name,self.name,target.hp,target.max_hp,before.party[target.index+1].mp)
                emit('heal_target',string.format('id=%d;index=%d;hp=%d/%d;mp=%d/%d',target.id,target.index,target.hp,target.max_hp,
                    before.party[target.index+1].mp,before.party[target.index+1].max_mp))
                self.living_target=target.living or nil
                if cfg.revive and not target.living then self.revival_allowed[target.id]=true end
                tap('A')
                wait_for(function() return effect_seen(before,observe(),target.index) end,'heal_effect_not_observed')
                idle(cfg.settle_frames)
                local after=observe()
                local stat_bytes
                if cfg.mode=='stat' then stat_bytes=verify_stat(before,after,target.index,raw_before)
                elseif cfg.mode=='curse' then stat_bytes=verify_curse(before,after,target.index)
                else verify_use(before,after,target.index) end
                self.used=self.used+1
                local b,a=before.party[target.index+1],after.party[target.index+1]
                emit('heal_use',string.format('id=%d;hp=%d>%d;mp=%d>%d;stock=%d>%d%s',target.id,
                    b.hp,a.hp,b.mp,a.mp,before.inventory[cfg.item_id],after.inventory[cfg.item_id] or 0,
                    stat_bytes and (';bytes='..stat_bytes) or ''))
            end
            -- One MP refill per run is intended; the spell controller acts next.
            if cfg.mode~='mp' and cfg.mode~='stat' and cfg.mode~='curse' and self.used>=cfg.max_uses and #M.plan(observe(),cfg).targets>0 and (observe().inventory[cfg.item_id] or 0)>0 then fail('heal_use_limit') end
            if not close_menu() then fail('field_return_not_observed') end
            self.last=(cfg.revive and 'Wiederbelebung' or cfg.mode=='mp' and 'MP-Auffuellung' or 'Heilung')..' beendet: '..self.used..' '..self.name
            emit('heal_end','used='..self.used)
        end)
        self.active=false
        if not ok then
            self.disabled=true;self.last='Heilung gestoppt: '..tostring(err)
            emit('heal_fault',tostring(err))
            -- Only B on an owned, unchanged menu. Never continue after a takeover.
            if owned and ctx.epoch()==epoch then pcall(close_menu) end
            return 'fault',tostring(err)
        end
        return cfg.revive and 'revived' or cfg.mode=='mp' and 'restored' or cfg.mode=='stat' and 'boosted'
            or cfg.mode=='cure' and 'cured' or cfg.mode=='curse' and 'uncursed' or 'healed',self.used
    end
    return self
end
return M
