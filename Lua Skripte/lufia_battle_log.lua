-- LUFIA II (DE) - Kampf-Recorder und Gefahrengedaechtnis (19.11.2026). Nur lesen, keine Eingaben.
--
-- Je Kampf: Gegnerarten (Kampfdatensatz +0x50, Zeiger 7E:0A6E), KP aller Figuren und Gegner
-- (Datensatz +0x11/+0x25, Status +0x0F Bit 2 = besiegt [DE gemessen fuer Figuren; fuer Gegner
-- wie im Monitor]). Aenderungen werden zu "Aktionsfenstern" gebuendelt: KP-Aenderungen, die
-- weniger als QUIET Bilder auseinanderliegen, gelten als eine Aktion.
--   Gruppe verliert KP, kein Gegner -> Gegneraktion; >=2 Figuren getroffen -> Flaechenangriff.
-- [Hypothese] Ohne Lese-Adresse fuer "wer ist dran" ist die Zuordnung einer Aktion zu einem
-- bestimmten Gegner nicht moeglich; bei gemischten Gruppen wird der Schaden nach Anzahl
-- aufgeteilt. Saubere Werte liefern Kaempfe mit nur einer Art.
--
-- Gedaechtnis (Datei, ueber Laeufe hinweg): je Art Anzahl Kaempfe, Summe "Gruppenschaden je
-- Gegner" (Anteil an Gruppen-Max-KP), Flaechenangriffe, Gegneraktionen, groesster Einzeltreffer
-- (Anteil Max-KP der Figur), Niederlagen, Etagensumme. Nur lokale Daten, nie veroeffentlichen.
local M={VERSION=1}
local function word(r,a) return r(a)+256*r(a+1) end
local function dead(status) return math.floor(status/4)%2==1 end

M.defaults={quiet=24,sample=2,min_battles=3}

