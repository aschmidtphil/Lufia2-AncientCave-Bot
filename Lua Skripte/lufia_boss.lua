-- Endkampf gegen den Meister (Art 223, 9980 KP) - 06.12.2026.
-- Reine Rechenfunktionen und der Schadenszaehler; liest und schreibt nichts im Spiel selbst.
--
-- [Nutzer 06.12.]: Vor dem Boss alle richtig ausruesten (Bruchteil-IP-Waffen, Steine), Fluchheiler auf die
-- richtigen Waffen, Reste ans Kapselmonster, dann kaempfen. Der Boss flieht nach 3 vollen Runden; der Bot
-- zaehlt Schaden je Runde, Figur und Angriff und den Stand nach 3 Runden.
--
-- Schadensschaetzungen [Strategie, Community/US; DE = US bis Gegenbeleg - der Zaehler misst nach]:
--   normaler Angriff ~ 0.56 x ANG (Meister ABW 1); Bruchteil-IP = Anteil der aktuellen Gegner-KP;
--   starke Einzel-IP ~ 3x normal, Flaechen-IP stark ~ 2.5x, Einzel ~ 2x, Flaeche ~ 1.5x.
local M={}
M.SPECIES=223
M.BOSS_HP=9980
M.ROUNDS=3
M.NORMAL=0.56
M.AVG_HP=0.75 -- mittlere Boss-KP ueber 3 Runden (Nutzerversuch 06.12.: 9980 -> 4945)
M.FRACTION={hp_half=1/2,hp_quarter=1/4,hp_sixth=1/6,hp_eighth=1/8}
-- 06.12. kalibriert [DE gemessen gegen den Meister, Faktor x normaler Angriff (0,56 x ANG)]: Echsenex (Artea,
-- stark einzeln) 585 / 289 = 2,0; Bomber (Guy, Flaeche) 341 / 313 = 1,1; Duesterauge (Dekar, stark Flaeche) nach
-- Nutzer 600-700 / 408 = 1,6. Einzel ohne Messung zwischen Flaeche und stark.
M.STRONG={attack_single_strong=2.0,attack_all_strong=1.6,attack_single=1.5,attack_all=1.1}
M.NAMES={[0]='Maxim',[1]='Selan',[2]='Guy',[3]='Artea',[4]='Tia',[5]='Dekar',[6]='Lexis'}

local function bit(value,n) return math.floor(value/2^n)%2==1 end
local function atp_of(it) return it and it.stats and it.stats.atp or 0 end

function M.damaging_class(class) return M.FRACTION[class]~=nil or M.STRONG[class]~=nil end
function M.normal(atp) return M.NORMAL*(atp or 0) end

-- Geschaetzter Schaden einer Zorn-Attacke der Klasse class gegen hp Gegner-KP bei ANG atp.
function M.ip_damage(class,hp,atp)
    local f=M.FRACTION[class]
    if f then return math.floor(f*(hp or 0)) end
    local s=M.STRONG[class]
    if s then return math.floor(s*M.normal(atp)) end
    return 0
end

