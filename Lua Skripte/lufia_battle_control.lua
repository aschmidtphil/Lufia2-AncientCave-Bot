-- Kampfcontroller (15.11.2026). Nur Eingaben, schreibt nie in den Spiel-RAM.
-- Wird von der Kampfschleife VOR jedem blinden A gefragt. Steht das Befehlsrad einer
-- Figur in Grundstellung, waehlt er eine von drei Sonderaktionen oder gibt 'attack'
-- zurueck (dann drueckt die alte Schleife wie bisher A).
--
-- Speicher [DE gemessen, Lernaufnahme battle_learn_20261115_122548, 158 Abbilder]:
--   0x00D5/D6  Datensatz der Figur, die gerade eingegeben wird (= Zeiger aus 0x0A80)
--   0x1BE8     Eingabeschritt 0..3
--   0x0024     0xB6 Befehlsrad/Liste, 0x82 Ziel ein Gegner, 0x81 Gegner umschaltbar,
--              0x01 Party umschaltbar (Staerker), 0x02 Party ein Ziel
--   0x0026     im Befehlsrad: 3 Grundstellung, 0 Zauberliste, 6 Zorn, 9 Item;
--              in der Zielwahl: Zielcursor
--   0x0027     Zielseite 0x80 Gegner, 0x00 Party
--   0x0012     Listenindex (Zauberliste zweispaltig: Index = Platz im Zauber-Array +0x96)
--   0x0014     Zeile; in der Zorn-Liste die Ausruestungsslotnummer 0..5
--   0x1BB3/7/B/F  0xFF je Partyziel, wenn "alle" markiert ist (beide Staerker-auf-alle)
--   0x1BCB/CF/D3/D7/DB/DF  0xFF je Gegnerziel nach R in Modus 0x81 [DE, battle_learn_
--              20261115_163609: zweimal, vor R alle 0]
--   0x0A6E+2i  Gegnerdatensatz; +0x50 Art, +0x11 KP [DE, Monitor-Kern]
-- Tastenwege [Nutzer]: oben halten + A = Zauber, unten halten + A = Zorn, L/R = alle.
local M={}
M.WHEEL=0xB6
M.TARGET_ENEMY,M.TARGET_ENEMY_ALL,M.TARGET_PARTY_ALL,M.TARGET_PARTY=0x82,0x81,0x01,0x02
M.CMD_NEUTRAL,M.CMD_SPELL,M.CMD_IP,M.CMD_ITEM=3,0,6,9
M.PARTY_SELECTED={0x1BB3,0x1BB7,0x1BBB,0x1BBF}
-- Heilzauber auf alle [US-IDs]: Strong 0x19, Stronger 0x1A, Champion 0x1B. Sog = Absorb 0x12.
M.HEAL_ALL={{id=0x1B,mp=16,name='Champion'},{id=0x1A,mp=8,name='Staerker'},{id=0x19,mp=3,name='Strong'}}
M.ABSORB=0x12
M.ENEMY_SELECTED={0x1BCB,0x1BCF,0x1BD3,0x1BD7,0x1BDB,0x1BDF}
-- Klotz-Zauber auf alle Gegner. 0x08 [US-Name Dragon; deutscher Name nicht geraten]: Artea,
-- 22 MP je Wurf (79>57>35), toetet Lavaklotz 10 KP und Azurklotz 20 KP, nicht Motzklotz 30 KP [DE].
M.CORE_SPELLS={{id=0x08,mp=22,name='Zauber 08'}}
M.CORE_IDS={[167]=true,[168]=true,[169]=true,[170]=true} -- 167-169 DE benannt, 170 US-Hypothese
-- 22.11. [Nutzer]: gegen diese Arten wirkt der Hauptzauberer den teuersten bezahlbaren Angriffszauber
-- auf alle (ausser er muss heilen). 172 = Gigatruhe [DE-Kampfdatensatz, Name aus dem Recorder].
M.AOE_SPECIES={[172]=true}
-- 29.11. Element je Angriffszauber [US-Reihenfolge, DE-Zaubertabelle in gleicher Folge: Schock/Blitz/Donner,
-- Funke/Glutball/Phoenix, Tropfen/Aquata/Drache, Sturm/Tornado/Frostfee, Noddaba/Abaddon].
M.SPELL_ELEMENT={[0x00]='Thunder',[0x01]='Thunder',[0x02]='Thunder',[0x03]='Fire',[0x04]='Fire',[0x05]='Fire',
    [0x06]='Water',[0x07]='Water',[0x08]='Water',[0x09]='Ice',[0x0A]='Ice',[0x0B]='Ice',[0x1F]='Light',[0x20]='Light'}
