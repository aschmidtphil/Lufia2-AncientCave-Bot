-- Module: read-only live window + private trace. No frameadvance/joypad/RAM writes.
local source=debug.getinfo(1,'S').source:gsub('^@','')
local folder=source:match('^(.*[/\\])') or './'
-- Stock Lua on Windows may pass UTF-8 paths to an ANSI fopen. Try native first,
-- then Latin-1 filename bytes (German Windows/CP1252); never alter displayed text.
local function legacy_path(p)
    return (p:gsub('\195([\128-\191])',function(c) return string.char(c:byte()+64) end)
             :gsub('\194([\160-\191])',function(c) return c end))
end
local function open_file(p,mode)
    local f,err=io.open(p,mode)
    if not f and package.config:sub(1,1)=='\\' then f,err=io.open(legacy_path(p),mode) end
    return f,err
end
local function load_local(p)
    local f,err=loadfile(p)
    if not f and package.config:sub(1,1)=='\\' then f,err=loadfile(legacy_path(p)) end
    return assert(f,err)()
end
local core=load_local(folder..'lufia_monitor_core.lua')
-- Optional locally researched factual catalogue. The monitor still works without it.
local catalogue=open_file(folder..'../Projektübergabe/local_audit/research/Items.py','rb')
local catalogue_count=0
if catalogue then
    catalogue_count=core.load_catalog(catalogue:read('*a'));catalogue:close()
end
local M={core=core}
local phase_names={field_candidate='Feld (plausibel)',menu_candidate='Menue (Kandidat)',
    interaction_candidate='Feldinteraktion / Truhenmeldung (Kandidat)',
    battle='Kampf',results_candidate='EP / Level-up-Screen (Kandidat)',
    victory_candidate='Sieg / Ergebnis folgt (Kandidat)',
    enemies_down_candidate='Alle Gegner kampfunfaehig (Kandidat)',
    defeat_candidate='Niederlage (Kandidat)',escape_candidate='Flucht (Kandidat)',unknown='Unklar / Laden'}
local function join(t) return table.concat(t,'\r\n') end
local function safe(s) return tostring(s or ''):gsub('[,\r\n]',' ') end
local function hex(v) return string.format('%02X',v) end

