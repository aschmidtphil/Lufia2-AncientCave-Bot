"""Endkampf (06.12.): Boss-Ausruestung, Schadenszaehler, Boss-Zweig der Kampfsteuerung, Bot-Ablauf."""
import re
import unittest

from test_live_monitor import LUA, LuaRuntime, put16
import test_battle_control as tbc

BOT = (LUA/'lufia_ahnenhoehlen_bot_v1_7_9.lua').read_text(encoding='utf-8')


@unittest.skipUnless(LuaRuntime, 'lupa required')
class BossPlanTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        load = self.lua.eval('function(s) return assert(load(s))() end')
        self.boss = load((LUA/'lufia_boss.lua').read_text(encoding='utf-8'))
        self.items = self.lua.eval('''{
            [0x010]={id=0x010,slot=1,members=0x7f,stats={atp=200},ip=0},
            [0x046]={id=0x046,slot=1,members=0x01,stats={atp=120},ip=22},
            [0x045]={id=0x045,slot=1,members=0x01,stats={atp=0},ip=0,cursed=true},
            [0x07D]={id=0x07D,slot=1,members=0x08,stats={atp=0},ip=0,cursed=true},
            [0x054]={id=0x054,slot=1,members=0x20,stats={atp=188},ip=24},
            [0x187]={id=0x187,slot=6,members=0x7f,stats={atp=20},ip=99},
        }''')
        self.ip = self.lua.eval('''{[22]={class='hp_sixth',cost=128},[24]={class='hp_half',cost=255},
            [99]={class='attack_all_strong',cost=196}}''')

    def obs(self, char_id, weapon, stone, inv):
        return self.lua.eval('function(id,w,s,inv) return {party={{id=id,valid=true,equipment={{id=w},{id=0},{id=0},{id=0},{id=0},{id=s}}}},inventory=inv} end')(
            char_id, weapon, stone, self.lua.table_from(inv))

    def plan(self, o, atp, gauge):
        opts = self.lua.table_from({'ip_table': self.ip, 'atp': lambda c: atp, 'gauge': lambda c: gauge})
        res = self.boss.plan_member(self.items, o, 1, opts)
        return res if isinstance(res, tuple) else (res, None)

    def test_fraction_weapon_beats_stronger_normal_weapon(self):
        # Maxim: Schwert ANG 200 getragen, Todesschwert (entflucht, 1/6) im Beutel, volle Anzeige.
        ch, why = self.plan(self.obs(0, 0x010, 0, {0x046: 1}), 300, 255)
        self.assertEqual((ch.slot, ch['from'], ch.to), (1, 0x010, 0x046))
        self.assertGreater(ch.gain, 900)  # 255 Zorn: nur 1x 1/6 (2x128=256)

    def test_without_gauge_the_stronger_normal_weapon_stays(self):
        ch, why = self.plan(self.obs(0, 0x010, 0, {0x046: 1}), 300, 0)
        self.assertIsNone(ch)
        self.assertEqual(why, 'no_better_accessory')

    def test_cursed_weapon_locks_slot_and_cursed_items_are_never_planned(self):
        ch, why = self.plan(self.obs(0, 0x045, 0, {0x046: 1}), 100, 255)
        self.assertTrue(ch is None or ch.slot != 1)
        ch, why = self.plan(self.obs(3, 0x010, 0, {0x07D: 1}), 300, 255)
        self.assertTrue(ch is None or ch.to != 0x07D)

    def test_member_mask_is_respected(self):
        # Dekarschwert nur Dekar (5): Guy (2) bekommt es nie.
        ch, why = self.plan(self.obs(2, 0x010, 0, {0x054: 1}), 300, 255)
        self.assertTrue(ch is None or ch.to != 0x054)
        ch, why = self.plan(self.obs(5, 0x010, 0, {0x054: 1}), 300, 255)
        self.assertEqual(ch.to, 0x054)

    def test_stone_planned_after_weapon(self):
        ch, why = self.plan(self.obs(5, 0x010, 0, {0x187: 1}), 300, 255)
        self.assertEqual((ch.slot, ch.to), (6, 0x187))

    def test_ip_damage_estimates(self):
        self.assertEqual(self.boss.ip_damage('hp_half', 9980, 300), 4990)
        self.assertEqual(self.boss.ip_damage('hp_sixth', 6000, 300), 1000)
        self.assertEqual(self.boss.ip_damage('attack_single_strong', 9980, 100), 112)  # 2,0 x 56 (kalibriert)
        self.assertEqual(self.boss.ip_damage('heal_party', 9980, 300), 0)


