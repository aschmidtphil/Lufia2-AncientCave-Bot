-- Item records read from cartridge ROM (read-only, nothing is written).
-- Format from the US decomp ($81:F1C5, pointer table $96:CF69, LoROM):
--   9 raw bytes, 4 mask bytes, then one word per set mask bit -> field 9+2*bit.
--   raw[0] bit 3 = cursed (only Evil jewel/Perish, Dark mirror, Tag ring),
--   raw[7] = slot kind bit (weapon..jewel), raw[8] = character mask (bit = char id),
--   fields 0x11..0x1D = ATP DFP STR AGL INT GUT MGR, field 0x27 = IP id.
-- Offline check 12 Nov: the German ROM has 510 of 512 records byte-identical to US.
-- In the game, M.validate must still confirm every currently equipped item.
local M={}
M.STATS={atp=0x11,dfp=0x13,str=0x15,agl=0x17,int=0x19,gut=0x1B,mgr=0x1D}
M.IP_FIELD=0x27
M.KIND_SLOT={[0x01]=1,[0x02]=2,[0x04]=3,[0x08]=4,[0x10]=5,[0x20]=6}
M.RING_SLOT=5;M.JEWEL_SLOT=6
local function lorom(bank,addr) return (bank%0x80)*0x8000+addr-0x8000 end
local function bit(value,n) return math.floor(value/2^n)%2==1 end

-- read(offset) returns one byte of the headerless cartridge ROM.
function M.parse(read)
    local function r16(o) return read(o)+256*read(o+1) end
    local items={}
    for id=0,511 do
        local p=(r16(lorom(0x96,0xCF69+2*id))+0xCF69)%0x10000
        -- Four unused IDs (1DE, 1F8-1FA) point outside the bank; they stay unknown.
        if p>=0x8000 then
        local base=lorom(0x96,p)
        local raw={}
        for k=0,8 do raw[k]=read(base+k) end
        local fields,y={},base+13
        for m=0,3 do
            local mask=read(base+9+m)
            for b=0,7 do
                if bit(mask,b) then fields[9+2*(8*m+b)]=r16(y);y=y+2 end
            end
        end
        local stats={}
        for name,off in pairs(M.STATS) do
            local v=fields[off] or 0
            if v>=0x8000 then v=v-0x10000 end
            stats[name]=v
        end
        items[id]={id=id,flags=raw[0],kind=raw[7],slot=M.KIND_SLOT[raw[7]],members=raw[8],
            stats=stats,ip=fields[M.IP_FIELD] or 0,cursed=bit(raw[0],3),
            -- 27.11. [US-Decomp capsule_feed_internal.h: Puffer+0x12 = raw[5..6]]: Item-Wert (Preis),
            -- bestimmt die Futterstufe; raw[0..1] als Wort: Bit 0x20 = nicht verfuetterbar.
            value=raw[5]+256*raw[6],feed_word=raw[0]+256*raw[1]}
        end
    end
    return items
end

