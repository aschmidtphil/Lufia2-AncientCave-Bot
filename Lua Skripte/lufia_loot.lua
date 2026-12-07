-- Deterministic loot choices and one bounded chest interaction. No RAM writes.
local M={}
local function has_spell(o,id)
    for _,p in ipairs(o.party) do for _,s in ipairs(p.spells) do if s==id then return true end end end
    return false
end
local HEAL_SPELLS={0x19,0x1A,0x1B,0x1D,0x1E}
local function has_healer(o)
    for _,p in ipairs(o.party) do
        if p.hp>0 then for _,s in ipairs(p.spells) do for _,h in ipairs(HEAL_SPELLS) do if s==h then return true end end end end
    end
    return false
end
local function owned(o,id)
    if ((o.inventory or {})[id] or 0)>0 then return true end
    for _,p in ipairs(o.party or {}) do
        for _,e in ipairs(p.equipment or {}) do if e.id==id then return true end end
    end
    return false
end
-- 29.11. Prioritaetsitem? priority_once-Items nur, solange sie noch nicht im Besitz sind.
local function priority_item(o,c,v)
    if c.kind=='spell' or not (v.priority_items and v.priority_items[c.id]) then return nil end
    if v.priority_once and v.priority_once[c.id] and owned(o,c.id) then return nil end
    local until_floor=v.priority_until and v.priority_until[c.id]
    local fl=o.loot_floor or (o.floor_raw and o.floor_raw>1 and o.floor_raw-1) or nil
    if until_floor and fl and fl>until_floor then return nil end
    return v.priority_items[c.id]
end
M.priority_item=priority_item
function M.value(o,c,v)
    local value
    if c.kind=='spell' then
        value=v.spells[c.id] or v.unknown_spell
        if has_spell(o,c.id) then value=value*v.known_spell_factor end
        -- 30.11. [Video-Tafel 1-10]: erster Angriffszauber fuer die Kloetze.
        if v.attack_spells and v.first_attack_spell_bonus then
            local is_attack,known=false,false
            for _,a in ipairs(v.attack_spells) do
                if a==c.id then is_attack=true end
                if has_spell(o,a) then known=true end
            end
            if is_attack and not known then value=value+v.first_attack_spell_bonus end
        end
    else
        local auto=v.equipment_value and v.equipment_value(o,c.id)
        value=v.items[c.id] or auto or v.categories and v.categories[c.category] or v.unknown_item
        local pv=priority_item(o,c,v)
        if pv then value=math.max(value,pv) end
        if c.id==2 and (o.inventory[2] or 0)<=3 then value=value+20 end
        local injured,fallen=false,false
        for _,p in ipairs(o.party) do
            if p.valid then
                fallen=fallen or p.hp==0 or math.floor(p.status/4)%2==1
                injured=injured or p.hp>0 and p.hp/p.max_hp<0.60
            end
        end
        if c.id>=2 and c.id<=4 and injured then value=value+(v.injured_heal_bonus or 0) end
        -- 30.11. [Nutzer]: Ringe mitnehmen -> Mindestwert, auch ohne messbare Verbesserung.
        if v.early_rings and v.is_ring and v.is_ring(c.id) then value=math.max(value,v.ring_min_value or 40) end
        local hf=v.heal_item_floor and v.heal_item_floor[c.id]
        local fl=o.loot_floor or (o.floor_raw and o.floor_raw>1 and o.floor_raw-1) or nil
        if hf and fl and fl>hf.full then
            value=value*math.max(0,1-(fl-hf.full)/(hf.zero-hf.full))
        end
        local ml=v.mp_item_late
        if ml and ml.ids[c.id] and fl and fl>=ml.from then value=value*ml.factor end
        if (c.id==8 or c.id==9) and fallen then value=value+(v.fallen_revive_bonus or 0) end
    end
    return value+(c.blue and v.blue_bonus or 0)