-- Wert einer Kombination (Waffe, Stein) ueber rounds Runden: je Runde die beste bezahlbare Zorn-Attacke,
-- wenn sie mehr bringt als der normale Angriff, sonst Angriff. Anzeige gauge wird verbraucht.
function M.combo_value(items,ip_table,atp,gauge,w,s,opts)
    opts=opts or {}
    local hp=opts.hp or M.BOSS_HP*M.AVG_HP
    local rounds=opts.rounds or M.ROUNDS
    local normal=M.normal(atp)
    local options={}
    for _,id in ipairs({w,s}) do
        local it=items[id]
        local info=it and it.ip and it.ip~=0 and ip_table[it.ip]
        if info then
            local d=M.ip_damage(info.class,hp,atp)
            if d>normal then options[#options+1]={d=d,cost=info.cost,id=id} end
        end
    end
    table.sort(options,function(a,b) return a.d>b.d end)
    local g,total,uses=gauge or 0,0,0
    for _=1,rounds do
        local pick
        for _,o in ipairs(options) do if o.cost<=g then pick=o;break end end
        if pick then total=total+pick.d;g=g-pick.cost;uses=uses+1 else total=total+normal end
    end
    return total,uses
end

-- Beste Boss-Ausruestung (Waffe Slot 1, Stein Slot 6) fuer ein Gruppenmitglied (1-basiert).
-- opts.atp(c), opts.gauge(c): Live-Werte; opts.ip_table: Item-IP-ID -> {class,cost}.
-- Liefert die naechste Aenderung {slot,from,to,gain,ip} (Waffe vor Stein) oder nil,'no_better_accessory'.
-- Verfluchte Teile werden nie angelegt; ein getragenes verfluchtes Teil sperrt seinen Platz.
function M.plan_member(items,o,index,opts)
    local c=o.party[index]
    if not c or c.valid==false then return nil,'no_member' end
    local atp=opts.atp and opts.atp(c) or 0
    local gauge=opts.gauge and opts.gauge(c) or 0
    local cur={}
    for _,slot in ipairs({1,6}) do cur[slot]=c.equipment[slot] and c.equipment[slot].id or 0 end
    local function candidates(slot)
        local list={cur[slot]}
        local ci=items[cur[slot]]
        if cur[slot]~=0 and (not ci or ci.cursed) then return list end
        local ids={}
        for id,q in pairs(o.inventory or {}) do
            local it=items[id]
            if q>0 and id~=cur[slot] and it and it.slot==slot and not it.cursed and it.members
                and bit(it.members,c.id) then ids[#ids+1]=id end
        end
        table.sort(ids)
        for _,id in ipairs(ids) do list[#list+1]=id end
        return list
    end
    local base=atp-atp_of(items[cur[1]])-atp_of(items[cur[6]])
    local now=M.combo_value(items,opts.ip_table,atp,gauge,cur[1],cur[6],opts)
    local best={v=now,w=cur[1],s=cur[6]}
    for _,w in ipairs(candidates(1)) do
        for _,s in ipairs(candidates(6)) do
            local a=base+atp_of(items[w])+atp_of(items[s])
            local v=M.combo_value(items,opts.ip_table,a,gauge,w,s,opts)
            if v>best.v+1 then best={v=v,w=w,s=s} end
        end
    end
    local gain=best.v-now
    if best.w~=cur[1] then
        return {member=index,char_id=c.id,slot=1,from=cur[1],to=best.w,gain=gain,ip=items[best.w].ip,boss=true}
    end
    if best.s~=cur[6] then
        return {member=index,char_id=c.id,slot=6,from=cur[6],to=best.s,gain=gain,ip=items[best.s].ip,boss=true}
    end
    return nil,'no_better_accessory'
end

-- Schadenszaehler. tick(f,round,enemies,party) je Bild im Kampf:
--   enemies = {{slot,hp,max_hp}}, party = {[id]={ip=,mp=}}.
-- Liefert eine Liste fertig zugeordneter Treffer (gemeldet erst ip_window Bilder nach dem Treffer).
-- Zuordnung:
--   Zorn [DE gemessen, Bot-Lauf 20261206_204603, Nutzer: Artea (BEW 174) handelt vor Maxim]: der Zorn wird erst
--   im Moment des Treffers abgezogen (gleiches Bild oder kurz danach). Ein Zorn-Abzug gehoert darum zum Treffer
--   hoechstens ip_window Bilder davor bzw. danach. (Vorher: Warteschlange -> jeder Treffer eine Figur zu spaet;
--   Maxims Schlachtruf 1348 stand als Artea.)
--   Zauber [DE gemessen, Bot-Lauf 202956]: MP-Abzug beim Start, Treffer ~636 Bilder spaeter -> Warteschlange.
--   Ohne Abzug: normaler Angriff (Figur unbekannt).
-- Flucht [DE gemessen, Aufnahme 184722]: der Meister floh zu Beginn der 4. Runde, seine KP sprangen 4945 -> 0.
-- Ein Sprung auf 0 ab Runde rounds+1 zaehlt darum als Flucht, nicht als Schaden.
function M.new_meter(opts)
    opts=opts or {}
    local m={hits={},round_hp={},round_damage={},actor_damage={},kind_damage={},total=0,fled=false,
        killed=false,start_hp=nil,max_hp=nil,last=nil,queue={},pending_ip=nil,reported=0,round=0,active=true}
    local window=opts.window or 1800
    local ip_window=opts.ip_window or 60
    local rounds=opts.rounds or M.ROUNDS
    local function who_of(hit) return hit.id and (M.NAMES[hit.id] or tostring(hit.id)) or '?' end
    local function credit(hit,sign)
        local who=who_of(hit)
        m.actor_damage[who]=(m.actor_damage[who] or 0)+sign*hit.dmg
        if m.actor_damage[who]==0 then m.actor_damage[who]=nil end
        m.kind_damage[hit.kind]=(m.kind_damage[hit.kind] or 0)+sign*hit.dmg
        if m.kind_damage[hit.kind]==0 then m.kind_damage[hit.kind]=nil end
    end
    local function ready_hits(f,all)
        local out={}
        while m.reported<#m.hits and (all or f-m.hits[m.reported+1].f>ip_window) do
            m.reported=m.reported+1
            out[#out+1]=m.hits[m.reported]
        end
        return out
    end
    function m.tick(f,round,enemies,party)
        local hp,max=0,0
        for _,e in ipairs(enemies or {}) do hp=hp+(e.hp or 0);max=max+(e.max_hp or 0) end
        if not m.last then
            m.last={hp=hp,party=party};m.start_hp=hp;m.max_hp=max;m.round=round
            m.round_hp[round]=hp
            return {}
        end
        if round~=m.round then
            m.round=round
            if m.round_hp[round]==nil then m.round_hp[round]=m.last.hp end
        end
        local d=m.last.hp-hp
        if d>0 then
            -- Rueckfall ohne verlaessliche Runde: Sprung auf 0, viel groesser als jeder bisherige Treffer.
            local biggest=0
            for _,h in ipairs(m.hits) do if h.dmg>biggest then biggest=h.dmg end end
            local jump=#m.hits>=3 and d>=2*biggest
            if hp==0 and d>=(opts.flee_min or 1000) and (round>rounds or jump) then
                m.fled=true;m.hp_before_flee=m.last.hp
            else
                local actor
                if m.pending_ip and f-m.pending_ip.f<=ip_window then actor=m.pending_ip;m.pending_ip=nil end
                if not actor then
                    while #m.queue>0 and f-m.queue[1].f>window do table.remove(m.queue,1) end
                    if #m.queue>0 and m.queue[1].f<f then actor=table.remove(m.queue,1) end
                end
                local hit={f=f,round=round,id=actor and actor.id or nil,kind=actor and actor.kind or 'angriff',
                    cost=actor and actor.cost or 0,dmg=d,hp=hp}
                m.hits[#m.hits+1]=hit
                m.total=m.total+d
                m.round_damage[round]=(m.round_damage[round] or 0)+d
                credit(hit,1)
                if hp==0 then m.killed=true end
            end
        end
        for id,p in pairs(party or {}) do
            local q=m.last.party and m.last.party[id]
            if q then
                if p.ip<q.ip then
                    -- opts.damaging(id,kosten)==false: Zorn ohne Schaden (z. B. Puffer) -> keinem Treffer zuordnen.
                    if not (opts.damaging and opts.damaging(id,q.ip-p.ip)==false) then
                        local e={id=id,kind='zorn',f=f,cost=q.ip-p.ip}
                        local h=m.hits[#m.hits]
                        if h and h.kind=='angriff' and f-h.f<=ip_window then
                            credit(h,-1);h.id,h.kind,h.cost=e.id,e.kind,e.cost;credit(h,1)
                        else
                            m.pending_ip=e
                        end
                    end
                elseif p.mp<q.mp then m.queue[#m.queue+1]={id=id,kind='zauber',f=f,cost=q.mp-p.mp} end
            end
        end
        m.last={hp=hp,party=party}
        return ready_hits(f,false)
    end
    -- Restliche, noch nicht gemeldete Treffer (Kampfende).
    function m.flush() return ready_hits(0,true) end
    -- KP nach rounds vollen Runden: Stand zu Beginn der Runde rounds+1, sonst vor der Flucht, sonst aktuell.
    function m.after_rounds()
        return m.round_hp[rounds+1] or m.hp_before_flee or (m.last and m.last.hp) or nil
    end
    function m.summary()
        local parts={}
        for r=1,math.max(m.round,rounds) do parts[#parts+1]=string.format('R%d=%d',r,m.round_damage[r] or 0) end
        local who={}
        for k,v in pairs(m.actor_damage) do who[#who+1]=k..'='..v end
        table.sort(who)
        local kinds={}
        for k,v in pairs(m.kind_damage) do kinds[#kinds+1]=k..'='..v end
        table.sort(kinds)
        return string.format('gesamt=%d;start=%d;nach_%d_runden=%s;flucht=%d;sieg=%d;runden=%s;figuren=%s;arten=%s',
            m.total,m.start_hp or 0,rounds,tostring(m.after_rounds() or '?'),m.fled and 1 or 0,m.killed and 1 or 0,
            table.concat(parts,','),table.concat(who,','),table.concat(kinds,','))
    end
    return m
end

return M