-- Todeswaffen [DE-ROM]: Todesschwert 0x045, Todesrute 0x07D, Hackebeil 0x092 (ANG 0/20, nur Sofort-Tod).
M.DEADLY_WEAPONS={[0x045]=true,[0x07D]=true,[0x092]=true}
M.IP_ATTACK={attack_all=true,attack_all_strong=true,hp_half=true,hp_quarter=true,
    hp_sixth=true,hp_eighth=true,attack_single=true,attack_single_strong=true}

local function word(r,a) return r(a)+256*r(a+1) end

function M.new(ctx,options)
    -- 22.11. [Nutzer]: Gruppenheilung ab 2 Figuren unter 70 % oder einer unter 40 %.
    -- IP nur ab ip_min_enemies Gegnern oder gegen laut Gefahrengedaechtnis gefaehrliche/unbekannte
    -- Trupps. Sog nur bei hoechstens absorb_max_enemies Gegnern und harmlosem Trupp; die anderen
    -- blocken solange (Rechts+A [Nutzer bestaetigt]); Ende ab absorb_stop_fraction MP.
    local cfg={press_frames=3,release_frames=18,wait_frames=240,stable_frames=6,
        hold_frames=4,heal_member=0.70,heal_critical=0.40,heal_min_injured=2,
        absorb_mp_fraction=0.30,absorb_min_mp=2,absorb_stop_fraction=0.70,absorb_max_enemies=2,
        absorb_max_rounds=6,absorb_max_fails=2,ip_min_enemies=3,danger_loss=0.20,
        -- 28.11. [Nutzer, Ninja Etage 44]: gegen toedliche Trupps (erwarteter Verlust ab allout_loss)
        -- alles raushauen: staerkster bezahlbarer Angriffszauber auf alle (Heilreserve bleibt),
        -- dazu wie bisher Heilen auf alle und Zornattacken. nil = aus.
        allout_loss=0.30,
        -- 29.11. [Nutzer]: auch gegen schnelle Arten (Ninja/Meuchler ~1,8 Felder je Bewegung) alles raushauen,
        -- unabhaengig vom Gefahrengedaechtnis (Meuchler galten nicht als toedlich, Etage 37 verloren).
        allout_fast=1.5,
        confirm_retries=2,max_disables=3,max_list_steps=12,enabled=true,
        use_heal=true,use_ip=true,use_absorb=true,use_core=true,use_block=true}
    for k,v in pairs(options or {}) do cfg[k]=v end
    local self={enabled=cfg.enabled,disabled_reason=nil,stats={heal=0,ip=0,absorb=0,core=0,aborted=0},
        last=nil,settings=cfg}
    local r=ctx.read8
    local round_heal=nil -- Runde, in der schon ein Heilzauber eingegeben wurde
    local round_core=nil -- Runde, in der schon ein Klotz-Zauber eingegeben wurde
    local round,last_step=0,nil
    local function emit(kind,details) if ctx.emit then ctx.emit(kind,details) end end
    local function fail(reason) error(reason,0) end
    local sog={active=false,rounds=0,fails=0,last_mp=nil,ptr=nil,off=false,last_round=nil}
    local disables=0
    local no_mp={} -- 22.11.: Arten, bei denen Sog zweimal nichts brachte (fuer den ganzen Lauf)
    -- Kampfbeginn: Rundenzaehler und Sog-Zustand zuruecksetzen. 22.11.: Ein bestaetigter
    -- Eingabefehler schaltet den Controller nur noch fuer diesen Kampf ab (Laeufe 160002/175522:
    -- vorher fuer den ganzen Lauf, danach keine Heilung und keine IP mehr). Hoechstens
    -- max_disables Abschaltungen je Lauf, danach bleibt er aus.
    function self.begin_battle()
        round,last_step,round_heal,round_core=0,nil,nil,nil
        sog={active=false,rounds=0,fails=0,last_mp=nil,ptr=nil,off=false,last_round=nil}
        if not self.enabled and self.disabled_reason and disables<cfg.max_disables then
            self.enabled=true
            emit('battle_control_on','after='..tostring(self.disabled_reason)..';disables='..disables)
            self.disabled_reason=nil
        end
    end
    local function disable(reason)
        self.enabled=false;self.disabled_reason=reason;disables=disables+1
        emit('battle_control_off',string.format('%s;disables=%d',tostring(reason),disables))
    end

    local function snapshot()
        return {ptr=word(r,0xD5),step=r(0x1BE8),mode=r(0x24),cmd=r(0x26),side=r(0x27),
            index=r(0x12),row=r(0x14)}
    end
    function self.party()
        local out={}
        for i=0,math.min(r(0x0A7A),4)-1 do
            local id=r(0x0A7B+i);local p=word(r,0x0A80+2*i)
            if id<=6 and p==0x0BAD+id*0xBE then
                local c={id=id,ptr=p,hp=word(r,p+0x11),max_hp=word(r,p+0x25),mp=word(r,p+0x13),
                    max_mp=word(r,p+0x27),status=r(p+0x0F),ip=r(p+0xBC),spells={},equipment={}}
                c.fallen=c.hp==0 or math.floor(c.status/4)%2==1
                for j=0,35 do local s=r(p+0x96+j);if s~=0xFF then c.spells[#c.spells+1]=s end end
                for j=0,5 do c.equipment[j]=word(r,p+0x66+2*j)%0x200 end
                out[#out+1]=c
            end
        end
        return out
    end
    -- Lebende Gegner mit Art-ID (nur im Kampf sinnvoll).
    function self.enemies()
        local out={}
        for i=0,5 do
            local p=word(r,0x0A6E+2*i)
            if p>=0x0BAD and p<=0x1C00 then
                local hp=word(r,p+0x11)
                if hp>0 then out[#out+1]={slot=i,species=r(p+0x50),hp=hp} end
            end
        end
        return out
    end
    -- Befehlsrad einer Partyfigur in Grundstellung?
    function self.at_wheel()
        if not ctx.battle() then return nil end
        local s=snapshot()
        if s.mode~=M.WHEEL or s.cmd~=M.CMD_NEUTRAL or s.step>3 then return nil end
        for _,c in ipairs(self.party()) do if c.ptr==s.ptr then return s,c end end
        return nil
    end
    local function target_mode(m)
        return m==M.TARGET_ENEMY or m==M.TARGET_ENEMY_ALL or m==M.TARGET_PARTY_ALL or m==M.TARGET_PARTY
    end
    -- 22.11. Lauf 115546 (Etage 29): in 15 Eingabezyklen nur 2 Entscheidungen, weil das blinde
    -- A oft kam, bevor das Befehlsrad der naechsten Figur stand. Hoechstens n Frames warten,
    -- bis ein Rad in Grundstellung ('wheel') oder eine Zielwahl ('target') offen ist.
    function self.await_input(n)
        for _=1,n or 40 do
            if not ctx.battle() then return nil end
            if self.at_wheel() then return 'wheel' end
            if target_mode(r(0x24)) then return 'target' end
            ctx.frame({})
        end
        return nil
    end
    local function step(pad)
        if not ctx.battle() then fail('battle_ended') end
        ctx.frame(pad or {})
    end
    local function idle(n) for _=1,n do step({}) end end
    local function wait(pred,reason)
        local stable=0
        for _=1,cfg.wait_frames do
            if pred() then stable=stable+1 else stable=0 end
            if stable>=cfg.stable_frames then return end
            step({})
        end
        local s=snapshot()
        fail(string.format('%s mode=%02X cmd=%d side=%02X idx=%d row=%d step=%d ptr=%04X',reason,
            s.mode,s.cmd,s.side,s.index,s.row,s.step,s.ptr))
    end
    local function tap(button,hold_dir)
        local s=snapshot()
        emit('battle_input',string.format('%s%s;mode=%02X;cmd=%d;idx=%d;row=%d;step=%d;ptr=%04X',
            hold_dir and (hold_dir..'+') or '',button,s.mode,s.cmd,s.index,s.row,s.step,s.ptr))
        if hold_dir then
            for _=1,cfg.hold_frames do step({[hold_dir]=true}) end
            for _=1,cfg.press_frames do step({[hold_dir]=true,[button]=true}) end
        else
            for _=1,cfg.press_frames do step({[button]=true}) end
        end
        idle(cfg.release_frames)
    end
    local function same_member(s,origin) return s.ptr==origin.ptr and s.step==origin.step end
    -- Eingabe dieser Figur abgeschlossen: naechste Figur oder Ausfuehrung.
    local function left_member(origin)
        if not ctx.battle() then return true end
        local s=snapshot()
        if not same_member(s,origin) then return true end
        -- Letzte Figur der Runde: Zeiger/Schritt koennen stehen bleiben, der Modus verlaesst
        -- aber alle Eingabemodi (Lernaufnahme Abbild 125: 0x57, Zeiger 1B8C).
        return s.mode~=M.WHEEL and s.mode~=M.TARGET_ENEMY and s.mode~=M.TARGET_ENEMY_ALL
            and s.mode~=M.TARGET_PARTY_ALL and s.mode~=M.TARGET_PARTY
    end
    local function back_to_wheel(origin)
        for _=1,4 do
            local s=snapshot()
            if same_member(s,origin) and s.mode==M.WHEEL and s.cmd==M.CMD_NEUTRAL then return true end
            if not same_member(s,origin) then return false end
            tap('B')
            local ok=pcall(wait,function()
                local n=snapshot()
                return not same_member(n,origin) or n.mode==M.WHEEL and n.cmd==M.CMD_NEUTRAL
            end,'abort_wait')
            if not ok then idle(10) end
        end
        local s=snapshot()
        return same_member(s,origin) and s.mode==M.WHEEL and s.cmd==M.CMD_NEUTRAL
    end
    -- Listencursor (0x0012) auf target bringen; jeder Schritt muss den Index aendern.
    local function seek(target,columns,reason)
        for _=1,cfg.max_list_steps do
            local now=r(0x12)
            if now==target then return end
            local dir
            if columns==2 then
                local tr,nr=math.floor(target/2),math.floor(now/2)
                if tr~=nr then dir=tr>nr and 'Down' or 'Up'
                else dir=target>now and 'Right' or 'Left' end
            else dir=target>now and 'Down' or 'Up' end
            tap(dir)
            wait(function() return r(0x12)~=now end,reason..'_cursor_stalled')
        end
        if r(0x12)~=target then fail(reason..'_seek_limit') end
    end

    -- Lage des Trupps: Zahl lebender Gegner, erwarteter Gruppenschaden laut Gedaechtnis, unbekannte Arten.
    -- Ohne ctx.battle_danger (alte Aufrufer/Tests) gilt der Trupp als gefaehrlich (IP wie bisher)
    -- und zugleich als sog-tauglich (Verhalten wie bisher).
    function self.threat()
        local list=self.enemies()
        local ids={}
        for _,e in ipairs(list) do ids[#ids+1]=e.species end
        if not ctx.battle_danger then return {n=#list,dangerous=true,harmless=true} end
        local loss,unknown=ctx.battle_danger(ids)
        unknown=unknown or #ids
        local dangerous=unknown>0 or (loss or 0)>=cfg.danger_loss
        return {n=#list,loss=loss,unknown=unknown,dangerous=dangerous,harmless=not dangerous}
    end
    -- Entscheidung [Strategie]. Liefert {kind=...} oder nil (= normaler Angriff).
    function self.decide(s,c)
        local party=self.party()
        local living,injured,critical,deficit=0,0,false,0
        for _,p in ipairs(party) do
            if not p.fallen and p.max_hp>0 then
                living=living+1
                local f=p.hp/p.max_hp
                if f<cfg.heal_member then injured=injured+1 end
                if f<cfg.heal_critical then critical=true end
                deficit=deficit+(p.max_hp-p.hp)
            end
        end
        if s.step==0 and last_step~=0 then round=round+1 end
        last_step=s.step
        local function index_of(id)
            for k,sp in ipairs(c.spells) do if sp==id then return k-1 end end
        end
        -- 1. Heilzauber auf alle: mehrere Verletzte oder einer kritisch, hoechstens einmal je Runde.
        if cfg.use_heal and round_heal~=round and (injured>=cfg.heal_min_injured or critical and living>1) then
            for _,sp in ipairs(M.HEAL_ALL) do
                local k=index_of(sp.id)
                if k and c.mp>=sp.mp and (sp.id~=0x1B or deficit>=300) then
                    return {kind='heal_all',spell=sp,index=k,reason=string.format('injured=%d;critical=%s',injured,tostring(critical))}
                end
            end
        end
        -- 2. Klotz (Cores fliehen) oder Gigatruhe im Kampf: Angriffszauber auf alle Gegner,
        -- hoechstens einmal je Runde. 22.11.: Mit der deutschen Zaubertabelle (ctx.spell_info) der
        -- teuerste bezahlbare Angriffszauber auf alle, gewirkt von dem Kundigen mit den meisten Max-MP;
        -- eine Gruppenheilung bleibt bezahlbar. Ohne Tabelle wie bisher nur Zauber 0x08.
        if cfg.use_core and round_core~=round then
            local cores,special=0,0
            for _,e in ipairs(self.enemies()) do
                if M.CORE_IDS[e.species] then cores=cores+1 end
                if M.AOE_SPECIES[e.species] then special=special+1 end
            end
            local allout=false
            if cfg.allout_loss and ctx.spell_info and cores==0 and special==0 then
                local t=self.threat()
                allout=t.loss~=nil and t.loss>=cfg.allout_loss
                if not allout and cfg.allout_fast and ctx.enemy_fast then
                    local ids={}
                    for _,e in ipairs(self.enemies()) do ids[#ids+1]=e.species end
                    local sp=ctx.enemy_fast(ids)
                    allout=sp~=nil and sp>=cfg.allout_fast
                end
            end
            if cores>0 or special>0 or allout then
                local reason=string.format('cores=%d;special=%d;allout=%d',cores,special,allout and 1 or 0)
                if ctx.spell_info then
                    local function usable(m)
                        local best,heal_cost=nil,nil
                        for _,id in ipairs(m.spells) do
                            local info=ctx.spell_info(id)
                            if info and info.attack and info.all and info.target>=0x50 then
                                if not best or info.mp>best.mp then best=info end
                            end
                        end
                        for _,sp in ipairs(M.HEAL_ALL) do
                            for _,id in ipairs(m.spells) do
                                if id==sp.id and (not heal_cost or sp.mp<heal_cost) then heal_cost=sp.mp end
                            end
                        end
                        return best~=nil,heal_cost or 0
                    end
                    local caster
                    for _,m in ipairs(party) do
                        if not m.fallen and usable(m) and (not caster or m.max_mp>caster.max_mp) then caster=m end
                    end
                    if caster and caster.ptr==c.ptr then
                        local _,reserve=usable(c)
                        local pick=self.pick_attack_spell(c,reserve)
                        if pick then
                            return {kind='core',spell={id=pick.id,mp=pick.mp,name=pick.name},index=index_of(pick.id),
                                reason=reason..';mp='..c.mp..';elem='..tostring(pick.element_factor or 1)}
                        end
                    end
                elseif cores>0 then
                    for _,sp in ipairs(M.CORE_SPELLS) do
                        local k=index_of(sp.id)
                        if k and c.mp>=sp.mp then
                            return {kind='core',spell=sp,index=k,reason=reason}
                        end
                    end
                end
            end
        end
        local threat=self.threat()
        -- 3. Sog: Heiler mit Absorb und wenig MP, hoechstens absorb_max_enemies Gegner, harmloser
        -- Trupp. Start unter absorb_mp_fraction, Ende ab absorb_stop_fraction (Hysterese), nach
        -- absorb_max_rounds Runden oder wenn Sog zweimal keine MP brachte (Gegner ohne MP).
        -- Der Sog-Entschluss gilt fuer die ganze Gruppe: Maxim gibt vor Artea ein und muss
        -- schon wissen, dass er blocken soll. Sog-Figur = lebender Heiler mit Absorb, wenigste MP.
        local function knows_sp(m,id)
            for _,x in ipairs(m.spells) do if x==id then return true end end
            return false
        end
        local absorber
        for _,m in ipairs(party) do
            if sog.active and m.ptr==sog.ptr then absorber=m;break end
            if not sog.active and not m.fallen and m.max_mp>0 and knows_sp(m,M.ABSORB) then
                local heals=false
                for _,sp in ipairs(M.HEAL_ALL) do if knows_sp(m,sp.id) then heals=true end end
                if heals and (not absorber or m.mp/m.max_mp<absorber.mp/absorber.max_mp) then absorber=m end
            end
        end
        local all_dry=threat.n>0
        for _,e in ipairs(self.enemies()) do if not no_mp[e.species] then all_dry=false end end
        local sog_ok=cfg.use_absorb and not sog.off and threat.harmless and threat.n>0
            and threat.n<=cfg.absorb_max_enemies and absorber~=nil and not absorber.fallen and not all_dry
        -- Wirkung pruefen, sobald eine neue Runde begonnen hat (MP nach dem letzten Sog).
        if sog.active and absorber and sog.last_round and sog.last_round~=round then
            if sog.last_mp and absorber.mp<=sog.last_mp then sog.fails=sog.fails+1 end
            sog.last_mp=nil;sog.last_round=nil
        end
        if sog.active and (not sog_ok or sog.fails>=cfg.absorb_max_fails or sog.rounds>=cfg.absorb_max_rounds
            or absorber.mp>=absorber.max_mp*cfg.absorb_stop_fraction or absorber.mp<cfg.absorb_min_mp) then
            if sog.fails>=cfg.absorb_max_fails or sog.rounds>=cfg.absorb_max_rounds then sog.off=true end
            if sog.fails>=cfg.absorb_max_fails then
                for _,e in ipairs(self.enemies()) do no_mp[e.species]=true end
            end
            sog.active=false
            emit('absorb_end',string.format('mp=%s;rounds=%d;fails=%d',
                absorber and (absorber.mp..'/'..absorber.max_mp) or '-',sog.rounds,sog.fails))
        end
        if not sog.active and sog_ok and absorber.mp<absorber.max_mp*cfg.absorb_mp_fraction
            and absorber.mp>=cfg.absorb_min_mp then
            sog.active,sog.ptr=true,absorber.ptr
            emit('absorb_start',string.format('id=%d;mp=%d/%d;enemies=%d',absorber.id,absorber.mp,absorber.max_mp,threat.n))
        end
        local k_abs=index_of(M.ABSORB)
        if sog.active and sog.ptr==c.ptr and k_abs then
            return {kind='absorb',index=k_abs,reason=string.format('mp=%d/%d;enemies=%d',c.mp,c.max_mp,threat.n)}
        end
        -- 4. Andere blocken, solange Sog laeuft (der Kampf soll nicht vorher enden).
        if sog.active and sog.ptr~=c.ptr and cfg.use_block then
            return {kind='block',reason='absorb_active'}
        end
        -- 5. Zorn-Attacke, sobald die Anzeige die Kosten deckt - nur ab ip_min_enemies Gegnern
        -- oder gegen einen gefaehrlichen/unbekannten Trupp [Nutzer 22.11.].
        if cfg.use_ip and ctx.ip_of and (threat.dangerous or threat.n>=cfg.ip_min_enemies) then
            local best
            for slot=0,5 do
                local item=c.equipment[slot]
                local ip=item and item~=0 and ctx.ip_of(item)
                if ip and ip.cost and ip.cost<=c.ip and M.IP_ATTACK[ip.class] then
                    local v=(ctx.ip_value and ctx.ip_value(ip)) or ip.cost
                    if not best or v>best.value then best={slot=slot,ip=ip,value=v} end
                end
            end
            if best then return {kind='ip',slot=best.slot,ip=best.ip,reason='gauge='..c.ip} end
        end
        -- 6. [Nutzer 29.11. + Referenz]: Figur mit Todeswaffe (ANG 0/20) gegen einen Trupp, der nur aus
        -- gegen Sofort-Tod immunen Gegnern besteht: normaler Angriff waere wirkungslos. Dann Angriffszauber
        -- auf alle (Heilreserve bleibt), sonst blocken.
        if ctx.death_immune and M.DEADLY_WEAPONS[c.equipment[0] or 0] then
            local list=self.enemies()
            local all_immune=#list>0
            for _,e in ipairs(list) do if not ctx.death_immune(e.species) then all_immune=false end end
            if all_immune then
                local reserve=0
                for _,sp in ipairs(M.HEAL_ALL) do
                    if index_of(sp.id) and (reserve==0 or sp.mp<reserve) then reserve=sp.mp end
                end
                local pick=ctx.spell_info and self.pick_attack_spell(c,reserve)
                if pick and cfg.use_core then
                    return {kind='core',spell={id=pick.id,mp=pick.mp,name=pick.name},index=index_of(pick.id),
                        reason='deadly_vs_immune;mp='..c.mp}
                end
                if cfg.use_block then return {kind='block',reason='deadly_vs_immune'} end
            end
        end
        return nil
    end
    -- 29.11. Staerkster bezahlbarer Angriffszauber auf alle, gewichtet mit den Elementschwaechen der
    -- lebenden Gegner (ctx.element_factor: 2 je Schwaeche, 0.5 je Resistenz, 0 bei Immunitaet).
    -- Ohne Faktorquelle wie bisher: hoechste MP-Kosten.
    function self.pick_attack_spell(c,reserve)
        local list=self.enemies()
        local pick,best
        for _,id in ipairs(c.spells) do
            local info=ctx.spell_info and ctx.spell_info(id)
            if info and info.attack and info.all and info.target>=0x50 and c.mp>=info.mp+(reserve or 0) then
                local f=1
                local el=M.SPELL_ELEMENT[id]
                if ctx.element_factor and el and #list>0 then
                    f=0
                    for _,e in ipairs(list) do f=f+ctx.element_factor(e.species,el) end
                    f=f/#list
                end
                local score=info.mp*f
                if not best or score>best or score==best and info.mp>pick.mp then
                    pick={id=info.id,mp=info.mp,name=info.name,element_factor=f};best=score
                end
            end
        end
        if pick and best<=0 then return nil end
        return pick
    end

    local function heal_all(origin,plan)
        tap('A','Up')
        wait(function() local n=snapshot();return same_member(n,origin) and n.mode==M.WHEEL and n.cmd==M.CMD_SPELL end,'spell_list_missing')
        seek(plan.index,2,'spell')
        if r(0x12)~=plan.index then fail('spell_index_mismatch') end
        tap('A')
        wait(function() local n=snapshot();return same_member(n,origin) and n.mode==M.TARGET_PARTY_ALL and n.side==0 end,'party_target_missing')
        -- 29.11. Messmodus: Zielmarken der Gruppe VOR R (zeigt die Einzelauswahl? -> Wiederbeleben im Kampf).
        do
            local pm={}
            for _,a in ipairs(M.PARTY_SELECTED) do pm[#pm+1]=string.format('%02X',r(a)) end
            emit('party_target_probe',string.format('cursor=%d;pmark=%s;ptr=%04X',r(0x26),table.concat(pm,'/'),origin.ptr))
        end
        local function all_marked()
            local n=0
            for _,a in ipairs(M.PARTY_SELECTED) do if r(a)==0xFF then n=n+1 end end
            return n>=math.min(#self.party(),#M.PARTY_SELECTED)
        end
        for _=1,2 do
            if all_marked() then break end
            tap('R');idle(6)
        end
        if not all_marked() then fail('all_targets_not_marked') end
        return 'confirm'
    end
    local function ip_attack(origin,plan)
        tap('A','Down')
        wait(function() local n=snapshot();return same_member(n,origin) and n.mode==M.WHEEL and n.cmd==M.CMD_IP end,'ip_list_missing')
        for _=1,cfg.max_list_steps do
            local now=r(0x14)
            if now==plan.slot then break end
            tap(plan.slot>now and 'Down' or 'Up')
            wait(function() return r(0x14)~=now end,'ip_cursor_stalled')
        end
        if r(0x14)~=plan.slot then fail('ip_slot_mismatch') end
        return 'confirm_any'
    end
    local function absorb(origin,plan)
        tap('A','Up')
        wait(function() local n=snapshot();return same_member(n,origin) and n.mode==M.WHEEL and n.cmd==M.CMD_SPELL end,'spell_list_missing')
        seek(plan.index,2,'spell')
        if r(0x12)~=plan.index then fail('spell_index_mismatch') end
        tap('A')
        wait(function() local n=snapshot();return same_member(n,origin) and (n.mode==M.TARGET_ENEMY or n.mode==M.TARGET_ENEMY_ALL) and n.side==0x80 end,'enemy_target_missing')
        return 'confirm'
    end

    -- Blocken [Nutzer 22.11.: A fuers Kampfmenue, rechts halten + A; im Spiel vom Nutzer bestaetigt,
    -- gleiches Rad wie links+A Item, oben+A Zauber, unten+A Zorn]. Das Rechts+A
    -- ist selbst die Bestaetigung; danach muss die Figur ihre Eingabe verlassen.
    local function block(origin)
        tap('A','Right')
        return 'done'
    end

    local function core_spell(origin,plan)
        tap('A','Up')
        wait(function() local n=snapshot();return same_member(n,origin) and n.mode==M.WHEEL and n.cmd==M.CMD_SPELL end,'spell_list_missing')
        seek(plan.index,2,'spell')
        if r(0x12)~=plan.index then fail('spell_index_mismatch') end
        tap('A')
        -- Nur umschaltbare Gegnerwahl (0x81) zulassen; Einzelziel (0x82) waere der falsche Zauber.
        wait(function() local n=snapshot();return same_member(n,origin) and n.mode==M.TARGET_ENEMY_ALL and n.side==0x80 end,'enemy_all_target_missing')
        local function all_marked()
            for _,a in ipairs(M.ENEMY_SELECTED) do if r(a)~=0xFF then return false end end
            return true
        end
        for _=1,2 do
            if all_marked() then break end
            tap('R');idle(6)
        end
        if not all_marked() then fail('all_enemies_not_marked') end
        return 'confirm'
    end

    -- Haupteinstieg: 'acted', 'attack' oder 'skipped'.
    function self.turn()
        if not self.enabled then return 'skipped' end
        local s,c=self.at_wheel()
        if not s then return 'skipped' end
        local plan=self.decide(s,c)
        if not plan then return 'attack' end
        local origin=s
        local name=(plan.kind=='heal_all' or plan.kind=='core') and plan.spell.name or plan.kind=='ip' and ('slot '..plan.slot)
            or plan.kind=='block' and 'Blocken' or 'Sog'
        emit('battle_plan',string.format('id=%d;kind=%s;what=%s;%s',c.id,plan.kind,name,plan.reason or ''))
        local confirmed=false
        local ok,err=pcall(function()
            local mode
            if plan.kind=='heal_all' then mode=heal_all(origin,plan)
            elseif plan.kind=='ip' then mode=ip_attack(origin,plan)
            elseif plan.kind=='core' then mode=core_spell(origin,plan)
            elseif plan.kind=='block' then mode=block(origin)
            else mode=absorb(origin,plan) end
            confirmed=true
            if mode~='done' then tap('A') end
            if mode=='confirm_any' then
                -- IP: entweder direkt fertig (z. B. trifft alle) oder Gegnerziel -> Standardziel.
                local deadline=0
                while not left_member(origin) and deadline<cfg.wait_frames do
                    local n=snapshot()
                    if n.mode==M.TARGET_ENEMY or n.mode==M.TARGET_ENEMY_ALL then tap('A') break end
                    step({});deadline=deadline+1
                end
            end
            -- 22.11. Laeufe 160002/175522: Bestaetigungs-A in der Zielwahl (0x81) verschluckt.
            -- Steht dieselbe Figur danach noch in einer Zielwahl, begrenzt erneut A.
            for _=1,cfg.confirm_retries do
                local ok_left=pcall(wait,function() return left_member(origin) end,'input_not_accepted')
                if ok_left then break end
                local n=snapshot()
                if not (same_member(n,origin) and target_mode(n.mode)) then break end
                emit('battle_confirm_retry',string.format('kind=%s;mode=%02X',plan.kind,n.mode))
                tap('A')
            end
            wait(function() return left_member(origin) end,'input_not_accepted')
        end)
        if ok then
            if plan.kind=='heal_all' then round_heal=round end
            if plan.kind=='core' then round_core=round end
            if plan.kind=='absorb' then sog.rounds=sog.rounds+1;sog.last_mp=c.mp;sog.last_round=round end
            local sk=plan.kind=='heal_all' and 'heal' or plan.kind
            self.stats[sk]=(self.stats[sk] or 0)+1
            self.last=name
            emit('battle_action',string.format('id=%d;kind=%s;what=%s',c.id,plan.kind,name))
            return 'acted'
        end
        err=tostring(err)
        if err=='battle_ended' then return 'acted' end
        self.stats.aborted=self.stats.aborted+1
        emit('battle_abort',string.format('id=%d;kind=%s;confirmed=%s;reason=%s',c.id,plan.kind,tostring(confirmed),err))
        if plan.kind=='absorb' then sog.active=false;sog.off=true end
        if confirmed then
            -- Nach dem bestaetigenden A ist der Zustand unklar: Controller fuer diesen Kampf aus.
            disable(err)
            return 'attack'
        end
        if back_to_wheel(origin) then return 'attack' end
        disable('abort_failed '..err)
        return 'attack'
    end
    return self
end
return M