end
-- 22.11. [Nutzer]: nach der Fruehphase (Raeummodus bis Etage 20) nur noch blaue Truhen,
-- Zauber, ausgewaehlte Verbrauchsitems (late_items: keine 30-KP-Kraftwasser) und Ausruestung,
-- die laut ROM-Bewertung jemanden verbessert (Wert ueber dem Duplikatwert).
function M.wanted_late(o,c,v)
    if c.blue or c.kind=='spell' then return true end
    if v.late_items and v.late_items[c.id] then return true end
    if priority_item(o,c,v) then return true end
    -- 27.11. [Nutzer]: Futter fuer das Kapselmonster (bringt laut ROM-Regel noch Balken).
    if c.kind~='spell' and v.capsule_food and v.capsule_food(o,c.id) then return true end
    local ev=v.equipment_value and v.equipment_value(o,c.id)
    local dup=v.equipment_valuation and v.equipment_valuation.duplicate or 2
    return ev~=nil and ev>dup
end
-- 28.11. [Nutzer] Checkliste "Ausstattung komplett": Dekarschwert, ein Heilzauber, ein Belebezauber,
-- aktives Kapselmonster auf Stufe 4. Liefert alle_erfuellt, {name=true/false,...}.
local function owns_item(o,id)
    if ((o.inventory or {})[id] or 0)>0 then return true end
    for _,p in ipairs(o.party or {}) do
        for _,e in ipairs(p.equipment or {}) do if e.id==id then return true end end
    end
    return false
end
function M.checklist(o,v)
    local c=v.checklist
    if not c then return false,{} end
    local st,all={},true
    for name,id in pairs(c.items or {}) do st[name]=owns_item(o,id);all=all and st[name] end
    for name,g in pairs(c.at_least or {}) do
        local n=0
        for _,id in ipairs(g.items or {}) do if owns_item(o,id) then n=n+1 end end
        for _,id in ipairs(g.spells or {}) do if has_spell(o,id) then n=n+1 end end
        -- 03.12. [Nutzer, Go-Modus-Blatt]: Rollen zaehlen je einmal (z. B. "Maxim 3x" - er traegt nur eine
        -- Waffe). Gruppe erfuellt: eines ihrer Items/Zauber vorhanden oder alle Items einer Kombination
        -- (verfluchte Todeswaffe + Fluchheiler = entfluchte Waffe).
        for _,grp in ipairs(g.groups or {}) do
            local ok=false
            for _,id in ipairs(grp.items or {}) do ok=ok or owns_item(o,id) end
            for _,id in ipairs(grp.spells or {}) do ok=ok or has_spell(o,id) end
            for _,combo in ipairs(grp.combos or {}) do
                local a=#combo>0
                for _,id in ipairs(combo) do a=a and owns_item(o,id) end
                ok=ok or a
            end
            if ok then n=n+1 end
        end
        st[name]=n>=(g.n or 1);all=all and st[name]
    end
    for name,ids in pairs(c.any_item or {}) do
        local ok=false
        for _,id in ipairs(ids) do ok=ok or owns_item(o,id) end
        st[name]=ok;all=all and ok
    end
    for name,ids in pairs(c.any_spell or {}) do
        local ok=false
        for _,id in ipairs(ids) do ok=ok or has_spell(o,id) end
        st[name]=ok;all=all and ok
    end
    if c.capsule_form then
        local cap=o.capsule
        st.kapsel=cap~=nil and cap.valid~=false and (cap.form or 0)>=c.capsule_form
        all=all and st.kapsel
    end
    return all and next(st)~=nil,st
