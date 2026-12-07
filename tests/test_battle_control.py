"""Kampfcontroller (15.11.) gegen einen Menue-Simulator nach den deutschen Lernaufnahmen."""
import unittest

from test_live_monitor import LUA, LuaRuntime, put16

PTRS = [0xBAD+i*0xBE for i in (0, 5, 2, 3)]  # Maxim, Dekar, Guy, Artea


@unittest.skipUnless(LuaRuntime, 'lupa required')
class BattleControlTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        load = self.lua.eval('function(s) return assert(load(s))() end')
        self.module = load((LUA/'lufia_battle_control.lua').read_text(encoding='utf-8'))
        self.b = bytearray(0x20000)
        self.b[0xA7A] = 4
        for i, (ident, p) in enumerate(zip((0, 5, 2, 3), PTRS)):
            self.b[0xA7B+i] = ident
            put16(self.b, 0xA80+2*i, p)
            put16(self.b, p+0x11, 100)
            put16(self.b, p+0x25, 100)
            self.b[p+0x96:p+0xBA] = b'\xff'*36
        self.set_spells(3, [0x1A, 0x1E, 0x07, 0x06, 0x1D, 0x16, 0x13, 0x12, 0x11])  # Artea [DE]
        put16(self.b, PTRS[3]+0x13, 100)  # kein Sog-Anlass
        put16(self.b, PTRS[3]+0x27, 150)
        self.member = 0
        self.screen = 'wheel'
        self.index = 0
        self.ipslot = 5
        self.marked = False
        self.inputs = []
        self.events = []
        self.held = set()
        self.frames = 0
        self.spell_stall = False
        self.spell_target_mode = 0x01
        self.r_works = True
        self.ip = {}
        self.in_battle = True
        self.emarked = False
        self.core_single = False
        self.set_enemies([113, 113])
        self.render()
        self.make()

    def set_spells(self, k, spells):
        p = PTRS[k]
        self.b[p+0x96:p+0xBA] = b'\xff'*36
        for j, s in enumerate(spells):
            self.b[p+0x96+j] = s

    def set_enemies(self, species):
        for i in range(6):
            put16(self.b, 0x0A6E+2*i, 0)
        for i, sp in enumerate(species):
            q = 0x1200+0x60*i
            put16(self.b, 0x0A6E+2*i, q)
            self.b[q+0x50] = sp
            put16(self.b, q+0x11, 20)

    def spells(self):
        p = PTRS[self.member]
        return [x for x in self.b[p+0x96:p+0xBA] if x != 0xFF]

    def make(self, danger=None, spells=None, fast=None, extra=None, **opts):
        ctx = {'read8': lambda a: self.b[a], 'battle': lambda: self.in_battle,
               'frame': self.frame, 'emit': lambda k, d: self.events.append((k, d)),
               'ip_of': lambda ident: self.lua.table_from(self.ip[ident]) if ident in self.ip else None,
               'ip_value': lambda ip: {'attack_all': 45, 'attack_single': 20}.get(ip['class'], 0)}
        ctx.update(extra or {})
        if danger is not None:
            ctx['battle_danger'] = lambda ids: danger
        if fast is not None:
            ctx['enemy_fast'] = lambda ids: fast
        if spells is not None:
            table = {k: self.lua.table_from(dict(v, id=k)) for k, v in spells.items()}
            ctx['spell_info'] = lambda ident: table.get(ident)
        self.ctl = self.module.new(self.lua.table_from(ctx), self.lua.table_from(opts))

    def render(self):
        b = self.b
        put16(b, 0xD5, PTRS[self.member])
        b[0x1BE8] = self.member
        modes = {'wheel': (0xB6, 3, 0), 'spells': (0xB6, 0, 0), 'ip': (0xB6, 6, 0),
                 'enemy': (0x82, 0, 0x80), 'enemy_all': (0x81, 0, 0x80), 'party': (self.spell_target_mode, 0, 0), 'done': (0x57, 0, 1)}
        b[0x24], b[0x26], b[0x27] = modes[self.screen]
        b[0x12] = self.index if self.screen == 'spells' else 2*self.ipslot if self.screen == 'ip' else 0
        b[0x14] = self.index//2 if self.screen == 'spells' else self.ipslot if self.screen == 'ip' else 0
        for a in (0x1BB3, 0x1BB7, 0x1BBB, 0x1BBF):
            b[a] = 0xFF if (self.screen == 'party' and self.marked) else 0
        for k in range(6):
            b[0x1BCB+4*k] = 0xFF if (self.screen == 'enemy_all' and self.emarked) else 0

    def next_member(self):
        self.marked = False
        if self.member < 3:
            self.member += 1
            self.screen = 'wheel'
        else:
            self.screen = 'done'

    def frame(self, pad):
        self.frames += 1
        self.assertLess(self.frames, 5000, 'unbounded battle input')
        now = {k for k, v in dict(pad.items()).items() if v}
        new = now-self.held
        self.held = now
        for key in new:
            self.inputs.append((self.screen, '+'.join(sorted(now)) if len(now) > 1 else key))
            s = self.screen
            if key == 'A':
                if s == 'wheel':
                    if 'Right' in now:
                        self.blocked = getattr(self, 'blocked', [])+[self.member]
                        self.next_member()
                    elif 'Up' in now:
                        self.screen, self.index = 'spells', self.index
                    elif 'Down' in now:
                        self.screen = 'ip'
                    else:
                        self.screen = 'enemy'
                elif s == 'spells':
                    sp = self.spells()[self.index]
                    self.screen = ('enemy' if sp == 0x12 or self.core_single else 'enemy_all') if sp in (0x12, 0x08, 0x06, 0x07) else 'party'
                elif s == 'ip':
                    item = self.equip(self.ipslot)
                    self.screen = 'enemy' if self.ip.get(item, {}).get('class') == 'attack_single' else 'done_member'
                    if self.screen == 'done_member':
                        self.next_member()
                elif s in ('enemy', 'enemy_all', 'party'):
                    if getattr(self, 'swallow_a', 0) > 0:
                        self.swallow_a -= 1
                    else:
                        self.next_member()
            elif key == 'B':
                self.screen = {'spells': 'wheel', 'ip': 'wheel', 'enemy': 'wheel', 'enemy_all': 'spells',
                               'party': 'spells'}.get(s, s)
                self.marked = self.emarked = False
            elif key in ('R', 'L') and s == 'party' and self.r_works:
                self.marked = not self.marked
            elif key in ('R', 'L') and s == 'enemy_all' and self.r_works:
                self.emarked = not self.emarked
            elif s == 'spells' and not self.spell_stall:
                n = len(self.spells())
                d = {'Right': 1, 'Left': -1, 'Down': 2, 'Up': -2}.get(key, 0)
                if 0 <= self.index+d < n:
                    self.index += d
            elif s == 'ip' and key in ('Up', 'Down'):
                order = [k for k in range(6) if self.equip(k)]
                pos = order.index(self.ipslot) if self.ipslot in order else 0
                pos = max(0, min(len(order)-1, pos+(1 if key == 'Down' else -1)))
                self.ipslot = order[pos]
        self.render()

    def equip(self, slot):
        p = PTRS[self.member]
        return int.from_bytes(self.b[p+0x66+2*slot:p+0x68+2*slot], 'little') % 512

    def injure(self, *members):
        for k in members:
            put16(self.b, PTRS[k]+0x11, 30)

    def to_artea(self):
        self.member = 3
        self.render()

    def test_no_reason_means_plain_attack_without_inputs(self):
        self.assertEqual(self.ctl.turn(), 'attack')
        self.assertEqual(self.inputs, [])

    def test_artea_heals_all_with_stronger_and_r(self):
        self.injure(0, 1)
        self.to_artea()
        self.index = 5  # Cursor merkt sich die alte Position
        self.render()
        result = self.ctl.turn()
        self.assertEqual(result, 'acted', self.events)
        keys = [k for _, k in self.inputs]
        self.assertEqual(keys[:2], ['Up', 'A+Up'])
        self.assertIn('R', keys)
        self.assertEqual(self.inputs[-1], ('party', 'A'))
        self.assertEqual(self.screen, 'done')
        self.assertTrue(any(k == 'battle_action' and 'Staerker' in d for k, d in self.events))

    def test_only_one_group_heal_per_round(self):
        self.injure(0, 1)
        put16(self.b, PTRS[2]+0x96, 0xFFFF)
        self.set_spells(2, [0x1A])
        put16(self.b, PTRS[2]+0x13, 40)
        put16(self.b, PTRS[2]+0x27, 40)
        self.member = 2
        self.render()
        self.assertEqual(self.ctl.turn(), 'acted')  # Guy heilt
        put16(self.b, PTRS[3]+0x13, 100)  # Artea hat genug MP (kein Sog)
        self.assertEqual(self.ctl.turn(), 'attack')  # Artea in derselben Runde nicht nochmal

    def test_stalled_spell_cursor_backs_out_without_confirmation(self):
        self.injure(0, 1)
        self.to_artea()
        self.index = 4
        self.render()
        self.spell_stall = True
        self.assertEqual(self.ctl.turn(), 'attack')
        self.assertNotIn(('party', 'A'), self.inputs)
        self.assertEqual((self.screen, self.member), ('wheel', 3))
        self.assertTrue(self.ctl.enabled)
        self.assertTrue(any(k == 'battle_abort' for k, _ in self.events))

    def test_all_targets_must_be_marked_before_final_a(self):
        self.injure(0, 1)
        self.to_artea()
        self.r_works = False
        self.assertEqual(self.ctl.turn(), 'attack')
        self.assertNotIn(('party', 'A'), self.inputs)
        self.assertEqual(self.screen, 'wheel')

    def test_unexpected_target_mode_is_not_confirmed(self):
        self.injure(0, 1)
        self.to_artea()
        self.spell_target_mode = 0x02  # Einzelziel statt umschaltbar
        self.assertEqual(self.ctl.turn(), 'attack')
        self.assertNotIn(('party', 'A'), self.inputs)

    def test_ip_attack_navigates_remembered_cursor_to_weapon_slot(self):
        p = PTRS[0]
        put16(self.b, p+0x66, 0x060)      # Waffe mit Flaechen-IP
        put16(self.b, p+0x66+2*2, 0x0E5)  # Schild ohne IP
        put16(self.b, p+0x66+2*5, 0x150)  # Stein ohne IP (Cursor steht hier)
        self.ip = {0x060: {'class': 'attack_all', 'cost': 48}}
        self.b[p+0xBC] = 60
        self.render()
        self.assertEqual(self.ctl.turn(), 'acted')
        self.assertEqual(self.inputs[:2], [('wheel', 'Down'), ('wheel', 'A+Down')])
        self.assertEqual(self.member, 1)
        self.assertEqual(self.ctl.stats.ip, 1)

    def test_ip_saved_when_member_must_keep_gauge(self):
        # 06.12. Nutzer: Dekar spart ab Etage 80 seine Zornpunkte (hier Maxim als Testfigur ueber ip_save).
        p = PTRS[0]
        put16(self.b, p+0x66, 0x060)
        self.make(extra={'ip_save': lambda ident: ident == 0})
        self.ip = {0x060: {'class': 'attack_all', 'cost': 48}}
        self.b[p+0xBC] = 60
        self.render()
        self.assertEqual(self.ctl.turn(), 'attack')
        self.assertEqual(self.ctl.stats.ip, 0)

    def test_ip_not_used_below_cost(self):
        p = PTRS[0]
        put16(self.b, p+0x66, 0x060)
        self.ip = {0x060: {'class': 'attack_all', 'cost': 48}}
        self.b[p+0xBC] = 47
        self.assertEqual(self.ctl.turn(), 'attack')

    def test_absorb_when_healer_mp_is_low(self):
        self.to_artea()
        put16(self.b, PTRS[3]+0x13, 10)
        self.render()
        self.assertEqual(self.ctl.turn(), 'acted')
        self.assertEqual(self.inputs[-1], ('enemy', 'A'))
        self.assertTrue(any(k == 'battle_action' and 'Sog' in d for k, d in self.events))

    def core_artea(self):
        self.set_spells(3, [0x1A, 0x1E, 0x07, 0x06, 0x08, 0x1D, 0x12])
        put16(self.b, PTRS[3]+0x13, 79)
        self.to_artea()
        self.index = 1
        self.render()

    def test_cores_get_spell_08_on_all_enemies(self):
        self.set_enemies([169, 168, 167, 168])  # Motz-, Azur-, Lava-, Azurklotz [DE]
        self.core_artea()
        self.assertEqual(self.ctl.turn(), 'acted', self.events)
        keys = [k for _, k in self.inputs]
        self.assertIn('R', keys)
        self.assertEqual(self.inputs[-1], ('enemy_all', 'A'))
        self.assertEqual(self.ctl.stats.core, 1)
        self.assertTrue(any(k == 'battle_action' and 'kind=core' in d for k, d in self.events))

    def test_no_core_spell_without_cores_or_mp(self):
        self.core_artea()
        self.assertEqual(self.ctl.turn(), 'attack')
        self.set_enemies([167])
        put16(self.b, PTRS[3]+0x13, 21)
        put16(self.b, PTRS[3]+0x27, 30)  # kein Sog-Anlass
        self.assertEqual(self.ctl.turn(), 'attack')

    def test_single_target_mode_is_not_confirmed_for_core_spell(self):
        self.set_enemies([167, 167])
        self.core_artea()
        self.core_single = True
        self.assertEqual(self.ctl.turn(), 'attack')
        self.assertNotIn(('enemy', 'A'), self.inputs)
        self.assertEqual(self.screen, 'wheel')

    def test_enemies_must_all_be_marked(self):
        self.set_enemies([168])
        self.core_artea()
        self.r_works = False
        self.assertEqual(self.ctl.turn(), 'attack')
        self.assertNotIn(('enemy_all', 'A'), self.inputs)

    def test_not_at_wheel_is_skipped(self):
        self.screen = 'enemy'
        self.render()
        self.assertEqual(self.ctl.turn(), 'skipped')
        self.in_battle = False
        self.assertEqual(self.ctl.turn(), 'skipped')

    # 22.11. neue Regeln
    def test_group_heal_from_seventy_percent(self):
        for k in (0, 1):
            put16(self.b, PTRS[k]+0x11, 65)
        self.to_artea()
        self.assertEqual(self.ctl.turn(), 'acted', self.events)
        self.assertTrue(any(k == 'battle_action' and 'heal_all' in d for k, d in self.events))

    def ip_setup(self):
        p = PTRS[0]
        put16(self.b, p+0x66, 0x060)
        self.ip = {0x060: {'class': 'attack_all', 'cost': 48}}
        self.b[p+0xBC] = 60
        self.render()

    def test_ip_saved_against_two_harmless_enemies(self):
        self.make(danger=(0.05, 0))
        self.ip_setup()
        self.assertEqual(self.ctl.turn(), 'attack')

    def test_ip_used_against_three_or_dangerous_or_unknown(self):
        for danger, species in [((0.05, 0), [113, 113, 113]), ((0.40, 0), [113]), ((None, 2), [113, 113])]:
            self.setUp()
            self.set_enemies(species)
            self.make(danger=danger)
            self.ip_setup()
            self.assertEqual(self.ctl.turn(), 'acted', (danger, species))

    def test_no_absorb_against_three_enemies_or_dangerous_group(self):
        for danger, species in [((0.05, 0), [113, 113, 113]), ((0.40, 0), [113])]:
            self.setUp()
            self.set_enemies(species)
            self.make(danger=danger)
            self.to_artea()
            put16(self.b, PTRS[3]+0x13, 10)
            self.render()
            self.assertEqual(self.ctl.turn(), 'attack', (danger, species))

    def test_absorb_round_others_block_then_stop_when_mp_back(self):
        self.make(danger=(0.05, 0))
        put16(self.b, PTRS[3]+0x13, 10)
        self.ctl.begin_battle()
        results = []
        for _ in range(4):   # Maxim, Dekar, Guy, Artea
            results.append(self.ctl.turn())
        self.assertEqual(results, ['acted']*4, self.events)
        self.assertEqual(self.blocked, [0, 1, 2])
        self.assertTrue(any(k == 'battle_action' and 'Sog' in d for k, d in self.events))
        # naechste Runde: MP wieder ueber 70 % -> Sog endet, normaler Angriff
        put16(self.b, PTRS[3]+0x13, 120)
        self.member = 0
        self.screen = 'wheel'
        self.render()
        self.assertEqual(self.ctl.turn(), 'attack')
        self.to_artea()
        self.assertEqual(self.ctl.turn(), 'attack')
        self.assertTrue(any(k == 'absorb_end' for k, _ in self.events))

    def test_absorb_without_mp_gain_is_given_up(self):
        self.make(danger=(0.05, 0), use_block=False)
        put16(self.b, PTRS[3]+0x13, 10)
        self.ctl.begin_battle()
        for _ in range(3):
            self.member = 0
            self.screen = 'wheel'
            self.render()
            self.ctl.turn()              # neue Runde beginnt mit Maxim
            self.to_artea()
            self.screen = 'wheel'
            self.render()
            self.ctl.turn()
        n = sum(1 for k, d in self.events if k == 'battle_action' and 'Sog' in d)
        self.assertEqual(n, 2)          # nach zwei Sog-Runden ohne MP-Gewinn Schluss
        self.assertTrue(any(k == 'absorb_end' and 'fails=2' in d for k, d in self.events))

    def test_absorb_only_once_after_small_gain(self):
        # 03.12. [Nutzer]: Sog am selben Gegner bringt immer weniger -> nach kleinem Ertrag kein zweiter Sog.
        self.make(danger=(0.05, 0), use_block=False)
        put16(self.b, PTRS[3]+0x13, 10)
        self.ctl.begin_battle()
        for mp in (10, 25, 40):
            put16(self.b, PTRS[3]+0x13, mp)
            self.member = 0
            self.screen = 'wheel'
            self.render()
            self.ctl.turn()
            self.to_artea()
            self.screen = 'wheel'
            self.render()
            self.ctl.turn()
        n = sum(1 for k, d in self.events if k == 'battle_action' and 'Sog' in d)
        self.assertEqual(n, 1, self.events)

    def test_swallowed_confirm_is_retried(self):
        self.to_artea()
        put16(self.b, PTRS[3]+0x13, 10)
        self.render()
        self.swallow_a = 1
        self.assertEqual(self.ctl.turn(), 'acted', self.events)
        self.assertTrue(any(k == 'battle_confirm_retry' for k, _ in self.events))
        self.assertTrue(self.ctl.enabled)

    def test_confirmed_failure_disables_only_for_this_battle(self):
        self.to_artea()
        put16(self.b, PTRS[3]+0x13, 10)
        self.render()
        self.swallow_a = 99
        self.assertEqual(self.ctl.turn(), 'attack')
        self.assertFalse(self.ctl.enabled)
        self.ctl.begin_battle()
        self.assertTrue(self.ctl.enabled)
        self.assertTrue(any(k == 'battle_control_on' for k, _ in self.events))

    def test_await_input_waits_for_wheel(self):
        self.screen = 'done'
        self.render()
        calls = {'n': 0}
        orig = self.frame

        def later(pad):
            calls['n'] += 1
            if calls['n'] == 10:
                self.screen = 'wheel'
            orig(pad)
        self.frame = later
        self.make()
        self.assertEqual(self.ctl.await_input(40), 'wheel')
        self.assertIsNone(self.ctl.await_input(0))

    SPELLS = {0x06: dict(name='Tropfen', mp=4, attack=True, all=True, target=0x5B),
              0x07: dict(name='Aquata', mp=7, attack=True, all=True, target=0x5B),
              0x0C: dict(name='Focus', mp=4, attack=True, all=False, target=0x53),
              0x1A: dict(name='Staerker', mp=8, attack=False, all=True, target=0x5B)}

    def test_gigatruhe_gets_most_expensive_affordable_attack_on_all(self):
        # 22.11. Nutzer: gegen Gigatruhe wirkt Artea den teuersten Angriffszauber auf alle.
        self.set_spells(3, [0x1A, 0x06, 0x07, 0x0C])
        self.set_enemies([172, 172, 172, 172])
        self.make(danger=(0.76, 0), spells=self.SPELLS)
        put16(self.b, PTRS[3]+0x13, 15)          # Aquata 7 + Reserve Staerker 8
        self.to_artea()
        self.assertEqual(self.ctl.turn(), 'acted', self.events)
        self.assertTrue(any(k == 'battle_action' and 'Aquata' in d for k, d in self.events))
        self.assertEqual(self.inputs[-1], ('enemy_all', 'A'))

    def test_deadly_group_gets_all_out_attack_spell(self):
        # 28.11. Nutzer: gegen den Ninja-Trupp (Etage 44, erwarteter Verlust 0.54) alles raushauen.
        self.set_spells(3, [0x1A, 0x06, 0x07])
        self.set_enemies([178, 178, 178])
        self.make(danger=(0.54, 0), spells=self.SPELLS)
        put16(self.b, PTRS[3]+0x13, 15)
        self.to_artea()
        self.assertEqual(self.ctl.turn(), 'acted', self.events)
        self.assertTrue(any(k == 'battle_plan' and 'allout=1' in d for k, d in self.events), self.events)
        self.assertTrue(any(k == 'battle_action' and 'Aquata' in d for k, d in self.events))

    def test_all_out_prefers_spell_the_enemies_are_weak_against(self):
        # 29.11.: Aquahydra (151) schwach gegen Eis, resistent gegen Wasser -> Sturm (Eis, 4 MP)
        # schlaegt Aquata (Wasser, 7 MP): 4*2 = 8 gegen 7*0.5 = 3.5.
        spells = dict(self.SPELLS)
        spells[0x09] = dict(name='Sturm', mp=4, attack=True, all=True, target=0x5B)
        self.set_spells(3, [0x1A, 0x07, 0x09])
        self.set_enemies([151, 151])
        factor = {'Ice': 2.0, 'Water': 0.5}
        self.make(danger=(0.54, 0), spells=spells,
                  extra={'element_factor': lambda sp, el: factor.get(el, 1.0)})
        put16(self.b, PTRS[3]+0x13, 15)
        self.to_artea()
        self.ctl.turn()  # Simulator kennt Sturm nicht als Ziel-alle-Zauber; hier zaehlt die Wahl
        self.assertTrue(any(k == 'battle_plan' and 'what=Sturm' in d and 'elem=2.0' in d
                            for k, d in self.events), self.events)

    def test_deadly_weapon_against_only_immune_enemies_casts_or_blocks(self):
        # 29.11. Nutzer: Todesrute (0x07D, ANG 0) gegen nur Sofort-Tod-immune Skelettor (113).
        self.set_spells(3, [0x1A, 0x06, 0x07])
        put16(self.b, PTRS[3]+0x66, 0x07D)
        self.set_enemies([113, 113])
        self.make(danger=(0.05, 0), spells=self.SPELLS, extra={'death_immune': lambda sp: sp == 113})
        put16(self.b, PTRS[3]+0x13, 15)
        self.to_artea()
        self.assertEqual(self.ctl.turn(), 'acted', self.events)
        self.assertTrue(any(k == 'battle_plan' and 'deadly_vs_immune' in d and 'Aquata' in d
                            for k, d in self.events), self.events)

    def test_deadly_weapon_casts_without_heal_reserve_against_immune(self):
        # 05.12. Nutzer (Serie 3, Hoellenbote Etage 68): nicht blocken, solange ein Angriffszauber bezahlbar ist -
        # auch wenn danach keine Gruppenheilung mehr reicht.
        self.set_spells(3, [0x1A, 0x06, 0x07])
        put16(self.b, PTRS[3]+0x66, 0x07D)
        self.set_enemies([121, 121])
        self.make(danger=(0.05, 0), spells=self.SPELLS, extra={'death_immune': lambda sp: sp == 121})
        put16(self.b, PTRS[3]+0x13, 7)
        self.to_artea()
        self.ctl.turn()
        self.assertTrue(any(k == 'battle_plan' and 'deadly_vs_immune' in d and 'Aquata' in d
                            for k, d in self.events), self.events)
        self.assertFalse(any(k == 'battle_plan' and 'kind=block' in d for k, d in self.events), self.events)

    def test_deadly_weapon_prefers_weakness_spell_against_immune(self):
        # 05.12. Nutzer: Zauber gegen die Elementschwaeche, davon der staerkste.
        spells = dict(self.SPELLS)
        spells[0x09] = dict(name='Sturm', mp=4, attack=True, all=True, target=0x5B)
        self.set_spells(3, [0x1A, 0x07, 0x09])
        put16(self.b, PTRS[3]+0x66, 0x07D)
        self.set_enemies([121, 121])
        factor = {'Ice': 2.0, 'Water': 0.5}
        self.make(danger=(0.05, 0), spells=spells, extra={'death_immune': lambda sp: sp == 121,
                  'element_factor': lambda sp, el: factor.get(el, 1.0)})
        put16(self.b, PTRS[3]+0x13, 30)
        self.to_artea()
        self.ctl.turn()
        self.assertTrue(any(k == 'battle_plan' and 'deadly_vs_immune' in d and 'what=Sturm' in d
                            for k, d in self.events), self.events)

    def _stats(self, k, agl):
        for off, v in ((0x29, 300), (0x2B, 200), (0x2D, 150), (0x2F, agl), (0x31, 100), (0x33, 80), (0x35, 120)):
            put16(self.b, PTRS[k]+off, v)

    def test_preheal_in_round_one_against_faster_immune_enemies(self):
        # 05.12. Nutzer: Hoellenbote (AGL 220) ist vor uns dran -> Runde 1 vorbeugend Gruppenheilung.
        # Artea hat keine MP -> Maxim heilt.
        self.set_spells(0, [0x1B])
        put16(self.b, PTRS[0]+0x13, 50)
        put16(self.b, PTRS[3]+0x13, 1)
        self._stats(0, 120)
        self.set_enemies([121, 121])
        stats = {121: self.lua.table_from({'agl': 220})}
        self.make(spells=self.SPELLS, extra={'death_immune': lambda sp: sp == 121,
                                             'enemy_stats': lambda sp: stats.get(sp)})
        self.render()
        self.ctl.turn()
        self.assertTrue(any(k == 'battle_plan' and 'preheal_immune' in d and 'kind=heal_all' in d
                            for k, d in self.events), self.events)

    def test_preheal_prefers_valor(self):
        # 06.12. Nutzer: Valor geht im Menue genau wie Champion -> beim Vorheilen zuerst Valor (30 MP).
        self.set_spells(0, [0x1B, 0x1E])
        put16(self.b, PTRS[0]+0x13, 50)
        put16(self.b, PTRS[3]+0x13, 1)
        self._stats(0, 120)
        self.set_enemies([121, 121])
        stats = {121: self.lua.table_from({'agl': 220})}
        self.make(spells=self.SPELLS, extra={'death_immune': lambda sp: sp == 121,
                                             'enemy_stats': lambda sp: stats.get(sp)})
        self.render()
        self.ctl.turn()
        self.assertTrue(any(k == 'battle_plan' and 'preheal_immune' in d and 'what=Valor' in d
                            for k, d in self.events), self.events)

    def test_preheal_falls_back_to_champion_without_mp_for_valor(self):
        self.set_spells(0, [0x1B, 0x1E])
        put16(self.b, PTRS[0]+0x13, 20)
        put16(self.b, PTRS[3]+0x13, 1)
        self._stats(0, 120)
        self.set_enemies([121, 121])
        stats = {121: self.lua.table_from({'agl': 220})}
        self.make(spells=self.SPELLS, extra={'death_immune': lambda sp: sp == 121,
                                             'enemy_stats': lambda sp: stats.get(sp)})
        self.render()
        self.ctl.turn()
        self.assertTrue(any(k == 'battle_plan' and 'preheal_immune' in d and 'what=Champion' in d
                            for k, d in self.events), self.events)

    def test_no_preheal_against_slower_immune_enemies(self):
        self.set_spells(0, [0x1B])
        put16(self.b, PTRS[0]+0x13, 50)
        put16(self.b, PTRS[3]+0x13, 1)
        self._stats(0, 120)
        self.set_enemies([129])
        stats = {129: self.lua.table_from({'agl': 84})}
        self.make(spells=self.SPELLS, extra={'death_immune': lambda sp: sp == 129,
                                             'enemy_stats': lambda sp: stats.get(sp)})
        self.render()
        self.ctl.turn()
        self.assertFalse(any('preheal_immune' in d for k, d in self.events), self.events)

    def test_forced_allout_when_flight_is_hopeless(self):
        # 05.12. Nutzer: Flucht vor immunen Gegnern aussichtslos -> alles raushauen.
        self.set_spells(3, [0x1A, 0x06, 0x07])
        self.set_enemies([121, 121])
        self.make(danger=(0.05, 0), spells=self.SPELLS, extra={'force_allout': lambda: True})
        put16(self.b, PTRS[3]+0x13, 40)
        self.to_artea()
        self.ctl.turn()
        self.assertTrue(any(k == 'battle_plan' and 'allout=1' in d for k, d in self.events), self.events)

    def test_deadly_weapon_without_mp_blocks_against_immune(self):
        self.set_spells(3, [0x1A, 0x06, 0x07])
        put16(self.b, PTRS[3]+0x66, 0x07D)
        self.set_enemies([113])
        self.make(danger=(0.05, 0), spells=self.SPELLS, extra={'death_immune': lambda sp: sp == 113})
        put16(self.b, PTRS[3]+0x13, 3)
        self.to_artea()
        self.ctl.turn()
        self.assertTrue(any(k == 'battle_plan' and 'kind=block' in d and 'deadly_vs_immune' in d
                            for k, d in self.events), self.events)
        # Gemischter Trupp (ein nicht immuner Gegner): normaler Angriff.
        self.events.clear()
        self.member, self.screen = 3, 'wheel'
        self.set_enemies([113, 18])
        self.make(danger=(0.05, 0), spells=self.SPELLS, extra={'death_immune': lambda sp: sp == 113})
        self.to_artea()
        self.assertEqual(self.ctl.turn(), 'attack')

    def test_deadly_weapon_attacks_instead_of_all_out_spell(self):
        # 03.12. Nutzer: mit Todeswaffe angreifen (80 % Sofort-Tod), nicht zaubern - auch gegen toedliche Trupps.
        self.set_spells(3, [0x1A, 0x06, 0x07])
        put16(self.b, PTRS[3]+0x66, 0x07D)
        self.set_enemies([178, 178, 178])
        self.make(danger=(0.54, 0), spells=self.SPELLS, extra={'death_immune': lambda sp: False})
        put16(self.b, PTRS[3]+0x13, 15)
        self.to_artea()
        self.assertEqual(self.ctl.turn(), 'attack', self.events)
        self.assertFalse(any(k == 'battle_plan' and 'allout=1' in d for k, d in self.events))

    def test_fast_group_gets_all_out_even_when_not_deadly(self):
        # 29.11. Nutzer: Meuchler (1,8 Felder je Bewegung) galten nicht als toedlich -> Etage 37 verloren.
        self.set_spells(3, [0x1A, 0x06, 0x07])
        self.set_enemies([179, 179, 179])
        self.make(danger=(0.20, 0), spells=self.SPELLS, fast=1.84)
        put16(self.b, PTRS[3]+0x13, 15)
        self.to_artea()
        self.assertEqual(self.ctl.turn(), 'acted', self.events)
        self.assertTrue(any(k == 'battle_action' and 'Aquata' in d for k, d in self.events))

    def test_ordinary_group_gets_no_all_out_spell(self):
        self.set_spells(3, [0x1A, 0x06, 0x07])
        self.set_enemies([178, 178, 178])
        self.make(danger=(0.10, 0), spells=self.SPELLS)
        put16(self.b, PTRS[3]+0x13, 15)
        self.to_artea()
        self.ctl.turn()
        self.assertFalse(any(k == 'battle_action' and 'Aquata' in d for k, d in self.events))

    def test_attack_spell_keeps_heal_reserve_and_only_main_caster(self):
        self.set_spells(3, [0x1A, 0x06, 0x07])
        self.set_spells(0, [0x06])               # Maxim kennt auch Tropfen, hat aber weniger Max-MP
        put16(self.b, PTRS[0]+0x13, 20); put16(self.b, PTRS[0]+0x27, 40)
        self.set_enemies([172, 172])
        self.make(danger=(0.38, 0), spells=self.SPELLS)
        self.assertEqual(self.ctl.turn(), 'attack')          # Maxim zaubert nicht
        put16(self.b, PTRS[3]+0x13, 14)                       # 14: Aquata+8 nein, Tropfen+8 ja
        self.to_artea()
        self.assertEqual(self.ctl.turn(), 'acted', self.events)
        self.assertTrue(any(k == 'battle_action' and 'Tropfen' in d for k, d in self.events))

    def test_cores_use_best_known_attack_spell_without_spell_08(self):
        # 22.11.: Artea kannte Drache (0x08) nicht -> gegen Kloetze nie gezaubert.
        self.set_spells(3, [0x1A, 0x06, 0x07])
        self.set_enemies([167, 167])
        self.make(spells=self.SPELLS)
        put16(self.b, PTRS[3]+0x13, 40)
        self.to_artea()
        self.assertEqual(self.ctl.turn(), 'acted', self.events)
        self.assertTrue(any(k == 'battle_action' and 'Aquata' in d for k, d in self.events))

    def test_species_without_mp_is_not_absorbed_again(self):
        self.make(danger=(0.05, 0), use_block=False)
        put16(self.b, PTRS[3]+0x13, 10)
        for _ in range(2):
            self.ctl.begin_battle()
            for _ in range(3):
                self.member = 0; self.screen = 'wheel'; self.render(); self.ctl.turn()
                self.to_artea(); self.screen = 'wheel'; self.render(); self.ctl.turn()
        n = sum(1 for k, d in self.events if k == 'battle_action' and 'Sog' in d)
        self.assertEqual(n, 2)                    # zweiter Kampf: gar kein Sog mehr


