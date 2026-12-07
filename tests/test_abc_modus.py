"""05.12.2026 [Nutzer, Serie F1]: Stufen a) ausweichen, b) von hinten angreifen, c) kaempfen.
Quelltext-Pruefungen fuer die Korrekturen nach der Serie (Wachen, Jagdpause, Kapsel-Schutz, Serienanzeige)."""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BOT = (ROOT / 'Lua Skripte' / 'lufia_ahnenhoehlen_bot_v1_7_9.lua').read_text(encoding='utf-8')
RUNNER = (ROOT / 'Lua Skripte' / 'lufia_rl_episoden.lua').read_text(encoding='utf-8')
MONITOR = (ROOT / 'Lua Skripte' / 'lufia_live_monitor.lua').read_text(encoding='utf-8')


class AbcModusTests(unittest.TestCase):
    def test_guards_are_off_while_vm_is_active(self):
        # Lauf 3, Etage 91: die Toedlich-Wache sperrte den Erstschlag-Anlauf 10x.
        self.assertIn("CFG.DEADLY_GUARD and goal.kind~='hunt' and state.enemy_danger and not vm_safe and not vm_guards_off", BOT)
        self.assertIn("CFG.MULTI_GUARD and (state.multi_guard or 0)<CFG.MULTI_GUARD_LIMIT and not vm_safe and not vm_guards_off", BOT)
        self.assertIn('VM_REPLACES_GUARDS = true', BOT)

    def test_planned_contact_returns_engage_marker(self):
        body = BOT[BOT.index('local function dodge_vm('):BOT.index('local function dodge_decide(')]
        self.assertIn("local ENG='engage'", body)
        # begonnener Anlauf wird durchgezogen, Jagd und Stufe b merken ihn sich
        self.assertIn("engage({cm.slot},'anlauf',cm.acc)", body)
        self.assertGreaterEqual(body.count('commit(hb,'), 2)
        for mode in ("set_mode('a'", "set_mode('a2'", "set_mode('a3'", "set_mode('b'", "set_mode('c'"):
            self.assertIn(mode, body)

    def test_navigation_recovery_only_pauses_hunt(self):
        self.assertIn('h.off_until=state.actions+CFG.HUNT_PAUSE_AFTER_LOOP', BOT)
        self.assertIn('if h.pauses>=CFG.HUNT_PAUSES_MAX then h.off=true', BOT)
        self.assertIn('if h.off_until and (state.actions or 0)<h.off_until then', BOT)
        # VM-Ausweichen bleibt nach dem Schleifenschutz an
        self.assertIn('if not (CFG.DODGE_VM and evm~=nil) then\n                    state.dodge_pause_until', BOT)

    def test_checklist_items_are_never_fed(self):
        # Lauf 3: Dekarschwert auf Etage 89 an das Kapselmonster verfuettert.
        self.assertIn('or state.checklist_ids and state.checklist_ids[id] and true or false end', BOT)
        self.assertIn('local ids={[0x02C]=true}', BOT)
        self.assertIn('for _,combo in ipairs(grp.combos or {}) do add(combo) end', BOT)

    def test_series_counter_reaches_monitor(self):
        self.assertIn("SERIES_TOTAL=(os and os.getenv and tonumber(os.getenv('LUFIA_EPISODES') or '')) or 0", RUNNER)
        self.assertIn('total=CFG.SERIES_TOTAL', RUNNER)
        self.assertIn('state.series={ep=EPISODE.id,total=EPISODE.total}', BOT)
        self.assertIn("'Serie: Lauf %d/%d'", MONITOR)
        bat = (ROOT / 'Werkzeuge' / 'RL_Datensammlung_starten.bat').read_text(encoding='utf-8')
        self.assertTrue(re.search(r'set LUFIA_EPISODES=%EPISODES%', bat))

    def test_floor_change_forgets_commitment(self):
        self.assertEqual(BOT.count('state.vm_commit=nil;state.vm_still=nil;'), 2)

    def test_pendulum_breakers_after_series_2(self):
        # Serie 05.12. #2: 6/10 Laeufe per Schleifenschutz abgebrochen (Pendeln bei Anlauf/Sicherheitsschritt).
        body = BOT[BOT.index('local function dodge_vm('):BOT.index('local function dodge_decide(')]
        self.assertIn("cm.n>=(cm.limit or CFG.DODGE_VM_COMMIT_MAX) or cm.visits[tk]>=3", body)
        self.assertIn('state.engage_ban[cm.slot]=state.actions+CFG.DODGE_VM_ENGAGE_BAN', body)
        self.assertIn('if not (ban[s] and state.actions<ban[s]) then', body)
        self.assertIn('if forced then pr.since=math.max(pr.since,3*N);pr.c=N;state.vm_commit=nil end', body)
        self.assertIn('if not unavoidable and not (blocking and still) and pr.b<N and best.contact==0 then', body)
        self.assertIn('state.vm_force_c_until=state.actions+CFG.DODGE_VM_FORCE_C', BOT)
        self.assertIn('if (signal.recoveries or 0)>=2 then state.dodge_pause_until=state.actions+CFG.DODGE_PAUSE_AFTER_LOOP end', BOT)
        self.assertEqual(BOT.count('state.engage_ban=nil;state.vm_force_c_until=nil;'), 2)

    def test_rules_after_series_3(self):
        # Nutzer 05.12.: allen Gegnern ausweichen (ausser Jagdzielen); kaempfen nur, wenn der Gegner den einzigen Weg
        # versperrt oder Maxim eingekesselt ist; "steht still" allein fuehrt nicht mehr zum Kampf.
        body = BOT[BOT.index('local function dodge_vm('):BOT.index('local function dodge_decide(')]
        self.assertIn('local function blocks_path(slot)', body)
        self.assertIn('local esc=unavoidable or blocking', body)
        self.assertIn('if not esc and not forced and pr.since<N then', body)
        self.assertIn('if not esc and not forced and pr.since<CFG.DODGE_VM_PATIENCE*N and best.contact==0 then', body)
        self.assertNotIn('not still and pr.since<N', body)
        # immune Gegner werden nicht freiwillig mit angelaufen
        self.assertIn('and not slot_immune(e.slot) then slots[#slots+1]=e.slot end', body)
        self.assertIn('DODGE_VM_PATIENCE = 4,', BOT)

    def test_deadly_weapon_casts_instead_of_blocking(self):
        bc = (ROOT / 'Lua Skripte' / 'lufia_battle_control.lua').read_text(encoding='utf-8')
        self.assertIn('function self.pick_weak_spell(c,reserve)', bc)
        self.assertIn('(self.pick_weak_spell(c,reserve) or self.pick_weak_spell(c,0))', bc)
        self.assertIn('local key1,key2=f>1 and 1 or 0,power*f', bc)

    def test_flee_when_only_guy_or_dekar_alive(self):
        # Nutzer 05.12.: auf spaeten Etagen nur noch Guy (2) und/oder Dekar (5) am Leben -> fliehen, beleben, neu.
        self.assertIn('FLEE_LONELY = true,', BOT)
        self.assertIn('FLEE_LONELY_FROM = 60,', BOT)
        loop = BOT[BOT.index('for cycle=1,CFG.ATTACK_MAX_CYCLES do'):]
        self.assertIn("elseif c.id==2 or c.id==5 then guy_dekar=guy_dekar+1 else others=others+1 end", loop)
        self.assertIn('if guy_dekar>0 and others==0 and fallen>0 then', loop)
        self.assertLess(loop.index("reason=lonely"), loop.index('if fleeing and flee_tries<CFG.FLEE_MAX_TRIES and battle() then'))

    def test_loop_guard_stays_out_while_vm_escalates(self):
        # Serie 4: 40/65 Stufe-c-Kaempfe folgten auf den Schleifenschutz; die VM-Stufen beenden das Hin und Her selbst.
        self.assertIn('if vm_busy then state.navigation.reset(context)', BOT)
        self.assertIn('and (state.vm_guard_skips or 0)<CFG.DODGE_VM_GUARD_SKIPS_MAX', BOT)
        self.assertIn('state.vm_dodge_at=state.actions', BOT)
        self.assertEqual(BOT.count('state.vm_forced_waits=0;state.vm_dodge_at=nil;state.vm_guard_skips=0;'), 2)
        body = BOT[BOT.index('local function dodge_vm('):BOT.index('local function dodge_decide(')]
        self.assertIn("return choose('wait','schleife_warten',wt)", body)
        guard = (ROOT / 'Lua Skripte' / 'lufia_navigation_guard.lua').read_text(encoding='utf-8')
        # Grundannahme: Verlauf nur bei Feldwechsel -> Warten loest keine Schleife aus
        self.assertIn('if self.x~=x or self.y~=y then', guard)

    def test_boss_savestate_and_series_stop(self):
        # Nutzer 05.12.: Serie 5 Lauf 9 erreichte Etage 99 (RAM 7F:E696), danach neu geladen - jetzt speichern + anhalten.
        self.assertIn('BOSS_SAVE_FLOOR = 99,', BOT)
        self.assertIn('if fl>=CFG.BOSS_SAVE_FROM and fl<CFG.BOSS_SAVE_FLOOR and not state.boss_saved[fl] then', BOT)
        self.assertIn('BOSS_SAVE_FROM = 97,', BOT)
        self.assertIn("error('Endetage erreicht", BOT)
        self.assertIn("if s:find('Endetage erreicht') then return 'Endetage erreicht", BOT)
        # 06.12. Nutzer: danach laeuft die Serie weiter (kein break/Pause mehr)
        self.assertIn("local endetage=reason:find('Endetage erreicht',1,true)~=nil", RUNNER)
        self.assertIn('if not endetage then', RUNNER)
        block = RUNNER[RUNNER.index('local endetage='):RUNNER.index("if reason:find('Bosslogik fehlt noch',1,true) then")]
        self.assertNotIn('break', block)
        self.assertNotIn('client.pause', block)
        loop = BOT[BOT.index('state.boss_saved={}'):]
        self.assertLess(loop.index('boss_save(fl)'), loop.index("error('Feldsteuerung nicht wieder bereit"))

    def test_flee_starts_at_first_living_member(self):
        # Serie 5: Flucht beschlossen, aber "step=3" (Maxim tot) -> jeder Versuch uebersprungen.
        self.assertIn("if not okw or seen~='wheel' or r(0x1BE8)~=first then", BOT)
        self.assertIn('if id<=6 and hp>0 and math.floor(r(p+0x0F)/4)%2==0 then first=i;break end', BOT)

    def test_flee_from_immune_groups_needs_two_deadly_weapons(self):
        self.assertIn('FLEE_IMMUNE_FROM = 68,', BOT)
        self.assertIn('if imm and dw>=2 then', BOT)
        self.assertIn('state.force_allout=true', BOT)
        self.assertIn('if flee_immune then state.force_allout=true end', BOT)
        self.assertIn('force_allout=function() return state.force_allout==true end,', BOT)
        self.assertIn('local w=(r(p+0x66)+256*r(p+0x67))%0x200', BOT)

    def test_third_fight_against_same_group_goes_all_out(self):
        # 06.12. Nutzer: spaetestens beim dritten Kampf gegen denselben Trupp nicht mehr fliehen, alles raushauen.
        self.assertIn('ALLOUT_AFTER_FIGHTS = 2,', BOT)
        self.assertIn('third=third or CFG.ALLOUT_AFTER_FIGHTS~=nil and prev>=CFG.ALLOUT_AFTER_FIGHTS', BOT)
        self.assertIn('if CFG.FLEE_DEADLY and state.battle_deadly and not third', BOT)
        self.assertIn('state.force_allout=third', BOT)
        self.assertIn('if CFG.FLEE_IMMUNE and not fleeing and not third', BOT)
        body = BOT[BOT.index('local function attack_combat()'):]
        self.assertLess(body.index("reason=third_fight"), body.index('state.force_allout=third'))

    def test_start_from_boss_savestate_file(self):
        # 06.12. Nutzer: Einstellungen "ab 98/99" laden den neuesten Endkampf-Speicherstand.
        self.assertIn("START_FILE=(os and os.getenv and os.getenv('LUFIA_START_DATEI')~=''", RUNNER)
        self.assertIn('local function enter_file(ep,path)', RUNNER)
        self.assertIn('local fixed_start=CFG.START_FILE or CFG.START_SLOT or CFG.CHECKPOINT_START', RUNNER)
        self.assertIn("if reason:find('Bosslogik fehlt noch',1,true) then", RUNNER)
        # 06.12. Nachtrag 122: Bosslogik gebaut - Start auf 99 fuehrt boss_run() aus (Schalter bleibt).
        self.assertIn('BOSS_LOGIC = true,', BOT)
        # 07.12.: Bossraum statt RAM 99; nach der Treppe von Etage 98 direkt kaempfen.
        self.assertIn("if IPF.boss_room() and not battle() then", BOT)
        self.assertIn("assert(boss_field_ready('Ankunft im Bossraum')", BOT)
        self.assertIn("if state.floor==1 then error('Bosslogik fehlt noch - Start auf Etage 99 beendet die Serie.') end", BOT)
        self.assertIn("if fl>=CFG.BOSS_SAVE_FROM and fl<CFG.BOSS_SAVE_FLOOR and not state.boss_saved[fl] then boss_save(fl) end", BOT)
        self.assertIn("if reason:find('Endkampf:',1,true)==1 then", RUNNER.replace('not endetage and ', ''))
        ui = (ROOT / 'Einstellungen.pyw').read_text(encoding='utf-8')
        self.assertIn("Boss_Etage{fl}_*.State", ui)
        self.assertIn("env['LUFIA_START_DATEI'] = files[-1]", ui)

    def test_saved_capsule_is_kept_on_deep_start(self):
        self.assertIn('local deep_start=r(0x1E696)>2', BOT)
        self.assertIn("if state.capsule_feed and not deep_start and type(CFG.CAPSULE_RANDOM_PICK)=='table' then", BOT)

    def test_heal_tile_without_risk_on_deeper_floors(self):
        self.assertIn('HEAL_TILE_SAFE_FROM = 31,', BOT)
        self.assertIn('local function heal_tile_risk_ok(hpath,x0,y0)', BOT)
        self.assertIn('and (heal_tile_risk_ok(hpath,x,y))', BOT)
        self.assertIn('if risk_ok and hpath and #hpath>0 and #hpath<=CFG.HEAL_TILE_MAX_STEPS then', BOT)


if __name__ == '__main__':
    unittest.main()
