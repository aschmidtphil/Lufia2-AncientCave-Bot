-- Read-only decoders and route diagnostics. No BizHawk/UI/file dependencies.
-- US-source candidates are observations, never controller permissions.
local M = {}
M.W, M.H = 96, 84
M.DIRS = {{name='Up',dx=0,dy=-1},{name='Right',dx=1,dy=0},
          {name='Down',dx=0,dy=1},{name='Left',dx=-1,dy=0}}
local function bit(v,mask) return math.floor(v/mask)%2==1 end
local function word(r,a) return r(a)+256*r(a+1) end
local function triple(r,a) return word(r,a)+65536*r(a+2) end
local function valid(x,y) return x>=0 and x<M.W and y>=0 and y<M.H end
M.valid, M.word, M.bit = valid, word, bit

-- Factual ID/name lookup; sources and German validation limits in research notes.
-- Unknown names retain their ID rather than guessing a German translation.
M.items = {
 [0x002]={'Kraftwasser','hp'}, [0x003]={'Hi-Potion [EN]','hp'},
 [0x004]={'Ex-Potion [EN]','hp'}, [0x005]={'Magic jar [EN]','mp'},
 [0x006]={'Hi-Magic [EN]','mp'}, [0x007]={'Ex-Magic [EN]','mp'},
 [0x008]={'Regain [EN]','revive'}, [0x009]={'Miracle [EN]','revive'},
 [0x00A]={'Antidote [EN]','status'}, [0x00B]={'Awake [EN]','status'},
 [0x00C]={'Shriek [EN]','status'}, [0x00D]={'Mystery pin [EN]','status'},
 [0x02C]={'Curselifter [EN]','status'}, [0x02D]={'Providence [EN]','escape'},
 [0x037]={'Frypan / Bratpfanne*','equipment'}, [0x038]={'Knife [EN]','equipment'},
 [0x03F]={'Short sword [EN]','equipment'}, [0x041]={'Kukri [EN]','equipment'},
 [0x048]={'Bronze sword [EN]','equipment'}, [0x054]={'Dekar blade [EN]','equipment'},
 [0x0A6]={'Cloth [EN]','equipment'}, [0x0E4]={'Small shield [EN]','equipment'},
 [0x108]={'Blitzschild','equipment'}, [0x143]={'Ohrschmuck','equipment'},
}
M.spells = {
 [0]='Flash', 'Bolt','Thunder','Spark','Fireball','Firebird','Droplet','Vortex',
 'Dragon','Gale','Blizzard','Ice Valk','Perish','Destroy','Drowsy','Coma','Dread',
 'Deflect','Absorb','Fake','Trick','Confuse','Bravery','Courage','Mirror','Strong',
 'Stronger','Champion','Poison','Rally','Valor','Fry','Zap','Shield','Waken',
 'Release','Warp','Escape','Reset','Light',
}
M.character_names = {[0]='Maxim',[1]='Selan',[2]='Guy',[3]='Artea',
                     [4]='Tia',[5]='Dekar',[6]='Lexis'}
function M.item_name(id)
    return M.items[id] and M.items[id][1] or string.format('Item 0x%03X',id)
end
function M.spell_name(id)
    return M.spells[id] and (M.spells[id]..' [EN]') or string.format('Zauber 0x%02X',id)
end
function M.item_category(id)
    if id>=0x37 and id<=0xA3 then return 'weapon' end
    if id>=0xA4 and id<=0xE2 then return 'armor' end
    if id>=0xE3 and id<=0x10E then return 'shield' end
    if id>=0x10F and id<=0x142 then return 'helmet' end
    if id>=0x143 and id<=0x168 then return 'accessory' end
    return M.items[id] and M.items[id][2] or 'unknown'
end
function M.load_catalog(text)
    local count=0
    for name,code in text:gmatch('"([^"\r\n]+)"%s*:%s*ItemData%((0x%x+)') do
        local raw=tonumber(code)
        if raw>=0x8000 and raw<=0x8027 then
            M.spells[raw-0x8000]=name;count=count+1
        elseif raw>0 and raw<0x200 or raw>=0x4000 and raw<0x4200 then
            local id=raw%0x200
            if not M.items[id] then M.items[id]={name..' [EN]','unknown'} end
            count=count+1
        end
    end
    return count