-- Gedaechtnis: species -> {battles,dmg,aoe,actions,max_hit,wipes,floors,name}
function M.parse_memory(text)
    local mem={}
    for line in (text or ''):gmatch('[^\r\n]+') do
        if not line:match('^#') then
            local f={}
            for v in (line..';'):gmatch('([^;]*);') do f[#f+1]=v end
            local id=tonumber(f[1])
            if id and #f>=8 then
                mem[id]={battles=tonumber(f[2]) or 0,dmg=tonumber(f[3]) or 0,aoe=tonumber(f[4]) or 0,
                    actions=tonumber(f[5]) or 0,max_hit=tonumber(f[6]) or 0,wipes=tonumber(f[7]) or 0,
                    floors=tonumber(f[8]) or 0,name=f[9] or ''}
            end
        end
    end
    return mem
end
function M.format_memory(mem)
    local ids={}
    for id in pairs(mem) do ids[#ids+1]=id end
    table.sort(ids)
    local out={'# art;kaempfe;gruppenschaden_summe;flaechenangriffe;gegneraktionen;max_einzeltreffer;niederlagen;etagensumme;name'}
    for _,id in ipairs(ids) do
        local m=mem[id]
        out[#out+1]=string.format('%d;%d;%.4f;%.2f;%.2f;%.3f;%d;%d;%s',id,m.battles,m.dmg,m.aoe,m.actions,
            m.max_hit,m.wipes,m.floors,(m.name or ''):gsub('[;\r\n]',' '))
    end
    return table.concat(out,'\n')..'\n'
end
-- Erwarteter Gruppenschaden (Anteil Gruppen-Max-KP) je Gegner dieser Art und Kampf, oder nil.
function M.danger(mem,id,min_battles)
    local m=mem and mem[id]
    if not m or m.battles<(min_battles or M.defaults.min_battles) then return nil end
    return {per_enemy=m.dmg/m.battles,aoe=m.aoe/m.battles,actions=m.actions/m.battles,
        max_hit=m.max_hit,wipes=m.wipes,battles=m.battles,name=m.name}
end
-- Erwarteter Gruppenschaden eines ganzen Gegnertrupps (Liste von Arten); unbekannte Arten = nil-Teil.
function M.group_danger(mem,ids,min_battles)
    local sum,known,unknown=0,0,0
    for _,id in ipairs(ids or {}) do
        local d=M.danger(mem,id,min_battles)
        if d then sum=sum+d.per_enemy;known=known+1 else unknown=unknown+1 end
    end
    if known==0 then return nil,unknown end
    return sum,unknown
end

-- Gegnerplatz aus dem Handelnden-Byte der Zugwarteschlange (0x80|2^Platz) oder nil.
function M.enemy_slot(a)
    if not a or a<0x80 or a==0xFF then return nil end
    local bitv=a-0x80
    for s=0,5 do if bitv==2^s then return s end end
    return nil
end

function M.new(ctx,options)
    local cfg={};for k,v in pairs(M.defaults) do cfg[k]=v end
    for k,v in pairs(options or {}) do cfg[k]=v end
    local r=ctx.read8
    -- 27.11. [Nutzer]: Schaden/Heilung je Handelndem (Gruppe/Kapsel) ueber den Lauf; Schluessel id:Klasse.
    local self={active=false,memory={},cfg=cfg,capsule_stats={}}
    local function emit(kind,details) if ctx.emit then pcall(ctx.emit,kind,details) end end

    function self.load()
        if not ctx.path or not ctx.open then return end
        local f=ctx.open(ctx.path,'r')
        if f then self.memory=M.parse_memory(f:read('*a'));f:close() end
    end
    function self.save()
        if not ctx.path or not ctx.open then return false end
        local f=ctx.open(ctx.path,'w')
        if not f then return false end
        f:write(M.format_memory(self.memory));f:close()
        return true
    end

    local function party()
        local out={}
        local n=r(0x0A7A)
        for i=0,math.min(n,4)-1 do
            local id=r(0x0A7B+i);local p=word(r,0x0A80+2*i)
            if id<=6 and p==0x0BAD+id*0xBE then
                out[#out+1]={id=id,hp=word(r,p+0x11),max=word(r,p+0x25),down=dead(r(p+0x0F)) or word(r,p+0x11)==0,
                    level=r(p+0x0E)}
            end
        end
        return out
    end
    -- 20.11. Zugreihenfolge [US-Decomp, DE ungemessen, nur gelesen]: Warteschlange 7E:1B8C, 12 x 3 Byte
    -- (Handelnder, Prioritaet als Wort, absteigend sortiert). Waehrend der Ausfuehrung zeigt das
    -- Wort 7E:00D5 auf den laufenden Eintrag (Lufia2BattleExecuteTurns $81:890A). Handelnder:
    -- 0x80|Bit = Gegnerplatz (Bit 0 = Platz 0), 0x10 = Kapsel, FF = gestrichen, sonst Gruppe.
    -- Abgesichert: nur Zeiger im Warteschlangenraster werden genutzt; die Plausibilitaet
    -- (Gruppe verliert KP <-> Gegner handelt) wird im battle_summary als turn_check mitgeschrieben.
    local QUEUE,QUEUE_N=0x1B8C,12
    local function current_actor()
        local p=word(r,0x00D5)
        if p<QUEUE or p>=QUEUE+3*QUEUE_N or (p-QUEUE)%3~=0 then return nil end
        local a=r(p)
        if a==0 or a==0xFF then return nil end
        return a
    end
    local enemy_slot=M.enemy_slot
    local function enemies()
        local out={}
        for i=0,5 do
            local p=word(r,0x0A6E+2*i)
            if p>=0x0BAD and p<=0x1C00 then
                out[#out+1]={slot=i,ptr=p,species=r(p+0x50),hp=word(r,p+0x11),max=word(r,p+0x25),
                    down=dead(r(p+0x0F))}
            end
        end
        return out
    end

    function self.begin(info)
        local b={start=ctx.now(),floor=info and info.floor or 0,origin=info and info.origin or '',
            party=party(),species={},names={},actions=0,aoe=0,party_damage=0,dealt=0,healed=0,
            max_hit=0,window=nil,last_change=nil,
            turn_ok=0,turn_bad=0,turn_none=0,by_slot={},slot_species={},
            by_actor={},unattributed=0,capsule_id=r(0x11A3),capsule_form=r(0x11A4)}
        for _,e in ipairs(enemies()) do
            b.species[#b.species+1]=e.species
            b.slot_species[e.slot]=e.species
            if info and info.names and info.names[e.slot] then b.names[e.species]=info.names[e.slot] end
        end
        b.party_max=0
        for _,c in ipairs(b.party) do b.party_max=b.party_max+c.max end
        b.prev_party={};for _,c in ipairs(b.party) do b.prev_party[c.id]=c end
        b.prev_enemy={};for _,e in ipairs(enemies()) do b.prev_enemy[e.slot]=e end
        b.next_sample=b.start
        self.b=b;self.active=#b.species>0 and b.party_max>0
        return self.active
    end

    local function close_window(b)
        local w=b.window
        if not w then return end
        b.window=nil
        local hit=0
        for _ in pairs(w.hit) do hit=hit+1 end
        -- Handelnde laut Zugwarteschlange in diesem Fenster [US-Decomp, DE ungemessen].
        local eslots,party_actor,seen={},false,false
        local own={}
        for a in pairs(w.actors) do
            seen=true
            local s=enemy_slot(a)
            if s then eslots[#eslots+1]=s else own[#own+1]=a end
            if not s and a~=0x10 then party_actor=true end
        end
        -- 27.11. Unser Schaden/Heilung: nur Fenster mit genau einem eigenen Handelnden (Figur oder
        -- Kapsel 0x10 [US-Decomp, DE ungemessen]) und keinem Gegner; sonst "nicht zugeordnet".
        if (w.edmg or 0)>0 or (w.heal or 0)>0 then
            if #own==1 and #eslots==0 then
                local t=b.by_actor[own[1]] or {dmg=0,actions=0,aoe=0,heal=0,revive=0,max=0}
                t.dmg=t.dmg+(w.edmg or 0);t.heal=t.heal+(w.heal or 0);t.revive=t.revive+(w.revive or 0)
                t.actions=t.actions+1
                local n=0;for _ in pairs(w.ehit or {}) do n=n+1 end
                if n>=2 then t.aoe=t.aoe+1 end
                if (w.edmg or 0)>t.max then t.max=w.edmg end
                b.by_actor[own[1]]=t
            else b.unattributed=b.unattributed+(w.edmg or 0) end
        end
        if hit>0 and not w.enemy_hit then
            b.actions=b.actions+1
            if hit>=2 then b.aoe=b.aoe+1 end
            if not seen then b.turn_none=b.turn_none+1
            elseif #eslots==1 and not party_actor then
                b.turn_ok=b.turn_ok+1
                local t=b.by_slot[eslots[1]] or {damage=0,actions=0,aoe=0,max_hit=0}
                t.damage=t.damage+w.damage;t.actions=t.actions+1
                if hit>=2 then t.aoe=t.aoe+1 end
                if w.max_hit>t.max_hit then t.max_hit=w.max_hit end
                b.by_slot[eslots[1]]=t
            elseif #eslots==0 then b.turn_bad=b.turn_bad+1 end
        elseif w.enemy_hit and hit==0 then
            if not seen then b.turn_none=b.turn_none+1
            elseif party_actor and #eslots==0 then b.turn_ok=b.turn_ok+1
            elseif #eslots>0 and not party_actor then b.turn_bad=b.turn_bad+1 end
        end
    end

    function self.tick()
        local b=self.b
        if not self.active or not b then return end
        local now=ctx.now()
        if now<b.next_sample then return end
        b.next_sample=now+cfg.sample
        local changed=false
        local actor=current_actor()
        local function open() b.window=b.window or {hit={},enemy_hit=false,actors={},damage=0,max_hit=0} end
        -- 03.12. [Logs]: Bei einer Niederlage setzt das Spiel die Gruppe am Hoehleneingang zurueck,
        -- bevor finish() liest; nur 40 von 117 toedlichen Kaempfen landeten als Niederlage im
        -- Gedaechtnis. Daher merken: lagen waehrend des Kampfes alle gleichzeitig am Boden?
        local now_party=party()
        if #now_party>0 then
            local alive=0
            for _,c in ipairs(now_party) do if not c.down then alive=alive+1 end end
            if alive==0 then b.all_down=true end
        end
        for _,c in ipairs(now_party) do
            local old=b.prev_party[c.id]
            if old and c.hp~=old.hp then
                changed=true
                open()
                if c.hp<old.hp then
                    local d=old.hp-c.hp
                    b.party_damage=b.party_damage+d
                    b.window.hit[c.id]=true
                    b.window.damage=b.window.damage+d
                    if c.max>0 and d/c.max>b.window.max_hit then b.window.max_hit=d/c.max end
                    if c.max>0 and d/c.max>b.max_hit then b.max_hit=d/c.max end
                else
                    b.healed=b.healed+(c.hp-old.hp)
                    b.window.heal=(b.window.heal or 0)+(c.hp-old.hp)
                    if old.hp==0 then b.window.revive=(b.window.revive or 0)+1 end
                end
            end
            b.prev_party[c.id]=c
        end
        for _,e in ipairs(enemies()) do
            local old=b.prev_enemy[e.slot]
            if old and e.hp<old.hp then
                changed=true
                open()
                b.window.enemy_hit=true
                b.dealt=b.dealt+(old.hp-e.hp)
                b.window.edmg=(b.window.edmg or 0)+(old.hp-e.hp)
                b.window.ehit=b.window.ehit or {};b.window.ehit[e.slot]=true
            end
            b.prev_enemy[e.slot]=e
        end
        -- Nur der im selben Abtastschritt gueltige Zeiger zaehlt (kein Nachlauf auf alte Handelnde).
        if actor and b.window then b.window.actors[actor]=true end
        if changed then b.last_change=now
        elseif b.window and b.last_change and now-b.last_change>=cfg.quiet then close_window(b) end
    end

    -- Abschluss: Zusammenfassung ausgeben und Gedaechtnis fortschreiben. wiped optional.
    function self.finish(reason,wiped)
        local b=self.b
        if not self.active or not b then return nil end
        self.tick()
        close_window(b)
        self.active=false
        local now_party=party()
        local down,alive=0,0
        for _,c in ipairs(now_party) do if c.down then down=down+1 else alive=alive+1 end end
        if wiped==nil then wiped=(#now_party>0 and alive==0) or b.all_down==true end
        if wiped and down==0 then down=#b.party end
        local frac=b.party_damage/b.party_max
        local n=#b.species
        local counts={}
        for _,id in ipairs(b.species) do counts[id]=(counts[id] or 0)+1 end
        -- 26.11.: Fluchten nicht ins Gedaechtnis (sonst verduennt der kleine Schaden die Gefahr
        -- und der Trupp gilt bald nicht mehr als toedlich).
        -- 03.12.: Eine gescheiterte Flucht mit Niederlage zaehlt trotzdem (Glanzdrachen, Etage 94).
        for id,c in pairs((reason=='fled' and not wiped) and {} or counts) do
            local share=c/n
            local m=self.memory[id] or {battles=0,dmg=0,aoe=0,actions=0,max_hit=0,wipes=0,floors=0,name=''}
            m.battles=m.battles+1
            m.dmg=m.dmg+frac/n -- je Gegner-Individuum: Gruppenschaden / Gegnerzahl
            m.aoe=m.aoe+b.aoe*share
            m.actions=m.actions+b.actions*share
            if b.max_hit>m.max_hit and n==c then m.max_hit=b.max_hit end -- nur reine Trupps
            if wiped then m.wipes=m.wipes+1 end
            m.floors=m.floors+(b.floor or 0)
            if b.names[id] and b.names[id]~='' then m.name=b.names[id] end
            self.memory[id]=m
        end
        local ids={}
        for _,id in ipairs(b.species) do ids[#ids+1]=tostring(id) end
        local details=string.format('species=%s;n=%d;party_damage=%.3f;max_hit=%.3f;enemy_actions=%d;aoe=%d;dealt=%d;healed=%d;down=%d;wiped=%d;frames=%d;floor=%d;reason=%s',
            table.concat(ids,'/'),n,frac,b.max_hit,b.actions,b.aoe,b.dealt,b.healed,down,wiped and 1 or 0,
            ctx.now()-b.start,b.floor or 0,tostring(reason or ''))
        -- 20.11. Zuordnung je Gegnerplatz (nur Fenster mit genau einem Gegner als Handelndem):
        -- Platz:Art:Schaden(Anteil Gruppen-Max-KP):Aktionen:Flaeche:MaxTreffer
        local slots={}
        for s,t in pairs(b.by_slot) do
            slots[#slots+1]=string.format('%d:%s:%.3f:%d:%d:%.3f',s,tostring(b.slot_species[s] or '?'),
                t.damage/b.party_max,t.actions,t.aoe,t.max_hit)
        end
        table.sort(slots)
        details=details..string.format(';turn_check=%d/%d/%d;by_slot=%s',b.turn_ok,b.turn_bad,b.turn_none,
            table.concat(slots,','))
        -- 27.11. Je eigenem Handelnden: Code(hex):Schaden:Aktionen:Flaeche:Heilung:Belebt:MaxTreffer.
        local acts={}
        for a,t in pairs(b.by_actor) do
            acts[#acts+1]=string.format('%02X:%d:%d:%d:%d:%d:%d',a,t.dmg,t.actions,t.aoe,t.heal,t.revive,t.max)
        end
        table.sort(acts)
        details=details..string.format(';by_actor=%s;unattributed=%d;capsule=%d:%d',table.concat(acts,','),
            b.unattributed,b.capsule_id,b.capsule_form)
        if reason~='fled' and b.capsule_id<=6 then
            local key=b.capsule_id..':'..b.capsule_form
            local c=self.capsule_stats[key] or {id=b.capsule_id,form=b.capsule_form,battles=0,dmg=0,actions=0,
                aoe=0,heal=0,revive=0,max=0,total=0,floors=0}
            local t=b.by_actor[0x10]
            c.battles=c.battles+1;c.total=c.total+b.dealt;c.floors=c.floors+(b.floor or 0)
            if t then
                c.dmg=c.dmg+t.dmg;c.actions=c.actions+t.actions;c.aoe=c.aoe+t.aoe
                c.heal=c.heal+t.heal;c.revive=c.revive+t.revive
                if t.max>c.max then c.max=t.max end
            end
            self.capsule_stats[key]=c
        end
        emit('battle_summary',details)
        pcall(self.save)
        return details
    end
    -- Laufbilanz des Kapselmonsters je id:Klasse (eine Zeile je Eintrag).
    function self.capsule_report()
        local out={}
        for _,c in pairs(self.capsule_stats) do
            out[#out+1]=string.format('id=%d;form=%d;battles=%d;dmg=%d;avg=%.1f;share=%.3f;actions=%d;aoe=%d;heal=%d;revive=%d;max=%d;avg_floor=%.1f',
                c.id,c.form,c.battles,c.dmg,c.battles>0 and c.dmg/c.battles or 0,c.total>0 and c.dmg/c.total or 0,
                c.actions,c.aoe,c.heal,c.revive,c.max,c.battles>0 and c.floors/c.battles or 0)
        end
        table.sort(out)
        return out
    end
    return self
end

return M