@unittest.skipUnless(LuaRuntime, 'lupa required')
class BossMeterTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        load = self.lua.eval('function(s) return assert(load(s))() end')
        self.boss = load((LUA/'lufia_boss.lua').read_text(encoding='utf-8'))
        self.m = self.boss.new_meter()
        self.party = {0: (255, 211), 2: (91, 0), 3: (253, 345), 5: (0, 0)}
        self.out = []

    def tick(self, f, rnd, hp, **changes):
        for k, v in changes.items():
            ident = {'maxim': 0, 'guy': 2, 'artea': 3, 'dekar': 5}[k]
            self.party[ident] = v
        party = self.lua.table_from({i: self.lua.table_from({'ip': ip, 'mp': mp}) for i, (ip, mp) in self.party.items()})
        enemies = self.lua.table_from([self.lua.table_from({'slot': 0, 'hp': hp, 'max_hp': 9980})])
        self.out += list(self.m.tick(f, rnd, enemies, party).values())

    def hits(self):
        self.out += list(self.m.flush().values())
        return [(h.id, h.kind, h.dmg) for h in self.out]

    def test_bot_fight_204603_round_one_in_speed_order(self):
        # Treffer wie Bot-Lauf 204603: Zorn faellt im Bild des Treffers (oder kurz danach).
        self.tick(0, 1, 9980)
        self.tick(100, 1, 9395, artea=(89, 345))          # Echsenex, Abzug im selben Bild
        self.tick(263, 1, 8047)                           # Schlachtruf ...
        self.tick(265, 1, 8047, maxim=(127, 211))         # ... Abzug 2 Bilder danach
        self.tick(403, 1, 7706, guy=(27, 0))              # Bomber
        self.tick(543, 1, 7288)                           # Dekar normaler Angriff
        self.assertEqual(self.hits(), [(3, 'zorn', 585), (0, 'zorn', 1348), (2, 'zorn', 341), (None, 'angriff', 418)])
        self.assertIn('Maxim=1348', self.m.summary())

    def test_ip_drop_shortly_before_hit_is_attributed(self):
        self.tick(0, 1, 9980)
        self.tick(100, 1, 9980, maxim=(127, 211))
        self.tick(110, 1, 8317)
        self.assertEqual(self.hits(), [(0, 'zorn', 1663)])

    def test_spell_hit_after_long_animation_is_attributed(self):
        # Bot-Lauf 202956: Drache - MP-Abzug beim Start, Treffer ~636 Bilder spaeter.
        self.tick(0, 1, 9980)
        self.tick(100, 1, 9980, artea=(253, 323))
        self.tick(736, 1, 9703)
        self.assertEqual(self.hits(), [(3, 'zauber', 277)])

    def test_ip_without_damage_does_not_take_next_hit(self):
        self.m = self.boss.new_meter(self.lua.table_from({'damaging': lambda ident, cost: cost != 164}))
        self.tick(0, 1, 9980)
        self.tick(100, 1, 9980, artea=(89, 345))          # Puffer
        self.tick(120, 1, 9152)
        self.assertEqual(self.hits(), [(None, 'angriff', 828)])

    def test_flee_in_round_four_is_not_damage(self):
        self.tick(0, 1, 9980)
        self.tick(500, 2, 8000)
        self.tick(1000, 3, 4945)
        self.tick(3000, 4, 4945)
        self.tick(3010, 4, 0)
        self.assertTrue(self.m.fled)
        self.assertFalse(self.m.killed)
        self.assertEqual(self.m.total, 9980-4945)
        self.assertEqual(self.m.after_rounds(), 4945)
        s = self.m.summary()
        self.assertIn('flucht=1', s)
        self.assertIn('nach_3_runden=4945', s)

    def test_kill_within_three_rounds_counts_as_victory(self):
        self.tick(0, 1, 9980)
        self.tick(10, 2, 400)
        self.tick(20, 3, 0)
        self.assertTrue(self.m.killed)
        self.assertFalse(self.m.fled)