end
function M.reward(raw)
    local spell=bit(raw,0x8000)
    local id=spell and raw%0x4000 or raw%0x200
    return {raw=raw,id=id,kind=spell and 'spell' or 'item',category=not spell and M.item_category(id) or 'spell',
        blue=bit(raw,0x4000),name=spell and M.spell_name(id) or M.item_name(id)}
end
M.enemy_names={[18]='Kobold',[76]='Motte',[113]='Skelettor',[167]='Lavaklotz',[168]='Azurklotz',[169]='Motzklotz'}
-- Candidate field layout from pinned US encounter loader. Never authorizes a hunt.
function M.field_encounters(r,o)
    local out={}
    if o.phase~='field_candidate' then return out end
    for slot=8,39 do
        local actor=r(0x05FA+slot)
        if r(0x0622+slot)==0 and actor>=0x50 and actor<0x70 then
            local index=actor-0x50;local ids,labels={},{};local plausible,nonzero=true,false
            for j=0,5 do
                local id=r(0x1F756+10*index+j)
                nonzero=nonzero or id~=0
                if id~=255 then
                    if id>223 then plausible=false end
                    ids[#ids+1]=id;labels[#labels+1]=M.enemy_names[id] or ('Art '..id)
                end
            end
            local x,y=r(0x06BA+slot),r(0x06E2+slot)
            if plausible and nonzero and #ids>0 and valid(x,y) then
                local core=false
                for _,id in ipairs(ids) do core=core or id>=167 and id<=170 end
                -- 29.11. [DE gemessen]: 7E:070A+Platz = Bewegungsmuster (lufia_enemy_patterns.lua).
                out[#out+1]={slot=slot,actor_id=actor,index=index,x=x,y=y,ids=ids,pattern=r(0x070A+slot),
                    names=table.concat(labels,', '),core_candidate=core,validated=false,source='US-layout'}
            end
        end
    end
    return out
end

-- Enemy records contain the localized 13-byte name copied by the game itself.
-- ASCII names and species byte +50 agree in the saved DE Kobold/Motte captures.
-- Unmapped font bytes stay visible as hex; do not guess German umlauts.
function M.record_name(r,p)
    local chars,raw={},{}
    local good=true
    for j=0,12 do
        local b=r(p+j);raw[#raw+1]=string.format('%02X',b)
        if b==0 then break end
        if b>=32 and b<=126 then chars[#chars+1]=string.char(b)
        else chars[#chars+1]=string.format('[%02X]',b);good=false end
    end
    local name=table.concat(chars):gsub('%s+$','')
    return name,good and #name>0,table.concat(raw,' ')
end

function M.decode(r)
    local o={x=r(0x06BA),y=r(0x06E2),sx=r(0x1E6AB),sy=r(0x1E6AC),
        spawn_x=r(0x1E6A9),spawn_y=r(0x1E6AA),battle=r(0x0A13)==0xFF,
        marker=r(0x0A13),text_flags=r(0x0562),service_bank=r(0x006A),
        actor_flags=r(0x0622),text_control=word(r,0x125D),notice_flags=r(0x099C),
        menu_cursor=word(r,0x14A9),menu_index=word(r,0x14B3),menu_marked=word(r,0x14AF),
        menu_record=word(r,0x0A06),menu_mode=r(0x09D1),
        menu_target_column=r(0x14DE),menu_target_row=r(0x14F0),
        map_id=word(r,0x05AC),control=r(0x11E7),result=r(0x1F8A2),
        remaining=r(0x15FE),xp_reward=triple(r,0x1605),
        floor_raw=r(0x1E696),requests=r(0x05B7),party={},inventory={},chests={},enemies={}}
    o.signature=string.format('%d,%d/%d,%d',o.sx,o.sy,o.spawn_x,o.spawn_y)
    o.window={r(0x15F3),r(0x15F4),r(0x15F5),r(0x15F6)}
    local cap_ptr=word(r,o.battle and 0x0A6C or 0x0A88)
    local cap={id=r(0x11A3),form=r(0x11A4),ptr=cap_ptr,
        level=cap_ptr==0x10DF and r(cap_ptr+0x0E) or 0,
        hp=cap_ptr==0x10DF and word(r,cap_ptr+0x11) or 0,
        max_hp=cap_ptr==0x10DF and word(r,cap_ptr+0x25) or 0}
    cap.valid=cap.id<=6 and cap.form>=1 and cap.form<=5 and cap.ptr==0x10DF
        and cap.level>=1 and cap.level<=99 and cap.max_hp>0 and cap.max_hp<=9999 and cap.hp<=cap.max_hp
    cap.battle_record=o.battle and cap.valid
    -- 22.11. Fuettern [US-Decomp wram.h, DE=US-Annahme]: 7E:11AD+2*id gewuenschtes Item (Wort,
    -- Item-ID in den unteren 9 Bit), 7E:11C2+id Futterleiste (voll bei 0x20), 7E:11A6+id Stufe.
    if cap.id<=6 then
        cap.wants=word(r,0x11AD+2*cap.id)%0x200
        cap.meter=r(0x11C2+cap.id)
        cap.stored_form=r(0x11A6+cap.id)
        -- 27.11. [US-Decomp capsule_selection_addresses.c]: 11A6+id ist der Appetit (Futterstufe 0..15),
        -- nicht die Klasse; stored_form bleibt als alter Name erhalten.
        cap.craving=cap.stored_form
    end
    o.capsule=cap -- Separate autonomous companion, never a fifth menu-controlled human.
    o.party_count=r(0x0A7A)
    o.party_valid=o.party_count>=1 and o.party_count<=4
    local used={}
    for i=0,math.min(o.party_count,4)-1 do
        local id=r(0x0A7B+i)
        local p=word(r,0x0A80+2*i)
        local good=id<=6 and p==0x0BAD+id*0xBE and not used[id]
        used[id]=true
        if not good then o.party_valid=false end
        if good then
            local c={id=id,ptr=p,name=M.character_names[id] or ('Char '..id),
                hp=word(r,p+0x11),max_hp=word(r,p+0x25),mp=word(r,p+0x13),
                max_mp=word(r,p+0x27),level=r(p+0x0E),status=r(p+0x0F),
                xp=triple(r,p+0x5F),equipment={},spells={},healing_spells={}}
            c.valid=c.max_hp>0 and c.hp<=c.max_hp and c.max_hp<=9999
            c.extended_valid=c.mp<=c.max_mp and c.max_mp<=9999 and c.level>=1 and c.level<=99
            for j=0,5 do
                local raw=word(r,p+0x66+2*j)
                c.equipment[#c.equipment+1]={raw=raw,id=raw%0x200,name=M.item_name(raw%0x200)}
            end
            for j=0,35 do
                local spell=r(p+0x96+j)
                if spell~=0xFF then
                    c.spells[#c.spells+1]=spell
                    if spell>=0x19 and spell<=0x1E or spell==0x22 then
                        c.healing_spells[#c.healing_spells+1]=spell
                    end
                    if spell>0x27 then c.extended_valid=false end
                end
            end
            o.party[#o.party+1]=c
        end
    end
    for slot=0,95 do
        local raw=word(r,0x0A8D+2*slot)
        local id,qty=raw%512,math.floor(raw/512)
        if id~=0 and qty>0 then
            o.inventory[id]=(o.inventory[id] or 0)+qty
        end
    end
    o.chest_count,o.open_mask=r(0x1E734),r(0x1E733)
    o.chests_valid=o.chest_count<=8
    if o.chests_valid then
        for i=0,o.chest_count-1 do
            local c=M.reward(word(r,0x1E746+2*i))
            c.index,c.x,c.y=i,r(0x1E736+i),r(0x1E73E+i)
            c.open=bit(o.open_mask,2^i)
            c.valid=valid(c.x,c.y)
            if not c.valid then o.chests_valid=false end
            o.chests[#o.chests+1]=c
        end
    end
    -- Battle pointers only have meaning in the battle allocation.
    o.enemy_records_valid=o.battle
    o.enemy_present,o.enemy_alive=0,0
    for i=0,(o.battle and 5 or -1) do
        local p=word(r,0x0A6E+2*i)
        if p~=0 then
            -- Broad WRAM guard; layout still needs German battle captures.
            if p<0x0BAD or p>0x1C00 then o.enemy_records_valid=false
            else
                local status=r(p+0x0F)
                local name,name_valid,name_raw=M.record_name(r,p)
                local species,encounter=r(p+0x50),r(0x1345+i)
                o.enemies[#o.enemies+1]={slot=i,ptr=p,status=status,hp=word(r,p+0x11),
                    max_hp=word(r,p+0x25),level=r(p+0x0E),
                    name=name,name_valid=name_valid,name_raw=name_raw,
                    species_id=species,species_valid=species<=223 and species==encounter,
                    encounter_id=encounter,name_source='battle_record'}
                o.enemy_present=o.enemy_present+1
                if not bit(status,4) then o.enemy_alive=o.enemy_alive+1 end
            end
        end
    end
    o.phase=M.classify(o,r)
    o.field_encounters=M.field_encounters(r,o)
    return o
end

function M.classify(o,r)
    if o.battle then
        local w=o.window
        if bit(o.text_flags,0x80) and o.result==0
            and w[1]==3 and w[2]==2 and w[3]==26 and w[4]==6 then
            return 'results_candidate'
        end
        if o.result==2 then return 'escape_candidate' end
        if bit(o.control,0x80) and o.result==1 then return 'defeat_candidate' end
        if o.enemy_records_valid and o.enemy_present>0 and o.enemy_alive==0 then
            if bit(o.control,0x80) and o.result==0 then return 'victory_candidate' end
            return 'enemies_down_candidate'
        end
        return 'battle'
    end
    if bit(o.actor_flags,1) then return 'interaction_candidate' end
    -- Menu pattern matches all existing German menu captures, but not yet all menus.
    if o.text_flags%0x40>=0x30 and o.service_bank==0x82 then return 'menu_candidate' end
    -- 06.12. Bossraum Etage 99 [DE gemessen, Monitor 20261206_202956: map_id 0xF1 statt 0xF0, floor_raw 99,
    -- service_bank 0x83, text_flags 0]: keine normale Hoehlenkarte (Kachelpruefung passt nicht) -> Feld, sobald
    -- kein Text und keine Interaktion laufen (Menues/Interaktion sind oben schon abgefangen).
    if o.map_id==0xF1 and (o.floor_raw or 0)>=99 and o.service_bank==0x83 and o.text_flags==0 and valid(o.x,o.y) then
        return 'field_candidate'
    end
    if valid(o.x,o.y) and valid(o.sx,o.sy) and (o.sx~=0 or o.sy~=0)
        and valid(o.spawn_x,o.spawn_y) and o.map_id==0xF0 and o.service_bank==0x83 then
        local v=r(0x4000+o.y*M.W+o.x)
        if v==1 or v==0x11 or v==0x21 or v==3 then return 'field_candidate' end
        -- 19.11. Kantenwandmodell: Maxim steht auch auf 30/08/18/28/38 (+ Belegungsbit 01)
        -- [DE gemessen: Session 171639, Etage 18 (31,27)=31 -> Phase unknown -> Truhenplanung aus,
        -- Pendeln Truhe/Treppe]. Nur fuer Bots, die das Kantenmodell einschalten.
        if M.edge_actor_tiles and (v==0x09 or v==0x19 or v==0x29 or v==0x31 or v==0x39) then
            return 'field_candidate'
        end
    end
    return 'unknown'
end

-- Pure graph diagnostic. edge must be the integrated bot's own directed rule.
-- BFS distances are steps, never a collision proof or damage probability.
function M.analyze_routes(o,edge,field_enemies,route_options)
    if o.phase~='field_candidate' or not o.chests_valid or not edge then return nil end
    local W,H=M.W,M.H
    local function key(x,y) return y*W+x end
    local start,goal=key(o.x,o.y),key(o.sx,o.sy)
    local cache={}
    local function allowed(x,y,nx,ny,d)
        if not valid(x,y) or not valid(nx,ny) then return false end
        local k=key(x,y)*4+d
        if cache[k]==nil then cache[k]=not not edge(x,y,nx,ny,M.DIRS[d]) end
        return cache[k]
    end
    local function exposure(x,y)
        local on,near=0,0
        for _,e in ipairs(field_enemies or {}) do
            local dist=math.abs(x-e.x)+math.abs(y-e.y)
            if dist==0 then on=1 elseif dist==1 then near=1 end
        end
        return on,near
    end
    -- Dijkstra with optional risk weights; zero weights give shortest step paths.
    -- Both directions use the same directed collision rules and stair-trigger guard.
    local function bfs(sx,sy,reverse,weights)
        local sid=key(sx,sy)
        local dist={[sid]=0};local paths={[sid]={on=0,near=0}}
        local parents,costs={}, {[sid]=0}
        local heap,serial={},0
        local function less(a,b) return a.cost<b.cost or a.cost==b.cost and a.seq<b.seq end
        local function push(x,y,cost)
            serial=serial+1
            local entry={x=x,y=y,cost=cost,seq=serial};local i=#heap+1
            while i>1 do
                local parent=math.floor(i/2)
                if not less(entry,heap[parent]) then break end
                heap[i]=heap[parent];i=parent
            end
            heap[i]=entry
        end
        local function pop()
            local first,last=heap[1],table.remove(heap)
            if #heap>0 then
                local i=1
                while 2*i<=#heap do
                    local child=2*i
                    if child<#heap and less(heap[child+1],heap[child]) then child=child+1 end
                    if not less(heap[child],last) then break end
                    heap[i]=heap[child];i=child
                end
                heap[i]=last
            end
            return first
        end
        push(sx,sy,0)
        while #heap>0 do
            local p=pop();local pk=key(p.x,p.y)
            -- Walking onto the stairs may end the floor; never plan a detour through it.
            if p.cost==costs[pk] and (reverse or pk~=goal or pk==start) then
                for i,d in ipairs(M.DIRS) do
                    local nx,ny=p.x+d.dx,p.y+d.dy
                    local ok
                    if reverse then
                        local back=(i+1)%4+1
                        ok=allowed(nx,ny,p.x,p.y,back)
                    else ok=allowed(p.x,p.y,nx,ny,i) end
                    if ok then
                        local nk=key(nx,ny)
                        local on,near=exposure(reverse and p.x or nx,reverse and p.y or ny)
                        local cost=costs[pk]+1+(weights and weights.enemy_cost or 0)*on
                            +(weights and weights.near_cost or 0)*near
                        if costs[nk]==nil or cost<costs[nk] then
                            costs[nk]=cost
                            dist[nk]=dist[pk]+1
                            parents[nk]={prev=pk,dir=i}
                            paths[nk]={on=paths[pk].on+on,near=paths[pk].near+near}
                            push(nx,ny,cost)
                        end
                    end
                end
            end
        end
        return dist,paths,parents,costs
    end
    local from,fp,parents,fc=bfs(o.x,o.y,false,route_options)
    local back,bp,backparents,bc=bfs(o.sx,o.sy,true,route_options)
    local direct=from[goal]
    if route_options then local shortest=bfs(o.x,o.y,false);direct=shortest[goal] end
    local a={direct=direct,x=o.x,y=o.y,chests={},signature=o.signature,floor_raw=o.floor_raw}
    -- 14.11. Truhen am Weg: Schrittzahl von jedem Feld zu (tx,ty), nach denselben
    -- Kantenregeln, nie ueber die Treppe. Wird nur bei Bedarf und einmal je Ziel berechnet.
    local reverse_cache={}
    function a.distance_to(tx,ty)
        local tk=key(tx,ty)
        if reverse_cache[tk] then return reverse_cache[tk] end
        local dist={[tk]=0};local queue={{tx,ty}};local head=1
        while head<=#queue do
            local p=queue[head];head=head+1
            local pk=key(p[1],p[2])
            if pk~=goal or pk==tk then
                for i,d in ipairs(M.DIRS) do
                    local nx,ny=p[1]+d.dx,p[2]+d.dy
                    local nk=key(nx,ny)
                    if dist[nk]==nil and allowed(nx,ny,p[1],p[2],(i+1)%4+1) then
                        dist[nk]=dist[pk]+1;queue[#queue+1]={nx,ny}
                    end
                end
            end
        end
        reverse_cache[tk]=dist
        return dist
    end
    -- Weg vom aktuellen Feld zu (tx,ty) aus der vorhandenen Vorwaertssuche (gleiche
    -- Gewichte wie die Truhenwege); nil, wenn das Feld nicht erreicht wurde.
    function a.path_to(tx,ty)
        if not valid(tx,ty) then return nil end
        local k=key(tx,ty)
        if from[k]==nil then return nil end
        local path={}
        while k~=start do
            local p=parents[k];if not p then return nil end
            table.insert(path,1,M.DIRS[p.dir]);k=p.prev
        end
        return path
    end
    function a.steps_between(fx,fy,tx,ty)
        return a.distance_to(tx,ty)[key(fx,fy)]
    end
    for _,c in ipairs(o.chests) do
        local best=nil
        if not c.open and c.valid then
            for _,d in ipairs(M.DIRS) do
                local x,y=c.x+d.dx,c.y+d.dy
                local k=key(x,y)
                if valid(x,y) and k~=goal and from[k] and back[k] then
                    local total=from[k]+back[k]
                    local cost=fc[k]+bc[k]
                    local risk=fp[k].on+bp[k].on
                    local near=fp[k].near+bp[k].near
                    if not best or cost<best.cost or cost==best.cost and risk<best.on then
                        best={steps=from[k],total=total,
                            detour=a.direct and total-a.direct or nil,
                            on=risk,near=near,x=x,y=y,cost=cost}
                    end
                end
            end
        end
        if best then
            local k=key(best.x,best.y);local path={}
            while k~=start do
                local p=parents[k];if not p then path=nil;break end
                table.insert(path,1,M.DIRS[p.dir]);k=p.prev
            end
            best.path=path
            local contacts,nearby={},{}
            local function count_at(k)
                local x,y=k%W,math.floor(k/W)
                for i,e in ipairs(field_enemies or {}) do
                    local distance=math.abs(x-e.x)+math.abs(y-e.y)
                    if distance==0 then contacts[i]=true elseif distance==1 then nearby[i]=true end
                end
            end
            k=key(best.x,best.y)
            while k~=start and parents[k] do count_at(k);k=parents[k].prev end
            -- 15.11.: Gegner nur auf dem Hinweg getrennt zaehlen; der Rueckweg zur Treppe
            -- wird ohnehin neu geplant und Gegner bewegen sich bis dahin.
            best.enemies_on_to=0
            for _ in pairs(contacts) do best.enemies_on_to=best.enemies_on_to+1 end
            k=key(best.x,best.y)
            while k~=goal and backparents[k] do k=backparents[k].prev;count_at(k) end
            best.enemies_on,best.enemies_near=0,0
            for _ in pairs(contacts) do best.enemies_on=best.enemies_on+1 end
            for _ in pairs(nearby) do best.enemies_near=best.enemies_near+1 end
        end
        a.chests[c.index]=best
    end
    return a
end

function M.supply_advice(o)
    if not o.party_valid then return 'Party-Zuordnung unklar; keine Empfehlung.' end
    local low,dead=0,0
    for _,c in ipairs(o.party) do
        if not c.valid then return 'KP unplausibel; keine Empfehlung.' end
        if c.hp==0 then dead=dead+1 elseif c.hp/c.max_hp<0.5 then low=low+1 end
    end
    if dead>0 then return 'Kritisch: '..dead..' Charakter(e) ohne KP.' end
    if low>0 then return low..' Charakter(e) unter 50% KP; Heilung pruefen.' end
    return 'Alle gelesenen Charaktere mindestens bei halben KP.'
end

-- Post-contact observations only. This cannot locate a still-hidden healing tile.
function M.field_changes(before,after)
    local out={gains={},opened={}}
    if not before or before.phase~='field_candidate' or after.phase~='field_candidate'
        or before.signature~=after.signature or before.floor_raw~=after.floor_raw then return out end
    if before.chests_valid and after.chests_valid then
        for _,c in ipairs(after.chests) do
            local old=before.chests[c.index+1]
            if old and not old.open and c.open and old.x==c.x and old.y==c.y and old.raw==c.raw then
                out.opened[#out.opened+1]=c.index
            end
        end
    end
    if not before.party_valid or not after.party_valid or #before.party~=#after.party then return out end
    local old={};for _,c in ipairs(before.party) do old[c.id]=c end
    local hp,mp=false,false
    for _,c in ipairs(after.party) do
        local p=old[c.id]
        if not p or not p.valid or not c.valid or p.max_hp~=c.max_hp or p.max_mp~=c.max_mp
            or p.level~=c.level then return {gains={},opened=out.opened} end
        if c.hp>p.hp or c.mp>p.mp then
            out.gains[#out.gains+1]={name=c.name,hp_before=p.hp,hp_after=c.hp,
                mp_before=p.mp,mp_after=c.mp}
            hp=hp or c.hp>p.hp;mp=mp or c.mp>p.mp
        end
    end
    out.hp_recovery=hp and bit(after.requests,2)
    out.mp_recovery=mp and bit(after.requests,4)
    return out
end
return M