if __name__ == '__main__':
    unittest.main()


@unittest.skipUnless(LuaRuntime, 'lupa required')
class AimTests(unittest.TestCase):
    """01.12. [Nutzer]: Zielwahl. Simulierter Zielcursor 0x0026: Rechts/Links springen zum naechsten/vorigen
    lebenden Gegnerplatz (DE-Beleg fuer Rechts; Links symmetrisch angenommen, jeder Schritt geprueft)."""
    ORDER = (5, 2, 0, 3)  # Dekar, Guy, Maxim, Artea

    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        load = self.lua.eval('function(s) return assert(load(s))() end')
        self.module = load((LUA/'lufia_battle_control.lua').read_text(encoding='utf-8'))
        self.model = load((LUA/'lufia_combat_model.lua').read_text(encoding='utf-8'))
        self.b = bytearray(0x20000)
        self.b[0xA7A] = 4
        self.ptrs = {}
        for i, ident in enumerate(self.ORDER):
            p = 0xBAD+ident*0xBE
            self.ptrs[ident] = p
            self.b[0xA7B+i] = ident
            put16(self.b, 0xA80+2*i, p)
            put16(self.b, p+0x11, 100)
            put16(self.b, p+0x25, 100)
            self.b[p+0x96:p+0xBA] = b'\xff'*36
        put16(self.b, self.ptrs[0]+0x66, 0x045)   # Maxim: Todesschwert
        put16(self.b, self.ptrs[3]+0x66, 0x07D)   # Artea: Todesrute
        for i in range(4):
            q = 0x1200+0x60*i
            put16(self.b, 0x0A6E+2*i, q)
            self.b[q+0x50] = 18
            put16(self.b, q+0x11, 60)
            put16(self.b, q+0x25, 60)
        self.b[0x24], self.b[0x27], self.b[0x26] = 0x82, 0x80, 0
        self.held = set()
        self.events = []
        ctx = {'read8': lambda a: self.b[a], 'battle': lambda: True, 'frame': self.frame,
               'emit': lambda k, d: self.events.append((k, d)), 'combat_model': self.model}
        self.ctl = self.module.new(self.lua.table_from(ctx), None)

    def alive(self):
        return [i for i in range(4) if self.b[0x1200+0x60*i+0x11] > 0]

    def frame(self, pad):
        now = {k for k, v in dict(pad.items()).items() if v}
        for key in now-self.held:
            al, c = self.alive(), self.b[0x26]
            if key == 'Right':
                nxt = [s for s in al if s > c]
                self.b[0x26] = nxt[0] if nxt else c
            elif key == 'Left':
                prv = [s for s in al if s < c]
                self.b[0x26] = prv[-1] if prv else c
        self.held = now

    def act(self, ident):
        put16(self.b, 0xD5, self.ptrs[ident])
        self.b[0x26] = self.alive()[0]
        return self.ctl.aim()

    def test_deadly_wielders_spread_and_others_focus(self):
        got = {i: self.act(i) for i in self.ORDER}
        self.assertEqual(got[5], got[2])
        self.assertNotEqual(got[0], got[3])
        self.assertNotIn(got[5], (got[0], got[3]))
        self.assertTrue(any(k == 'aim' for k, _ in self.events))

    def test_no_aim_with_single_enemy(self):
        for i in (1, 2, 3):
            put16(self.b, 0x1200+0x60*i+0x11, 0)
        self.assertIsNone(self.act(0))