@unittest.skipUnless(LuaRuntime, 'lupa required')
class BossBattleControlTests(tbc.BattleControlTests):
    """Boss-Zweig in der echten Menue-Simulation der Kampfsteuerung."""
    def boss_setup(self, gauge, boss_mode=True):
        load = self.lua.eval('function(s) return assert(load(s))() end')
        boss = load((LUA/'lufia_boss.lua').read_text(encoding='utf-8'))
        p = tbc.PTRS[0]
        put16(self.b, p+0x29, 300)
        put16(self.b, p+0x2B, 100)
        put16(self.b, p+0x31, 100)
        put16(self.b, p+0x35, 100)
        put16(self.b, p+0x66, 0x046)          # Todesschwert (1/6)
        put16(self.b, p+0x66+2*5, 0x187)      # Stein mit starker Flaechen-IP
        self.b[p+0xBC] = gauge
        self.set_enemies([223])
        put16(self.b, 0x1200+0x11, 9000)
        put16(self.b, 0x1200+0x25, 9980)
        put16(self.b, tbc.PTRS[1]+0x11, 10)   # Dekar fast tot: sonst wuerde geheilt
        self.make(extra={'boss_mode': lambda: boss_mode, 'boss': boss})
        self.ip = {0x046: {'class': 'hp_sixth', 'cost': 128}, 0x187: {'class': 'attack_all_strong', 'cost': 196}}
        self.render()

    def test_boss_uses_fraction_ip_first(self):
        self.boss_setup(255)
        self.assertEqual(self.ctl.turn(), 'acted')
        plans = [d for k, d in self.events if k == 'battle_plan']
        self.assertTrue(plans and 'kind=ip' in plans[-1] and 'slot 0' in plans[-1] and 'boss;est=1500' in plans[-1], plans)

    def test_artea_casts_furie_on_all_in_round_one(self):
        load = self.lua.eval('function(s) return assert(load(s))() end')
        boss = load((LUA/'lufia_boss.lua').read_text(encoding='utf-8'))
        self.set_spells(3, [0x1A, 0x40])                  # 0x40 = Testnummer; erkannt wird ueber den Namen
        put16(self.b, tbc.PTRS[3]+0x13, 100)
        self.set_enemies([223])
        put16(self.b, 0x1200+0x11, 9980)
        self.make(spells={0x40: {'name': 'Furie', 'mp': 15, 'attack': False, 'all': True, 'target': 0x01},
                          0x1A: {'name': 'Staerker', 'mp': 8, 'attack': False, 'all': True, 'target': 0x01}},
                  extra={'boss_mode': lambda: True, 'boss': boss})
        self.render()
        self.ctl.decide(*self.ctl.at_wheel())              # Runde 1 beginnt bei der ersten Figur
        self.to_artea()
        self.assertEqual(self.ctl.turn(), 'acted')
        plans = [d for k, d in self.events if k == 'battle_plan']
        self.assertTrue(plans and 'what=Furie' in plans[-1] and 'boss_furie' in plans[-1], self.events)

    def test_boss_attacks_without_gauge(self):
        self.boss_setup(100)
        self.assertEqual(self.ctl.turn(), 'attack')
        self.assertFalse(any(k == 'battle_plan' for k, d in self.events))



