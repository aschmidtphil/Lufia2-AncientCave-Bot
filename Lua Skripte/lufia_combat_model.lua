-- Kampfmodell (01.12.2026). Reine Rechenfunktionen, liest und schreibt nichts im Spiel.
-- Formeln [Community/US, ref.ancientcave.net combat.htm / numbers.htm; DE = US bis Gegenbeleg]:
--   physisch: (POWER*V*EM/2 - DFP_Ziel/4) * (1 + R + R_Ziel + D)
--   magisch:  (INT + POWER) * V_MAGIC * EM * RM * DM / 2 - MGR_Ziel/4
--   R/R_Ziel: -0.25 in der hinteren Reihe, D: -0.375 beim Blocken, EM: 2 je Schwaeche, 0.5 je Resistenz, 0 immun.
--   DM (Zauber auf mehrere Ziele, Schaden je Ziel): 1 Ziel 100 %, 2: 57,4 %, 3: 50 %, 4: 44,4 %, 5: 40,6 %.
-- V und V_MAGIC sind >= 1; fuer Toetungsschwellen rechnet das Modell vorsichtig mit V = 1.
-- Gegneraktionen (Wahrscheinlichkeit, Staerke, Flaeche, Status) aus lufia_enemy_actions.lua.
local M={}
M.SPLIT={1.0,0.574,0.5,0.444,0.406,0.38}
-- Angriffszauber der Gruppe [DE-Zaubertabelle = US-Reihenfolge; Staerken aus spells.htm]:
-- Schock/Blitz/Donner = Flash/Bolt/Thunder, Funke/Glutball/Phoenix = Spark/Fireball/Firebird,
-- Tropfen/Aquata/Drache = Droplet/Vortex/Dragon, Sturm/Tornado/Frostfee = Gale/Blizzard/Ice Valk,
-- Noddaba/Abaddon = Fry/Zap.
M.SPELL_POWER={[0x00]=65,[0x01]=160,[0x02]=480,[0x03]=40,[0x04]=120,[0x05]=360,[0x06]=50,[0x07]=130,[0x08]=390,
    [0x09]=55,[0x0A]=140,[0x0B]=420,[0x1F]=300,[0x20]=600}
M.DEADLY_KILL=0.80 -- Todeswaffen: Sofort-Tod je Treffer (AC Reference weapons.htm, verfluchte Fassung)