function M.new(cfg)
    cfg=cfg or {}
    local self={cfg=cfg,last=nil,plan=nil,routes=nil,last_phase=nil,last_frame=nil,
        next_ui=0,next_sample=0,next_routes=0,notes={},marks={},
        last_field=nil,seq=0,trace_rows=0,logging_error=nil,closed=false,last_enemies=nil}
    local r=cfg.read8 or function(a) return memory.read_u8(a,'WRAM') end
    local function note(text)
        self.notes[#self.notes+1]=text
        if #self.notes>5 then table.remove(self.notes,1) end
    end
    local function now() return cfg.frame and cfg.frame() or emu.framecount() end
    local function event(kind,details,o)
        o=o or self.last
        if not self.log or not o then return end
        self.seq=self.seq+1
        local fields={self.seq,now(),kind,details,o.phase,o.marker,o.text_flags,o.control,
            o.result,o.remaining,o.xp_reward,o.enemy_present,o.enemy_alive,o.enemy_records_valid,
            o.x,o.y,o.floor_raw,o.open_mask,o.service_bank,o.map_id,o.requests,
            table.concat(o.window,':')}
        local ep={};for _,e in ipairs(o.enemies) do ep[#ep+1]=string.format('%04X:%02X:%d',e.ptr,e.status,e.hp) end
        fields[#fields+1]=table.concat(ep,';')
        local pp={};for _,c in ipairs(o.party) do pp[#pp+1]=string.format('%d:%d:%d:%d:%d:%d:%d:%d',c.id,c.hp,c.max_hp,c.mp,c.max_mp,c.level,c.xp,c.status) end
        fields[#fields+1]=table.concat(pp,';')
        fields[#fields+1]=o.actor_flags
        fields[#fields+1]=o.text_control
        fields[#fields+1]=o.notice_flags
        fields[#fields+1]=o.inventory[2] or 0
        fields[#fields+1]=o.menu_cursor
        fields[#fields+1]=o.menu_index
        fields[#fields+1]=o.menu_marked
        fields[#fields+1]=o.menu_record
        fields[#fields+1]=o.menu_mode
        fields[#fields+1]=o.menu_target_column
        fields[#fields+1]=o.menu_target_row
        local cap=o.capsule
        fields[#fields+1]=cap.valid and cap.id or -1
        fields[#fields+1]=cap.form
        fields[#fields+1]=cap.level
        fields[#fields+1]=cap.hp
        fields[#fields+1]=cap.max_hp
        local names={}
        for _,e in ipairs(o.enemies) do
            names[#names+1]=string.format('%d:%d:%s:%s:%d/%d',e.slot,e.species_id,
                tostring(e.species_valid),e.name_valid and e.name or e.name_raw,e.hp,e.max_hp)
        end
        fields[#fields+1]=table.concat(names,';')
        local previews={}
        for _,e in ipairs(o.field_encounters or {}) do
            previews[#previews+1]=e.slot..':'..e.index..':'..e.x..':'..e.y..':'..table.concat(e.ids,'/')
        end
        fields[#fields+1]=table.concat(previews,';')
        fields[#fields+1]=r(0x1F8A3)
        fields[#fields+1]=r(0x1F8A4)
        for i,v in ipairs(fields) do fields[i]=safe(v) end
        local ok,err=self.log:write(table.concat(fields,',')..'\n')
        if not ok then self.logging_error=tostring(err);self.log:close();self.log=nil end
        return ok
    end
    self.event=event
    if cfg.output_dir then
        local base=cfg.output_dir..'/monitor_'..os.date('%Y%m%d_%H%M%S')
        for n=0,999 do
            local prefix=base..string.format('_%03d',n)
            local f=open_file(prefix..'_trace.csv','rb')
            if f then f:close() else
                local out,err=open_file(prefix..'_trace.csv','wb')
                if out then
                    self.log,self.prefix=out,prefix
                    out:write('seq,frame,kind,details,phase,marker,text_flags,control,result,remaining,xp_reward,enemy_present,enemy_alive,enemy_records_valid,x,y,floor_raw,open_mask,service_bank,map_id,field_requests,result_window,enemy_records,party,actor_flags,text_control,notice_flags,kraftwasser,menu_cursor,menu_index,menu_marked,menu_record,menu_mode,menu_target_column,menu_target_row,capsule_id,capsule_form,capsule_level,capsule_hp,capsule_max_hp,enemy_names,field_encounter_candidates,contact_source_candidate,contact_resource_candidate\n')
                    out:flush()
                else self.logging_error=tostring(err) end
                break
            end
        end
        if not self.prefix and not self.logging_error then self.logging_error='Kein freier Dateiname.' end
    end

    function self.mark(tag)
        local o=core.decode(r);self.last=o
        note('Nutzer-Markierung: '..tag)
        event('user_mark',tag,o)
        if self.prefix then
            local base=self.prefix..string.format('_mark_%03d',self.seq)
            local path=base..'_WRAM.bin'
            local exists=open_file(path,'rb')
            if exists then exists:close();note('Snapshotname belegt; kein Ueberschreiben.');return end
            local f,err=open_file(path,'wb')
            if f then
                local good=true
                for off=0,0x1FFFF,512 do
                    local b={};for i=0,511 do b[#b+1]=string.char(r(off+i)) end
                    local ok,why=f:write(table.concat(b))
                    if not ok then good=false;self.logging_error=tostring(why);break end
                end
                f:close()
                if good then event('snapshot',tag..';file='..path:match('[^/\\]+$'),o) end
            else self.logging_error=tostring(err) end
            if self.log then self.log:flush() end
        end
        if tag=='Heilfeld hier (Nutzer)' and o.phase=='field_candidate' then
            self.marks[#self.marks+1]={x=o.x,y=o.y,signature=o.signature}
        end
    end

    function self.set_plan(p)
        self.plan=p
        event('plan',string.format('%s;steps=%d;score=%.1f;safety=%d;unknown20=%s;origin=%d:%d',
            p.action,p.steps,p.score,p.safety,tostring(p.unknown),p.x,p.y))
    end
    function self.reset(reason)
        self.last_field,self.routes,self.plan=nil,nil,nil
        self.previous_capsule=nil
        self.last_enemies=nil
        self.marks={};self.last_phase=nil;self.previous_party=nil;self.next_ui=0;self.next_routes=0;self.next_sample=0
        note('Beobachtung zurueckgesetzt: '..reason)
        event('reset',reason)
    end

    local function make_ui()
        if cfg.ui==false or not forms then return end
        self.form=forms.newform(1060,950,cfg.title or 'Lufia II - Live-Monitor',function() self.closed=true end)
        local function box(title,x,y,w,h)
            forms.label(self.form,title,x,y,w,22)
            local b=forms.textbox(self.form,'',w,h,nil,x,y+24,true,true,'Vertical')
            forms.setproperty(b,'ReadOnly',true)
            return b
        end
        self.party_box=box('PARTY - KP: Referenzteam gemessen; weitere Werte: Forschung',12,10,500,238)
        self.decision_box=box('BOT-ENTSCHEIDUNG UND KAMPFPHASE',530,10,500,238)
        self.resource_box=box('VORRAETE, HEILZAUBER UND VERSORGUNG',12,282,1018,135)
        self.enemy_box=box('GEGNER - lokalisierte Namen aus dem Kampf-RAM',12,452,1018,85)
        self.chest_box=box('ETAGENANGEBOT - Zusatzweg zur Treppe und aktuelle Gegnernaehe',12,568,1018,177)
        local tags={'Kampf','EP-Screen','Level-up','Feld','Flucht','Heilfeld hier (Nutzer)'}
        for i,tag in ipairs(tags) do
            local label=tag
            forms.button(self.form,label,function() self.mark(label) end,12+(i-1)*170,790,165,30)
        end
        -- 29.11. [Nutzer]: Knopf "Bot Pause / Weiter" entfernt (brachte den Bot meist zum Absturz).
        forms.label(self.form,'Markierung = sichtbaren Zustand bezeugen + privaten WRAM-Snapshot sichern. Keine Spieleingabe.',12,829,1020,22)
        self.footer=forms.label(self.form,'',12,862,1018,54)
    end
    -- 14.11.: Dashboard auf einer Zeichenflaeche. Hoher Kontrast, mind. 10-pt-Schrift,
    -- Farbe immer zusaetzlich zu Text/Zahl (nie allein bedeutungstragend).
    -- Faellt bei fehlender Zeichen-API automatisch auf die klassische Textansicht zurueck.
    local C={}
    local function color(name,r_,g,b)
        local ok,c=pcall(forms.createcolor,r_,g,b,255)
        C[name]=ok and c or (0xFF000000+r_*65536+g*256+b)
    end
    local function ascii(t)
        t=tostring(t or '')
        return (t:gsub('\195\164','ae'):gsub('\195\182','oe'):gsub('\195\188','ue'):gsub('\195\159','ss')
            :gsub('\195\132','Ae'):gsub('\195\150','Oe'):gsub('\195\156','Ue'):gsub('[\128-\255]','?'))
    end
    local DE={[2]='Kraftwasser',[3]='Krafttrank',[4]='Kraftsirup',[5]='Zauberkrug',[6]='Zaubertrank',
        [7]='Zaubersirup',[8]='Heiltrank',[9]='Heilsirup',[0x11]='Lebenssaft',[0x12]='Zaubersaft',
        [0x13]='Kraftsaft',[0x14]='Speedysaft',[0x15]='Psychosaft',[0x16]='Mutschub',[0x1F]='Nebelball'}
    local function item_de(context,id)
        local names=context.item_names_de
        return names and names[id] or DE[id] or core.item_name(id)
    end
    -- 29.11. [Nutzer]: Go-Modus / Todeswaffen / Fluchheiler im Monitor hervorheben. Namen aus der DE-ROM
    -- (Itemtabelle 0xF5ED5, Zaubertabelle 0x19FAAB); Auswahl laut Checkliste in lufia_loot_values.lua.
    local GO={dekar=0x054,deadly={0x07D,0x092},sword=0x045,curse=0x02C,hydra=0x174,
        finisher={0x066,0x067,0x06B,0x06C,0x06D,0x16E,0x174,0x17F,0x052,0x05B,0x05E,0x061},finisher_spell=0x20,trick=0x14,
        heal={0x1A,0x1B},revive={0x1D,0x1E}}
    local DE_NAMES={[0x054]='Dekarschwert',[0x07D]='Todesrute',[0x092]='Hackebeil',[0x045]='Todesschwert',
        [0x02C]='Fluchheiler',[0x066]='Ahnenschwert',[0x067]='Echsenex',[0x06B]='Mythenklinge',[0x06C]='Gadesklinge',
        [0x06D]='Zenitschwert',[0x16E]='Krebsstein',[0x174]='Hydrastein',[0x17F]='Gorgonstein',
        [0x052]='Silberdegen',[0x05B]='Feuersaebel',[0x05E]='Nebeldegen',[0x061]='Tektoschwert'}
    local DE_SPELLS={[0x14]='Furie',[0x1A]='Staerker',[0x1B]='Champion',[0x1D]='Helfer',[0x1E]='Valor',[0x20]='Abaddon',
        [0x09]='Sturm',[0x0A]='Tornado',[0x0B]='Frostfee'}
    local GO_ITEM={}
    for _,id in ipairs(GO.deadly) do GO_ITEM[id]='deadly' end
    GO_ITEM[GO.sword]='deadly';GO_ITEM[GO.curse]='curse';GO_ITEM[GO.dekar]='go'
    for _,id in ipairs(GO.finisher) do GO_ITEM[id]='go' end
    local GO_SPELL={[0x20]='go',[0x14]='go',[0x1A]='go',[0x1B]='go',[0x1D]='go',[0x1E]='go'}
    local function go_name(context,id) return DE_NAMES[id] or item_de(context,id) end
    -- Wo ist das Item? 'Artea traegt' / 'Beutel x2' / nil
    local function where(o,id)
        for _,c in ipairs(o.party or {}) do
            for _,e in ipairs(c.equipment or {}) do if e.id==id then return c.name..' traegt' end end
        end
        local q=(o.inventory or {})[id] or 0
        return q>0 and ('Beutel x'..q) or nil
    end
    local function knows(o,id)
        for _,c in ipairs(o.party or {}) do for _,s in ipairs(c.spells or {}) do if s==id then return c.name end end end
        return nil
    end
    local function make_dashboard()
        if cfg.ui==false or cfg.classic_ui or not forms or not forms.pictureBox then return false end
        color('bg',250,250,252);color('ink',20,24,31);color('muted',84,92,104);color('line',200,206,214)
        color('card',255,255,255);color('head',22,48,92);color('white',255,255,255)
        color('good',30,110,48);color('warn',176,84,0);color('bad',176,32,32);color('ko',110,110,118)
        color('mp',22,92,170);color('ip',112,40,150);color('track',226,230,236);color('pause',196,120,0)
        color('note',255,247,214)
        -- 29.11.: Hervorhebung Todeswaffen (violett), Go-Modus (gold), erfuellt (gruen), fehlt (grau).
        color('deadly',120,30,160);color('deadlybg',240,228,250);color('gold',150,104,0);color('goldbg',255,240,190)
        color('donebg',220,242,224);color('missbg',236,238,242)
        -- 14.11.: BizHawk malt ohne Angabe einen grauen Texthintergrund; transparent setzen.
        local okc,clear=pcall(forms.createcolor,0,0,0,0)
        C.clear=okc and clear or 0x00000000
        -- 22.11.: fester Kampfbereich unten (y 690-846), damit das Layout im Kampf gleich bleibt.
        -- 29.11. [Nutzer]: Knoepfe "Bot Pause / Weiter" (Absturzgefahr) und "Kampf-Snapshot" (nicht mehr
        -- gebraucht) entfernt; der Platz geht an das Go-Modus-Feld. Nur Anzeige, keine Spieleingabe.
        self.form=forms.newform(1080,985,cfg.title or 'Lufia II - Ahnenhoehlen-Bot',function() self.closed=true end)
        self.canvas=forms.pictureBox(self.form,8,8,1048,902)
        pcall(forms.setDefaultTextBackground,self.canvas,C.clear)
        self.footer=forms.label(self.form,'',8,914,1048,30)
        self.dashboard=true
        return true
    end
    local function make_any()
        local ok,res=pcall(make_dashboard)
        if ok and res then return end
        if self.form then pcall(forms.destroy,self.form);self.form=nil end
        self.dashboard=false
        make_ui()
    end
    local ok,err=pcall(make_any)
    if not ok then self.closed=true;note('Fenster nicht verfuegbar: '..tostring(err)) end

    local function text(x,y,msg,col,size,style)
        forms.drawText(self.canvas,x,y,ascii(msg),col or C.ink,C.clear,size or 11,'Segoe UI',style or 'Regular')
    end
    local function rect(x,y,w,h,fill,line) forms.drawRectangle(self.canvas,x,y,w,h,line or fill,fill) end
    local function bar(x,y,w,h,fraction,col,label)
        rect(x,y,w,h,C.track,C.line)
        local f=math.max(0,math.min(1,fraction or 0))
        if f>0 then rect(x,y,math.max(2,math.floor(w*f)),h,col) end
        if label then text(x+w+8,y-2,label,C.ink,11,'Bold') end
    end
    local function hp_color(f) return f>=0.6 and C.good or f>=0.35 and C.warn or C.bad end
    local function hp_word(f) return f>=0.6 and 'gut' or f>=0.35 and 'mittel' or 'kritisch' end
    local function clock(sec)
        sec=math.max(0,sec or 0)
        return string.format('%d:%02d:%02d',math.floor(sec/3600),math.floor(sec/60)%60,sec%60)
    end
    local friendly={floor_start='Neue Etage',chest_opened='Truhe geoeffnet',battle_start='Kampf beginnt',
        battle_end='Kampf vorbei',heal_use='Geheilt',revive_use='Wiederbelebt',mp_use='MP aufgefuellt',
        stat_use='Stat-Item benutzt',spell_use='Heilzauber',accessory_equipped='Angelegt (Ring/Stein/Todeswaffe)',
        formation_end='Formation gesetzt',formation_fault='Formation: Fehler',level_behind='Unter Stufenziel: jagen',
        target_probe='Messung Zielwahl',
        equipment_end='Optimal geprueft',heal_tile_used='Heilfeld benutzt',heal_tile_target='Heilfeld angesteuert',
        stop_no_path='KEIN WEG - Stopp',stop_error='STOPP',heal_fault='Versorgung: Fehler',
        equipment_fault='Ausruestung: Fehler',accessory_fault='Ring/Stein: Fehler',navigation_recovery='Schleifenschutz',
        mp_fault='MP-Item: Fehler',stat_fault='Stat-Item: Fehler',revive_fault='Wiederbelebung: Fehler',
        cure_use='Gegengift gegeben',cure_fault='Gegengift: Fehler',spell_fault='Heilzauber: Fehler',
        spell_subset_unsupported='Teilauswahl abgeschaltet'}
    local alarm={stop_no_path=true,stop_error=true,heal_fault=true,equipment_fault=true,accessory_fault=true,
        mp_fault=true,stat_fault=true,revive_fault=true}
    local function short(kind,details)
        details=details or ''
        if kind=='chest_opened' then return (details:match(';([^;]*);received') or '') end
        if kind=='heal_use' or kind=='revive_use' then return 'KP '..(details:match('hp=(%d+>%d+)') or '') end
        if kind=='mp_use' then return 'MP '..(details:match('mp=(%d+>%d+)') or '') end
        if kind=='accessory_equipped' then return details:match('slot=%d+;[^;]*') or '' end
        if kind=='battle_start' or kind=='battle_end' or kind=='floor_start' then return '' end
        return details:sub(1,60)
    end

    local function render_dashboard(o)
        local context=cfg.context and cfg.context() or {}
        local W=1048
        forms.clear(self.canvas,C.bg)
        rect(0,0,W,58,C.head)
        local abs=context.start_dungeon_floor and context.floor and (context.start_dungeon_floor+context.floor-1)
            or (o.floor_raw>1 and o.floor_raw-1) or nil
        text(16,8,'Etage '..(abs and tostring(abs) or '?'),C.white,22,'Bold')
        text(190,8,string.format('Start Etage %s   |   %s Etagen in diesem Lauf   |   Ziel %s',
            tostring(context.start_dungeon_floor or '?'),tostring(context.floor or '?'),
            tostring(context.target_dungeon_floor or 99)),C.white,12)
        local best=context.best_floor
        text(190,30,best and string.format('Bestwert bisher: Etage %d%s',best,
            abs and abs>best and ((context.start_dungeon_floor or 1)<=1 and '   -> NEUER REKORD!'
                or '   (Start ab Speicherstand - zaehlt nicht)') or '') or 'Bestwert bisher: noch keiner gespeichert',C.white,12,'Bold')
        local status,scol='FELD',C.good
        if context.final then status,scol='BEENDET',C.ko
        elseif context.manual_pause then status,scol='PAUSE (manuell)',C.pause
        elseif o.battle then status,scol='KAMPF',C.bad
        elseif o.phase=='menu_candidate' then status,scol='MENUE',C.mp
        elseif o.phase~='field_candidate' then status,scol='LADEN / TEXT',C.ko end
        -- 22.11. [Nutzer: bei 400 % wechselt die Anzeige zu oft]: FELD/MENUE/LADEN erst nach drei
        -- gleichen Bildern umschalten; KAMPF, PAUSE und BEENDET sofort.
        local urgent=status=='KAMPF' or status=='BEENDET' or status=='PAUSE (manuell)'
        if urgent or not self.shown_status then
            self.shown_status,self.shown_col,self.pending_status,self.pending_n=status,scol,nil,0
        elseif status~=self.shown_status then
            if self.pending_status==status then self.pending_n=self.pending_n+1 else self.pending_status,self.pending_n=status,1 end
            if self.pending_n>=3 or self.shown_status=='KAMPF' and status=='FELD' then
                self.shown_status,self.shown_col,self.pending_status,self.pending_n=status,scol,nil,0
            end
        else self.pending_status,self.pending_n=nil,0 end
        status,scol=self.shown_status,self.shown_col
        rect(W-236,10,224,38,scol,C.white)
        text(W-224,16,status,C.white,15,'Bold')
        local counts=context.run_counts or {}
        local opened=counts.chest_opened or 0
        local levels,n=0,0
        for _,c in ipairs(o.party) do if c.extended_valid then levels=levels+c.level;n=n+1 end end
        text(16,66,string.format('Laufzeit %s     Kaempfe %d     Truhen geoeffnet %d     Level (Schnitt) %s',
            clock(context.run_started and os.time()-context.run_started),context.battles or 0,opened,
            n>0 and string.format('%.0f',levels/n) or '?'),C.ink,12,'Bold')
        -- 05.12. [Nutzer]: Serienstand direkt sichtbar ("Serie von 10, momentaner Lauf: 7/10").
        local se=context.series
        if se and se.ep then
            text(W-236,66,se.total and se.total>0 and string.format('Serie: Lauf %d/%d',se.ep,se.total)
                or string.format('Serie: Lauf %d',se.ep),C.ink,12,'Bold')
        end
        local cw=252
        for i=1,4 do
            local x=8+(i-1)*(cw+8);local y=96
            rect(x,y,cw,150,C.card,C.line)
            local c=o.party[i]
            if c then
                local fallen=c.hp==0 or core.bit(c.status,2)
                local f=c.max_hp>0 and c.hp/c.max_hp or 0
                text(x+10,y+6,c.name,C.ink,14,'Bold')
                text(x+cw-70,y+10,c.extended_valid and ('Lv '..c.level) or 'Lv ?',C.muted,11,'Bold')
                text(x+10,y+36,'KP',C.muted,10,'Bold')
                if fallen then
                    bar(x+36,y+38,110,16,0,C.ko,'K.O.')
                else
                    bar(x+36,y+38,110,16,f,hp_color(f),string.format('%d/%d',c.hp,c.max_hp))
                    text(x+36,y+56,hp_word(f),hp_color(f),9,'Bold')
                end
                text(x+10,y+74,'MP',C.muted,10,'Bold')
                if c.max_mp>0 then bar(x+36,y+76,110,12,c.mp/c.max_mp,C.mp,string.format('%d/%d',c.mp,c.max_mp))
                else text(x+36,y+74,'keine MP',C.muted,10) end
                local ip=c.ptr and r(c.ptr+0xBC) or 0
                text(x+10,y+96,'Zorn',C.muted,10,'Bold')
                bar(x+50,y+98,96,12,ip/255,C.ip,ip>=255 and 'VOLL' or tostring(ip))
                local wid=c.equipment[1] and c.equipment[1].id or 0
                local weapon=wid~=0 and go_name(context,wid) or '-'
                if GO_ITEM[wid]=='deadly' then
                    rect(x+6,y+116,cw-12,22,C.deadlybg,C.deadly)
                    text(x+10,y+119,'TODESWAFFE: '..weapon,C.deadly,10,'Bold')
                elseif GO_ITEM[wid]=='go' then
                    rect(x+6,y+116,cw-12,22,C.goldbg,C.gold)
                    text(x+10,y+119,'Go-Modus: '..weapon,C.gold,10,'Bold')
                else
                    text(x+10,y+120,'Waffe: '..weapon,C.muted,10)
                end
            else
                text(x+10,y+6,'(leer)',C.muted,12)
            end
        end
        local px,py,pw,ph=8,258,516,262
        rect(px,py,pw,ph,C.card,C.line)
        text(px+10,py+6,'Diese Etage',C.ink,14,'Bold')
        local goal='Treppe'
        local plan=self.plan
        if plan and plan.signature==o.signature then goal=plan.action..'  ('..plan.steps..' Schritte)' end
        text(px+10,py+34,'Ziel: '..goal,C.ink,11,'Bold')
        local hx,hy=r(0x1E6AD),r(0x1E6AE)
        local heal='keins auf dieser Etage'
        if not (hx==0xFF and hy==0xFF) then
            heal=string.format('bei %d,%d',hx,hy)
            for k in pairs(context.heal_tiles_used or {}) do if k:find(':'..hx..':'..hy..'$') then heal=heal..' - benutzt' end end
        end
        text(px+10,py+56,'Heilfeld: '..heal,C.ink,11)
        -- 22.11.: Gegnergruppen zaehlt core.field_encounters (o.field_encounters gab es nie -> immer 0).
        -- Feldwerte werden zwischengespeichert und im Kampf/Text weiter angezeigt (ruhiges Layout).
        local fc=self.floor_cache
        if o.phase=='field_candidate' then
            local okf,list=pcall(core.field_encounters,r,o)
            local n=0;if okf and type(list)=='table' then n=#list end
            fc={floor=o.floor_raw,enemies=n,chests=o.chests_valid and o.chests or (fc and fc.floor==o.floor_raw and fc.chests) or nil}
            self.floor_cache=fc
        elseif fc and fc.floor~=o.floor_raw then fc=nil end
        text(px+10,py+78,'Gegnergruppen auf der Karte: '..(fc and tostring(fc.enemies) or '?')
            ..(o.phase~='field_candidate' and fc and '  (Stand Feld)' or ''),C.ink,11)
        text(px+10,py+104,'Truhen',C.muted,11,'Bold')
        local y=py+124
        if fc and fc.chests then
            for _,c in ipairs(fc.chests) do
                if y>py+ph-22 then break end
                local ranked=context.loot and context.loot.ranks and context.loot.ranks[c.index]
                local name=c.kind=='spell' and (DE_SPELLS[c.id] or core.spell_name(c.id)) or go_name(context,c.id)
                local state_txt=c.open and 'offen' or (ranked and string.format('Wert %.0f',ranked.value) or 'zu')
                local selected=context.loot and context.loot.selected==c.index and not c.open
                local col=c.open and C.muted or selected and C.mp or C.ink
                -- 29.11.: Todeswaffen / Fluchheiler (violett) und Go-Modus-Teile (gold) hervorheben.
                local tag=c.kind=='spell' and GO_SPELL[c.id] or c.kind~='spell' and GO_ITEM[c.id]
                if tag and not c.open then
                    local deadly=tag=='deadly' or tag=='curse'
                    rect(px+4,y-2,pw-8,19,deadly and C.deadlybg or C.goldbg,deadly and C.deadly or C.gold)
                    col=deadly and C.deadly or C.gold
                    name='!! '..name
                end
                text(px+10,y,string.format('%s#%d %s%s',selected and '> ' or '   ',c.index,c.blue and 'BLAU  ' or '',name),
                    col,10,c.open and 'Regular' or 'Bold')
                text(px+pw-110,y,state_txt,col,10)
                y=y+19
            end
        else text(px+10,y,'(nur im Feld lesbar)',C.muted,10) end
        local qx=532;rect(qx,py,pw,ph,C.card,C.line)
        text(qx+10,py+6,'Vorraete',C.ink,14,'Bold')
        -- 24.11. [Nutzer]: Wunsch des Kapselmonsters zum Abgleich mit dem Kapselmenue (RAM 7E:11AD, US-Adresse).
        local cap=o.capsule
        if cap and cap.wants and cap.id<=6 then
            local have=o.inventory[cap.wants] or 0
            -- 24.11. [DE, Snapshots 221948]: nach dem Laden steht 7E:11AD auf 0 (Menue zeigte Minirock);
            -- nach dem ersten Kampf 0x0112 = Leinenhelm, wie im Menue. 0 heisst also "noch nicht gelesen".
            if cap.wants>0 then
                text(qx+120,py+10,string.format('Kapsel moechte: %s%s   Leiste %d/32',item_de(context,cap.wants),
                    have>0 and ('  (haben '..have..')') or '',cap.meter or 0),have>0 and C.good or C.ink,10,'Bold')
            else
                text(qx+120,py+10,'Kapsel moechte: noch unbekannt (nach dem naechsten Kampf)',C.muted,10)
            end
        end
        local function line_items(label,ids,yy,warn_if_empty)
            local parts={}
            for _,id in ipairs(ids) do
                local q=o.inventory[id] or 0
                if q>0 then parts[#parts+1]=item_de(context,id)..' x'..q end
            end
            text(qx+10,yy,label,C.muted,10,'Bold')
            if #parts==0 and warn_if_empty then
                rect(qx+120,yy-2,pw-130,20,C.note,C.warn)
                text(qx+126,yy,'! keine vorhanden',C.bad,10,'Bold')
            else
                text(qx+120,yy,#parts>0 and table.concat(parts,', ') or '-',C.ink,10)
            end
        end
        line_items('KP-Heilung',{2,3,4},py+36,true)
        line_items('Wiederbeleben',{8,9},py+60,true)
        line_items('MP',{5,6,7},py+84,false)
        line_items('Stat-Items',{0x11,0x12,0x13,0x14,0x15,0x16},py+108,false)
        line_items('Flucht',{0x1F},py+132,false)
        text(qx+10,py+160,'Heilzauber',C.muted,10,'Bold')
        local yy=py+180
        for _,c in ipairs(o.party) do
            local ss={};for _,id in ipairs(c.healing_spells or {}) do ss[#ss+1]=(core.spells[id] or ('0x'..hex(id))) end
            text(qx+20,yy,c.name..': '..(#ss>0 and table.concat(ss,', ') or '-'),C.ink,10)
            yy=yy+18
        end
        -- 29.11. [Nutzer] Go-Modus-Feld: Checkliste fuer den Endgegner, Todeswaffen, Fluchheiler, Finisher.
        do
            local gy=528;rect(8,gy,W-16,114,C.card,C.gold)
            text(18,gy+6,'Go-Modus (Ausruestung fuer den Endgegner)',C.gold,14,'Bold')
            local fin_n,fin_names=0,{}
            for _,id in ipairs(GO.finisher) do
                local w=where(o,id)
                if w then fin_n=fin_n+1;fin_names[#fin_names+1]=go_name(context,id)..' ('..w..')' end
            end
            local ab=knows(o,GO.finisher_spell)
            if ab then fin_n=fin_n+1;fin_names[#fin_names+1]='Abaddon ('..ab..')' end
            local dk=where(o,GO.dekar)
            local dw;for _,id in ipairs(GO.deadly) do dw=dw or (where(o,id) and (go_name(context,id)..' - '..where(o,id))) end
            local hs;for _,id in ipairs(GO.heal) do hs=hs or (knows(o,id) and DE_SPELLS[id]) end
            local rs;for _,id in ipairs(GO.revive) do rs=rs or (knows(o,id) and DE_SPELLS[id]) end
            local capf=o.capsule and o.capsule.form or 0
            local items={{'Dekarschwert',dk},{'Todeswaffe',dw},{string.format('Finisher %d/2',math.min(fin_n,2)),fin_n>=2},
                {'Heilzauber',hs},{'Belebezauber',rs},{'Kapsel Stufe '..capf..'/4',capf>=4}}
            local done=0
            for k,it in ipairs(items) do
                local ok=it[2] and true or false
                if ok then done=done+1 end
                local cx=18+(k-1)*170
                rect(cx,gy+32,162,24,ok and C.donebg or C.missbg,ok and C.good or C.line)
                text(cx+6,gy+36,(ok and 'OK  ' or '--  ')..it[1],ok and C.good or C.muted,10,'Bold')
            end
            text(W-200,gy+8,string.format('Checkliste %d/%d',done,#items),done==#items and C.good or C.ink,12,'Bold')
            -- Zeile 2: Todeswaffen und Fluchheiler (violett).
            local dparts={}
            for _,id in ipairs({GO.deadly[1],GO.deadly[2],GO.sword}) do
                local w=where(o,id);if w then dparts[#dparts+1]=go_name(context,id)..' ('..w..')' end
            end
            local curse=(o.inventory or {})[GO.curse] or 0
            rect(18,gy+62,W-36,22,#dparts>0 and C.deadlybg or C.card,C.deadly)
            text(24,gy+65,'Todeswaffen: '..(#dparts>0 and table.concat(dparts,', ') or 'keine')..'     Fluchheiler: '
                ..(curse>0 and ('x'..curse) or 'keiner'),C.deadly,10,'Bold')
            -- Zeile 3: Finisher, Hydrastein, Furie (gold).
            local fu=knows(o,GO.trick)
            text(24,gy+90,'Finisher: '..(#fin_names>0 and table.concat(fin_names,', ') or 'noch keiner')
                ..(fu and ('     Furie ('..fu..')') or ''),#fin_names>0 and C.gold or C.muted,10,'Bold')
        end
        local ey=650;rect(8,ey,W-16,104,C.card,C.line)
        text(18,ey+6,'Letzte Ereignisse',C.ink,13,'Bold')
        local shown,yv={},ey+28
        local recent=context.recent_events or {}
        for k=#recent,1,-1 do
            local e=recent[k]
            if friendly[e.kind] then shown[#shown+1]=e end
            if #shown>=4 then break end
        end
        for _,e in ipairs(shown) do
            local col=alarm[e.kind] and C.bad or C.ink
            text(18,yv,os.date('%H:%M:%S',e.time),C.muted,10)
            text(96,yv,'Etage '..tostring(e.floor),C.muted,10)
            text(170,yv,friendly[e.kind]..'  '..short(e.kind,e.details),col,10,alarm[e.kind] and 'Bold' or 'Regular')
            yv=yv+18
        end
        if #shown==0 then text(18,yv,'Noch keine Ereignisse.',C.muted,10) end
        -- 22.11. Kampfbereich (immer sichtbar): im Kampf Gegner mit KP, Gefahr aus dem Gedaechtnis und
        -- wer laut Zugwarteschlange gerade handelt (7E:00D5 -> 7E:1B8C, DE bestaetigt); sonst der letzte Kampf.
        local by=760;rect(8,by,W-16,140,o.battle and C.note or C.card,o.battle and C.bad or C.line)
        if o.battle then
            text(18,by+6,'Kampf laeuft',C.bad,14,'Bold')
            local qp=r(0xD5)+256*r(0xD6)
            local actor=(qp>=0x1B8C and qp<0x1B8C+36 and (qp-0x1B8C)%3==0) and r(qp) or nil
            local acting_slot
            if actor and actor>=0x80 and actor~=0xFF then
                for sl=0,5 do if actor-0x80==2^sl then acting_slot=sl end end
            end
            local who=actor==nil and 'Eingabe / Animation' or acting_slot and ('Gegner Platz '..acting_slot)
                or actor==0x10 and 'Kapselmonster' or actor==0xFF and '-' or 'unsere Gruppe'
            text(200,by+8,'Am Zug: '..who,C.ink,11,'Bold')
            local ctl=context.battle_control
            if ctl and ctl.last then text(560,by+8,'Letzte Sonderaktion: '..tostring(ctl.last),C.muted,10) end
            local mem=context.blog and context.blog.memory or {}
            for k,e in ipairs(o.enemies or {}) do
                if k>6 then break end
                local col_x=18+((k-1)%2)*515;local row_y=by+34+math.floor((k-1)/2)*38
                local alive=e.hp>0
                local nm=e.name_valid and e.name or ('Art '..tostring(e.species_id))
                text(col_x,row_y,(acting_slot==e.slot and '> ' or '   ')..nm,alive and C.ink or C.muted,11,'Bold')
                if e.max_hp and e.max_hp>0 then
                    bar(col_x+170,row_y+2,120,12,e.hp/e.max_hp,alive and hp_color(e.hp/e.max_hp) or C.ko,
                        alive and string.format('%d/%d',e.hp,e.max_hp) or 'besiegt')
                end
                local m=mem[e.species_id]
                local d=m and m.battles and m.battles>0 and string.format('Gefahr %.0f%% je Gegner, %d/%d verloren',
                    100*m.dmg/m.battles,m.wipes or 0,m.battles) or 'neu (noch keine Kaempfe)'
                text(col_x+20,row_y+18,d,C.muted,9)
            end
        else
            text(18,by+6,'Kampf',C.ink,14,'Bold')
            for k=#recent,1,-1 do if recent[k].kind=='battle_summary' then self.last_battle=recent[k];break end end
            local last=self.last_battle
            if last then
                local dsc=last.details or ''
                local sp=dsc:match('species=([^;]*)') or '?'
                local dmg=tonumber(dsc:match('party_damage=([%d%.]+)') or '')
                local wiped=dsc:match('wiped=1')
                text(18,by+34,string.format('Letzter Kampf (Etage %s): Arten %s',tostring(last.floor),sp),C.ink,11)
                text(18,by+56,string.format('Gruppenschaden %s%s',dmg and string.format('%.0f %%',100*dmg) or '?',
                    wiped and '   - NIEDERLAGE' or ''),wiped and C.bad or C.muted,11,wiped and 'Bold' or 'Regular')
            else
                text(18,by+34,'Noch kein Kampf in diesem Lauf.',C.muted,11)
            end
        end
        -- 17.11. Ergebnisbanner nach Laufende (state.final aus der Startdatei).
        local fin=context.final
        if fin then
            local bx,by,bw,bh=40,250,W-80,200
            rect(bx,by,bw,bh,fin.success and C.good or C.head,C.white)
            text(bx+24,by+16,'LAUF BEENDET',C.white,16,'Bold')
            text(bx+24,by+46,'Erreichte Etage: '..tostring(fin.floor or '?'),C.white,30,'Bold')
            text(bx+24,by+100,'Grund: '..tostring(fin.reason),C.white,13,'Bold')
            text(bx+24,by+128,string.format('Dauer %s   |   Kaempfe %d   |   Truhen %d',clock(fin.seconds),fin.battles,fin.chests),C.white,12)
            text(bx+24,by+156,fin.record and ('NEUER BESTWERT!'..(fin.previous_best and (' (vorher Etage '..fin.previous_best..')') or ''))
                or ('Bestwert bleibt Etage '..tostring(fin.previous_best or '?')),C.white,13,'Bold')
        end
        forms.refresh(self.canvas)
        local logging=self.logging_error and ('AUFZEICHNUNGSFEHLER: '..self.logging_error)
            or self.prefix and ('Aufzeichnung: '..self.prefix:match('[^/\\]+$')) or 'Aufzeichnung aus.'
        forms.settext(self.footer,logging..'   |   '..table.concat(self.notes,' | '))
    end

    function self.render(o)
        if self.closed or not self.form then return end
        if self.dashboard then
            local ok,why=pcall(render_dashboard,o)
            if ok then return end
            -- Zeichenfehler: einmal melden, dann Anzeige stoppen (Bot laeuft weiter).
            note('Dashboard-Fehler: '..tostring(why));self.dashboard=false;self.closed=true
            return
        end
        local party={}
        if not o.party_valid then party={'Party-Pointer unplausibel; Daten nicht verwenden.'} end
        for _,c in ipairs(o.party) do
            local fraction=c.valid and c.hp/c.max_hp or 0
            local bar=string.rep('#',math.floor(12*fraction))..string.rep('.',12-math.floor(12*fraction))
            party[#party+1]=string.format('%-6s KP %4d/%-4d [%s]%s',c.name,c.hp,c.max_hp,bar,c.valid and '' or ' UNPLAUSIBEL')
            party[#party+1]=string.format('  MP %d/%d | Lv %d | Status 0x%02X [Kandidat%s]',c.mp,c.max_mp,c.level,c.status,c.extended_valid and '' or ' UNPLAUSIBEL')
            local eq={}
            for i,e in ipairs(c.equipment) do if e.id~=0 then eq[#eq+1]=i..':'..e.name end end
            party[#party+1]='  Ausr.: '..(#eq>0 and table.concat(eq,', ') or '6 leere Slots [Kandidat]')
        end
        local cap=o.capsule
        if cap.valid then
            party[#party+1]=string.format('Kapselmonster #%d | Form %d | Lv %d | KP %d/%d [Kandidat; automatisch]',
                cap.id,cap.form,cap.level,cap.hp,cap.max_hp)
        else party[#party+1]='Kapselmonster: kein plausibler Datensatz.' end
        local decision={phase_names[o.phase] or o.phase,
            string.format('Pos %d,%d | Treppe %d,%d',o.x,o.y,o.sx,o.sy),
            string.format('Etagen-Rohwert %d; US-Code: Folgeetage!',o.floor_raw),
            'Aktuelle Etage daraus nur vorlaeufig: '..(o.floor_raw>1 and tostring(o.floor_raw-1) or '?'),
            'Gegner im Kampf: '..(o.battle and o.enemy_records_valid and tostring(o.enemy_alive)..' kampffaehig / '..o.enemy_present..' Datensaetze' or 'nicht gueltig'),
            string.format('Marker %02X | Flags %02X | Ende %02X | Ergebnis %02X',o.marker,o.text_flags,o.control,o.result),
            'EP-Belohnung (Rohwert): '..(o.battle and tostring(o.xp_reward) or 'ausserhalb Kampf ungueltig'),
            'NEUE PHASENERKENNUNG: NUR BEOBACHTEND.'}
        local p=self.plan
        if p and p.signature==o.signature then
            decision[#decision+1]=string.format('Bot plant %s, %d Schritte; Score %.1f',p.action,p.steps,p.score)
            decision[#decision+1]=string.format('Letzte Routenwahl bei %d,%d',p.x,p.y)
            decision[#decision+1]=string.format('Risikostufe %d; unbekannte 20: %s',p.safety,tostring(p.unknown))
            decision[#decision+1]='Truhenziel / Abstieg siehe Sammelanzeige unten.'
        else decision[#decision+1]='Keine aktuelle Bot-Planung (manuell / Uebergang).' end
        local context=cfg.context and cfg.context() or {}
        if context.manual_pause then decision[#decision+1]='BOT PAUSIERT - manuelle Steuerung; Weiter per Knopf.' end
        decision[#decision+1]=string.format('Actorflags %02X | Text %04X | Meldung %02X',o.actor_flags,o.text_control,o.notice_flags)
        if context.last then decision[#decision+1]='Aktion: '..context.last end
        if context.equipment and context.equipment.enabled then
            decision[#decision+1]=(context.equipment.active and 'AUSRUESTUNG LAEUFT: ' or '')..context.equipment.last
        end
        local healing=context.healing
        local resources={core.supply_advice(o)..(healing and healing.enabled and
            (' [Versorgung aktiv: '..(healing.name or 'Kraftwasser')..']') or ' [Diagnose; Bot heilt nicht automatisch]')}
        if healing and healing.enabled then
            local hp,mx=0,0;for _,c in ipairs(o.party) do hp=hp+c.hp;mx=mx+c.max_hp end
            resources[#resources+1]=string.format('Party %d/%d KP (%.0f%%); Start <%.0f%% / einzeln <%.0f%%; Ziel je %.0f%%',
                hp,mx,mx>0 and 100*hp/mx or 0,100*healing.settings.party_threshold,
                100*healing.settings.critical_threshold,100*healing.settings.target_fraction)
            resources[#resources+1]=(healing.active and 'HEILUNG LAEUFT: ' or '')..healing.last
        end
        local inv={};local ids={};for id in pairs(o.inventory) do ids[#ids+1]=id end;table.sort(ids)
        for _,id in ipairs(ids) do
            local category=core.items[id] and core.items[id][2]
            if category=='hp' or category=='mp' or category=='revive' or category=='status' or category=='escape' then
                inv[#inv+1]=core.item_name(id)..' x'..o.inventory[id]
            end
        end
        resources[#resources+1]='Heil-/MP-/Status-/Fluchtitems: '..(#inv>0 and table.concat(inv,'; ') or 'keine im bekannten ID-Katalog')
        local spells={}
        for _,c in ipairs(o.party) do
            local ss={};for _,id in ipairs(c.healing_spells) do ss[#ss+1]=core.spell_name(id) end
            spells[#spells+1]=c.name..': '..(#ss>0 and table.concat(ss,', ') or 'keine gelesenen Heilzauber')
        end
        resources[#resources+1]=table.concat(spells,' | ')..' [Zauberliste: Kandidat]'
        resources[#resources+1]='Zauber-MP-Kosten / moegliche Anwendungen: noch nicht validiert.'
        resources[#resources+1]='Staerke relativ zur Etage: noch nicht kalibriert; Ausruestung/Level allein reichen nicht.'
        local chests={}
        if context.loot and context.loot.enabled then
            chests[#chests+1]=string.format('TRUHEN: %s | %s | bestaetigter Sammelwert %.1f (Heuristik)',
                context.loot.mode or 'Sammeln',context.loot.selected~=nil and 'Ziel #'..context.loot.selected or 'Treppe / kein lohnendes Ziel',context.loot.points)
        end
        if o.phase~='field_candidate' then
            chests[#chests+1]='Keine frischen Weg-/Truhenwerte: Feldzustand nicht plausibel.'
        elseif not o.chests_valid then chests[#chests+1]='Truhentabelle unplausibel.'
        else
            local a=self.routes
            chests[#chests+1]='Modellwege (ohne Oeffnungsaktion); Risiko auf Hin-/Weiterweg. Namenkatalog: '..catalogue_count..' Eintraege.'
            if a then chests[#chests+1]='Wege ab '..a.x..','..a.y..': Treppe '..tostring(a.direct or 'kein Modellpfad')..' Schritte; Alter '..math.max(0,now()-(a.frame or now()))..' Frames.'
            else chests[#chests+1]='Wegvergleich wird nur im integrierten Bot mit seiner Kollisionslogik berechnet.' end
            for _,c in ipairs(o.chests) do
                local title=string.format('#%d %-24s (%d,%d) %s%s',c.index,c.name,c.x,c.y,
                    c.blue and 'BLAU ' or '',c.kind=='spell' and 'ZAUBER ' or '')
                local ranked=context.loot and context.loot.ranks[c.index]
                if ranked then title=title..string.format(' Wert %.0f / Score %.1f | ',ranked.value,ranked.score) end
                local route=a and a.signature==o.signature and a.chests[c.index]
                if c.open then title=title..'offen'
                elseif route then
                    title=title..string.format('hin %d; Umweg +%s; Gegnerfelder %d; Nahefelder %d',route.steps,tostring(route.detour or '?'),route.on,route.near)
                else title=title..'kein bestaetigter Hin-/Weiterweg' end
                chests[#chests+1]=title
            end
            local marked={}
            for _,m in ipairs(self.marks) do if m.signature==o.signature then marked[#marked+1]=m.x..','..m.y..' ['..(m.source or 'Nutzer')..']' end end
            chests[#chests+1]='Heilorte: '..(#marked>0 and table.concat(marked,'; ') or 'unbekannt; kein Decoder fuer versteckte Heilfelder.')
        end
        local logging=self.logging_error and ('AUFZEICHNUNGSFEHLER: '..self.logging_error) or self.prefix and ('Private Aufzeichnung: '..self.prefix:match('[^/\\]+$')) or 'Aufzeichnung aus.'
        local enemy_lines={}
        local current=o.battle and o.enemy_records_valid and #o.enemies>0
        local enemies=current and o.enemies or self.last_enemies
        enemy_lines[1]=current and 'Aktueller Kampf:' or 'Letzter beobachteter Kampf (keine Feldgegner-Zuordnung):'
        for _,e in ipairs(enemies or {}) do
            enemy_lines[#enemy_lines+1]=string.format('#%d %s | Art-ID %d%s | KP %d/%d | Lv %d%s',
                e.slot,e.name_valid and e.name or ('Name unklar: '..e.name_raw),e.species_id,
                e.species_valid and '' or ' [Kandidat]',e.hp,e.max_hp,e.level,
                core.bit(e.status,4) and ' | kampfunfaehig' or '')
        end
        if not enemies then enemy_lines[#enemy_lines+1]='Noch keine Kampfnamen erfasst.' end
        if not o.battle and #(o.field_encounters or {})>0 then
            local preview={'Feldvorschau [US-Layout; Zuordnung zum Kampf noch ungeprueft]:'}
            for _,e in ipairs(o.field_encounters) do
                preview[#preview+1]=string.format('Actor %d (%d,%d): %s%s',e.slot,e.x,e.y,e.names,
                    e.core_candidate and ' | CORE-KANDIDAT' or '')
            end
            preview[#preview+1]=join(enemy_lines)
            enemy_lines=preview
        end
        forms.settext(self.party_box,join(party));forms.settext(self.decision_box,join(decision))
        forms.settext(self.enemy_box,join(enemy_lines))
        forms.settext(self.resource_box,join(resources));forms.settext(self.chest_box,join(chests))
        forms.settext(self.footer,logging..'\r\n'..table.concat(self.notes,' | '))
    end

    function self.tick(force)
        local f=now()
        if self.last_frame and f<self.last_frame then self.reset('Framezaehler rueckwaerts / Savestate') end
        self.last_frame=f
        if not force and f<self.next_sample then return self.last end
        local o=core.decode(r);self.last=o
        if o.battle and o.enemy_records_valid and #o.enemies>0 then self.last_enemies=o.enemies end
        local context=cfg.context and cfg.context() or {}
        self.next_sample=f+((o.battle or context.healing and context.healing.active
            or context.equipment and context.equipment.active) and 1 or 12)
        local cap=o.capsule
        local previous=self.previous_capsule
        if cap.valid and o.battle and cap.battle_record and previous and previous.id==cap.id
            and previous.form==cap.form and cap.level>previous.level then
            note(string.format('Kapselmonster #%d: Level %d -> %d [Kandidat]',cap.id,previous.level,cap.level))
            event('capsule_level_change_candidate',cap.id..':'..previous.level..':'..cap.level,o)
        end
        self.previous_capsule=cap.valid and {id=cap.id,form=cap.form,level=cap.level} or nil
        if o.party_valid then
            local current={}
            for _,c in ipairs(o.party) do
                local previous=self.previous_party and self.previous_party[c.id]
                if o.battle and c.extended_valid and previous and previous<c.level then
                    note(c.name..': Level '..previous..' -> '..c.level..' [Kandidat]')
                    event('level_change_candidate',c.name..':'..previous..':'..c.level,o)
                end
                if c.extended_valid then current[c.id]=c.level end
            end
            self.previous_party=current
        else self.previous_party=nil end
        if self.last_phase~=o.phase then
            note('Phase: '..(phase_names[o.phase] or o.phase));event('phase_change',o.phase,o)
            self.last_phase=o.phase
        end
        if o.phase=='field_candidate' then
            local changes=core.field_changes(self.last_field,o)
            if changes.hp_recovery or changes.mp_recovery then
                local detail={string.format('position=%d:%d;requests=%02X',o.x,o.y,o.requests)}
                for _,g in ipairs(changes.gains) do
                    detail[#detail+1]=string.format('%s:HP%d>%d:MP%d>%d',g.name,g.hp_before,g.hp_after,g.mp_before,g.mp_after)
                end
                event('recovery_candidate',table.concat(detail,';'),o)
                note('Felderholung beobachtet bei '..o.x..','..o.y..' [Kandidat]')
                local found=false
                for _,m in ipairs(self.marks) do
                    if m.signature==o.signature and m.x==o.x and m.y==o.y then found=true end
                end
                if not found then self.marks[#self.marks+1]={x=o.x,y=o.y,signature=o.signature,source='HP/MP + Flag; Kandidat'} end
            end
            for _,index in ipairs(changes.opened) do event('chest_open_observed','index='..index,o) end
            if self.last_field and self.last_field.signature~=o.signature then
                self.routes,self.plan=nil,nil;self.next_routes=0
            end
            self.last_field=o
        else self.routes=nil end
        if self.trace_rows<(cfg.max_trace_rows or 120000) then
            if o.battle or force or f%60<12 then
                event('sample','',o);self.trace_rows=self.trace_rows+1
            end
        elseif not self.trace_limit_reported then
            event('trace_limit','periodic sampling stopped; marks still available',o)
            note('Periodisches Trace-Limit erreicht.');self.trace_limit_reported=true
        end
        if cfg.edge and o.phase=='field_candidate' and (force or f>=self.next_routes) then
            local a=core.analyze_routes(o,cfg.edge,cfg.enemies and cfg.enemies() or {},cfg.route_options)
            if a then a.signature=o.signature;a.frame=f end
            self.routes=a;self.next_routes=f+(cfg.route_interval or 180)
        end
        -- 14.11.: Dashboard ruhiger: Feld alle 30, Kampf alle 20 Frames (vorher 15).
        if force or f>=self.next_ui then self.render(o);self.next_ui=f+(self.dashboard and (o.battle and 20 or 30) or 15) end
        if self.log and (force or f%60<12) then self.log:flush() end
        return o
    end
    function self.finish(reason)
        local ok,latest=pcall(core.decode,r)
        if ok then self.last=latest end
        if self.last then event('monitor_end',reason or 'stopped') end
        if self.log then self.log:flush();self.log:close();self.log=nil end
        note('Beendet: '..tostring(reason or 'stopped'))
        if self.last then pcall(self.render,self.last) end
    end
    return self
end
return M