@unittest.skipUnless(LuaRuntime, 'lupa required')
class KillSpellTests(unittest.TestCase):
    def test_cheapest_all_kill_spell_against_cores(self):
        lua = LuaRuntime(unpack_returned_tuples=True)
        load = lua.eval('function(s) return assert(load(s))() end')
        module = load((LUA/'lufia_battle_control.lua').read_text(encoding='utf-8'))
        model = load((LUA/'lufia_combat_model.lua').read_text(encoding='utf-8'))
        data = load((LUA/'lufia_enemy_actions.lua').read_text(encoding='utf-8'))
        b = bytearray(0x20000)
        b[0xA7A] = 1
        p = 0xBAD+3*0xBE
        b[0xA7B] = 3
        put16(b, 0xA80, p)
        put16(b, p+0x11, 100); put16(b, p+0x25, 100); put16(b, p+0x13, 60); put16(b, p+0x27, 60)
        for off, v in ((0x29, 50), (0x2B, 60), (0x31, 80), (0x35, 70)):
            put16(b, p+off, v)
        b[p+0x96:p+0xBA] = b'\xff'*36
        b[p+0x96], b[p+0x97] = 0x0A, 0x0B
        for i in range(2):
            q = 0x1200+0x60*i
            put16(b, 0x0A6E+2*i, q); b[q+0x50] = 167; put16(b, q+0x11, 10); put16(b, q+0x25, 10)
        info = {0x0A: {'id': 0x0A, 'mp': 8, 'name': 'Tornado', 'attack': True, 'all': True, 'target': 0x58},
                0x0B: {'id': 0x0B, 'mp': 20, 'name': 'Frostfee', 'attack': True, 'all': True, 'target': 0x58}}
        ctx = {'read8': lambda a: b[a], 'battle': lambda: True, 'frame': lambda pad: None,
               'spell_info': lambda i: lua.table_from(info[i]) if i in info else None,
               'combat_model': model, 'enemy_data': data,
               'enemy_stats': lambda sp: data.stats[sp]}
        ctl = module.new(lua.table_from(ctx), None)
        c = ctl.party()[1]
        pick = ctl.pick_attack_spell(c, 0)
        self.assertEqual(pick.id, 0x0A)
        self.assertIn('kills=2/2', pick.element_factor)