# Nur die Boss-Tests dieser Klasse ausfuehren, nicht die geerbten der Kampfsteuerung.
for _name in dir(tbc.BattleControlTests):
    if _name.startswith('test_') and _name not in BossBattleControlTests.__dict__:
        setattr(BossBattleControlTests, _name, None)

class BossBotFlowTests(unittest.TestCase):
    def test_boss_logic_enabled_and_run_hooked_at_floor_99(self):
        self.assertIn('BOSS_LOGIC = true', BOT)
        self.assertIn('BOSS_WALK_STEPS = 27', BOT)
        self.assertIn('BOSS_DIALOG = {180,60,120,120,60}', BOT)
        # 07.12.: Bossraum (Karte F1) -> boss_run(), auch nach der Treppe von Etage 98 mitten im Lauf.
        hook = BOT[BOT.index('if IPF.boss_room() and not battle() then'):]
        hook = hook[:hook.index('boss_run()')]
        self.assertIn("error('Bosslogik fehlt noch", hook)
        self.assertIn('if not CFG.BOSS_LOGIC then', hook)

    def test_boss_run_order_prep_walk_dialog_fight(self):
        body = BOT[BOT.index('local function boss_run()'):]
        body = body[:body.index("error('Endkampf beendet: '..text)")]
        order = [body.index(x) for x in ('state.curse_controller.run()', 'equipment.run(state.floor)',
                                          'cf.run()', 'frame({Up=true})', 'boss_tap()', 'resolve_battle()')]
        self.assertEqual(order, sorted(order))
        # vor jedem A im Dialog wird geprueft, ob der Kampf schon laeuft
        self.assertEqual(len(re.findall(r'if battle\(\) then break end\s*\n\s*boss_tap\(\)', body)), 2)

    def test_no_flee_and_no_ip_saving_in_boss_mode(self):
        self.assertIn('local third=state.boss_mode==true', BOT)
        self.assertIn('not fleeing and not state.boss_mode and cycle>1', BOT)
        self.assertIn('if state.boss_mode then return false end', BOT)

    def test_boss_room_skips_tile_map_check(self):
        # 06.12. Nutzer-Start F2 auf Etage 99: Kachelpruefung schlug fehl (Bossraum ist keine Hoehlenkarte).
        self.assertIn("local boss_floor=CFG.BOSS_LOGIC and IPF.boss_room()", BOT)
        # 07.12. Spiel-Etage: RAM-1 auf normalen Etagen, 99 nur im Bossraum (Karte F1).
        self.assertIn("function IPF.boss_room() return r(0x05AC)+256*r(0x05AD)==0xF1 and r(0x1E696)>=99 end", BOT)
        self.assertIn("    return raw>1 and raw-1 or raw", BOT)
        self.assertIn("    local raw=IPF.floor()", BOT)
        self.assertNotIn("r(0x1E696)>=CFG.", BOT)
        self.assertIn("assert(boss_field_ready('Skriptstart Bossraum')", BOT)
        body = BOT[BOT.index('local function boss_run()'):]
        body = body[:body.index("error('Endkampf beendet: '..text)")]
        self.assertNotIn('map_ready_or_fight', body)

    def test_boss_mode_flag_survives_third_fight_rule(self):
        self.assertIn('third=third or CFG.ALLOUT_AFTER_FIGHTS~=nil', BOT)
        self.assertIn("'nicht geschafft, Boss geflohen'", BOT)

    def test_boss_room_counts_as_field(self):
        core = (LUA/'lufia_monitor_core.lua').read_text(encoding='utf-8')
        self.assertIn("if o.map_id==0xF1 and (o.floor_raw or 0)>=99 and o.service_bank==0x83 and o.text_flags==0", core)

    def test_boss_end_reason_is_friendly(self):
        self.assertIn("return 'Endkampf: '..t:sub(1,90)", BOT)


if __name__ == '__main__':
    unittest.main()