end
-- 02.12. [Nutzer + DE-Etagenabzuege]: Schatzraum = Raum mit vielen Truhen (und meist vielen Gegnern).
-- 1941 Etagen: Truhen liegen verstreut (1707x groesster Haufen = 1 Truhe) oder 5-8 dicht beieinander (119x).
-- In diesen Raeumen fanden 30.11.-02.12. 16 % der Kaempfe und 6 von 18 Niederlagen statt.
-- Eine Truhe gehoert dazu, wenn mindestens min_chests Truhen (sie selbst eingeschlossen) hoechstens radius
-- Felder entfernt liegen; solche Truhen (Abstand <= radius verbunden) bilden einen Raum, Rechteck + margin.
-- Offene Truhen zaehlen mit (der Raum bleibt ein Raum, auch wenn schon etwas geoeffnet ist).
function M.treasure_rooms(chests,cfg)
    cfg=cfg or {}
    local radius,need,margin=cfg.radius or 6,cfg.min_chests or 4,cfg.margin or 3
    local pts={}
    for _,c in ipairs(chests or {}) do
        if c.valid~=false and c.x and c.y then pts[#pts+1]=c end
    end
    local function near(a,b) return math.abs(a.x-b.x)+math.abs(a.y-b.y)<=radius end
    local member={}
    for i,p in ipairs(pts) do
        local n=0
        for _,q in ipairs(pts) do if near(p,q) then n=n+1 end end
        member[i]=n>=need
    end
    local rooms,seen={}, {}
    for i=1,#pts do
        if member[i] and not seen[i] then
            local room={x1=pts[i].x,x2=pts[i].x,y1=pts[i].y,y2=pts[i].y,n=0,chests={}}
            local stack={i};seen[i]=true
            while #stack>0 do
                local k=table.remove(stack);local p=pts[k]
                room.n=room.n+1;room.chests[#room.chests+1]=p.index
                room.x1=math.min(room.x1,p.x);room.x2=math.max(room.x2,p.x)
                room.y1=math.min(room.y1,p.y);room.y2=math.max(room.y2,p.y)
                for j=1,#pts do
                    if member[j] and not seen[j] and near(p,pts[j]) then seen[j]=true;stack[#stack+1]=j end
                end
            end
            room.x1,room.x2,room.y1,room.y2=room.x1-margin,room.x2+margin,room.y1-margin,room.y2+margin
            rooms[#rooms+1]=room
        end
    end
    return rooms
end
function M.in_room(rooms,x,y)
    for _,b in ipairs(rooms or {}) do
        if x>=b.x1 and x<=b.x2 and y>=b.y1 and y<=b.y2 then return b end
    end
    return nil
end
-- 02.12. [Nutzer]: in einen Schatzraum nur fuer "wirklich Unverzichtbares" - Todeswaffe, Dekarschwert, Heilzauber,
-- Lebezauber -, und jeweils nur, solange wir noch keins davon haben (Gruppe aus der Liste in must_have).
function M.must_have(o,c,v)
    local m=v.treasure_room and v.treasure_room.must_have
    if not m then return false end
    if c.kind=='spell' then
        for _,ids in pairs(m.spells_any or {}) do
            local hit,known=false,false
            for _,id in ipairs(ids) do hit=hit or id==c.id;known=known or has_spell(o,id) end
            if hit and not known then return true end
        end
        return false
    end
    for _,ids in pairs(m.items_any or {}) do
        local hit,have=false,false
        for _,id in ipairs(ids) do hit=hit or id==c.id;have=have or owns_item(o,id) end
        if hit and not have then return true end
    end
    return false
end
function M.collection_ready(o,v)
    if v.checklist and M.checklist(o,v) then return true end
    local n=0
    for _,id in ipairs(v.required_spells or {}) do
        n=n+1;if not has_spell(o,id) then return false end
    end
    for _,id in ipairs(v.required_items or {}) do
        n=n+1
        local owned=(o.inventory[id] or 0)>0
        for _,p in ipairs(o.party) do
            for _,e in ipairs(p.equipment or {}) do owned=owned or e.id==id end
        end
        if not owned then return false end
    end
    return n>0
end
-- 28.11. Rundtour ueber Kandidaten (Start = aktuelle Position, Ende = Treppe sx,sy): naechster
-- Nachbar, dann 2-opt auf echten Wegstrecken (route.steps ab Position, steps_between dazwischen).
-- Liefert die erste Truhe und die Tourlaenge (nil, wenn Strecken fehlen).
function M.tour_first(cands,analysis,sx,sy)
    local n=#cands
    local D={}
    local function d(i,j)
        D[i]=D[i] or {}
        if D[i][j]==nil then
            local a,b=cands[i].route,j=='end' and {x=sx,y=sy} or cands[j].route
            D[i][j]=analysis.steps_between(a.x,a.y,b.x,b.y) or false
        end
        return D[i][j] or nil
    end
    local function len(order)
        local t=cands[order[1]].route.steps
        for k=2,#order do local s=d(order[k-1],order[k]);if not s then return nil end;t=t+s end
        local e=sx and d(order[#order],'end')
        if sx and not e then return nil end
        return t+(e or 0)
    end
    local left,order={},{}
    for i=1,n do left[i]=true end
    local cur=nil
    for _=1,n do
        local bi,bd
        for i in pairs(left) do
            local s=cur and d(cur,i) or cands[i].route.steps
            if s and (not bd or s<bd or s==bd and i<bi) then bi,bd=i,s end
        end
        if not bi then return nil end
        order[#order+1]=bi;left[bi]=nil;cur=bi
    end
    local best=len(order)
    if not best then return cands[order[1]],nil end
    local improved=true
    while improved do
        improved=false
        for i=1,n-1 do
            for j=i+1,n do
                local c={}
                for k=1,i-1 do c[#c+1]=order[k] end
                for k=j,i,-1 do c[#c+1]=order[k] end
                for k=j+1,n do c[#c+1]=order[k] end
                local l=len(c)
                if l and l<best then order,best,improved=c,l,true end
            end
        end
    end
    return cands[order[1]],best
end

function M.choose(o,analysis,memory,v)
    local floor=o.floor_raw..':'..o.signature
    if memory.floor~=floor then
        memory.floor=floor;memory.failed={};memory.target=nil;memory.moves=0;memory.credited={}
        memory.tour_key=nil;memory.tour=nil;memory.treasure_rooms=nil
    end
    local ranks={}
    memory.why={}
    if o.phase~='field_candidate' or not o.party_valid or not o.chests_valid or not analysis
        or not analysis.direct or analysis.x~=o.x or analysis.y~=o.y
        or analysis.signature and analysis.signature~=o.signature
        or analysis.floor_raw and analysis.floor_raw~=o.floor_raw then return nil,ranks end
    if memory.target and memory.moves>=v.max_target_moves then
        memory.failed[memory.target]=true;memory.target=nil;memory.moves=0
    end
    local hp,mx,lowest,fallen,alive=0,0,1,0,0
    for _,c in ipairs(o.party) do
        if not c.valid then memory.target=nil;return nil,ranks end
        if c.hp==0 or math.floor(c.status/4)%2==1 then fallen=fallen+1
        else
            alive=alive+1;hp=hp+c.hp;mx=mx+c.max_hp;lowest=math.min(lowest,c.hp/c.max_hp)
        end
    end
    if alive==0 or mx==0 then memory.target=nil;return nil,ranks end
    local healthy=fallen==0 and lowest>=v.min_member_fraction and hp/mx>=v.min_party_fraction
    local dungeon_floor=o.loot_floor or (o.floor_raw>1 and o.floor_raw-1 or 1)
    local collecting=dungeon_floor<=v.collect_until_floor and not M.collection_ready(o,v)
    -- 14.11. Fruehphase [Strategie]: auf den ersten Etagen fast jede Truhe; Gegner sind
    -- schwach, Erfahrung und Funde zahlen sich spaeter aus. early ueberschreibt einzelne
    -- Grenzen bis early.until_floor; der Truhenbonus faellt linear (100, 95, 90, ...).
    local early=v.early and dungeon_floor<=(v.early.until_floor or 0)
        and not M.collection_ready(o,v) and v.early or nil
    memory.mode=early and 'Fruehphase: alles mitnehmen' or collecting and 'Sammeln' or 'Zuegig absteigen'
    -- 02.12. [Nutzer] Tiefenmodus (ab deep.from_floor): jeder Kampf kann toedlich sein - nur Truhen
    -- ohne Gegner am Weg, kurze Umwege; ueberschreibt alle anderen Grenzen.
    local deep=v.deep and dungeon_floor>=(v.deep.from_floor or math.huge) and v.deep or nil
    memory.deep=deep~=nil
    local function setting(k)
        if deep and deep[k]~=nil then return deep[k] end
        if early and early[k]~=nil then return early[k] end
        return not collecting and v.later and v.later[k] or v[k]
    end
    local early_bonus=0
    if v.early and v.early.bonus_start then
        early_bonus=math.max(0,v.early.bonus_start-(v.early.bonus_step or 5)*(dungeon_floor-1))
    end
    memory.early_bonus=early_bonus
    memory.min_score=setting('min_score')
    local best
    local why_by=memory.why
    local rooms=v.treasure_room and M.treasure_rooms(o.chests,v.treasure_room) or {}
    memory.treasure_rooms=rooms
    for _,c in ipairs(o.chests) do
        local route=analysis.chests[c.index]
        local contacts=route and (route.enemies_on or route.on) or 0
        -- 15.11. Hysterese (Lauf 001421, Etage 2): Fuer das schon gewaehlte Ziel zaehlen nur
        -- Gegner auf dem Hinweg (nur bei gesunder Party, nicht im Notfall-Heilmodus). Sonst kippte die Wahl, sobald ein pendelnder Gegner den
        -- spaeteren Rueckweg zur Treppe kreuzte, und der Bot lief hin und her.
        if healthy and route and memory.target==c.index and route.enemies_on_to then contacts=route.enemies_on_to end
        local priority=c.kind=='spell' and v.priority_spells and v.priority_spells[c.id]
            and not has_spell(o,c.id)
        -- 29.11. [Nutzer]: "immer einsammeln" - Prioritaetsitems ab priority_item_min (Todeswaffen,
        -- Fluchheiler, Finisher) mit Prioritaets-Umweg/-Bonus; Kontakt erlaubt wie bei blauen Truhen.
        local pi=priority_item(o,c,v)
        local prio_item=pi~=nil and pi>=(v.priority_item_min or math.huge)
        -- 02.12. Schatzraum: nur Unverzichtbares; das dann wie ein Prioritaetsitem (Umweg, Kontakt bei guter
        -- Gesundheit erlaubt) - sonst scheiterte es an den vielen Gegnern im Raum.
        local in_treasure=#rooms>0 and c.x and M.in_room(rooms,c.x,c.y)~=nil
        local must=in_treasure and M.must_have(o,c,v)
        if must then prio_item=true end
        -- 24.11. [Nutzer]: in einer Notlage (gefallen oder unter den Gesundheitsgrenzen) sind alle Heilitems
        -- Nachschub: Kraft-Traenke 2-4, Heiltrank 8, Heilsirup 9; MP-Items 5-7, wenn jemand einen Heilzauber
        -- kennt. Vorher zaehlten nur 2-4 (und 8 nur mit Gefallenen) - Lauf 210046 liess so Heilsirup liegen.
        local battered=fallen>0 or lowest<v.min_member_fraction or hp/mx<v.min_party_fraction
        local recovery=c.kind=='item' and battered and (c.id>=2 and c.id<=4 or c.id==8 or c.id==9
            or c.id>=5 and c.id<=7 and has_healer(o))
        if priority and (fallen>0 and (c.id==0x1D or c.id==0x1E)
            or (lowest<v.min_member_fraction or hp/mx<v.min_party_fraction) and (c.id==0x19 or c.id==0x1A or c.id==0x1E)) then
            for _,caster in ipairs(o.party) do
                -- US learn mask: all ordinary party members except Guy/Dekar.
                -- Only a living, status-free caster with enough MP makes this an emergency supply goal.
                if caster.id~=2 and caster.id~=5 and caster.extended_valid and caster.hp>0
                    and caster.status==0 and caster.mp>=v.priority_spells[c.id] then recovery=true end
            end
        end
        local safe_recovery=recovery and route and route.detour and route.detour<=v.recovery_detour
            and contacts<=(v.recovery_max_contacts or 0) and route.near<=v.recovery_near_tiles
            and (route.enemies_near or 0)<=v.recovery_near_enemies
        -- 20.11. Grund je Truhe festhalten (Lauf 191152 Etage 17: blaue Truhe nach Kampf
        -- stillschweigend verworfen). Gleiche Pruefungen wie zuvor, nur einzeln benannt.
        -- Blaue Truhen [Nutzer]: Kontakt auch unter combat_party_fraction erlaubt, solange
        -- die Party gesund ist (healthy: niemand gefallen, >=50 % gesamt, >=30 % je Mitglied).
        local why
        if not c.valid then why='invalid'
        elseif c.open then why='open'
        elseif memory.failed[c.index] then why='failed'
        elseif in_treasure and not must then why='treasure_room'
        -- 29.11. [Nutzer + Community]: Etage 1..skip_until_floor nur blaue Truhen, fehlende
        -- Prioritaetszauber/-items und Notfall-Nachschub.
        elseif v.skip_until_floor and dungeon_floor<=v.skip_until_floor
            and not (c.blue or priority or recovery or priority_item(o,c,v)
                -- 30.11. [Nutzer]: auf den ersten Etagen auch Ringe mitnehmen.
                or v.early_rings and c.kind~='spell' and v.is_ring and v.is_ring(c.id)) then why='early_skip'
        elseif not route or not route.path then why='no_route'
        elseif deep and contacts>0 and not must then why='deep_enemies'
        elseif not (healthy or safe_recovery) then why='health'
        elseif not route.detour or route.detour>((priority or prio_item) and v.priority_spell_detour or setting('max_detour')) then why='detour'
        elseif contacts>setting('max_enemy_tiles') and not (prio_item and healthy) then why='enemies_on_route'
        elseif route.near>setting('max_near_tiles') then why='near_tiles'
        elseif (route.enemies_near or 0)>setting('max_near_enemies') then why='near_enemies'
        -- 25.11. [Nutzer]: in der Fruehphase (Raeummodus bis Etage 20) gilt die 70-%-Kampfregel nicht;
        -- Figuren stehen dort durch die Etagenschwelle der Heilzauber bewusst bei 50-70 %.
        elseif contacts>0 and not early and not ((c.blue or prio_item) and healthy) and not safe_recovery
            and not (hp/mx>=v.combat_party_fraction and lowest>=v.combat_member_fraction) then why='combat_health'
        elseif not (c.blue or c.kind~='spell' or not has_spell(o,c.id)) then why='known_spell'
        elseif v.late_items and not early and not M.wanted_late(o,c,v) then why='not_wanted'
        end
        why_by[c.index]=why
        if not why then
            local value=M.value(o,c,v)
            local score=value+setting('collection_bonus')+early_bonus+((priority or prio_item) and v.priority_spell_bonus or 0)-setting('detour_cost')*route.detour
                -setting('enemy_cost')*contacts-setting('near_cost')*route.near
            local choice={chest=c,route=route,value=value,score=score}
            -- 15.11.: min_value/min_score ueber setting(), damit der Raeummodus (early) sie lockern kann.
            if value>=setting('min_value') then ranks[c.index]=choice end
            if value<setting('min_value') or score<setting('min_score') then why_by[c.index]='score' end
            if value>=setting('min_value') and score>=setting('min_score') and (not best or score>best.score
                or score==best.score and c.index<best.chest.index) then best=choice end
        end
    end
    -- 28.11. Rundtour: erste Truhe einer guten Reihenfolge ueber alle zulaessigen Truhen.
    if best and v.tour and analysis.steps_between then
        local cands={}
        for index,cand in pairs(ranks) do
            if cand.score>=setting('min_score') and cand.route.steps and cand.route.x then cands[#cands+1]=cand end
        end
        table.sort(cands,function(a,b) return a.chest.index<b.chest.index end)
        -- Schluessel = noch offene, nicht aufgegebene Truhen (nicht die schwankende Filtermenge:
        -- pendelnde Gegner aendern die zulaessigen Truhen staendig -> sonst Hin und Her).
        local keys={}
        for _,c in ipairs(o.chests) do
            if c.valid and not c.open and not memory.failed[c.index] then keys[#keys+1]=c.index end
        end
        local key=table.concat(keys,',')
        -- Nur wenn ein neues Ziel noetig ist (Etagenanfang, Truhe offen/aufgegeben, Ziel unzulaessig):
        -- ein laufendes, gueltiges Ziel wird nie ueberschrieben (Pendelschutz, Lauf 001421).
        local cur=memory.target and ranks[memory.target]
        local need=not (cur and cur.score>=setting('min_score'))
        if #cands>=2 and need then
            local first,len=M.tour_first(cands,analysis,o.sx,o.sy)
            memory.tour_key=key
            if first then
                memory.tour={first=first.chest.index,length=len,n=#cands}
                if memory.target~=first.chest.index then memory.moves=0 end
                memory.target=first.chest.index
            end
        elseif #cands<2 then memory.tour_key=nil;memory.tour=nil end
    end
    local sticky=memory.target and ranks[memory.target]
    if sticky and sticky.score>=setting('min_score') then best=sticky end
    -- 14.11. Truhen am Weg: liegt eine andere zulaessige Truhe so, dass der Umweg
    -- pos -> Truhe -> Ziel hoechstens pickup_max_extra Schritte laenger ist als der
    -- direkte Weg, wird sie zuerst geoeffnet. Wiederholt angewandt ergibt das einen
    -- Rundgang statt Hin-und-her-Laufens.
    memory.pickup=nil
    if best and v.pickup_max_extra and analysis.steps_between and best.route.steps then
        local pick,pick_extra
        for index,cand in pairs(ranks) do
            local r=cand.route
            if index~=best.chest.index and cand.score>=setting('min_score') and r.steps
                and r.steps<best.route.steps then
                local between=analysis.steps_between(r.x,r.y,best.route.x,best.route.y)
                if between then
                    local extra=r.steps+between-best.route.steps
                    if extra<=v.pickup_max_extra and (not pick or extra<pick_extra
                        or extra==pick_extra and r.steps<pick.route.steps) then
                        pick,pick_extra=cand,extra
                    end
                end
            end
        end
        if pick then
            memory.pickup={index=pick.chest.index,via=best.chest.index,extra=pick_extra}
            best=pick
        end
    end
    if best then
        if memory.target~=best.chest.index then memory.moves=0 end
        memory.target=best.chest.index
    else memory.target=nil end
    return best,ranks
end

function M.open(ctx,chest)
    local origin=ctx.observe();local epoch=ctx.epoch()
    local function same(o)
        return o.signature==origin.signature and o.floor_raw==origin.floor_raw and o.map_id==origin.map_id
            and o.x==origin.x and o.y==origin.y
    end
    local function field(o)
        return o.phase=='field_candidate' and o.text_flags==0 and o.service_bank==0x83 and o.actor_flags%2==0
    end
    local function get()
        if ctx.epoch()~=epoch then error('paused',0) end
        local o=ctx.observe()
        if o.battle then error('battle',0) end
        if not same(o) then error('context_changed',0) end
        local current=o.chests[chest.index+1]
        if not current or current.raw~=chest.raw or current.x~=chest.x or current.y~=chest.y then error('chest_changed',0) end
        return o,current
    end
    local function step(pad) get();ctx.frame(pad or {});get() end
    local dx,dy=chest.x-origin.x,chest.y-origin.y
    if not field(origin) or math.abs(dx)+math.abs(dy)~=1 or origin.x==origin.sx and origin.y==origin.sy then
        return 'skipped','not_at_interaction_position'
    end
    local tile=ctx.read8(0x4000+chest.y*96+chest.x)
    if tile~=2 and tile~=3 then return 'skipped','chest_tile_not_confirmed' end
    local before=origin.inventory[chest.id] or 0
    local known=chest.kind=='spell' and has_spell(origin,chest.id)
    local ok,result=pcall(function()
        local _,current=get();if current.open then return {received=false,already_open=true} end
        local direction=dx==1 and 'Right' or dx==-1 and 'Left' or dy==1 and 'Down' or 'Up'
        -- Turn against the verified chest tile, never walk onto a guessed object.
        for _=1,12 do step({}) end -- finish the previous tile animation before turning
        for _=1,4 do step({[direction]=true}) end
        for _=1,16 do step({}) end
        if not field(get()) then error('interaction_not_ready',0) end
        for _=1,3 do step({A=true}) end
        local opened=false;local stable=0
        for _=1,360 do
            local o,c=get();opened=opened or c.open
            if opened and field(o) then stable=stable+1 else stable=0 end
            if stable>=12 then
                local received=chest.kind=='spell' and not known and has_spell(o,chest.id)
                    or chest.kind=='item' and (o.inventory[chest.id] or 0)>before
                return {received=not not received,mask=o.open_mask}
            end
            -- Normal field item notices expire by themselves; no blind A on a menu.
            step({})
        end
        error(opened and 'opened_but_field_not_ready' or 'opening_not_observed',0)
    end)
    if not ok then return tostring(result),nil end
    return 'opened',result
end
return M