class HealIpTests(BattleControlTests):
    """01.12.: Zornangriff "alle wiederbeleben", wenn jemand gefallen ist."""
    def test_revive_all_ip_when_member_fallen(self):
        self.ip = {0x1F0: {'class': 'heal_party_full', 'cost': 200}}
        put16(self.b, PTRS[0]+0x66+2, 0x1F0)   # Maxim: Ruestung mit Regeneration
        self.b[PTRS[0]+0xBC] = 255              # Zornanzeige voll
        put16(self.b, PTRS[1]+0x11, 0)          # Dekar gefallen
        self.make(danger=(0.0, 0))
        s, c = self.ctl.at_wheel()
        plan = self.ctl.decide(s, c)
        self.assertEqual((plan.kind, plan.slot), ('ip', 1))
        self.assertIn('fallen=1', plan.reason)

    def test_no_heal_ip_when_everyone_fine(self):
        self.ip = {0x1F0: {'class': 'heal_party_full', 'cost': 200}}
        put16(self.b, PTRS[0]+0x66+2, 0x1F0)
        self.b[PTRS[0]+0xBC] = 255
        self.make(danger=(0.0, 0))
        s, c = self.ctl.at_wheel()
        plan = self.ctl.decide(s, c)
        self.assertTrue(plan is None or plan.kind != 'ip')