-- 22.11.: Deutsche Zaubertabelle aus der ROM [DE-ROM gelesen, lokal]. Ab Datei 0x19FAAB je ID ein
-- Datensatz: 8 Zeichen Name, dann [Art, ?, Zielbits, Seite, MP, ...], variable Laenge, Ende 0x00.
-- Art 0x81 Angriff, 0x84 Status, 0x82 Schutz, 0xC4 Heilung; Seite 0x81 Gegner, 0x01 Party;
-- Zielbit 0x08 = auf alle umschaltbar [Hypothese aus Fokus/Terror 0x53 = nur Einzelziel und DE-
-- Kampfaufnahme Sog in Modus 0x81]. Gegenprobe: 0x08 Drache 22, 0x19 Stark 3, 0x1A 8, 0x1D Helfer 10,
-- 0x1E Valor 30 (alle zuvor gemessen bzw. US-gleich). Sonst nil.
M.DE_SPELL_TABLE=0x19FAAB
-- 27.11. Kapsel-Futtertabellen [Regel: US-Decomp capsule_feed_actions.c / capsule_feeding.c; Tabellen
-- in der DE-ROM gefunden ueber die Codestellen (CMP #$00C8 / LDA $8EE47C,X), je 1-2 Code-Verweise]:
--   Schwellen 8E:E47C (16 Woerter): Wert < 200 -> nicht angenommen; sonst Stufe = erster Index mit
--   Schwelle >= Wert. Balken 8E:E4A0: amounts[(Klasse-1)*4 + Stufe//4]; Wunsch x3; Zauberfrucht 8.
--   Appetit 7E:11A6+id = Stufe des zuletzt angenommenen Futters; Futter mit kleinerer Stufe wird
--   verbraucht und senkt den Appetit nur. Wunschlisten je Appetitstufe ab B5:FD17.
local function lorom(bank,addr) return (bank%0x80)*0x8000+addr-0x8000 end
M.DE_FOOD_THRESHOLDS=lorom(0x8E,0xE47C)
M.DE_FOOD_AMOUNTS=lorom(0x8E,0xE4A0)
function M.parse_capsule_food(read)
    local th,am={},{}
    for i=0,15 do th[i]=read(M.DE_FOOD_THRESHOLDS+2*i)+256*read(M.DE_FOOD_THRESHOLDS+2*i+1) end
    for i=0,15 do am[i]=read(M.DE_FOOD_AMOUNTS+i) end
    -- Fingerabdruck [DE-ROM offline 26.11.]: 499,599,...,65535 und 1,2,4,8 / 0,1,2,4 / 0,0,1,2 / 0,0,0,0
    if th[0]~=499 or th[15]~=65535 or am[0]~=1 or am[3]~=8 or am[7]~=4 or am[11]~=2 or am[15]~=0 then return nil end
    return {thresholds=th,amounts=am}
end
-- Stufe 0..15 oder nil (Wert < 200 bzw. nicht verfuetterbar).
function M.food_tier(food,item)
    if not food or not item or not item.value or item.value<200 then return nil end
    if item.feed_word and math.floor(item.feed_word/0x20)%2==1 then return nil end
    for i=0,15 do if food.thresholds[i]>=item.value then return i end end
    return 15
end
-- Balken fuer Klasse form (1..4) bei Stufe tier; wish = Wunsch (x3).
function M.food_bars(food,form,tier,wish)
    if not food or not tier or not form or form<1 or form>4 then return 0 end
    local b=food.amounts[(form-1)*4+math.floor(tier/4)] or 0
    return wish and 3*b or b
end
function M.parse_spells(read,count)
    local map={[60]='ae',[40]='oe',[59]='ue',[124]='ss'}
    local function namechar(b) return map[b] or (b>=32 and b<127) end
    local function isname(q,first)
        for k=0,7 do if not namechar(read(q+k)) then return false end end
        return read(q+8)>=0x80 and (first or read(q-1)==0)
    end
    local spells={}
    local q=M.DE_SPELL_TABLE
    for id=0,(count or 0x24)-1 do
        if not isname(q,id==0) then break end
        local t={}
        for k=0,7 do local b=read(q+k);t[#t+1]=map[b] or string.char(b) end
        local kind,target,side,mp=read(q+8),read(q+10),read(q+11),read(q+12)
        spells[id]={id=id,name=(table.concat(t):gsub('%s+$','')),kind=kind,target=target,side=side,mp=mp,
            attack=kind==0x81 and side==0x81,all=math.floor(target/8)%2==1}
        local nq
        for d=21,64 do if isname(q+d) then nq=q+d;break end end
        if not nq then break end
        q=nq
    end
    local function ok(id,mp) return spells[id] and spells[id].mp==mp end
    if not (ok(0x08,22) and ok(0x19,3) and ok(0x1A,8) and ok(0x1D,10) and ok(0x1E,30)) then return nil end
    return spells
end

-- 14.11.: Deutsche Itemnamen aus der ROM (Datei 0xF5ED5, 12 Zeichen je ID; nur DE-ROM).
-- Umlaute sind dort als < ( ; | kodiert; fuer die Anzeige als ae/oe/ue/ss umgeschrieben.
-- Gegenprobe: ID 002 = Kraftwasser, ID 008 = Heiltrank; sonst nil.
M.DE_NAME_TABLE=0xF5ED5
function M.parse_names(read)
    local map={[60]='ae',[40]='oe',[59]='ue',[124]='ss'}
    local names={}
    for id=0,0x1D2 do
        local t={}
        for k=0,11 do
            local b=read(M.DE_NAME_TABLE+12*id+k)
            if map[b] then t[#t+1]=map[b]
            elseif b>=32 and b<127 then t[#t+1]=string.char(b)
            else t=nil;break end
        end
        if t then names[id]=(table.concat(t):gsub('%s+$','')) end
    end
    if names[2]~='Kraftwasser' or names[8]~='Heiltrank' then return nil end
    return names
end

function M.wearable(item,char_id)
    return item~=nil and item.members~=nil and bit(item.members,char_id)
end

-- Consistency check against the live game: every equipped item must belong to its
-- slot and be wearable by its owner; known consumables must have no slot kind.
function M.validate(items,o)
    if not items then return false,'no_item_data' end
    for _,id in ipairs({0x002,0x003,0x008,0x009}) do
        if not items[id] or items[id].kind~=0 then return false,'consumable_record_mismatch' end
    end
    if not o.party_valid or #o.party==0 then return false,'invalid_party' end
    local checked=0
    for _,c in ipairs(o.party) do
        for slot,e in ipairs(c.equipment) do
            if e.id~=0 then
                local it=items[e.id]
                if not it or it.slot~=slot then
                    return false,string.format('equipped_slot_mismatch char=%d slot=%d item=%03X',c.id,slot,e.id)
                end
                if not M.wearable(it,c.id) then
                    return false,string.format('equipped_mask_mismatch char=%d item=%03X',c.id,e.id)
                end
                checked=checked+1
            end
        end
    end
    if checked<2 then return false,'too_little_equipment_evidence' end
    return true,checked
end

-- Strategy assumption, not measured: the bot attacks with plain A, so attack and
-- survival stats count fully. INT counts fully for members with field healing spells.
M.DEFAULT_WEIGHTS={atp=1.0,str=1.0,dfp=1.0,agl=0.5,int=0.5,gut=0.25,mgr=0.5,caster_int=1.0}
-- ip (optional): {values=class->Wert, weight=Faktor}. IP-Wert = Klassenwert * Kostenfaktor;
-- billige IP sind haeufiger einsetzbar (Kosten 32 -> x1.22, 128 -> x1.0, 255 -> x0.7).
function M.ip_value(item,ip)
    if not ip or not item or not item.ip or item.ip==0 then return 0 end
    local info=M.IP[item.ip]
    if not info then return 0 end
    local base=(ip.values or {})[info.class] or 0
    return base*(1.3-0.6*math.min(info.cost,255)/255)*(ip.weight or 1)
end
function M.score(item,c,weights,ip)
    if not item or item.id==0 then return 0 end
    local w=weights or M.DEFAULT_WEIGHTS
    local caster=c and c.healing_spells and #c.healing_spells>0
    local s=0
    for name,v in pairs(item.stats) do
        local f=w[name] or 0
        if name=='int' and caster then f=w.caster_int or f end
        s=s+f*v
    end
    return s+M.ip_value(item,ip)
end

-- ROM-Fingerabdruck fuer die Bewertung schon ohne getragene Ausruestung (Hoehlenstart).
-- Werte [ROM-DE]: Dekarschwert nur Dekar, ATP 188, IP Todeskuss; Goldauge Stein, ATP 20;
-- Hexenring nur Selan/Tia; Kraftwasser kein Ausruestungsteil.
function M.fingerprint(items)
    local d,g,w,k=items and items[0x054],items and items[0x189],items and items[0x14C],items and items[0x002]
    return d and d.slot==1 and d.members==0x20 and d.stats.atp==188 and d.ip==24
        and g and g.slot==6 and g.stats.atp==20 and w and w.slot==5 and w.members==0x12
        and k and k.kind==0 or false
end

-- Automatischer Truhenwert eines Ausruestungsteils [Strategie, einstellbar in
-- lufia_loot_values.lua: equipment_valuation]. Bezug: bester Traeger in der aktuellen Party,
-- verglichen mit dem besten, was er traegt oder schon im Inventar hat. Weitere Exemplare
-- und Teile ohne Traeger in der Party bekommen den Duplikatwert (z. B. Kapselfutter).
function M.equipment_value(items,o,id,cfg)
    local item=items and items[id]
    if not item or not item.slot or not cfg then return nil end
    local ip={values=cfg.ip_class_values,weight=cfg.ip_weight}
    local dup=cfg.duplicate or 2
    if item.cursed then return dup,'cursed' end
    local owned=(o.inventory[id] or 0)>0
    local best_gain,best_char
    for _,c in ipairs(o.party) do
        if c.valid and M.wearable(item,c.id) then
            local cur=c.equipment[item.slot] and c.equipment[item.slot].id or 0
            owned=owned or cur==id
            local base=M.score(items[cur],c,cfg.stat_weights,ip)
            for other,qty in pairs(o.inventory) do
                local it=items[other]
                if qty>0 and it and it.slot==item.slot and not it.cursed and M.wearable(it,c.id) then
                    base=math.max(base,M.score(it,c,cfg.stat_weights,ip))
                end
            end
            local gain=M.score(item,c,cfg.stat_weights,ip)-base
            if not best_gain or gain>best_gain then best_gain,best_char=gain,c.id end
        end
    end
    local override=cfg.overrides and cfg.overrides[id]
    if not best_gain then return override and override.duplicate or dup,'no_wearer_in_party' end
    if override then
        if owned then return override.duplicate or dup,'override_owned' end
        return override.first,'override_first'
    end
    if best_gain<=(cfg.min_gain or 1) then return dup,'no_upgrade' end
    -- Abflachend: kleine Verbesserungen fein abgestuft, grosse naehern sich cap.
    local base,cap=cfg.base or 5,cfg.cap or 120
    local value=base+(cap-base)*(1-math.exp(-best_gain/(cfg.softness or 80)))
    return value,'upgrade_for_'..best_char
end

-- Ringe/Steine fuer das ganze Team [Strategie, 14.11.]: alle Paare (Mitglied, Slot, Item)
-- werden nach Gewinn sortiert und gierig vergeben, jedes Inventarexemplar hoechstens einmal.
-- So bekommt ein zweiter Ring das Mitglied mit dem groessten Nutzen, statt liegen zu bleiben
-- oder bei Maxim einen kleinen Tausch auszuloesen. Mitglieder vor options.first_open
-- (im Menue schon bearbeitet) behalten ihre Teile. Getragene Teile anderer Mitglieder werden
-- nicht umverteilt (dafuer muesste ein schon bearbeitetes Mitglied erneut ins Menue).
-- 29.11. [Nutzer + Speedrun-Praxis]: feste Traeger fuer einzelne Ringe/Steine (Item-ID -> Charakter-ID).
-- Hydrastein 0x174 (+20 BEW) an Artea (3): schnellste Figur, sicherere Flucht. Ist der Traeger nicht in
-- der Gruppe, gilt die normale Gewinnregel.
M.PREFERRED_WEARER={[0x174]=3}
-- Waffe -> Traeger (Charakter-ID). Todesschwert bewusst nicht (Maxim langsam, hinderlich im Endkampf).
-- 01.12. [Nutzer]: "so vielen Charakteren wie moeglich eine anziehen, auch parallel" - Todesschwert 0x045
-- an Maxim (0), Todesrute/Hackebeil an Artea (3). Laut ROM traegt sonst niemand in der Gruppe eine.
M.WEAPON_WEARER={[0x045]=0,[0x07D]=3,[0x092]=3}
function M.plan_team(items,o,options)
    options=options or {}
    local first=options.first_open or 1
    local pairs_list={}
    local pref=options.preferred or M.PREFERRED_WEARER
    local present={}
    for _,c in ipairs(o.party) do if c.valid~=false then present[c.id]=true end end
    for index,c in ipairs(o.party) do
        if index>=first and c.valid~=false then
            for _,slot in ipairs({M.RING_SLOT,M.JEWEL_SLOT}) do
                local current=c.equipment[slot] and c.equipment[slot].id or 0
                local cur=items[current]
                if current==0 or cur and not cur.cursed then
                    local base=M.score(cur,c,options.weights,options.ip)
                    for id,qty in pairs(o.inventory) do
                        local it=items[id]
                        local owner=pref[id]
                        local reserved=owner and present[owner] and M.wearable(it,owner)
                        if qty>0 and it and it.slot==slot and not it.cursed and M.wearable(it,c.id)
                            and not (reserved and owner~=c.id) then
                            local gain=M.score(it,c,options.weights,options.ip)-base
                            if reserved and owner==c.id then gain=gain+1000 end
                            if gain>(options.min_gain or 1) then
                                pairs_list[#pairs_list+1]={member=index,char_id=c.id,slot=slot,
                                    from=current,to=id,gain=gain,ip=it.ip}
                            end
                        end
                    end
                end
            end
        end
    end
    -- 29.11. [Nutzer + Speedrun-Blatt]: Todesrute 0x07D / Hackebeil 0x092 gezielt in Arteas Waffenplatz
    -- (Optimal legt sie nie an: ANG 0, verflucht). Nur wenn die getragene Waffe nicht verflucht ist
    -- (sonst unmoeglich) und noch keine Todeswaffe getragen wird. Gleicher Menueweg wie Ringe/Steine,
    -- Waffe = Zeile 1 der Platzliste [Nutzer: Waffen, Ruestung, Schild, Helm, Ring, Stein].
    local ww=options.weapon_wearer or M.WEAPON_WEARER
    for index,c in ipairs(o.party) do
        if index>=first and c.valid~=false then
            local current=c.equipment[1] and c.equipment[1].id or 0
            local cur=items[current]
            if not ww[current] and (current==0 or cur and not cur.cursed) then
                for id,qty in pairs(o.inventory) do
                    local it=items[id]
                    if qty>0 and it and ww[id]==c.id and it.slot==1 and M.wearable(it,c.id) then
                        pairs_list[#pairs_list+1]={member=index,char_id=c.id,slot=1,from=current,to=id,
                            gain=2000,ip=it.ip,deadly=true}
                    end
                end
            end
        end
    end
    table.sort(pairs_list,function(a,b)
        if a.gain~=b.gain then return a.gain>b.gain end
        if a.member~=b.member then return a.member<b.member end
        if a.slot~=b.slot then return a.slot<b.slot end
        return a.to<b.to
    end)
    local left,taken,plan={}, {}, {}
    for id,qty in pairs(o.inventory) do left[id]=qty end
    for _,p in ipairs(pairs_list) do
        local k=p.member*16+p.slot
        if not taken[k] and (left[p.to] or 0)>0 then
            taken[k]=true;left[p.to]=left[p.to]-1
            plan[#plan+1]=p
        end
    end
    return plan
end
-- Best ring/jewel change for one member (1-based index) within the team plan, or nil
-- and a reason. Never selects or removes cursed items and only proposes wearable items.
function M.plan_member(items,o,index,options)
    options=options or {}
    if not o.party[index] then return nil,'no_member' end
    local team={}
    for k,v in pairs(options) do team[k]=v end
    team.first_open=team.first_open or index
    local best
    for _,p in ipairs(M.plan_team(items,o,team)) do
        if p.member==index and (not best or p.gain>best.gain) then best=p end
    end
    if not best then return nil,'no_better_accessory' end
    return best
end
-- Generiert 13.11.2026: IP-ID -> Klasse/Kosten. Kosten [ROM-DE, Tabelle Datei 0x20F11 =
-- $84:8F11, identisch zu US]; Klasse [Strategie] nach Wirkungstexten von Almar's Guides.
M.IP={
    [2]={class='attack_all',cost=48}, -- Stahlsalve / Iron kick [EN]
    [3]={class='debuff',cost=32}, -- Spiegelblock / Mirror block [EN]
    [4]={class='attack_single_strong',cost=128}, -- Abaddon / Zap [EN]
    [6]={class='attack_all',cost=64}, -- Bomber / Bomb attack [EN]
    [7]={class='attack_single',cost=64}, -- Flammenfluss / Flame attack [EN]
    [8]={class='attack_single',cost=96}, -- Donnerschlag / Thunder blast [EN]
    [9]={class='attack_single',cost=96}, -- Wasserfontäne / Water attack [EN]
    [10]={class='attack_single',cost=96}, -- Eisbombe / Ice attack [EN]
    [11]={class='attack_single',cost=96}, -- Lichtkegel / Light attack [EN]
    [12]={class='attack_single',cost=96}, -- Chaosbombe / Dive bomber [EN]
    [14]={class='attack_single_strong',cost=164}, -- Feuerwelle / Blaze attack [EN]
    [15]={class='attack_single_strong',cost=164}, -- Donnerkugel / Thunderball [EN]
    [16]={class='attack_single_strong',cost=164}, -- Atlantis / Aqua attack [EN]
    [17]={class='attack_single_strong',cost=164}, -- Kälteschock / Glacial blast [EN]
    [18]={class='attack_single_strong',cost=164}, -- Götterschlag / Holy energy [EN]
    [19]={class='attack_single_strong',cost=164}, -- Höllenwind / Deadly smash [EN]
    [20]={class='attack_single_strong',cost=164}, -- Drachenherz / Dragon rush [EN]
    [21]={class='hp_eighth',cost=64}, -- Verwüstung / Devastation [EN]
    [22]={class='hp_sixth',cost=128}, -- Schlachtruf / Battlecry [EN]
    [23]={class='hp_quarter',cost=192}, -- Kriegerherz / Battle fury [EN]
    [24]={class='hp_half',cost=255}, -- Todeskuss / Fatal blow [EN]
    [26]={class='debuff',cost=96}, -- Konfusion / Confusion [EN]
    [27]={class='debuff',cost=96}, -- Schlafdorn / Sleep stinger [EN]
    [28]={class='debuff',cost=96}, -- Betäuber / Stun shocker [EN]
    [29]={class='heal_single',cost=32}, -- Superkraft / Re-energize [EN]
    [30]={class='heal_party',cost=64}, -- Gigakraft / Sacred song [EN]
    [31]={class='heal_party',cost=96}, -- Egokraft 1 / Divine cure [EN]
    [32]={class='heal_party',cost=96}, -- Egokraft 2 / Sudden cure [EN]
    [33]={class='heal_party',cost=128}, -- Egokraft 3 / Holy healing [EN]
    [34]={class='heal_party',cost=164}, -- Egokraft 4 / Crisis cure [EN]
    [35]={class='mp_restore',cost=128}, -- Magiestaub / Magic cure [EN]
    [36]={class='mp_restore',cost=192}, -- Magiegestein / Magic healing [EN]
    [37]={class='mp_restore',cost=255}, -- Magieberg / Magic rebirth [EN]
    [38]={class='status_cure',cost=64}, -- Wunderschlaf / Revival sleep [EN]
    [39]={class='heal_single',cost=128}, -- Heilschlaf / Recovery [EN]
    [40]={class='status_cure',cost=16}, -- Elixier / Paralysis cure [EN]
    [41]={class='status_cure',cost=16}, -- Gegengift / Antidote [EN]
    [42]={class='status_cure',cost=16}, -- Antistop / Free magic [EN]
    [44]={class='status_cure',cost=16}, -- Hahnenschrei / Reawaken [EN]
    [45]={class='heal_party_full',cost=255}, -- Kraftwelle / Wave motion [EN]
    [46]={class='revive',cost=164}, -- Vitaminpille / Reviver [EN]
    [47]={class='revive',cost=224}, -- Jungbrunnen / Rebirth [EN] [01.12. AC ip.htm: Rebirth: ein Ziel 100 % KP + Wiederbeleben]
    [48]={class='heal_party_full',cost=192}, -- Kraftquelle / Rejuvenation [EN] [01.12. AC ip.htm: Rejuvenation: 50 % KP + alle wiederbeleben]
    [49]={class='heal_party_full',cost=255}, -- Kraftbrunnen / Regeneration [EN] [01.12. AC ip.htm: Regeneration: 100 % KP + alle wiederbeleben]
    [50]={class='buff',cost=32}, -- Löwenherz / Battle lust [EN]
    [51]={class='buff',cost=64}, -- Multipein / Beserker [EN]
    [52]={class='buff',cost=32}, -- Eisenwand / Ironclad [EN]
    [53]={class='buff',cost=64}, -- Schutzschild / Forcefield [EN]
    [54]={class='buff',cost=32}, -- Tempo / Fleet [EN]
    [55]={class='buff',cost=64}, -- Multitempo / Quicksilver [EN]
    [56]={class='buff',cost=32}, -- Geistesblitz / Lightbulb [EN]
    [58]={class='buff',cost=32}, -- Auraschutz / Spell repel [EN]
    [59]={class='buff',cost=64}, -- Auramantel / Aura protect [EN]
    [60]={class='debuff',cost=128}, -- Kraftsog / Menace [EN]
    [61]={class='debuff',cost=192}, -- Terrorsog / Weaponweak [EN]
    [62]={class='debuff',cost=255}, -- Höllensog / Swordsplitter [EN]
    [63]={class='debuff',cost=128}, -- Schmerzgriff / Weakpoint [EN]
    [64]={class='debuff',cost=192}, -- Dämonensog / Meltdown [EN]
    [66]={class='debuff',cost=128}, -- Schleifer / Sluggish [EN]
    [67]={class='debuff',cost=196}, -- Schleicher / Slow [EN]
    [68]={class='debuff',cost=128}, -- Kopfbohrer / Forgetful [EN]
    [69]={class='debuff',cost=196}, -- Kopfwurm / Dimwit [EN]
    [70]={class='debuff',cost=128}, -- Zauberwut / Spellstruck [EN]
    [71]={class='debuff',cost=196}, -- Zauberwut 2 / Vulnerable [EN]
    [72]={class='attack_single',cost=64}, -- Blitz / Bolt [EN]
    [73]={class='attack_single_strong',cost=128}, -- Donner / Thunder [EN]
    [74]={class='attack_single',cost=64}, -- Glutball / Fireball [EN]
    [75]={class='attack_single_strong',cost=128}, -- Phönix / Firebird [EN]
    [76]={class='attack_single',cost=64}, -- Aquata / Vortex [EN]
    [77]={class='attack_single_strong',cost=128}, -- Drache / Dragon [EN]
    [78]={class='attack_single',cost=64}, -- Tornado / Blizzard [EN]
    [79]={class='attack_single_strong',cost=128}, -- Frostfee / Ice..... [EN]
    [80]={class='instant_death',cost=64}, -- Focus / Perish [EN]
    [81]={class='instant_death',cost=128}, -- Terror / Destroy [EN]
    [82]={class='debuff',cost=32}, -- Trauma / Dread [EN]
    [83]={class='debuff',cost=32}, -- Trickser / Deflect [EN]
    [84]={class='buff',cost=32}, -- Speedy / Fake [EN]
    [85]={class='buff',cost=32}, -- Furie / Trick [EN]
    [86]={class='debuff',cost=32}, -- Konfusion / Confuse [EN]
    [87]={class='buff',cost=32}, -- Panzer / Bravery [EN]
    [88]={class='buff',cost=64}, -- Courage / Courage [EN]
    [89]={class='buff',cost=32}, -- Spiegel / Mirror [EN]
    [90]={class='heal_single',cost=64}, -- Stärker / Stronger [EN]
    [91]={class='heal_single',cost=128}, -- Champion / Champion [EN]
    [92]={class='attack_all_strong',cost=224}, -- Feuersturm / Firestorm [EN]
    [93]={class='attack_all_strong',cost=224}, -- Donnerschrei / Thundershriek [EN]
    [94]={class='attack_all_strong',cost=224}, -- Sturzbach / Torrent [EN]
    [95]={class='attack_all_strong',cost=224}, -- Frostbeule / Arctic freeze [EN]
    [96]={class='attack_all_strong',cost=224}, -- Propeller / Swoop [EN]
    [97]={class='attack_all_strong',cost=224}, -- Drachenfeuer / Dragonfire [EN]
    [98]={class='attack_all_strong',cost=224}, -- Himmelskraft / Celestial [EN]
    [99]={class='heal_party',cost=64}, -- Zwergenkraft / Healing [EN]
    [100]={class='heal_party',cost=128}, -- Megakraft / Power healing [EN]
    [101]={class='heal_party_full',cost=196}, -- Wunderzauber / Miracle [EN]
    [102]={class='heal_party_full',cost=255}, -- Phönixkraft / Phoenix [EN]
    [103]={class='instant_death',cost=128}, -- Ninja / Ninja [EN]
    [104]={class='attack_single',cost=128}, -- Samurai / Samurai [EN]
    [105]={class='attack_single_strong',cost=164}, -- Feuerhauch / Incendiary [EN]
    [106]={class='attack_single_strong',cost=164}, -- Frostfluch / Frost [EN]
    [107]={class='attack_single_strong',cost=164}, -- Elektroschock / Voltage bolt [EN]
    [108]={class='attack_single_strong',cost=164}, -- Erdstoss / Groundshock [EN]
    [109]={class='attack_single_strong',cost=164}, -- Finsternis / Gloomy [EN]
    [110]={class='attack_single',cost=128}, -- Satansbiß / Bite [EN]
    [111]={class='attack_single',cost=96}, -- Raserei / Frenzy [EN]
    [112]={class='attack_single',cost=32}, -- Vampirkuß / Vampire [EN]
    [113]={class='attack_single',cost=128}, -- Chaoskralle / Dive [EN]
    [114]={class='debuff',cost=128}, -- Paralyse / Immobilize [EN]
    [115]={class='attack_all',cost=128}, -- Terrorrute / Tail attack [EN]
    [116]={class='attack_single_strong',cost=128}, -- Springflut / Tidal wave [EN]
    [117]={class='attack_single_strong',cost=128}, -- Schattenmacht / Dark force [EN]
    [118]={class='attack_single',cost=164}, -- Schädelhieb / Head attack [EN]
    [119]={class='attack_all_strong',cost=164}, -- Magmawirbel / Magma blast [EN] [01.12. AC ip.htm: Magma Blast: alle Gegner]
    [120]={class='attack_single_strong',cost=196}, -- Amokwüter / Triple attack [EN]
    [121]={class='attack_all_strong',cost=196}, -- Multischlag / Combo attack [EN] [01.12. AC ip.htm: Combo Attack: alle Gegner]
    [122]={class='attack_all_strong',cost=196}, -- Dunkelspuk / Gloomsplash [EN] [01.12. AC ip.htm: Gloomsplash: alle Gegner]
    [123]={class='attack_all_strong',cost=196}, -- Juwelenstaub / Diamond dust [EN] [01.12. AC ip.htm: Diamond Dust: alle Gegner]
    [124]={class='attack_all_strong',cost=224}, -- Sternenstaub / Stardust blow [EN] [01.12. AC ip.htm: Stardust Blow: alle Gegner]
    [125]={class='hp_eighth',cost=164}, -- Wirbelaxt / Ax attack [EN]
    [126]={class='attack_all',cost=96}, -- Stachelstich / Scissor slash [EN]
    [127]={class='attack_all',cost=128}, -- Würger / Twister [EN]
    [128]={class='attack_all_strong',cost=96}, -- Schock / Flash [EN] [01.12. AC ip.htm: Flash (Licht-Juwel): alle Gegner]
    [129]={class='attack_single',cost=96}, -- Dampfhammer / Dash [EN]
    [130]={class='debuff',cost=96}, -- Do-Re-Mi / Do-re-mi [EN]
    [131]={class='attack_all',cost=164}, -- Zehnfüssler / Ten-legger [EN]
    [132]={class='attack_single_strong',cost=128}, -- Berserker / Buster attack [EN]
    [133]={class='attack_all',cost=20}, -- Megabeben / Mega quake [EN]
    [134]={class='debuff',cost=64}, -- Spinnennetz / Spiderweb [EN]
    [136]={class='immunity',cost=128}, -- Wunderwand / Miracle care [EN] [01.12. AC ip.htm: Miracle Care: immun gegen allen Schaden]
    [137]={class='buff',cost=128}, -- Flammenwand / Flame guard [EN]
    [138]={class='buff',cost=128}, -- Donnerwand / Thunder guard [EN]
    [140]={class='buff',cost=128}, -- Eiswand / Ice guard [EN]
    [141]={class='buff',cost=128}, -- Kraftwand / Power guard [EN]
    [142]={class='buff',cost=128}, -- Schattenwand / Shadow guard [EN]
    [143]={class='buff',cost=128}, -- Lichtwand / Light guard [EN]
    [144]={class='buff',cost=255}, -- Flammenwall / Flameblock [EN]
    [145]={class='buff',cost=255}, -- Donnerwall / Thunderblock [EN]
    [146]={class='buff',cost=255}, -- Wasserwall / Water screen [EN]
    [147]={class='buff',cost=255}, -- Eiswall / Holy shield [EN]
    [148]={class='immunity',cost=255}, -- Eisenwall / Iron barrier [EN] [01.12. AC ip.htm: Iron Barrier: immun gegen physischen Schaden]
    [149]={class='buff',cost=255}, -- Götterdamm / Dark mist [EN]
    [150]={class='buff',cost=255}, -- Götterwall / Holy wall [EN]
    [151]={class='buff',cost=164}, -- Flammensalto / Flame return [EN]
    [152]={class='buff',cost=164}, -- Donnersalto / Thunderturn [EN]
    [153]={class='buff',cost=164}, -- Aquasalto / Aqua mirror [EN]
    [154]={class='buff',cost=164}, -- Eissalto / Ice mirror [EN]
    [155]={class='buff',cost=164}, -- Dunkelsalto / Dark mirror [EN]
    [156]={class='buff',cost=164}, -- Lichtsalto / Holy mirror [EN]
    [157]={class='buff',cost=164}, -- Bumerang / Boomerang [EN]
    [158]={class='buff',cost=214}, -- Judowirbel / Anger mirror [EN]
    [159]={class='immunity',cost=255}, -- Judomeister / Brilliance [EN] [01.12. AC ip.htm: Brilliance: reflektiert physischen Schaden x2]
    [160]={class='attack_all_strong',cost=255}, -- Phönixwind / Phoenix blow [EN]
    [161]={class='attack_all_strong',cost=255}, -- Wolkenbruch / Skysplitter [EN]
    [162]={class='attack_all_strong',cost=255}, -- Flut / Flood [EN]
    [163]={class='attack_all_strong',cost=255}, -- Polarstern / Deep freeze [EN]
    [164]={class='attack_all_strong',cost=255}, -- Knisterbrand / Sizzle [EN]
    [165]={class='debuff',cost=8}, -- Kriegertrick / Hardboiled [EN]
    [166]={class='attack_all_strong',cost=255}, -- Krakenschlag / Octo-strike [EN]
    [168]={class='buff',cost=128}, -- Ahnenkraft / Ancient power [EN]
}
return M