function M.split(n)
    if n<=1 then return 1.0 end
    return M.SPLIT[math.min(n,#M.SPLIT)]
end

function M.magic_damage(int,power,em,mgr,targets)
    local d=(int+power)*(em or 1)*M.split(targets or 1)/2-(mgr or 0)/4
    return d>0 and math.floor(d) or 0
end

function M.phys_damage(power,em,dfp,r_attacker,r_target,defend)
    local base=power*(em or 1)/2-(dfp or 0)/4
    if base<=0 then return 0 end
    local f=1+(r_attacker or 0)+(r_target or 0)+(defend and -0.375 or 0)
    return math.floor(base*math.max(f,0))
end

-- Zauberwahl nach Toetungsschwelle. spells: {id,mp,power,element}; enemies: {species,hp};
-- stats(species) -> {mgr=...}; factor(species,element) -> EM. Liefert pick mit kills/damage oder nil.
-- Regel: toetet ein Zauber alle Gegner sicher (V=1), den billigsten davon; sonst den mit dem meisten
-- wirksamen Schaden (hoechstens die Rest-KP je Gegner), bei Gleichstand den billigeren.
function M.pick_spell(int,spells,enemies,stats,factor)
    if not int or int<=0 or #enemies==0 then return nil end
    local n=#enemies
    local best_kill,best_dmg
    for _,sp in ipairs(spells) do
        local power=sp.power or M.SPELL_POWER[sp.id]
        if power then
            local kills,eff=0,0
            for _,e in ipairs(enemies) do
                local em=(factor and sp.element) and factor(e.species,sp.element) or 1
                local st=stats and stats(e.species)
                local d=M.magic_damage(int,power,em,st and st.mgr or 0,n)
                if d>=e.hp then kills=kills+1 end
                eff=eff+math.min(d,e.hp)
            end
            local cand={id=sp.id,mp=sp.mp,name=sp.name,kills=kills,damage=eff,all=kills==n,element=sp.element}
            if cand.all and (not best_kill or cand.mp<best_kill.mp) then best_kill=cand end
            if not best_dmg or eff>best_dmg.damage or eff==best_dmg.damage and cand.mp<best_dmg.mp then best_dmg=cand end
        end
    end
    if best_kill then return best_kill end
    if best_dmg and best_dmg.damage>0 then return best_dmg end
    return nil
end

-- Erwarteter Schaden, den eine Gegnerart je Runde der Gruppe zufuegt, und Todeswahrscheinlichkeit je Runde.
-- party: {hp,max_hp,dfp,mgr,back} je lebendem Mitglied. Ohne Aktionstabelle: nur normaler Angriff (ATP).
function M.enemy_round(species,party,actions,stats)
    local st=stats and stats[species]
    if not st or #party==0 then return nil end
    local list=actions and actions[species] and actions[species].list or {{p=1.0,name='Hit'}}
    local n_act=actions and actions[species] and actions[species].n or 1
    local dmg,death=0,0
    local np=#party
    for _,a in ipairs(list) do
        local p=a.p
        if p and p>0 then
            local per={}
            for k,m in ipairs(party) do
                local d
                if a.magic then
                    if a.power and a.power>1 then
                        d=M.magic_damage(st.int,a.power,1,m.mgr,a.aoe and np or 1)
                    else d=0 end
                else
                    d=M.phys_damage(a.power or st.atp,1,m.dfp,0,m.back and -0.25 or 0,false)
                end
                per[k]=math.min(d,m.max_hp)
            end
            if a.aoe then
                for k=1,np do dmg=dmg+p*per[k] end
            else
                local s=0
                for k=1,np do s=s+per[k] end
                dmg=dmg+p*s/np
            end
            if a.status=='Death' and a.schance then death=death+p*a.schance*(a.aoe and np or 1) end
        end
    end
    return {damage=dmg*n_act,death=death*n_act}
end

-- Grobe Kampfschaetzung fuer einen Trupp: Runden bis zum Sieg und erwarteter Anteil der Gruppen-Max-KP,
-- den der Kampf kostet (vergleichbar mit dem gelernten Gefahrengedaechtnis), plus Todesrisiko.
-- enemies: {species,hp}; party: {hp,max_hp,atp,dfp,mgr,back,deadly}; immune(species) -> bool.
function M.fight(enemies,party,actions,stats,immune)
    if #enemies==0 or #party==0 then return nil end
    local max_hp,round_dmg,round_death,enemy_hp,dfp_sum=0,0,0,0,0
    for _,m in ipairs(party) do max_hp=max_hp+m.max_hp end
    for _,e in ipairs(enemies) do
        local r=M.enemy_round(e.species,party,actions,stats)
        if not r then return nil end
        round_dmg=round_dmg+r.damage
        round_death=round_death+r.death
        enemy_hp=enemy_hp+(e.hp or (stats[e.species] and stats[e.species].hp) or 0)
        dfp_sum=dfp_sum+((stats[e.species] and stats[e.species].dfp) or 0)
    end
    local avg_dfp=dfp_sum/#enemies
    -- Gruppenschaden je Runde: normale Angriffe gegen die mittlere Abwehr; Todeswaffen toeten
    -- mit 80 % einen nicht immunen Gegner (zaehlt als dessen mittlere KP).
    local party_dpr,mean_hp=0,enemy_hp/#enemies
    local killable=0
    for _,e in ipairs(enemies) do if not (immune and immune(e.species)) then killable=killable+1 end end
    for _,m in ipairs(party) do
        if m.deadly and killable>0 then party_dpr=party_dpr+M.DEADLY_KILL*mean_hp
        else party_dpr=party_dpr+M.phys_damage(m.atp or 0,1,avg_dfp,m.back and -0.25 or 0,0,false) end
    end
    local rounds=party_dpr>0 and math.min(math.max(enemy_hp/party_dpr,1),8) or 8
    -- Gegner sterben im Lauf des Kampfes: im Mittel wirkt etwa die Haelfte des Anfangsschadens.
    local expected=round_dmg*(1+(rounds-1)*0.5)
    return {rounds=rounds,loss=max_hp>0 and expected/max_hp or 1,round_damage=round_dmg,
        death=1-(1-math.min(round_death,0.95))^rounds,party_dpr=party_dpr}
end

-- Zielplan fuer eine Runde [Nutzer 01.12.]:
-- Figuren mit Todeswaffe greifen je einen ANDEREN Gegner mit vollen KP an (nicht immun), die uebrigen
-- gemeinsam einen Gegner, den keine Todeswaffe angreift (bevorzugt immune, dann der mit den wenigsten KP).
-- Angeschlagene Gegner bekommen die Todeswaffen erst, wenn kein voller mehr frei ist.
-- actors: {id,deadly} in Eingabereihenfolge; enemies: {slot,species,hp,max_hp}; last: id -> Platz der Vorrunde.
-- Liefert id -> Platz und den Fokusplatz.
function M.target_plan(actors,enemies,immune,last)
    local plan,used={},{}
    local function alive(slot)
        for _,e in ipairs(enemies) do if e.slot==slot and e.hp>0 then return e end end
    end
    local function full(e) return e.max_hp and e.max_hp>0 and e.hp>=e.max_hp end
    local function can_kill(e) return not (immune and immune(e.species)) end
    local deadly={}
    for _,a in ipairs(actors) do if a.deadly then deadly[#deadly+1]=a end end
    -- 1. Todeswaffen: erst das Ziel der Vorrunde behalten, wenn es noch voll und frei ist.
    for _,a in ipairs(deadly) do
        local e=last and last[a.id] and alive(last[a.id])
        if e and full(e) and can_kill(e) and not used[e.slot] then plan[a.id]=e.slot;used[e.slot]=true end
    end
    local function pick(filter)
        local best
        for _,e in ipairs(enemies) do
            if e.hp>0 and not used[e.slot] and filter(e) then
                if not best or (e.max_hp or e.hp)>(best.max_hp or best.hp) then best=e end
            end
        end
        return best
    end
    for _,a in ipairs(deadly) do
        if not plan[a.id] then
            local e=pick(function(x) return full(x) and can_kill(x) end) or pick(can_kill)
            if e then plan[a.id]=e.slot;used[e.slot]=true end
        end
    end
    -- 2. Fokus der uebrigen: frei (keine Todeswaffe darauf), bevorzugt immun, dann wenigste KP.
    local focus
    for _,e in ipairs(enemies) do
        if e.hp>0 and not used[e.slot] then
            local better=not focus
                or (immune and immune(e.species) and not immune(focus.species))
                or ((immune and immune(e.species))==(immune and immune(focus.species)) and e.hp<focus.hp)
            if better then focus=e end
        end
    end
    if not focus then
        for _,e in ipairs(enemies) do if e.hp>0 and (not focus or e.hp<focus.hp) then focus=e end end
    end
    for _,a in ipairs(actors) do
        if not plan[a.id] and focus then plan[a.id]=focus.slot end
    end
    return plan,focus and focus.slot or nil
end

return M
